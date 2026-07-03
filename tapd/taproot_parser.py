import asyncio
from typing import Optional, Dict, Any
import grpc
import grpc.aio

from ..logging_utils import log_debug, log_info, log_warning, log_error, PARSER, LogContext
from ..error_utils import TaprootAssetError
from ..tapd_settings import taproot_settings

# Import the adapter module for Taproot Asset gRPC interfaces
from .taproot_adapter import (
    tapchannel_pb2,
    create_taprootassets_client,
    create_tapchannel_client
)

class TaprootParserClient:
    """
    Singleton client for parsing Taproot Asset invoices.
    This class provides a shared connection to the Taproot Assets daemon
    specifically for invoice parsing operations, avoiding connection leaks.
    """
    _instance = None
    _initialized = False
    
    @classmethod
    def get_instance(cls):
        """
        Get or create the singleton instance.
        
        Returns:
            The singleton TaprootParserClient instance
        """
        if cls._instance is None:
            cls._instance = cls()
            log_info(PARSER, "TaprootParserClient initialized")
        return cls._instance

    def __init__(self):
        """
        Initialize the parser client.
        This should only be called once through get_instance().
        """
        self.host = None
        self.channel = None
        self.tapchannel_stub = None
        self.assets = []
        self.last_assets_fetch = 0
        self._initialized = False
        
    async def ensure_initialized(self):
        """
        Ensure the client is initialized with proper connections.
        """
        if self._initialized:
            return
            
        with LogContext(PARSER, "Initializing parser client"):
            # Get settings
            self.host = taproot_settings.tapd_host
            tls_cert_path = taproot_settings.tapd_tls_cert_path
            tapd_macaroon_hex = taproot_settings.tapd_macaroon_hex
            macaroon_path = taproot_settings.tapd_macaroon_path
            
            # Read TLS certificate
            try:
                log_debug(PARSER, f"Reading TLS cert from {tls_cert_path}")
                with open(tls_cert_path, 'rb') as f:
                    self.cert = f.read()
                log_debug(PARSER, "Successfully read TLS certificate")
            except Exception as e:
                log_error(PARSER, f"Failed to read TLS cert from {tls_cert_path}: {str(e)}")
                raise TaprootAssetError(f"Failed to read TLS cert from {tls_cert_path}: {str(e)}")

            # Read Taproot macaroon
            if tapd_macaroon_hex:
                log_debug(PARSER, "Using provided tapd_macaroon_hex")
                self.macaroon = tapd_macaroon_hex
            else:
                try:
                    log_debug(PARSER, f"Reading Taproot macaroon from {macaroon_path}")
                    with open(macaroon_path, 'rb') as f:
                        self.macaroon = f.read().hex()
                    log_debug(PARSER, "Successfully read Taproot macaroon")
                except Exception as e:
                    log_error(PARSER, f"Failed to read Taproot macaroon from {macaroon_path}: {str(e)}")
                    raise TaprootAssetError(f"Failed to read Taproot macaroon from {macaroon_path}: {str(e)}")

            log_debug(PARSER, "Setting up gRPC credentials")
            # Setup gRPC credentials for Taproot
            self.credentials = grpc.ssl_channel_credentials(self.cert)
            self.auth_creds = grpc.metadata_call_credentials(
                lambda context, callback: callback([("macaroon", self.macaroon)], None)
            )
            self.combined_creds = grpc.composite_channel_credentials(
                self.credentials, self.auth_creds
            )

            log_debug(PARSER, f"Creating gRPC channels to {self.host}")
            # Create gRPC channels
            self.channel = grpc.aio.secure_channel(self.host, self.combined_creds)
            self.stub = create_taprootassets_client(self.channel)
            
            # Create TaprootAssetChannels gRPC channel
            self.tapchannel_stub = create_tapchannel_client(self.channel)
            
            self._initialized = True
            log_info(PARSER, "Parser client initialized successfully")
    
    async def list_assets(self, force_refresh=False):
        """
        List all Taproot Assets.
        Delegates to TaprootAssetManager for the actual retrieval.
        
        Args:
            force_refresh: Force a refresh of the assets list
            
        Returns:
            List of assets
        """
        await self.ensure_initialized()
        
        # Create an asset manager instance if needed
        if not hasattr(self, 'asset_manager'):
            from .taproot_assets import TaprootAssetManager
            self.asset_manager = TaprootAssetManager(self)
        
        # Delegate to asset manager with caching controlled by force_refresh parameter
        assets = await self.asset_manager.list_assets(force_refresh=force_refresh)
        
        # Store the assets in the instance for backward compatibility
        self.assets = assets
        
        # Update last fetch time for backward compatibility
        import time
        self.last_assets_fetch = time.time()
        
        log_debug(PARSER, f"Retrieved {len(assets)} assets via asset manager")
        return assets
    
    async def decode_asset_pay_req(self, asset_id: str, payment_request: str) -> Dict[str, Any]:
        """
        Decode an asset payment request.
        
        Args:
            asset_id: The asset ID to use for decoding
            payment_request: The payment request to decode
            
        Returns:
            Dict containing the decoded payment request
        """
        await self.ensure_initialized()
        
        try:
            # Create the request
            request = tapchannel_pb2.AssetPayReq(
                asset_id=bytes.fromhex(asset_id),
                pay_req_string=payment_request
            )
            
            # Call the DecodeAssetPayReq RPC
            response = await self.tapchannel_stub.DecodeAssetPayReq(request)

            # Build the result from the real v0.8.0 AssetPayReqResponse fields.
            # (The previous hardcoded field list harvested names that do not exist
            # on the response -- only `asset_amount` ever populated.)
            #
            # `asset_amount` is the invoice amount denominated in the asset's BASE
            # units; keep it raw -- payments transact in integer base units. Callers
            # that need a human value divide by 10**decimal_display.
            result: Dict[str, Any] = {
                "asset_amount": response.asset_amount,
            }

            # decimal_display: scale for rendering (human = asset_amount / 10**dd).
            if response.HasField("decimal_display"):
                result["decimal_display"] = response.decimal_display.decimal_display

            # asset_group: the group key shared by all tranches of a fungible asset.
            if response.HasField("asset_group"):
                group = response.asset_group
                group_key = group.tweaked_group_key or group.raw_group_key
                if group_key:
                    result["group_key"] = group_key.hex()

            # genesis_info echoes the asset the request was decoded against.
            # NOTE: this is the asset_id we supplied, not an intrinsic property of
            # the (asset-agnostic) BOLT11 invoice -- do not treat it as discovery.
            if response.HasField("genesis_info") and response.genesis_info.asset_id:
                gi_asset_id = response.genesis_info.asset_id
                result["asset_id"] = gi_asset_id.hex() if isinstance(gi_asset_id, bytes) else gi_asset_id

            # The embedded lnd PayReq carries the real BOLT11 fields.
            if response.HasField("pay_req"):
                pr = response.pay_req
                result["payment_hash"] = pr.payment_hash
                result["destination"] = pr.destination
                result["description"] = pr.description
                result["timestamp"] = pr.timestamp
                result["expiry"] = pr.expiry
                result["payment_addr"] = pr.payment_addr.hex() if isinstance(pr.payment_addr, bytes) else pr.payment_addr

            return result
        except Exception as e:
            log_error(PARSER, f"Error decoding asset payment request: {str(e)}")
            raise
    
    async def close(self):
        """Close the gRPC channels."""
        if self._initialized and self.channel:
            log_debug(PARSER, "Closing gRPC channels")
            await self.channel.close()
            self._initialized = False
            log_debug(PARSER, "gRPC channels closed")

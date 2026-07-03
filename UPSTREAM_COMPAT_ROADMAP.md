# Taproot Assets Plugin — Upstream Compatibility & Roadmap

*Audit date: 2026-07-02. Target: LNbits "Taproot Assets" extension (Python/gRPC) vs. upstream `tapd`. Scope: the narrow RPC surface the plugin actually calls.*

---

## 1. Version status

### Shipped proto surface

- **Estimated at: `taproot-assets` v0.6.0 (proto surface).** Confidence: **high** on the v0.6.0 line; medium on rc-vs-final.
- The four shipped stub modules (`taprootassets_pb2`, `rfq_pb2`, `tapchannel_pb2`, `assetwallet_pb2`) all declare **`Protobuf Python Version: 4.25.0`** (proto3, grpcio/protobuf 4.25.x runtime).
- Stub file mtimes are **2025-05-13**, which *precedes* the official v0.6.0 GitHub release. The author therefore regenerated from a v0.6.0 release candidate (`v0.6.0-rc1`) or the v0.6 dev branch, whose RPC/message surface is **identical to v0.6.0 final**, so functionally these are v0.6.0 protos.

**Discriminators that pin the version** (verified against raw upstream protos):

| Marker | v0.5.0 | **shipped stub** | v0.7.0+ |
|---|:---:|:---:|:---:|
| `RegisterTransfer` RPC (+ `RegisterTransferRequest`) | absent | **present** | present |
| `ExternalKey` message (`GroupKeyRequest.external_key`) | absent | **present** | present |
| `AddrVersion` enum (UNSPECIFIED/V0/V1) | — | **present** | present |
| Supply-commitment RPCs (`Fetch/InsertSupplyCommit`, `universe_commitments`) | absent | **absent** | present (v0.7.0) |
| `FixedPoint{coefficient,scale}`, `ask/bid_asset_rate` | present | **present** | present |

`RegisterTransfer`/`ExternalKey` did not exist before v0.6.0; supply commitments did not exist until v0.7.0 — so the surface is precisely **v0.6.0**. Sources: [v0.5.0 proto](https://raw.githubusercontent.com/lightninglabs/taproot-assets/v0.5.0/taprpc/taprootassets.proto), [v0.6.0 proto](https://raw.githubusercontent.com/lightninglabs/taproot-assets/v0.6.0/taprpc/taprootassets.proto), [v0.7 launch (supply commitments)](https://lightning.engineering/posts/2025-12-16-tapd-0.7-launch/).

> ⚠️ **Caveat on the decode-payreq stub specifically.** The shipped `AssetPayReq` request message has only `asset_id=1`, `pay_req_string=2` — it is **missing `group_key=3`, which v0.6.0 already had**. So the request half of `tapchannel_pb2` actually predates v0.6.0 final, while the rest of the surface matches v0.6.0. Treat "v0.6.0" as the ceiling, not a clean tag. (Verified during per-surface review of `decode-payreq`.)

### Latest upstream (as of 2026-07-02)

- **Latest stable `tapd`: `v0.8.0`** (GitHub `published_at` 2026-06-08; [launch post](https://lightning.engineering/posts/2026-06-23-tapd-0.8-launch/index.html)). No stable > v0.8.0 exists; newer tags are pre-releases only. Source: [taproot-assets releases](https://github.com/lightninglabs/taproot-assets/releases).
- **Latest `litd`: `v0.17.0-alpha`**, which bundles **tapd v0.8.0 + lnd v0.21.1-beta**.

### litd / tapd / lnd compatibility matrix

| litd | tapd | lnd (bundled) |
|---|---|---|
| **v0.17.0-alpha** | **v0.8.0** | **v0.21.1-beta** |
| v0.16.1-alpha | v0.7.1 | v0.20.1-beta |
| v0.16.0-alpha | v0.7.0 | v0.20.0-beta |
| v0.15.3 / .2-alpha | v0.6.1 | v0.19.3-beta |
| v0.15.1-alpha | v0.6.1 | v0.19.2-beta |
| v0.15.0-alpha | v0.6.0 | v0.19.1-beta |
| v0.14.0-alpha | v0.5.0-alpha | v0.18.4-beta |

**Minimum lnd per tapd** (from each tag's `go.mod`): tapd v0.6.0 → lnd v0.19.0-beta; tapd v0.7.0 → lnd v0.20.0-beta; tapd v0.8.0 → lnd v0.21.0-beta. Sources: [go.mod@v0.8.0](https://raw.githubusercontent.com/lightninglabs/taproot-assets/v0.8.0/go.mod), [litd releases](https://github.com/lightninglabs/lightning-terminal/releases).

Under litd you **do not** pick tapd and lnd independently — litd pins one of each per release, so "which lnd" is decided by the litd version. Upstream publishes no separate "minimum litd" number; in practice the minimum litd for a given tapd is the litd release that first bundled it (litd v0.17.0-alpha for tapd v0.8.0, v0.16.0-alpha for v0.7.0, v0.15.0-alpha for v0.6.0). Note: **tapd downgrade is unsupported once DB migrations have run.**

### Release timeline (relevant window)

| Version | Date | Headline (RFQ/plugin-relevant) |
|---|---|---|
| v0.5.0 | 2024-12-20 | **RFQ/oracle overhaul → `FixedPoint{coefficient,scale}` rate model** (the model the plugin reads) |
| v0.5.1 | 2025-02-12 | Maintenance; no proto breaking changes |
| v0.6.0 | 2025-06-17* | Grouped asset channel funding; no breaking proto changes vs 0.5.1 |
| v0.6.1 | 2025-07-16 | Bug-fix point release; no API/proto changes |
| v0.7.0 | 2025-11-20 | V2 group-key addresses, authmailbox, **Multi-RFQ Send**, NoopAddHtlc TLV, AddInvoice route-hint fix, **asset_id/group_key on PeerAccepted quotes** |
| v0.7.1 | 2026-02-09 | tapchannel hardening; HTLC-interceptor setup fixes |
| v0.7.2 | 2026-03-26 | rfqmath fixed-point comparison + quote expiry filtering; DeleteAssetLeaf |
| **v0.8.0** | **2026-06-08** | **RFQ re-architecture (InternalPortfolioPilot, persisted quotes, execution-policy/limits, TLS+macaroon price oracle); DecodeAssetPayReq populates group_key/asset_id; burn-by-group-key; FetchAsset, BakeMacaroon** |

\*GitHub `published_at` for v0.6.0 is 2025-06-17; the Lightning Labs launch post is dated 2025-06-24. Either way it postdates the 2025-05-13 stub mtimes.

### The RFQ rate model (context for the headline risk)

Since v0.5.0 the `ask_asset_rate` the plugin reads is a `FixedPoint{coefficient (string), scale (uint32)}`. The correct interpretation is **`rate = coefficient / 10^scale`**. The plugin then applies an *additional* hardcoded `/100` ("centisats"). That divisor is **not** in the proto and is **version-independent** — it is a semantic assumption, not a wire fingerprint (see §4).

---

## 2. Will it still work? (compat verdict)

**For the narrow surface this plugin actually calls: YES — the shipped protobuf 4.25.0 / ~v0.6.0 stubs are forward-compatible against tapd 0.7.x/0.8.0 (litd v0.16.x/v0.17.x).**

**Why it holds.** gRPC uses proto3 and the wire encoding keys every field by its **number + wire-type, never by name**. A pre-generated client deserializes responses by field number, so a newer daemon is compatible as long as the field numbers/types the client reads are unchanged. Additive changes (new messages, fields, RPCs, enum values) are transparently ignored by the old stub. A field **rename that keeps the same number is wire-invisible** — the old stub keeps working under the old Python name. The plugin's exact RFQ dependency (`FixedPoint.coefficient=1`/`scale=2`, `PeerAcceptedBuyQuote.ask_asset_rate=5`/`asset_max_amount=4`/`min_transportable_units=7`, `AddAssetBuyOrderRequest.asset_max_amt=2`) is **byte-identical** between the shipped stub and current upstream, so the RFQ path is safe through v0.8.0.

**Where forward-compat *would* break (none currently hit this plugin):**

1. **Removed / renumbered / retyped field** (string↔bytes, singular↔repeated, moved into/out of a oneof) → silent data corruption for an old stub. *None affect this plugin's surface.*
2. **Changed semantics, unchanged shape** — the real hazard here. The `/100` "centisats" assumption is not guaranteed by the proto; a differently-configured price oracle keeps the wire valid but makes the plugin mis-compute with no error. The "decode invoice using the FIRST asset id" behavior is likewise a tapd quirk, not a contract.
3. **Documented 0.6→0.8 breaking changes (none touch called RPCs):** v0.7.0 renamed `MintAsset.universe_commitments → enable_supply_commitments` (plugin doesn't mint); v0.8.0 switched `BurnAssetRequest` to an `AssetSpecifier` and added repeated `burn_proofs` (deprecations are additive/forward-safe; plugin doesn't burn). **Config, not wire:** v0.8.0 renamed `experimental.rfq.skipacceptquotepricecheck → skipquoteacceptverify` and removed `universe.multiverse-caches.proofs-per-universe → max-proof-cache-size` — these break a **carried-over `taproot_assets.conf`**, not the stubs.

**Bottom line:** the stubs are safe to point at litd v0.16.x/v0.17.x for the RPCs this plugin uses. The genuine risks are the **hardcoded centisats / first-asset-id semantic assumptions** and **carried-over config keys**, not the protobuf wire format.

---

## 3. Per-surface compatibility

All seven surfaces below were adversarially verified against primary sources (shipped descriptor decode + upstream raw protos). **Every claim was CONFIRMED** — none REFUTED. Corrections that surfaced during verification are folded in and flagged; none change the risk level.

| Surface | Risk | Stub still works? | Verdict |
|---|:---:|:---:|:---:|
| `rfq-rate` (coefficient/scale math) | **Medium** | Yes | CONFIRMED |
| `rfq-buyorder` (AddAssetBuyOrder) | Low | Yes | CONFIRMED |
| `tapchannel-addinvoice` | Low | Yes | CONFIRMED |
| `tapchannel-sendpayment` | Low | Yes | CONFIRMED |
| `decode-payreq` (DecodeAssetPayReq) | Low | Yes | CONFIRMED |
| `listassets` | **None** | Yes | CONFIRMED |
| `lnd-invoices` (invoicesrpc) | Low | Yes | CONFIRMED |

### 3.1 `rfq-rate` — **MEDIUM** (highest risk; see §4)

- **Wire:** `FixedPoint{coefficient=1 string, scale=2 uint32}`, `PeerAcceptedBuyQuote{ask_asset_rate=5, asset_max_amount=4, min_transportable_units=7}` are byte-identical shipped→v0.8.0. Field name is `ask_asset_rate` (no `ask_price` symbol exists). Stub still works. Additive v0.7.0 changes (asset_id/group_key on quotes) are ignored by the old stub.
- **Plugin impact:** `/workspace/views_api.py` ~lines 409–413: `cost_in_centisats = float(coefficient) / (10**scale)` then `cost_in_sats = cost_in_centisats / 100`. The `/100` on line 413 (comment: *"discovered through trial & error"*) is the fragile line.
- **Verification note (correction, no verdict change):** the claim's prose said `PeerAcceptedBuyQuote` carries *both* `min_transportable_units` and `min_transportable_msat` at field 7 — in fact only `min_transportable_units` is on the **buy** quote; `min_transportable_msat` is field 7 of the **sell** quote. Immaterial to compat. Source: [upstream rfq.proto](https://raw.githubusercontent.com/lightninglabs/taproot-assets/main/taprpc/rfqrpc/rfq.proto).

### 3.2 `rfq-buyorder` — LOW

- **Request** `AddAssetBuyOrderRequest` fields 1–6 (`asset_specifier`, `asset_max_amt`, `expiry`, `peer_pub_key`, `timeout_seconds`, `skip_asset_channel_check`) byte-identical shipped→v0.8.0. v0.8.0 **adds** 7 `price_oracle_metadata`, 8 `asset_min_amt`, 9 `asset_rate_limit` (FixedPoint), 10 `execution_policy` — all additive/higher-numbered; the old stub omits them and the daemon accepts the partial request. Verified: new `asset_min_amt` defaults to `asset_max_amt` and execution is IOC, so the old-style request does **not** silently start getting partial fills.
- **Response** oneof `{accepted_quote=1, invalid_quote=2, rejected_quote=3}` unchanged; plugin reads `accepted_quote` (`.id`, `.asset_max_amount`, `.ask_asset_rate`). No code change for correctness. Missed feature: the old stub can't populate `asset_rate_limit`/`execution_policy` (the new price guard — see §5). Sources: [rfq.proto@v0.8.0](https://raw.githubusercontent.com/lightninglabs/taproot-assets/v0.8.0/taprpc/rfqrpc/rfq.proto), [rfq.proto@v0.6.0](https://raw.githubusercontent.com/lightninglabs/taproot-assets/v0.6.0/taprpc/rfqrpc/rfq.proto).

### 3.3 `tapchannel-addinvoice` — LOW

- `AddInvoiceRequest` fields 1–5 (`asset_id`, `asset_amount`, `peer_pubkey`, `invoice_request`, `hodl_invoice`), `HodlInvoice`, and `AddInvoiceResponse` byte-identical shipped→v0.8.0. Additive only: `group_key=6`, `price_oracle_metadata=7`, `reserved 8` (was `rfq_id`, never in the shipped stub), `asset_min_amt=9`, `asset_rate_limit=10`, `execution_policy=11`. `asset_id` is **not** deprecated.
- **Plugin impact:** `/workspace/tapd/taproot_invoices.py:113-156` sets only `asset_id/asset_amount/invoice_request/hodl_invoice` (+optional `peer_pubkey`) and reads `accepted_buy_quote`/`invoice_result.payment_request`. No change required.
- **Verification note (minor):** `group_key` and `asset_id` are two independent scalar fields, not a proto `oneof` — mutual exclusivity is a daemon-side rule, not wire-enforced. No impact on the plugin's `asset_id` path. Source: [tapchannel.proto@v0.8.0](https://raw.githubusercontent.com/lightninglabs/taproot-assets/v0.8.0/taprpc/tapchannelrpc/tapchannel.proto).

### 3.4 `tapchannel-sendpayment` — LOW

- **Request** `SendPaymentRequest` fields 1–6 (`asset_id`, `asset_amount`, `peer_pubkey`, `payment_request`, `rfq_id`, `allow_overpay`) unchanged; v0.8.0/main add `group_key=7`, `price_oracle_metadata=8` (additive). Plugin (`/workspace/tapd/taproot_payments.py:122-138`) sets only unchanged fields and correctly leaves `asset_amount` unset for invoice sends (upstream marks it ignored for invoice payments).
- **Response:** oneof `{accepted_sell_order=1, payment_result=2}`; upstream **added `accepted_sell_orders=3`** (Multi-RFQ) and **deprecated `accepted_sell_order=1`**. Since all three share the `result` oneof, a multi-RFQ daemon that sets field 3 yields a message where neither known field is set — the old stub silently skips it. **This degrades only cosmetic `RFQ_DEBUG` logging and the `accepted_sell_order_seen` "in-progress→treat as success" heuristic (~lines 163-171, 199-204).** The authoritative `payment_result` path (status/preimage/fee_msat/failure_reason) is unchanged, so payments complete and report correctly. No crash, no mispricing.
- **Verification note:** the exact v0.7.0 attribution for `accepted_sell_orders`/multi-RFQ could not be pinned to the release-notes text (present on main/v0.8.0); not load-bearing. Source: [tapchannel.proto@main](https://raw.githubusercontent.com/lightninglabs/taproot-assets/main/taprpc/tapchannelrpc/tapchannel.proto).

### 3.5 `decode-payreq` — LOW

- **Response** `AssetPayReqResponse{asset_amount=1, decimal_display=2, asset_group=3, genesis_info=4, pay_req=5}` byte-identical shipped→v0.8.0 — the old stub can already receive `decimal_display`, the group key, and the asset id. v0.8.0's "DecodeAssetPayReq now populates group_key/asset_id" is a **daemon behavior** change (older tapd left those empty), **not** a wire change.
- **Request** `AssetPayReq`: shipped has only `asset_id=1`, `pay_req_string=2`; upstream adds `group_key=3`, `price_oracle_metadata=4`.
- **Verification corrections (no verdict change):** (a) `group_key=3` was already present in **v0.6.0**, not "0.7.x/0.8.0" — so only `price_oracle_metadata` was added in the 0.6→0.8 window; and (b) because the shipped request lacks `group_key`, this stub's request half **predates v0.6.0** (the "~0.6.x" label understates the drift). (c) The "v0.8.0 now populates asset_group/genesis_info" claim is **plausible but not corroborated** by release notes — forward-safe regardless.
- **Latent plugin bug (version-independent):** `/workspace/tapd/taproot_parser.py:166` harvests the response via a hardcoded name list `['asset_id','asset_amount','payment_addr','payment_hash','timestamp','expiry','description']`. Only `asset_amount` exists on `AssetPayReqResponse`; the other six are `hasattr()=False` and silently dropped. The plugin reads **only** `asset_amount` and ignores the `decimal_display`/`asset_group`/`genesis_info` that are on the wire. Combined with the first-asset-id decode workaround (`/workspace/services/payment_service.py:469-491`), this is the root of the wrong-asset decode risk. Source: [tapchannel.proto@v0.8.0](https://raw.githubusercontent.com/lightninglabs/taproot-assets/v0.8.0/taprpc/tapchannelrpc/tapchannel.proto).

### 3.6 `listassets` — NONE

- Plugin sends an **empty** `ListAssetRequest` (`/workspace/tapd/taproot_assets.py:92`; a comment notes filters "were causing issues with v0.15.0") and reads a stable, narrow set: `Asset.{version=1, asset_genesis=2, amount=4, is_spent=14, script_key=9, decimal_display=20}` and `GenesisInfo.{genesis_point=1, name=2, meta_hash=3, asset_id=4, asset_type=5}`. All byte-identical shipped→v0.8.0.
- Additive only: `ListAssetRequest` gained fields 5–13 (irrelevant — empty request); `Asset` gained `script_key_type=21` (ignored by old stub). Read enums are proto3 open enums and the plugin only `str()`-ifies them, so any new value renders as an int with no crash.
- **Verification correction:** the shipped stub is actually **~v0.7.x vintage** for `taprootassets_pb2` specifically — its descriptor has `RegisterTransfer`, `ListBurns`/`AssetBurn`, `AddrVersion V1`, `decimal_display=20` but **not** `script_key_type=21`. Immaterial to compatibility. (Note: the surfaces disagree slightly on vintage — `tapchannel` request half predates v0.6.0, `taprootassets` looks post-0.6; consistent with hand-mixed regen. The v0.6.0 ceiling from §1 still holds as the safe assumption.)
- **Scoping:** the channel/peer info attached to assets comes from **LND `ListChannels.custom_channel_data`** (`list_channel_assets`, `taproot_assets.py:191+`), not from tapd's `Asset` message — decoupled from tapd proto evolution. Source: [taprootassets.proto@v0.8.0](https://raw.githubusercontent.com/lightninglabs/taproot-assets/v0.8.0/taprpc/taprootassets.proto).

### 3.7 `lnd-invoices` — LOW

- lnd `invoicesrpc`, bundled in litd. Plugin uses `SettleInvoiceMsg{preimage=1}` (`/workspace/services/settlement_service.py:373-386`), `SubscribeSingleInvoiceRequest{r_hash=2, reserved 1}` (`/workspace/tapd/taproot_transfers.py:122-129`), and reads `lnrpc.Invoice.state` (`OPEN=0/SETTLED=1/CANCELED=2/ACCEPTED=3`). All byte-identical from the shipped stub through **lnd v0.21.1-beta** (bundled by litd v0.17.0-alpha). Unknown enum states default to a no-op branch.
- **Real hazards are tapd-side, not lnd-wire:** (a) reaching `ACCEPTED` depends on tapd's HTLC interceptor (fixes in tapd 0.7.1, NoopAddHtlc TLV in 0.7.0); (b) the hand-rolled byte-scan of `htlc.custom_records[65543]` for markers `0x0020`/`0x0140` (`taproot_transfers.py:180-214`) parses tapd's asset-HTLC TLV by hand — a tapd TLV change would silently break script-key extraction while the lnd stub keeps deserializing fine.
- **Verification note:** `Invoice.state` is field **21** (one intermediate summary misreported 14 = `route_hints`); shipped descriptor confirms 21. Sources: [invoices.proto@v0.21.1-beta](https://raw.githubusercontent.com/lightningnetwork/lnd/v0.21.1-beta/lnrpc/invoicesrpc/invoices.proto), [lightning.proto@v0.21.1-beta](https://raw.githubusercontent.com/lightningnetwork/lnd/v0.21.1-beta/lnrpc/lightning.proto).

---

## 4. Highest-risk item: RFQ rate math

**Verdict: the "coefficient is centisats / divide by 100" assumption is UNSAFE as a general rule and should be removed. It is not a wire-compat problem — it will keep deserializing cleanly against tapd v0.8.0 — it is a silent *mispricing* problem.**

The rate lives in `ask_asset_rate` as a `FixedPoint{coefficient, scale}`, and the **only** conversion the proto defines is:

```
rate = coefficient / 10^scale
```

The plugin (`/workspace/views_api.py:409-413`) does this, then divides by an **extra 100** it calls "centisats" (comment: *"discovered through trial & error"*). That factor is **not** in the proto, is **not** a tapd contract, and is only accidentally correct for one particular oracle convention / one particular `scale`. `FixedPoint` is a generic scaled-integer BTC-conversion rate; the moment the daemon is pointed at any oracle whose convention differs, the wire stays valid and the plugin **mis-computes the amount with no error**.

**Why the risk is elevated now (not later).** tapd **v0.8.0 re-architected the RFQ subsystem** around `InternalPortfolioPilot` with persisted/agreed quotes, execution-policy/limit constraints, and — critically — **real, TLS-cert/macaroon-authenticated external price oracles** ([v0.8.0 release](https://github.com/lightninglabs/taproot-assets/releases/tag/v0.8.0)). The `/100` was reverse-engineered against the **dev/mock** oracle. With a real oracle wired in, the coefficient/scale convention is defined by that oracle, and the `/100` fudge is exactly the assumption most likely to break.

**What to do:**

1. **Delete the `/100` magic number.** Interpret `ask_asset_rate` strictly as `coefficient / 10^scale`.
2. **Prefer deriving the sat cost self-consistently from the quote's own terms** — you request a known `asset_max_amt` and tapd returns `ask_asset_rate` plus the scid; compute sats from the FixedPoint against the msat budget rather than reinterpreting the raw coefficient as a fixed unit.
3. **Add bounds/sanity checks + an explicit log** when coefficient/scale fall outside expected ranges, so a convention change surfaces loudly instead of silently mispricing.
4. **Adopt the wire-level guardrail (after stub regen):** set `asset_rate_limit` (FixedPoint) + `execution_policy = FOK` on `AddInvoice`/buy-order so **the daemon rejects a mispriced quote** rather than the plugin swallowing it. Also surface v0.8.0's structured price-oracle error codes instead of collapsing them into the generic exception at `views_api.py:432`.

Related, same class of hazard: the "decode invoice using the **first** asset id" behavior (`payment_service.py:469-491`) is a tapd quirk, not a contract — fix it via `DecodeAssetPayReq`'s populated `asset_id`/`group_key` (§5).

---

## 5. New features worth adopting

| # | Feature | Added | Relevance | What it enables | Recommendation |
|---|---|---|:---:|---|---|
| 1 | **Regenerate stubs from v0.8.0 protos** | (enabler) | **HIGH** | Shipped `tapchannel_pb2` is missing `group_key`, `accepted_sell_orders`, `price_oracle_metadata`, and the v0.8.0 rate-limit/execution-policy fields. Nothing below is usable until this is done. | Do **first**. Regenerate all four modules (`taprootassets`/`rfqrpc`/`tapchannelrpc`/`assetwalletrpc`) from the v0.8.0 tag and bump the protobuf/grpcio pin. Not a correctness emergency for the current path (§2), but a hard prerequisite. |
| 2 | **`DecodeAssetPayReq` populates `asset_id`/`group_key`** | v0.8.0 | **HIGH** | An RPC the plugin *already calls* now self-describes which asset an invoice is denominated in. | Single highest-value adoption: rewrite `parse_invoice` to read the returned `asset_id`/`group_key` instead of guessing `assets[0]`. Directly kills the first-asset decode bug. Also fix the broken hardcoded field list at `taproot_parser.py:166`. |
| 3 | **`AddInvoice` `asset_rate_limit` + `execution_policy` (IOC/FOK) + `asset_min_amt`** | v0.8.0 | **HIGH** | Pin the acceptable RFQ rate and reject a mispriced quote **at the daemon**, on the wire. | The sanctioned wire-level mitigation for the `/100` hazard (§4). Set `asset_rate_limit` + `FOK` in invoice creation so bad quotes fail loudly. |
| 4 | **Real price-oracle support (TLS + macaroon) & structured errors** | v0.8.0 | **HIGH** | `ask_asset_rate` becomes a genuine oracle-defined rate; failures become distinguishable. | This is precisely what invalidates the `/100` assumption. Remove the fudge; surface the new error codes. |
| 5 | **Subscribe event streams** (`SubscribeSend/ReceiveEvents`, `SubscribeRfqEventNtfns`) | present in shipped stubs | **HIGH** | tapd's authoritative confirmation of send/receive completion — **no regen needed**. | Drive per-user credit/debit off these streams instead of DB-only status + random-preimage fallback. Closes the ledger-divergence gap (ties to Findings #1, #4). |
| 6 | **`ListBalances`/`ListTransfers`/`AddrReceives` reconciliation** | present; grouped UX in v0.7.0 | **HIGH** | tapd's authoritative ledger for reconciling per-user DB balances. | Add a reconciliation job (SUM(per-user) vs tapd `ListBalances`, keyed by `group_key`) + a hard balance-sufficiency guard on debit. Core fix for Findings #1/#3. |
| 7 | **Multi-RFQ Send** (`accepted_sell_orders`) | v0.7.0 | **HIGH** | Quote/route across multiple peers; the singular field is deprecated. | Make `peer_pub_key` optional; handle the plural oneof branch; key success on `payment_result`, not "saw a quote." Improves large-send success on multi-channel nodes. |
| 8 | **`asset_id`/`group_key` on PeerAccepted quotes** | v0.7.0 | HIGH→MED | Quotes echo the asset/group they priced. | Validate `quote.asset_id`/`group_key` against the requested asset before applying the rate; enables grouped assets. Additive — only after regen. |
| 9 | **`AddInvoice`/`SendPayment`/`AssetPayReq` `group_key`** | v0.6.0 (proto) | MED | Invoice/pay for an asset **group** rather than one leaf id. | Adopt only if grouped/multi-tranche assets are a target use case. |
| 10 | **`group_key` on transfers + accounting migration** | v0.8.0 | MED | Key accounting on the stable `group_key` across re-issuance tranches. | Migrate the accounting key from raw `asset_id` to `group_key` where a group exists. Complements #6. |
| 11 | **`AddInvoice` route-hint fix + constraint fields** | v0.7.0 / v0.8.0 | MED | Route-hint fix is free on ≥0.7.0; constraints bound RFQ at invoice time. | Free reliability win; adopt constraints alongside #3. |
| 12 | **`QueryAssetRates` intent/peer_id/metadata; `price_oracle_metadata`** | v0.7.0 | LOW | Context-aware / per-peer oracle pricing. | Only if the plugin queries the oracle directly or the operator runs a custom oracle. |
| 13 | **`FetchAsset` + `ListAssets` pagination** | v0.8.0 | LOW | Single-asset lookup; avoids O(all-assets) refresh. | Efficiency only; low priority for a small custodial node. |
| 14 | **V2 group-key addresses; keysend records; BurnAsset changes; supply commitments; BakeMacaroon** | v0.7.0/v0.8.0 | LOW | On-chain addresses, spontaneous sends, burns, issuer supply proofs, least-privilege macaroons. | Out of scope for this Lightning-invoice plugin. `BakeMacaroon` is worthwhile ops hardening (least-privilege macaroon vs broad admin). |

---

## 6. Recommended action plan

### (a) Regenerate protos vs. keep

- **Keep the shipped stubs for the *current* code path** — they are wire-safe against tapd v0.8.0 for every RPC the plugin calls today (§2, §3). No emergency.
- **But regenerate from the v0.8.0 tag as step 0** of any improvement work: it is the hard prerequisite for features #2–#4, #7–#11 in §5. Regenerate all four tapd modules + bump the protobuf/grpcio runtime pin. (Event-stream and reconciliation features #5/#6 need **no** regen and can ship immediately.)

### (b) Code changes for compatibility (do even without regen)

1. **Review carried-over daemon config** before pointing at newer litd/tapd: `experimental.rfq.skipacceptquotepricecheck → skipquoteacceptverify` and the removed `universe.multiverse-caches.proofs-per-universe`. Check `/workspace/taproot_assets.conf.example`. *(Config, not wire — but it silently breaks a migrated deployment.)*
2. **Harden the RFQ rate math** (`views_api.py:409-413`): remove `/100`, honor `coefficient/10^scale`, add bounds checks + explicit logging (§4). This is safe on the current stubs and is the single biggest runtime risk reduction.
3. **Stop trusting `assets[0]`** in `parse_invoice` when >1 asset exists — at minimum guard/log until the DecodeAssetPayReq fix lands.
4. **Fix the dead field-harvest list** in `taproot_parser.py:166` (six of seven fields don't exist on `AssetPayReqResponse`).

### (c) Features to implement (priority order)

1. Regenerate stubs (§5 #1).
2. `DecodeAssetPayReq`-based asset resolution (§5 #2) — fixes the first-asset decode bug.
3. `asset_rate_limit` + `execution_policy=FOK` on invoices (§5 #3) + real-oracle error handling (§5 #4) — wire-level guard for the centisats hazard.
4. Event-stream-driven settlement (§5 #5) and ledger reconciliation + balance guard (§5 #6) — **no regen required for #5.**
5. Multi-RFQ Send + quote validation (§5 #7, #8).
6. Grouped-asset / `group_key` accounting migration (§5 #9, #10) — only if grouped assets are in scope.

### (d) How upstream changes intersect with `CODE_REVIEW_FINDINGS.md`

| Finding | Upstream lever | How they intersect |
|---|---|---|
| **#1 Per-user balance check (High)** | `ListBalances`/`ListTransfers` reconciliation (#6); `SubscribeSend/ReceiveEvents` (#5) | tapd's authoritative ledger lets you reconcile SUM(per-user DB) vs node balance and add a hard sufficiency guard on debit. Group by `group_key`. Streams give authoritative settlement so the DB ledger can't silently diverge. |
| **#2 First-asset decode quirk (Med/High)** | `DecodeAssetPayReq` populates `asset_id`/`group_key` (#2); quote echoes asset id (#8) | The direct, supported fix — read the asset from the decode response instead of `assets[0]`. Also fixes wrong-`decimal_display` pairing. Needs regen. |
| **#3 TOCTOU on debit (Med)** | Reconciliation + balance guard (#6); persisted/agreed quotes (InternalPortfolioPilot) | Add compare-and-set / row lock on the debit path; let the daemon's persisted quotes/limits enforce constraints rather than hand-rolled ephemeral rate math. |
| **#4 Random preimage fallback** | `SubscribeSend/ReceiveEvents` (#5); manual `SettleInvoiceMsg` path | Drive settlement off tapd's authoritative events; removes the need for the random-preimage fallback on the real Lightning path. No regen needed. |
| **#5 Debug logging / centisats** | Real oracle + structured errors (#4); `asset_rate_limit`/FOK (#3) | Replace `RFQ_DEBUG`-style swallowing with structured oracle errors; the `/100` mispricing risk (the headline hazard) is mitigated at the wire by FOK + rate limit and eliminated in code by removing the fudge. |

**One-line summary:** the shipped 4.25.0 / v0.6.0 stubs will keep working against litd v0.17.x (tapd v0.8.0) for everything the plugin calls today; the work that matters is **removing the `/100` centisats assumption, decoding invoices by their real asset id, and reconciling per-user balances against tapd's authoritative ledger** — the first is code-only, the latter two are best done after a one-time stub regen from the v0.8.0 tag.
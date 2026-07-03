# Taproot Assets Extension — Code Review Findings

_Date: 2026-07-02 · Reviewer: initial inspection pass_

These are correctness / security observations from a first read of the extension
(`services/`, `tapd/`, `crud/`, `views_api.py`). Severity is my own estimate and
should be confirmed against the intended custodial model.

## Architecture (context)

Cleanly layered LNbits extension (Python / FastAPI) for Taproot Assets over
gRPC to `tapd` / `litd`:

- `views_api.py` — REST endpoints (`/api/v1/taproot/...`), all guarded by `require_admin_key`.
- `services/` — business logic (payment, invoice, settlement, lnurl, transaction, notification).
- `tapd/` — gRPC adapter layer (node, wallet, invoices, payments, parser).
- `crud/` + `db_utils.py` + `migrations.py` — DB with a `transaction()` context manager
  and `@with_transaction` decorator for atomicity.

Strengths: settlement uses a clean strategy pattern; internal transfers are atomic
(credit + debit + status in one DB transaction); idempotency via
`taproot:settled:<hash>` cache + DB status check; LNURL SSRF is defended
(`check_callback_url` on both decoded and callback URLs).

## Findings

### 1. No per-user asset-balance sufficiency check before debiting  — **High**
`TransactionService.record_transaction` does `balance.balance += balance_change`
with no floor, and nothing upstream validates it.
- `InternalPaymentWithSenderStrategy` debits the sender unconditionally
  (`services/settlement_service.py:316`).
- External payments rely on `tapd` enforcing the *shared channel* asset balance,
  but the *per-user* DB balance is tracked separately.

Impact: in a custodial multi-user instance a user can drive their balance negative
and spend assets belonging to other users on the same node. A Bitcoin-routing-balance
check exists (`services/payment_service.py:293`) but there is **no asset-balance check**.

### 2. `parse_invoice` decodes amount using `assets[0]` — **Medium** (revised)
`PaymentService.parse_invoice` grabs `assets[0]` to decode any invoice's amount
(`services/payment_service.py:469-490`), acknowledged in a comment as a tapd quirk.
If assets differ in `decimal_display`, the extracted amount can be misinterpreted —
and that amount is what gets recorded and debited.

> **Correction (2026-07-02, after the v0.8.0 audit):** the original framing —
> "decodes using the *wrong* asset, should decode the *real* one" — was partly wrong.
> A BOLT11 asset invoice is **asset-agnostic**: the payer chooses which asset to pay
> with, so `asset_id` is a *required input* to `DecodeAssetPayReq`, not something the
> invoice reveals (`genesis_info.asset_id` merely echoes the id you supplied). So the
> "guess" is inherent, not a decode bug. The genuine residual issue is narrower:
> **decimal interpretation** — fixed by surfacing `AssetPayReqResponse.decimal_display`
> (now available in v0.8.0). See `V080_CLEANUP_PLAN.md` (parser-decode items + the
> "Not worth it / rejected" section). Severity lowered High→Medium accordingly.

### 3. TOCTOU / race on concurrent payments  — **Medium**
Balance read → modify → write in `record_transaction` has no row lock or
compare-and-set, so two concurrent payments from the same wallet can both pass any
check and double-spend. Compounds #1.

### 4. Random preimage fallback  — **Low/Medium**
`SettlementService._get_or_generate_preimage` (`services/settlement_service.py:831`)
invents a random preimage when none is stored. Harmless for internal transfers
(no real HTLC), but on the Lightning settle path a preimage that doesn't hash to the
payment hash would be an invalid settle.

### 5. Production hygiene  — **Low**
- Verbose `RFQ_DEBUG` / `TAPROOT_ASSETS DEBUG` logging left in, logging full request
  data (`services/payment_service.py`, `services/invoice_service.py`).
- The RFQ `/rate` endpoint hardcodes "mock oracle" assumptions (centisats, fixed
  budget) discovered by trial and error — fragile against a real price oracle
  (`views_api.py:308-437`).

## Suggested next steps
- Confirm the intended custodial accounting model, then add an asset-balance guard +
  atomic compare-and-set on the debit path (fixes #1 and #3 together).
- Decode invoice amounts against the *invoice's* asset, not `assets[0]` (#2).
- Gate debug logging behind a config flag before release (#5).

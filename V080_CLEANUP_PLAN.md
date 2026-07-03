# v0.8.0 Code Cleanup Opportunities

## TL;DR
The regenerated v0.8.0 stubs expose richer `AssetPayReqResponse`, `AddInvoiceRequest`, `AddAssetBuyOrderRequest`, and `Asset` messages, which let us delete guessed/dead field lists, fix the channel-asset decimals and RFQ rate bugs, drop a redundant gRPC round-trip, and (optionally) adopt group-key accounting. There are **23 actionable items**: 9 low-risk code-only quick wins, 9 correctness/guardrail changes that need node testing or config, and 5 larger group-key/accounting steps.

**By category:** dead-code 4 · fix 4 · simplify 6 · feature-adopt 5 · accounting 4

---

## Priority 1 — do these (high value, code-only, low risk)

### Delete the 6-of-7 dead field list in `decode_asset_pay_req`  `dead-code` · effort:small · risk:low · code-only
- **File:** `tapd/taproot_parser.py:166-172`
- **Now:** Loops a hardcoded `['asset_id','asset_amount','payment_addr','payment_hash','timestamp','expiry','description']` guarded by `hasattr`. On the v0.8.0 stub only `asset_amount` exists, so 6 names are always False and `result` only ever contains `asset_amount`. The rich dict the docstring implies is never produced.
- **v0.8.0 lever:** `AssetPayReqResponse` = {asset_amount(1), decimal_display(2), asset_group(3), genesis_info(4), pay_req(5)}. `payment_hash/timestamp/expiry/description/payment_addr` moved into embedded `lnrpc.PayReq` (f5); `asset_id` into `GenesisInfo.asset_id` (f4).
- **Change:** Drop the guessed list; set `result['asset_amount'] = response.asset_amount` directly. Do not resurrect the flat names — they never populate.
- **Verify note:** Sole consumer `payment_service.parse_invoice:488-489` reads only `asset_amount`; `payment_hash/description/expiry/timestamp` are independently sourced from bolt11. Pure dead code.

### Fix channel-asset `decimal_display` — read the authoritative Asset field, not fragile JSON  `fix` · effort:small · risk:low · code-only
- **File:** `tapd/taproot_assets.py:168`
- **Now:** Line 168 overwrites the gRPC-derived `decimal_display` (from Asset field 20, set at L119) with `channel.get('decimal_display', 0)` scraped from `custom_channel_data` JSON — which is 0 whenever tapd omits the key. Direct cause of the known wrong-decimals bug for channel assets.
- **v0.8.0 lever:** `Asset.decimal_display` (field 20) from ListAssets is authoritative and already merged into `asset_map` by asset_id.
- **Change:** `asset_with_channel['decimal_display'] = base_asset.get('decimal_display', channel.get('decimal_display', 0))` — prefer the Asset field, use JSON only as CHANNEL_ONLY fallback. Optionally add `'decimal_display': 0` to the synthetic CHANNEL_ONLY dict (L141-146).
- **Verify note:** Confirmed L168 unconditional overwrite; base_asset carries the field-20 value for real assets, lacks the key only for synthetic CHANNEL_ONLY. Safe — decimal_display is a genesis-level property field 20 authoritatively reports.

### Make the JSON `decimal_display` extraction fallback-only (consolidate source of truth)  `dead-code` · effort:trivial · risk:low · code-only
- **File:** `tapd/taproot_assets.py:241,296`
- **Now:** Parses `decimal_display` from `custom_channel_data` JSON in both branches; today this is the live primary source feeding L168.
- **v0.8.0 lever:** ListAssets `Asset.decimal_display` (field 20) is now authoritative.
- **Change:** Folded into the fix above — keep the JSON extraction ONLY as the CHANNEL_ONLY fallback. Do NOT delete it (it is the sole decimal source for assets absent from ListAssets). No second independently-derived value.
- **Verify note:** ADJUSTED — not truly "dead" until the L168 fix lands; "drop entirely" is unsafe (loses CHANNEL_ONLY decimals). Subsumed by the fix above; land together.

### Remove the always-true `decimal_display` presence guard on Asset  `simplify` · effort:trivial · risk:low · code-only
- **File:** `tapd/taproot_assets.py:104-107`
- **Now:** `if hasattr(asset,'decimal_display') and asset.decimal_display:` — with v0.8.0 stubs `hasattr` is always True and a submessage's `bool()` is always True even when unset, so the guard never guards.
- **v0.8.0 lever:** `Asset.decimal_display` (field 20, DecimalDisplay) is always present; returns default 0 when unset.
- **Change:** Direct read `decimal_display = asset.decimal_display.decimal_display` (0 when unset). Use `asset.HasField('decimal_display')` if a true set/unset distinction is ever needed.
- **Verify note:** Confirmed empirically on the stub: both conditions always True; direct read is behavior-identical.

### Surface `decimal_display` from `decode_asset_pay_req` for correct display precision  `feature-adopt` · effort:small · risk:low · code-only
- **File:** `tapd/taproot_parser.py:164-174`
- **Now:** Returns only the raw int `asset_amount` (cast to float at `payment_service.py:489`); no scale surfaced, so UIs/logs can't render true precision.
- **v0.8.0 lever:** `AssetPayReqResponse.decimal_display.decimal_display` (uint32); human value = `asset_amount / 10^decimal_display`.
- **Change:** Add `result['decimal_display'] = response.decimal_display.decimal_display`. Keep `asset_amount` raw for the payment path (payments transact in integer units — do NOT pre-divide).
- **Verify note:** CONFIRMED; purely additive (no consumer yet, value latent). Same edit as the dead-field deletion above.

### Remove the ignored `amount` query parameter on `/rate`  `dead-code` · effort:trivial · risk:low · code-only
- **File:** `views_api.py:312`
- **Now:** `amount: int = Query(1, description="...ignored, always uses 1")` — never read; `STANDARD_REQUEST_AMOUNT` is derived only from asset decimals (L360-365) and the returned `amount` (L420) is that value, not the param.
- **v0.8.0 lever:** n/a (dead parameter surfaced by the rate-math review).
- **Change:** Delete the parameter. `Query` import stays (used at L35/37/253).
- **Verify note:** Confirmed dead; FastAPI ignores unknown query params, so existing callers passing `?amount` are unaffected.

### Demote RFQ_DEBUG INFO/WARNING logs to debug  `simplify` · effort:small · risk:low · code-only
- **File:** `tapd/taproot_payments.py:72-263` (+ `services/payment_service.py`)
- **Now:** ~20 lines in taproot_payments.py (72-75,143-145,151,166-170,197,203,261-263) and ~12 in payment_service.py (63-70,82,276-303,366-371) log `RFQ_DEBUG: ...` at INFO/WARNING per payment, including full channel-balance dumps in loops (284/369).
- **v0.8.0 lever:** n/a (logging hygiene).
- **Change:** Switch to `log_debug` or gate behind a single debug flag.
- **Verify note:** Confirmed all cited lines at INFO/WARNING; no v0.8.0 dependency.

### Delete/downgrade the `TAPROOT_ASSETS DEBUG` block logged at INFO on every invoice  `simplify` · effort:trivial · risk:low · code-only
- **File:** `services/invoice_service.py:55-65`
- **Now:** Ten `logger.info("TAPROOT_ASSETS DEBUG: ...")` lines (56-65) dump user_id/wallet_id/all request fields, duplicating L53; L122 logs the full `invoice_result` (incl. payment_request) at INFO.
- **v0.8.0 lever:** n/a (logging hygiene).
- **Change:** Delete 55-65 (or collapse to one `logger.debug`); downgrade L122 to `logger.debug` and drop the full-object dump.
- **Verify note:** ADJUSTED — 10 INFO lines, not 11 as originally stated; cleanup otherwise valid.

### Downgrade per-invoice step-trace INFO in `create_asset_invoice`  `simplify` · effort:trivial · risk:low · code-only
- **File:** `tapd/taproot_invoices.py:47,55,61,100,107,138`
- **Now:** Many `logger.info` step traces per call: payment_hash (107), quote id/scid (100, dead once the buy order is removed), unit conversion (61), decimal lookup (55).
- **v0.8.0 lever:** n/a (logging hygiene).
- **Change:** Downgrade to `logger.debug` (or delete the ones tied to the removed buy order/conversion). Keep at most one INFO summary.
- **Verify note:** Confirmed all cited lines are INFO step traces.

---

## Priority 2 — worth doing (correctness/guardrails, may need node testing or config)

### Drop the magic `/100` "centisats" divisor; read rate strictly as `coefficient/10^scale`  `fix` · effort:medium · risk:high · needs-node-test
- **File:** `views_api.py:389-413`
- **Now:** Computes `cost_in_centisats = coefficient/10**scale` (L409) then `cost_in_sats = cost_in_centisats/100` (L413). The comment admits the `/100` was found by "trial & error." It only "works" because the mock oracle returns scale=0; on a real v0.8.0 quote the magnitude is carried in `scale`, so the hardcoded `/100` yields a 100x-wrong rate.
- **v0.8.0 lever:** `FixedPoint` = {coefficient, scale}; the ONLY defined conversion is `coefficient/10^scale` (rfq.proto:96-127).
- **Change:** Delete the `/100` step, the centisats framing (L389-406,411-412), and the `cost_in_centisats` var. NOTE (ADJUSTED): `ask_asset_rate` is asset-units-per-BTC (rfq.proto:185,329), NOT sats-per-display-unit — so after computing `coefficient/10^scale` you must INVERT (sats/unit ≈ 1e8/rate) and scale by decimals; do not emit it directly as the endpoint's sats output. `coefficient` is a proto string but `float()` already handles it.
- **Verify note:** ADJUSTED — the `/100` removal is verified and unfounded, but the original "treat as asset→BTC rate directly" replacement was wrong (unit is asset/BTC); invert + scale by decimals. Risk bumped to high; must be validated against a real tapd quote.

### Fix the base-unit vs display-unit mismatch between buy order and AddInvoice  `fix` · effort:small · risk:high · needs-node-test
- **File:** `tapd/taproot_invoices.py:71,115`
- **Now:** `asset_max_amt` = `asset_amount_base_units` (display × 10^decimals, L71) but `AddInvoiceRequest.asset_amount` = raw `asset_amount` (display, L115). For any asset with `decimal_display>0` the quote ceiling and the invoiced amount differ by 10^decimals.
- **v0.8.0 lever:** `Asset.decimal_display` (field 20) makes the correct unit unambiguous; AddInvoice negotiates against `asset_amount` itself.
- **Change:** Pick one canonical unit for both call sites. If the buy order is removed (below), resolve deliberately whether `AddInvoice.asset_amount` expects base or display units. At minimum, stop feeding base units to one path and display units to the other.
- **Verify note:** CONFIRMED latent inconsistency affecting invoiced amounts; high risk — resolve intentionally, ideally alongside the buy-order removal.

### Extend `decode_asset_pay_req` to surface `genesis_info` / `pay_req` / `asset_group`  `feature-adopt` · effort:small · risk:low · needs-node-test
- **File:** `tapd/taproot_parser.py:164-174`
- **Now:** Builds the dict only from the legacy flat list; the authoritative data now lives in `genesis_info` (real asset identity) and `pay_req` (embedded `lnrpc.PayReq`: destination/payment_hash/expiry/description/num_msat), none extracted.
- **v0.8.0 lever:** `AssetPayReqResponse.genesis_info(4)`, `pay_req(5)`, `decimal_display(2)`, `asset_group(3)`.
- **Change:** Surface `genesis_info.asset_id`, the embedded `pay_req` sub-message fields, and `decimal_display`. Enabling change for the peer-selection fix below.
- **Verify note:** CONFIRMED; `pay_req` is a real `lnrpc.PayReq`. Do NOT use `genesis_info.asset_id` to "discover" the invoice asset — see rejected items; it only echoes the asset_id you supplied.

### Source `ParsedInvoice.destination` from `pay_req.destination` so peer auto-selection works  `fix` · effort:small · risk:low · needs-node-test
- **File:** `services/payment_service.py:307-349`
- **Now:** Smart peer selection matches `parsed_invoice.destination` against each channel's `peer_pubkey`, but `destination` comes from bolt11 `payee` (L509-511), present only when the invoice carries an explicit `n` field — normally absent, so the exact-match branch (323-333) is dead and it always falls through to "use any available channel."
- **v0.8.0 lever:** `AssetPayReqResponse.pay_req.destination` — lnd always recovers the payee pubkey from the invoice signature.
- **Change:** Populate `ParsedInvoice.destination` from `pay_req.destination` (via the decode above) instead of bolt11 payee, so the correct asset channel is selected for standard invoices.
- **Verify note:** CONFIRMED against bolt11 v2.1.1 — `payee` comes only from the `n` tag (no signature recovery), so the branch is dead in the common case. Depends on the decode-enrichment item above.

### Remove the redundant manual `AddAssetBuyOrder` pre-step  `dead-code` · effort:medium · risk:medium · needs-node-test
- **File:** `tapd/taproot_invoices.py:67-100,150-151`
- **Now:** `create_asset_invoice` does a full `AddAssetBuyOrder` round-trip (68-82), validates (88-94), extracts `selected_quote/quote_id/quote_scid` (97-100) — which are ONLY logged (L100) and never referenced again. The quote actually used comes from `AddInvoice.accepted_buy_quote` (L150), and even that is never read by `invoice_service.py`.
- **v0.8.0 lever:** tapchannel `AddInvoice` negotiates the RFQ buy quote itself and exposes execution_policy/asset_rate_limit/asset_min_amt directly; `AddInvoiceRequest` has NO quote_id field, so a pre-negotiated quote can't be handed to it anyway.
- **Change:** Delete L67-100; rely on `AddInvoice` for negotiation and surface the no-channel/no-quote error from the AddInvoice call (L143). Removes one gRPC round-trip and lets the `rfq_pb2`/`rfq_pb2_grpc` imports (L12-13) be dropped.
- **Verify note:** CONFIRMED via grep — the three vars are used only by the logger; only residual value is fail-fast on no-channel, which AddInvoice still reports. Risk medium (buy order currently doubles as early error surface).

### Remove the hand-rolled display→base-unit conversion (+ its extra `list_assets` fetch)  `simplify` · effort:small · risk:medium · needs-node-test
- **File:** `tapd/taproot_invoices.py:49-61,71`
- **Now:** Every invoice creation calls `list_assets()` to look up `decimal_display` (49-56) then computes `asset_amount_base_units = asset_amount * 10**decimals` (L60) — used at exactly one place, `asset_max_amt` on the buy order (L71).
- **v0.8.0 lever:** With AddInvoice owning RFQ negotiation, no pre-computed base-unit maximum is needed.
- **Change:** Remove L49-61 together with the buy-order removal above; eliminates a per-invoice asset-list round-trip and the power-of-ten math.
- **Verify note:** CONFIRMED; strictly contingent on removing the buy order. Land as one change.

### Guard the `/rate` buy order with `asset_rate_limit` + `execution_policy`  `feature-adopt` · effort:medium · risk:medium · needs-node-test
- **File:** `views_api.py:370-382`
- **Now:** `AddAssetBuyOrderRequest` is built with only asset_specifier/asset_max_amt/expiry/timeout/peer_pub_key; whatever `accepted_quote` the oracle returns is used unconditionally (L381-382) — no rate ceiling, no fill control.
- **v0.8.0 lever:** `AddAssetBuyOrderRequest` gained `asset_rate_limit` (FixedPoint, f9), `execution_policy` (IOC=0/FOK=1, f10), `asset_min_amt` (f8).
- **Change:** Populate `asset_rate_limit` from a configured bound and set `execution_policy=FOK` so out-of-band prices are rejected server-side. NOTE: for BUY orders `asset_rate_limit` is the MINIMUM acceptable rate (asset-units-per-BTC), so a price ceiling is a rate FLOOR — invert the framing when building the FixedPoint. (The taproot_invoices buy order is instead removed above; apply guards to `AddInvoiceRequest` there — see next item.)
- **Verify note:** CONFIRMED levers exist and gap is real; rate rejection surfaces as RATE_BOUND_MISS. Overlaps with the buy-order removal — see Sequencing.

### Optionally set `asset_rate_limit`/`execution_policy`/`asset_min_amt` on `AddInvoiceRequest`  `feature-adopt` · effort:medium · risk:medium · needs-config
- **File:** `tapd/taproot_invoices.py:113-116`
- **Now:** `AddInvoiceRequest` is built with only `asset_id` and `asset_amount`; accepts whatever rate the daemon negotiates, no cap/min/policy.
- **v0.8.0 lever:** `AddInvoiceRequest.asset_min_amt(9)`, `asset_rate_limit(10, FixedPoint)`, `execution_policy(11, IOC=0/FOK=1)`.
- **Change:** Opt-in: set `execution_policy` explicitly and populate `asset_rate_limit` from a configurable max-rate (`rfq_pb2.FixedPoint`, `coefficient/10^scale`). Daemon defaults are otherwise sane — this is the replacement guardrail once the manual buy order is removed.
- **Verify note:** CONFIRMED field numbers/semantics; correctly opt-in (needs-config), not a strict cleanup.

### Re-validate the `10^decimals` request-amount inflation after the rate fix  `simplify` · effort:medium · risk:medium · needs-node-test
- **File:** `views_api.py:357-367`
- **Now:** Distrusting the returned rate, the code inflates the request to `STANDARD_REQUEST_AMOUNT = 10**asset_decimals` base units and calls it a "FIXED BUDGET" quirk (comments L318-322,357-359,389-406) — a workaround coupled to the wrong `/100` interpretation.
- **v0.8.0 lever:** `Asset.decimal_display` (f20) + strict `FixedPoint = coefficient/10^scale` mean the per-unit price no longer needs reverse-engineering.
- **Change:** After the strict-rate fix lands, re-validate whether the inflation is still needed; if the rate is per-base-unit, request a single base unit and scale via `decimal_display`. Drop the "FIXED BUDGET" comments if they no longer hold.
- **Verify note:** ADJUSTED — inherently contingent/soft; strictly a follow-up to the `/100` fix, settleable only by node testing. Keep as follow-up, not standalone.

---

## Priority 3 — larger / optional (accounting migration, feature adoption)

### Expose `group_key` on the tapd Asset dict (foundational)  `feature-adopt` · effort:small · risk:low · code-only
- **File:** `tapd/taproot_assets.py:103-120` (covers the 109-120 finding too)
- **Now:** The per-asset dict exposes only asset_id/name/type/etc.; `asset.asset_group` is ignored and `group_key` is surfaced nowhere (grep: 0 non-stub references). Grouped/reissued tranches are treated as unrelated.
- **v0.8.0 lever:** `Asset.asset_group` (field 11, `AssetGroup{raw_group_key, tweaked_group_key}`).
- **Change:** In the `assets.append({...})` block add `"group_key": asset.asset_group.tweaked_group_key.hex() if asset.HasField('asset_group') else None`. Carry it through the channel-asset copy path (L150-168) and the synthetic CHANNEL_ONLY dict (L141-146). Nothing else in the group-key story is possible until this lands.
- **Verify note:** CONFIRMED (consolidates the two duplicate group-key findings). Small, code-only, low-risk enabler.

### Add a group-level fallback to `list_assets` balance enrichment  `accounting` · effort:small · risk:low · code-only
- **File:** `services/asset_service.py:67-79`
- **Now:** `wallet_balances = {balance.asset_id: balance}` and each asset's `user_balance` is looked up by asset_id (L75-77), defaulting to 0 on miss. A re-issued tranche shows `user_balance=0` even when the group is held under another tranche's asset_id.
- **v0.8.0 lever:** `group_key` on the asset dict (item above) lets enrichment fall back to a group-level roll-up.
- **Change:** Build a secondary index by `group_key`; on an asset_id miss, sum balances sharing the asset's group_key. Display-only; needs no migration.
- **Verify note:** CONFIRMED; possible immediately after group_key exposure. Caveat: only rolls up siblings whose asset_ids appear in the current tapd asset list — best-effort until group_key is persisted (below).

### Add `group_key` to the `asset_transactions` ledger + models  `accounting` · effort:large · risk:medium · needs-node-test
- **File:** `migrations.py:147-159` (+ `models.py:81-89,92-102`)
- **Now:** Rows store `asset_id` with no `group_key`, so history/reporting can't roll up sibling tranches. `AssetTransaction`/`AssetBalance` models likewise lack the field.
- **v0.8.0 lever:** `group_key` from `Asset.asset_group` recorded per row enables cross-tranche aggregation.
- **Change:** Add nullable `group_key` columns to both tables and the Pydantic models. Lower risk than the balance re-key (append-only, no UNIQUE to change) — can carry group_key for reporting first. Still needs a migration + tapd-driven backfill.
- **Verify note:** CONFIRMED; the two nullable columns + two model fields are small-medium — "large" is driven by the historical backfill.

### Re-key `asset_balances` on group_key (gated)  `accounting` · effort:large · risk:high · needs-node-test
- **File:** `migrations.py:113-123`
- **Now:** `UNIQUE(wallet_id, asset_id)`, no group_key. Two tranches of one fungible group get separate rows and can never be aggregated or spent interchangeably.
- **v0.8.0 lever:** `Asset.asset_group.tweaked_group_key` is shared by all tranches; key/aggregate accounting on it.
- **Change:** New migration (m008) adding a nullable `group_key` column + index; effective key = `COALESCE(group_key, asset_id)` so ungrouped assets/collectibles still work. HONEST COST: schema migration, relaxing the UNIQUE constraint, and a tapd-driven asset_id→group_key backfill. Gate behind demonstrated multi-tranche usage; do not attempt before group_key exposure.
- **Verify note:** CONFIRMED; effort large / risk high appropriate.

### Re-key `TransactionService` balance lookup/update on the effective key  `accounting` · effort:medium · risk:medium · needs-node-test
- **File:** `services/transaction_service.py:83-115`
- **Now:** `record_transaction` reads via `get_asset_balance(wallet_id, asset_id)` (L83, keyed on asset_id at 122-145) and updates `WHERE wallet_id AND asset_id` (L94-98). A debit against tranche B misses an equal fungible balance held under tranche A.
- **v0.8.0 lever:** `group_key` (once persisted) lets the predicate target the group.
- **Change:** Once group_key is persisted, change the lookup + UPDATE predicate to key on `group_key when present else asset_id`. The code half of the re-key.
- **Verify note:** CONFIRMED; strictly downstream of the schema work — must not land before it or the WHERE clause references a nonexistent column.

---

## Not worth it / rejected
- **parse_invoice guesses asset_id from `assets[0]`; `genesis_info.asset_id` gives the real one** — REFUTED. A BOLT11 asset invoice is asset-agnostic; the payer chooses the asset, so `asset_id`/`group_key` is a REQUIRED, mutually-exclusive INPUT to DecodeAssetPayReq. `genesis_info.asset_id` merely resolves/echoes the asset_id you already supplied (`assets[0]`); it does not discover an intrinsic invoice asset. The guess is inherent.
- **parse_invoice does a redundant second bolt11 decode the RPC can replace** — REFUTED as framed (same reason: the RPC can't reveal "the invoice's real asset"; you must supply one). The only valid sub-point (pull `pay_req` fields to drop the extra `bolt11.decode`) is already covered by the P2 decode-enrichment item; the "fix the guess" premise is false.
- **Manual multi-asset channel/peer scan reducible via `group_key`** — REFUTED. `SendPaymentRequest.group_key` (f7) selects which ASSET tranches are eligible (mutually exclusive with asset_id), NOT which channel/peer. Peer selection is governed by `peer_pubkey`; the scan disambiguates multiple channels of the same asset, which group_key cannot do.
- **Thread new `group_key`/`rfq_id` into `SendPaymentRequest`** — REFUTED. Its purpose was to enable the refuted item above; `group_key` is mutually exclusive with the always-set `asset_id` (would produce an invalid request tapd rejects), and the item itself concedes `rfq_id` is unusable (quote negotiated inline). Dead/incorrect plumbing with no valid consumer.

## Sequencing
- **`decode_asset_pay_req` (`tapd/taproot_parser.py:164-174`):** the dead-field deletion (P1), `decimal_display` surfacing (P1), and `genesis_info`/`pay_req` enrichment (P2) are all the SAME edit — do them as one. The peer-selection fix (`payment_service.py`) consumes the enrichment; land it immediately after.
- **`taproot_assets.py` decimals:** the guard removal (104-107), channel-asset fix (168), and JSON fallback consolidation (241/296) are one coherent edit — land together.
- **`taproot_assets.py` group_key:** the exposure item is foundational for the balance-enrichment fallback and the entire accounting chain; must land first.
- **`taproot_invoices.py` invoice creation:** removing the manual buy order (67-100), removing the conversion + `list_assets` fetch (49-61), resolving the base/display unit mismatch (71/115), the `AddInvoiceRequest` guards (113-116), and the log downgrades all touch the same function — land as one change. **Conflict:** the buy-order removal supersedes the "guard the buy order" item *in taproot_invoices* — resolve by removing the manual buy order and applying guards to `AddInvoiceRequest` instead. (The separate `/rate` buy-order guard in `views_api.py` stands.)
- **`views_api.py` rate math:** the `/100` fix and the `10^decimals` inflation re-validation are coupled — do the `/100` fix first, then re-validate the inflation against a real quote. The `amount`-param removal is independent and trivial.
- **Accounting chain (P3):** group_key exposure → balance-enrichment fallback (no migration) → `asset_transactions` column (append-only) → `asset_balances` re-key (gated on multi-tranche usage) → `TransactionService` re-key (after schema). Each strictly downstream of the previous.
- **Logging downgrades** (`taproot_payments.py`, `invoice_service.py`, `taproot_invoices.py`) are independent and can batch anytime.
---

## Appendix — group-key accounting explained (plain English)

**The two IDs.** Every Taproot Assets *minting event* produces a unique `asset_id`
(a hash of that genesis). An issuer who mints *more of the same fungible asset* later
creates a new **tranche** — a **new `asset_id`** that shares the original **`group_key`**.
So `group_key` = "this is all the same currency"; `asset_id` = "this specific batch".
At the node/Lightning level, tranches in a group are **fungible** (spend interchangeably).

**Example.** A USD stablecoin issuer:
- genesis 1,000,000 units → `asset_id=AAAA…`, `group_key=GGGG…`
- later mints 500,000 more → `asset_id=BBBB…`, **same** `group_key=GGGG…`

**What the plugin does today.** Accounts on `asset_id` (`asset_balances`
`UNIQUE(wallet_id, asset_id)`; `TransactionService` looks up/updates
`WHERE wallet_id AND asset_id`). A user holding both tranches gets two unrelated rows:

| wallet | asset_id | balance |
|---|---|---|
| alice | AAAA… | 100 |
| alice | BBBB… | 50 |

She really has 150 fungible units. Symptoms: UI shows two "assets"; and once a per-user
balance check exists (finding #1), a 120-unit send against `AAAA` wrongly fails as
"insufficient" even though the node can route it from the combined 150.

**The fix.** Account on the *effective key* = `COALESCE(group_key, asset_id)` so tranches
roll up. **Why it's large:** a schema migration (add `group_key`, relax the UNIQUE
constraint) + a tapd-driven backfill of historical `asset_id → group_key` + a code re-key,
in strict order. **Why it's gated:** for single-tranche assets `group_key`↔`asset_id` is
1:1, so it changes nothing — only take on the migration risk once you actually hold/issue
multi-tranche grouped assets. The cheap precursors (expose `group_key`, display-only
roll-up) are worth doing early. **Caveat:** grouped *collectibles* (NFT-like) are NOT
fungible — keep those on `asset_id`; `COALESCE` is correct only for fungible groups.

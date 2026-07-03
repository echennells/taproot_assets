# Testing the Taproot Assets extension

This extension is validated against the **lightning-dev-env** regtest stack
(`~/blah/lightning-dev-env` — Docker Compose: bitcoind + 2× litd + lnd + LNbits, plus a
GitHub Actions version matrix). See that repo's handoff for full topology/credentials.

## Quick start

```bash
cd ~/blah/lightning-dev-env
./bootstrap-with-taproot-assets.sh   # nodes, wallets, sat + 50k-unit asset channel, extensions
./test-suite.sh                      # 20-test smoke suite
source lnbits_keys.env               # API keys / user IDs / JWTs for curl
```

LNbits UIs: `localhost:5001..5004` (admin / password123). The taproot_assets UI is at
`http://localhost:5002/taproot_assets/` (litd-2) and `:5001` (litd-1).

## Version notes (important)

| | Test env default (litd v0.16.1-alpha) | This branch's stubs |
|---|---|---|
| tapd | v0.7.1 | **v0.8.0** |
| lnd | v0.20.1-beta | **v0.21.0-beta** |

The regenerated stubs are **forward-compatible** with the older daemon for everything this
plugin calls (all newly-read response fields exist since ≈v0.6.0; no v0.8.0-only field is
*set*). Recommended: run the suite against **both**
- the env default (v0.16.1) — proves the bump works against the current deployment target, and
- `LITD_IMAGE=lightninglabs/lightning-terminal:v0.17.0-alpha` (+ matching lnd v0.21.x) — matches the stubs exactly.

If production will stay on litd v0.16.1 for now, the v0.8.0 stubs still work; only regenerate
back to v0.7.1 if you want an exact match.

## Targeted checks for this branch's changes

Beyond `./test-suite.sh` passing, verify the specific fixes:

### 1. Extension loads + migration m008 runs
After bootstrap, check the lnbits-1/2 logs for a clean extension start and that
`asset_balances` / `asset_transactions` gained a nullable `group_key` column (m008). No
`IntegrityError` on the first asset payment (regression guard for the UNIQUE-constraint /
orphan-adopt fix).

### 2. RFQ `/rate` math — exact expected value
Mock oracle = 100,000 asset units/BTC. New formula:
`sats_per_base_unit = 1e8 / 100000 = 1000`, then `× 10**decimal_display`.

```bash
curl -sk -H "X-Api-Key: $LNBITS_1_ADMIN_KEY" \
  http://localhost:5001/api/v1/taproot/rate/$ASSET_ID | jq
```
Expected `rate_per_unit` = **1000 × 10^decimal_display** sats per display unit
(e.g. dd=0 → 1000; dd=3 → 1,000,000). The old code always returned ~1000 regardless of
decimals — so this differs iff the asset has `decimal_display > 0`. Confirm the new value
matches the oracle's intent for a decimals>0 asset; that's the sign-off on removing `/100`.

### 3. `decimal_display` correctness (the channel-asset bug)
`GET /api/v1/taproot/listassets` — the channel asset's `decimal_display` must equal the
minted asset's genesis value, not `0`. (Mint with a non-zero decimal display to exercise it.)

### 4. asset_amount base-vs-display units — the DEFERRED question
This env can finally settle it. Mint an asset with **decimal_display = 3**, then:
1. Create an asset invoice in lnbits-2 for `amount = 2` (display units).
2. Pay it from lnbits-4 (sats → asset via RFQ).
3. Check lnbits-2's received asset balance.

- If lnbits-2 shows **2.000** (2000 base units) → tapd wants display units at `AddInvoice`
  and the current code is correct → no change needed.
- If it shows **0.002** (2 base units) → tapd wants **base** units → apply the deferred
  unit-conversion fix (see `V080_CLEANUP_PLAN.md` / `V080_UPGRADE_STATUS.md`) and the whole
  internal unit convention needs reconciling.

### 5. Group-key accounting (needs a grouped asset)
The env's default mint is **ungrouped**, so it only confirms ungrouped balances still work
(a regression guard). To exercise aggregation, mint a **grouped** asset (`--new_grouped_asset`)
with **two tranches**, receive some of each into one LNbits wallet, and confirm the wallet
shows a single **summed** balance (not two separate rows). The DB-level semantics are already
validated against SQLite; this is the end-to-end confirmation.

### 6. Canonical RFQ flow
The `test-suite.sh` sats→asset RFQ test (lnd-rfq-payer → litd-1 → asset channel → litd-2)
must pass on both litd versions.

## CI

`.github/workflows/test-version-matrix.yml` in the dev-env repo runs the suite across
`version-matrix.json` sets (`stable`, `bleeding-edge`, `legacy`). To validate this branch in
CI, point the matrix's LNbits extension source at this branch of
`echennells/taproot_assets` and run `./run-matrix-tests.sh --set stable`.

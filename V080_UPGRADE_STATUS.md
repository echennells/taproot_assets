# tapd v0.8.0 Upgrade — Status & Resume Guide

_Last updated: 2026-07-02. Start here to resume this work._

## What was done this session

1. **Bumped the vendored gRPC dependency to upstream tapd `v0.8.0` / lnd `v0.21.0-beta`**
   (was ≈ tapd v0.6.0). Regenerated both archives:
   - `tapd_grpc_files.tar.gz` — now also ships `tapcommon_pb2.py` (new shared proto in v0.8.0).
   - `lnd_grpc_files.tar.gz`.
   - Generated with the **protobuf 4.25** runtime (portable; verified to import on protobuf
     4.25 → 7.x), so it's a drop-in for the existing deployment.
2. **Verified the bump is drop-in** — every RPC/message/field the plugin reads *and* writes
   still exists at the same number; all stub classes and message constructions import and
   execute. **No plugin code changes were required** for the upgrade itself.
3. **Documented** the compatibility analysis and a code-cleanup plan (see doc map).

## Current repo state (uncommitted)

```
 M README.md                 # notes the upstream versions the stubs track
 M lnd_grpc_files.tar.gz      # regenerated (lnd v0.21.0-beta protos)
 M tapd_grpc_files.tar.gz     # regenerated (tapd v0.8.0 protos + tapcommon)
?? CODE_REVIEW_FINDINGS.md    # pre-existing bugs found in first review
?? UPSTREAM_COMPAT_ROADMAP.md # version pin + compat analysis
?? V080_CLEANUP_PLAN.md       # the actionable cleanup list (24 items)
?? V080_UPGRADE_STATUS.md     # this file
```

**Update:** the cleanups have now been implemented too (13 source files changed — see the
Implementation log at the bottom). Still not done: nothing committed; no live-node smoke
test run; m008 migration not yet run against a populated DB.

## Document map

| File | What it's for |
|---|---|
| **`V080_UPGRADE_STATUS.md`** | This index — current state + next steps. |
| **`V080_CLEANUP_PLAN.md`** | The action list: 24 verified cleanups in 3 priority tiers, with `file:line`, the v0.8.0 lever, the change, and a verification note. Includes a plain-English **group-key accounting** appendix. |
| **`UPSTREAM_COMPAT_ROADMAP.md`** | How the shipped version was pinned, the litd/tapd/lnd matrix, per-RPC-surface compatibility, and the RFQ-rate risk. |
| **`CODE_REVIEW_FINDINGS.md`** | 5 pre-existing correctness/security findings from the first read (finding #2 has a correction after the v0.8.0 audit). |

## Verified vs. still needs a live node

- **Verified here (import/message level):** the dependency bump; all field/RPC/stub-class
  usage; message construction for read + write paths.
- **NOT verified (needs real litd v0.17.0-alpha / tapd v0.8.0):** end-to-end create-invoice
  and pay-invoice flows; anything in `V080_CLEANUP_PLAN.md` marked `needs-node-test`
  (especially the RFQ `/100` rate fix).

## Recommended next steps

1. **Smoke-test the bump** against a real litd v0.17.0-alpha node (create + pay an asset
   invoice) before committing. This is the one gap the local verification can't cover.
2. **Land Priority 1 cleanups** (`V080_CLEANUP_PLAN.md`) — all code-only, low-risk. The two
   that are real bug fixes: the dead field list in `taproot_parser.py:166`, and the
   `decimal_display` overwrite in `taproot_assets.py:168`.
3. **Priority 2** (correctness/guardrails) — do the RFQ `/100` fix + `asset_rate_limit`/FOK
   guards *with* node testing.
4. **Priority 3** (group-key accounting) — larger migration; gated on actually holding
   multi-tranche assets (see the appendix in the cleanup plan).
5. Consider bumping the plugin version in `config.json` + a `RELEASE_NOTES.md` entry when
   shipping.

## How to regenerate the stubs again (for the next upstream bump)

1. Toolchain: `uv venv --python 3.12` + `pip install grpcio-tools==1.62.3` (emits
   **protobuf 4.25** gencode with **no** `runtime_version` guard → loads on protobuf 4.25–7.x).
   Newer grpcio-tools emit a hard version guard that breaks older runtimes — avoid unless
   intentionally bumping the runtime.
2. Fetch protos for the target tag: tapd `taprpc/{taprootassets,tapcommon}.proto`,
   `taprpc/rfqrpc/rfq.proto`, `taprpc/tapchannelrpc/tapchannel.proto`,
   `taprpc/assetwalletrpc/assetwallet.proto`; lnd (version from tapd's `go.mod`)
   `lnrpc/lightning.proto`, `lnrpc/routerrpc/router.proto`, `lnrpc/invoicesrpc/invoices.proto`.
3. `protoc` with a single `-I` root laid out so imports resolve (rfq under `rfqrpc/`,
   router under `routerrpc/`, lightning at root, etc.).
4. Rewrite every cross-module import to absolute `lnbits.wallets.{tapd,lnd}_grpc_files.*`
   paths (map by module basename). **tapd modules keep their subdirs; lnd modules are
   FLATTENED** into `lnd_grpc_files/` (router_pb2/invoices_pb2 live flat).
5. Package: match the originals — do **not** include `lnbits/__init__.py` or
   `lnbits/wallets/__init__.py` (would clobber real LNbits on extract); keep the
   `__init__.py` inside each `*_grpc_files` dir + tapd subdirs.
6. Verify: extract into a fake `lnbits` tree and import all modules + the plugin's exact
   symbol/field surface before shipping.

---

## Implementation log (2026-07-02) — cleanups applied

All items from `V080_CLEANUP_PLAN.md` were implemented **except** two money-path items
deliberately deferred for live-node validation (see below). Changed files:
`tapd/taproot_parser.py`, `tapd/taproot_assets.py`, `tapd/taproot_invoices.py`,
`tapd/taproot_payments.py`, `services/payment_service.py`, `services/invoice_service.py`,
`services/asset_service.py`, `services/transaction_service.py`,
`services/settlement_service.py`, `services/notification_service.py`,
`crud/__init__.py`, `models.py`, `migrations.py`, `views_api.py`.

### Done
- **Parser**: `decode_asset_pay_req` rewritten to read real v0.8.0 `AssetPayReqResponse`
  fields (`asset_amount`, `decimal_display`, `asset_group`→group_key, `genesis_info`,
  embedded `pay_req`); dead field list removed.
- **parse_invoice**: surfaces `decimal_display`; sources `destination` from
  `pay_req.destination` (fixes dead peer auto-select branch); `ParsedInvoice` gained
  `decimal_display`.
- **taproot_assets**: always-true decimal guard fixed; authoritative `Asset.decimal_display`
  no longer overwritten by channel JSON (JSON is fallback-only); `group_key` exposed on
  the asset dict (+ CHANNEL_ONLY + channel-copy paths).
- **Invoice creation**: redundant manual `AddAssetBuyOrder` pre-step + its conversion +
  extra `list_assets` fetch + `rfq` imports removed; per-invoice INFO traces → debug.
- **/rate**: `/100` "centisats" hack replaced with the documented asset→BTC conversion
  (`sats_per_base_unit = 1e8·10^scale/coefficient`, ×`10^decimals`); ignored `amount`
  param removed; coefficient≤0 guard added.
- **Logging**: `RFQ_DEBUG` / `TAPROOT_ASSETS DEBUG` INFO/WARNING → debug.
- **Group-key accounting**: migration **m008** adds nullable `group_key` to
  `asset_balances` + `asset_transactions` (+ indexes); models carry `group_key`;
  `TransactionService` keys balances on the effective key `COALESCE(group_key, asset_id)`
  (lookup by group_key when set, update by primary key); best-effort resolver
  `AssetService.get_group_key_for_asset`; group_key threaded through all settlement
  record/credit/debit paths; `list_assets` and all balance read endpoints group-aware.

### Deferred (need a live node — do NOT ship blind)
- **asset_amount base-vs-display unit consistency**: tapd RPCs use base units, but the
  invoice path passes display units to `AddInvoice.asset_amount` and the DB stores/credits
  display units. Fixing requires one consistent internal unit convention + conversion at
  every tapd boundary + a decision about existing stored balances. Left unchanged.
- **`asset_rate_limit` + `execution_policy=FOK` guards** on AddInvoice / the /rate buy
  order: valuable mispricing protection but needs a chosen policy + oracle testing.

### Verification done
- All changed files byte-compile.
- Protobuf field access exercised against the real v0.8.0 stubs (full + empty responses,
  grouped + ungrouped assets).
- Adversarial multi-agent review of the diff: found 4 regressions (all "read path returns
  0 for grouped assets" from the new `group_key IS NULL` filter) — **all fixed**; a focused
  re-review confirmed the fixes and found no double-count.
- **Accounting exercised against a real SQLite database** (migration DDL + record/lookup
  logic). This caught a crash bug static review missed: the legacy
  `UNIQUE(wallet_id, asset_id)` constraint (m005) collides with the multi-row-per-asset
  design — if an asset is recorded once before its group_key resolves and again after, the
  second write raised `IntegrityError`. **Fixed** by having `record_transaction` *adopt* an
  existing orphan row into the group instead of inserting a duplicate (also self-heals the
  split, so no destructive migration to drop the UNIQUE constraint is required).

### Known limitations / follow-ups
- **Backfill**: pre-existing balance/transaction rows keep `group_key = NULL` and stay
  keyed on asset_id until a tapd-driven `asset_id → group_key` backfill is run. Forward
  behavior is correct; grouped assets recorded before m008 won't aggregate until backfilled.
- **Multi-tranche display**: when a user holds multiple tranches (distinct asset_ids, same
  group) each shown as its own row, every row displays the full group total. No computed
  total is wrong (UI reads per-row, never sums), but consider deduping display by effective
  key if surfaced.
- **Not yet run**: end-to-end smoke test against live litd v0.17.0-alpha, and a real DB
  migration run (m008) on a populated database.

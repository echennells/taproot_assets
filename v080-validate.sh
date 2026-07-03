#!/usr/bin/env bash
# v080-validate.sh — validate the tapd v0.8.0 taproot_assets changes against the
# lightning-dev-env regtest stack. Run on the HOST (where Docker + the stack live),
# AFTER `./bootstrap-with-taproot-assets.sh`.
#
#   bash v080-validate.sh
#
# It writes results next to this script (i.e. into the taproot_assets repo, which is
# mounted into the Claude session as /workspace) so Claude can read them directly.
#
# Overrides (env vars): LDE_DIR (default ~/blah/lightning-dev-env), OUT_DIR,
#   L1_KEY / L2_KEY / L4_KEY (LNbits admin keys), ASSET_ID, INV_AMT (default 2).
#
# IMPORTANT: the lnbits containers must be running THIS branch of the extension
# (local checkout mounted, or this branch installed) for the results to mean anything.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LDE_DIR="${LDE_DIR:-$HOME/blah/lightning-dev-env}"
OUT_DIR="${OUT_DIR:-$SCRIPT_DIR}"
OUT="$OUT_DIR/taproot_v080_results.md"
INV_AMT="${INV_AMT:-2}"
: > "$OUT"
say(){ printf '%b\n' "$*" | tee -a "$OUT"; }
hr(){ say "\n---\n"; }

say "# Taproot Assets v0.8.0 validation results"
say "_generated $(date -u +%FT%TZ) on host \`$(hostname)\`_  ·  dev-env: \`$LDE_DIR\`"

for b in curl jq; do command -v "$b" >/dev/null || { say "**MISSING dependency: \`$b\`** — install it and re-run."; exit 2; }; done

# --- load keys ---
if [ -f "$LDE_DIR/lnbits_keys.env" ]; then set -a; . "$LDE_DIR/lnbits_keys.env"; set +a; say "- sourced \`lnbits_keys.env\`"
else say "**\`$LDE_DIR/lnbits_keys.env\` not found — run \`./bootstrap-with-taproot-assets.sh\` first.**"; fi

say "\n## 0. Discovered key/env variables (regtest dev creds — safe to show)"
say '```'; env | grep -iE 'LNBITS|ADMIN|INVOICE|WALLET|USER|ASSET|KEY|LNURL' | sort | tee -a "$OUT"; say '```'
say "_If a key below is empty, find its real name above and re-run with e.g. \`L2_KEY=... bash v080-validate.sh\`._"

pick(){ for v in "$@"; do [ -n "${!v:-}" ] && { printf '%s' "${!v}"; return; }; done; }
L1_KEY="${L1_KEY:-$(pick LNBITS_1_ADMIN_KEY LNBITS1_ADMIN_KEY NODE1_ADMIN_KEY LNBITS_1_ADMINKEY ADMIN_KEY_1 LNBITS_1_KEY)}"
L2_KEY="${L2_KEY:-$(pick LNBITS_2_ADMIN_KEY LNBITS2_ADMIN_KEY NODE2_ADMIN_KEY LNBITS_2_ADMINKEY ADMIN_KEY_2 LNBITS_2_KEY)}"
L4_KEY="${L4_KEY:-$(pick LNBITS_4_ADMIN_KEY LNBITS4_ADMIN_KEY NODE4_ADMIN_KEY LNBITS_4_ADMINKEY ADMIN_KEY_4 LNBITS_4_KEY)}"

B2="http://localhost:5002"; B4="http://localhost:5004"; TAP="/api/v1/taproot"
GET(){  curl -s -H "X-Api-Key: $2" "$1"; }
POST(){ curl -s -H "X-Api-Key: $2" -H "Content-Type: application/json" -d "$3" "$1"; }

say "- resolved keys: L2=$([ -n "$L2_KEY" ] && echo set || echo MISSING)  L4=$([ -n "$L4_KEY" ] && echo set || echo MISSING)"

# ============================================================
hr; say "## 1. Extension health + fix #3 (group_key / decimal_display exposed)"
ASSETS_JSON="$(GET "$B2$TAP/listassets" "$L2_KEY")"
say '```json'; { echo "$ASSETS_JSON" | jq '.[0:3]' 2>/dev/null || echo "$ASSETS_JSON"; } | tee -a "$OUT"; say '```'
ASSET_ID="${ASSET_ID:-$(echo "$ASSETS_JSON" | jq -r '.[0].asset_id // empty' 2>/dev/null)}"
DECIMALS="$(echo "$ASSETS_JSON" | jq -r --arg a "$ASSET_ID" 'map(select(.asset_id==$a))[0].decimal_display // 0' 2>/dev/null)"
GROUPKEY="$(echo "$ASSETS_JSON" | jq -r --arg a "$ASSET_ID" 'map(select(.asset_id==$a))[0].group_key // "null"' 2>/dev/null)"
say "- asset_id: \`$ASSET_ID\`"
say "- **decimal_display=\`$DECIMALS\`**  **group_key=\`$GROUPKEY\`**  (both fields must be PRESENT — that's fix #3; group_key is null for an ungrouped asset, which is expected)"

# ============================================================
hr; say "## 2. /rate math (fix: expected = 1000 × 10^decimal_display; old code always ~1000)"
RATE_JSON="$(GET "$B2$TAP/rate/$ASSET_ID" "$L2_KEY")"
say '```json'; { echo "$RATE_JSON" | jq . 2>/dev/null || echo "$RATE_JSON"; } | tee -a "$OUT"; say '```'
RPU="$(echo "$RATE_JSON" | jq -r '.rate_per_unit // empty' 2>/dev/null)"
EXP="$(awk -v d="${DECIMALS:-0}" 'BEGIN{printf "%.0f", 1000*(10^d)}')"
say "- reported rate_per_unit = **${RPU:-none}**   expected (oracle 100k/BTC) = **$EXP**"
if [ "${DECIMALS:-0}" = "0" ]; then
  say "- ⚠️ decimals=0 → new and old formulas both yield ~1000, so this can't distinguish the fix. **Re-mint a decimals>0 asset to truly validate.**"
fi

# ============================================================
hr; say "## 3. End-to-end: create asset invoice (lnbits-2, MY code) → pay sats (lnbits-4, RFQ)"
BAL_BEFORE="$(GET "$B2$TAP/asset-balance/$ASSET_ID" "$L2_KEY" | jq -r '.balance // 0' 2>/dev/null)"
say "- lnbits-2 asset balance before: **$BAL_BEFORE**"
say "- creating asset invoice for amount=**$INV_AMT** (UI sends display units)"
INV_JSON="$(POST "$B2$TAP/invoice" "$L2_KEY" "$(jq -nc --arg a "$ASSET_ID" --argjson amt "$INV_AMT" '{asset_id:$a,amount:$amt}')")"
say '```json'; { echo "$INV_JSON" | jq . 2>/dev/null || echo "$INV_JSON"; } | tee -a "$OUT"; say '```'
PR="$(echo "$INV_JSON" | jq -r '.payment_request // empty' 2>/dev/null)"
BAL_AFTER="$BAL_BEFORE"
if [ -z "$PR" ]; then
  say "- **Invoice creation FAILED** — this exercises the rewritten create_asset_invoice; see JSON above + §5 logs."
else
  say "- paying bolt11 from lnbits-4 (sats → asset via RFQ route rfq-payer→litd-1→litd-2)"
  PAY_JSON="$(POST "$B4/api/v1/payments" "$L4_KEY" "$(jq -nc --arg pr "$PR" '{out:true,bolt11:$pr}')")"
  say '```json'; { echo "$PAY_JSON" | jq '{payment_hash,checking_id,status,fee,pending}' 2>/dev/null || echo "$PAY_JSON"; } | tee -a "$OUT"; say '```'
  say "- polling lnbits-2 asset balance (settlement is async)…"
  for i in $(seq 1 10); do
    sleep 3
    BAL_AFTER="$(GET "$B2$TAP/asset-balance/$ASSET_ID" "$L2_KEY" | jq -r '.balance // 0' 2>/dev/null)"
    [ "$BAL_AFTER" != "$BAL_BEFORE" ] && break
  done
  say "- lnbits-2 asset balance after: **$BAL_AFTER**  (delta **$((BAL_AFTER-BAL_BEFORE))**, intended $INV_AMT)"
fi

# ============================================================
hr; say "## 4. asset_amount base-vs-display (the DEFERRED question) — needs a decimals>0 asset"
say "The LNbits DB delta above is whatever my code credited (invoice.asset_amount). The real"
say "test is the **on-channel** movement: open Lightning Terminal for litd-2 (https://localhost:8444,"
say "pw \`password\`) or run tapcli, and compare the asset channel balance change to the intended"
say "amount ($INV_AMT display units, decimals=$DECIMALS):"
say "- moved **$INV_AMT×10^$DECIMALS** base units on-channel → current code is correct, no change."
say "- moved only **$INV_AMT** base units → tapd wants base units → apply the deferred conversion."
say "_(Meaningless at decimals=0; re-mint a decimals=3 asset + channel to settle this.)_"

# ============================================================
hr; say "## 5. Error / regression scan (lnbits + litd logs, last 30m)"
DC="docker compose"; docker compose version >/dev/null 2>&1 || DC="docker-compose"
say '```'
if command -v docker >/dev/null; then
  ( cd "$LDE_DIR" 2>/dev/null && $DC logs --since 30m 2>/dev/null \
      | grep -iE "traceback|integrityerror|group_key|m008|no such column|taproot_assets.*(error|fail)|settlement|Insufficient" \
      | tail -80 ) | tee -a "$OUT" || say "(could not read compose logs from $LDE_DIR)"
else
  say "(docker not on PATH; run: cd $LDE_DIR && $DC logs | grep -iE 'traceback|integrityerror|group_key|no such column')"
fi
say '```'

# ============================================================
hr; say "## Summary"
say "| check | result |"
say "|---|---|"
say "| asset decimals / group_key exposed | decimals=$DECIMALS, group_key=$GROUPKEY |"
say "| /rate reported vs expected | ${RPU:-none} vs $EXP |"
say "| invoice create | $([ -n "${PR:-}" ] && echo OK || echo FAILED) |"
say "| e2e asset balance delta | $BAL_BEFORE → $BAL_AFTER |"
say "\n**Results: \`$OUT\`** (also visible to Claude via the mounted repo)."
printf '\n\033[1;32mDONE — results written to %s\033[0m\n' "$OUT"

#!/bin/sh
# Every CI step at once, the same in CI and on this machine: run it before each push (#193).
# The Rust reader is built first (the addon test reads its frames with it); then every other
# step runs at the same time, its checks and tests among them. Each step's output, time and result is printed when
# all have ended; exit 1 if any failed.
# Usage: sh tests/run_all.sh [group]   (lua5.1, luacheck, cargo, swiftc, jq and gzip on PATH)
# With a group (rust, addon, harness, rest) only that group's steps run. CI runs them all at once.
# `rust` checks the Rust reader (format, lint, its tests); `addon` builds it, for the steps that
# run it (the addon's row read back, the probe's floor rows, the HelloLink spike, the release checks).
cd "$(dirname "$0")/.." || exit 1
GROUP=${1:-}
T=$(mktemp -d "${TMPDIR:-/tmp}/helloforever-ci.XXXXXX") || { echo "run_all: no temporary folder" >&2; exit 1; }
[ -n "$T" ] && [ -d "$T" ] || { echo "run_all: no temporary folder" >&2; exit 1; }
trap 'rm -rf "$T"' EXIT
trap 'exit 130' INT TERM
mkdir -p "$T/addons" "$T/strip" "$T/row" || exit 1
# The game's Lua is 5.1. LuaJIT passes code that the game refuses (`goto`), so it does not stand in.
lua5.1 -e 'assert(not jit and _VERSION == "Lua 5.1")' 2>/dev/null || { echo "run_all: needs the real Lua 5.1 as lua5.1 (docs/code-standards.md, This machine)" >&2; exit 1; }
n=0
step() {   # step <group> <name> <command>: runs in the background; writes <n>.done with its exit code and seconds
    [ -z "$GROUP" ] || [ "$GROUP" = "$1" ] || return 0
    shift
    n=$((n + 1))
    printf '%s\n' "$1" > "$T/$n.name"
    ( start=$(date +%s); sh -c "$2" > "$T/$n.log" 2>&1; echo "$? $(( $(date +%s) - start ))" > "$T/$n.done" ) &
}
step addon "The Rust reader: build" "cd reader && cargo build --release --locked -q"
wait    # the addon test below needs the binary
if [ "$n" = 1 ]; then
    [ "$(cut -d' ' -f1 "$T/1.done" 2>/dev/null)" = 0 ] || { cat "$T/1.log"; echo "run_all: the Rust reader did not build" >&2; exit 1; }
fi
# The lint (in a target folder of its own, so that it does not wait for the tests' build) runs
# while the tests run: the reader's workspace, then tools/diagnostics/record-tools (its own
# workspace, in the same target folder). 32 test threads: most of the processes program's tests
# wait on real limits and use little processor, so one thread a core made it the sum of their
# waits divided by four on CI; with 32 it is its slowest test (about 12 s).
step rust "The Rust reader: format, lint, tests (group addon builds the release)" \
    "cd reader && cargo fmt --check && { ( export CARGO_TARGET_DIR=\$PWD/target/clippy; cargo clippy --workspace --all-targets --locked -q -- -D warnings && cd ../tools/diagnostics/record-tools && cargo clippy --all-targets --locked -q -- -D warnings ) & lint=\$!; RUST_TEST_THREADS=32 cargo test --locked -q --no-fail-fast; tests=\$?; wait \$lint && [ \$tests = 0 ]; }"
step harness "Unit tests (fight ids, envelope, freshness, quest states)" "lua5.1 tests/id_freshness.lua"
step harness "The auction-house depth (#368)" "lua5.1 tests/auction_test.lua"
step harness "The realm's calendar (#466)" "lua5.1 tests/calendar_test.lua"
step harness "Each merchant's whole list (#478)" "lua5.1 tests/merchant_test.lua"
step harness "The sheet and the auras a fight was pulled with (#489)" "lua5.1 tests/sheet_context_test.lua"
step harness "HelloTrade: commands, the lifecycle table, mail and sell, the channel (#414)" "lua5.1 tests/hellotrade_test.lua"
step harness "HelloTrade: cases after the main file, on its test double (#483, #485)" "lua5.1 tests/hellotrade_more_test.lua"
step harness "HelloTrade 0.4.3: each mail's money by its own header (#501)" "lua5.1 tests/hellotrade_mail_test.lua"
step harness "HelloTrade 0.4.3: a person's Accept, the settle time, an expired mail alike (#507)" "lua5.1 tests/hellotrade_mail2_test.lua"
step harness "HelloTrade 0.4.4: buy ID QTY MAX upto (#506)" "lua5.1 tests/hellotrade_upto_test.lua"
step harness "HelloTrade 0.4.6: hover, what the mouse is over" "lua5.1 tests/hellotrade_hover_test.lua"
step harness "HelloTrade 0.4.7: price ITEM, a commodity's lowest price from fresh rows" "lua5.1 tests/hellotrade_price_test.lua"
step harness "HelloTrade 0.4.10: bags, the bag slots and their bags" "lua5.1 tests/hellotrade_bags_test.lua"
step harness "HelloTrade 0.4.11: a log to time a search's results" "lua5.1 tests/hellotrade_searchlog_test.lua"
step harness "HelloTrade 0.4.12: empty SLOT and bag ITEM SLOT, replacing a bag" "lua5.1 tests/hellotrade_swap_test.lua"
step harness "HelloTrade 0.4.13: post a piece that is not a commodity" "lua5.1 tests/hellotrade_post_test.lua"
step harness "HelloTrade 0.4.14: keys ITEM, the item keys of the pieces in the bags" "lua5.1 tests/hellotrade_keys_test.lua"
step harness "HelloTrade 0.4.15: mail stops when the bags fill; mail item ID, mail first N" "lua5.1 tests/hellotrade_mail4_test.lua"
step harness "HelloTrade 0.4.44: the mail left message (one a command, none after a close, its bytes)" "lua5.1 tests/hellotrade_mailleft_test.lua"
step harness "HelloTrade 0.4.46: mail list, a row for each mail before any take; mail kind K" "lua5.1 tests/hellotrade_maillist_test.lua"
step harness "HelloTrade 0.4.17: ownkeys ITEM, the item keys of the own auctions" "lua5.1 tests/hellotrade_ownkeys_test.lua"
step harness "HelloTrade 0.4.20: an invoice message for each auction-house mail taken" "lua5.1 tests/hellotrade_invoice_test.lua"
step harness "HelloTrade 0.4.22: a taken item's row before the mail command ends" "lua5.1 tests/hellotrade_mail_rows_test.lua"
step harness "HelloTrade 0.4.23: the mail command counts the inbox once the client has sent it" "lua5.1 tests/hellotrade_inbox_test.lua"
step harness "HelloTrade 0.4.25: a gear-form search of a commodity is refused" "lua5.1 tests/hellotrade_gearcommodity_test.lua"
step harness "HelloTrade 0.4.26: send, vendor and sell by item key" "lua5.1 tests/hellotrade_send_test.lua"
step harness "HelloTrade 0.4.32: destroy one stack by item key, count and GUID" "lua5.1 tests/hellotrade_destroy_test.lua"
step harness "HelloTrade 0.4.34: mail item finds a mail with no header link by its attachments" "lua5.1 tests/hellotrade_mailitem_test.lua"
step harness "HelloTrade 0.4.35: mail asks the client to check the inbox when no update came" "lua5.1 tests/hellotrade_checkinbox_test.lua"
step harness "HelloTrade 0.4.36: the house open and the channel's events after it in the log" "lua5.1 tests/hellotrade_openlog_test.lua"
step harness "HelloTrade 0.4.37: a mail ends noanswer at the first take with no effect; the mailbox open and close in the log" "lua5.1 tests/hellotrade_mailstop_test.lua"
step harness "HelloTrade 0.4.39: the next take waits for all of the last take's units" "lua5.1 tests/hellotrade_mailsplit_test.lua"
step harness "HelloTrade 0.4.43: the trade strip's gossip byte (format 3)" "lua5.1 tests/hellotrade_gossip_test.lua"
step harness "HelloTrade 0.4.45: the trade strip's panels byte (format 4)" "lua5.1 tests/hellotrade_panels_test.lua"
step harness "HelloTrade: the contract tables (docs/specs/414-contract.tsv, 414-limits.tsv) against the code" "lua5.1 tests/hellotrade_contract_test.lua"
step harness "HelloTrade 0.4.31: each owned update logged with its times" "lua5.1 tests/hellotrade_ownedlog_test.lua"
step harness "HelloTrade 0.4.50: owned ends at its whole answer, else at its 10 s (#837)" "lua5.1 tests/hellotrade_ownedend_test.lua"
step harness "HelloTrade 0.4.41: each listing row and each bid in the log" "lua5.1 tests/hellotrade_listlog_test.lua"
step harness "HelloTrade 0.4.30: search and price end at their item's results update" "lua5.1 tests/hellotrade_searchfast_test.lua"
step harness "HelloTrade 0.4.29: search and price send their query once the client holds the item's data" "lua5.1 tests/hellotrade_searchkey_test.lua"
step harness "HelloTrade 0.4.9: the scan's chunks with trader mode off" "lua5.1 tests/hellotrade_scanoff_test.lua"
step harness "HelloTrade 0.4.5: mail with the Accept hook refused (secure environment)" "lua5.1 tests/hellotrade_mail3_test.lua"
step harness "HelloTrade 0.4.0: search a commodity, bag (414 section 15)" "lua5.1 tests/hellotrade_040_test.lua"
step harness "HelloCast 0.1.0: keys that cast one spell on one unit, the hold and the generation (#685)" "lua5.1 tests/hellocast_test.lua"
step harness "HelloTrade: the trade strip's bytes and squares against tests/vectors/trade (#414)" "lua5.1 tests/hellotrade_strip_test.lua"
step harness "Mock-client harness" "lua5.1 tests/fights_harness_v4.lua ./HelloForever '$T/sv1.lua' '$T/truth1.json'"
step harness "Mock-client harness, with the extra reset sections" "lua5.1 tests/fights_harness_more.lua ./HelloForever '$T/sv2.lua' '$T/truth2.json'"
step harness "Mock-client harness, with the assistant's sections" "lua5.1 tests/assist_harness.lua ./HelloForever '$T/sv3.lua' '$T/truth3.json'"
step rest "AI-SDLC adoption (controls present and wired)" "sh .github/ai_sdlc_adoption.sh"
step rest "AI-SDLC review status (pending before a review)" "sh tests/ai_sdlc_review_status_test.sh"
step rest "The test lock of a fix branch: the root's tests and the reader's (the workflow's step and the edit hook)" "sh tests/locked_tests_test.sh"
step rest "Hard rule 12: the Bash hook denies a code file write by sed, perl, a redirect or tee" "sh tests/code_edit_gate_test.sh"
step addon "HelloLink spike (a tool's text reaches the addon through a slot)" "reader/target/release/hellolink install '$T/addons' --slots 3 >/dev/null && lua5.1 tests/hellolink_test.lua '$T/addons'"
step rest "HelloLink's API probe (/hlink probe api)" "lua5.1 tests/hellolink_probe_test.lua"
step rest "HelloLink's API probe: errors (secret, long)" "lua5.1 tests/hellolink_probe_errors_test.lua"
step rest "HelloLink's paint probe (/hlink probe paint: secrets straight to squares and bars)" "lua5.1 tests/hellolink_paint_test.lua"
step rest "HelloLink's where probe (/hlink probe where: the client's map pins, the nearest creature and object)" "lua5.1 tests/hellolink_where_test.lua"
step rest "HelloLink's minimap probe (/hlink probe minimap: the marks by point, name and place)" "lua5.1 tests/hellolink_minimap_test.lua"
step rest "HelloLink's waypoint from outside (#799: the client's own pin and arrow, what clears it, the answer)" "lua5.1 tests/hellolink_way_test.lua"
step rest "HelloLink's learnt recipes, saved for a reader (#833: learnt, not learnt and unread apart; what is never written)" "lua5.1 tests/hellolink_recipes_test.lua"
step rest "HelloLink's aura probe (/hlink probe aura: the client's own aura container, its buttons and bars)" "lua5.1 tests/hellolink_aura_test.lua"
step rest "HelloLink's aura area (#719: cells the client fills, the marker, object 32's manifest)" "lua5.1 tests/hellolink_auraarea_test.lua"
step rest "HelloLink's object 30, the fight records (#449: the share with the carousel, the directory, the latency budget)" "lua5.1 tests/hellolink_fights_test.lua"
step addon "HelloLink commands (/hlink send, /hlink probe depth, its floor rows read by the Rust reader)" "lua5.1 tests/hellolink_strip_test.lua '$T/strip'"
step addon "Live-state strip, format 3 (the addon's row, read by the Rust reader)" "lua5.1 tests/strip1_addon_test.lua '$T/row'"
step addon "Live-state strip, its picture over a run and its memory a second" "lua5.1 tests/strip_perf_test.lua"
step rest "The assistant's way in (what HelloLink takes from the slot file's assist part)" "lua5.1 tests/hellolink_assist_test.lua"
step rest "The capture tool's rules (#409: swiftc -D STRIP_RULES_TEST, the tool's control, saver and checks)" "swiftc -parse-as-library -swift-version 5 -D STRIP_RULES_TEST tools/strip_capture.swift tests/strip_capture_rules_test.swift -o '$T/strip_rules' && '$T/strip_rules'"
step rest "The regression gate's live tools, offline (installed-vs-main.sh, live-features.pl)" "sh tests/diagnostics_test.sh"
step rest "The reader that CI built: which build is taken, and nothing in place when a check fails (tools/reader-artifact.sh)" "sh tests/reader_artifact_test.sh"
step rest "The feature register is whole: every verb, section, route and command has a row; its tests run (docs/FEATURES.md)" "lua5.1 tests/features_gate.lua"
step rest "Every add-on file is good Lua 5.1, the game's Lua" "find HelloForever HelloLink HelloTrade HelloCast -name '*.lua' > '$T/lua' && [ -s '$T/lua' ] && lua5.1 -e 'for f in io.lines() do assert(loadfile(f)) end' < '$T/lua'"
step rest "Lint" "luacheck HelloForever HelloLink HelloTrade HelloCast tests"
step addon "Release checks (versions agree, changelog entry, TOC files exist)" "reader/target/release/hellolink package --check --no-tests"
wait
failed=0
i=1
while [ "$i" -le "$n" ]; do
    # a step that left no result failed, whatever the step before it did
    code=missing secs=?
    [ -s "$T/$i.done" ] && read -r code secs < "$T/$i.done"
    if [ "$code" = 0 ]; then mark=ok; else mark="FAILED (exit $code)"; failed=$((failed + 1)); fi
    printf '\n=== %s: %s (%s s)\n' "$(cat "$T/$i.name")" "$mark" "$secs"
    if [ "$code" = 0 ]; then tail -n 3 "$T/$i.log"; else cat "$T/$i.log"; fi
    i=$((i + 1))
done
printf '\n== %d steps%s, %d failed\n' "$n" "${GROUP:+ of group $GROUP}" "$failed"
[ "$failed" = 0 ]

#!/bin/sh
# The regression gate's own live tools (docs/FEATURES.md, X-installed and X-live), offline:
#   installed-vs-main.sh against add-on folders built from HEAD, then changed one way at a time;
#   live-features.pl's verdict on a trading log (ht rows), with no reader (READER on a closed port).
# Each case names what it proves; a case that fails prints its output. Exit 0 only when every case passed.
# Usage: sh tests/diagnostics_test.sh   (git, perl, curl; no game, no network)
repo=$(cd "$(dirname "$0")/.." && pwd) || exit 1
T=$(mktemp -d "${TMPDIR:-/tmp}/diag-test.XXXXXX") || exit 1
mkdir "$T/tmp" || exit 1
TMPDIR=$T/tmp; export TMPDIR   # the tools' own scratch folders go inside $T too
unset HT_LOG SINCE REF http_proxy HTTP_PROXY https_proxy HTTPS_PROXY all_proxy ALL_PROXY   # nothing from the caller
server=
trap '[ -n "$server" ] && kill "$server" 2>/dev/null; rm -rf "$T"' EXIT
trap 'exit 130' INT TERM   # dash runs no EXIT trap on a signal it does not handle
n=0 bad=0
check() {   # check <name> <wanted exit> <wanted text (grep -E), or ""> <command...>
    name=$1 want=$2 text=$3; shift 3
    n=$((n + 1))
    "$@" > "$T/out" 2>&1; got=$?
    if [ "$got" -ne "$want" ] || { [ -n "$text" ] && ! grep -Eq "$text" "$T/out"; }; then
        bad=$((bad + 1)); echo "FAIL $name: exit $got (want $want), text /$text/"; sed 's/^/    /' "$T/out"
    fi
}

# ---- installed-vs-main.sh ----
ivm="$repo/tools/diagnostics/installed-vs-main.sh"
addons=$(git -C "$repo" ls-tree --name-only HEAD | while IFS= read -r d; do
    [ -n "$(git -C "$repo" ls-tree --name-only HEAD -- "$d/$d.toc")" ] && echo "$d"; done)
[ -n "$addons" ] || { echo "FAIL no add-on folder in HEAD"; exit 1; }
fresh() {   # a clean install of HEAD's add-ons in $T/AddOns and a reader built from HEAD in $T/reader
    rm -rf "$T/AddOns" "$T/reader"; mkdir -p "$T/AddOns" "$T/reader"
    # shellcheck disable=SC2086
    git -C "$repo" archive HEAD $addons | tar -x -C "$T/AddOns" || exit 1
    find "$T/AddOns" -name '*.md' -exec rm {} +   # as the package (`hellolink package`: the .toc and its files)
    git -C "$repo" rev-parse HEAD > "$T/reader/VERSION"
}
first=$(echo "$addons" | head -1)
toc="$T/AddOns/$first/$first.toc"
fresh
check "an install equal to HEAD is GREEN" 0 "^GREEN $first " env REF=HEAD sh "$ivm" "$T/AddOns" "$T/reader"
lua=$(cd "$T/AddOns/$first" && find . -name '*.lua' | head -1); lua=${lua#./}
fresh; /usr/bin/perl -0pi -e 's/.\z/ /s' "$T/AddOns/$first/$lua"   # the last byte replaced: same length
check "a changed byte of the same length is RED" 1 "^RED $first: .*differs: .*$lua" env REF=HEAD sh "$ivm" "$T/AddOns" "$T/reader"
fresh; : > "$T/AddOns/$first/stray.lua"
check "an extra file is RED" 1 "^RED $first: .*\+stray.lua" env REF=HEAD sh "$ivm" "$T/AddOns" "$T/reader"
fresh; rm "$toc"
check "a missing file is RED" 1 "^RED $first: .*-$first.toc" env REF=HEAD sh "$ivm" "$T/AddOns" "$T/reader"
fresh; rm -rf "${T:?}/AddOns/$first"
check "a missing add-on is RED" 1 "^RED $first: not installed" env REF=HEAD sh "$ivm" "$T/AddOns" "$T/reader"
fresh; : > "$T/AddOns/$first/.DS_Store"
check "Finder's .DS_Store is left out" 0 "^GREEN $first " env REF=HEAD sh "$ivm" "$T/AddOns" "$T/reader"
fresh; echo 0000000000000000000000000000000000000000 > "$T/reader/VERSION"
check "a reader from an unknown commit is RED" 1 "^RED reader 0000000: not in this checkout" env REF=HEAD sh "$ivm" "$T/AddOns" "$T/reader"
fresh; rm "$T/reader/VERSION"
check "a reader with no VERSION is RED" 1 "^RED reader: no VERSION" env REF=HEAD sh "$ivm" "$T/AddOns" "$T/reader"
check "no add-on folder: the check cannot run" 2 "^ERROR no folder" env REF=HEAD sh "$ivm" "$T/none" "$T/reader"

# ---- live-features.pl: the ht rows by docs/specs/414-contract.md (results reused) ----
lf="$repo/tools/diagnostics/live-features.pl"
now=$(date +%s); old=$((now - 7200)); since=$((now - 3600))
log() {   # log <t> <seq> <verb and arguments> <result JSON value>
    printf '{"t":%s,"seq":%s,"line":"/ht %s %s"}\n{"t":%s,"seq":%s,"result":%s}\n' "$1" "$2" "$2" "$3" "$1" "$2" "$4"
}
{
    log "$now" 1 "cancel" '"none"'
    log "$now" 2 "cached 2589" '"none"'
    log "$now" 3 "ownkeys 2589" '"noanswer"'
    log "$now" 4 "ping" 'null'
    log "$now" 5 "owned" '"noanswer"'
    log "$old" 6 "bags" '"ok"'
    log "$old" 7 "keys 2589" '"ok"'
    log "$now" 8 "keys 2589" '"failed"'
    log "$old" 9 "send 1 100" '"ok"'
    log "$now" 10 "send 1 100" '"noanswer"'
} > "$T/ht.jsonl"
live() { env HT_LOG="$T/ht.jsonl" SINCE="$since" READER=http://127.0.0.1:9 /usr/bin/perl "$lf" "$@"; }
check "cancel: none proves it (nothing running, 414 section 7)" 0 "^GREEN +T-cancel " live T-cancel
check "cached: none proves it (not cached, 15.13)" 0 "^GREEN +T-cached " live T-cached
check "ownkeys: noanswer is a defined outcome, not RED (15.12)" 0 "^NONE +T-ownkeys .*defined outcome" live T-ownkeys
check "ping: no answer at all is RED" 1 "^RED +T-ping +seq 4: no answer" live T-ping
check "owned: noanswer is RED" 1 "^RED +T-owned +seq 5: noanswer" live T-owned
check "bags: an ok before SINCE is no proof" 0 "^NONE +T-bags +last proof .*before SINCE" live T-bags
check "keys: an outcome after an old proof is no proof" 0 "^NONE +T-keys +seq 8: failed" live T-keys
check "send: a defined noanswer after an old proof is not RED" 0 "^NONE +T-send +seq 10: noanswer .*a defined outcome" live T-send
check "no reader: a /state row is RED" 1 "^RED +T-hover +the reader gives no /state" live T-hover
# STRICT=1, for a gate before orders: a row with no proof here holds them as well as a RED one
strict() { env STRICT=1 HT_LOG="$T/ht.jsonl" SINCE="$since" READER=http://127.0.0.1:9 /usr/bin/perl "$lf" "$@"; }
check "STRICT: a NONE row exits 3" 3 "^NONE +T-bags " strict T-bags
check "STRICT: GREEN rows only exit 0" 0 "^GREEN +T-cancel " strict T-cancel
check "STRICT: a RED row still exits 1" 1 "^RED +T-ping " strict T-ping T-bags

# a reader on a loopback port that answers /state only: the strip seen, the trade group with a hover
/usr/bin/perl -MIO::Socket::INET -e '
    my $s = IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => 0, Listen => 5, ReuseAddr => 1) or die;
    open my $f, ">", "$ARGV[0].tmp" or die; print $f $s->sockport; close $f; rename "$ARGV[0].tmp", $ARGV[0];
    $SIG{ALRM} = sub { exit }; alarm 30;
    while (my $c = $s->accept) {
        my $r = <$c> // ""; while (my $h = <$c>) { last if $h =~ /^\r?\n\z/ }
        my $b = $r =~ m{^GET /state } ? q({"age":0.5,"condition":"seen","trade":{"hover":{"x":1}}}) : "";
        print $c "HTTP/1.0 " . ($b ? "200 OK" : "404 Not Found") . "\r\nContent-Type: application/json\r\n"
            . "Content-Length: " . length($b) . "\r\n\r\n$b";
        close $c;
    }' "$T/port" &
server=$!
i=0; while [ ! -s "$T/port" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
port=$(cat "$T/port" 2>/dev/null)
seen() { env HT_LOG="$T/ht.jsonl" SINCE="$since" READER="http://127.0.0.1:$port" /usr/bin/perl "$lf" "$@"; }
check "a reader that sees the strip: a strip row is GREEN" 0 "^GREEN +R-state +the strip seen 0.5 s ago" seen R-state
check "a /state field present is GREEN" 0 "^GREEN +T-hover +trade.hover in /state now" seen T-hover
check "a /state field absent is NONE" 0 "^NONE +S-fast +state.fast.position not in /state now" seen S-fast
check "no HT_LOG: an ht row is NONE" 0 "^NONE +T-ping +HT_LOG not set" env -u HT_LOG READER=http://127.0.0.1:9 /usr/bin/perl "$lf" T-ping
check "a bad READER: the check cannot run" 2 "^ERROR READER" env READER='http://x;rm' /usr/bin/perl "$lf" T-ping
check "an HT_LOG that does not open: the check cannot run" 2 "^ERROR HT_LOG" env HT_LOG="$T/none.jsonl" /usr/bin/perl "$lf" T-ping
for bad_log in "" 0 "$T"; do   # empty, a missing file with a false name, a folder
    check "HT_LOG='${bad_log#"$T"}': the check cannot run" 2 "^ERROR HT_LOG" sh -c 'cd "$1" && HT_LOG=$2 /usr/bin/perl "$3" T-ping' - "$T/tmp" "$bad_log" "$lf"
done
# a check of nothing is no pass: a prefix that names no row, alone and beside one that does
check "a prefix with no row: the check cannot run" 2 "^ERROR no row .*ZZ-" strict ZZ-
check "a prefix with no row beside a good one: the check cannot run" 2 "^ERROR no row .*t-" strict T-cancel t-

echo "== $n checks, $bad failed"
[ "$bad" -eq 0 ]

#!/bin/sh
# Runs a command (default: the suite) in a fresh clone of a branch on the MacBook Pro, then deletes
# the clone. It refuses while a reader runs there, here and again on the MacBook Pro right before
# the work (#395: heavy builds or tests beside a live reader stopped its window stream); during a
# reader install the companion has closed its app first (the handshake keeps it closed). When both
# Macs run a reader, CI is the suite (docs/code-standards.md, rule 9). Each step has a limit: ssh
# and scp 10 s to connect, the work itself 40 min.
# usage: tools/diagnostics/mbp-suite.sh <branch> ['<command run in the clone>']
branch=${1:?usage: mbp-suite.sh <branch> ['<command>']}
command=${2:-sh tests/run_all.sh}
o='-o ConnectTimeout=10 -o BatchMode=yes'
ssh $o macbookpro 'pgrep -f "hellolink watch"' >/dev/null
case $? in
  0) echo "a reader runs on the MacBook Pro: not building there" >&2; exit 2 ;;
  1) ;;
  *) echo "the MacBook Pro could not be asked (ssh failed)" >&2; exit 3 ;;
esac
cd "$(git rev-parse --show-toplevel)" || exit 3
bundle=$(mktemp -t hf-ci) || exit 3
git bundle create "$bundle" "$branch" >/dev/null 2>&1 || { echo "no bundle of $branch" >&2; rm -f "$bundle"; exit 3; }
ssh $o macbookpro 'rm -f /tmp/hf-ci.bundle' || exit 3
scp -q $o "$bundle" macbookpro:/tmp/hf-ci.bundle || { echo "the bundle was not copied" >&2; rm -f "$bundle"; exit 3; }
rm -f "$bundle"
# one clone and one shared target (/tmp/hf-target, incremental); /tmp/hf-bin holds lua5.1 -> luajit
ssh $o macbookpro "export PATH=/tmp/hf-bin:\$HOME/.cargo/bin:/opt/homebrew/bin:\$PATH RUSTUP_TOOLCHAIN=1.98.1; if pgrep -f 'hellolink watch' >/dev/null; then echo 'a reader started meanwhile: not building' >&2; rm -f /tmp/hf-ci.bundle; exit 2; fi; rm -rf /tmp/hf-ci; git clone -q -b $branch /tmp/hf-ci.bundle /tmp/hf-ci && cd /tmp/hf-ci && ln -s /tmp/hf-target reader/target && perl -e 'alarm 2400; exec @ARGV' sh -c '$command'; s=\$?; cd /; rm -rf /tmp/hf-ci /tmp/hf-ci.bundle; exit \$s"
s=$?; echo "the command on the MacBook Pro exited $s"; exit $s

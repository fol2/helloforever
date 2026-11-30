#!/bin/sh
# Runs a command (default: the suite) in a fresh clone of a branch on the MacBook Pro, then deletes
# the clone. Refuses while a reader runs there (#395: heavy builds or tests beside a live reader
# stopped its window stream); FORCE=1 runs anyway. When both Macs run a reader, CI is the suite
# (docs/code-standards.md, rule 9).
# usage: tools/diagnostics/mbp-suite.sh <branch> ['<command run in the clone>']
set -e
branch=${1:?usage: mbp-suite.sh <branch> ['<command>']}
command=${2:-sh tests/run_all.sh}
if [ "${FORCE:-0}" != 1 ] && ssh macbookpro 'pgrep -f "hellolink watch"' >/dev/null; then
  echo "a reader runs on the MacBook Pro: not building there (FORCE=1 to run anyway)" >&2; exit 2
fi
cd "$(git rev-parse --show-toplevel)"
bundle=$(mktemp -t hf-ci).bundle
git bundle create "$bundle" "$branch" >/dev/null 2>&1
scp -q "$bundle" macbookpro:/tmp/hf-ci.bundle && rm -f "$bundle"
# one clone and one shared target (/tmp/hf-target, incremental); /tmp/hf-bin holds lua5.1 -> luajit
ssh macbookpro "export PATH=/tmp/hf-bin:\$HOME/.cargo/bin:/opt/homebrew/bin:\$PATH RUSTUP_TOOLCHAIN=1.98.1; rm -rf /tmp/hf-ci; git clone -q -b $branch /tmp/hf-ci.bundle /tmp/hf-ci && cd /tmp/hf-ci && ln -s /tmp/hf-target reader/target && { $command; }; s=\$?; cd /; rm -rf /tmp/hf-ci /tmp/hf-ci.bundle; exit \$s"

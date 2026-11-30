# Diagnostics

Tools that found the causes of the reader's faults on 29 Nov 2026 (#390, #392, #395), kept here so that a new session does not have to write them again. None is shipped, none is built or run by CI, and none runs Python. Each file says its use in its first lines.

## Safety first

- **Never run a second reader** beside the live one (`LESSONS.md`). The capture tools here take one short frame; tell the session that holds the reader (the companion's app session) before you use them on a live machine, and never loop them.
- **No heavy build or test on a machine whose reader is live** (`LESSONS.md`; `docs/code-standards.md`, rule 9). `mbp-suite.sh` refuses when a reader runs on the MacBook Pro.
- **A tool's verdict needs its positive evidence** (the redesign of #397, after two review rounds): success, RED, "no order" or a row read is stated only when the output shows it; every other outcome is "no verdict" with a non-zero exit and the evidence shown. Write new tools the same way.
- **A cause goes into a document only with evidence** (`docs/code-standards.md`, rule 10). These tools give the evidence; until it is there, write "not known" and what was seen.
- Frames and screenshots show the character and other players: keep them in the session's scratchpad or an ignored folder, never in the repository, and delete them after. **The reader's play records are the owner's data and are kept** (`docs/owner-decisions.md`, 2026-11-23): read them in place or from a copy, never change or delete an original; a copy in the scratchpad is yours to delete.
- No code here presses a key or clicks in the game. The scripts that type into the game over `agent-desktop` stay outside the repository (see "Outside the repository").

## The tools

| File | What it does | Use |
|---|---|---|
| `record-tools/` (`record-health`, `record-chunks`) | Rust, on the reader's library; format 3 records only (older frames count as undecodable). `record-health RECORD FROM TO` (Unix seconds): new frames a second, seq missed (within one session), gaps, failed reads, object sends whole or not whole by object (a send whose chunk 1 was missed counts as not whole; a send cut by the span's start or end, a new session or a new record is not counted). `record-chunks [OBJECT ...] < RECORD`: one line a frame with its seq, bytes, chunk and the directory's version of the objects. | Strip health per walk leg; a stale object (#395: chunk 2 of 3 never read) |
| `logspan.pl LOG FROM TO` | The reader log's events and notes between two Unix times, at their wall time; `state` and `object` events are left out, and the "fall back to 3 bits" notes are only counted. The log is the companion's `reader.log` (one `=== launch` line per start). | What the reader said during a span |
| `window-frame.sh X Y W H [out.bmp]` | One frame of the game's window with the capture tool the live reader runs and the reader's own rectangle arguments, read by `hellolink rows`; each step at most 10 s; the output is a new file only; success only when a row is read. Run on the game's machine (for the MacBook Pro, copy it and `hlc2bmp.pl` to `/tmp` there first: the file says how). | #392: a band of 5 pixels read with 2.0-pixel squares, 6 pixels with 2.38 |
| `hlc2bmp.pl` | The capture tool's `HLC1` frame to a 32-bit BMP for `hellolink rows`. | With `window-frame.sh` or a raw capture |
| `bmp-rows-compare.pl A.bmp B.bmp` | The first rows of two BMPs: pixels that differ, colours at the left. | A frame that reads against one that does not |
| `bmp-row-edge.pl FILE.bmp [X ...]` | Row 0: the last non-black x, and the colours at given x. | #392: the window filled 3426 of 4112 pixels |
| `game-windows.swift` | The game's windows as the window server sees them (number, layer, on screen, bounds in points). `swift game-windows.swift` | #390: the game as a 201 x 161 Stage Manager thumbnail |
| `twostream.swift` | Measures the strip stream with and without a second whole-window stream in one process. Build with `swiftc`; run with no reader and no capture running. | #377 step 1: the frames order costs the strip nothing |
| `frames-check.sh DIR` | The strip's state events a minute before and during a one-minute frames order (an absolute, empty folder; refuses while another order runs; a verdict only when both counts lasted 60 s, the order reached a window stream and frames were written). | #377's game check |
| `mutate.sh FILE SUB LABEL ARGS` | One mutation: a perl substitution, a cargo test filter, RED (cargo failed with `test result: FAILED` and a panic holding the assertion text given as the fifth argument), GREEN (exit 0 and at least one test passed), DID NOT BUILD, or NO VERDICT for anything else; files tracked by git only; the file restored from its copy also on Ctrl-C (exit 6 if that fails). | Every fix's red run (`docs/code-standards.md`, rule 7) |
| `mbp-suite.sh BRANCH [COMMAND]` | The suite (or a command) in a fresh clone on the MacBook Pro, the clone deleted after. Refuses while a reader runs there (asked again on the MacBook Pro right before the work); stops when ssh or the copy fails; each step bounded (connect 10 s, the work 40 min). | When the mini cannot build |

## How to build and run the Rust tools

    cd tools/diagnostics/record-tools
    CARGO_TARGET_DIR=../../../reader/target cargo build --release --offline
    ../../../reader/target/release/record-health ~/Library/Application\ Support/HelloLink/records/<file>.jsonl FROM TO

Copy a record from the MacBook Pro first (`ssh macbookpro 'cat "$HOME/Library/Application Support/HelloLink/records/<file>"' > <scratchpad>/r.jsonl`); never read it in place while the reader writes it. A record's `t` is seconds from its first line's `started` (Unix time).

## How the 29 Nov 2026 causes were found (the method to repeat)

1. **Measure where the reader stops, not what a peer says.** `/state` keeps the last state: read `condition` and `age`, not only `state`.
2. **Reproduce with the reader's own pieces**: the installed capture tool with the reader's exact arguments (`ps -axww -o args | grep strip_capture`), one frame, read by the installed `hellolink rows`. Vary one thing at a time (#392: the band's height, 3 to 2658 pixels).
3. **Decode the record**: `record-chunks` and `record-health`, then compare a good and a bad frame's raw bytes (#395: only the last byte differed, `cd` read as `c9`).
4. **Line up times**: the record's gaps (`t` jumps, `seq` jumps), the reader log (`logspan.pl`), and what else ran (builds, app restarts: ask the other lanes for exact times). Background noise first: `replayd`'s enqueue errors ran at about 2000 a minute before and after, so they told nothing.
5. **macOS logs**: `/usr/bin/log show --style compact --start "..." --end "..."`. In zsh `log` is a shell builtin: always write `/usr/bin/log`.
6. Write it into the issue with the numbers, and say what is still not known.

## Shell pitfalls seen

- zsh does not split `$var` into words: write `${=var}` (a `for leg in "1 a b"` loop with `set -- $leg` failed).
- macOS `sips -c H W --cropOffset 0 0` crops the centre: use `screencapture -R x,y,w,h` (points) for a region, or offset `1 1`.
- A Perl substitution delimited with `~` breaks on Lua's `~=`; with `|` or `#` it broke files before: use the Edit tool for those.
- macOS has no `timeout` outside Homebrew: `perl -e 'alarm 10; exec @ARGV' <command>` bounds a command.

## Outside the repository

The scripts that type into the game (`agent-desktop press` over ssh on the MacBook Pro) are kept in the companion's private repository (`tools/ops/mbp/`, since 30 Nov 2026) and in `~/.claude/scripts/wow-bg/` on this Mac: `mbp-type.sh` (opens the chat with `/` and types a line key by key) and `mbp-paste.sh` (opens it and pastes the line, then puts the clipboard back). They never press Return: crop the edit box (`screencapture -R`) and check that the line starts with `/` before you send it; a line without it would be said to other players. Use them only within the owner's rules for operating the game (`docs/owner-decisions.md`).

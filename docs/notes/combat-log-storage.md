# Closed combat logs: compressed files, not a database (RA23)

The owner asked on 28 Nov 2026: "can we do sql then? will it save more spaces?" (closed combat logs). The owner's grant of 13 Dec 2026 (`docs/owner-decisions.md`) lets this lane decide it. The decision is by measured size.

## The measure (13 Dec 2026, about 16:15, on the mini)

One closed raw log from the archive: 89,778,048 bytes, 393,739 lines, advanced logging on (a log that the game started on 13 Dec 2026 at 03:54). Each tool ran at background priority (`taskpolicy -b nice -n 19`) while a trade slot ran. The times are wall-clock times of those runs; no CPU time was measured.

| Form | Bytes | Against raw | Time |
|---|---|---|---|
| Raw text | 89,778,048 | 1.00 | – |
| gzip (the archive's form today) | 7,759,979 | 11.6 × smaller | – |
| zstd -3 | 5,635,871 | 15.9 × smaller | 2 s |
| xz -6 | 3,264,984 | 27.5 × smaller | 10 s |
| zstd -19 --long=27 | 3,013,786 | 29.8 × smaller | 103 s |
| SQLite, one row a line (time, line) | 96,026,624 | 7 % larger | – |
| SQLite, event names in their own table (time, event id, rest) | 88,907,776 | 1 % smaller | – |
| The second SQLite file, then zstd -3 | 8,632,360 | 10.4 × smaller | – |

zstd -3's output decompressed to the same bytes as the raw log (`cmp`, 3 s).

## Decision

1. Neither SQLite layout saves space against a compressed file: the better one is 1 % smaller than the raw text and 11 times larger than gzip, because SQLite stores the text uncompressed. Closed raw logs stay compressed files.
2. The archive's form: `zstd -19 --long=27`, a file 61 % smaller than today's gzip. Its run took 103 s (wall clock, at background priority) for 90 MB; the archive job runs on events, not beside a build. Decompress with `zstd -d --long=27`. Where time matters more than size, `xz -6` gives a file 58 % smaller than gzip in about one tenth of the time that `zstd -19` took.
3. A database is for what the app queries: the parsed fights (one row a fight, a unit or an event of interest), not the raw lines. That database for the 戰鬥 tab is the second half of RA23. It reads the archive and the filtered copies; the raw logs stay the source.

The archive job is the companion's (`combatlog-archive.sh`, outside this repository); its lane makes the change of point 2.

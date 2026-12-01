# Spec: #414 the trade strip (HelloTrade's output to the reader)

Status: **requirements, 1 Dec 2026** (Trader lane), for HelloForever, which owns the strip technology and the reader
(`docs/STRIP.md`). This file says what the trade strip must carry and the measured limits; the encoding (square size,
bits a square, palette, framing bytes, error checks) is HelloForever's design, done in this file's section 8 or its
own spec, before code.

## 1. Owner's direction

- 30 Nov ~20:2x: "a 2nd line, that draw when use. same technology, different format, aim to contain as many as data as
  possible in a short of time."
- 30 Nov ~23:1x: "the 1.3KB is the current strip. which we WONT touch them that is not our intend. I said we would have
  dedicated strip, use the same reader to read them, therefore the lines and size can be much more, and since it only
  show when we are in trader mode, so it won't be worried overlapping ui area."
- "strip can transfer data pretty intensive should be easy ... the format and compress can be adjust."

So: a **dedicated area**, separate from today's strip (which does not change), as many lines as needed, drawn only in
trader mode, read by **the same reader from the same capture**.

## 2. Limits (measured or stated)

| Limit | Value | Source |
|---|---|---|
| Frames | today's strip: dwell 10 hundredths, ≤ 10 new frames a second; the reader captures ~49 a second | HelloForever, record `2026-11-30-1916` |
| Paint cost | ~5.3 µs a square recoloured (with `math.random`); 9 600 squares took ~51 ms and dropped the game to 20.9 fps | Probe 12 (the trading session's live probe report) |
| A budget that keeps the game usable | ~10 ms of paint a frame → ~1 900 squares recoloured a frame (at today's cost; less with the real encoder's work) | derived from the row above |
| Capture | one stream only; the trade area must lie in the live reader's capture rectangle | LESSONS (28 Nov), #409 |
| Display | integer scale needed for 2-px squares; the MBP's built-in display at 2056×1329 read nothing | #416; 30 Nov 19:41 |
| Data | a full scan summary ~25–30 B an item in binary × 5–10 k items ≈ 150–300 KB raw | HelloForever, 30 Nov (to be measured on a real scan) |

## 3. What it carries

1. **Header** (every frame, first in the area): a format number; the frame's sequence; the area's layout (rows,
   squares a row); trader mode; house, mailbox, merchant open; money; free bag slots; the last command's `seq` and
   result (414 section 7); the request in flight and its age; the auction channel's health (414 section 9); the
   secure mail-money dialog flag with its `mail` `seq` (414 section 5.2); the current scan id and its chunk count.
   Small, fixed, read on every frame so the app sees a command's result within about 0.1–0.2 s.
2. **Messages** (after the header, while there are any): quotes and results as they happen (414 section 5.3), each
   with a message number so the reader can drop repeats; repeated in a few frames so one lost frame loses nothing.
3. **Scan carousel** (the rest of the area): the current scan as numbered chunks (scan id, chunk index, chunk count,
   payload), items sorted by id so each chunk can be applied alone; the chunks cycle while trader mode is on, so a
   chunk lost to a bad frame comes round again (the strip is one-way: no acknowledgement). A new scan id restarts the
   carousel.

Messages go before the carousel in each frame: a command's answer never waits behind the scan.

## 4. Sizing (to be fixed by HelloForever's measurement)

- With ~1 900 squares a frame at 6 bits a square: ~1.4 KB a frame, ~14 KB/s at 10 frames a second: a 150–300 KB
  scan in ~10–20 s (less if compressed).
- More bits a square (full colour where the display path keeps it exact) or larger squares with more bits trade
  bandwidth against read errors; HelloForever measures which holds on both Macs.
- Painting only the squares that change between frames lowers the cost when most of the area repeats (the header,
  repeated messages).
- The area must fit the paint budget even while the house, mailbox or merchant frames are open (the bank character stands
  still; the game may tolerate more than in play — measure it).

## 5. Reader side

- The live reader reads the trade area in the same capture (a wider or second known rectangle), only when the header
  says trader mode, and exposes a `/state` block (`trade`: header fields; the last 64 messages, each with its message number, kept until newer ones push them
  out, so any reader polls with the last number it saw and no read consumes anything; scan
  progress) and the scan once all its chunks are in (`/trade/scan`, or a file the app reads).
- Off trader mode the reader only checks a fixed presence marker (a few squares at the area's known first position, in
  the capture it already makes) each capture; it decodes the area while the marker is drawn: in trader mode, and in
  the header-only tail after mode off (414 section 4), so a result given in that tail reaches `/state`.
- No new process and no second stream. Its CPU at the larger area is measured (today ~1.7 % at 49 captures a second
  on the mini).

## 6. Reliability

- Every frame and every chunk carries a check (as today's frames do); a bad one is dropped and comes round again.
- A message is kept on the strip for at least 3 frames.
- The app treats a scan as complete only with every chunk index of one scan id.
- After a UI reload, a new session number: the reader drops the old partial scan.

## 7. Measurements before the design is fixed (HelloForever, plan task S)

1. Paint cost per square for the real encoder (not random colours) at 1 000, 2 000 and 4 000 squares a frame, with
   the house open, on both Macs; the game's frame rate.
2. Read error rate per bits-a-square choice on both Macs (the MBP on its HDMI display).
3. The reader's CPU at the larger capture.
4. The size of a real scan summary, raw and compressed (LibDeflate in Lua) and the time to compress it in the game.

## 8. Encoding (HelloForever to fill in)

The square size, bits a square, palette, framing bytes, the check, the compression choice, and the exact header and
message layouts, with the numbers from section 7.

## 9. Acceptance

- Today's strip is unchanged and its readers see no difference.
- In trader mode, the header and messages reach `/state` within 0.2 s of the event; a full scan reaches the app in
  under 30 s; the game keeps at least 30 fps with the house open.
- Off trader mode, nothing is drawn (after the header-only tail of 414 section 4) and the reader spends nothing on the area beyond the presence marker.

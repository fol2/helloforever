# Spec: #414 the trade strip (HelloTrade's output to the reader)

Status: **requirements, 1 Dec 2026** (Trader lane); **section 8, the encoding, from the measurements of section 7,
1 Dec 2026** (HelloForever, task S). For HelloForever, which owns the strip technology and the reader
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

### Measured (task S, 1 Dec 2026; `docs/plans/414-S.md`)

The probe drew frames of the candidate encoder (finder, references, a check, a known payload) at a dwell of 0.1 s; the
installed reader's capture tool took them, and `probe_read` decoded them. On the MacBook Pro the bank character stood
with the auction house open (window A1); on the mini the walker's test character stood in Stormwind, no house (plan,
Divergences: only the MacBook Pro runs a trading character). Both on their game windows: the MacBook Pro at 1920 x
1080 (HDMI, 1 pixel a point), squares of 2 pixels from y 8; the mini at 2560 x 1440, squares of 1 and 2 pixels from y 6.

**1. Paint** (the probe's own timer, packing, colour lookup and writes; frame rate from the client):

| Mac | Setting | Paint a frame (mean / max) | A square | Frame rate (mean / min) |
|---|---|---|---|---|
| MacBook Pro | none (base) | 0 | – | 59.9 / 59.6 |
| MacBook Pro | 6 bits, 1,000 / 2,000 / 4,000 squares | 0.40 / 0.79 / 1.57 ms (max 1.68) | 0.39 to 0.43 µs | 59.8 / 59.7 / 58.4 (min 58.0) |
| MacBook Pro | 9 bits, 2,000 squares | 1.40 ms (max 3.78) | 0.70 µs | 59.1 / 58.2 |
| mini | none (base) | 0 | – | 33.2 / 30.1 |
| mini | 3, 6, 9 bits, 2,000 squares, 1 pixel | 0.65, 0.61, 1.07 ms | 0.32, 0.31, 0.53 µs | 37 to 38 / 33.8 |
| mini | 6 bits, 4,000 squares, 1 pixel | 1.40 ms (max 4.69) | 0.35 µs | 37.3 / 35.2 |

Probe 12's 5.3 µs a square was the cost of `math.random`, not of the paint. 4,000 squares cost under 1.7 ms a frame
on both Macs. The mini's own rate was about 37 with or without the area (it was swapping hard, load about 11).

**2. Read errors** (2,000 squares, 10 to 15 s a setting, the frame ids matched against the probe's sent record):

| Mac | Setting | Captures | Wrong squares | Frames sent / seen / delivered / missed | Good payload a second |
|---|---|---|---|---|---|
| MacBook Pro | 6 bits, 2 px | 600 | 0 of 1,143,600 | 89 / 104 / 104 / 0 | 13.5 KB |
| MacBook Pro | 9 bits, 2 px | 600 | 0 of 1,168,800 | 89 / 105 / 105 / 0 | 20.9 KB |
| mini | 3 bits, 1 px | 538 | 0 of 1,054,480 | 121 / 136 / 136 / 0 | 6.6 KB |
| mini | 6 bits, 1 px | 532 | 0 of 1,013,992 | 121 / 135 / 135 / 3 | 12.8 KB |
| mini | 9 bits, 1 px | 550 | 0 of 1,071,400 | 124 / 138 / 138 / 0 | 20.1 KB |
| mini | 6 bits, 2 px | 554 | 0 of 1,055,924 | 124 / 139 / 139 / 1 | 13.2 KB |

"Sent" counts the run less a second at each end, so "seen" can be larger. No capture had a wrong square, a bad header
or a bad check. The four missed frames on the loaded mini were never captured (a frame shown for less than one capture's
interval). The MacBook Pro's 3-bit runs were not drawn (two lines typed with no reader to check the chat box went
nowhere); 3 bits carries less in each square than 6 and 9, which read clean, so it was not taken again.

**3. The reader's CPU** (the installed reader alone, 60 s, `ps` every 5 s; a band to the area's last line against
today's band):

| Mac | Band | Reader | Capture child |
|---|---|---|---|
| MacBook Pro | 14 lines, area on | 1.9 to 2.9 % | 3.7 to 4.3 % |
| MacBook Pro | 4 lines (today) | 0.5 to 1.3 % | 1.6 to 3.2 % |
| mini | 8 lines, area on | 0.6 to 2.2 % | 2.3 to 2.6 % |
| mini | 6 lines (today) | 1.0 to 1.8 % | 2.1 to 2.4 % |

`probe_read` decoded a capture of 2,000 squares in 0.02 to 0.09 ms (release build), so the trade area's decode adds
under 0.5 % of one core at about 49 captures a second.

**4. The scan** (HelloForever's scan of 7,288 items, the client's vendor price and commodity flag added; LibDeflate 1.0.2
in the client): 114,975 bytes raw (15.8 an item), 79,339 bytes at deflate level 5 (69 %) in 188 ms, in one frame. The
commodity flag was not known (item key not cached) for 7,061 of 7,288 items.

## 8. Encoding

Chosen from the numbers above. The trade area is a second row of the strip's own kind: the same finder, the same 9-bit
ramp, the same check; a reader adds one decoder, not a new method.

**The area.**

- Place: x 0, from the first line under the reader's band of today's strip (the y the measurements used: 8 on the MacBook
  Pro, 6 on the mini), to the window's right edge, then the next line. `/ht strip at <x> <y>` moves it; the reader
  takes it from the presence marker (below).
- Square size: the strip's own (`/hlink strip size`): 2 pixels on the MacBook Pro, 1 on the mini. Both read clean.
- Squares: at most 4,000 a frame (under 1.7 ms of paint on both Macs). On the MacBook Pro that is 5 lines of 960
  (10 pixels high, to y 18); on the mini 2 lines of 2,560 (to y 8). The reader's band grows to the area's last line.
- Bits: 9 a square, code `(red × 8 + green) × 8 + blue`, levels from the floor 0.29 (`docs/STRIP.md`, the levels
  square). The fastest setting that read clean on both Macs. `/ht strip bits 6` (the 64-colour drawn palette) is the
  setting for a display that reads 9 bits wrongly; 3 bits is not offered.
- A new frame every 0.1 s (the strip's dwell). Only the squares whose colour changes are written.
- Compression: none. Deflate saved 31 % at 188 ms in one frame; at 4,000 squares of 9 bits the whole raw scan takes
  about 3 s (below), well under section 9's 30 s.

**The squares of a frame.** The finder (8 squares, the strip's digits `4 2 1 7 0 6 3 5`), the ramp (22 squares: code 0,
then levels 1 to 7 of red, of green, of blue), then the frame's bytes at 9 bits a square by "Bytes from squares"
(`docs/STRIP.md`, section 2), black after the last. The finder and a rising ramp at the area's place are the presence
marker: off trader mode the area is black, and a reader that sees no finder there spends nothing more. At 4,000 squares
a frame holds `floor((4,000 − 30) × 9 / 8)` = 4,466 bytes.

**The frame's bytes.** Numbers unsigned, big-endian; a varint is 7 bits a byte, low group first, the top bit set on
every byte but the last.

| Bytes | Field | Meaning |
|---|---|---|
| 1 | format | 1. Refuse another. |
| 2 | session | One more at every UI load. A new one: drop the partial scan and the message numbers seen. |
| 2 | seq | One more, wrapping, at every new frame. |
| 1 | flags | 1 trader mode; 2 auction house open; 4 mailbox open; 8 merchant open; 16 the secure mail-money dialog shown; 32 the auction channel wedged (414 section 9); 64 a request in flight; 128 the header-only tail (414 section 4). |
| 6 | money | Copper. |
| 1 | bag slots | Free bag slots, at most 255. |
| 2 | last seq | The last command's `seq` (0: none yet). |
| 1 | last result | 414 section 7 in its order: 1 `ok`, 2 `over`, 3 `money`, 4 `busy`, 5 `closed`, 6 `unsupported`, 7 `noanswer`, 8 `failed`, 9 `wedged`, 10 `bad`, 11 `off`, 12 `cancelled`, 13 `late`, 14 `none`; 0 none yet. |
| 1 | in flight | The request in flight: 0 none, 1 search, 2 buy, 3 bid, 4 cancel. |
| 1 | in flight age | Tenths of a second, at most 255. |
| 2 | mail seq | The `seq` of the `mail` command when the secure dialog showed (414 section 5.2); 0 none. |
| 4 | scan id | The carousel's scan: `HelloForeverDB.auction.at`; 0 none. |
| 2 | chunks | The scan's chunk count; 0 none. |
| 1 | messages | The count of messages that follow, then each: number (2), kind (1), length (1), body (length). |
| 2 + 2 | chunk | Its index and its length (0: no chunk in this frame), then its bytes. |
| 2 | check | The strip's check (`docs/STRIP.md`, section 3) over every byte before it. A frame with a wrong check is dropped whole. |

The header is the first 27 bytes. Messages go before the chunk; a message stays in at least 3 frames and keeps its
number. Message bodies are varints, in this order:

| Kind | Message | Body |
|---|---|---|
| 1 | result | seq, result (as above), units, total (copper; a buy's `ok`, else 0) |
| 2 | quote | seq, item id, quantity, unit price, total |
| 3 | listing | seq, item id, auction id, quantity, buyout (copper); one a listing (gear search) |
| 4 | bid | seq, auction id, result |
| 5 | mail taken | seq, sender kind (1 auction house, 2 player, 3 other), item id (0: money only), count, money |
| 6 | sold | seq, item id, count, money |

**The scan's chunks.** The scan's bytes are items sorted by id, each one: id, units, lowest price, units at the lowest,
the count of further levels (0 to 4), each further level (price above the one before, units), the vendor price (0 when
not known), the commodity flag (0 no, 1 yes, 2 not known): all varints, the id as a difference from the item before. A
chunk holds whole items only, and its first id is a difference from 0, so each chunk can be applied alone. At 4,000
squares and no message, a chunk holds about 4,430 bytes: the measured scan (114,975 bytes) is 26 chunks, about 2.6 s a
round at 10 frames a second; a lost chunk comes round again.

**What this leaves to tasks 1 and 2** (`plan/06-hellotrade.md`): the encoder in HelloTrade and the reader's `trade` block,
with the round-trip test of task 2 written against these tables first. Section 9's acceptance, the presence marker and
the header-only tail are checked there.

## 9. Acceptance

- Today's strip is unchanged and its readers see no difference.
- In trader mode, the header and messages reach `/state` within 0.2 s of the event; a full scan reaches the app in
  under 30 s; the game keeps at least 30 fps with the house open.
- Off trader mode, nothing is drawn (after the header-only tail of 414 section 4) and the reader spends nothing on the area beyond the presence marker.

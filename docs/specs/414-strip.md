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
- A message is kept on the strip for at least 10 frames (the newest longer: section 8, "Messages"), but a `hover` (kind 14, state): a newer one replaces it at once,
  and an unchanged state comes again each 1 s (414 section 15.3).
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

Probe 12 measured 5.3 µs a square with `math.random` in its loop; the probe made its bytes before its timer, which most
likely explains the difference (not isolated). At 6 bits, 4,000 squares cost under 1.7 ms a frame on average on both
Macs (the mini's worst frame 4.7 ms); 4,000 squares at 9 bits were not run. The mini's own rate was about 37 with or without the area (it was swapping hard, load about 11).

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
or a bad check. The four missed frames on the loaded mini were never captured; the capture keeps no times, so why is not known (a
frame shown for less than one capture's interval is the likely reason under that load). The MacBook Pro's 3-bit runs were not drawn (two lines typed with no reader to check the chat box went
nowhere); 3 bits carries less in each square than 6 and 9, which read clean, so it was not taken again.

**3. The reader's CPU** (the installed reader alone, 60 s, `ps` every 5 s; a band to the area's last line against
today's band):

| Mac | Band | Reader | Capture child |
|---|---|---|---|
| MacBook Pro | 14 lines, area on | 1.9 to 2.9 % | 3.7 to 4.3 % |
| MacBook Pro | 4 lines (today) | 0.5 to 1.3 % | 1.6 to 3.2 % |
| mini | 8 lines, area on | 0.6 to 2.2 % | 2.3 to 2.6 % |
| mini | 6 lines (today) | 1.0 to 1.8 % | 2.1 to 2.4 % |

`probe_read` decoded a capture of 2,000 squares in 0.02 to 0.09 ms (median, release build). From those medians the trade
area's decode would add under 0.5 % of one core at about 49 captures a second: an estimate, not a measure at the final
geometry (4,000 squares, bands of 18 and 10 lines), which task 2 measures.

**4. The scan** (HelloForever's scan of 7,288 items, the client's vendor price and commodity flag added; LibDeflate 1.0.2
in the client): 114,975 bytes raw (15.8 an item), 79,339 bytes at deflate level 5 (69 %) in 188 ms, in one frame. The
commodity flag was not known (item key not cached) for 7,061 of 7,288 items.

## 8. Encoding

Chosen from the numbers above. The trade area is a second row of the strip's own kind: the same finder, the strip's
references (the 9-bit ramp, or the 6-bit drawn palette), the same check; a reader adds one decoder, not a new method.

**The place.** HelloTrade draws the area at x 0, y = the strip's row y + 8 pixels (8 on the MacBook Pro; on the mini 8,
two lines lower than the measured 6), in squares of the strip's own side (`/hlink strip size`: 2 pixels on the MacBook
Pro, 1 on the mini; both read clean). Square `k` (from 0) of a frame is at x + (k mod `per line`) × side, y +
floor(k / `per line`) × side, where `per line` = floor((window width − x) / side): every line starts at x. The place is
fixed (no command moves it): the reader's first capture then always holds the finder, the depth square, the references
and the header up to `lines` (38 squares at 9 bits, 83 at 6 bits), all on the first line of any window over 166 pixels
wide. When the strip's row moves (`/hlink strip at`), the area moves with it.

**The reader's band.** The reader sizes its band once for the area at its largest, from the HelloLink row's place and
side: from the window's left edge to its width, down to the row's top + 8 + ceil(4,000 / `per line`) × side (18 on the
MacBook Pro, 10 on the mini), and again whenever the row's place or side changes (`docs/plans/414-T2.md`, step 4); so
every capture holds the presence marker and the whole area. The header's `lines` checks the area against the band and
never resizes it. A capture that the window server scaled up (squares of 1 game pixel read as a scaled row,
`docs/STRIP.md` section 1, step 3) has its band at that scale: the 8 pixels and the lines are game pixels, one more
capture line holds the filter's share of the last (16 lines on the mini's 4K display, 5120 pixels wide at 4/3). The
reader undoes the filter along both axes and reads the area as squares of 1 game pixel, the game's width being the
window's over the ratio, rounded. Section 7, point 3 measured bands of 14 and
8 lines; the bands of 18 and 10 are measured in task 2.

**The squares of a frame.** The finder (8 squares, the strip's digits `4 2 1 7 0 6 3 5`); the depth square (one 3-bit
digit: 7 for 9 bits, 5 for 6 bits; refuse another); the references (at 9 bits the ramp, 22 squares: code 0, then levels
1 to 7 of red, of green, of blue, levels from the floor 0.29 as in `docs/STRIP.md`; at 6 bits the drawn palette, the 64
colours in order); then the frame's bytes, `bits` a square by "Bytes from squares" (`docs/STRIP.md`, section 2); black
after the last. A frame's bytes start at square 31 at 9 bits and 73 at 6 bits.

- The **presence marker** is the finder, a depth digit of 7 or 5, and, at 9 bits, a ramp that rises in each channel. A
  capture without it at the area's place is "no trade area", and the reader decodes nothing more. With it, the reader
  names each square by the references of the same capture (at 9 bits channel by channel, the lower of two equally near
  levels; at 6 bits the nearest palette colour), as `docs/STRIP.md` names today's.
- Bits: 9 by default (`(red × 8 + green) × 8 + blue`), the fastest setting that read clean on both Macs.
  `/ht strip bits 6` is for a display that reads 9 bits wrongly. 3 bits is not offered.
- `/ht strip bits 9|6` and `/ht strip squares 1000..4000` are local settings, like `/hlink strip`: no `seq`, not app
  commands (414 section 6), taken in trader mode or out of it, saved in `HelloTradeDB`, and used from the next frame (a
  new `lines` and a new cut when they change them).
- Squares: the area's squares are a setting (`area squares`, 4,000 by default; set by `/ht strip squares 1000..4000`, below); every frame draws the whole
  area, black after its bytes. 4,000 squares are 5 lines of 960 on the MacBook Pro and 2 lines of 2,560 on the mini. A frame
  holds `floor((squares − 31) × 9 / 8)` bytes at 9 bits (4,465 at 4,000 squares) and `floor((squares − 73) × 6 / 8)` at
  6 bits (2,945). **A design target, not measured:** 4,000 squares at 9 bits (section 7 ran 9 bits at 2,000 squares:
  0.53 to 0.70 µs a square, so about 2.1 to 2.8 ms a frame). Task 2's live acceptance measures the frame rate with the house open
  (met: min 55.8 fps at 4,000 squares, 2 Dec 2026) and lowers the squares if section 9's budget fails. Its paint a
  frame and the reader's decode a capture at this area are not measured and not gates (the lead's decision of 3 Dec
  2026, `docs/plans/414-T2.md`, Divergences); they are measured if the frame rate falls below 30 or the reader's CPU
  rises above 10 % of a core.
- A new frame every 0.1 s (the strip's dwell). Only the squares whose colour changes are written.
- Compression: none. Deflate saved 31 % at 188 ms in one frame.

**The frame's bytes.** Numbers unsigned, big-endian; a varint is 7 bits a byte, low group first, the top bit set on
every byte but the last.

| Bytes | Field | Meaning |
|---|---|---|
| 1 | format | 1, or 2 (the owned list beside the scan: "The owned list", below), or 3 (format 2 and the gossip byte: "The gossip byte", below), or 4 (format 3 and the panels byte: "The panels byte", below). Refuse another. |
| 2 | session | One more at every UI load. A new one: drop the partial scan and the message numbers seen. |
| 2 | seq | One more, wrapping, at every new frame. |
| 1 | side | The square's side in pixels (1 to 4). |
| 1 | lines | The area's lines: ceil(`area squares` / `per line`), 1 to 255. The same in every frame, the tail's and short ones too, while both `area squares` and `per line` (the window's width, x and the square's side) hold; a short frame is black after its bytes to the area's end. A change of either gives the new `lines` in the next frame (and a new cut). |
| 2 | per line | Squares a line. With `side` and `lines` the reader knows the whole area before the next capture. |
| 1 | flags | 1 trader mode; 2 auction house open; 4 mailbox open; 8 merchant open; 16 the secure mail-money dialog shown; 32 the auction channel wedged (414 section 9); 64 a request in flight; 128 mode off: the header-only tail (414 section 4), or a scan's transfer with `strip scan on` (section 8, "The scan with mode off"). A reader takes a good stream-0 chunk whatever the flags. |
| 6 | money | Copper. |
| 1 | bag slots | Free bag slots, at most 255. |
| 2 | last seq | The last command's `seq` (0: none yet). |
| 1 | last result | 414 section 7 in its order: 1 `ok`, 2 `over`, 3 `money`, 4 `busy`, 5 `closed`, 6 `unsupported`, 7 `noanswer`, 8 `failed`, 9 `wedged`, 10 `bad`, 11 `off`, 12 `cancelled`, 13 `late`, 14 `none`; and 15 `pending` (the answer to a repeated `seq` whose command still runs); 16 `refused` (414 section 14.4); 0 none yet. |
| 1 | request | HelloTrade's own auction request in flight: 0 none, 1 search (`SendSearchQuery`), 2 buy start (`StartCommoditiesPurchase`), 3 buy confirm (`ConfirmCommoditiesPurchase`), 4 bid (`PlaceBid`), 5 post (`PostCommodity`), 6 owned (`QueryOwnedAuctions`), 7 unpost (`CancelAuction`) (5 to 7: 414 section 14). Flag 64 is set exactly when this is not 0. |
| 1 | request age | Tenths of a second since that request, at most 255; 0 when none. |
| 2 | mail seq | The `seq` of the `mail` command whose own take opened the secure mail-money dialog (414 section 5.2); 0 for any other dialog (a person's), and 0 again once that command ends. |
| 4 | scan id | The scan in the carousel: `HelloForeverDB.auction.at`; 0: no scan. |
| 1 | cut | One more each time the scan is cut into chunks again (a new scan id starts at 1). |
| 2 | chunks | The scan's chunk count in this cut, at least 1 with a scan, 0 with none. |
| 1 | messages | The count of messages that follow, then each: number (2), kind (1), length (1), body (length). |
| 2 + 2 | chunk | Its index (0 to `chunks` − 1) and its length, then its bytes, then the chunk's own check (2, `docs/STRIP.md` section 3, over its index, length and bytes). Index 65535 with length 0 and no check: no chunk in this frame. |
| 2 | check | The strip's check over every byte of the frame before it. A frame with a wrong check is dropped whole. |

The fixed header is the first 32 bytes (31, then the message count). The chunk has its own check (section 6) as well as
the frame's, so a chunk read alone from a stored frame can still be verified.

**Messages.** A message keeps its number and stays in at least 10 frames (1 s or more). In trader mode it then stays while it and
the newer messages fit in the 128-byte reserve; the oldest go first (HelloTrade 0.4.49, #824). So a reader that saw no frame for a
while gets the last command's newest messages with its result from its first good frame, and a kept message never takes the chunk out of a
frame. A message can still be lost when the gap is longer than its 10 frames and newer messages filled the reserve in it: its number is
missing. A reader that starts late reads kept messages of older commands: it takes each message once, by its number, and the `seq` in it names the command. Until 0.4.48 a message had 3 frames, and only a command's
end stayed (#811): on 23 Dec 2026 a gap of 1.48 s lost a price read's `price`, not its `ok`. A message that is over 128 bytes with the ones
newer than it has its 10 frames only. (A `hover` stays in 3 frames, and a newer one replaces it at once:
it is state, 414 section 15.3); messages go before the chunk. Bodies are
varints, in this order:

| Kind | Message | Body |
|---|---|---|
| 1 | result | seq, result (as above), units, total (copper; a buy's `ok`, else 0 and 0) |
| 2 | quote | seq, item id, quantity, unit price, total |
| 3 | listing | seq, item id, auction id, quantity, buyout (copper); one a listing (gear search), the first 63 rows at most (414 section 15.1) |
| 4 | bid | seq, auction id, result |
| 5 | mail taken | seq, sender kind, item id (0: the mail's money), count, money |
| 6 | sold | seq, item id, count, money |
| 7 | refused | seq, item id, count, why (1 the vendor refused it, 2 it has no value, 3 the slot changed before the sale; for `send` and `vendor`, 28 to 31 and 33: 414 section 15.19) |
| 8 | deposit | seq, item id, quantity, unit price, duration, deposit, bag count (414 section 14.4) |
| 9 | posted | seq, item id, quantity, unit price, duration, result, auction id, bag count at the call, bag count at the end, purse fall, sends, own calls (414 section 14.4) |
| 10 | unposted | seq, auction id, result, cancel cost, purse fall, sends, own calls (414 section 14.4) |
| 11 | not done | seq, verb, id, why, error (414 section 14.4) |
| 12 | expired | seq (always 0), auction id (414 section 14.4) |
| 13 | bagged | seq, item id, inventory id, bag slots before, bag slots after (255: the bags could not be read; since HelloTrade 0.4.12) (414 section 15.5) |
| 14 | hover | seq (always 0), what (0 nothing, 1 a unit, 2 a world object, 3 the interface), the text's byte count, then each byte of the text (UTF-8, at most 48) as one varint (414 section 15.3); a reader keeps the newest apart from the messages, as state |
| 15 | price | seq, item id, the lowest unit price (copper; 0: no row), the units at that price, the character's own units at that price, every unit listed (414 section 15.7); a reader without its names passes the values on raw |
| 16 | bags | seq, the count of bag slots (5), then for each bag slot (1 to 5, the reagent bag last): its number, the item id of its bag (0: empty), its slots (0: empty) (414 section 15.8); a reader without its names passes the values on raw |
| 17 | emptied | seq, the bag slot, the item id moved (0: none), the items left in that bag (its slots that hold an item), the bag now in that slot (0: none); 255 in either of the last two: the read could not be made (414 section 15.9); a reader without its names passes the values on raw |
| 18 | keys | seq, the item id, the count of its distinct keys, the count of keys listed (at most 12; fewer when wide numbers would pass the 128-byte message reserve), then for each: level, suffix, count, locked count (414 section 15.11); a reader without its names passes the values on raw |
| 19 | ownkeys | seq, the item id, the count of its own auctions, the count listed (at most 12; fewer when wide numbers would pass the 128-byte message reserve), then for each: auction id, level, suffix (414 section 15.12); a reader without its names passes the values on raw |
| 20 | invoice | seq, type (1 buyer, 2 seller, 3 seller_temp_invoice, 0 another), item id (0: not known), count, bid, buyout, deposit, cut, the item name's byte count, then each byte (UTF-8, at most 48, fewer when the message would pass the 128-byte reserve) as one varint (414 section 15.16); a reader without its names passes the values on raw |
| 21 | sent | seq, copper, postage (the purse's fall less the copper, as seen), the count of pieces, then for each: item id, count (at most 12; 414 section 15.19); a reader without its names passes the values on raw |
| 22 | mail left | seq, mails the client still shows at the end, why (1 a mail left for room, 2 the cap of `mail first N`, 3 another cause), the free slots of the general bags at the first mail left for room (else 0), that mail's item count (else 0), and since HelloTrade 0.4.47 the count of all mails in the inbox, those out of view too (414 section 15.21, HelloTrade 0.4.44); a reader without its names passes the values on raw |
| 23 | mail row | seq, the mail's number in the inbox, sender kind (as `mail taken`), COD copper, money copper, returned (0 no, 1 the client's flag, 2 an expired auction, 3 a cancelled one), the count of items, then each item id (0: not known) and count, and since HelloTrade 0.4.47 the hours left before it expires (414 section 15.22, HelloTrade 0.4.46); a reader without its names passes the values on raw |

What the encoder puts in them (task 2 builds it; the producer of today, `HelloTrade.lua`, posts listed values, which
are not these):

- `mail taken`: an item row is a bag delta, not a receipt: one message for each item id whose count in the bags rose
  since the command's last bag read (item id, the rise, money 0); it can sum several arrivals, include a gain from
  another source, or miss a receipt that a removal offset. And  one for the mail's money (item id 0, count 0, the money in the mail's header; HelloTrade 0.4.3), each with the mail's
  sender kind (an item row: the sender kind stored at the last take before the bag read that saw it, which can be a
  later mail's; 414 section 15.16, Order. From HelloTrade 0.4.39 the next take waits until the bags show all of the
  last take's units, up to `MAIL_SETTLE` after the client was last busy and `MAIL_TAKE_MAX` in all. The row still
  carries the kind of the last take before the bag read: a take's units that show after that bound, or after a rise
  of the same id from another source filled its count, carry a later mail's kind, and the reader cannot tell them
  from that mail's own item of the same id; 414 section 15.18): 1 the auction house (the sender is the auction house, an invoice or a sale), 2 a player (the mail can be
  answered), 3 another. Each is posted when the command sees it: an item row at the first bag read that shows the rise (the ticker's reads wait while the Accept dialog or a pending mail call is open; the read at the command's end, a cancel or a close among them, runs at once), the money once one fewer mail
  with the same sender, subject and money shows money (for a player's gold, after the secure dialog is accepted, which
  can come seconds later), and only when nothing else can explain that drop (the conditions are in 414 section 6, the
  `mail` row). The purse is not read for it: a sale's money can reach `GetMoney()` later (414 section 6). A take that
  fails, or a money message left out under those conditions, gives no message; the command can still end `ok`, and
  HelloTrade's log names the mail and the reason ("no money message: ...").
- `sold`: posted only when the merchant took the item (the bag slot changed and the money rose); money by `GetMoney()`
  before and after. An item not sold gives a `refused` message with its id and why (the producer's UI error and its
  skipped slots), so the app tells a refused item from a skipped one.

**Mode off and the tail** (414 section 4). In trader mode every frame is drawn whole. After mode off the area draws the
header and the messages, with no chunk and flag 128, until no command runs, the last result has shown for 2 s, and every
message has shown in 10 frames; then the area is hidden: nothing is drawn, so no presence marker and no square over the game's UI. Every result is a `result` message as well as the header's
last `seq` and result. A result given while the area is hidden (no presence marker: `off`, `none`) is kept as a message, at most the 16
newest; when mode is on again they are drawn first, each in 10 frames, before the `mode` command's own `ok`. So the
header alone never has to carry a hidden answer. With `strip scan on`, a scan's transfer (below) can draw while the area would otherwise be hidden: its frames carry the kept messages too, so such an answer can be drawn there first. A buy that ends in the tail has its `result` message (units and
total) drawn in the tail, so the app gets it before the area is hidden.

**The scan with mode off** (HelloTrade 0.4.9; the trading session, 4 Dec 2026, from the owner: the market store takes
the scan from the strip, so `/trade/scan` must complete soon after the scan ends, with no typed command). With mode off
the strip's ticker stops, so a new scan waited for the next `mode on`. With the saved setting `strip scan on` (`/ht strip
scan on|off`, `HelloTradeDB.settings.scan`; off by default) and mode off:
- A hidden strip looks every 0.2 s for HelloForever's complete scan (`HelloForeverDB.auction`, `done`) whose `at` is
  not the carousel's scan id and is not being built. One is found: the strip draws again.
- It draws while that scan is built (500 items a frame; frames with no scan chunk meanwhile: an older scan's chunks would publish the older scan), and then until the new
  cut's chunks have been drawn twice (2 rounds; a new geometry is a new cut, 2 rounds again):
  frames with flag 128 (not trader mode), the header, the messages and the scan's chunks only (no owned-list chunk). A
  message over the 128-byte reserve leaves a frame with no chunk, as in trader mode. Then the area hides again, as
  after the tail. The reader takes a chunk in any frame (flag 1 or 128): it needs no change.
- A new geometry (bits, squares, place) is read when the strip draws. One typed after the rounds, with the area hidden,
  takes effect at the next transfer (a newer scan, the repeat round) or at mode on: the new cut's 2 rounds go then.
- Rounds drawn in trader mode count too: a scan already sent twice is not sent again at mode off. A load (a `/reload`,
  a login) starts with no scan in the carousel, so the saved scan goes again the same way.
- While the scan is the newest, it goes one more round 300 s after its last chunk drawn, in any mode (so trader mode's
  rounds push it back). HelloTrade cannot see the reader's state: a reader that started, or missed a chunk, after the
  rounds (its capture can be away 4.5 to 10 s after a start or a band resize, section 9) completes the scan at the next
  such round, when its capture holds for that round, with no typed command. A reader that holds the scan
  already ignores these rounds: its time stays (section 8, "What a reader does with a chunk"). After a load the
  session is new, so the reader's identity (session, scan id, cut) is new: it assembles the saved scan again and, once it
  holds every chunk of that resend, `/trade/scan` gets a new `at` (until then it serves the earlier one); the scan id
  names the scan (seen 4 Dec 2026, L22).
- The timing at the default geometry (bits 9, 4,000 squares) for 7,313 items (about 115,000 bytes), estimated, with a
  healthy capture stream (L22 measures it): the check, about 0.2 s; the build, 15 frames, about 1.5 s; one round, about 28 chunks at one a frame,
  about 2.8 s; so `/trade/scan` complete about 4.5 s after the scan's end, at the first round's end. The second round
  fills a chunk the reader missed. A smaller area is slower: at 2,000 squares the same scan needs at least 57 chunks,
  about 5.7 s a round; at bits 6 and 1,000 squares at least 222 chunks, about 22 s a round.
- The watch costs a timer call 5 times a second for the session, the setting off too: while the strip draws it tests
  one value; idle, it reads a few table fields.
- While it draws, its cost is trader mode's (one frame each 0.1 s), and its squares cover the game's UI there as in
  trader mode. So it is a setting for the trading machine (the MacBook Pro), off on a machine a person plays (the mini).

**The scan's chunks.** The scan's bytes are items sorted by id, each one: id, units, lowest price, units at the lowest,
the count of further levels (0 to 4), each further level (price above the one before, units), the vendor price (0 when
not known), the commodity flag (0 no, 1 yes, 2 not known): all varints, the id as a difference from the item before.

- A cut is made once for a scan id and kept while it lasts: the chunk size is the frame's room with no message less a
  reserve of 128 bytes for messages (at 9 bits and 4,000 squares: 4,465 − 32 − 4 − 2 − 2 − 128 = 4,297 bytes). A chunk
  holds whole items only and its first id is a difference from 0, so each chunk can be applied alone.
- A frame whose messages take more than the reserve, and every frame of the tail, carries no chunk (index 65535,
  length 0); the carousel goes on at the next frame. Messages never change a chunk's index or bytes.
- A change of the bits, the squares or the place makes a new cut: `cut` goes up and the reader drops the chunks of the
  cut before. The reader keys chunks by (scan id, cut).
- A scan with no items is one chunk, index 0, of length 0 with its check (`chunks` 1); no scan is scan id 0 and `chunks`
  0. Only index 65535 means "no chunk in this frame".
- The measured scan (114,975 bytes) needs at least 27 chunks of 4,297 bytes; cutting at whole items adds at most one
  item's bytes a chunk. At 10 frames a second a round takes about 2.7 to 3 s; a lost chunk comes round again.

**The owned list** (414 section 14.3; HelloForever's encoding, 2 Dec 2026). HelloTrade's list of the character's own
auctions goes as a second chunk stream beside the scan, in **format 2** frames. Format 1 stays as above, unchanged: a
reader reads both. **Order of release**: a reader that reads format 2 through its whole capture path (`geometry`,
`trade_area`, `decode`) is installed on both Macs before any HelloTrade draws format 2; HelloTrade draws format 2 from
the release that sends the owned list on.

- **Format 2's header** is format 1's with two fields after `chunks` (so the fixed header is 38 bytes: 37, then the
  message count; the first 9 bytes, which give the geometry, are where they were):

  | Bytes | Field | Meaning |
  |---|---|---|
  | 4 | list id | The **active** snapshot: the one the list's chunks now come from (414 section 14.3: from 1 within a session, back to 1 at a new `session`), in every frame (a scan chunk, no chunk, the tail); a waiting snapshot is announced only when it becomes active. 0: no snapshot yet. |
  | 2 | list chunks | The active snapshot's chunk count, 1 to 64 with a snapshot, 0 with none. |

- **Format 2's chunk** begins with a **stream** byte: 0 the scan, 1 the owned list; then index (2), length (2), bytes,
  and the chunk's check (2) over the stream byte, index, length and bytes. No chunk: stream 0, index 65535, length 0,
  no check. In format 2 a chunk holds 7 bytes less than in format 1 (the header's 6 more bytes and the stream byte):
  4,290 bytes at 9 bits and 4,000 squares; 520 at 6 bits and 1,000 squares.
- **What a reader does with a chunk** (the frame's check first, as for every frame; a wrong one drops the frame whole):
  - A wrong chunk check, or a stream it does not know (2 to 255): the chunk is dropped; the header and the messages are
    kept.
  - Stream 0: the scan's chunk, as in format 1.
  - Stream 1: bound to the `list id` and `list chunks` of **the same frame's header** (the encoder writes the three
    from the active snapshot). Dropped when that `list id` is 0, `list chunks` is 0 or above 64, the index is not below
    `list chunks`, or a chunk other than chunk 0 has length 0. A header whose `list id` or `list chunks` differs from
    the pending list's drops the pending list before this frame's chunk is taken, whichever index came first; a new
    `session` drops it too. Any index may be the first one seen; the list is whole when every index from 0 to
    `list chunks` − 1 is held.
- **The owned list's bytes.** Chunk 0 begins with the list's head: seq (2 bytes), flags (1 byte: 1 `full`), count (2),
  missing (2), check of (2), sends (1), own calls (1), then item and bag count (varints). Then the auctions, each: auction
  id, item id, quantity, price, time left (the band, from the seconds when the client gives none; 255 when neither;
  414 section 14.3), status: all varints, in the client's order. 414 section
  14.3's sizes are bounds on the values (a row outside them is left out and counted in `missing`); on the wire each is
  a varint (up to 5 bytes for a 32-bit value, 7 for a 48-bit price, 2 for 255). A chunk holds whole auctions only, so
  each chunk's auctions can be read alone; only chunk 0 has the head. An empty list is chunk 0 with the head and no
  auction (`count` 0). A list is cut once for its list id; a change of the bits, the squares or the place gives the
  list a new snapshot (a new list id), cut anew. Before a reader publishes a whole list it reads the chunks in index
  order and checks it: the auctions read number `count`, at most 1,000; each auction id, item id and quantity at most
  2^32 − 1, each price at most 2^48 − 1, each time left 0 to 3 or 255, each status 0 or 1, and nothing after the last
  auction of a chunk. A list that fails is dropped and counted (a bad list), never published.
- **Sharing the chunk slot.** A frame carries one chunk. Messages keep their priority: a frame over the message reserve
  and every frame of the tail carry no chunk, and such a frame moves neither stream on. The frames with a chunk are
  counted by one counter that runs on across list ids and cadences: while both streams have something to send, a frame
  whose count is even carries the scan, and one whose count is odd may carry the list. The list takes its odd frames
  for its active snapshot's first three rounds, then one odd frame in five (the odd frames whose ((count − 1) / 2) mod 5 is 0, over the running counter), as long as
  the snapshot is active. When only
  one stream has anything to send, it takes every frame with a chunk. So the scan has at least one frame in two
  whatever the list ids do (its round at most doubles), and a new snapshot's chunks come every second frame.
- **A command's snapshot first, and kept.** The snapshot an `owned` command makes (with its `seq`) stays active until it
  has gone round three times. Snapshots wait in two places: one for a command's snapshot and one for the newest passive snapshot (a newer passive
  one replaces it). A passive snapshot never replaces a waiting command's snapshot, and while a command's snapshot waits,
  a new `owned` command answers `busy` (414 section 14.3), so no command's snapshot is ever lost. While a snapshot waits,
  the active one gives way at the end of a whole round: a passive one at the end of the round it is in, a command's at
  the end of its third round or, past it, of the round it is in. A snapshot that starts to wait between two rounds
  (after the last chunk of one, before the first chunk of the next) takes the place at once when the active one may give
  way at the end of the round just ended. At each handover the encoder looks at both waiting places again: a waiting
  command's snapshot becomes active first, and any waiting passive snapshot made before it is dropped (it is older than
  the command's); a waiting passive snapshot becomes active only when no command's snapshot waits. A reader keeps the last 8 complete lists of the session; `GET /trade/owned?seq=N` serves the newest held
  list with that `seq`, so the app gets the command's evidence (414 section 14.3) even after passive lists have come;
  404 when none is held, and then the app asks with a new `owned` (414's app rules).
- **The reader** keeps the last complete owned lists of the session (up to 8, as above), the newest served by
  `GET /trade/owned` until a newer one is whole; a new `session` drops them all. Pending: one list at most 64 chunks and
  64 KB of unique chunk bytes (a 1,000-auction list is about 20 KB); past either the pending list is dropped, said once
  on stderr, and its chunks are not taken again for that `(session, list id)`. `/state`'s `trade` block gets `owned`:

  ```json
  "owned": {
    "pending": {"session": 7, "list id": 42, "chunks": 2, "have": [0]},
    "complete": {"session": 7, "list id": 41, "at": 1796220000.5, "seq": 0, "full": true, "count": 12, "missing": 0}
  }
  ```

  `pending` is `null` with no pending list, `complete` `null` before one; `at` is the Unix time of the frame whose chunk
  made the list whole; `full` is a JSON boolean. `GET /trade/owned` (and `?seq=N`) serves one complete list whole:
  `session`, `list id`, `at`, the head (`seq`, `full`, `count`, `missing`, `check of`, `sends`, `own calls`, `item`,
  `bag count`), and `auctions`, each `{"auction id", "item id", "quantity", "price", "time left", "status"}` as numbers,
  `time left` `null` for 255; 404 before one, behind the same Host check as `/state`. A partial list is never served.
- **Vectors** (the encoder's PR of task 8 adds them to `tests/vectors/trade/`, generated by the encoder; the encoder's
  tests and the reader's tests both load them, as this section's shared-vectors rule says): a format 2 frame with a
  scan chunk; with the owned list's chunk 0 (a full list), with a later chunk, with an empty list, with no chunk; a list
  with `missing` above 0 and `full` 0; a frame with stream 2 and a valid frame check (the chunk dropped, the header and
  messages kept); a frame with a wrong chunk check and a valid frame check (the same); a frame with a wrong frame check
  (dropped whole); a sequence in which a later chunk of a list comes first, then its chunk 0, and then a header with a
  new list id before the old list is whole (the old one dropped).
- **Section 9's targets for the list**: at the default area (4,000 squares at 9 bits), a new owned list of at most 2
  chunks (about 400 auctions) whole in the reader within 2 s of its first chunk when no capture is missed in that time,
  and the scan's targets as before. A missed chunk comes back in the list's next round (at most 3 rounds every second
  frame, then one in ten frames); longer lists and missed chunks are measured and reported. At smaller areas both are measured and
  reported, not held to these (at 1,000 squares and 6 bits the measured scan alone needs about 222 chunks, about 22 s).

**The gossip byte** (HelloTrade 0.4.43; agreed with the trading session, 13 Dec 2026). The app needs to see when a
gossip window is open and whether its options are there yet (414 section 15.19, `vendor`). HelloTrade draws **format
3** frames: format 2's frame with one byte more at the end of the header, `gossip`, after `list chunks` (so the fixed
header is 39 bytes: 38, then the message count; the first 9 bytes are where they were). Every other field, the chunk
with its stream byte, and both checks are as in format 2. Only format 3 has the byte; formats 1 and 2 have none.

| Bytes | Field | Meaning |
|---|---|---|
| 1 | gossip | 0: no gossip window open. 1 + n: a gossip window is open and `C_GossipInfo.GetOptions()` lists n options now (n at most 254, so the byte is at most 255). |

- HelloTrade knows the window from `GOSSIP_SHOW` and `GOSSIP_CLOSED` (`S.gossip`, which `vendor` uses too). While the
  window is open, it reads `GetOptions()` again at each frame it draws (each 0.1 s), so options that come after
  `GOSSIP_SHOW` show in the next frame. While the window is closed, it never reads them. A read that raises, or that
  gives no table, counts as n = 0 (the read goes through `pcall`, as `vendor`'s does).
- Every format 3 frame has the byte: trader mode, the tail and the scan's transfer with mode off. While the area is
  hidden nothing is drawn, so an open gossip window then shows nowhere.
- A chunk holds 8 bytes less than in format 1 (format 2's 7 and this byte): 4,289 bytes at 9 bits and 4,000 squares;
  519 at 6 bits and 1,000 squares.
- The strip's check sums modulo 255, so it cannot tell a byte of 0 from one of 255 (true of every byte of a frame).
- **The reader** reads formats 1, 2 and 3: an older HelloTrade draws format 2 during an install or after a rollback.
  `/state`'s `trade` block gets one key, `gossip`: `null` before a frame, for a frame of format 1 or 2 (no byte), and
  for a byte of 0; else `{"options": n}`. Every other key of `trade` has the name, type and value it has for the same
  frame in format 2, except `header.format`, which gives the frame's format (3). The header's flags are unchanged.
- **Order of release**: the reader that reads format 3 first, then HelloTrade 0.4.43. A reader that reads formats 1 and
  2 only refuses every format 3 frame whole, so its whole `trade` block stops until it is updated.
- **Vectors**: `tests/vectors/trade/format3/`: frames with gossip 0, 1, 4 and 255 and no chunk, and a scan chunk with
  gossip 2; each names the `/state` value a reader shows (`state gossip`). The encoder's test
  (`tests/hellotrade_gossip_test.lua`) and the reader's tests (`reader/hellolink-format/tests/trade_format3.rs`,
  `reader/hellolink/tests/trade_reader.rs`) load them.

**The panels byte** (HelloTrade 0.4.45; agreed with the companion's lead session, 13 Dec 2026). On 13 Dec 2026 the
app's batch pressed Escape with no window open. The client opened its game menu (`GameMenuFrame`). With the menu up,
the gossip window opened, the select cleared the option list, and no merchant came. The app must see that the game
menu is open, close it, and never send a key into it blind. HelloTrade draws **format 4** frames: format 3's frame with
one byte more at the end of the header, `panels`, after `gossip` (so the fixed header is 40 bytes: 39, then the
message count; the first 9 bytes are where they were). Every other field, the chunk with its stream byte, and both
checks are as in format 3. Only format 4 has the byte; formats 1 to 3 have none.

| Bytes | Field | Meaning |
|---|---|---|
| 1 | panels | Bit 1 (value 1): the client's game menu (`GameMenuFrame`) is shown. Bits 2 to 8: reserved, 0. A reader ignores a bit it does not know. |

- HelloTrade reads `GameMenuFrame:IsShown()` at each frame it draws (each 0.1 s), through `pcall`. A missing frame, or a
  read that raises, counts as not shown (bit 1 clear). No event is used: the client sends none for this frame.
- Every format 4 frame has the byte: trader mode, the tail and the scan's transfer with mode off. While the area is
  hidden nothing is drawn, so the game menu then shows nowhere.
- A chunk holds 9 bytes less than in format 1 (format 3's 8 and this byte): 4,288 bytes at 9 bits and 4,000 squares;
  518 at 6 bits and 1,000 squares.
- **The reader** reads formats 1 to 4: an older HelloTrade draws format 3 during an install or after a rollback.
  `/state`'s `trade` block gets one key, `game_menu`: `null` before a frame and for a frame of format 1, 2 or 3 (no
  byte); else `true` (bit 1 set) or `false`. Every other key of `trade` has the name, type and value it has for the
  same frame in format 3, except `header.format`, which gives the frame's format (4). The header's keys and flags are
  unchanged.
- **Order of release**: the reader that reads format 4 first, then HelloTrade 0.4.45. A reader that reads formats 1 to
  3 only refuses every format 4 frame whole, so its whole `trade` block stops until it is updated.
- **Vectors**: `tests/vectors/trade/format4/`: frames with panels 0, 1 and 254 (reserved bits only), panels 1 with
  gossip 4, and a scan chunk with gossip 2 and panels 1; each names the `/state` values a reader shows (`state game
  menu`, `state gossip`). The encoder's test (`tests/hellotrade_panels_test.lua`) and the reader's tests
  (`reader/hellolink-format/tests/trade_format4.rs`, `reader/hellolink/tests/trade_reader.rs`) load them.

**The shared vectors.** Task 2 creates `tests/vectors/trade/` (the encoder's PR, #431): frames of this section, field
by field, with what a reader must do with each (accept, drop the chunk, refuse the frame). The encoder's tests and the
reader's tests both load them. A change to the encoded bytes or to a reader's expected outcome changes them in the same
PR.

**What this leaves to task 2** (`plan/06-hellotrade.md`: the encoder is the trading session's, the reader's `trade`
block this lane's): both, with the round-trip test against these tables written first; and section 9's acceptance, the
presence marker in the band, the 4,000-square 9-bit target and the tail, checked live.

## 9. Acceptance

- Today's strip is unchanged and its readers see no difference.
- In trader mode, the header and messages reach `/state` within 0.2 s of the event; a full scan reaches the app in
  under 30 s; the game keeps at least 30 fps with the house open. The 0.2 s holds in the steady state. After a reader
  start or a band resize (a new capture stream: first frames have taken 4.5 to 10 s under load) the trade block is
  ready when its age in `/state` is under 0.5 s; the app sends no trade command before that.
- Off trader mode, nothing is drawn (after the header-only tail of 414 section 4), except a scan's transfer with `strip scan on` (section 8, "The scan with mode off"), and the reader spends nothing on the area beyond the presence marker.
- The owned list (format 2, section 8): at the default area, a new owned list of at most 2 chunks whole in the reader
  within 2 s of its first chunk with no capture missed, the scan's targets above still met; at smaller areas both measured and reported.

//! What the reader keeps from the trade area's frames (docs/specs/414-strip.md, sections 5 and 6;
//! docs/plans/414-T2.md, steps 6 and 7): the last header, the last 64 messages, and the scan
//! put together from its chunks, and the newest `hover` (414 section 15.3) apart from the messages. Pure: the
//! reader feeds it frames and the API reads it.

use hellolink_format::trade::{self, Auction, Chunk, Frame, Header, Item, Message, OwnedHead};
use serde_json::{Map, Value, json};
use std::collections::{BTreeMap, HashSet, VecDeque};
use std::sync::Arc;

/// Messages kept (section 5).
pub const MESSAGES: usize = 64;
/// The wire bytes of a pending scan's chunks kept at most (the measured scan is 115 KB).
pub const BUDGET: usize = 1 << 20;

const FLAGS: [&str; 8] = [
    "trader mode",
    "auction house open",
    "mailbox open",
    "merchant open",
    "secure mail dialog",
    "wedged",
    "request in flight",
    "tail",
];
const RESULTS: [&str; 17] = [
    "none yet",
    "ok",
    "over",
    "money",
    "busy",
    "closed",
    "unsupported",
    "noanswer",
    "failed",
    "wedged",
    "bad",
    "off",
    "cancelled",
    "late",
    "none",
    "pending",
    "refused",
];
const REQUESTS: [&str; 8] = [
    "none",
    "search",
    "buy start",
    "buy confirm",
    "bid",
    "post",
    "owned",
    "unpost",
];
const KINDS: [&str; 13] = [
    "",
    "result",
    "quote",
    "listing",
    "bid",
    "mail taken",
    "sold",
    "refused",
    "deposit",
    "posted",
    "unposted",
    "not done",
    "expired",
];

/// The newest `hover` message (kind 14, 414 section 15.3). It is state, not an event: kept apart from the 64
/// messages, so hover changes push out none of them.
#[derive(Debug, Clone)]
struct Hover {
    number: u16,
    what: u64,
    text: String,
    at: f64,
}

/// The longest hover text in bytes (414 section 15.3).
const HOVER_TEXT: usize = 48;

/// A hover message's `what` and text (seq 0, what 0 to 3, the text's byte count, then each byte: at most 48, UTF-8);
/// None for a body that is not one.
fn hover_of(m: &Message) -> Option<(u64, String)> {
    let [0, what @ 0..=3, count, bytes @ ..] = m.values.as_slice() else {
        return None;
    };
    if usize::try_from(*count) != Ok(bytes.len()) || bytes.len() > HOVER_TEXT {
        return None;
    }
    // None for a value above 255
    let bytes: Vec<u8> = bytes
        .iter()
        .map(|&b| u8::try_from(b).ok())
        .collect::<Option<_>>()?;
    String::from_utf8(bytes).ok().map(|text| (*what, text))
}

/// A complete scan: its items in chunk-index order.
#[derive(Debug, Clone, PartialEq)]
pub struct Scan {
    /// The session it was sent in: a new session may send the same scan id and cut again.
    pub session: u16,
    pub scan_id: u32,
    pub cut: u8,
    /// When its last chunk came.
    pub at: f64,
    pub items: Vec<Item>,
}

#[derive(Debug, Default)]
struct Pending {
    scan_id: u32,
    cut: u8,
    chunks: u16,
    have: BTreeMap<u16, Vec<Item>>,
    bytes: usize,
}

/// A complete owned list (docs/specs/414-strip.md, section 8, "The owned list").
#[derive(Debug, Clone, PartialEq)]
pub struct OwnedList {
    pub session: u16,
    pub list_id: u32,
    /// When the chunk that made it whole came.
    pub at: f64,
    pub head: OwnedHead,
    pub auctions: Vec<Auction>,
}

/// Complete owned lists kept, newest last (section 8: `GET /trade/owned?seq=N`).
pub const LISTS_KEPT: usize = 8;
/// The unique chunk bytes of a pending owned list kept at most.
pub const LIST_BUDGET: usize = 64 * 1024;

#[derive(Debug, Default)]
struct ListPending {
    list_id: u32,
    chunks: u16,
    have: BTreeMap<u16, (Option<OwnedHead>, Vec<Auction>)>,
    bytes: usize,
}

/// The trade block's state.
#[derive(Debug, Default)]
pub struct TradeState {
    at: Option<f64>,
    header: Option<Header>,
    messages: Vec<Message>,
    pending: Option<Pending>,
    complete: Option<Arc<Scan>>,
    /// The (session, scan id, cut) dropped past the budget: not built again from its carousel.
    rejected: Option<(u16, u32, u8)>,
    /// Pending scans dropped past the budget, for a note.
    pub dropped: usize,
    list_pending: Option<ListPending>,
    lists: VecDeque<Arc<OwnedList>>,
    /// The (session, list id)s dropped (past a limit, or a bad list) in this session: not built
    /// again until the session changes (section 8). One frame at most adds one.
    list_rejected: HashSet<(u16, u32)>,
    /// Owned lists dropped past the budget, and bad ones, for a note.
    pub dropped_lists: usize,
    pub bad_lists: usize,
    /// The counts above as last said on stderr (`notices`).
    said: [usize; 3],
    /// Why no trade area is read now (None: it is read when drawn): `why` in the block (#475).
    why: Option<String>,
    /// The newest hover; None before one, and after a new session.
    hover: Option<Hover>,
}

fn named(table: &[&str], n: u8) -> Value {
    table.get(n as usize).map_or_else(|| json!(n), |s| json!(s))
}

impl TradeState {
    /// Takes a good frame read at `now`. Every good frame changes the state the API shows (at
    /// least its time), so the reader hands the state on after each.
    pub fn take(&mut self, frame: &Frame, now: f64) {
        let h = &frame.header;
        if self
            .header
            .as_ref()
            .is_some_and(|old| old.session != h.session)
        {
            self.messages.clear();
            self.hover = None;
            self.pending = None;
            self.list_pending = None;
            self.lists.clear();
            self.list_rejected.clear();
        }
        // a header naming another scan, cut or chunk count ends the pending scan, chunk or not
        if self
            .pending
            .as_ref()
            .is_some_and(|p| (p.scan_id, p.cut, p.chunks) != (h.scan_id, h.cut, h.chunks))
        {
            self.pending = None;
        }
        let identity = (h.session, h.scan_id, h.cut);
        if self.rejected.is_some_and(|r| r != identity) {
            self.rejected = None;
        }
        // the header names a scan before its first chunk comes: show it, with no chunk yet
        let done = self
            .complete
            .as_ref()
            .is_some_and(|c| (c.session, c.scan_id, c.cut) == identity);
        if self.pending.is_none()
            && h.scan_id != 0
            && h.chunks > 0
            && !done
            && self.rejected.is_none()
        {
            self.pending = Some(Pending {
                scan_id: h.scan_id,
                cut: h.cut,
                chunks: h.chunks,
                ..Pending::default()
            });
        }
        self.header = Some(h.clone());
        self.at = Some(now);
        for m in &frame.messages {
            if m.kind == 14 {
                // the same number again (the next frames) keeps its time
                if self.hover.as_ref().is_none_or(|h| h.number != m.number)
                    && let Some((what, text)) = hover_of(m)
                {
                    self.hover = Some(Hover {
                        number: m.number,
                        what,
                        text,
                        at: now,
                    });
                }
                continue;
            }
            if !self.messages.iter().any(|k| k.number == m.number) {
                self.messages.push(m.clone());
                if self.messages.len() > MESSAGES {
                    self.messages.remove(0);
                }
            }
        }
        // the owned list: a header naming another list id or chunk count ends the pending list,
        // before this frame's chunk is taken (section 8, "What a reader does with a chunk")
        if self
            .list_pending
            .as_ref()
            .is_some_and(|p| (p.list_id, p.chunks) != (h.list_id, h.list_chunks))
        {
            self.list_pending = None;
        }
        // a list id announced with more chunks than any list may have: dropped, said once
        if h.format >= 2
            && h.list_id != 0
            && h.list_chunks > trade::LIST_CHUNKS
            && !self.list_rejected.contains(&(h.session, h.list_id))
        {
            self.reject_list((h.session, h.list_id));
            self.dropped_lists += 1;
        }
        match &frame.chunk {
            Chunk::Good {
                stream: 0,
                index,
                bytes,
            } => self.chunk(h, *index, bytes, now),
            Chunk::Good {
                stream: 1,
                index,
                bytes,
            } => self.list_chunk(h, *index, bytes, now),
            _ => {}
        }
    }

    fn chunk(&mut self, h: &Header, index: u16, bytes: &[u8], now: f64) {
        if h.scan_id == 0 || h.chunks == 0 {
            return;
        }
        let identity = (h.session, h.scan_id, h.cut);
        if self.rejected == Some(identity) {
            return;
        }
        if self
            .complete
            .as_ref()
            .is_some_and(|c| (c.session, c.scan_id, c.cut) == identity)
        {
            return; // the carousel again: the scan and its time stay
        }
        let pending = self.pending.get_or_insert_with(|| Pending {
            scan_id: h.scan_id,
            cut: h.cut,
            chunks: h.chunks,
            ..Pending::default()
        });
        if pending.have.contains_key(&index) {
            return;
        }
        let Ok(items) = trade::items(bytes) else {
            return; // dropped like a chunk with a bad check
        };
        pending.bytes += bytes.len();
        if pending.bytes > BUDGET {
            self.pending = None;
            self.rejected = Some(identity);
            self.dropped += 1;
            return;
        }
        pending.have.insert(index, items);
        if pending.have.len() == pending.chunks as usize {
            // `pending` is Some here (it was borrowed above): never the early return
            let Some(done) = self.pending.take() else {
                return;
            };
            self.complete = Some(Arc::new(Scan {
                session: h.session,
                scan_id: done.scan_id,
                cut: done.cut,
                at: now,
                items: done.have.into_values().flatten().collect(),
            }));
        }
    }

    /// The stderr notes for the drops since the last call: one note for any number of new drops
    /// of a kind, so a list repeated on the carousel is said once.
    pub fn notices(&mut self) -> Vec<String> {
        let now = [self.dropped, self.dropped_lists, self.bad_lists];
        let texts = [
            format!("a trade scan was dropped: its chunks passed {BUDGET} bytes"),
            format!(
                "an owned list was dropped: past {} chunks or {LIST_BUDGET} bytes",
                hellolink_format::trade::LIST_CHUNKS
            ),
            "an owned list was dropped: it does not read as section 8 says".to_string(),
        ];
        let said = std::mem::replace(&mut self.said, now);
        (0..3)
            .filter(|&i| now[i] > said[i])
            .map(|i| texts[i].clone())
            .collect()
    }

    fn reject_list(&mut self, identity: (u16, u32)) {
        self.list_rejected.insert(identity);
    }

    fn list_chunk(&mut self, h: &Header, index: u16, bytes: &[u8], now: f64) {
        let identity = (h.session, h.list_id);
        if self.list_rejected.contains(&identity)
            || self
                .lists
                .iter()
                .any(|l| (l.session, l.list_id) == identity)
        {
            return; // dropped before, or the carousel again: the list and its time stay
        }
        let pending = self.list_pending.get_or_insert_with(|| ListPending {
            list_id: h.list_id,
            chunks: h.list_chunks,
            ..ListPending::default()
        });
        if pending.have.contains_key(&index) {
            return;
        }
        let Ok(part) = trade::owned(index, bytes) else {
            self.list_pending = None;
            self.reject_list(identity);
            self.bad_lists += 1;
            return;
        };
        pending.bytes += bytes.len();
        if pending.bytes > LIST_BUDGET {
            self.list_pending = None;
            self.reject_list(identity);
            self.dropped_lists += 1;
            return;
        }
        pending.have.insert(index, part);
        if pending.have.len() < pending.chunks as usize {
            return;
        }
        // whole: read in index order and checked before it is published
        // `list_pending` is Some here (it was borrowed above): never the early return
        let Some(done) = self.list_pending.take() else {
            return;
        };
        let mut head = None;
        let mut auctions = Vec::new();
        for (_, (h0, rows)) in done.have {
            head = head.or(h0);
            auctions.extend(rows);
        }
        match head {
            Some(head)
                if auctions.len() == head.count as usize
                    && auctions.len() <= trade::LIST_AUCTIONS =>
            {
                self.lists.push_back(Arc::new(OwnedList {
                    session: h.session,
                    list_id: h.list_id,
                    at: now,
                    head,
                    auctions,
                }));
                while self.lists.len() > LISTS_KEPT {
                    self.lists.pop_front();
                }
            }
            _ => {
                self.reject_list(identity);
                self.bad_lists += 1;
            }
        }
    }

    /// The complete owned lists kept, newest first.
    pub fn owned(&self) -> Vec<Arc<OwnedList>> {
        self.lists.iter().rev().cloned().collect()
    }

    /// The messages kept, oldest first.
    pub fn messages(&self) -> &[Message] {
        &self.messages
    }

    /// The last complete scan.
    pub fn scan(&self) -> Option<Arc<Scan>> {
        self.complete.clone()
    }

    /// The `trade` block of `/state` at `now`.
    /// Sets why no trade area is read (None: it is read). True when that changed: the reader then
    /// hands the block on, as no frame comes to do it (#475).
    pub fn set_why(&mut self, why: Option<&str>) -> bool {
        let changed = self.why.as_deref() != why;
        self.why = why.map(str::to_owned);
        changed
    }

    pub fn json(&self, now: f64) -> Value {
        let header = self.header.as_ref().map(|h| {
            let flags: Vec<&str> = FLAGS
                .iter()
                .enumerate()
                .filter(|(i, _)| h.flags >> i & 1 == 1)
                .map(|(_, s)| *s)
                .collect();
            let mut out = json!({
                "format": h.format, "session": h.session, "seq": h.seq, "side": h.side,
                "lines": h.lines, "per line": h.per_line, "flags": flags, "money": h.money,
                "bag slots": h.bag_slots, "last seq": h.last_seq,
                "last result": named(&RESULTS, h.last_result),
                "request": named(&REQUESTS, h.request), "request age": h.request_age,
                "mail seq": h.mail_seq, "scan id": h.scan_id, "cut": h.cut, "chunks": h.chunks,
            });
            // formats 2 to 4: the owned list's fields (a format 1 header is as it was)
            if h.format >= 2 {
                out["list id"] = json!(h.list_id);
                out["list chunks"] = json!(h.list_chunks);
            }
            out
        });
        let messages: Vec<Value> = self.messages.iter().map(message_json).collect();
        let scan = match &self.pending {
            Some(p) => json!({
                "scan id": p.scan_id, "cut": p.cut, "chunks": p.chunks,
                "have": p.have.keys().collect::<Vec<_>>(),
            }),
            None => json!({"scan id": null, "cut": null, "chunks": null, "have": []}),
        };
        let complete = self.complete.as_ref().map(
            |c| json!({"scan id": c.scan_id, "cut": c.cut, "at": c.at, "items": c.items.len()}),
        );
        let session = self.header.as_ref().map(|h| h.session);
        let pending = self.list_pending.as_ref().map(|p| {
            json!({"session": session, "list id": p.list_id, "chunks": p.chunks,
                "have": p.have.keys().collect::<Vec<_>>()})
        });
        let newest = self.lists.back().map(|l| {
            json!({"session": l.session, "list id": l.list_id, "at": l.at, "seq": l.head.seq,
                "full": l.head.full, "count": l.head.count, "missing": l.head.missing})
        });
        let hover = self.hover.as_ref().map(|h| {
            json!({"number": h.number, "what": h.what, "text": h.text, "at": h.at, "age": now - h.at})
        });
        // format 3's gossip byte, 1 + n: a gossip window open with n options; null for 0 (none
        // open) and for formats 1 and 2, which have no byte (section 8, "The gossip byte")
        let gossip = self
            .header
            .as_ref()
            .and_then(|h| h.gossip.checked_sub(1))
            .map(|n| json!({"options": n}));
        // format 4's panels byte, bit 1: the client's game menu shown; null before a frame and for
        // formats 1 to 3, which have no byte; other bits ignored (section 8, "The panels byte")
        let game_menu = self
            .header
            .as_ref()
            .filter(|h| h.format >= 4)
            .map(|h| h.panels & 1 == 1);
        json!({
            "at": self.at,
            "age": self.at.map(|at| now - at),
            "header": header,
            "messages": messages,
            "scan": scan,
            "complete": complete,
            "owned": {"pending": pending, "complete": newest},
            "why": self.why,
            "hover": hover,
            "gossip": gossip,
            "game_menu": game_menu,
        })
    }
}

/// A message by name: its number, its kind's name, its body's values by name (a result by name).
fn message_json(m: &Message) -> Value {
    let mut out = Map::new();
    out.insert("number".into(), json!(m.number));
    out.insert("kind".into(), named(&KINDS, m.kind));
    match trade::body_names(m.kind) {
        Some(names) => {
            for (name, &v) in names.iter().zip(&m.values) {
                let value = match u8::try_from(v) {
                    Ok(result) if *name == "result" => named(&RESULTS, result),
                    _ => json!(v),
                };
                out.insert((*name).into(), value);
            }
        }
        None => {
            out.insert("values".into(), json!(m.values));
        }
    }
    Value::Object(out)
}

/// `/trade/scan`: the scan whole.
pub fn scan_json(scan: &Scan) -> Value {
    let items: Vec<Value> = scan
        .items
        .iter()
        .map(|i| {
            json!({
                "id": i.id, "units": i.units, "lowest": i.lowest, "at lowest": i.at_lowest,
                "levels": i.levels, "vendor": i.vendor, "commodity": i.commodity,
            })
        })
        .collect();
    json!({"scan id": scan.scan_id, "cut": scan.cut, "at": scan.at, "items": items})
}

/// `/trade/owned`: one complete owned list whole (section 8, "The reader").
pub fn owned_json(list: &OwnedList) -> Value {
    let h = &list.head;
    let auctions: Vec<Value> = list
        .auctions
        .iter()
        .map(|a| {
            json!({
                "auction id": a.auction_id, "item id": a.item_id, "quantity": a.quantity,
                "price": a.price, "status": a.status,
                "time left": (a.time_left != 255).then_some(a.time_left),
            })
        })
        .collect();
    json!({
        "session": list.session, "list id": list.list_id, "at": list.at,
        "seq": h.seq, "full": h.full, "count": h.count, "missing": h.missing,
        "check of": h.check_of, "sends": h.sends, "own calls": h.own_calls,
        "item": h.item, "bag count": h.bag_count, "auctions": auctions,
    })
}

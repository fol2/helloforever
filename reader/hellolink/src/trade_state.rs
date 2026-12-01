//! What the reader keeps from the trade area's frames (docs/specs/414-strip.md, sections 5 and 6;
//! docs/plans/414-T2.md, steps 6 and 7): the last header, the last 64 messages, and the scan
//! put together from its chunks. Pure: the reader feeds it frames and the API reads it.

use hellolink_format::trade::{self, Chunk, Frame, Header, Item, Message};
use serde_json::{Map, Value, json};
use std::collections::BTreeMap;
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
const RESULTS: [&str; 16] = [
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
];
const REQUESTS: [&str; 5] = ["none", "search", "buy start", "buy confirm", "bid"];
const KINDS: [&str; 8] = [
    "",
    "result",
    "quote",
    "listing",
    "bid",
    "mail taken",
    "sold",
    "refused",
];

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
            self.pending = None;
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
            if !self.messages.iter().any(|k| k.number == m.number) {
                self.messages.push(m.clone());
                if self.messages.len() > MESSAGES {
                    self.messages.remove(0);
                }
            }
        }
        if let Chunk::Good { index, bytes } = &frame.chunk {
            self.chunk(h, *index, bytes, now);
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
            let done = self.pending.take().expect("pending");
            self.complete = Some(Arc::new(Scan {
                session: h.session,
                scan_id: done.scan_id,
                cut: done.cut,
                at: now,
                items: done.have.into_values().flatten().collect(),
            }));
        }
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
    pub fn json(&self, now: f64) -> Value {
        let header = self.header.as_ref().map(|h| {
            let flags: Vec<&str> = FLAGS
                .iter()
                .enumerate()
                .filter(|(i, _)| h.flags >> i & 1 == 1)
                .map(|(_, s)| *s)
                .collect();
            json!({
                "format": h.format, "session": h.session, "seq": h.seq, "side": h.side,
                "lines": h.lines, "per line": h.per_line, "flags": flags, "money": h.money,
                "bag slots": h.bag_slots, "last seq": h.last_seq,
                "last result": named(&RESULTS, h.last_result),
                "request": named(&REQUESTS, h.request), "request age": h.request_age,
                "mail seq": h.mail_seq, "scan id": h.scan_id, "cut": h.cut, "chunks": h.chunks,
            })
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
        json!({
            "at": self.at,
            "age": self.at.map(|at| now - at),
            "header": header,
            "messages": messages,
            "scan": scan,
            "complete": complete,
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
                let value = if *name == "result" && v < 256 {
                    named(&RESULTS, v as u8)
                } else {
                    json!(v)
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

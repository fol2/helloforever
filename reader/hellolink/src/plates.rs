//! `--plates DIR`: a line when the hostile nameplates change (docs/PLATES.md, #378). Stub.

use serde_json::Value;

#[derive(Default)]
pub struct Plates;

impl Plates {
    pub fn new() -> Plates {
        Plates
    }

    pub fn take(&mut self, _event: &Value, _at: f64) -> Option<Value> {
        None
    }
}

pub fn from_replay(_events: &[u8]) -> Result<Vec<Value>, String> {
    Ok(vec![])
}

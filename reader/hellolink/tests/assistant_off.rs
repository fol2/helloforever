//! When the assistant program has nobody to write for (#826): the assistant switched off in the
//! game (object 13 is null), and a new UI session, whose slots begin again.

use hellolink::assistant::Assistant;
use serde_json::{Value, json};

const T0: f64 = 1794516000.0;

fn state(session: i64) -> Value {
    json!({"kind": "state", "session": session, "seq": 1, "depth": 4, "fast": {}})
}

fn object13(v: &Value) -> Value {
    json!({"kind": "object", "id": 13, "format": 1, "text": v.to_string()})
}

fn on(left: Value) -> Value {
    object13(
        &json!({"on": true, "lang": "en", "seq": null, "re": null, "ask": null,
                     "left": left, "taken": 0, "refused": 0, "shown": null}),
    )
}

#[test]
fn with_the_assistant_off_no_set_is_due() {
    let mut b = Assistant::default();
    b.feed(&state(4711), T0);
    b.feed(&object13(&Value::Null), T0);
    assert!(
        b.due(T0).is_none(),
        "off from the start: nobody reads a set"
    );

    b.feed(&on(json!(9)), T0 + 1.0);
    assert!(b.due(T0 + 1.0).is_some(), "switched on: a set at once");

    b.feed(&object13(&Value::Null), T0 + 2.0);
    assert!(
        b.due(T0 + 100.0).is_none(),
        "switched off: no heartbeat either"
    );

    // looks of the map went on while it was off
    b.feed(&on(json!(7)), T0 + 101.0);
    assert!(
        b.due(T0 + 101.0).is_some() && b.left == Some(7),
        "on again: a set at once, for the slots that are next now"
    );
}

#[test]
fn a_new_ui_session_begins_at_the_first_slot() {
    let mut b = Assistant::default();
    b.feed(&state(4711), T0);
    b.feed(&on(json!(9)), T0);
    assert!(b.due(T0).is_some() && b.left == Some(9));
    b.feed(&state(4712), T0 + 5.0);
    assert!(
        b.due(T0 + 5.0).is_none() && b.left.is_none(),
        "a /reload: the old count of slots is forgotten"
    );
    b.feed(&on(Value::Null), T0 + 6.0);
    let set = b.due(T0 + 6.0);
    assert!(
        set.is_some_and(|s| s["session"] == 4712) && b.left.is_none(),
        "a set for the new session at once, for its first slots"
    );
}

//! `builds.jsonl` in the `--fights` folder (docs/FIGHTS.md): each build record of the saved file, kept once, without
//! the add-on's limit.

use hellolink::builds::Archive;
use serde_json::{Value, json};
use std::collections::HashSet;
use std::fs;
use std::ops::RangeInclusive;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU32, Ordering};
use std::time::{Duration, UNIX_EPOCH};

const T: f64 = 1_798_800_000.12;
const GUID: &str = "Player-1-0000ABCD";
/// The saves made so far: the date of each.
static SAVES: AtomicU32 = AtomicU32::new(1_798_000_000);

/// A game folder of this test: the add-ons' folder and the fights folder.
struct Game {
    root: PathBuf,
}

#[expect(
    clippy::unwrap_used,
    reason = "a helper of tests: a failed unwrap is the test's failure"
)]
impl Game {
    fn new(name: &str) -> Game {
        let root = std::env::temp_dir().join(format!("hellolink-b-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(root.join("Interface/AddOns")).unwrap();
        fs::create_dir_all(root.join("WTF/Account/ONE/SavedVariables")).unwrap();
        Game { root }
    }
    fn archive(&self) -> Archive {
        Archive::open(&self.fights(), &self.root.join("Interface/AddOns"))
    }
    fn fights(&self) -> PathBuf {
        self.root.join("fights")
    }
    fn save(&self, file: &str, text: &str) {
        let path = self.root.join("WTF/Account/ONE/SavedVariables").join(file);
        fs::write(&path, text).unwrap();
        // a date of its own, however coarse the file system's clock is
        let at = UNIX_EPOCH + Duration::from_secs(u64::from(SAVES.fetch_add(1, Ordering::SeqCst)));
        let file = fs::File::options().write(true).open(path).unwrap();
        file.set_modified(at).unwrap();
    }
    fn lines(&self) -> Vec<Value> {
        lines(&self.fights().join("builds.jsonl"))
    }
}

fn lines(path: &Path) -> Vec<Value> {
    fs::read_to_string(path)
        .unwrap_or_default()
        .lines()
        .filter_map(|l| serde_json::from_str(l).ok())
        .collect()
}

/// A saved file whose one character has the gear records `ids`.
fn saved(guid: &str, ids: RangeInclusive<u32>) -> String {
    let blobs: String = ids
        .map(|i| {
            format!(
                "[\"g-{i:08x}\"] = {{\n[\"kind\"] = \"gear\",\n[\"data\"] = {{\n[\"head\"] = \"|Hitem:{i}|h\",\n}},\n[\"t\"] = {i},\n}},\n"
            )
        })
        .collect();
    format!(
        "\nHelloForeverDB = {{\n[\"characters\"] = {{\n[\"FakeHunter-TestRealm\"] = {{\n[\"guid\"] = \"{guid}\",\n[\"contextBlobs\"] = {{\n{blobs}}},\n}},\n}},\n}}\n"
    )
}

#[test]
fn more_than_40_records_over_several_saves_and_a_restart_are_all_kept_once() {
    let game = Game::new("many");
    let mut archive = game.archive();
    // the add-on keeps 40: each save has lost the oldest of the one before
    for (n, ids) in [1..=40, 21..=60, 41..=80].into_iter().enumerate() {
        game.save("HelloForever.lua", &saved(GUID, ids));
        assert_eq!(archive.turn(T + n as f64), Vec::<String>::new());
        assert_eq!(archive.turn(T + n as f64), Vec::<String>::new());
    }
    assert_eq!(game.lines().len(), 80);
    // a restart, on the same file and then on a newer one
    let mut archive = game.archive();
    archive.turn(T + 10.0);
    assert_eq!(game.lines().len(), 80, "a restart writes none again");
    game.save("HelloForever.lua", &saved(GUID, 61..=101));
    archive.turn(T + 11.0);
    let all = game.lines();
    let ids: HashSet<&str> = all.iter().filter_map(|l| l["id"].as_str()).collect();
    assert_eq!((all.len(), ids.len()), (101, 101));
    assert_eq!(
        all[0],
        json!({"t": T, "char": GUID, "id": "g-00000001", "kind": "gear", "used": 1,
               "data": {"head": "|Hitem:1|h"}})
    );
}

#[test]
fn the_data_is_as_the_add_on_saved_it() {
    let game = Game::new("data");
    let blob = r#"["p-26f67656"] = {
["kind"] = "pet",
["data"] = {
["name"] = "W\195\182lf",
["level"] = 59,
["ratio"] = 0.5,
["abilities"] = {
{
["spellID"] = 17253,
["autocast"] = true,
},
{
["spellID"] = 16827,
["autocast"] = false,
},
},
},
["t"] = 1798799000,
},
["s-0badcafe"] = {
["kind"] = "sheet",
["data"] = "{\"secret\":[]}",
["t"] = 1798799001,
},
"#;
    let text = saved(GUID, 1..=1).replace("[\"g-00000001\"]", &format!("{blob}[\"g-00000001\"]"));
    game.save("HelloForever.lua", &text);
    game.archive().turn(T);
    let all = game.lines();
    let pet = all.iter().find(|l| l["kind"] == "pet").unwrap();
    assert_eq!(
        pet["data"],
        json!({"name": "W\u{f6}lf", "level": 59, "ratio": 0.5, "abilities": [
            {"spellID": 17253, "autocast": true}, {"spellID": 16827, "autocast": false}]})
    );
    let sheet = all.iter().find(|l| l["kind"] == "sheet").unwrap();
    assert_eq!(sheet["data"], "{\"secret\":[]}");
}

#[test]
fn the_last_save_but_one_and_each_character_count_too() {
    let game = Game::new("bak");
    game.save("HelloForever.lua.bak", &saved(GUID, 1..=3));
    game.save("HelloForever.lua", &saved("Player-1-0000BEEF", 3..=4));
    game.archive().turn(T);
    let pairs: Vec<(Value, Value)> = game
        .lines()
        .iter()
        .map(|l| (l["char"].clone(), l["used"].clone()))
        .collect();
    let (a, b) = (GUID, "Player-1-0000BEEF");
    assert_eq!(
        pairs,
        [(a, 1), (a, 2), (a, 3), (b, 3), (b, 4)].map(|(c, n)| (json!(c), json!(n)))
    );
}

#[test]
fn a_file_cut_short_is_said_once_and_read_when_it_is_whole() {
    let game = Game::new("cut");
    let whole = saved(GUID, 1..=5);
    let mut archive = game.archive();
    game.save("HelloForever.lua", &whole[..whole.len() / 2]);
    assert_eq!(archive.turn(T).len(), 1);
    assert_eq!(archive.turn(T), Vec::<String>::new());
    assert!(game.lines().is_empty());
    game.save("HelloForever.lua", &whole);
    assert_eq!(archive.turn(T), Vec::<String>::new());
    assert_eq!(game.lines().len(), 5);
}

#[test]
fn a_write_that_fails_is_said_once_and_tried_again_and_a_half_line_costs_no_record() {
    let game = Game::new("write");
    let fights = game.fights();
    fs::create_dir_all(&fights).unwrap();
    fs::write(fights.join("builds.jsonl"), "{\"t\":1,\"char\":\"Pla").unwrap();
    game.save("HelloForever.lua", &saved(GUID, 1..=5));
    let mut archive = game.archive();
    let mode = |m| fs::set_permissions(fights.join("builds.jsonl"), fs::Permissions::from_mode(m));
    mode(0o400).unwrap();
    assert_eq!(archive.turn(T).len(), 1);
    // two more saves, and the records read first are in no saved file any more; one of the two is cut short
    game.save("HelloForever.lua.bak", "HelloForeverDB = {");
    game.save("HelloForever.lua", &saved(GUID, 6..=8));
    assert_eq!(archive.turn(T).len(), 1, "the cut file only");
    assert_eq!(archive.turn(T), Vec::<String>::new(), "each is said once");
    mode(0o600).unwrap();
    assert_eq!(archive.turn(T), Vec::<String>::new());
    assert_eq!(game.lines().len(), 8);
}

#[test]
fn with_no_saved_file_nothing_is_written() {
    let game = Game::new("none");
    assert_eq!(game.archive().turn(T), Vec::<String>::new());
    assert!(!game.fights().exists());
}

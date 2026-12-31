//! `package --check`: checks a HelloForever release, as tools/package.py did.
//!
//! The TOC version, `ns.VERSION_FALLBACK` and `ns.SOURCE_REVISION` in Core.lua are the same;
//! CHANGELOG.md has a section for that version; every file the TOC loads exists. It makes no
//! zip: `git archive` does (plan/03-release.md).

use std::fs;
use std::path::Path;
use std::process::Command;

/// Python's str.splitlines(): every line break it knows.
fn lines(text: &str) -> impl Iterator<Item = &str> {
    text.split(|c| {
        matches!(
            c,
            '\n' | '\r'
                | '\x0b'
                | '\x0c'
                | '\x1c'
                | '\x1d'
                | '\x1e'
                | '\u{85}'
                | '\u{2028}'
                | '\u{2029}'
        )
    })
}

/// A text file, its line ends made "\n" (Python's read_text: universal newlines).
fn read(path: &Path) -> Result<String, String> {
    let text = fs::read_to_string(path).map_err(|e| format!("{}: {e}", path.display()))?;
    Ok(text.replace("\r\n", "\n").replace('\r', "\n"))
}

/// The TOC's version and the files it loads, in order.
pub fn toc_info(addon: &Path) -> Result<(String, Vec<String>), String> {
    let (mut version, mut files) = (None, Vec::new());
    for line in lines(&read(&addon.join("HelloForever.toc"))?) {
        let line = line.trim();
        // ^##\s*Version:\s*(\S+)
        let found = line
            .strip_prefix("##")
            .map(str::trim_start)
            .and_then(|l| l.strip_prefix("Version:"))
            .map(str::trim_start)
            .and_then(|l| l.split(char::is_whitespace).next())
            .filter(|v| !v.is_empty());
        if let Some(v) = found {
            version = Some(v.to_string());
        } else if !line.is_empty() && !line.starts_with('#') {
            files.push(line.to_string());
        }
    }
    let version = version.ok_or("HelloForever.toc has no ## Version")?;
    Ok((version, files))
}

/// The first `ns.NAME = "value"` in the text (ns\.NAME\s*=\s*"([^"]+)").
fn assigned<'a>(text: &'a str, name: &str) -> Option<&'a str> {
    let key = format!("ns.{name}");
    text.match_indices(&key).find_map(|(at, _)| {
        let rest = text[at + key.len()..].trim_start();
        let rest = rest.strip_prefix('=')?.trim_start();
        let rest = rest.strip_prefix('"')?;
        let end = rest.find('"')?;
        (end > 0).then(|| &rest[..end])
    })
}

/// Python's \w for one character.
fn word(c: Option<char>) -> bool {
    c.is_some_and(|c| c.is_alphanumeric() || c == '_')
}

/// True when a line starts with `## HelloForever <version>` and a word ends there (re.M, \b).
fn has_section(changelog: &str, version: &str) -> bool {
    let head = format!("## HelloForever {version}");
    changelog.split('\n').any(|line| {
        line.strip_prefix(&head)
            .is_some_and(|rest| word(version.chars().last()) != word(rest.chars().next()))
    })
}

/// Python's repr() of a str, for the messages.
fn repr(s: &str) -> String {
    let quote = if s.contains('\'') && !s.contains('"') {
        '"'
    } else {
        '\''
    };
    let mut out = String::from(quote);
    for c in s.chars() {
        match c {
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if c == quote => {
                out.push('\\');
                out.push(c);
            }
            c if (c as u32) < 0x20 || c as u32 == 0x7f => {
                out.push_str(&format!("\\x{:02x}", c as u32))
            }
            c => out.push(c),
        }
    }
    out.push(quote);
    out
}

/// The release checks; Ok is the version.
pub fn check(root: &Path) -> Result<String, String> {
    let addon = root.join("HelloForever");
    let (version, files) = toc_info(&addon)?;
    let mut problems = Vec::new();
    let core = read(&addon.join("Core.lua"))?;
    for name in ["VERSION_FALLBACK", "SOURCE_REVISION"] {
        match assigned(&core, name) {
            None => problems.push(format!("Core.lua has no ns.{name}")),
            Some(v) if v != version => problems.push(format!(
                "ns.{name} is {} but the TOC says {}",
                repr(v),
                repr(&version)
            )),
            Some(_) => {}
        }
    }
    if !has_section(&read(&root.join("CHANGELOG.md"))?, &version) {
        problems.push(format!(
            "CHANGELOG.md has no '## HelloForever {version}' section"
        ));
    }
    for name in &files {
        if !addon.join(name).is_file() {
            problems.push(format!("the TOC loads {name}, which does not exist"));
        }
    }
    if !problems.is_empty() {
        return Err(format!(
            "release check failed:\n  {}",
            problems.join("\n  ")
        ));
    }
    Ok(version)
}

/// The two Lua suites, as tools/package.py runs them; each line goes to `say`.
pub fn run_tests(root: &Path, say: &mut dyn FnMut(String)) -> Result<(), String> {
    for test in ["tests/id_freshness.lua", "tests/fights_harness_v4.lua"] {
        let shown = format!("lua5.1 {test}");
        let done = Command::new("lua5.1")
            .arg(test)
            .current_dir(root)
            .output()
            .map_err(|e| format!("{shown}: {e}"))?;
        let out = String::from_utf8_lossy(&done.stdout);
        let tail = lines(out.trim())
            .last()
            .filter(|l| !l.is_empty())
            .unwrap_or("(no output)");
        say(format!("  {shown}: {tail}"));
        if !done.status.success() {
            return Err(format!("tests failed: {shown}"));
        }
    }
    Ok(())
}

/// Whether the command runs the tests (`--no-tests`: skip them).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Tests {
    Run,
    Skip,
}

/// The whole command: checks, and the tests unless `Tests::Skip`. Each line of output goes to `say`.
pub fn package(root: &Path, tests: Tests, say: &mut dyn FnMut(String)) -> Result<(), String> {
    let version = check(root)?;
    say(format!(
        "HelloForever {version}: TOC, VERSION_FALLBACK, SOURCE_REVISION and CHANGELOG agree"
    ));
    if tests == Tests::Run {
        run_tests(root, say)?;
    }
    Ok(())
}

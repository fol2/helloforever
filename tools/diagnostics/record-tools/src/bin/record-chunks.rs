//! One line per recorded frame: its time, seq, the chunk it carries (object version index/count
//! bytes; `DROPPED (why)` when the frame had a chunk whose own check failed; `-` for none) and the directory's version of the given objects. #395: shows which chunks of a send
//! arrived. usage: record-chunks [OBJECT ...] < RECORD.jsonl
use record_tools::{bytes, field};
use std::io::BufRead;

fn main() {
    let ids: Vec<u8> = std::env::args()
        .skip(1)
        .filter_map(|a| a.parse().ok())
        .collect();
    for line in std::io::stdin().lock().lines() {
        let line = line.unwrap_or_else(|e| {
            eprintln!("the record could not be read: {e}");
            std::process::exit(2)
        });
        let (Some(t), Some(hex)) = (field(&line, "\"t\":"), field(&line, "\"frame\":\"")) else {
            continue;
        };
        let Some(data) = bytes(hex) else {
            println!("{t} ERR the frame is not whole hex");
            continue;
        };
        match hellolink::strip2::unpack_three(&data) {
            Ok(f) => {
                // a chunk whose own check failed is dropped by the decoder: say so, with its reason
                let dropped = hellolink_format::three::unpack(&data)
                    .ok()
                    .and_then(|(_, why)| why);
                let chunk = f.chunk.as_ref().map_or_else(
                    || dropped.map_or("-".into(), |why| format!("DROPPED ({why})")),
                    |c| {
                        format!(
                            "{} v{:04x} {}/{} {}B",
                            c.oid,
                            c.version,
                            c.index + 1,
                            c.count,
                            c.data.len()
                        )
                    },
                );
                let dir: Vec<String> = f
                    .directory
                    .unwrap_or_default()
                    .iter()
                    .filter(|(id, _)| ids.contains(id))
                    .map(|(id, v)| format!("{id}:{v:04x}"))
                    .collect();
                println!(
                    "{t} seq={} bytes={} chunk={chunk} dir={}",
                    f.seq,
                    hex.len() / 2,
                    dir.join(",")
                );
            }
            Err(e) => println!("{t} ERR {e}"),
        }
    }
}

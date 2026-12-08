// The capture tool's rules (docs/specs/409.md, section 11, "The tool's rules").
//
// Build and run, on Linux or macOS:
//   swiftc -parse-as-library -swift-version 5 -D STRIP_RULES_TEST \
//       tools/strip_capture.swift tests/strip_capture_rules_test.swift -o <file> && <file>
// With STRIP_RULES_TEST the tool's source gives its rules only: no Apple import, no stream.
// These checks use the tool's real control, saver, append, cut and stop code. Only the
// encoder (a fixed JPEG-like byte run), the clock where named, the append call where named,
// and a blocking double at the saver's two steps are fakes. Every wait has a limit.

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Foundation   // the test only: JSONSerialization; the tool's rules import none of it

var checks = 0
var failures = 0

func check(_ ok: Bool, _ name: String) {
    checks += 1
    if !ok {
        failures += 1
        print("FAIL: \(name)")
    }
}

// --- Files ---

func tempFolder() -> String {
    let base = getenv("TMPDIR").map { String(cString: $0) } ?? "/tmp"
    var template = Array((base.hasSuffix("/") ? base : base + "/").utf8CString.dropLast())
    template.append(contentsOf: Array("strip_rules.XXXXXX".utf8CString))
    guard let made = mkdtemp(&template) else { fatalError("no temporary folder") }
    return String(cString: made)
}

func writeFile(_ path: String, _ text: String) {
    let fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
    precondition(fd >= 0, "cannot write \(path)")
    let bytes = Array(text.utf8)
    _ = bytes.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
    close(fd)
}

func readFile(_ path: String) -> String? {
    let fd = open(path, O_RDONLY)
    guard fd >= 0 else { return nil }
    defer { close(fd) }
    var out: [UInt8] = []
    var buffer = [UInt8](repeating: 0, count: 4096)
    while true {
        let n = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
        if n <= 0 { break }
        out.append(contentsOf: buffer[0..<n])
    }
    return String(decoding: out, as: UTF8.self)
}

func exists(_ path: String) -> Bool { access(path, F_OK) == 0 }

func names(_ folder: String) -> [String] {
    guard let d = opendir(folder) else { return [] }
    defer { closedir(d) }
    var out: [String] = []
    while let entry = readdir(d) {
        let name = withUnsafePointer(to: &entry.pointee.d_name) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
        if name != ".", name != ".." { out.append(name) }
    }
    return out.sorted()
}

func devIno(_ path: String) -> (UInt64, UInt64) {
    var st = stat()
    precondition(stat(path, &st) == 0, "no \(path)")
    return (UInt64(truncatingIfNeeded: st.st_dev), UInt64(truncatingIfNeeded: st.st_ino))
}

/// A fresh recording folder with an empty shots.jsonl, as the reader makes it (section 8).
func recording() -> String {
    let dir = tempFolder() + "/rec with space"
    precondition(mkdir(dir, 0o755) == 0)
    writeFile(dir + "/shots.jsonl", "")
    return dir
}

func lines(_ dir: String) -> [String] {
    (readFile(dir + "/shots.jsonl") ?? "").split(separator: "\n", omittingEmptySubsequences: false)
        .map(String.init).filter { !$0.isEmpty }
}

/// The number after `"key": ` in a line, if any.
func field(_ line: String, _ key: String) -> UInt64? {
    let marker = Array("\"\(key)\": ".utf8)
    let bytes = Array(line.utf8)
    guard bytes.count >= marker.count else { return nil }
    for i in 0...(bytes.count - marker.count) where Array(bytes[i..<(i + marker.count)]) == marker {
        var j = i + marker.count
        var value: UInt64 = 0
        var any = false
        while j < bytes.count, bytes[j] >= 48, bytes[j] <= 57 {
            value = value * 10 + UInt64(bytes[j] - 48)
            j += 1
            any = true
        }
        return any ? value : nil
    }
    return nil
}

func has(_ line: String, _ part: String) -> Bool {
    let a = Array(line.utf8), b = Array(part.utf8)
    guard a.count >= b.count else { return false }
    if b.isEmpty { return true }
    for i in 0...(a.count - b.count) where Array(a[i..<(i + b.count)]) == b { return true }
    return false
}

/// A line the walker can parse: one JSON object.
/// The manifests' JSON, by the standard decoder (JSONSerialization): one object a line, of
/// strings, whole numbers and objects. Two records on one line, or any other value, give nil.
indirect enum JSON: Equatable {
    case number(Int64)
    case string(String)
    case object([String: JSON])
}

func convert(_ value: Any) -> JSON? {
    if let text = value as? String { return .string(text) }
    if let map = value as? [String: Any] {
        var out: [String: JSON] = [:]
        for (key, v) in map {
            guard let c = convert(v) else { return nil }
            out[key] = c
        }
        return .object(out)
    }
    if let whole = value as? Int { return .number(Int64(whole)) }
    if let number = value as? NSNumber { return .number(number.int64Value) }
    return nil
}

final class JSONReader {
    let b: [UInt8]
    var i = 0

    init(_ text: String) { b = Array(text.utf8) }

    func space() { while i < b.count, b[i] == 32 { i += 1 } }

    func string() -> String? {
        guard i < b.count, b[i] == 34 else { return nil }
        i += 1
        var out: [UInt8] = []
        while i < b.count, b[i] != 34 {
            if b[i] == 92 || b[i] < 32 { return nil }
            out.append(b[i])
            i += 1
        }
        guard i < b.count else { return nil }
        i += 1
        return String(decoding: out, as: UTF8.self)
    }

    func number() -> JSON? {
        let start = i
        if i < b.count, b[i] == 45 { i += 1 }
        let digits = i
        while i < b.count, b[i] >= 48, b[i] <= 57 { i += 1 }
        guard i > digits else { return nil }
        return Int64(String(decoding: b[start..<i], as: UTF8.self)).map { .number($0) }
    }

    func value() -> JSON? {
        space()
        guard i < b.count else { return nil }
        if b[i] == 123 { return object().map { .object($0) } }
        if b[i] == 34 { return string().map { .string($0) } }
        return number()
    }

    func object() -> [String: JSON]? {
        guard i < b.count, b[i] == 123 else { return nil }
        i += 1
        var out: [String: JSON] = [:]
        space()
        if i < b.count, b[i] == 125 {
            i += 1
            return out
        }
        while true {
            space()
            guard let key = string() else { return nil }
            space()
            guard i < b.count, b[i] == 58 else { return nil }
            i += 1
            guard let v = value(), out[key] == nil else { return nil }
            out[key] = v
            space()
            guard i < b.count else { return nil }
            if b[i] == 44 {
                i += 1
                continue
            }
            if b[i] == 125 {
                i += 1
                return out
            }
            return nil
        }
    }
}

/// The strict one-record check in front of the standard decoder: one object, nothing after it.
/// JSONSerialization alone took two records on one line or a trailing comma (CI run 47648994600).
func oneRecord(_ line: String) -> Bool {
    let reader = JSONReader(line)
    guard reader.object() != nil else { return false }
    reader.space()
    return reader.i == reader.b.count
}

func json(_ line: String) -> [String: JSON]? {
    guard !has(line, "\n"), oneRecord(line),
          let any = try? JSONSerialization.jsonObject(with: Data(line.utf8)),
          case .object(let map)? = convert(any) else { return nil }
    return map
}

func parses(_ line: String) -> Bool { json(line) != nil }

func ms() -> UInt64 { uptimeNs() / 1_000_000 }

/// Polls `condition` every millisecond for at most `limit` ms.
@discardableResult
func waitFor(_ limit: UInt64, _ condition: () -> Bool) -> Bool {
    let start = ms()
    while !condition() {
        if ms() - start > limit { return false }
        usleep(1000)
    }
    return true
}

// --- Doubles ---

/// The encoder of a copied sample: a fixed JPEG-like byte run at `scale`.
func fakeJPEG(_ scale: Double) -> Encoded? {
    Encoded(bytes: [0xFF, 0xD8, 0xFF, 0xD9], w: Int(1728 * scale), h: Int(1117 * scale))
}

/// A capture stream's sample: the stream gives it back only when nothing holds it.
final class Sample {}

/// A blocking double: `block` waits until `release`, or at most 5 s (a test never hangs).
final class Blocker {
    let m = Monitor()
    var armed = true
    var entered = false
    var released = false

    func block() {
        let mine: Bool = m.with {
            guard armed else { return false }
            armed = false
            entered = true
            return true
        }
        guard mine else { return }
        _ = waitFor(5000) { m.with { released } }
    }

    func release() { m.with { released = true } }
    var reached: Bool { m.with { entered } }
}

/// One tool's control, with a recorded stderr and the fakes it is given.
final class Rig {
    let m = Monitor()
    var replies: [String] = []
    var scheduled: [() -> Void] = []
    var scheduledMs: [UInt64] = []
    var clock: UInt64 = 1_000_000_000
    var tick: UInt64 = 0          // added to the fake clock at each read
    var realClock = true
    var probe = false             // offer a sample from inside the `shots: on` write
    var probed: UInt64?
    var control: ShotsControl!

    init(shotsMode: Bool = true,
         append: @escaping (Int32, [UInt8]) -> Int = posixAppend,
         cut: @escaping (Int32, Int64) -> Int32 = { ftruncate($0, off_t($1)) },
         hook: @escaping (SaverStep) -> Void = { _ in },
         band: BandControl? = nil) {
        control = ShotsControl(
            shotsMode: shotsMode, pid: 4242,
            now: { [unowned self] in
                self.m.with {
                    if self.realClock { return uptimeNs() }
                    let t = self.clock
                    self.clock += self.tick
                    return t
                }
            },
            say: { [unowned self] line in
                let probing: Bool = self.m.with {
                    self.replies.append(line)
                    return self.probe && line.hasPrefix("shots: on ")
                }
                if probing {
                    let order = self.offer(1)
                    self.m.with { self.probed = order }
                }
            },
            append: append, hook: hook,
            schedule: { [unowned self] ms, run in self.m.with { self.scheduledMs.append(ms); self.scheduled.append(run) } },
            cut: cut, band: band)
    }

    var said: [String] { m.with { replies } }
    func saidLine(_ line: String) -> Bool { said.contains(line) }

    /// A fake JPEG of the window at `scale`: the copy and the encoder are the only fakes of the
    /// saving path.
    func offer(_ displayNs: UInt64) -> UInt64 {
        control.offer(displayNs: displayNs, callbackNs: displayNs + 5) { fakeJPEG }
    }

    func idle() -> Bool { waitFor(3000) { control.saverIdle } }

    /// Offers one sample and waits until the saver has handled it.
    @discardableResult
    func save(_ displayNs: UInt64) -> UInt64 {
        let order = offer(displayNs)
        _ = idle()
        return order
    }

    func shots(_ dir: String, every: Int = 1, cap: Int = 100, order: UInt64 = 7, msLeft: UInt64 = 60_000,
               dev: UInt64? = nil, ino: UInt64? = nil) {
        let (d, i) = devIno(dir)
        control.handle("shots \(every) 0.5 \(msLeft) \(cap) \(order) \(dev ?? d) \(ino ?? i) \(dir)")
    }

    func start(_ dir: String, every: Int = 1, cap: Int = 100, order: UInt64 = 7) {
        shots(dir, every: every, cap: cap, order: order)
        control.handle("shots go \(order)")
    }
}

func endLines(_ dir: String) -> [String] { lines(dir).filter { has($0, "\"end\": ") } }
func savedLines(_ dir: String) -> [String] { lines(dir).filter { has($0, "\"file\": ") } }
func dropLines(_ dir: String) -> [String] { lines(dir).filter { has($0, "\"dropped\": ") } }

func dropsTotal(_ dir: String) -> UInt64 {
    dropLines(dir).reduce(0) { sum, line in
        sum + ["busy", "no_display_time", "exists", "write"].reduce(0) { $0 + (field(line, $1) ?? 0) }
    }
}

func jpegs(_ dir: String) -> [String] { names(dir).filter { $0.hasSuffix(".jpg") } }

/// The band that a 1:1 sample at `t` gets, or nil when it is held back (or is a layout record).
func bandAt(_ band: BandControl?, _ t: UInt64) -> BandRect? {
    if case .band(let rect)? = band?.take(oneToOne: true, nowNs: t) { return rect }
    return nil
}

@main
enum RulesTest {
    static func main() {
        oneToOneCheck()
        headerAndTime()
        parser()
        controlSteps()
        selection()
        saverFailures()
        tornTail()
        existsPartsCap()
        reconcile()
        blockedBefore()
        blockedAfter()
        sampleLetGo()
        deadlineAndInput()
        folderChecks()
        deadlineAtReceipt()
        onBeforeSelection()
        oneFrameFails()
        summaryKeepsCounts()
        cutFails()
        blockedFinalWrite()
        offDuringOwnEnd()
        writeDuringStop()
        bandLine()
        findPace()
        print("== \(checks) checks, \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }

    // the 1:1 check, each field alone; the band inside the buffer (section 3, section 2)
    static func oneToOneCheck() {
        let window = WindowGeometry(pointsW: 1728, pointsH: 1117, scale: 2, pixelsW: 3456, pixelsH: 2234)
        func ok(_ x: Double = 0, _ y: Double = 0, _ w: Double = 1728, _ h: Double = 1117, contentScale: Double = 1,
                scaleFactor: Double = 2, bw: Int = 3456, bh: Int = 2234) -> Bool {
            oneToOne(contentRect: (x: x, y: y, w: w, h: h), contentScale: contentScale, scaleFactor: scaleFactor,
                     bufferW: bw, bufferH: bh, window: window)
        }
        check(ok(), "1:1: a sample of the window at its start is eligible")
        check(!ok(1), "1:1: contentRect x not 0 refused")
        check(!ok(0, 1), "1:1: contentRect y not 0 refused")
        check(!ok(0, 0, 1727), "1:1: contentRect width not the window's points refused")
        check(!ok(0, 0, 1728, 1116), "1:1: contentRect height not the window's points refused")
        check(!ok(contentScale: 0.5), "1:1: contentScale not 1 refused")
        check(!ok(contentScale: 0.9995), "1:1: contentScale near 1 refused (no tolerance)")
        check(!ok(contentScale: 1.0005), "1:1: contentScale just over 1 refused (no tolerance)")
        check(!ok(scaleFactor: 1.9995), "1:1: scaleFactor near the backing scale refused (no tolerance)")
        check(ok(0.0004, 0, 1728.0004), "1:1: contentRect within 0.001 of the window's points taken (points from pixels)")
        check(!ok(scaleFactor: 1), "1:1: scaleFactor not the start's backing scale refused")
        check(!ok(bw: 3455), "1:1: buffer width not the window's pixels refused")
        check(!ok(bh: 2233), "1:1: buffer height not the window's pixels refused")

        check(bandInside(x: 0, y: 0, w: 3456, h: 8, width: 3456, height: 2234), "band: the whole width inside")
        check(bandInside(x: 10, y: 2226, w: 100, h: 8, width: 3456, height: 2234), "band: at the bottom edge inside")
        check(!bandInside(x: 0, y: 0, w: 3457, h: 8, width: 3456, height: 2234), "band: one pixel too wide refused")
        check(!bandInside(x: 1, y: 0, w: 3456, h: 8, width: 3456, height: 2234), "band: past the right edge refused")
        check(!bandInside(x: 0, y: 2227, w: 10, h: 8, width: 3456, height: 2234), "band: past the bottom refused")
        check(!bandInside(x: -1, y: 0, w: 10, h: 8, width: 3456, height: 2234), "band: a negative x refused")
        check(!bandInside(x: 0, y: -1, w: 10, h: 8, width: 3456, height: 2234), "band: a negative y refused")
        check(!bandInside(x: 0, y: 0, w: 0, h: 8, width: 3456, height: 2234), "band: an empty band refused")
        check(!bandInside(x: Int.max, y: 0, w: 10, h: 8, width: 3456, height: 2234), "band: x Int.max refused, no trap")
        check(!bandInside(x: 1, y: 0, w: Int.max, h: 8, width: 3456, height: 2234), "band: width Int.max refused, no trap")
        check(!bandInside(x: 0, y: Int.max, w: 10, h: 8, width: 3456, height: 2234), "band: y Int.max refused, no trap")
        check(!bandInside(x: 0, y: 1, w: 10, h: Int.max, width: 3456, height: 2234), "band: height Int.max refused, no trap")
        check(json("{\"a\": 1}{\"b\": 2}") == nil && json("{\"a\": 1,}") == nil
              && json("{\"a\": {\"b\": 2}, \"c\": \"d\"}") != nil, "the test's JSON decoder refuses two records and a trailing comma")
    }

    // HLC2's 32-byte header (section 5); display_ns from ticks (section 9)
    static func headerAndTime() {
        let head = hlc2Header(width: 3, height: 2, flags: 1, displayNs: 0x0102_0304_0506_0708, order: 9)
        check(head.count == 32, "HLC2: the header is 32 bytes")
        check(Array(head[0..<4]) == Array("HLC2".utf8), "HLC2: the magic")
        check(Array(head[4..<16]) == [3, 0, 0, 0, 2, 0, 0, 0, 1, 0, 0, 0], "HLC2: width, height, flags, little-endian")
        check(Array(head[16..<24]) == [8, 7, 6, 5, 4, 3, 2, 1], "HLC2: display_ns, little-endian")
        check(Array(head[24..<32]) == [9, 0, 0, 0, 0, 0, 0, 0], "HLC2: order, little-endian")
        check(nanoseconds(ticks: 24_000_000, numer: 125, denom: 3) == 1_000_000_000, "time: 24 MHz ticks at 125/3")
        check(nanoseconds(ticks: 1 << 50, numer: 125, denom: 3) == UInt64(1 << 50) / 3 * 125 + (UInt64(1 << 50) % 3) * 125 / 3,
              "time: large tick counts do not overflow")
    }

    // the control parser: each verb with its order (section 4)
    static func parser() {
        let line = ShotsLine(every: 20, scale: 0.5, msLeft: 600_000, cap: 1800, order: 1765031234567,
                             dev: 16777234, ino: 42, dir: "/tmp/a folder/with spaces")
        check(parseControl("shots 20 0.5 600000 1800 1765031234567 16777234 42 /tmp/a folder/with spaces") == .shots(line),
              "parse: shots with a folder that holds spaces")
        check(parseControl("shots go 1765031234567") == .go(1765031234567), "parse: shots go <order>")
        check(parseControl("shots off 1765031234567") == .off(1765031234567), "parse: shots off <order>")
        check(parseControl("frames 3 0.5 1765031234567 10 /tmp/x") == .frames, "parse: a frames line is known as gone")
        check(parseControl("shots go") == .unknown, "parse: go with no order refused")
        check(parseControl("shots go 0") == .unknown, "parse: order 0 refused")
        check(parseControl("shots off x") == .unknown, "parse: off with a bad order refused")
        check(parseControl("shots 0 0.5 1000 1 7 1 2 /tmp") == .unknown, "parse: every 0 refused")
        check(parseControl("shots 601 0.5 1000 1 7 1 2 /tmp") == .unknown, "parse: every 601 refused")
        check(parseControl("shots 600 0.5 1000 1 7 1 2 /tmp") != .unknown, "parse: every 600 taken")
        check(parseControl("shots 20 0.2 1000 1 7 1 2 /tmp") == .unknown, "parse: scale 0.2 refused")
        check(parseControl("shots 20 1.1 1000 1 7 1 2 /tmp") == .unknown, "parse: scale 1.1 refused")
        check(parseControl("shots 20 0.5 0 1 7 1 2 /tmp") == .unknown, "parse: ms_left 0 refused")
        check(parseControl("shots 20 0.5 1000 0 7 1 2 /tmp") == .unknown, "parse: cap 0 refused")
        check(parseControl("shots 20 0.5 1000 1 0 1 2 /tmp") == .unknown, "parse: order 0 refused in shots")
        check(parseControl("shots 20 0.5 1000 1 7 1 2 tmp") == .unknown, "parse: a relative folder refused")
        check(parseControl("shots 20 0.5 1000 1 7 1 2") == .unknown, "parse: a shots line with no folder refused")
        check(parseControl("stop") == .unknown, "parse: another word refused")
        check(parseControl("band 2 1 40 2") == .band(BandRect(x: 2, y: 1, w: 40, h: 2)), "parse: band <x> <y> <w> <h>")
        check(parseControl("band -1 0 10 8") == .band(BandRect(x: -1, y: 0, w: 10, h: 8)),
              "parse: a band with a negative x is parsed (the window check refuses it)")
        check(parseControl("band 1 2 3") == .unknown, "parse: a band with three numbers refused")
        check(parseControl("band 1 2 3 4 5") == .unknown, "parse: a band with five numbers refused")
        check(parseControl("band 1 2 3 x") == .unknown, "parse: a band with a word for a number refused")
        check(parseControl("band") == .unknown, "parse: a band with no numbers refused")
    }

    // a `band` line (#651): checked against the window, applied from the next sample, answered on stderr
    static func bandLine() {
        let whole = BandRect(x: 0, y: 0, w: 2560, h: 1440)
        let band = BandControl(band: whole, width: 2560, height: 1440, find: false)
        check(bandAt(band, 1) == whole, "band: the stream's band before any band line")
        check(band.set(BandRect(x: 2, y: 1, w: 40, h: 8)) == "band: on 2 1 40 8", "band: a band inside the window is on")
        check(bandAt(band, 2) == BandRect(x: 2, y: 1, w: 40, h: 8), "band: the next sample takes the new band")
        check(band.set(BandRect(x: 2530, y: 0, w: 40, h: 8)) == "band: refused 2530 0 40 8 outside the window",
              "band: a band past the right edge is refused")
        check(band.set(BandRect(x: -1, y: 0, w: 40, h: 8)) == "band: refused -1 0 40 8 outside the window",
              "band: a negative x is refused")
        check(band.set(BandRect(x: 0, y: 0, w: 0, h: 8)) == "band: refused 0 0 0 8 outside the window",
              "band: an empty band is refused")
        check(bandAt(band, 3) == BandRect(x: 2, y: 1, w: 40, h: 8), "band: a refused band keeps the band before it")
        check(band.set(whole) == "band: on 0 0 2560 1440" && bandAt(band, 4) == whole, "band: the whole window again")

        let rig = Rig(band: BandControl(band: whole, width: 2560, height: 1440, find: true))
        rig.control.handle("band 2 1 40 8")
        rig.control.handle("band 2600 0 10 8")
        rig.control.handle("band 2 1 40")
        rig.control.handle("band 2 1 bad 40 2")
        check(rig.said == ["band: on 2 1 40 8", "band: refused 2600 0 10 8 outside the window",
                           "control: not understood: band 2 1 40", "control: not understood: band 2 1 bad 40 2"],
              "band: the control answers each band line, in order (\(rig.said))")
        check(bandAt(rig.control.band, 5) == BandRect(x: 2, y: 1, w: 40, h: 8), "band: the control's line moves the band")

        let malformed = Rig(band: BandControl(band: whole, width: 2560, height: 1440, find: true))
        check(bandAt(malformed.control.band, 10) == whole, "band: a find stream's first sample")
        malformed.control.band?.sent(endNs: 11)
        malformed.control.handle("band 2 1 bad 40 2")
        check(malformed.saidLine("control: not understood: band 2 1 bad 40 2"), "band: a band line with a word inside is not understood")
        check(bandAt(malformed.control.band, 12) == nil, "band: a malformed band line keeps the pace")
        check(bandAt(malformed.control.band, 11 + BandControl.findPaceNs) == whole, "band: a malformed band line keeps the band")

        let bandOnly = Rig(shotsMode: false)
        bandOnly.control.handle("band 2 1 40 8")
        check(bandOnly.saidLine("band: refused 2 1 40 8 not started with --shots"), "band: a tool with no --shots refuses band")
    }

    // `--find` (#651): until the first accepted band, at most one pixel frame each 100 ms, counted
    // from the end of the last pixel frame's write (round 1 of #653); layout records are not paced
    // and start no wait; after the band, every sample
    static func findPace() {
        let ms: UInt64 = 1_000_000
        let t0: UInt64 = 5_000 * ms
        let whole = BandRect(x: 0, y: 0, w: 2560, h: 1440)
        let band = BandControl(band: whole, width: 2560, height: 1440, find: true)
        check(bandAt(band, t0) == whole, "find: the first sample is sent at once")
        check(bandAt(band, t0 + 1) == whole, "find: a pixel frame that was not written starts no wait")
        band.sent(endNs: t0 + 120 * ms)   // a slow writer: the write ends 120 ms after the sample
        check(bandAt(band, t0 + 121 * ms) == nil,
              "find: a sample right after a slow write is held back (the wait counts from the write's end)")
        check(bandAt(band, t0 + 220 * ms - 1) == nil, "find: just under 100 ms after the write's end: held back")
        check(bandAt(band, t0 + 220 * ms) == whole, "find: 100 ms after the write's end: sent")
        band.sent(endNs: t0 + 225 * ms)
        check(band.take(oneToOne: false, nowNs: t0 + 230 * ms) == .layout,
              "find: a layout record passes while the wait holds pixel frames back")
        check(bandAt(band, t0 + 240 * ms) == nil, "find: a layout record does not end the wait")
        check(band.take(oneToOne: false, nowNs: t0 + 300 * ms) == .layout, "find: a second layout record passes")
        check(bandAt(band, t0 + 325 * ms - 1) == nil && bandAt(band, t0 + 325 * ms) == whole,
              "find: the wait counts from the last pixel write, not from a layout record")
        band.sent(endNs: t0 + 330 * ms)
        check(band.set(BandRect(x: 9000, y: 0, w: 10, h: 8)) == "band: refused 9000 0 10 8 outside the window",
              "find: a refused band")
        check(bandAt(band, t0 + 331 * ms) == nil, "find: a refused band keeps the wait")
        let row = BandRect(x: 0, y: 0, w: 2560, h: 8)
        check(band.set(row) == "band: on 0 0 2560 8", "find: an accepted band")
        check(bandAt(band, t0 + 332 * ms) == row, "find: after the first accepted band, the next sample is sent, with the new band")
        band.sent(endNs: t0 + 333 * ms)
        check(bandAt(band, t0 + 333 * ms + 1) == row, "find: after the first accepted band, no wait after a write")
        check(band.set(whole) == "band: on 0 0 2560 1440" && bandAt(band, t0 + 334 * ms) == whole,
              "find: a later band brings no wait back")

        let plain = BandControl(band: whole, width: 2560, height: 1440, find: false)
        check(bandAt(plain, t0) == whole, "find: without --find a sample is sent")
        plain.sent(endNs: t0 + 1)
        check(bandAt(plain, t0 + 2) == whole, "find: without --find no wait after a write")
        check(plain.take(oneToOne: false, nowNs: t0 + 3) == .layout, "find: without --find a layout record passes")
    }

    // ready, go, the scope of each reply; frames gone; shots while open is busy
    static func controlSteps() {
        let dir = recording()
        let rig = Rig()
        rig.control.handle("frames 3 0.5 1765031234567 10 /tmp/x")
        check(rig.saidLine("control: frames is gone (#409)"), "control: a frames line is answered, no second stream")
        rig.shots(dir, order: 7)
        check(rig.saidLine("shots: ready 7"), "control: shots gives shots: ready <order>")
        check(rig.offer(1000) == 0, "control: no selection between ready and go")
        check(rig.control.saverIdle && lines(dir).isEmpty, "control: nothing saved before go")
        rig.control.handle("shots go 8")
        check(!rig.said.contains { $0.hasPrefix("shots: on") }, "control: a go for another order is ignored")
        check(rig.offer(1001) == 0, "control: still no selection after a go for another order")
        rig.control.handle("shots go 7")
        let on = rig.said.first { $0.hasPrefix("shots: on 7 4242 ") }
        check(on != nil, "control: go gives shots: on <order> <pid> <uptime_ns>")
        check(on.flatMap { UInt64($0.split(separator: " ").last!) }.map { $0 > 0 } == true, "control: shots: on carries uptime_ns")
        check(rig.save(2000) == 7, "control: a sample after go is selected with its order")
        rig.control.handle("shots off 8")
        check(!rig.saidLine("shots: off 8") && !rig.saidLine("shots: off 7"), "control: an off for another order is ignored")
        check(rig.save(3000) == 7, "control: saving goes on after an off for another order")
        rig.shots(recording(), order: 9)
        check(rig.saidLine("shots: busy 9"), "control: shots while a saving is open is refused busy")
        rig.control.handle("shots off 7")
        check(rig.saidLine("shots: off 7"), "control: off gives shots: off <order>")
        check(rig.offer(4000) == 0, "control: no selection after off")
        let end = endLines(dir)
        check(end.count == 1 && has(end[0], "\"pid\": 4242") && has(end[0], "\"end\": \"off\""),
              "control: the end line carries pid and end off")
        check(savedLines(dir).count == 2, "control: one line per saved frame")

        let bandOnly = Rig(shotsMode: false)
        bandOnly.shots(recording(), order: 5)
        check(bandOnly.said.contains { $0.hasPrefix("shots: refused 5 ") }, "control: a band-only tool refuses shots")
        bandOnly.control.handle("hello")
        check(bandOnly.saidLine("control: not understood: hello"), "control: an unknown line is named")
    }

    // every n-th eligible sample, from the first one after go (section 4)
    static func selection() {
        let dir = recording()
        let rig = Rig()
        rig.start(dir, every: 3)
        var picked: [Int] = []
        for i in 1...7 where rig.save(UInt64(10_000 + i)) == 7 { picked.append(i) }
        check(picked == [1, 4, 7], "every 3: the first eligible sample and each third after it (\(picked))")
        rig.control.handle("shots off 7")
        let end = endLines(dir).first ?? ""
        check(field(end, "eligible") == 7 && field(end, "selected") == 3 && field(end, "saved") == 3,
              "every 3: the end line counts 7 eligible, 3 selected, 3 saved")
        check(jpegs(dir) == ["10001.jpg", "10004.jpg", "10007.jpg"], "every 3: the JPEGs by display_ns")
        check(savedLines(dir).allSatisfy(parses), "every 3: each saved line parses")
        check(has(savedLines(dir).first ?? "", "\"file\": \"10001.jpg\", \"w\": 864, \"h\": 558, \"every\": 3, \"order\": 7"),
              "every 3: the line's file, size, every and order")
    }

    // an append that fails or writes short after the link removes the JPEG and stops saving
    static func saverFailures() {
        for (name, how) in [("fails", -1), ("writes short", 10)] {
            let dir = recording()
            let failing = Monitor()
            var fail = false
            let rig = Rig(append: { fd, bytes in
                if failing.with({ fail }) {
                    if how < 0 { return -1 }
                    return bytes.withUnsafeBytes { write(fd, $0.baseAddress, how) }
                }
                return posixAppend(fd, bytes)
            })
            rig.start(dir)
            rig.save(100)
            let before = readFile(dir + "/shots.jsonl") ?? ""
            failing.with { fail = true }
            rig.save(200)
            check(!exists(dir + "/200.jpg"), "append \(name): the JPEG is removed")
            check(exists(dir + "/100.jpg"), "append \(name): the earlier JPEG stays")
            check(readFile(dir + "/shots.jsonl") == before, "append \(name): the file is cut back to its last good offset")
            check(rig.saidLine("shots: write 7"), "append \(name): shots: write <order> on stderr")
            check(rig.saidLine("shots: off 7"), "append \(name): the saving ends")
            failing.with { fail = false }
            check(rig.offer(300) == 0 && !exists(dir + "/300.jpg"), "append \(name): no selection after it")
            check(!names(dir).contains { $0.hasSuffix(".part") }, "append \(name): no .part is left")
        }
    }

    // a later tool of the same order cuts a torn tail; a line that lacks only its newline is cut and not counted
    static func tornTail() {
        let dir = recording()
        let first = Rig()
        first.start(dir)
        first.save(100)
        first.control.abandon()   // SIGTERM: no end line
        let good = readFile(dir + "/shots.jsonl") ?? ""
        writeFile(dir + "/shots.jsonl", good + "{\"display_ns\": 200, \"callback_ns\": 2")
        let second = Rig()
        second.shots(dir, cap: 2)
        check(second.saidLine("shots: ready 7"), "torn tail: a later tool of the same order is ready")
        check(readFile(dir + "/shots.jsonl") == good, "torn tail: the bytes after the last newline are cut")
        second.control.handle("shots go 7")
        second.save(300)
        let all = lines(dir)
        check(all.count >= 2 && all.allSatisfy(parses), "torn tail: every line parses, the new tool's first line included")
        check(second.saidLine("shots: off 7") && endLines(dir).count == 1 && has(endLines(dir)[0], "\"end\": \"cap\""),
              "torn tail: the earlier saved line counts against the cap (cap 2: one more, then end cap)")

        let dir2 = recording()
        writeFile(dir2 + "/shots.jsonl",
                  "{\"display_ns\": 50, \"callback_ns\": 55, \"file\": \"50.jpg\", \"w\": 864, \"h\": 558, \"every\": 1, \"order\": 7}")
        let third = Rig()
        third.start(dir2, cap: 1)
        check(readFile(dir2 + "/shots.jsonl") == "", "no newline: a whole line with no newline is cut")
        check(third.save(400) == 7 && exists(dir2 + "/400.jpg"), "no newline: the cut line is not counted against the cap")
        check(savedLines(dir2).count == 1 && lines(dir2).allSatisfy(parses), "no newline: the file then holds whole lines only")
    }

    // an existing name gives exists; stale .part files go at a start; the cap counts the saved lines
    static func existsPartsCap() {
        let dir = recording()
        writeFile(dir + "/500.jpg", "theirs")
        writeFile(dir + "/.123.hlshots.part", "stale")
        writeFile(dir + "/keep.part", "not ours")
        writeFile(dir + "/.keep.hlshots", "not ours")
        let rig = Rig()
        rig.shots(dir)
        check(!exists(dir + "/.123.hlshots.part"), "start: a stale .part of this tool goes")
        check(exists(dir + "/keep.part") && exists(dir + "/.keep.hlshots"), "start: other files stay")
        rig.control.handle("shots go 7")
        rig.save(500)
        check(readFile(dir + "/500.jpg") == "theirs", "exists: a name that exists is not replaced")
        check(savedLines(dir).isEmpty, "exists: no line for it")
        rig.control.handle("shots off 7")
        let drops = dropLines(dir)
        check(drops.count == 1 && field(drops[0], "exists") == 1, "exists: the drop exists is counted")
        check(!names(dir).contains { $0.hasSuffix(".hlshots.part") }, "exists: no .part is left")

        let dir2 = recording()
        let earlier = "{\"display_ns\": 1, \"callback_ns\": 2, \"file\": \"1.jpg\", \"w\": 1, \"h\": 1, \"every\": 1, \"order\": 7}\n"
            + "{\"order\": 7, \"dropped\": {\"busy\": 1, \"no_display_time\": 0, \"exists\": 0, \"write\": 0}, \"through_ns\": 3}\n"
            + "{\"display_ns\": 4, \"callback_ns\": 5, \"file\": \"4.jpg\", \"w\": 1, \"h\": 1, \"every\": 1, \"order\": 7}\n"
        writeFile(dir2 + "/shots.jsonl", earlier)
        let capped = Rig()
        capped.start(dir2, cap: 3)
        capped.save(600)
        check(exists(dir2 + "/600.jpg"), "cap: one frame saved under cap 3 with 2 saved lines")
        check(capped.saidLine("shots: off 7"), "cap: the saving ends at the cap")
        check(capped.offer(700) == 0 && !exists(dir2 + "/700.jpg"), "cap: no selection after the cap")
        let end = endLines(dir2)
        check(end.count == 1 && has(end[0], "\"end\": \"cap\"") && field(end[0], "saved") == 1,
              "cap: the end line says cap and this tool's saved count")

        let dir3 = recording()
        writeFile(dir3 + "/shots.jsonl", earlier)
        let full = Rig()
        full.start(dir3, cap: 2)
        check(full.saidLine("shots: off 7") && full.offer(800) == 0, "cap: a tool with no room left ends at go")
    }

    // the summary and end lines reconcile: saved + drops = selected; the end line carries pid
    static func reconcile() {
        let dir = recording()
        let blocker = Blocker()
        let rig = Rig(hook: { step in if step == .beforeCheck { blocker.block() } })
        rig.start(dir)
        check(rig.offer(1000) == 7, "reconcile: the first sample goes to the saver")
        check(waitFor(3000) { blocker.reached }, "reconcile: the saver holds the first sample")
        check(rig.offer(1001) == 7 && rig.offer(1002) == 7, "reconcile: samples while the saver is busy are selected")
        check(rig.offer(0) == 7, "reconcile: a sample with no display time is selected")
        blocker.release()
        check(rig.idle(), "reconcile: the saver is idle again")
        rig.save(1003)
        rig.control.handle("shots off 7")
        let end = endLines(dir)
        check(end.count == 1, "reconcile: one end line")
        let selected = field(end.first ?? "", "selected") ?? 0
        let saved = field(end.first ?? "", "saved") ?? 0
        check(selected == 5 && saved == 2, "reconcile: 5 selected, 2 saved (\(selected), \(saved))")
        check(saved + dropsTotal(dir) == selected, "reconcile: saved + drops = selected")
        let drops = dropLines(dir)
        check(drops.reduce(0) { $0 + (field($1, "busy") ?? 0) } == 2, "reconcile: 2 busy drops")
        check(drops.reduce(0) { $0 + (field($1, "no_display_time") ?? 0) } == 1, "reconcile: 1 no_display_time drop")
        check(drops.allSatisfy { field($0, "through_ns") != nil && has($0, "\"order\": 7") }, "reconcile: each summary has order and through_ns")
        check(field(end.first ?? "", "pid") == 4242 && field(end.first ?? "", "through_ns") != nil, "reconcile: the end line carries pid and through_ns")
    }

    // a write blocked before the generation check
    static func blockedBefore() {
        let dir = recording()
        let blocker = Blocker()
        let rig = Rig(hook: { step in if step == .beforeCheck { blocker.block() } })
        rig.start(dir)
        _ = rig.offer(900)
        check(waitFor(3000) { blocker.reached }, "blocked before: the saver is held before the check")
        let t0 = ms()
        rig.control.handle("shots off 7")
        let took = ms() - t0
        check(took < 1200, "blocked before: shots off returns within 1.2 s (\(took) ms)")
        check(rig.saidLine("shots: off 7"), "blocked before: shots: off is said")
        check(endLines(dir).isEmpty, "blocked before: no end line")
        rig.shots(dir, order: 8)
        check(rig.saidLine("shots: busy 8"), "blocked before: a new shots meanwhile gets busy")
        blocker.release()
        check(rig.idle(), "blocked before: the saver ends after the release")
        check(jpegs(dir).isEmpty && savedLines(dir).isEmpty, "blocked before: released later, it commits nothing")
        check(!names(dir).contains { $0.hasSuffix(".part") }, "blocked before: its .part is removed")
        rig.shots(dir, order: 8)
        check(rig.saidLine("shots: ready 8"), "blocked before: shots is taken again once the saver is idle")
    }

    // a write blocked after the generation check
    static func blockedAfter() {
        let dir = recording()
        let blocker = Blocker()
        let rig = Rig(hook: { step in if step == .afterCheck { blocker.block() } })
        rig.start(dir)
        _ = rig.offer(950)
        check(waitFor(3000) { blocker.reached }, "blocked after: the saver is held after the check")
        let t0 = ms()
        rig.control.handle("shots off 7")
        check(ms() - t0 < 1200, "blocked after: shots off returns within 1.2 s")
        blocker.release()
        check(rig.idle(), "blocked after: the saver ends after the release")
        check(jpegs(dir) == ["950.jpg"], "blocked after: at most that one frame commits")
        check(savedLines(dir).count == 1 && has(savedLines(dir)[0], "\"file\": \"950.jpg\""), "blocked after: the JPEG has its line")
        check(endLines(dir).isEmpty && dropLines(dir).isEmpty, "blocked after: no end line, nothing more")
        check(names(dir) == ["950.jpg", "shots.jsonl"], "blocked after: the final files (\(names(dir)))")
    }

    // the stream's sample is let go when offer returns: the saver gets a copy, made only for a
    // selected sample that an idle saver takes (live, 6 Dec 2026: a held sample stopped the
    // stream after 3 saved frames, docs/specs/409.md section 6)
    static func sampleLetGo() {
        let dir = recording()
        let blocker = Blocker()
        let rig = Rig(hook: { step in if step == .beforeCheck { blocker.block() } })
        rig.start(dir, every: 2)
        var copies = 0
        weak var held: Sample?
        do {
            let sample = Sample()
            held = sample
            let order = rig.control.offer(displayNs: 1100, callbackNs: 1105) {
                copies += 1
                _ = sample
                return fakeJPEG
            }
            check(order == 7, "sample: the first eligible sample is selected")
        }
        check(held == nil, "sample: the stream's sample is let go when offer returns")
        check(copies == 1, "sample: one copy for a selected sample (\(copies))")
        _ = rig.control.offer(displayNs: 1200, callbackNs: 1205) { copies += 1; return fakeJPEG }
        check(copies == 1, "sample: no copy for a sample that is not selected")
        check(waitFor(3000) { blocker.reached }, "sample: the saver is held with its copy")
        _ = rig.control.offer(displayNs: 1300, callbackNs: 1305) { copies += 1; return fakeJPEG }
        check(copies == 1, "sample: no copy for a busy drop")
        blocker.release()
        check(rig.idle(), "sample: the saver ends after the release")
        check(jpegs(dir) == ["1100.jpg"], "sample: the copy is saved (\(jpegs(dir)))")
    }

    // the back-stop deadline; the end of the input
    static func deadlineAndInput() {
        let dir = recording()
        let rig = Rig()
        rig.m.with { rig.realClock = false }
        rig.shots(dir, msLeft: 1000)
        rig.control.handle("shots go 7")
        check(rig.save(100) == 7, "deadline: a sample before it is selected")
        rig.m.with { rig.clock += 1_000_000_000 }
        check(rig.offer(200) == 0, "deadline: no selection at ms_left after the receipt")
        let timers = rig.m.with { rig.scheduled }
        check(timers.count == 1, "deadline: one back-stop is set at receipt")
        timers.first?()
        check(rig.saidLine("shots: off 7") && has(endLines(dir).first ?? "", "\"end\": \"until\""), "deadline: the back-stop ends with until")

        let dir2 = recording()
        let rig2 = Rig()
        rig2.start(dir2)
        rig2.save(100)
        rig2.control.endInput()
        check(has(endLines(dir2).first ?? "", "\"end\": \"input\""), "input: the end of the input ends with input")
        let timers2 = rig2.m.with { rig2.scheduled }
        timers2.first?()
        check(endLines(dir2).count == 1, "input: a late back-stop of an ended saving does nothing")
    }

    // the deadline is fixed at the receipt of `shots`; a go past it starts nothing (round 1 of #617)
    static func deadlineAtReceipt() {
        let dir = recording()
        let rig = Rig()
        rig.m.with {
            rig.realClock = false
            rig.tick = 200_000_000   // 200 ms at each read of the clock
        }
        rig.shots(dir, msLeft: 1000)
        let ms = rig.m.with { rig.scheduledMs }
        check(ms.count == 1 && ms[0] < 1000, "deadline: the back-stop gets the time left after the preparation (\(ms))")

        let dir2 = recording()
        let late = Rig()
        late.m.with { late.realClock = false }
        late.shots(dir2, msLeft: 1000)
        late.m.with { late.clock += 1_000_000_000 }
        late.control.handle("shots go 7")
        check(!late.said.contains { $0.hasPrefix("shots: on") }, "deadline: a go past the deadline gives no shots: on")
        check(late.saidLine("shots: off 7"), "deadline: a go past the deadline ends the saving")
        check(late.offer(300) == 0 && endLines(dir2).isEmpty, "deadline: no selection and no end line after it")
    }

    // `shots: on` is written before selection starts
    static func onBeforeSelection() {
        let dir = recording()
        let rig = Rig()
        rig.m.with { rig.probe = true }
        rig.start(dir)
        check(rig.m.with { rig.probed } == 0, "on: a sample during the shots: on write is not selected")
        check(rig.save(500) == 7, "on: a sample after the shots: on write is selected")
        rig.control.handle("shots off 7")
        let end = json(endLines(dir).first ?? "")
        check(end?["eligible"] == .number(1) && end?["selected"] == .number(1), "on: the end line counts only the sample after on")
    }

    // one frame's append fails; the writes after it succeed: end write, totals reconciled
    static func oneFrameFails() {
        let dir = recording()
        let once = Monitor()
        var left = 1
        let rig = Rig(append: { fd, bytes in
            let failNow: Bool = once.with {
                guard left > 0, has(String(decoding: bytes, as: UTF8.self), "\"file\": \"200.jpg\"") else { return false }
                left -= 1
                return true
            }
            return failNow ? -1 : posixAppend(fd, bytes)
        })
        rig.start(dir)
        rig.save(100)
        rig.save(200)
        check(rig.idle() && rig.saidLine("shots: write 7") && rig.saidLine("shots: off 7"), "one failure: shots: write, then shots: off")
        check(!exists(dir + "/200.jpg"), "one failure: its JPEG is removed")
        let all = lines(dir)
        check(all.allSatisfy(parses), "one failure: every line decodes (\(all))")
        let end = json(endLines(dir).first ?? "")
        check(end?["end"] == .string("write") && end?["saved"] == .number(1) && end?["selected"] == .number(2),
              "one failure: the end line says write, 1 saved of 2 selected")
        check(dropLines(dir).count == 1 && field(dropLines(dir)[0], "write") == 1 && 1 + dropsTotal(dir) == 2,
              "one failure: the drop write is counted; saved + drops = selected")
    }

    // a summary that does not commit keeps its counts for the next one
    static func summaryKeepsCounts() {
        let dir = recording()
        let blocker = Blocker()
        let once = Monitor()
        var left = 1
        let rig = Rig(append: { fd, bytes in
            let failNow: Bool = once.with {
                guard left > 0, has(String(decoding: bytes, as: UTF8.self), "\"dropped\"") else { return false }
                left -= 1
                return true
            }
            return failNow ? bytes.withUnsafeBytes { write(fd, $0.baseAddress, 5) } : posixAppend(fd, bytes)
        }, hook: { step in if step == .beforeCheck { blocker.block() } })
        rig.start(dir)
        _ = rig.offer(1000)
        check(waitFor(3000) { blocker.reached }, "summary: the saver holds the first sample")
        check(rig.offer(1001) == 7, "summary: a busy drop while it is held")
        blocker.release()
        check(waitFor(3000) { rig.saidLine("shots: off 7") }, "summary: a failed summary ends the saving")
        let all = lines(dir)
        check(all.allSatisfy(parses), "summary: the short summary is cut; every line decodes (\(all))")
        let end = json(endLines(dir).first ?? "")
        check(end?["end"] == .string("write") && end?["saved"] == .number(1) && end?["selected"] == .number(2),
              "summary: the end line says write, 1 saved of 2 selected")
        check(1 + dropsTotal(dir) == 2 && dropLines(dir).reduce(0) { $0 + (field($1, "busy") ?? 0) } == 1,
              "summary: the busy drop is kept and committed later; saved + drops = selected")
    }

    // a cut that fails after a short write: no line after it
    static func cutFails() {
        let dir = recording()
        let failing = Monitor()
        var fail = false
        let rig = Rig(append: { fd, bytes in
            failing.with { fail } ? bytes.withUnsafeBytes { write(fd, $0.baseAddress, 10) } : posixAppend(fd, bytes)
        }, cut: { fd, offset in failing.with { fail } ? -1 : ftruncate(fd, off_t(offset)) })
        rig.start(dir)
        rig.save(100)
        let before = readFile(dir + "/shots.jsonl") ?? ""
        failing.with { fail = true }
        rig.save(200)
        failing.with { fail = false }
        check(rig.idle() && rig.saidLine("shots: write 7") && rig.saidLine("shots: off 7"), "cut fails: shots: write, then shots: off")
        let after = readFile(dir + "/shots.jsonl") ?? ""
        check(after.hasPrefix(before) && after.utf8.count == before.utf8.count + 10,
              "cut fails: nothing is appended after the torn bytes (no summary, no end line)")
        check(rig.offer(300) == 0, "cut fails: no selection after it")
    }

    // a final write that blocks: shots off still returns within 1.2 s
    static func blockedFinalWrite() {
        let dir = recording()
        let blocker = Blocker()
        let rig = Rig(append: { fd, bytes in
            if has(String(decoding: bytes, as: UTF8.self), "\"end\": ") { blocker.block() }
            return posixAppend(fd, bytes)
        })
        rig.start(dir)
        rig.save(100)
        let t0 = ms()
        rig.control.handle("shots off 7")
        let took = ms() - t0
        check(took < 1200, "final write blocked: shots off returns within 1.2 s (\(took) ms)")
        check(rig.saidLine("shots: off 7"), "final write blocked: shots: off is said")
        check(blocker.reached && endLines(dir).isEmpty, "final write blocked: no end line by then")
        rig.shots(dir, order: 8)
        check(rig.saidLine("shots: busy 8"), "final write blocked: a new shots meanwhile gets busy")
        blocker.release()
        check(rig.idle(), "final write blocked: the saver is idle after the release")
        check(endLines(dir).isEmpty, "final write blocked: the late end line is cut back, the recording stays incomplete")
        check(lines(dir).allSatisfy(parses) && savedLines(dir).count == 1, "final write blocked: every line decodes, the frame's line kept")
    }

    // shots off while the saver ends a saving itself (the cap), with its end line blocked
    static func offDuringOwnEnd() {
        let dir = recording()
        let blocker = Blocker()
        let rig = Rig(append: { fd, bytes in
            if has(String(decoding: bytes, as: UTF8.self), "\"end\": ") { blocker.block() }
            return posixAppend(fd, bytes)
        })
        rig.start(dir, cap: 1)
        check(rig.offer(100) == 7, "own end: the last frame under the cap is selected")
        check(waitFor(3000) { blocker.reached }, "own end: the saver's end line is held")
        let t0 = ms()
        rig.control.handle("shots off 7")
        let took = ms() - t0
        check(took < 1200, "own end: shots off returns within 1.2 s (\(took) ms)")
        check(rig.said.filter { $0 == "shots: off 7" }.count == 1, "own end: one shots: off by then")
        blocker.release()
        check(rig.idle(), "own end: the saver is idle after the release")
        check(rig.said.filter { $0 == "shots: off 7" }.count == 1, "own end: still one shots: off")
        check(endLines(dir).isEmpty && lines(dir).allSatisfy(parses), "own end: no end line after the stop missed its second")

        let dir2 = recording()
        let blocker2 = Blocker()
        let rig2 = Rig(append: { fd, bytes in
            if has(String(decoding: bytes, as: UTF8.self), "\"end\": ") { blocker2.block() }
            return posixAppend(fd, bytes)
        })
        rig2.start(dir2, cap: 1)
        _ = rig2.offer(100)
        check(waitFor(3000) { blocker2.reached }, "own end, input: the saver's end line is held")
        let t1 = ms()
        rig2.control.endInput()
        check(ms() - t1 < 1200 && rig2.said.filter { $0 == "shots: off 7" }.count == 1,
              "own end, input: the end of the input returns within 1.2 s with one shots: off")
        blocker2.release()
        check(rig2.idle() && endLines(dir2).isEmpty, "own end, input: no end line")
    }

    // a frame append that fails while shots off waits; a failed end append
    static func writeDuringStop() {
        let blocker2 = Blocker()
        let rig2 = Rig(append: { fd, bytes in
            has(String(decoding: bytes, as: UTF8.self), "\"file\": \"200.jpg\"") ? -1 : posixAppend(fd, bytes)
        }, hook: { step in if step == .afterCheck { blocker2.block() } })
        let dir2 = recording()
        rig2.start(dir2)
        _ = rig2.offer(200)
        check(waitFor(3000) { blocker2.reached }, "write in stop: the frame is held after its check")
        spawnThread {
            usleep(100_000)
            blocker2.release()
        }
        rig2.control.handle("shots off 7")
        check(rig2.saidLine("shots: write 7") && rig2.saidLine("shots: off 7"), "write in stop: shots: write, then shots: off")
        let end = json(endLines(dir2).first ?? "")
        check(end?["end"] == .string("write") && end?["selected"] == .number(1) && end?["saved"] == .number(0),
              "write in stop: the end line says write, not off")
        check(dropsTotal(dir2) == 1 && !exists(dir2 + "/200.jpg"), "write in stop: the drop write is counted; saved + drops = selected")
        let dir3 = recording()
        let once = Monitor()
        var left = 1
        let rig3 = Rig(append: { fd, bytes in
            let failNow: Bool = once.with {
                guard left > 0, has(String(decoding: bytes, as: UTF8.self), "\"end\": ") else { return false }
                left -= 1
                return true
            }
            return failNow ? -1 : posixAppend(fd, bytes)
        })
        rig3.start(dir3)
        rig3.save(300)
        rig3.control.handle("shots off 7")
        check(rig3.saidLine("shots: write 7") && rig3.saidLine("shots: off 7"), "end append fails: shots: write, then shots: off")
        check(endLines(dir3).isEmpty && savedLines(dir3).count == 1 && lines(dir3).allSatisfy(parses),
              "end append fails: no end line, the file cut back")
    }

    // the folder by dev and ino; shots.jsonl must be a plain file with one link (section 8)
    static func folderChecks() {
        let dir = recording()
        let (dev, ino) = devIno(dir)
        let moved = Rig()
        moved.shots(dir, ino: ino + 1)
        check(moved.saidLine("shots: refused 7 folder changed"), "folder: another ino refused")
        moved.shots(dir, dev: dev + 1)
        check(moved.said.filter { $0 == "shots: refused 7 folder changed" }.count == 2, "folder: another dev refused")

        let empty = tempFolder()
        let missing = Rig()
        missing.shots(empty)
        check(missing.said.contains { $0.hasPrefix("shots: refused 7 shots.jsonl") } && !exists(empty + "/shots.jsonl"),
              "folder: a missing shots.jsonl is refused, not made")

        let linked = tempFolder()
        writeFile(linked + "/elsewhere", "")
        _ = symlink(linked + "/elsewhere", linked + "/shots.jsonl")
        let rig1 = Rig()
        rig1.shots(linked)
        check(rig1.said.contains { $0.hasPrefix("shots: refused 7 shots.jsonl") }, "folder: a symbolic link refused")

        let hard = recording()
        _ = link(hard + "/shots.jsonl", hard + "/other")
        let rig2 = Rig()
        rig2.shots(hard)
        check(rig2.said.contains { $0.hasPrefix("shots: refused 7 shots.jsonl") }, "folder: a hard link refused")

        let fifo = tempFolder()
        _ = mkfifo(fifo + "/shots.jsonl", 0o644)
        let rig3 = Rig()
        let t0 = ms()
        rig3.shots(fifo)
        check(rig3.said.contains { $0.hasPrefix("shots: refused 7 shots.jsonl") } && ms() - t0 < 1000,
              "folder: a FIFO refused at once")

        let real = recording()
        let parent = tempFolder()
        _ = symlink(real, parent + "/via")
        let (d, i) = devIno(real)
        let rig4 = Rig()
        rig4.control.handle("shots 1 0.5 1000 1 7 \(d) \(i) \(parent)/via")
        check(rig4.said.contains { $0.hasPrefix("shots: refused 7 folder") }, "folder: a link in place of the folder refused")
    }
}

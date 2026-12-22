// The capture stream for the live-state strip's reader (docs/specs/29.md, section 8).
//
// It captures a rectangle of one display many times a second and writes the pixels to its
// standard output. It knows nothing of the strip's format: the reader reads the frames and does
// the rest. Without `--shots` it keeps nothing: no file is written.
//
//   strip_capture [--colour srgb|display] [--window <application name> [--pid <process id>]] [--shots]
//                 list | stream ...
//       `--window`: the largest window of that application (the game: "Wow") at the normal window
//       level (layer 0), not a display: a menu window of the game can be larger and is off the screen
//       (4 Dec 2026, a layer-101 window of 2333 x 3057 points gave no frame). It
//       is read as the game draws it, also while another window is over it (the owner, 23 Nov
//       2026: the reader reads the game's window, not the screen). `list` then gives that window
//       as display 0, and `stream 0 ...` takes the rectangle from the window's top-left corner.
//       `--pid` (right after `--window <name>`): only the windows of that process count, the one
//       that the reader checked. When it has none, all windows of that application count, as with
//       no `--pid`, and one line on the standard error says which process's window was taken.
//       `--colour display`: the pixels in the display's own colour space (docs/specs/232.md,
//       part C), not in sRGB (the default). The stream then fails when a frame comes in
//       another colour space.
//       `--shots` (with `--window` only; docs/specs/409.md): the stream takes the whole window,
//       cuts the rectangle (the band) from each sample, and can save JPEGs of the window (below).
//       A `band` line (below) moves the band while the stream runs.
//   strip_capture list
//       one line a display: index, width and height in pixels (no line when the displays
//       are asleep)
//   strip_capture stream <display index> <x> <y> <width> <height> <frames a second> [count]
//       the rectangle, in pixels from the display's top-left corner; `count` frames, or
//       without it until the reader closes the pipe
//
// A frame on the output: the four bytes "HLC1", the width and the height as 32-bit
// little-endian numbers, then width * height * 4 bytes, blue green red alpha, rows from the
// top. A frame comes when something in the rectangle changed, and once at the start. There is
// no timer: each frame is a sample of the stream. The handler writes each frame to the pipe
// before it takes the next sample, and the tool keeps no queue of its own, so a slow reader
// slows the frames. The samples that the stream makes meanwhile are ScreenCaptureKit's: it has
// at most `queueDepth` surfaces (3, or 4 with `--shots`); how it drops the rest is not measured.
// With `--shots` a frame is "HLC2": a header of 32 bytes (the magic, width, height, flags,
// display_ns, order), then the band's pixels as in HLC1. Flag bit 0 marks a layout record:
// a sample that is not 1:1 pixels, width 0, height 0, no pixels.
//
// The control lines on the standard input (`--window` only; docs/specs/409.md, section 4):
//   shots <every> <scale> <ms_left> <cap> <order> <dev> <ino> <dir>
//   shots go <order>
//   shots off <order>
//   band <x> <y> <width> <height>
// The answers on the standard error: `shots: ready|on|off|refused|busy|write <order> ...`.
// `band` (pixels from the window's top-left corner) is checked against the window and applies
// from the next sample. The HLC2 header gives the band's width and height only: a band of
// another size shows there from its first frame, but a move of the same size gives the same
// width and height in the HLC2 header. Its answer is `band: on <x> <y> <width> <height>`, or
// `band: refused <x> <y> <width> <height> <why>` (`outside the window`, or
// `not started with --shots`). A `band` line without four whole numbers is answered
// `control: not understood: <line>`.
// A `frames` line (#377, gone) is answered `control: frames is gone (#409)`.
// With `--shots`, a tool that is asked to stop after 2 s or more with no picture says first what
// came instead: `quiet: no picture for <s> s (samples since: idle <n>, blank <n>, suspended <n>,
// other <n>); load <n>` (one line). The reader's log keeps it as `the capture tool: quiet: ...`.
//
// macOS shows other programs' windows only to a program with Screen Recording consent.
//
// Build: swiftc -O -swift-version 5 tools/strip_capture.swift -o <somewhere>/strip_capture
// The rules only, with no Apple import (tests/strip_capture_rules_test.swift):
//   swiftc -parse-as-library -swift-version 5 -D STRIP_RULES_TEST tools/strip_capture.swift \
//       tests/strip_capture_rules_test.swift -o <file>

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

#if canImport(ScreenCaptureKit) && !STRIP_RULES_TEST
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers
#endif

// MARK: - The rules (no Apple import: they build and run on Linux, docs/specs/409.md, section 10)

/// A mutex with one condition.
final class Monitor {
    private let mutex = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
    private let condition = UnsafeMutablePointer<pthread_cond_t>.allocate(capacity: 1)

    init() {
        pthread_mutex_init(mutex, nil)
        pthread_cond_init(condition, nil)
    }

    func lock() { pthread_mutex_lock(mutex) }
    func unlock() { pthread_mutex_unlock(mutex) }
    func wait() { pthread_cond_wait(condition, mutex) }
    func signal() { pthread_cond_broadcast(condition) }

    func with<T>(_ body: () -> T) -> T {
        lock()
        defer { unlock() }
        return body()
    }
}

final class ThreadBody {
    let run: () -> Void
    init(_ run: @escaping () -> Void) { self.run = run }
}

/// Runs `run` on a thread of its own.
func spawnThread(_ run: @escaping () -> Void) {
    let box = Unmanaged.passRetained(ThreadBody(run)).toOpaque()
#if canImport(Darwin)
    var thread: pthread_t?
    let made = pthread_create(&thread, nil, { raw in
        Unmanaged<ThreadBody>.fromOpaque(raw).takeRetainedValue().run()
        return nil
    }, box)
    if made == 0, let thread = thread { pthread_detach(thread) }
#else
    var thread = pthread_t()
    let made = pthread_create(&thread, nil, { raw in
        Unmanaged<ThreadBody>.fromOpaque(raw!).takeRetainedValue().run()
        return nil
    }, box)
    if made == 0 { pthread_detach(thread) }
#endif
    precondition(made == 0, "no thread for the saver")
}

/// The host's uptime clock in ns: CLOCK_UPTIME_RAW on macOS, the clock of mach_absolute_time
/// (docs/specs/409.md, section 9). On Linux (the rules' tests) the monotonic clock.
func uptimeNs() -> UInt64 {
#if canImport(Darwin)
    return clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
#else
    var now = timespec()
    clock_gettime(CLOCK_MONOTONIC, &now)
    return UInt64(now.tv_sec) * 1_000_000_000 + UInt64(now.tv_nsec)
#endif
}

/// Ns of `ticks` of mach_absolute_time, with the ratio of mach_timebase_info; no overflow.
func nanoseconds(ticks: UInt64, numer: UInt64, denom: UInt64) -> UInt64 {
    ticks / denom * numer + ticks % denom * numer / denom
}

/// What a stream gave since its last whole picture. A stream can stop giving pictures while it
/// stays open; the notices that still come (SCFrameStatus: idle, blank, suspended) tell those cases
/// apart, and none at all is one more.
struct Quiet {
    private var since: UInt64                 // uptime ns: the last picture, or the start
    private var notices = [0, 0, 0, 0]        // idle, blank, suspended, other

    init(since: UInt64) { self.since = since }

    /// A sample came: `status` is SCFrameStatus's number (0 a whole picture), nil when it has none.
    mutating func sample(status: Int?, now: UInt64) {
        if status == 0 { self = Quiet(since: now); return }
        let kind = status.map { (1...3).contains($0) ? $0 - 1 : 3 } ?? 3
        notices[kind] += 1
    }

    /// The line for the reader's log, once 2 s passed with no picture: the reader leaves a silent
    /// row after 3 s (watch.rs, STALE_AFTER). `load`: the load average of the last minute.
    func line(now: UInt64, load: Double) -> String? {
        guard now >= since, now - since >= 2_000_000_000 else { return nil }
        func tenths(_ n: UInt64) -> String { "\(n / 10).\(n % 10)" }
        return "quiet: no picture for \(tenths((now - since) / 100_000_000)) s (samples since: "
            + "idle \(notices[0]), blank \(notices[1]), suspended \(notices[2]), other \(notices[3])); "
            + "load \(tenths(UInt64(max(0, load) * 10)))"
    }
}

/// The window at the tool's start: its size in points, its backing scale, its size in pixels.
struct WindowGeometry {
    let pointsW: Double
    let pointsH: Double
    let scale: Double
    let pixelsW: Int
    let pixelsH: Int
}

/// The 1:1 check of one sample (docs/specs/409.md, section 3): only such a sample gives a band.
/// `contentScale` must be exactly 1: a value near 1 means a resampled picture. `scaleFactor` must
/// be exactly the backing scale at the start (1, 2 or 3). Only `contentRect` gets a tolerance of a
/// thousandth: its origin and size are points, floating numbers that come from whole pixels.
func oneToOne(contentRect: (x: Double, y: Double, w: Double, h: Double), contentScale: Double,
              scaleFactor: Double, bufferW: Int, bufferH: Int, window: WindowGeometry) -> Bool {
    func same(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.001 }
    return same(contentRect.x, 0) && same(contentRect.y, 0)
        && same(contentRect.w, window.pointsW) && same(contentRect.h, window.pointsH)
        && contentScale == 1 && scaleFactor == window.scale
        && bufferW == window.pixelsW && bufferH == window.pixelsH
}

/// Whether the band (pixels from the window's top-left corner) lies inside a buffer of that size.
/// No sum can overflow: the size less the band's width is compared, never the place plus the width.
func bandInside(x: Int, y: Int, w: Int, h: Int, width: Int, height: Int) -> Bool {
    x >= 0 && y >= 0 && w > 0 && h > 0 && w <= width && h <= height && x <= width - w && y <= height - h
}

/// The windows that process `pid` owns; all of `windows` when it owns none, or with no `pid`: a
/// wrong process id never leaves the reader blind.
func ofProcess<Window>(_ windows: [Window], pid: Int32?, owner: (Window) -> Int32?) -> [Window] {
    guard let pid = pid else { return windows }
    let own = windows.filter { owner($0) == pid }
    return own.isEmpty ? windows : own
}

/// The 32-byte HLC2 header (docs/specs/409.md, section 5), little-endian.
func hlc2Header(width: Int, height: Int, flags: UInt32, displayNs: UInt64, order: UInt64) -> [UInt8] {
    var out = Array("HLC2".utf8)
    func put<T: FixedWidthInteger>(_ value: T) {
        withUnsafeBytes(of: value.littleEndian) { out.append(contentsOf: $0) }
    }
    put(UInt32(width))
    put(UInt32(height))
    put(flags)
    put(displayNs)
    put(order)
    return out
}

struct ShotsLine: Equatable {
    let every: Int
    let scale: Double
    let msLeft: UInt64
    let cap: Int
    let order: UInt64
    let dev: UInt64
    let ino: UInt64
    let dir: String
}

/// A band: pixels from the window's top-left corner.
struct BandRect: Equatable {
    let x: Int
    let y: Int
    let w: Int
    let h: Int
}

enum Control: Equatable {
    case shots(ShotsLine)
    case go(UInt64)
    case off(UInt64)
    case band(BandRect)
    case frames
    case unknown
}

/// One control line (docs/specs/409.md, section 4). `dir` comes last and may hold spaces.
func parseControl(_ line: String) -> Control {
    let words = line.split(separator: " ", maxSplits: 8, omittingEmptySubsequences: false).map(String.init)
    if words.first == "frames" { return .frames }
    if words.first == "band" {
        let numbers = words.dropFirst().compactMap { Int($0) }
        guard words.count == 5, numbers.count == 4 else { return .unknown }
        return .band(BandRect(x: numbers[0], y: numbers[1], w: numbers[2], h: numbers[3]))
    }
    guard words.first == "shots", words.count >= 3 else { return .unknown }
    if words.count == 3, words[1] == "go" || words[1] == "off" {
        guard let order = UInt64(words[2]), order > 0 else { return .unknown }
        return words[1] == "go" ? .go(order) : .off(order)
    }
    guard words.count == 9, let every = Int(words[1]), (1...600).contains(every),
          let scale = Double(words[2]), (0.25...1.0).contains(scale),
          let msLeft = UInt64(words[3]), msLeft > 0, msLeft <= 1_800_000,
          let cap = Int(words[4]), cap > 0,
          let order = UInt64(words[5]), order > 0,
          let dev = UInt64(words[6]), let ino = UInt64(words[7]), words[8].hasPrefix("/") else { return .unknown }
    return .shots(ShotsLine(every: every, scale: scale, msLeft: msLeft, cap: cap, order: order,
                            dev: dev, ino: ino, dir: words[8]))
}

/// The band that the capture handler cuts from each whole-window sample (`--shots`;
/// docs/specs/409.md, section 4). The control thread changes it; the capture handler reads it
/// at each sample. Both go through `m`.
final class BandControl: @unchecked Sendable { // its state is guarded by `m`
    let width: Int
    let height: Int
    private let m = Monitor()
    private var band: BandRect

    /// `band`: the stream's band, already checked against the window (`width` by `height` pixels).
    init(band: BandRect, width: Int, height: Int) {
        self.band = band
        self.width = width
        self.height = height
    }

    /// A `band` line: the band from the next sample on, when it lies inside the window. The
    /// answer for the standard error.
    func set(_ asked: BandRect) -> String {
        let text = "\(asked.x) \(asked.y) \(asked.w) \(asked.h)"
        guard bandInside(x: asked.x, y: asked.y, w: asked.w, h: asked.h, width: width, height: height) else {
            return "band: refused \(text) outside the window"
        }
        m.with { band = asked }
        return "band: on \(text)"
    }

    /// The band to cut from the sample in hand.
    var current: BandRect { m.with { band } }
}

/// A JPEG and its size in pixels.
struct Encoded {
    let bytes: [UInt8]
    let w: Int
    let h: Int
}

/// The saver's two places around the generation check (the tests block there).
enum SaverStep { case beforeCheck, afterCheck }

/// One write of `bytes` to `fd`: the count written, or -1.
func posixAppend(_ fd: Int32, _ bytes: [UInt8]) -> Int {
    bytes.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
}

/// One order's folder and its shots.jsonl, opened for one tool; closed when the last user lets go
/// (a saver still blocked after a stop keeps them open). Only the saver's thread appends.
final class Recording {
    let dir: Int32
    let file: Int32
    /// A short write whose cut failed: the file's tail is torn, so no more line is appended.
    var broken = false

    init(dir: Int32, file: Int32) {
        self.dir = dir
        self.file = file
    }

    deinit {
        if file >= 0 { close(file) }
        close(dir)
    }
}

/// One selected sample, held by the saver.
final class Job {
    let gen: UInt64
    let order: UInt64
    let every: Int
    let scale: Double
    let displayNs: UInt64
    let callbackNs: UInt64
    let recording: Recording
    var encode: ((Double) -> Encoded?)?

    init(gen: UInt64, order: UInt64, every: Int, scale: Double, displayNs: UInt64, callbackNs: UInt64,
         recording: Recording, encode: @escaping (Double) -> Encoded?) {
        self.gen = gen
        self.order = order
        self.every = every
        self.scale = scale
        self.displayNs = displayNs
        self.callbackNs = callbackNs
        self.recording = recording
        self.encode = encode
    }
}

struct Drops {
    var busy = 0
    var noDisplayTime = 0
    var exists = 0
    var write = 0
    var any: Bool { busy + noDisplayTime + exists + write > 0 }

    /// The counts that a committed summary of `sent` did not cover.
    func less(_ sent: Drops) -> Drops {
        Drops(busy: busy - sent.busy, noDisplayTime: noDisplayTime - sent.noDisplayTime,
              exists: exists - sent.exists, write: write - sent.write)
    }
}

enum Opened {
    case ok(Recording, Int)
    case refused(String)
}

func errorText() -> String { String(cString: strerror(errno)) }

/// Whether `line` holds `part`.
func holds(_ line: ArraySlice<UInt8>, _ part: [UInt8]) -> Bool {
    guard line.count >= part.count else { return false }
    var i = line.startIndex
    while i + part.count <= line.endIndex {
        if line[i..<(i + part.count)].elementsEqual(part) { return true }
        i += 1
    }
    return false
}

/// The saving of one tool (docs/specs/409.md, sections 4, 6 and 8): the control verbs, the
/// selection, and the saver. The saver is one thread. It runs, one at a time, a frame (at most one
/// held) or the end of a saving, so every write to shots.jsonl comes from it. Every reply carries
/// its order and goes through `say`. The control verbs come from one thread at a time. No file
/// work and no reply happens while `m` is held, so the capture handler never waits on them.
final class ShotsControl: @unchecked Sendable { // its state is guarded by `m`
    enum Phase { case idle, ready, on, stopping }

    /// The end of a saving, for the saver: the drop summary and the end line, then idle.
    struct Finish {
        let gen: UInt64
        let end: String
    }

    let shotsMode: Bool
    let pid: Int32
    let now: () -> UInt64
    let say: (String) -> Void
    let append: (Int32, [UInt8]) -> Int
    let cut: (Int32, Int64) -> Int32
    let hook: (SaverStep) -> Void
    let schedule: (UInt64, @escaping @Sendable () -> Void) -> Void
    /// The band of a `--shots` tool, which a `band` line changes; nil without `--shots`.
    let band: BandControl?

    // all below are guarded by `m`
    let m = Monitor()
    var phase = Phase.idle
    var gen: UInt64 = 0          // one more at each shots line and at each end: a stale task commits nothing
    var order: UInt64 = 0
    var every = 1
    var scale = 0.5
    var left = 0                 // the cap less the saved lines counted at the start
    var deadline: UInt64 = 0     // the back-stop, on the uptime clock, fixed at the receipt of `shots`
    var recording: Recording?
    var eligible = 0
    var selected = 0
    var saved = 0
    var drops = Drops()          // the counts that no committed summary holds yet
    var job: Job?                // a held frame
    var finishing: Finish?       // a pending end
    var running = false          // the saver works on a task
    var saverSaysOff = false     // the saver ends the saving itself (cap, write) and no stop waits on it
    var failedWrite = false      // a line of this saving did not commit: the end is `write`
    var saverBusy: Bool { job != nil || finishing != nil || running }

    init(shotsMode: Bool, pid: Int32, now: @escaping () -> UInt64, say: @escaping (String) -> Void,
         append: @escaping (Int32, [UInt8]) -> Int, hook: @escaping (SaverStep) -> Void,
         schedule: @escaping (UInt64, @escaping @Sendable () -> Void) -> Void,
         cut: @escaping (Int32, Int64) -> Int32 = { ftruncate($0, off_t($1)) }, band: BandControl? = nil) {
        self.band = band
        self.shotsMode = shotsMode
        self.pid = pid
        self.now = now
        self.say = say
        self.append = append
        self.cut = cut
        self.hook = hook
        self.schedule = schedule
        if shotsMode { spawnThread { [self] in saverLoop() } }
    }

    var saverIdle: Bool { m.with { !saverBusy } }

    func handle(_ line: String) {
        switch parseControl(line) {
        case .frames: say("control: frames is gone (#409)")
        case .unknown: say("control: not understood: \(line)")
        case .go(let order): go(order)
        case .off(let order): stop(order, end: "off")
        case .shots(let line): start(line)
        case .band(let asked):
            say(band?.set(asked) ?? "band: refused \(asked.x) \(asked.y) \(asked.w) \(asked.h) not started with --shots")
        }
    }

    /// The end of the input: as `shots off`, with end `input`.
    func endInput() {
        let open: UInt64? = m.with { phase == .ready || phase == .on || phase == .stopping ? order : nil }
        if let open = open { stop(open, end: "input") }
    }

    /// SIGTERM: no end line; a saver before its generation check commits nothing.
    func abandon() {
        let old: Recording? = m.with {
            gen += 1
            phase = .idle
            return takeRecording()
        }
        _ = old   // closed here, out of the lock
    }

    /// One eligible sample (from the capture handler, which never waits on a file or a reply):
    /// the order when it is selected, else 0. A selected sample goes to an idle saver, or counts
    /// as a drop. `copy` runs only for the sample an idle saver takes, before this returns: the
    /// saver gets the copy's encoder, never the stream's sample (a held sample stopped the
    /// stream live, docs/specs/409.md section 6).
    func offer(displayNs: UInt64, callbackNs: UInt64, copy: () -> (Double) -> Encoded?) -> UInt64 {
        m.lock()
        defer { m.unlock() }
        guard phase == .on, now() < deadline, let recording = recording else { return 0 }
        eligible += 1
        guard (eligible - 1) % every == 0 else { return 0 }
        selected += 1
        if displayNs == 0 {
            drops.noDisplayTime += 1
        } else if saverBusy {
            drops.busy += 1
        } else {
            job = Job(gen: gen, order: order, every: every, scale: scale, displayNs: displayNs,
                      callbackNs: callbackNs, recording: recording, encode: copy())
            m.signal()
        }
        return order
    }

    /// Under `m`: the recording, which the caller lets go of out of the lock.
    private func takeRecording() -> Recording? {
        let held = recording
        recording = nil
        return held
    }

    // --- The verbs ---

    private func start(_ line: ShotsLine) {
        guard shotsMode else { return say("shots: refused \(line.order) not started with --shots") }
        let deadline = now() + line.msLeft * 1_000_000   // at the receipt (section 4)
        guard m.with({ phase == .idle && !saverBusy }) else { return say("shots: busy \(line.order)") }
        switch openFolder(line) {
        case .refused(let reason):
            say("shots: refused \(line.order) \(reason)")
        case .ok(let recording, let counted):
            let current: UInt64 = m.with {
                gen += 1
                phase = .ready
                order = line.order
                every = line.every
                scale = line.scale
                left = line.cap - counted
                self.deadline = deadline
                self.recording = recording
                eligible = 0
                selected = 0
                saved = 0
                drops = Drops()
                saverSaysOff = false
                failedWrite = false
                return gen
            }
            // the back-stop gets the time left after the folder's preparation
            let t = now()
            let remaining = deadline > t ? (deadline - t + 999_999) / 1_000_000 : 0
            schedule(remaining) { [self] in expire(current) }
            say("shots: ready \(line.order)")
        }
    }

    private enum GoStep {
        case start(UInt64, UInt64, Bool)   // the uptime at on, the generation, no room left
        case late(Recording?)
    }

    private func go(_ asked: UInt64) {
        let step: GoStep? = m.with {
            guard phase == .ready, order == asked else { return nil }
            let t = now()
            if t >= deadline {
                gen += 1
                phase = .idle
                return .late(takeRecording())
            }
            return .start(t, gen, left <= 0)
        }
        switch step {
        case nil:
            return
        case .late?:
            say("shots: off \(asked)")   // past the deadline: no on, no end line
        case .start(let onNs, let current, let full)?:
            say("shots: on \(asked) \(pid) \(onNs)")
            // selection starts only after the line is written
            let begun: Bool = m.with {
                guard gen == current, phase == .ready else { return false }
                phase = full ? .stopping : .on
                return true
            }
            if begun, full { endOnSaver(current, end: "cap", order: asked, queue: true) }
        }
    }

    /// The back-stop of the saving that `current` started.
    private func expire(_ current: UInt64) {
        let open: UInt64? = m.with { gen == current && (phase == .ready || phase == .on) ? order : nil }
        if let open = open { stop(open, end: "until") }
    }

    private enum StopStep {
        case now(Recording?)
        case wait(UInt64)
        case join(UInt64)
    }

    /// Ends the saving of `asked` (docs/specs/409.md, section 6, Stop). When the saver already
    /// ends it (the cap, a failed write), the stop joins that end, with the same bound of 1 s.
    private func stop(_ asked: UInt64, end: String) {
        let step: StopStep? = m.with {
            guard phase == .ready || phase == .on || phase == .stopping, order == asked else { return nil }
            if phase == .ready {
                gen += 1
                phase = .idle
                return .now(takeRecording())
            }
            if phase == .stopping {
                saverSaysOff = false   // this stop says it, in time
                return .join(gen)
            }
            phase = .stopping
            return .wait(gen)
        }
        switch step {
        case nil: return
        case .now?: say("shots: off \(asked)")   // no on, so no end line
        case .wait(let current)?: endOnSaver(current, end: end, order: asked, queue: true)
        case .join(let current)?: endOnSaver(current, end: end, order: asked, queue: false)
        }
    }

    /// The end of a saving on the saver's thread, after its frame in hand (`queue`), or one that
    /// the saver runs already. The whole of it, the summary and the end line included, gets at
    /// most 1 s. When it misses that second, the generation goes stale: no end line, as for a
    /// frame blocked before its check. `shots: off` comes in both cases, once.
    private func endOnSaver(_ current: UInt64, end: String, order asked: UInt64, queue: Bool) {
        if queue {
            m.with {
                saverSaysOff = false
                finishing = Finish(gen: current, end: end)
                m.signal()
            }
        }
        let limit = uptimeNs() + 1_000_000_000
        while m.with({ gen == current }), uptimeNs() < limit { usleep(2000) }
        let old: Recording? = m.with {
            guard gen == current else { return nil }
            gen += 1
            phase = .idle
            return takeRecording()
        }
        _ = old
        say("shots: off \(asked)")
    }

    private func dropLine(_ order: UInt64, _ d: Drops, _ through: UInt64) -> String {
        "{\"order\": \(order), \"dropped\": {\"busy\": \(d.busy), \"no_display_time\": \(d.noDisplayTime), "
            + "\"exists\": \(d.exists), \"write\": \(d.write)}, \"through_ns\": \(through)}\n"
    }

    /// One line in one write. A short or failed write is cut back to the last good offset; when
    /// the cut fails too, the recording takes no more line. With `current` (a final write: the
    /// summary or the end line of a stop), a line that is written after its generation went stale
    /// (the stop missed its second) is cut back the same way: the recording stays incomplete.
    private func appendLine(_ recording: Recording, _ text: String, current: UInt64? = nil) -> Bool {
        guard !recording.broken else { return false }
        var st = stat()
        let before: Int64 = fstat(recording.file, &st) == 0 ? Int64(st.st_size) : -1
        let bytes = Array(text.utf8)
        let whole = append(recording.file, bytes) == bytes.count
        let stale = whole && current.map { c in m.with { gen != c } } == true
        if whole && !stale { return true }
        if before < 0 || cut(recording.file, before) != 0 { recording.broken = true }
        return false
    }

    /// The drop summary of generation `current`, when a count is not 0. The counts leave `drops`
    /// only when their line is committed. False when the line did not commit. `final`: a summary
    /// of a stop, cut back when it lands after its generation went stale.
    private func commitSummary(_ recording: Recording, _ current: UInt64, final: Bool = false) -> Bool {
        var sent = Drops()
        let text: String? = m.with {
            guard gen == current, drops.any else { return nil }
            sent = drops
            return dropLine(order, drops, now())
        }
        guard let line = text else { return true }
        guard appendLine(recording, line, current: final ? current : nil) else { return false }
        m.with { if gen == current { drops = drops.less(sent) } }
        return true
    }

    // --- The folder (docs/specs/409.md, section 8) ---

    /// The folder by its descriptor, checked by dev and ino; shots.jsonl in it, never made here;
    /// stale .part files removed; a torn tail cut; the saved lines counted.
    private func openFolder(_ line: ShotsLine) -> Opened {
        let dir = open(line.dir, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard dir >= 0 else { return .refused("folder: \(errorText())") }
        var st = stat()
        guard fstat(dir, &st) == 0, UInt64(truncatingIfNeeded: st.st_dev) == line.dev,
              UInt64(truncatingIfNeeded: st.st_ino) == line.ino else {
            close(dir)
            return .refused("folder changed")
        }
        let file = openat(dir, "shots.jsonl", O_RDWR | O_APPEND | O_NOFOLLOW | O_NONBLOCK)
        guard file >= 0 else {
            let reason = "shots.jsonl: \(errorText())"
            close(dir)
            return .refused(reason)
        }
        let recording = Recording(dir: dir, file: file)
        guard fstat(file, &st) == 0, Int(st.st_mode) & 0o170000 == 0o100000, st.st_nlink == 1 else {
            return .refused("shots.jsonl: not a plain file with one link")
        }
        removeParts(dir)
        guard let counted = cutTornTail(file) else { return .refused("shots.jsonl: \(errorText())") }
        return .ok(recording, counted)
    }

    /// Deletes every `.*.hlshots.part` in the folder: only this tool makes such names.
    private func removeParts(_ dir: Int32) {
        let copy = dup(dir)
        guard copy >= 0 else { return }
        guard let list = fdopendir(copy) else {
            close(copy)
            return
        }
        defer { closedir(list) }
        rewinddir(list)
        while let entry = readdir(list) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
            }
            if name.hasPrefix("."), name.hasSuffix(".hlshots.part") { _ = unlinkat(dir, name, 0) }
        }
    }

    /// Cuts every byte after the last newline; the count of the lines with a `file` key, or nil.
    private func cutTornTail(_ file: Int32) -> Int? {
        var bytes: [UInt8] = []
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let offset = off_t(bytes.count)
            let n = buffer.withUnsafeMutableBytes { pread(file, $0.baseAddress, $0.count, offset) }
            if n < 0 { return nil }
            if n == 0 { break }
            bytes.append(contentsOf: buffer[0..<n])
        }
        let keep = (bytes.lastIndex(of: 10) ?? -1) + 1
        if keep < bytes.count, ftruncate(file, off_t(keep)) != 0 { return nil }
        let key = Array("\"file\"".utf8)
        return bytes[0..<keep].split(separator: 10).filter { holds($0, key) }.count
    }

    // --- The saver (docs/specs/409.md, section 6) ---

    private func saverLoop() {
        while true {
            m.lock()
            while job == nil && finishing == nil { m.wait() }
            running = true
            let frame = job
            let end = frame == nil ? finishing : nil
            if frame != nil { job = nil } else { finishing = nil }
            m.unlock()
            if let frame = frame { save(frame) } else if let end = end { finish(end) }
            m.with { running = false }
        }
    }

    /// The summary and the end line of `f`'s generation, then idle. A stale generation writes
    /// nothing, and a final line that lands after its generation went stale is cut back. The end
    /// line comes only after its summary committed, so the totals agree. Its end is `write` when
    /// a line of this saving did not commit. A final line that does not commit gives
    /// `shots: write`. `shots: off` comes from here only when no stop waits on this end.
    private func finish(_ f: Finish) {
        let held: Recording? = m.with { gen == f.gen ? recording : nil }
        var committed = true
        if let recording = held {
            committed = commitSummary(recording, f.gen, final: true)
            if committed {
                let line: String? = m.with {
                    guard gen == f.gen else { return nil }
                    let end = failedWrite ? "write" : f.end
                    return "{\"order\": \(order), \"pid\": \(pid), \"end\": \"\(end)\", \"eligible\": \(eligible), "
                        + "\"selected\": \(selected), \"saved\": \(saved), \"through_ns\": \(now())}\n"
                }
                committed = line.map { appendLine(recording, $0, current: f.gen) } ?? false
            }
        }
        if !committed, let current = m.with({ gen == f.gen ? self.order : nil }) { say("shots: write \(current)") }
        let ended: (UInt64, Bool, Recording?)? = m.with {
            guard gen == f.gen else { return nil }
            gen += 1
            phase = .idle
            return (order, saverSaysOff, takeRecording())
        }
        if let ended = ended, ended.1 { say("shots: off \(ended.0)") }
    }

    private func save(_ j: Job) {
        // 1: scale and encode, then let the buffer go, before any file work
        let encoded: Encoded? = {
            let encode = j.encode
            j.encode = nil
            return encode?(j.scale)
        }()
        let dir = j.recording.dir
        let name = "\(j.displayNs).jpg", part = ".\(j.displayNs).hlshots.part"
        // 2: the .part, made new
        guard let picture = encoded, writePart(dir, part, picture.bytes) else {
            drop(j) { $0.write += 1 }
            return afterFrame(j)
        }
        // 3: a stale generation commits nothing
        hook(.beforeCheck)
        guard m.with({ j.gen == gen }) else {
            _ = unlinkat(dir, part, 0)
            return
        }
        hook(.afterCheck)
        // 4: published with no overwrite
        if linkat(dir, part, dir, name, 0) != 0 {
            let exists = errno == EEXIST
            _ = unlinkat(dir, part, 0)
            drop(j) { if exists { $0.exists += 1 } else { $0.write += 1 } }
            return afterFrame(j)
        }
        _ = unlinkat(dir, part, 0)
        // 5: the line commits the JPEG
        let line = "{\"display_ns\": \(j.displayNs), \"callback_ns\": \(j.callbackNs), \"file\": \"\(name)\", "
            + "\"w\": \(picture.w), \"h\": \(picture.h), \"every\": \(j.every), \"order\": \(j.order)}\n"
        guard appendLine(j.recording, line) else {
            _ = unlinkat(dir, name, 0)
            return failWrite(j, dropped: true)
        }
        let full: Bool = m.with {
            guard j.gen == gen else { return false }
            saved += 1
            guard saved >= left, phase == .on else { return false }
            phase = .stopping
            saverSaysOff = true
            return true
        }
        if full { return finish(Finish(gen: j.gen, end: "cap")) }
        afterFrame(j)
    }

    /// After a frame: a pending drop summary, after the frame's own line. A summary that does not
    /// commit ends the saving as a failed write.
    private func afterFrame(_ j: Job) {
        guard m.with({ j.gen == gen && phase == .on }) else { return }
        if !commitSummary(j.recording, j.gen) { failWrite(j, dropped: false) }
    }

    /// A line that did not commit: `shots: write`, and the saving ends (end `write`).
    private func failWrite(_ j: Job, dropped: Bool) {
        let (current, own): (Bool, Bool) = m.with {
            guard j.gen == gen else { return (false, false) }
            if dropped { drops.write += 1 }
            failedWrite = true
            guard phase == .on else { return (true, false) }
            phase = .stopping
            saverSaysOff = true
            return (true, true)
        }
        if current { say("shots: write \(j.order)") }
        if own { finish(Finish(gen: j.gen, end: "write")) }
    }

    private func drop(_ j: Job, _ count: (inout Drops) -> Void) {
        m.with { if j.gen == gen { count(&drops) } }
    }

    /// The JPEG under its .part name, made with O_EXCL in the folder.
    private func writePart(_ dir: Int32, _ part: String, _ bytes: [UInt8]) -> Bool {
        let fd = openat(dir, part, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o644)
        guard fd >= 0 else { return false }
        var done = 0
        while done < bytes.count {
            let n = bytes[done...].withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
            if n <= 0 { break }
            done += n
        }
        let closed = close(fd) == 0
        if done < bytes.count || !closed {
            _ = unlinkat(dir, part, 0)
            return false
        }
        return true
    }
}

// MARK: - The capture (macOS only)

#if canImport(ScreenCaptureKit) && !STRIP_RULES_TEST

/// `say` the message, then exit: a write to a closed pipe fails quietly (FileHandle's raised an
/// exception and aborted the tool: four crash reports on 11 and 12 Dec 2026, each at a reader's stop).
func fail(_ message: String, _ code: Int32 = 1) -> Never {
    say(message)
    exit(code)
}

/// One line on the standard error, in one write.
func say(_ message: String) {
    let bytes = Array((message + "\n").utf8)
    _ = bytes.withUnsafeBytes { write(2, $0.baseAddress, $0.count) }
}

// Every way out stops the stream first, so that nothing is left for the system's capture
// service to clean up after a program that just died.
// `gate` guards the facts below, so that a stop and the start cannot pass each other.
let gate = NSLock()
var live: SCStream?      // set before the start is asked for
var started = false      // the start came back
var leaving: Int32?      // the exit code, once somebody asked to leave
var shotsControl: ShotsControl?   // `--window`: the control verbs and the saver (#409)
var quiet: Quiet?        // `--shots`: what came since the last picture

/// The `quiet:` line, at a stop that somebody asked for (the reader leaves a silent stream so).
func sayQuiet() {
    gate.lock()
    let last = quiet
    gate.unlock()
    var load = [0.0]
    getloadavg(&load, 1)
    if let line = last?.line(now: uptimeNs(), load: load[0]) { say(line) }
}

/// Publishes the control (`--window`), under `gate`.
func publish(_ control: ShotsControl) {
    gate.lock()
    defer { gate.unlock() }
    shotsControl = control
}

/// The control, read under `gate`.
func currentControl() -> ShotsControl? {
    gate.lock()
    defer { gate.unlock() }
    return shotsControl
}

// Asks for the stop and returns: the stop's answer, or two seconds, ends the program. The
// caller may be the frames queue, which must not be held.
func stopThenExit(_ stream: SCStream, _ code: Int32) {
    currentControl()?.abandon()
    DispatchQueue.global().asyncAfter(deadline: .now() + 2) { exit(code) } // a stop that hangs
    stream.stopCapture { _ in exit(code) }
}

// The starter's two steps. Each returns the exit code when somebody already asked to leave.
func note(made stream: SCStream, _ silence: Quiet?) -> Int32? {
    gate.lock()
    defer { gate.unlock() }
    (live, quiet) = (stream, silence)
    return leaving
}

func noteStarted() -> Int32? {
    gate.lock()
    defer { gate.unlock() }
    started = true
    return leaving
}

func asked() -> Int32? {
    gate.lock()
    defer { gate.unlock() }
    return leaving
}

func finish(_ code: Int32) {
    // SIGTERM or a closed pipe: no end line, and a saver before its check commits nothing
    currentControl()?.abandon()
    gate.lock()
    let first = leaving == nil
    if first { leaving = code }
    let stream = live, running = started
    gate.unlock()
    guard first else { return }
    sayQuiet()
    guard let stream = stream else { exit(code) }     // no stream was made
    if running { return stopThenExit(stream, code) }
    // The start is on its way: the starter sees `leaving` when it comes back and stops the
    // stream itself. If the start never comes back, leave anyway.
    DispatchQueue.global().asyncAfter(deadline: .now() + 4) { exit(code) }
}

/// With `--shots`: the window at the start, and the band that is cut from it.
struct ShotsLayout {
    let window: WindowGeometry
    let band: BandControl
}

var timebase = mach_timebase_info_data_t()
/// A copy of a whole-window sample's pixels, and its encoder. Runs in the capture handler, for a
/// selected sample only, so the stream gets its surface back when the handler returns. (Live on
/// 6 Dec 2026, with JPEGs made by Core Image from the samples themselves, the stream stopped after
/// 3 saved frames: the surfaces stayed held. Which object held them is not measured.) A failed
/// copy gives an encoder of nil: the saver's `write` drop.
func copyForJPEG(_ buffer: CVPixelBuffer) -> (Double) -> Encoded? {
    guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return { _ in nil } }
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buffer) else { return { _ in nil } }
    let w = CVPixelBufferGetWidth(buffer)
    let h = CVPixelBufferGetHeight(buffer)
    let stride = CVPixelBufferGetBytesPerRow(buffer)
    let bytes = Data(bytes: base, count: stride * h)
    let space = CVImageBufferGetColorSpace(buffer)?.takeUnretainedValue() ?? CGColorSpace(name: CGColorSpace.sRGB)!
    // the saver is a plain thread with no pool of its own: each encode drains its own objects
    return { scale in autoreleasepool { encodeJPEG(bytes, w, h, stride, space, scale) } }
}

/// The JPEG of a copied whole-window sample (BGRA) at `scale`, quality 0.7. Runs on the saver's
/// thread.
func encodeJPEG(_ bytes: Data, _ width: Int, _ height: Int, _ stride: Int, _ space: CGColorSpace,
                _ scale: Double) -> Encoded? {
    let w = Int(Double(width) * scale)
    let h = Int(Double(height) * scale)
    let bgra = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    guard w > 0, h > 0, let provider = CGDataProvider(data: bytes as CFData),
          let whole = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: stride,
                              space: space, bitmapInfo: CGBitmapInfo(rawValue: bgra), provider: provider, decode: nil,
                              shouldInterpolate: true, intent: .defaultIntent),
          let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space.supportsOutput ? space : CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: bgra) else { return nil }
    context.interpolationQuality = .high
    context.draw(whole, in: CGRect(x: 0, y: 0, width: w, height: h))
    guard let picture = context.makeImage() else { return nil }
    let data = NSMutableData()
    guard let file = CGImageDestinationCreateWithData(data as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
        return nil
    }
    CGImageDestinationAddImage(file, picture, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
    guard CGImageDestinationFinalize(file) else { return nil }
    return Encoded(bytes: [UInt8](data as Data), w: w, h: h)
}

final class Frames: NSObject, SCStreamOutput, SCStreamDelegate {
    var left: Int
    let out = FileHandle.standardOutput
    /// With `--colour display`: the display's colour space, which each frame must carry.
    let space: CGColorSpace?
    /// With `--shots`: the whole window comes, and the band is cut from it.
    let layout: ShotsLayout?
    let control: ShotsControl?

    init(count: Int, space: CGColorSpace?, layout: ShotsLayout?, control: ShotsControl?) {
        left = count
        self.space = space
        self.layout = layout
        self.control = control
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        // Only whole frames: a sample can be an idle or a blank notice with no new picture.
        guard asked() == nil else { return }     // leaving: no frame after the last one
        guard type == .screen else { return }
        let info = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first
        let status = info?[.status] as? Int
        let buffer = sample.isValid && status == SCFrameStatus.complete.rawValue ? sample.imageBuffer : nil
        gate.lock()
        quiet?.sample(status: buffer == nil && status == 0 ? nil : status, now: uptimeNs())
        gate.unlock()
        guard let info = info, let buffer = buffer else { return }
        if let layout = layout { return shotsSample(info, buffer, layout) }
        if let space = space {
            let carried = CVBufferCopyAttachment(buffer, kCVImageBufferCGColorSpaceKey, nil)
            guard let carried = carried, CFEqual(carried, space) else {
                say("the frame is not in the display's colour space")
                return finish(2)
            }
        }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        var data = Data(capacity: 12 + width * height * 4)
        data.append(contentsOf: Array("HLC1".utf8))
        for number in [UInt32(width).littleEndian, UInt32(height).littleEndian] {
            withUnsafeBytes(of: number) { data.append(contentsOf: $0) }
        }
        for y in 0..<height {
            data.append(Data(bytes: base + y * stride, count: width * 4))
        }
        send(data)
    }

    /// A sample of the whole window (`--shots`): the 1:1 check, the selection, then the band in
    /// HLC2, or a layout record (docs/specs/409.md, sections 3 and 5).
    func shotsSample(_ info: [SCStreamFrameInfo: Any], _ buffer: CVPixelBuffer, _ layout: ShotsLayout) {
        let ticks = (info[.displayTime] as? NSNumber)?.uint64Value ?? 0
        let displayNs = ticks == 0 ? 0 : nanoseconds(ticks: ticks, numer: UInt64(timebase.numer), denom: UInt64(timebase.denom))
        let rect = (info[.contentRect] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0 as CFDictionary) }
        let contentScale = (info[.contentScale] as? NSNumber)?.doubleValue ?? 0
        let scaleFactor = (info[.scaleFactor] as? NSNumber)?.doubleValue ?? 0
        guard let rect = rect,
              oneToOne(contentRect: (x: Double(rect.origin.x), y: Double(rect.origin.y),
                                     w: Double(rect.width), h: Double(rect.height)),
                       contentScale: contentScale, scaleFactor: scaleFactor,
                       bufferW: CVPixelBufferGetWidth(buffer), bufferH: CVPixelBufferGetHeight(buffer),
                       window: layout.window) else {
            return send(Data(hlc2Header(width: 0, height: 0, flags: 1, displayNs: displayNs, order: 0)), counts: false)
        }
        let band = layout.band.current   // a `band` line applies from the next sample
        let order = control?.offer(displayNs: displayNs, callbackNs: uptimeNs()) { copyForJPEG(buffer) } ?? 0
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        var data = Data(capacity: 32 + band.w * band.h * 4)
        data.append(contentsOf: hlc2Header(width: band.w, height: band.h, flags: 0, displayNs: displayNs, order: order))
        for y in band.y..<(band.y + band.h) {
            data.append(Data(bytes: base + y * stride + band.x * 4, count: band.w * 4))
        }
        send(data)
    }

    /// One record on the pipe, whole; a strip frame counts against `count`. The write blocks the
    /// stream's sample queue until the reader takes it: the tool keeps no queue of frames, so a
    /// slow reader bounds the frame rate (#651; docs/specs/409.md, section 4).
    func send(_ data: Data, counts: Bool = true) {
        do { try out.write(contentsOf: data) } catch { return finish(0) } // the reader closed the pipe
        if counts, left > 0 {
            left -= 1
            if left == 0 { finish(0) }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        if let code = asked() { exit(code) }     // the stop we asked for
        fail("the capture stopped: \(error.localizedDescription)", 2)
    }
}

var stops: [DispatchSourceSignal] = []

/// The control verbs run here, one at a time; the back-stop's end too.
let controlQueue = DispatchQueue(label: "control")

/// The reader's control lines. The end of the input (the reader left) ends any saving.
func readControl(_ control: ShotsControl) {
    while let line = readLine() {
        controlQueue.sync { control.handle(line) }
    }
    controlQueue.sync { control.endInput() }
}

var arguments = CommandLine.arguments
var withShots = false
var inDisplaySpace = false
var windowOf: String?
var processOf: Int32?
var keep: [Any] = [] // the stream and its output must outlive the task that made them

// Streams `numbers` (display, x, y, width, height, frames a second, [count]) of `filter`: the
// rectangle in pixels from the filter's top-left corner. `space`: the colour space each frame must
// carry (`--colour display`), or nil for sRGB. `layout` (`--shots`): the whole window instead,
// at its size in pixels, with one more surface in the queue (the saver holds a copy, never a surface).
func start(filter: SCContentFilter, scale: CGFloat, numbers: [Int], space: CGColorSpace?,
           layout: ShotsLayout? = nil, control: ShotsControl? = nil) async throws {
    let configuration = SCStreamConfiguration()
    if let layout = layout {
        configuration.width = layout.window.pixelsW
        configuration.height = layout.window.pixelsH
        configuration.queueDepth = 4
    } else {
        configuration.sourceRect = CGRect(x: CGFloat(numbers[1]) / scale, y: CGFloat(numbers[2]) / scale,
                                          width: CGFloat(numbers[3]) / scale, height: CGFloat(numbers[4]) / scale)
        configuration.width = numbers[3]
        configuration.height = numbers[4]
        configuration.queueDepth = 3
    }
    configuration.pixelFormat = kCVPixelFormatType_32BGRA
    // With no name, ScreenCaptureKit gives the display's own colour space (seen on 22 Nov
    // 2026: the frames carry the space that CGDisplayCopyColorSpace gives). A display's
    // space has no name, so it cannot be named here.
    if space == nil { configuration.colorSpaceName = CGColorSpace.sRGB }
    configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(numbers[5]))
    configuration.showsCursor = false
    let frames = Frames(count: numbers.count > 6 ? numbers[6] : 0, space: space, layout: layout, control: control)
    let stream = SCStream(filter: filter, configuration: configuration, delegate: frames)
    try stream.addStreamOutput(frames, type: .screen, sampleHandlerQueue: DispatchQueue(label: "frames"))
    keep = [stream, frames]
    let silence = layout == nil ? nil : Quiet(since: uptimeNs())
    if let code = note(made: stream, silence) { exit(code) }          // asked to leave before the start: nothing is open
    try await stream.startCapture()
    if let code = noteStarted() { stopThenExit(stream, code) } // asked to leave during the start
}

// The program. Its statements sit in this function, called from one declaration at the end: a
// build with -parse-as-library (the rules' test) allows no statement at the top level, not even
// in a branch of #if that it leaves out.
func runTool() {
    // A closed pipe is an error on the write, not a death; a request to stop is a clean stop.
    signal(SIGPIPE, SIG_IGN)
    for number in [SIGTERM, SIGINT, SIGHUP] {
        signal(number, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
        source.setEventHandler { finish(0) }
        source.resume()
        stops.append(source)
    }
    // `--shots` may come before or after the other options, never after the verb
    let verb = arguments.firstIndex { $0 == "list" || $0 == "stream" } ?? arguments.count
    withShots = arguments[..<verb].contains("--shots")
    arguments = arguments[..<verb].filter { $0 != "--shots" } + arguments[verb...]
    if arguments.count >= 3, arguments[1] == "--colour" {
        guard ["srgb", "display"].contains(arguments[2]) else { fail("--colour: srgb or display, not \(arguments[2])") }
        inDisplaySpace = arguments[2] == "display"
        arguments.removeSubrange(1...2)
    }
    if arguments.count >= 3, arguments[1] == "--window" {
        windowOf = arguments[2]
        arguments.removeSubrange(1...2)
        // a value that is no number stays in the arguments: the usage error below
        if arguments.count >= 3, arguments[1] == "--pid", let pid = Int32(arguments[2]) {
            processOf = pid
            arguments.removeSubrange(1...2)
        }
    }
    if withShots, windowOf == nil || inDisplaySpace {
        fail("usage: --shots needs --window and the sRGB stream (docs/specs/409.md)")
    }
    mach_timebase_info(&timebase)
    _ = CGMainDisplayID() // starts the window server's connection: a window's filter needs it (it asserts otherwise)
    Task {
        do {
            // a window may be on another Space or under another window: all windows are asked for then
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: windowOf == nil)
            let displays = content.displays
            if let name = windowOf {
                if inDisplaySpace { fail("--window takes the sRGB stream only") }
                let theirs = content.windows.filter { $0.owningApplication?.applicationName == name && $0.windowLayer == 0 && $0.frame.width > 0 && $0.frame.height > 0 }
                let own = ofProcess(theirs, pid: processOf) { $0.owningApplication?.processID }
                guard let window = own.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else {
                    fail("no window of \(name) to capture", 3)
                }
                if let pid = processOf, let owner = window.owningApplication?.processID, owner != pid {
                    say("window: process \(pid) has none; the window of process \(owner)")
                }
                let filter = SCContentFilter(desktopIndependentWindow: window)
                let scale = CGFloat(filter.pointPixelScale)
                let width = Int(window.frame.width * scale), height = Int(window.frame.height * scale)
                if arguments.count == 2, arguments[1] == "list" {
                    print("0 \(width) \(height)")
                    exit(0)
                }
                let numbers = arguments.dropFirst(2).compactMap { Int($0) }
                guard arguments.count >= 8, arguments[1] == "stream", numbers.count >= 6, numbers.count == arguments.count - 2,
                      numbers[0] == 0, numbers[3] > 0, numbers[4] > 0, numbers[5] > 0 else {
                    fail("usage: strip_capture --window <application> [--pid <process id>] [--shots] list | stream 0 <x> <y> <width> <height> <frames a second> [count]")
                }
                var layout: ShotsLayout?
                if withShots {
                    guard bandInside(x: numbers[1], y: numbers[2], w: numbers[3], h: numbers[4], width: width, height: height) else {
                        fail("shots: band outside window", 1)
                    }
                    let band = BandControl(band: BandRect(x: numbers[1], y: numbers[2], w: numbers[3], h: numbers[4]),
                                           width: width, height: height)
                    layout = ShotsLayout(window: WindowGeometry(pointsW: Double(window.frame.width), pointsH: Double(window.frame.height),
                                                                scale: Double(scale), pixelsW: width, pixelsH: height),
                                         band: band)
                }
                let control = ShotsControl(
                    shotsMode: withShots, pid: getpid(), now: uptimeNs, say: say, append: posixAppend, hook: { _ in },
                    schedule: { ms, run in
                        DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(Int(ms))) { controlQueue.async(execute: run) }
                    }, band: layout?.band)
                publish(control)
                try await start(filter: filter, scale: scale, numbers: numbers, space: nil, layout: layout, control: control)
                Thread.detachNewThread { readControl(control) } // the reader's control lines (#409)
                return
            }
            if displays.isEmpty, arguments.count >= 2, arguments[1] == "stream" {
                fail("no display to capture (the displays may be asleep)", 3)
            }
            if arguments.count == 2, arguments[1] == "list" {
                for (index, display) in displays.enumerated() {
                    let scale = Int(SCContentFilter(display: display, excludingWindows: []).pointPixelScale)
                    print("\(index) \(display.width * scale) \(display.height * scale)")
                }
                exit(0)
            }
            let numbers = arguments.dropFirst(2).compactMap { Int($0) }
            guard arguments.count >= 8, arguments[1] == "stream", numbers.count >= 6, numbers.count == arguments.count - 2,
                  numbers[0] >= 0, numbers[0] < displays.count, numbers[3] > 0, numbers[4] > 0, numbers[5] > 0 else {
                fail("usage: strip_capture [--colour srgb|display] list | stream <display> <x> <y> <width> <height> <frames a second> [count]")
            }
            let display = displays[numbers[0]]
            let filter = SCContentFilter(display: display, excludingWindows: [])
            try await start(filter: filter, scale: CGFloat(filter.pointPixelScale), numbers: numbers,
                            space: inDisplaySpace ? CGDisplayCopyColorSpace(display.displayID) : nil)
        } catch {
            fail("capture failed: \(error.localizedDescription)")
        }
    }
    RunLoop.main.run()
}

let ran: Void = runTool()

#endif

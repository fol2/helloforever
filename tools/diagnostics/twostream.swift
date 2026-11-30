// #377 step 1: measure the strip stream with and without a second whole-window stream in the
// same process. A measurement tool, not shipped. Build: swiftc -O twostream.swift -o twostream. Run it only
// with no reader and no other capture running (it streams the window itself).
//
//   twostream <seconds> <extra fps (0 = none)> <jpeg dir>
//
// Stream 1 is the reader's own: the game window's top 6 rows, full width, at most 60 a second.
// Stream 2 (fps > 0): the whole window at half scale, each frame written as a JPEG (quality 0.7).
// Prints one line: strip frames, frames a second, largest gap, 99th percentile gap, extra frames.

import CoreGraphics
import CoreImage
import CoreMedia
import Foundation
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

let args = CommandLine.arguments
// the band's height in pixels: the live reader's (`ps -axww -o args | grep strip_capture`; 6 on the mini,
// 4 on the MacBook Pro on its HDMI monitor), even, as the reader streams it (#393)
let band = args.count == 5 ? Int(args[4]) ?? 0 : 6
guard args.count == 4 || args.count == 5, let seconds = Double(args[1]), let extraFps = Int(args[2]), band > 0, band % 2 == 0 else {
    FileHandle.standardError.write("usage: twostream <seconds> <extra fps> <jpeg dir> [band lines, even; default 6]\n".data(using: .utf8)!)
    exit(1)
}
let dir = URL(fileURLWithPath: args[3])

final class Strip: NSObject, SCStreamOutput {
    var times: [UInt64] = []
    let lock = NSLock()
    func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of t: SCStreamOutputType) {
        guard t == .screen, b.isValid,
              let a = CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = a.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
              let buf = b.imageBuffer else { return }
        // touch the pixels as the reader's tool does (copy them out)
        CVPixelBufferLockBaseAddress(buf, .readOnly)
        if let base = CVPixelBufferGetBaseAddress(buf) {
            _ = Data(bytes: base, count: CVPixelBufferGetBytesPerRow(buf) * CVPixelBufferGetHeight(buf))
        }
        CVPixelBufferUnlockBaseAddress(buf, .readOnly)
        lock.lock(); times.append(DispatchTime.now().uptimeNanoseconds); lock.unlock()
    }
}

final class Whole: NSObject, SCStreamOutput {
    var count = 0
    let ctx = CIContext()
    func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of t: SCStreamOutputType) {
        guard t == .screen, b.isValid,
              let a = CMSampleBufferGetSampleAttachmentsArray(b, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = a.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
              let buf = b.imageBuffer else { return }
        let ci = CIImage(cvPixelBuffer: buf)
        guard let cg = ctx.createCGImage(ci, from: ci.extent) else { return }
        let ms = DispatchTime.now().uptimeNanoseconds / 1_000_000
        let url = dir.appendingPathComponent("\(ms).jpg")
        guard let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(d, cg, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
        if CGImageDestinationFinalize(d) { count += 1 }
    }
}

_ = CGMainDisplayID()
let strip = Strip(), whole = Whole()
var keep: [Any] = []

Task {
    do {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        let theirs = content.windows.filter { $0.owningApplication?.applicationName == "Wow" && $0.frame.width > 0 }
        guard let w = theirs.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else {
            FileHandle.standardError.write("no Wow window\n".data(using: .utf8)!); exit(3)
        }
        let filter = SCContentFilter(desktopIndependentWindow: w)
        let scale = CGFloat(filter.pointPixelScale)
        let pw = Int(w.frame.width * scale)

        let c1 = SCStreamConfiguration()
        c1.sourceRect = CGRect(x: 0, y: 0, width: CGFloat(pw) / scale, height: CGFloat(band) / scale)
        c1.width = pw; c1.height = band
        c1.pixelFormat = kCVPixelFormatType_32BGRA
        c1.colorSpaceName = CGColorSpace.sRGB
        c1.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        c1.showsCursor = false; c1.queueDepth = 3
        let s1 = SCStream(filter: filter, configuration: c1, delegate: nil)
        try s1.addStreamOutput(strip, type: .screen, sampleHandlerQueue: DispatchQueue(label: "strip"))
        keep += [s1]
        try await s1.startCapture()

        var s2: SCStream?
        if extraFps > 0 {
            let c2 = SCStreamConfiguration()
            c2.width = Int(w.frame.width * scale * 0.5); c2.height = Int(w.frame.height * scale * 0.5)
            c2.pixelFormat = kCVPixelFormatType_32BGRA
            c2.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(extraFps))
            c2.showsCursor = false; c2.queueDepth = 3
            let s = SCStream(filter: filter, configuration: c2, delegate: nil)
            try s.addStreamOutput(whole, type: .screen, sampleHandlerQueue: DispatchQueue(label: "whole"))
            try await s.startCapture()
            s2 = s; keep += [s]
        }
        // the measured window starts when every stream runs: what came before is dropped
        strip.lock.lock(); strip.times.removeAll(); strip.lock.unlock()
        let extraBefore = whole.count
        try await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
        let extraFrames = whole.count - extraBefore
        try? await s2?.stopCapture()
        try? await s1.stopCapture()

        strip.lock.lock(); let t = strip.times; strip.lock.unlock()
        let gaps = zip(t.dropFirst(), t).map { Double($0 - $1) / 1e6 }.sorted()
        let span = t.count > 1 ? Double(t.last! - t.first!) / 1e9 : 0
        let p99 = gaps.isEmpty ? 0 : gaps[min(gaps.count - 1, Int(Double(gaps.count) * 0.99))]
        print(String(format: "extra=%d strip_frames=%d fps=%.2f max_gap_ms=%.1f p99_gap_ms=%.1f extra_frames=%d",
                     extraFps, t.count, span > 0 ? Double(t.count - 1) / span : 0, gaps.last ?? 0, p99, extraFrames))
        // a verdict needs its evidence: enough strip frames for the gaps, and frames of the extra stream
        if t.count < 10 { FileHandle.standardError.write("too few strip frames (\(t.count)): no measurement\n".data(using: .utf8)!); exit(4) }
        if extraFps > 0 && Double(extraFrames) < seconds * Double(extraFps) * 0.8 { FileHandle.standardError.write("the extra stream wrote \(extraFrames) frames in the window, under 80 % of its rate: no measurement\n".data(using: .utf8)!); exit(4) }
        exit(0)
    } catch {
        FileHandle.standardError.write("failed: \(error.localizedDescription)\n".data(using: .utf8)!); exit(2)
    }
}
// every wait has a limit (docs/code-standards.md, rule 10): a start or stop that hangs ends the run
DispatchQueue.main.asyncAfter(deadline: .now() + seconds + 20) {
    FileHandle.standardError.write("timed out: the capture did not start or stop in time\n".data(using: .utf8)!); exit(3)
}
RunLoop.main.run()

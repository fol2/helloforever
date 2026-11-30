// The game's windows as the window server sees them: number, owner, layer, on screen or not,
// and the bounds in points (#390: a window of 201 x 161 was the game as a Stage Manager thumbnail).
// usage: swift game-windows.swift   (needs Screen Recording for the window names)
import CoreGraphics
let all = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as! [[String: Any]]
let on = Set((CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]).map { $0[kCGWindowNumber as String] as! Int })
for w in all {
  let owner = w[kCGWindowOwnerName as String] as? String ?? ""
  let layer = w[kCGWindowLayer as String] as? Int ?? -1
  let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
  let n = w[kCGWindowNumber as String] as! Int
  if owner.lowercased().contains("warcraft") || owner == "Wow" || (layer == 0 && on.contains(n) && (b["Width"] as? Double ?? 0) > 1000) {
    print(n, owner, "layer", layer, "onscreen", on.contains(n), b["X"] ?? "", b["Y"] ?? "", b["Width"] ?? "", b["Height"] ?? "")
  }
}

import AppKit
import SwiftUI
import UsageCore
import WidgetKit

// Renders the views the app and widget ship, over PreviewBoard.sample, into PNGs, so UI changes
// can be reviewed without installing the widget or opening the menu.

struct SnapshotError: Error, CustomStringConvertible {
  let description: String
}

// `Snapshots --check-layout` draws every dial of the sample, crowded and stress boards at every
// menu and widget size with its bezel and its face apart, and fails if any face pixel lands on or
// beside a tick.
if CommandLine.arguments.dropFirst().first == "--check-layout" {
  try MainActor.assumeIsolated { try checkLayout() }
  exit(0)
}

guard CommandLine.arguments.count == 2 else {
  throw SnapshotError(description: "usage: Snapshots <output directory> | --check-layout")
}
let output = URL(filePath: CommandLine.arguments[1], directoryHint: .isDirectory)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

// WidgetKit publishes no macOS size table, so these approximate a desktop widget.
let widgetMargin: CGFloat = 16
let widgetSizes: [(WidgetFamily, String, CGSize)] = [
  (.systemMedium, "widget-medium", CGSize(width: 364, height: 170)),
  (.systemLarge, "widget-large", CGSize(width: 364, height: 382)),
  (.systemExtraLarge, "widget-xlarge", CGSize(width: 744, height: 382)),
]

/// Builds the board again for each image, right before drawing it, because SwiftUI draws
/// "Updated … ago" against the real clock.
@MainActor func write(
  _ name: String, board sample: (Date) throws -> Board = PreviewBoard.sample,
  _ draw: (Board, ColorScheme) throws -> CGImage
) throws {
  for scheme in [ColorScheme.light, .dark] {
    let image = try draw(try sample(.now), scheme)
    guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { throw SnapshotError(description: "Could not encode \(name) \(scheme) as PNG") }
    let file = output.appending(path: "\(name)-\(scheme)@2x.png")
    try png.write(to: file)
    print(file.path)
  }
}

/// A widget is drawn by SwiftUI alone, as `ImageRenderer` draws.
@MainActor func renderWidget(_ view: some View, _ scheme: ColorScheme) throws -> CGImage {
  let renderer = ImageRenderer(content: view.environment(\.colorScheme, scheme))
  renderer.scale = 2
  guard let image = renderer.cgImage else {
    throw SnapshotError(description: "ImageRenderer drew nothing in \(scheme)")
  }
  return image
}

/// The menu holds AppKit controls, which `ImageRenderer` draws as placeholders, so it is drawn
/// from a hosting view in a window that is never shown.
@MainActor func renderWindow(_ view: some View, _ scheme: ColorScheme) throws -> CGImage {
  let host = NSHostingView(rootView: view)
  host.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
  host.frame = CGRect(origin: .zero, size: host.fittingSize)
  let window = NSWindow(
    contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
  window.contentView = host
  host.layoutSubtreeIfNeeded()
  guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
    throw SnapshotError(description: "No bitmap for the menu in \(scheme)")
  }
  host.cacheDisplay(in: host.bounds, to: bitmap)
  guard let image = bitmap.cgImage, window.backingScaleFactor == 2 else {
    throw SnapshotError(
      description: "The menu drew at \(window.backingScaleFactor)x in \(scheme), not 2x")
  }
  return image
}

for (family, name, size) in widgetSizes {
  for (suffix, sample) in [("", PreviewBoard.sample), ("-6", PreviewBoard.crowded)] {
    try write(name + suffix, board: sample) { board, scheme in
      try renderWidget(
        BoardWidgetView(content: .board(board), family: family, now: .now)
          .padding(widgetMargin)
          .frame(width: size.width, height: size.height)
          .background(.background),
        scheme)
    }
  }
}
for (suffix, sample) in [
  ("", PreviewBoard.sample), ("-6", PreviewBoard.crowded), ("-stress", PreviewBoard.stress),
] {
  try write("menu" + suffix, board: sample) { board, scheme in
    try renderWindow(
      MenuWindow(model: BoardModel(showing: board), revealsOnOpen: false)
        .background(.windowBackground), scheme)
  }
}

/// Renders one dial's bezel and face alone, at 2x, as straight alpha bytes.
@MainActor func alphaMask(
  _ status: AccountStatus, diameter: CGFloat, compact: Bool, layers: DialLayers, now: Date
) throws -> (width: Int, height: Int, alpha: [UInt8]) {
  // Full dials get the menu's Sign In button, the widest form; compact ones only the widget's
  // words.
  let view = AccountDial(
    status: status, now: now, diameter: diameter, compact: compact,
    onSignIn: compact ? nil : {}
  )
  .environment(\.dialLayers, layers)
  .environment(\.colorScheme, .dark)
  // Drawn straight into a buffer made here and zeroed: for a layer with nothing to draw,
  // `ImageRenderer.cgImage` hands back its previous image instead of an empty one.
  let renderer = ImageRenderer(content: view)
  var mask: (width: Int, height: Int, alpha: [UInt8])?
  renderer.render { size, draw in
    let (width, height) = (Int((size.width * 2).rounded()), Int((size.height * 2).rounded()))
    var alpha = [UInt8](repeating: 0, count: width * height)
    let drew = alpha.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
          bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
          bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)
      else { return false }
      context.scaleBy(x: 2, y: 2)
      draw(context)
      return true
    }
    if drew { mask = (width, height, alpha) }
  }
  guard let mask else {
    throw SnapshotError(description: "No alpha context for \(status.account.folder)")
  }
  return mask
}

/// Every pair of layers must keep `gap` pixels apart: text from the ticks, text from the
/// subdial rings, and the rings from the ticks.
@MainActor func checkLayout() throws {
  try? FileManager.default.removeItem(atPath: "build/layout-failures")
  let now = Date.now
  let boards = [
    ("sample", try PreviewBoard.sample(now: now)),
    ("crowded", try PreviewBoard.crowded(now: now)),
    ("stress", try PreviewBoard.stress(now: now)),
  ]
  // The menu's 70% to 150%, and the compact dials the widgets draw.
  let sizes: [(CGFloat, Bool)] =
    stride(from: 0.7, through: 1.5, by: 0.05).map { (140 * $0, false) }
    + [44, 52, 60, 70, 80].map { ($0, true) }
  let pairs: [(String, DialLayers, String, DialLayers)] = [
    ("text", .text, "ticks", .bezel), ("text", .text, "rings", .rings),
    ("rings", .rings, "ticks", .bezel),
  ]
  let gap = 2
  var failures: [String] = []
  var checked = 0
  for (boardName, board) in boards {
    for status in board.accounts {
      for (diameter, compact) in sizes {
        var masks: [Int: (width: Int, height: Int, alpha: [UInt8])] = [:]
        for layer in [DialLayers.bezel, .rings, .text] {
          masks[layer.rawValue] = try alphaMask(
            status, diameter: diameter, compact: compact, layers: layer, now: now)
        }
        for (firstName, first, secondName, second) in pairs {
          guard let a = masks[first.rawValue], let b = masks[second.rawValue],
            a.width == b.width, a.height == b.height
          else {
            failures.append("\(boardName)/\(status.account.folder) at \(diameter): layers differ")
            continue
          }
          checked += 1
          var touches: [Int] = []
          for y in 0..<a.height {
            for x in 0..<a.width where a.alpha[y * a.width + x] > 24 {
              near: for dy in -gap...gap {
                for dx in -gap...gap {
                  let (nx, ny) = (x + dx, y + dy)
                  guard nx >= 0, ny >= 0, nx < b.width, ny < b.height else { continue }
                  if b.alpha[ny * b.width + nx] > 24 {
                    touches.append(y * a.width + x)
                    break near
                  }
                }
              }
            }
          }
          if !touches.isEmpty {
            let name =
              "\(boardName)-\(status.account.folder)-\(compact ? "compact" : "full")-"
              + "\(Int(diameter))-\(firstName)-\(secondName)"
            try writeFailure(
              name, first: a.alpha, second: b.alpha, touches: touches, a.width, a.height)
            failures.append("\(name): \(touches.count) px, see build/layout-failures/\(name).png")
          }
        }
      }
    }
  }
  print("checked \(checked) layer pairs")
  for failure in failures { print("FAIL", failure) }
  print(failures.isEmpty ? "nothing touches" : "\(failures.count) layer pairs touch")
  fflush(stdout)
  if !failures.isEmpty { exit(1) }
}

/// The first layer in white, the second in grey, and the pixels that touch in red.
func writeFailure(
  _ name: String, first: [UInt8], second: [UInt8], touches: [Int], _ width: Int, _ height: Int
) throws {
  var rgba = [UInt8](repeating: 0, count: width * height * 4)
  for index in 0..<(width * height) {
    let (a, b) = (first[index], second[index])
    let level = max(a, b / 2)
    rgba[index * 4..<index * 4 + 4] = [level, level, level, 255]
  }
  for index in touches { rgba[index * 4..<index * 4 + 4] = [255, 40, 40, 255] }
  let directory = URL(filePath: "build/layout-failures", directoryHint: .isDirectory)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  guard
    let provider = CGDataProvider(data: Data(rgba) as CFData),
    let image = CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
    let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
  else { throw SnapshotError(description: "Could not draw \(name)") }
  try png.write(to: directory.appending(path: "\(name).png"))
}

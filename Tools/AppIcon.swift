// Draws the app icon: the board's watch dial on a graphite tile, at 1024 px.
// Usage: swiftc -swift-version 5 Tools/AppIcon.swift -o build/app-icon && build/app-icon <out.png>

import AppKit
import SwiftUI

/// Ticks from twelve o'clock round to `percent`, a long one every fifth, as in the app's bezel.
struct TickRing: Shape {
  var percent: Double
  var majorOnly = false
  var minorOnly = false

  func path(in rect: CGRect) -> Path {
    var path = Path()
    let center = CGPoint(x: rect.midX, y: rect.midY)
    let radius = rect.width / 2
    for index in 0..<60 where Double(index) * 100 / 60 < percent {
      let major = index % 5 == 0
      if majorOnly && !major || minorOnly && major { continue }
      let width: CGFloat = major ? 13 : 7
      let length: CGFloat = major ? 50 : 30
      path.addRoundedRect(
        in: CGRect(x: -width / 2, y: -radius, width: width, height: length),
        cornerSize: CGSize(width: width / 2, height: width / 2),
        transform: CGAffineTransform(translationX: center.x, y: center.y)
          .rotated(by: Double(index) / 60 * 2 * .pi))
    }
    return path
  }
}

struct Pointer: Shape {
  func path(in rect: CGRect) -> Path {
    Path { path in
      path.move(to: CGPoint(x: rect.minX, y: rect.minY))
      path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
      path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
      path.closeSubpath()
    }
  }
}

/// A hand tapering from the hub to a point, drawn pointing up.
struct Needle: Shape {
  func path(in rect: CGRect) -> Path {
    Path { path in
      path.move(to: CGPoint(x: rect.midX, y: rect.minY))
      path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
      path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
      path.closeSubpath()
    }
  }
}

/// A four-point sparkle, the usual mark for AI.
struct Sparkle: Shape {
  func path(in rect: CGRect) -> Path {
    let center = CGPoint(x: rect.midX, y: rect.midY)
    let outer = rect.width / 2
    let inner = outer * 0.2
    return Path { path in
      for index in 0..<8 {
        let angle = Double(index) * .pi / 4 - .pi / 2
        let radius = index.isMultiple(of: 2) ? outer : inner
        let point = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
        if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
      }
      path.closeSubpath()
    }
  }
}

struct Icon: View {
  static let used = 72.0
  static let orange = Color(red: 1.0, green: 0.62, blue: 0.04)

  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 185, style: .continuous)
        .fill(
          LinearGradient(
            colors: [Color(white: 0.24), Color(white: 0.09)], startPoint: .top, endPoint: .bottom)
        )
        .overlay {
          RoundedRectangle(cornerRadius: 185, style: .continuous)
            .strokeBorder(
              LinearGradient(
                colors: [.white.opacity(0.22), .white.opacity(0.02)], startPoint: .top,
                endPoint: .bottom),
              lineWidth: 3)
        }
        .frame(width: 824, height: 824)
        .shadow(color: .black.opacity(0.35), radius: 18, y: 10)

      Circle()
        .fill(
          RadialGradient(
            colors: [Color(white: 0.13), Color(white: 0.05)], center: .center, startRadius: 0,
            endRadius: 340)
        )
        .overlay { Circle().strokeBorder(.white.opacity(0.07), lineWidth: 3) }
        .frame(width: 680, height: 680)
        .shadow(color: .black.opacity(0.5), radius: 10, y: 6)

      ZStack {
        TickRing(percent: 100, minorOnly: true).fill(.white.opacity(0.16))
        TickRing(percent: 100, majorOnly: true).fill(.white.opacity(0.3))
        TickRing(percent: Self.used).fill(.white)
        Pointer()
          .fill(Self.orange)
          .frame(width: 46, height: 40)
          .offset(y: -310 - 30)
          .rotationEffect(.degrees(360 * Self.used / 100))
        Sparkle()
          .fill(.white.opacity(0.9))
          .frame(width: 92, height: 92)
          .offset(y: -150)
        VStack(spacing: 0) {
          Needle().fill(.white).frame(width: 20, height: 250)
          Capsule().fill(.white).frame(width: 12, height: 64)
        }
        .offset(y: -125 + 32)
        .rotationEffect(.degrees(360 * Self.used / 100))
        .shadow(color: .black.opacity(0.45), radius: 6, y: 3)
        Circle().fill(.white).frame(width: 44, height: 44)
        Circle().fill(Self.orange).frame(width: 16, height: 16)
      }
      .frame(width: 620, height: 620)
    }
    .frame(width: 1024, height: 1024)
  }
}

let output = URL(filePath: CommandLine.arguments[1])
try MainActor.assumeIsolated {
  let renderer = ImageRenderer(content: Icon())
  renderer.scale = 1
  guard let image = renderer.cgImage,
    let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
  else { throw CocoaError(.fileWriteUnknown) }
  try png.write(to: output)
}

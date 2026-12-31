import SwiftUI
import UsageCore

/// Which parts of a dial to draw. The app draws all of them; the layout check draws each alone
/// and compares them, so no text lands on a tick or a ring unnoticed. A hidden part keeps its
/// space, so every layer is laid out exactly as in the full dial.
struct DialLayers: OptionSet {
  let rawValue: Int

  /// The ticks and the pointer.
  static let bezel = DialLayers(rawValue: 1 << 0)
  /// The subdials' rings, and the hairline between scopes.
  static let rings = DialLayers(rawValue: 1 << 1)
  /// Every figure, caption, label and button.
  static let text = DialLayers(rawValue: 1 << 2)
  static let all: DialLayers = [.bezel, .rings, .text]
}

extension EnvironmentValues {
  @Entry var dialLayers = DialLayers.all
}

extension View {
  /// Hides the view, keeping its space, unless `layers` includes `layer`.
  @ViewBuilder func layer(_ layer: DialLayers, of layers: DialLayers) -> some View {
    if layers.contains(layer) { self } else { hidden() }
  }
}

/// One account as a watch dial. Its main window lights the ticks of the bezel, with a pointer
/// at the tip of the lit ticks, and leads in the center. The other windows sit in subdials.
///
/// Drawn at 140 pt and scaled to `diameter` in proportion, text included, so every size keeps
/// the 140 pt layout's clearances. The compact form, for small widgets, drops the subdials and
/// leads with whichever window is closest to its limit.
struct AccountDial: View {
  let status: AccountStatus
  let now: Date
  let diameter: CGFloat
  var compact = false
  /// Makes "Sign In" a button. The widget, which can't run it, shows the words alone.
  var onSignIn: (() -> Void)?

  @Environment(\.dialLayers) private var layers

  var body: some View {
    let scale = diameter / 140
    ZStack {
      Bezel(window: lead, now: now, diameter: diameter)
        .layer(.bezel, of: layers)
      face(scale: scale)
    }
    .frame(width: diameter + 14 * scale, height: diameter + 14 * scale)
    .opacity(isStale ? 0.45 : 1)
  }

  /// The window the ticks are lit to and the figure shows. Nil for an account without usage.
  private var lead: UsageWindow? {
    guard case .usage(let reading, _) = status.display else { return nil }
    return compact ? reading.compactLead(at: now) : reading.dialLayout?.main
  }

  @ViewBuilder private func face(scale: CGFloat) -> some View {
    switch status.display {
    case .usage(let reading, _):
      if let layout = reading.dialLayout, let lead {
        if compact {
          // Only the figure fits inside a dial this small; its caption sits under the name.
          Figure(window: lead, now: now, scale: scale, size: 30, showsCaption: false)
            .layer(.text, of: layers)
        } else if layout.subdials.isEmpty {
          Figure(window: lead, now: now, scale: scale, size: 38)
            .layer(.text, of: layers)
        } else {
          // Three subdials shrink and close up so the row still fits across the dial.
          let three = layout.subdials.count > 2
          let subdialScale = scale * (three ? 0.78 : 1)
          // A hairline between scopes sits in the gap between two rings. The rings move apart for
          // it, but the time texts, when they are wider than that, set the row's width and close
          // up instead.
          let scoped = layout.subdials.contains(where: \.startsScope)
          let columnWidth = (SubDial.ringSize + (scoped ? 4 : 0)) * subdialScale
          let spacing = (three ? (scoped ? 4 : 5) : 12) * subdialScale
          Figure(window: lead, now: now, scale: scale, size: 28)
            .layer(.text, of: layers)
            .offset(y: -27 * scale)
          HStack(spacing: spacing) {
            ForEach(layout.subdials, id: \.self) { subdial in
              SubDial(subdial: subdial, now: now, scale: subdialScale)
                .frame(minWidth: columnWidth)
                .overlay(alignment: .topLeading) {
                  if subdial.startsScope {
                    ScopeHairline(scale: subdialScale)
                      .offset(x: -(spacing + ScopeHairline.width * subdialScale) / 2)
                  }
                }
            }
          }
          .offset(y: 23 * scale)
        }
      }
    case .notSignedIn:
      signIn(scale: scale).layer(.text, of: layers)
    case .unreadable(let reason):
      Text(compact ? "—" : "Couldn’t read")
        .font(.system(size: 11 * scale, weight: .medium))
        .foregroundStyle(.secondary)
        .help(reason)
        .layer(.text, of: layers)
    case .notReadYet:
      Text(compact ? "—" : "Reading…")
        .font(.system(size: 11 * scale, weight: .medium))
        .foregroundStyle(.secondary)
        .layer(.text, of: layers)
    }
  }

  @ViewBuilder private func signIn(scale: CGFloat) -> some View {
    // The widget's words keep a legible minimum; the menu's button scales with the board.
    let label = Text("Sign In")
      .font(.system(size: onSignIn == nil ? max(9, 11 * scale) : 11 * scale, weight: .medium))
    if let onSignIn {
      Button(action: onSignIn) {
        label
          .padding(.horizontal, 10 * scale)
          .padding(.vertical, 4 * scale)
          .background(.primary.opacity(0.08), in: Capsule())
      }
      .buttonStyle(.plain)
    } else {
      label.foregroundStyle(.secondary)
    }
  }

  private var isStale: Bool {
    if case .usage(_, _?) = status.display { return true }
    return false
  }
}

/// The lead figure in the center, with its length and time left beneath.
private struct Figure: View {
  let window: UsageWindow
  let now: Date
  let scale: CGFloat
  let size: CGFloat
  var showsCaption = true

  @Environment(\.usageReveal) private var reveal

  var body: some View {
    let used = window.usedPercent(at: now)
    let shown = reveal.shown ? used : used.map { _ in 0 }
    VStack(spacing: 1 * scale) {
      PercentText(
        percent: shown, size: size * scale, weight: .regular, signRatio: 0.5,
        style: used.map { usageStyle($0) } ?? AnyShapeStyle(.secondary)
      )
      .animation(reveal.animation, value: reveal.shown)
      if showsCaption {
        Text(windowCaption(window.lengthCaption, window, now: now))
          .font(.system(size: 9.5 * scale))
          .monospacedDigit()
          .foregroundStyle(.secondary)
          .lineLimit(1)
          .fixedSize()
      }
    }
  }
}

/// Sixty ticks around the edge, lit up to the window's usage, and a pointer outside them at the
/// same place, so the eye finds where usage stands.
private struct Bezel: View {
  let window: UsageWindow?
  let now: Date
  let diameter: CGFloat

  @Environment(\.usageReveal) private var reveal
  @Environment(\.calendar) private var calendar
  @Environment(\.locale) private var locale

  var body: some View {
    let scale = diameter / 140
    let used = window?.usedPercent(at: now)
    ZStack {
      TickRing(percent: 100, kind: .minor, scale: scale).fill(.primary.opacity(0.12))
      TickRing(percent: 100, kind: .major, scale: scale).fill(.primary.opacity(0.22))
      if let used {
        TickRing(percent: reveal.shown ? used : 0, kind: .all, scale: scale)
          .fill(usageStyle(used))
          .widgetAccentable()
          .animation(reveal.animation, value: reveal.shown)
        UsagePointer(style: usageStyle(used), scale: scale)
          .offset(y: -diameter / 2 - 4.5 * scale)
          .rotationEffect(.degrees(360 * min(reveal.shown ? used : 0, 100) / 100))
          .widgetAccentable()
          .animation(reveal.animation, value: reveal.shown)
      }
    }
    .frame(width: diameter, height: diameter)
    .help(window.map { windowHelp($0, now: now, calendar: calendar, locale: locale) } ?? "")
  }
}

/// Ticks from twelve o'clock round to `percent`, a long one every fifth. Animating `percent`
/// sweeps them on in order.
private struct TickRing: Shape {
  enum Kind { case all, major, minor }

  var percent: Double
  let kind: Kind
  let scale: CGFloat

  static let count = 60

  var animatableData: Double {
    get { percent }
    set { percent = newValue }
  }

  func path(in rect: CGRect) -> Path {
    var path = Path()
    let center = CGPoint(x: rect.midX, y: rect.midY)
    let radius = min(rect.width, rect.height) / 2
    for index in 0..<Self.count where Double(index) * 100 / Double(Self.count) < percent {
      let major = index % 5 == 0
      if kind == .major && !major || kind == .minor && major { continue }
      let width = (major ? 1.8 : 1.1) * scale
      let length = (major ? 8 : 5) * scale
      path.addRoundedRect(
        in: CGRect(x: -width / 2, y: -radius, width: width, height: length),
        cornerSize: CGSize(width: width / 2, height: width / 2),
        transform: CGAffineTransform(translationX: center.x, y: center.y)
          .rotated(by: Double(index) / Double(Self.count) * 2 * .pi))
    }
    return path
  }
}

/// A small triangle pointing in at the bezel.
private struct UsagePointer: View {
  let style: AnyShapeStyle
  let scale: CGFloat

  var body: some View {
    Path { path in
      path.move(to: .zero)
      path.addLine(to: CGPoint(x: 7 * scale, y: 0))
      path.addLine(to: CGPoint(x: 3.5 * scale, y: 6 * scale))
      path.closeSubpath()
    }
    .fill(style)
    .frame(width: 7 * scale, height: 6 * scale)
  }
}

/// Sets the subdials of one scope apart from those before them.
private struct ScopeHairline: View {
  let scale: CGFloat

  static let width: CGFloat = 1

  @Environment(\.dialLayers) private var layers

  var body: some View {
    Rectangle()
      .fill(.secondary)
      .frame(width: Self.width * scale, height: SubDial.ringSize * scale)
      .layer(.rings, of: layers)
  }
}

/// A small ring for one more window: its percent and label inside, its time left beneath.
private struct SubDial: View {
  let subdial: DialLayout.Subdial
  let now: Date
  let scale: CGFloat

  @Environment(\.usageReveal) private var reveal
  @Environment(\.calendar) private var calendar
  @Environment(\.locale) private var locale
  @Environment(\.dialLayers) private var layers

  static let ringSize: CGFloat = 32

  var body: some View {
    let window = subdial.window
    let used = window.usedPercent(at: now)
    let size = Self.ringSize * scale
    VStack(spacing: 3 * scale) {
      ZStack {
        ZStack {
          Circle().fill(.primary.opacity(0.05))
          Circle().stroke(.primary.opacity(0.12), lineWidth: 2.5 * scale)
          if let used {
            Circle()
              .trim(from: 0, to: reveal.shown ? min(used, 100) / 100 : 0)
              .stroke(
                usageStyle(used), style: StrokeStyle(lineWidth: 2.5 * scale, lineCap: .round)
              )
              .rotationEffect(.degrees(-90))
              .widgetAccentable()
              .animation(reveal.animation, value: reveal.shown)
          }
        }
        .layer(.rings, of: layers)
        // The line boxes' leading, not glyphs, would touch: the figure has no descenders.
        VStack(spacing: -2 * scale) {
          let shown = reveal.shown ? used : used.map { _ in 0 }
          PercentText(
            percent: shown, size: 10 * scale, weight: .medium, signRatio: 0.7,
            style: used.map { usageStyle($0) } ?? AnyShapeStyle(.secondary)
          )
          .lineLimit(1)
          .minimumScaleFactor(0.6)
          .animation(reveal.animation, value: reveal.shown)
          // The label sits below the middle, where the ring is narrower.
          Text(subdial.label)
            .font(.system(size: 7 * scale))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 2 * scale)
        }
        // Keeps the text's corners, which sit closest to the round stroke, clear of it; the
        // text shrinks to fit rather than reach the ring.
        .padding(.horizontal, 7 * scale)
        .layer(.text, of: layers)
      }
      .frame(width: size, height: size)
      .help(windowHelp(window, now: now, calendar: calendar, locale: locale))
      Text(window.timeLeft(at: now))
        .font(.system(size: 9.5 * scale))
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .fixedSize()
        .layer(.text, of: layers)
    }
  }
}

/// A dial with the account's name beneath, then the time of the last good read when the latest
/// one failed, otherwise the legend of a dial with a hairline.
struct DialCell: View {
  let status: AccountStatus
  /// `Board.displayName(of:)`, which needs the other accounts to tell same-named emails apart.
  let name: String
  let now: Date
  let diameter: CGFloat
  var compact = false
  var onSignIn: (() -> Void)?

  /// A cell is the dial plus a tenth of it on each side, for the pointer and the name.
  static let widthRatio: CGFloat = 1.2

  @Environment(\.calendar) private var calendar
  @Environment(\.locale) private var locale

  var body: some View {
    let scale = diameter / 140
    VStack(spacing: 6 * scale) {
      AccountDial(
        status: status, now: now, diameter: diameter, compact: compact, onSignIn: onSignIn)
      VStack(spacing: 1) {
        // The full email only as a tooltip, since the name is short or chosen.
        Text(name)
          .help(status.reading?.email ?? "")
          .font(.system(size: max(10, 13 * scale), weight: .semibold))
          .lineLimit(1)
          .truncationMode(.middle)
        ForEach(Array(caption.lines.enumerated()), id: \.offset) { _, line in
          Text(line)
            .font(.system(size: max(8.5, caption.size * scale)))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .help(note?.failure ?? "")
        }
      }
    }
    .frame(width: diameter * Self.widthRatio)
  }

  /// The lines under the name, with their font size on a 140 pt dial: the age of a stale reading,
  /// a compact dial's caption, or the legend, which is set smaller. One blank line when there is
  /// none of these.
  private var caption: (lines: [String], size: CGFloat) {
    if let note { return ([note.text], 10) }
    if compact { return ([compactCaption ?? " "], 10) }
    return Self.legend(of: status).map { ($0, 8.5) } ?? ([" "], 10)
  }

  /// Which models each side of the dial's hairline covers. Nil for a stale reading, whose line
  /// says its age.
  private static func legend(of status: AccountStatus) -> [String]? {
    guard case .usage(let reading, nil) = status.display else { return nil }
    return reading.dialLayout?.legend(unscoped: status.account.provider.displayName)
  }

  /// How many lines a full dial of `status` has under its name.
  static func captionLineCount(of status: AccountStatus) -> Int {
    legend(of: status)?.count ?? 1
  }

  /// What a compact dial has no room for: its lead window and time left, or why it has none.
  private var compactCaption: String? {
    switch status.display {
    case .usage(let reading, _):
      reading.compactLead(at: now).map { windowCaption(reading.shortLabel(of: $0), $0, now: now) }
    case .unreadable: "Couldn’t read"
    case .notReadYet: "Reading…"
    case .notSignedIn: nil
    }
  }

  /// When the latest read failed, the age of the reading still shown, with the failure as its
  /// tooltip.
  private var note: (text: String, failure: String)? {
    guard case .usage(let reading, let failure?) = status.display else { return nil }
    let time = ShortTime.text(reading.fetchedAt, now: now, calendar: calendar, locale: locale)
    return (compact ? time : "as of \(time)", failure)
  }
}

/// One provider's dials in balanced rows, centered, with the provider's name above.
struct ProviderDials<Cell: View>: View {
  let provider: Provider
  let statuses: [AccountStatus]
  let maxPerRow: Int
  let spacing: CGFloat
  @ViewBuilder let cell: (AccountStatus, Int) -> Cell

  var body: some View {
    VStack(alignment: .leading, spacing: spacing) {
      Text(provider.displayName)
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.secondary)
      VStack(spacing: spacing) {
        let lengths = BalancedRows.lengths(count: statuses.count, maxPerRow: maxPerRow)
        ForEach(Array(lengths.enumerated()), id: \.offset) { row, length in
          let start = lengths[..<row].reduce(0, +)
          HStack(alignment: .top, spacing: 0) {
            ForEach(start..<start + length, id: \.self) { index in
              cell(statuses[index], index)
            }
          }
          .frame(maxWidth: .infinity)
        }
      }
    }
  }
}

/// "7 days · 2d 9h", or "7d · 2d 9h" with the short label where there is no room to spell the
/// length out, with `UsageWindow.timeLeft` for a window that has reset or hasn't started.
private func windowCaption(_ label: String, _ window: UsageWindow, now: Date) -> String {
  "\(label) · \(window.timeLeft(at: now))"
}

/// A whole percent with its sign set smaller, "31%", rolling between values. "—" when there is
/// none.
private struct PercentText: View {
  let percent: Double?
  let size: CGFloat
  let weight: Font.Weight
  let signRatio: CGFloat
  let style: AnyShapeStyle

  var body: some View {
    if let percent {
      Text(
        "\(Text("\(wholePercent(percent))").font(.system(size: size, weight: weight)))\(Text("%").font(.system(size: size * signRatio, weight: weight)))"
      )
      .monospacedDigit()
      .contentTransition(.numericText(value: percent))
      .foregroundStyle(style)
    } else {
      Text("—")
        .font(.system(size: size, weight: weight))
        .foregroundStyle(style)
    }
  }
}

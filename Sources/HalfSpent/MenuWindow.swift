import AppKit
import SwiftUI
import UsageCore

struct MenuWindow: View {
  @Bindable var model: BoardModel
  /// Each opening sweeps the ticks from zero and rolls the percents up, one account after another.
  /// Snapshots turn it off, since they draw one frame.
  let revealsOnOpen: Bool

  @State private var opened = false
  /// How large the board is drawn, 1 being 140 pt dials. Set by dragging the corner grip.
  @AppStorage("boardScale") private var scale = 1.0
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    CappedHeight(maxHeight: NSScreen.main?.visibleFrame.height) {
      VStack(alignment: .leading, spacing: 10) {
        problems
        // A board that fits is drawn plainly; only a taller one scrolls.
        ViewThatFits(in: .vertical) {
          accounts
          ScrollView { accounts }
        }
        footer
      }
      .padding(18)
      .frame(width: width)
      .overlay(alignment: .bottomTrailing) {
        ResizeGrip(scale: $scale, range: Self.scaleRange, width: width).padding(5)
      }
      // Thick enough that a bright wallpaper doesn't wash out the unlit ticks.
      .background(.thickMaterial)
    }
    .background(WindowVisibility { opened = $0 })
  }

  private static let scaleRange = 0.7...1.5
  private static let maxPerRow = 3

  private var dialDiameter: CGFloat {
    140 * min(max(scale, Self.scaleRange.lowerBound), Self.scaleRange.upperBound)
  }

  /// As wide as the widest row of dials, and never narrower than two, so the footer fits.
  private var width: CGFloat {
    let widest =
      providerGroups(model.board)
      .compactMap {
        BalancedRows.lengths(count: $0.statuses.count, maxPerRow: Self.maxPerRow).first
      }
      .max() ?? 0
    return CGFloat(max(widest, 2)) * dialDiameter * DialCell.widthRatio + 36
  }

  /// A gentle spring, each dial 60 ms after the one before. None under Reduce Motion, so the
  /// figures appear in place.
  private func reveal(row: Int) -> UsageReveal {
    UsageReveal(
      shown: opened || !revealsOnOpen,
      animation: reduceMotion
        ? nil : .spring(duration: 0.9, bounce: 0.12).delay(0.06 * Double(row)))
  }

  /// Wrapped rather than cut to one line, since a cut error message hides what to fix.
  private var problems: some View {
    Group {
      if let accountsUnreadable = model.accountsUnreadable {
        Text(accountsUnreadable).foregroundStyle(.red)
      }
      if let problem = model.problem {
        HStack(alignment: .firstTextBaseline) {
          Text(problem).foregroundStyle(.red)
          Spacer(minLength: 4)
          Button("Dismiss", systemImage: "xmark") { model.problem = nil }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
        }
      }
    }
    .font(.caption)
    .textSelection(.enabled)
  }

  @ViewBuilder private var accounts: some View {
    if model.board.accounts.isEmpty, model.accountsUnreadable == nil {
      Text("No accounts yet. Add one from the menu below.")
        .foregroundStyle(.secondary)
    } else {
      TimelineView(.everyMinute) { context in
        VStack(alignment: .leading, spacing: 14) {
          let groups = providerGroups(model.board)
          ForEach(Array(groups.enumerated()), id: \.element.provider) { groupIndex, group in
            let before = groups[..<groupIndex].reduce(0) { $0 + $1.statuses.count }
            if groupIndex > 0 { Divider().opacity(0.4) }
            ProviderDials(
              provider: group.provider, statuses: group.statuses, maxPerRow: Self.maxPerRow,
              spacing: 10
            ) { status, index in
              let name = model.board.displayName(of: status)
              DialCell(
                status: status, name: name, now: context.date, diameter: dialDiameter,
                onSignIn: { model.signIn(status.account) }
              )
              .environment(\.usageReveal, reveal(row: before + index))
              // A dial draws only ticks and text; without a shape, a right-click on the empty
              // face between them reaches nothing.
              .contentShape(.rect)
              .contextMenu { AccountMenu(status: status, name: name, model: model) }
            }
          }
        }
      }
    }
  }

  private var footer: some View {
    HStack(spacing: 10) {
      if let updatedAt = model.board.updatedAt {
        UpdatedText(updatedAt: updatedAt)
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      Spacer()
      if model.isBusy {
        ProgressView().controlSize(.small)
      } else {
        Button("Refresh Now", systemImage: "arrow.clockwise") {
          Task { await model.refresh() }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .help("Refresh Now")
        .disabled(model.accountsUnreadable != nil)
      }
      Menu {
        ForEach(Provider.allCases, id: \.self) { provider in
          Button("Add \(provider.displayName) Account") { model.addAccount(provider: provider) }
            .disabled(model.accountsUnreadable != nil)
        }
        Divider()
        Picker("Show in Menu Bar", selection: $model.menuBarAccountID) {
          Text("Icon Only").tag(UUID?.none)
          ForEach(model.board.accounts) { status in
            Text(model.board.displayName(of: status)).tag(Optional(status.id))
          }
        }
        .pickerStyle(.menu)
        Picker("Refresh Every", selection: $model.refreshInterval) {
          ForEach(RefreshInterval.allCases, id: \.self) { interval in
            Text(interval.label).tag(interval)
          }
        }
        .pickerStyle(.menu)
        Toggle(
          "Open at Login",
          isOn: Binding(get: { model.opensAtLogin }, set: { model.setOpensAtLogin($0) }))
        Divider()
        Button("Quit \(appName)") { NSApplication.shared.terminate(nil) }
      } label: {
        Label("More", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
      }
      .menuStyle(.borderlessButton)
      .menuIndicator(.hidden)
      .fixedSize()
    }
  }
}

/// Three diagonal strokes in the corner that scale the board when dragged, since a menu bar
/// window can't be resized by its edges but does follow its content's size. Double-click goes
/// back to the original size.
private struct ResizeGrip: View {
  @Binding var scale: Double
  let range: ClosedRange<Double>
  let width: CGFloat

  /// Where the drag began, in screen points: the window moves as it resizes, so a position
  /// inside it would drift under the pointer.
  @State private var start: (mouse: NSPoint, scale: Double, width: CGFloat)?

  var body: some View {
    Path { path in
      for inset in [3.0, 7, 11] {
        path.move(to: CGPoint(x: 14, y: inset))
        path.addLine(to: CGPoint(x: inset, y: 14))
      }
    }
    .stroke(.tertiary, style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
    .frame(width: 14, height: 14)
    .contentShape(.rect)
    .pointerStyle(.frameResize(position: .bottomTrailing))
    .gesture(
      DragGesture(minimumDistance: 1)
        .onChanged { _ in
          let mouse = NSEvent.mouseLocation
          let origin = start ?? (mouse, scale, width)
          start = origin
          // Right and down both grow it; screen y counts up.
          let grow = ((mouse.x - origin.mouse.x) + (origin.mouse.y - mouse.y)) / 2
          let scaled = origin.scale * (origin.width + grow) / origin.width
          scale = min(max(scaled, range.lowerBound), range.upperBound)
        }
        .onEnded { _ in start = nil }
    )
    .onTapGesture(count: 2) { scale = 1 }
    .help("Drag to resize. Double-click for the original size.")
  }
}

private struct AccountMenu: View {
  let status: AccountStatus
  let name: String
  let model: BoardModel

  var body: some View {
    Button("Rename…") {
      guard let newName = askForName() else { return }
      model.rename(status.account, to: newName)
    }
    Toggle(
      "Show in Menu Bar",
      isOn: Binding(
        get: { model.menuBarAccountID == status.id },
        set: { model.menuBarAccountID = $0 ? status.id : nil }))
    Divider()
    Button("Sign In Again…") { model.signIn(status.account) }
    Button("Show in Finder") { model.showInFinder(status.account) }
    Divider()
    Button("Remove…", role: .destructive) {
      guard confirmRemoval() else { return }
      Task { await model.remove(status.account) }
    }
    .disabled(model.isBusy)
  }

  private func confirmRemoval() -> Bool {
    let account = status.account
    let cli = account.provider.cli
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = "Remove the \(account.provider.displayName) account \(name)?"
    let folder = "~/.halfspent/\(account.folder)"
    alert.informativeText =
      cli.logoutArguments.map {
        "\(appName) signs this account out with “\(([cli.executableName] + $0).joined(separator: " "))” "
          + "in \(folder), then deletes that folder."
      } ?? "\(appName) deletes \(folder), which holds this account’s login."
    alert.addButton(withTitle: "Remove")
    alert.addButton(withTitle: "Cancel")
    NSApplication.shared.activate()
    return alert.runModal() == .alertFirstButtonReturn
  }

  /// The name typed, or nil when cancelled. An empty name goes back to the email's.
  private func askForName() -> String? {
    let alert = NSAlert()
    alert.messageText = "Rename \(name)"
    alert.informativeText =
      status.reading.map { "\($0.email). Leave it empty to show the email’s name." }
      ?? "Leave it empty to show the email’s name once it’s read."
    let field = NSTextField(string: status.account.name ?? "")
    field.placeholderString = name
    field.frame = NSRect(x: 0, y: 0, width: 240, height: 24)
    alert.accessoryView = field
    alert.addButton(withTitle: "Rename")
    alert.addButton(withTitle: "Cancel")
    alert.window.initialFirstResponder = field
    NSApplication.shared.activate()
    return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
  }
}

/// Reports whether the window holding this view is on screen, from its occlusion state. The menu
/// bar window is hidden and shown again rather than rebuilt, so `onAppear` would run once per
/// launch, not once per opening.
private struct WindowVisibility: NSViewRepresentable {
  let onChange: (Bool) -> Void

  func makeNSView(context: Context) -> ObservingView {
    ObservingView(onChange: onChange)
  }

  func updateNSView(_ view: ObservingView, context: Context) {
    view.onChange = onChange
  }

  final class ObservingView: NSView {
    var onChange: (Bool) -> Void
    private var observer: (any NSObjectProtocol)?

    init(onChange: @escaping (Bool) -> Void) {
      self.onChange = onChange
      super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      nil
    }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if let observer { NotificationCenter.default.removeObserver(observer) }
      observer = nil
      guard let window else {
        onChange(false)
        return
      }
      observer = NotificationCenter.default.addObserver(
        forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated { self?.report() }
      }
      report()
    }

    private func report() {
      onChange(window?.occlusionState.contains(.visible) == true)
    }
  }
}

/// Sizes its content to its ideal height, capped at `maxHeight`, and proposes that height so a
/// `ViewThatFits` inside can switch to scrolling. A menu bar window is otherwise sized to its
/// ideal height however tall that is.
private struct CappedHeight: Layout {
  let maxHeight: CGFloat?

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    subviews.reduce(.zero) { size, subview in
      let ideal = subview.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
      return CGSize(
        width: max(size.width, ideal.width),
        height: max(size.height, min(ideal.height, maxHeight ?? ideal.height)))
    }
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    for subview in subviews {
      subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
  }
}

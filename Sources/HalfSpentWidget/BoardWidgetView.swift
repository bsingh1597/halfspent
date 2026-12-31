import AppIntents
import SwiftUI
import UsageCore
import WidgetKit

struct BoardWidgetView: View {
  enum Content {
    case board(Board)
    case notSavedYet
    case unreadable(String)
  }

  let content: Content
  let family: WidgetFamily
  /// The timeline entry's date, so a window drawn after its reset shows "—".
  let now: Date

  var body: some View {
    switch content {
    case .notSavedYet:
      Message(text: "Open \(appName) and add an account.")
    case .unreadable(let reason):
      Message(text: reason)
    case .board(let board) where board.accounts.isEmpty:
      Message(text: "No accounts yet. Add one from the \(appName) menu.")
    case .board(let board) where family == .systemMedium:
      DialStrip(board: board, now: now)
    case .board(let board) where family == .systemExtraLarge:
      DialBoard(board: board, now: now, maxPerRow: 3, sideBySide: true)
    case .board(let board):
      DialBoard(board: board, now: now, maxPerRow: 3)
    }
  }
}

/// When the board was read, with the same refresh button as the menu's.
private struct WidgetFooter: View {
  let updatedAt: Date?

  static let height: CGFloat = 14

  var body: some View {
    HStack {
      if let updatedAt {
        UpdatedText(updatedAt: updatedAt).invalidatableContent()
      }
      Spacer()
      // The padding widens what a click can hit, around an 11 pt icon, without moving anything.
      Button(intent: RefreshIntent()) {
        Label("Refresh Now", systemImage: "arrow.clockwise")
          .padding(8)
          .contentShape(.rect)
          .padding(-8)
      }
      .labelStyle(.iconOnly)
      .buttonStyle(.plain)
    }
    .font(.caption2)
    .foregroundStyle(.secondary)
    .frame(height: Self.height)
  }
}

private struct Message: View {
  let text: String

  var body: some View {
    Text(text)
      .font(.callout)
      .foregroundStyle(.secondary)
      .multilineTextAlignment(.center)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

/// Every account's dial in balanced rows, sized to fill the widget: as large as the widest row
/// allows across, and the rows allow down. Side by side, each provider's section is a column of
/// the one row, for a widget wider than it is tall.
private struct DialBoard: View {
  let board: Board
  let now: Date
  let maxPerRow: Int
  var sideBySide = false

  /// Below this a dial's subdials and their times no longer fit inside the bezel, so it draws
  /// in its compact form.
  private static let fullDialMinimum: CGFloat = 88
  private static let captionHeight: CGFloat = 12
  private static let spacing: CGFloat = 6

  var body: some View {
    GeometryReader { geometry in
      let groups = providerGroups(board)
      let counts = groups.map(\.statuses.count)
      let fullDiameter = Self.diameter(
        for: counts,
        captionLines: groups.map { $0.statuses.map(DialCell.captionLineCount).max() ?? 1 },
        maxPerRow: maxPerRow, sideBySide: sideBySide, in: geometry.size)
      let compact = fullDiameter < Self.fullDialMinimum
      // A compact dial has one line under its name, so it needs no room for a legend.
      let diameter =
        compact
        ? Self.diameter(
          for: counts, captionLines: counts.map { _ in 1 }, maxPerRow: maxPerRow,
          sideBySide: sideBySide, in: geometry.size)
        : fullDiameter
      VStack(alignment: .leading, spacing: Self.spacing) {
        let sections = ForEach(groups, id: \.provider) { group in
          ProviderDials(
            provider: group.provider, statuses: group.statuses, maxPerRow: maxPerRow,
            spacing: Self.spacing
          ) { status, _ in
            DialCell(
              status: status, name: board.displayName(of: status), now: now, diameter: diameter,
              compact: compact)
          }
        }
        Spacer(minLength: 0)
        if sideBySide {
          HStack(alignment: .top, spacing: Self.spacing * 3) { sections }
            .frame(maxWidth: .infinity)
        } else {
          sections
        }
        Spacer(minLength: 0)
        WidgetFooter(updatedAt: board.updatedAt)
      }
    }
  }

  /// A row is a cell, `DialCell.widthRatio` of the dial across, plus the lines beneath: the name
  /// and, for each section, `captionLines` more.
  static func diameter(
    for counts: [Int], captionLines: [Int], maxPerRow: Int, sideBySide: Bool, in size: CGSize
  ) -> CGFloat {
    let rows = counts.map { BalancedRows.lengths(count: $0, maxPerRow: maxPerRow) }
    let widths = rows.compactMap(\.first)
    let widest = CGFloat(sideBySide ? widths.reduce(0, +) : widths.max() ?? 1)
    let rowCount = CGFloat(
      sideBySide ? rows.map(\.count).max() ?? 1 : rows.map(\.count).reduce(0, +))
    let sections = CGFloat(sideBySide ? 1 : counts.count)
    let textHeights = zip(rows, captionLines).map { CGFloat($0.count) * (14 + 12 * CGFloat($1)) }
    let fixed =
      sections * (captionHeight + spacing) + WidgetFooter.height
      + (rowCount - 1) * spacing
      + (sideBySide ? textHeights.max() ?? 0 : textHeights.reduce(0, +))
    let acrossLimit = size.width / widest / DialCell.widthRatio
    let downLimit = (size.height - fixed) / max(rowCount, 1) / 1.15
    return max(0, min(acrossLimit, downLimit))
  }
}

/// Every account in one row of compact dials, one provider's after another's with a hairline
/// between, for a widget too short for stacked sections.
private struct DialStrip: View {
  let board: Board
  let now: Date

  var body: some View {
    GeometryReader { geometry in
      let groups = providerGroups(board)
      let count = CGFloat(board.accounts.count)
      let diameter = max(
        0,
        min(
          geometry.size.width / max(count, 1) / DialCell.widthRatio,
          (geometry.size.height - 30 - WidgetFooter.height) / 1.1))
      VStack(spacing: 0) {
        HStack(spacing: 0) {
          ForEach(Array(groups.enumerated()), id: \.element.provider) { index, group in
            if index > 0 {
              Rectangle().fill(.separator).frame(width: 1, height: diameter * 0.8)
            }
            ForEach(group.statuses) { status in
              DialCell(
                status: status, name: board.displayName(of: status), now: now, diameter: diameter,
                compact: true
              )
              .frame(maxWidth: .infinity)
            }
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        WidgetFooter(updatedAt: board.updatedAt)
      }
    }
  }
}

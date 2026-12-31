import SwiftUI
import UsageCore
import WidgetKit

@main
struct HalfSpentWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "HalfSpent", provider: BoardTimeline()) { entry in
      BoardEntryView(entry: entry)
        .containerBackground(.background, for: .widget)
    }
    .configurationDisplayName(appName)
    .description("Usage limits of your Claude, Codex and Antigravity accounts.")
    .supportedFamilies([.systemMedium, .systemLarge, .systemExtraLarge])
  }
}

/// The app asks for a new timeline after every save, which WidgetKit grants within its daily
/// budget, and the widget's refresh button gets one outside it. Between them, the widget redraws
/// at `Board.redrawDates`.
///
/// The time left can't count down by itself: `Text(.dateRange(endingAt:), format:)` and
/// `Text(.currentDate, format: .timer(...))` both left the dials blank in the widget. So every
/// redraw is a timeline entry, and WidgetKit archives each entry's drawing and refuses an oversized
/// timeline. Six full dials take about 320 KB an entry: 76 entries, 23.8 MB, were refused, and 15,
/// 4.8 MB, were accepted. Apple doesn't document the limit.
struct BoardTimeline: TimelineProvider {
  func placeholder(in context: Context) -> BoardEntry {
    BoardEntry(date: .now, content: BoardEntry.loadContent())
  }

  func getSnapshot(in context: Context, completion: @escaping (BoardEntry) -> Void) {
    completion(BoardEntry(date: .now, content: BoardEntry.loadContent()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<BoardEntry>) -> Void) {
    let now = Date.now
    let content = BoardEntry.loadContent()
    guard case .board(let board) = content, !board.accounts.isEmpty else {
      completion(Timeline(entries: [BoardEntry(date: now, content: content)], policy: .never))
      return
    }
    completion(
      Timeline(
        entries: board.redrawDates(from: now).map { BoardEntry(date: $0, content: content) },
        policy: .atEnd))
  }
}

struct BoardEntry: TimelineEntry {
  let date: Date
  let content: BoardWidgetView.Content

  static func loadContent() -> BoardWidgetView.Content {
    do {
      guard let board = try BoardFile.load() else { return .notSavedYet }
      return .board(board)
    } catch {
      return .unreadable(error.localizedDescription)
    }
  }
}

/// `widgetFamily` can only be read inside a widget, so the family reaches the view as a value
/// that snapshots can set too.
struct BoardEntryView: View {
  let entry: BoardEntry
  @Environment(\.widgetFamily) private var family

  var body: some View {
    BoardWidgetView(content: entry.content, family: family, now: entry.date)
  }
}

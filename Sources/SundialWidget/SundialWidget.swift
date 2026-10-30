import SwiftUI
import UsageCore
import WidgetKit

@main
struct SundialWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "Sundial", provider: BoardTimeline()) { entry in
      BoardEntryView(entry: entry)
        .containerBackground(.background, for: .widget)
    }
    .configurationDisplayName(appName)
    .description("Usage limits of your Claude and Codex accounts.")
    .supportedFamilies([.systemMedium, .systemLarge, .systemExtraLarge])
  }
}

/// The app asks for a new timeline after every save, which WidgetKit grants within its daily
/// budget. Between saves, the widget redraws itself: every 5 minutes, so the time left counts
/// down, and at each reset, so that window shows "—". Five minutes is as close as Apple's
/// "Keeping a widget up to date" asks timeline entries to be.
///
/// WidgetKit archives every entry's drawing and refuses an oversized timeline, which leaves the
/// widget blank. Six full dials take about 320 KB an entry: 76 entries, 23.8 MB, were refused,
/// and 12 entries, 3.8 MB, were accepted. Apple doesn't document the limit.
struct BoardTimeline: TimelineProvider {
  private static let step: TimeInterval = 5 * 60
  /// After this, WidgetKit asks for the next timeline, which reads the latest board.
  private static let span: TimeInterval = 60 * 60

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
    let end = now.addingTimeInterval(Self.span)
    let dates = Set(stride(from: now, to: end, by: Self.step))
      .union(board.resetTimes(after: now).filter { $0 < end })
    completion(
      Timeline(
        entries: dates.sorted().map { BoardEntry(date: $0, content: content) }, policy: .atEnd))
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

import Foundation
import UsageCore

/// Sample data for the snapshots and the layout check.
enum PreviewBoard {
  /// 3 Claude and 2 Codex accounts, renamed: low usage with a per-model week, warning, critical, a
  /// sign-out that keeps an older reading, and a failed read that keeps an older reading.
  /// Codex reports one weekly window, as the CLI does for these plans. Every time is a whole
  /// number of minutes from `now`.
  static func sample(now: Date) throws -> Board {
    func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
    func ahead(_ minutes: Double) -> Date { now.addingTimeInterval(minutes * 60) }
    let day = 24.0 * 60
    func hours(_ hours: Double) -> TimeInterval { hours * 60 * 60 }
    let week = hours(7 * 24)
    func named(_ name: String, _ provider: Provider, _ folder: String) throws -> Account {
      var account = try Account(id: UUID(), provider: provider, folder: folder)
      account.name = name
      return account
    }

    return Board(accounts: [
      AccountStatus(
        account: try named("Work", .claude, "claude-1"),
        reading: Reading(
          email: "jordan@example.com",
          windows: [
            UsageWindow(
              title: "Session", usedPercent: 12, resetsAt: ahead(3 * 60 + 20), duration: hours(5)),
            UsageWindow(
              title: "Week", usedPercent: 31, resetsAt: ahead(4 * day + 6 * 60), duration: week),
            UsageWindow(
              title: "Current week (Fable)", model: "Fable", usedPercent: 8,
              resetsAt: ahead(4 * day + 6 * 60),
              duration: week),
          ],
          fetchedAt: ago(2)),
        failure: nil),
      AccountStatus(
        account: try named("Personal", .claude, "claude-2"),
        reading: Reading(
          email: "jordan.lee@example.com",
          windows: [
            UsageWindow(
              title: "Session", usedPercent: 76, resetsAt: ahead(47), duration: hours(5)),
            UsageWindow(
              title: "Week", usedPercent: 58, resetsAt: ahead(2 * day + 9 * 60), duration: week),
          ],
          fetchedAt: ago(2)),
        failure: nil),
      AccountStatus(
        account: try named("Side Gig", .claude, "claude-3"),
        reading: Reading(
          email: "jlee@example.com",
          windows: [
            UsageWindow(
              title: "Session", usedPercent: 20, resetsAt: ago(2 * day - 3 * 60),
              duration: hours(5)),
            UsageWindow(title: "Week", usedPercent: 44, resetsAt: ahead(5 * day), duration: week),
          ],
          fetchedAt: ago(2 * day)),
        failure: .notSignedIn),
      AccountStatus(
        account: try named("Work", .codex, "codex-1"),
        reading: Reading(
          email: "sam@example.com",
          windows: [
            UsageWindow(
              title: "Week", usedPercent: 94, resetsAt: ahead(day + 4 * 60), duration: week)
          ],
          fetchedAt: ago(2)),
        failure: nil),
      AccountStatus(
        account: try named("Personal", .codex, "codex-2"),
        reading: Reading(
          email: "sam.k@example.com",
          windows: [
            UsageWindow(
              title: "Week", usedPercent: 9, resetsAt: ahead(6 * day + 11 * 60), duration: week)
          ],
          fetchedAt: ago(3 * 60 + 10)),
        failure: .failed("codex -s read-only -a never app-server timed out after 30 s")),
    ])
  }

  /// The cases hardest to fit inside a dial, for the layout check: full and empty windows, the
  /// longest time-left texts, three subdials in one scope or two, windows that have reset or not
  /// started, and every state without usage.
  static func stress(now: Date) throws -> Board {
    let hour = 3600.0
    let week = 7 * 24 * hour
    func window(
      _ title: String, model: String? = nil, _ used: Double, resetsIn: TimeInterval?,
      _ length: TimeInterval
    ) -> UsageWindow {
      UsageWindow(
        title: title, model: model, usedPercent: used,
        resetsAt: resetsIn.map { now.addingTimeInterval($0) }, duration: length)
    }
    func status(
      _ folder: String, _ email: String?, _ windows: [UsageWindow], failure: ReadFailure?
    )
      throws -> AccountStatus
    {
      guard let provider = Provider(rawValue: String(folder.prefix { $0 != "-" })) else {
        throw SnapshotError(description: "\(folder) names no provider")
      }
      return AccountStatus(
        account: try Account(id: UUID(), provider: provider, folder: folder),
        reading: email.map {
          Reading(email: $0, windows: windows, fetchedAt: now.addingTimeInterval(-60))
        },
        failure: failure)
    }
    return Board(accounts: [
      try status(
        "claude-1", "full@example.com",
        [
          window("Session", 100, resetsIn: 4 * hour + 59 * 60, 5 * hour),
          window("Week", 100, resetsIn: 6 * 24 * hour + 23 * hour, week),
          window(
            "Current week (Fable)", model: "Fable", 100, resetsIn: 6 * 24 * hour + 23 * hour, week),
        ], failure: nil),
      try status(
        "claude-2", "three@example.com",
        [
          window("Session", 88, resetsIn: 23 * 60, 5 * hour),
          window("Week", 0, resetsIn: 23 * hour + 59 * 60, week),
          window("Current week (Fable)", model: "Fable", 55, resetsIn: 23 * hour + 59 * 60, week),
          window("Current week (Opus)", model: "Opus", 99, resetsIn: 23 * hour + 59 * 60, week),
        ], failure: nil),
      try status(
        "claude-3", "reset@example.com",
        [
          window("Session", 40, resetsIn: -60, 5 * hour),
          window("Week", 70, resetsIn: -60, week),
          window("Current week (Fable)", model: "Fable", 9, resetsIn: 3 * 24 * hour, week),
        ], failure: .failed("timed out")),
      try status("claude-4", nil, [], failure: .notSignedIn),
      try status(
        "claude-5", "idle@example.com",
        [
          window("Current session", 0, resetsIn: nil, 5 * hour),
          window("Week", 61, resetsIn: 17 * hour + 16 * 60, week),
          window("Current week (Fable)", model: "Fable", 0, resetsIn: 17 * hour + 16 * 60, week),
        ], failure: nil),
      try status(
        "codex-1", "full@example.com",
        [window("Week", 100, resetsIn: 6 * 24 * hour + 23 * hour, week)], failure: nil),
      try status("codex-2", nil, [], failure: .failed("codex timed out after 30 s")),
      try status("codex-3", nil, [], failure: nil),
      try status(
        "antigravity-1", "full@example.com",
        [
          window(
            "gemini-weekly", model: "Gemini Models", 100, resetsIn: 6 * 24 * hour + 23 * hour, week),
          window("gemini-5h", model: "Gemini Models", 100, resetsIn: 4 * hour + 59 * 60, 5 * hour),
          window(
            "3p-weekly", model: "Claude and GPT models", 100, resetsIn: 23 * hour + 59 * 60, week),
          window(
            "3p-5h", model: "Claude and GPT models", 100, resetsIn: 4 * hour + 59 * 60, 5 * hour),
        ], failure: nil),
      try status(
        "antigravity-2", "idle@example.com",
        [
          window(
            "gemini-weekly", model: "Gemini Models", 58, resetsIn: 3 * 24 * hour + 22 * hour, week),
          window("gemini-5h", model: "Gemini Models", 76, resetsIn: 47 * 60, 5 * hour),
          window("3p-weekly", model: "Claude and GPT models", 0, resetsIn: nil, week),
          window("3p-5h", model: "Claude and GPT models", 0, resetsIn: nil, 5 * hour),
        ], failure: nil),
    ])
  }

  /// The sample with a fourth Claude account, so its dials fall into two rows of two.
  static func crowded(now: Date) throws -> Board {
    var board = try sample(now: now)
    let week = 7 * 24 * 60 * 60.0
    board.accounts.insert(
      AccountStatus(
        account: try Account(id: UUID(), provider: .claude, folder: "claude-4"),
        reading: Reading(
          email: "morgan@example.com",
          windows: [
            UsageWindow(
              title: "Session", usedPercent: 41, resetsAt: now.addingTimeInterval(2 * 3600),
              duration: 5 * 3600),
            UsageWindow(
              title: "Week", usedPercent: 88, resetsAt: now.addingTimeInterval(36 * 3600),
              duration: week),
            UsageWindow(
              title: "Current week (Fable)", model: "Fable", usedPercent: 63,
              resetsAt: now.addingTimeInterval(36 * 3600),
              duration: week),
          ],
          fetchedAt: now.addingTimeInterval(-120)),
        failure: nil),
      at: 3)
    return board
  }
}

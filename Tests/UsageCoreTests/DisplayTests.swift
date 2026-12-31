import Foundation
import Testing
import UsageCore

struct DisplayTests {
  let now = Date(timeIntervalSince1970: 1_800_000_000)

  func account(_ folder: String) throws -> Account {
    let provider = try #require(Provider(rawValue: String(folder.prefix { $0 != "-" })))
    return try Account(id: UUID(), provider: provider, folder: folder)
  }

  func reading(_ email: String, _ windows: [UsageWindow], fetchedMinutesAgo: Double = 2)
    -> Reading
  {
    Reading(
      email: email, windows: windows,
      fetchedAt: now.addingTimeInterval(-fetchedMinutesAgo * 60))
  }

  func window(
    _ title: String, model: String? = nil, _ percent: Double, resetsInMinutes minutes: Double?,
    lengthInMinutes length: Double? = nil
  ) -> UsageWindow {
    UsageWindow(
      title: title, model: model, usedPercent: percent,
      resetsAt: minutes.map { now.addingTimeInterval($0 * 60) }, duration: length.map { $0 * 60 })
  }

  @Test func nameIsTheEmailLocalPartOnceReadAndProviderAndNumberBefore() throws {
    let read = AccountStatus(
      account: try account("claude-2"),
      reading: reading("jordan.lee@example.com", [window("Week", 1, resetsInMinutes: 60)]),
      failure: .notSignedIn)
    let unread = AccountStatus(account: try account("codex-2"), reading: nil, failure: nil)
    let board = Board(accounts: [read, unread])

    #expect(board.displayName(of: read) == "jordan.lee")
    #expect(board.displayName(of: unread) == "Codex 2")
  }

  @Test func emailsSharingALocalPartAddTheirDomainUntilOneIsRenamed() throws {
    let acme = AccountStatus(
      account: try account("claude-1"),
      reading: reading("jordan@acme.example", [window("Week", 30, resetsInMinutes: 60)]),
      failure: nil)
    let globex = AccountStatus(
      account: try account("claude-2"),
      reading: reading("jordan@globex.example", [window("Week", 21, resetsInMinutes: 60)]),
      failure: nil)

    let both = Board(accounts: [acme, globex])
    #expect(both.displayName(of: acme) == "jordan@acme")
    #expect(both.displayName(of: globex) == "jordan@globex")

    var renamed = globex
    renamed.account.name = "Side"
    let oneRenamed = Board(accounts: [acme, renamed])
    #expect(oneRenamed.displayName(of: renamed) == "Side")
    #expect(oneRenamed.displayName(of: acme) == "jordan")

    let codexGlobex = AccountStatus(
      account: try account("codex-1"),
      reading: reading("jordan@globex.example", [window("Week", 4, resetsInMinutes: 60)]),
      failure: nil)
    let acrossProviders = Board(accounts: [acme, codexGlobex])
    #expect(acrossProviders.displayName(of: acme) == "jordan")
    #expect(acrossProviders.displayName(of: codexGlobex) == "jordan")
  }

  @Test func aGivenNameIsKeptAcrossSavingAndAnAccountWithoutOneStillLoads() throws {
    var named = try account("claude-3")
    named.name = "Side project"
    let saved = try JSONDecoder().decode(
      Account.self, from: try JSONEncoder().encode(named))
    #expect(saved.name == "Side project")

    let unnamed = try JSONDecoder().decode(
      Account.self,
      from: Data(
        #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","provider":"codex","folder":"codex-1"}"#.utf8
      ))
    #expect(unnamed.name == nil)
    #expect(unnamed.folder == "codex-1")
  }

  @Test func eachFailureAndReadingCombinationHasOneDisplay() throws {
    let older = reading("sam@example.com", [window("Week", 9, resetsInMinutes: 60)])
    let timedOut = ReadFailure.failed("codex timed out after 30 s")
    let signedOut = ReadFailure.notSignedIn
    let cases: [(Reading?, ReadFailure?, AccountStatus.Display)] = [
      (nil, nil, .notReadYet),
      (older, signedOut, .notSignedIn),
      (nil, signedOut, .notSignedIn),
      (nil, timedOut, .unreadable(reason: "codex timed out after 30 s")),
      (older, timedOut, .usage(older, failure: "codex timed out after 30 s")),
      (older, nil, .usage(older, failure: nil)),
    ]

    for (reading, failure, display) in cases {
      let status = AccountStatus(
        account: try account("codex-1"), reading: reading, failure: failure)
      #expect(status.display == display)
    }
  }

  @Test func aWindowHasNoPercentFromItsResetOn() {
    #expect(window("Session", 40, resetsInMinutes: 1).usedPercent(at: now) == 40)
    #expect(window("Session", 40, resetsInMinutes: 0).usedPercent(at: now) == nil)
    #expect(window("Session", 40, resetsInMinutes: -5).usedPercent(at: now) == nil)
  }

  @Test func aWindowThatHasNotStartedKeepsItsPercentAndReadsIdle() {
    let idle = window("Current session", 0, resetsInMinutes: nil, lengthInMinutes: 300)

    #expect(idle.usedPercent(at: now) == 0)
    #expect(idle.timeLeft(at: now) == "idle")
  }

  @Test func theMenuBarFigureIsTheChosenDialsMainPercent() throws {
    let claude = AccountStatus(
      account: try account("claude-1"),
      reading: reading(
        "a@example.com",
        [
          window("Session", 95, resetsInMinutes: 30, lengthInMinutes: 300),
          window("Week", 30, resetsInMinutes: 600, lengthInMinutes: 10080),
        ]),
      failure: nil)
    let signedOut = AccountStatus(
      account: try account("claude-2"),
      reading: reading("b@example.com", [window("Week", 50, resetsInMinutes: 60)]),
      failure: .notSignedIn)
    let failedRead = AccountStatus(
      account: try account("codex-1"),
      reading: reading("c@example.com", [window("Week", 61, resetsInMinutes: 30)]),
      failure: .failed("timed out"))
    let weekReset = AccountStatus(
      account: try account("codex-2"),
      reading: reading("d@example.com", [window("Week", 12, resetsInMinutes: -1)]),
      failure: nil)
    let board = Board(accounts: [claude, signedOut, failedRead, weekReset])

    #expect(board.leadPercent(of: claude.id, at: now) == 30)
    #expect(board.leadPercent(of: signedOut.id, at: now) == nil)
    #expect(board.leadPercent(of: failedRead.id, at: now) == 61)
    #expect(board.leadPercent(of: weekReset.id, at: now) == nil)
    #expect(board.leadPercent(of: UUID(), at: now) == nil)
  }

  @Test func updatedIsTheOldestReadingWhoseLatestReadSucceeded() throws {
    let windows = [window("Week", 1, resetsInMinutes: 60)]
    let board = Board(accounts: [
      AccountStatus(
        account: try account("claude-1"),
        reading: reading("a@example.com", windows, fetchedMinutesAgo: 3), failure: nil),
      AccountStatus(
        account: try account("claude-2"),
        reading: reading("b@example.com", windows, fetchedMinutesAgo: 2), failure: nil),
      AccountStatus(
        account: try account("codex-1"),
        reading: reading("c@example.com", windows, fetchedMinutesAgo: 50),
        failure: .failed("timed out")),
      AccountStatus(account: try account("codex-2"), reading: nil, failure: nil),
    ])

    #expect(board.updatedAt == now.addingTimeInterval(-3 * 60))
    #expect(Board(accounts: []).updatedAt == nil)
  }

  @Test func resetTimesAreTheFutureResetsInOrderWithoutRepeats() throws {
    let board = Board(accounts: [
      AccountStatus(
        account: try account("claude-1"),
        reading: reading(
          "a@example.com",
          [
            window("Session", 1, resetsInMinutes: 90), window("Week", 1, resetsInMinutes: 600),
            window("Current week (Fable)", model: "Fable", 1, resetsInMinutes: 600),
          ]),
        failure: nil),
      AccountStatus(
        account: try account("codex-1"),
        reading: reading(
          "b@example.com",
          [
            window("5h", 1, resetsInMinutes: -10), window("Week", 1, resetsInMinutes: 30),
            window("Idle", 0, resetsInMinutes: nil),
          ]),
        failure: .failed("timed out")),
    ])

    #expect(
      board.resetTimes(after: now) == [30, 90, 600].map { now.addingTimeInterval($0 * 60) })
  }

  @Test func theAllModelsWeekLeadsTheDialAndTheOtherWindowsAreSubdials() throws {
    let claude = try ClaudeUsageParser.windows(
      fromUsageStream: """
        {"type":"assistant","usage_report":{"rate_limits":{"limits":[\
        {"kind":"session","group":"session","percent":3,"resets_at":"2027-01-15T10:40:00Z"},\
        {"kind":"weekly_all","group":"weekly","percent":31,"resets_at":"2027-01-18T08:00:00Z"},\
        {"kind":"weekly_scoped","group":"weekly","percent":8,"resets_at":"2027-01-18T08:00:00Z",\
        "scope":{"model":{"display_name":"Fable"}}}]}}}
        {"type":"result","is_error":false,"result":"Text for people"}
        """)
    let claudeLayout = try #require(reading("a@example.com", claude).dialLayout)

    #expect(claudeLayout.main.usedPercent == 31)
    #expect(claudeLayout.main.lengthCaption == "7 days")
    #expect(claudeLayout.subdials.map(\.label) == ["5h", "Fable"])
    #expect(claudeLayout.subdials.map(\.startsScope) == [false, false])
    #expect(claudeLayout.legend(unscoped: "Claude") == nil)

    let codexWeekOnly = try #require(
      reading("b@example.com", [window("Week", 3, resetsInMinutes: 60, lengthInMinutes: 10080)])
        .dialLayout)
    #expect(codexWeekOnly.main.usedPercent == 3)
    #expect(codexWeekOnly.subdials.isEmpty)

    let codexWithShortWindow = try #require(
      reading(
        "c@example.com",
        [
          window("5h", 94, resetsInMinutes: 30, lengthInMinutes: 300),
          window("Week", 61, resetsInMinutes: 60, lengthInMinutes: 10080),
        ]
      ).dialLayout)
    #expect(codexWithShortWindow.main.usedPercent == 61)
    #expect(codexWithShortWindow.subdials.map(\.label) == ["5h"])

    let codexWithModelLimit = try #require(
      reading(
        "c@example.com",
        [
          window("codex", 12, resetsInMinutes: 30, lengthInMinutes: 300),
          window("gpt-5.5", model: "GPT-5.5", 80, resetsInMinutes: 60, lengthInMinutes: 10080),
        ]
      ).dialLayout)
    #expect(codexWithModelLimit.main.usedPercent == 12)
    #expect(codexWithModelLimit.subdials.map(\.label) == ["GPT-5.5"])

    let noWeek = try #require(
      reading(
        "d@example.com",
        [
          window("5h", 10, resetsInMinutes: 30, lengthInMinutes: 300),
          window("2d", 20, resetsInMinutes: 60, lengthInMinutes: 2880),
        ]
      ).dialLayout)
    #expect(noWeek.main.title == "2d")
    #expect(reading("e@example.com", []).dialLayout == nil)
  }

  @Test func aScopeWithSeveralWindowsIsLabelledByLengthAndStartsAGroup() throws {
    let antigravity = reading(
      "a@example.com",
      try AntigravityUsageParser.windows(
        fromUsage: Fixture.text("antigravity-usage-signed-in.json")))
    let layout = try #require(antigravity.dialLayout)

    #expect(layout.main.title == "gemini-weekly")
    #expect(layout.subdials.map(\.window.title) == ["gemini-5h", "3p-weekly", "3p-5h"])
    #expect(layout.subdials.map(\.label) == ["5h", "7d", "5h"])
    #expect(layout.subdials.map(\.startsScope) == [false, true, false])
    #expect(
      layout.legend(unscoped: "Antigravity") == ["Gemini Models", "| Claude and GPT models"])
    #expect(antigravity.shortLabel(of: layout.main) == "7d")
  }

  @Test func eachScopeIsGroupedOrNamedByHowManyWindowsItHas() throws {
    let layout = try #require(
      reading(
        "a@example.com",
        [
          window("codex", 12, resetsInMinutes: 30, lengthInMinutes: 300),
          window("codex", 3, resetsInMinutes: 60, lengthInMinutes: 10080),
          window("gpt-5.5", model: "GPT-5.5", 40, resetsInMinutes: 30, lengthInMinutes: 300),
          window("gpt-5.5", model: "GPT-5.5", 80, resetsInMinutes: 60, lengthInMinutes: 10080),
          window("mini", model: "Mini", 5, resetsInMinutes: 60, lengthInMinutes: 10080),
        ]
      ).dialLayout)

    #expect(layout.main.usedPercent == 3)
    #expect(layout.subdials.map(\.label) == ["5h", "5h", "7d", "Mini"])
    #expect(layout.subdials.map(\.startsScope) == [false, true, false, false])
    #expect(layout.legend(unscoped: "Codex") == ["Codex", "| GPT-5.5"])
  }

  @Test func aMainWindowIsLabelledByItsLengthEvenWhenItIsAloneInItsScope() throws {
    let scoped = reading(
      "a@example.com",
      [
        window("gpt-5.5", model: "GPT-5.5", 80, resetsInMinutes: 60, lengthInMinutes: 10080),
        window("mini", model: "Mini", 5, resetsInMinutes: 30, lengthInMinutes: 300),
      ])
    let layout = try #require(scoped.dialLayout)

    #expect(scoped.shortLabel(of: layout.main) == "7d")
    #expect(layout.subdials.map(\.label) == ["Mini"])
  }

  @Test func aCompactDialLeadsWithTheLiveWindowNearestItsLimitOrElseTheMainOne() {
    let session = window("Session", 76, resetsInMinutes: 47, lengthInMinutes: 300)
    let week = window("Week", 58, resetsInMinutes: 3000, lengthInMinutes: 10080)
    let resetWeek = window("Week", 30, resetsInMinutes: -1, lengthInMinutes: 10080)
    let resetFable = window(
      "Current week (Fable)", model: "Fable", 99, resetsInMinutes: -1, lengthInMinutes: 10080)

    #expect(reading("a@example.com", [week, session, resetFable]).compactLead(at: now) == session)
    #expect(reading("b@example.com", [resetFable, resetWeek]).compactLead(at: now) == resetWeek)
    #expect(reading("c@example.com", []).compactLead(at: now) == nil)
  }

  @Test func theNextRefreshComesAtTheIntervalOrAtAnEarlierReset() throws {
    let resetting = Board(accounts: [
      AccountStatus(
        account: try account("claude-1"),
        reading: reading(
          "a@example.com",
          [window("Session", 1, resetsInMinutes: -5), window("Week", 1, resetsInMinutes: 3)]),
        failure: nil)
    ])

    #expect(resetting.nextRefresh(after: now, every: 300) == now.addingTimeInterval(180))
    #expect(resetting.nextRefresh(after: now, every: 60) == now.addingTimeInterval(60))
    #expect(Board(accounts: []).nextRefresh(after: now, every: 300) == now.addingTimeInterval(300))
  }

  @Test func aWidgetRedrawsOnItsScheduleAndAtEachResetInThatSpan() throws {
    let resetting = Board(accounts: [
      AccountStatus(
        account: try account("claude-1"),
        reading: reading(
          "a@example.com",
          [
            window("Session", 1, resetsInMinutes: 47),
            window("Week", 1, resetsInMinutes: 360),
          ]),
        failure: nil)
    ])
    let schedule: [Double] = [0, 10, 20, 30, 40, 50, 60, 120, 180, 240, 300]

    #expect(
      Board(accounts: []).redrawDates(from: now) == schedule.map { now.addingTimeInterval($0 * 60) }
    )
    #expect(
      resetting.redrawDates(from: now)
        == (schedule + [47]).sorted().map { now.addingTimeInterval($0 * 60) })
  }

  @Test(arguments: [
    (300.0, "5 hours", "5h"), (10080, "7 days", "7d"), (1440, "1 day", "1d"), (60, "1 hour", "1h"),
    (20, "20 minutes", "20m"),
  ])
  func aWindowIsCaptionedByItsLength(minutes: Double, caption: String, label: String) {
    let window = window("Week", 1, resetsInMinutes: 10, lengthInMinutes: minutes)
    #expect(window.lengthCaption == caption)
    #expect(reading("a@example.com", [window]).shortLabel(of: window) == label)
  }

  @Test func aWindowWithoutALengthIsCaptionedByItsTitle() {
    let window = window("Weird", 1, resetsInMinutes: 10)
    #expect(window.lengthCaption == "Weird")
    #expect(reading("a@example.com", [window]).shortLabel(of: window) == "Weird")
  }

  @Test(arguments: [
    (0.5, "1m"), (47, "47m"), (60, "1h"), (200, "3h 20m"), (1440, "1d"), (3420, "2d 9h"),
    (3450, "2d 9h"),
  ])
  func timeLeftReadsInTheLargestTwoUnits(minutes: Double, text: String) {
    #expect(window("Session", 1, resetsInMinutes: minutes).timeLeft(at: now) == text)
  }

  @Test func timeLeftReadsResetOnceTheWindowHasReset() {
    #expect(window("Session", 1, resetsInMinutes: 0).timeLeft(at: now) == "reset")
    #expect(window("Session", 1, resetsInMinutes: -1).timeLeft(at: now) == "reset")
  }

  @Test(arguments: [
    (0, [Int]()), (1, [1]), (2, [2]), (3, [3]), (4, [2, 2]), (5, [3, 2]), (6, [3, 3]),
    (7, [3, 2, 2]),
  ])
  func dialsFillBalancedRowsOfAtMostThree(count: Int, rows: [Int]) {
    #expect(BalancedRows.lengths(count: count, maxPerRow: 3) == rows)
  }

  @Test(arguments: [
    ("en_US", "2026-10-21T18:40:00-04:00", "6:40\u{202F}PM"),
    ("en_US", "2026-10-21T18:00:00-04:00", "6\u{202F}PM"),
    ("en_US", "2026-10-23T03:00:00-04:00", "Fri 3\u{202F}AM"),
    ("en_US", "2026-10-23T03:30:00-04:00", "Fri 3:30\u{202F}AM"),
    ("en_US", "2026-10-23T02:59:59.740712-04:00", "Fri 3\u{202F}AM"),
    ("en_US", "2026-10-23T03:00:00.326726-04:00", "Fri 3\u{202F}AM"),
    ("en_GB", "2026-10-23T03:00:00-04:00", "Fri 03:00"),
  ])
  func resetTimeIsTheClockTimeTodayAndWeekdayAndTimeOnAnotherDay(
    locale: String, date: String, text: String
  ) throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let now = try Date("2026-10-21T09:15:00-04:00", strategy: .iso8601)

    #expect(
      ShortTime.text(
        try Date(date, strategy: .iso8601), now: now, calendar: calendar,
        locale: Locale(identifier: locale)) == text)
  }
}

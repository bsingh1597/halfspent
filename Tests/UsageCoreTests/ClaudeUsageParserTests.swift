import Foundation
import Testing

@testable import UsageCore

struct ClaudeUsageParserTests {
  let capturedAt: Date

  init() throws {
    capturedAt = try utc("2026-10-21T20:00:00Z")
  }

  @Test func maxFixtureYieldsSessionWeekAndModelWindowsInNewYorkTime() throws {
    let windows = try ClaudeUsageParser.windows(
      from: Fixture.text("claude-usage-max.txt"), now: capturedAt)

    #expect(
      windows == [
        UsageWindow(
          title: "Current session", usedPercent: 3, resetsAt: try utc("2026-10-21T22:40:00Z"),
          duration: 5 * 60 * 60),
        UsageWindow(
          title: "Current week (all models)", usedPercent: 19,
          resetsAt: try utc("2026-10-23T07:00:00Z"), duration: 7 * 24 * 60 * 60),
        UsageWindow(
          title: "Current week (Fable)", model: "Fable", usedPercent: 4,
          resetsAt: try utc("2026-10-23T07:00:00Z"), duration: 7 * 24 * 60 * 60),
      ])
  }

  @Test func aSessionThatHasNotStartedHasNoResetTime() throws {
    let windows = try ClaudeUsageParser.windows(
      from: """
        Current session: 0% used
        Current week (all models): 61% used · resets Oct 30 at 3am (America/New_York)
        """, now: capturedAt)

    #expect(windows.map(\.title) == ["Current session", "Current week (all models)"])
    #expect(windows.map(\.usedPercent) == [0, 61])
    #expect(windows.map(\.resetsAt) == [nil, try utc("2026-10-30T07:00:00Z")])
    let hours: [TimeInterval] = [5, 7 * 24]
    #expect(windows.map(\.duration) == hours.map { $0 * 60 * 60 })
  }

  @Test func signedOutOutputFailsQuotingTheOutput() throws {
    let output = try Fixture.text("claude-usage-signed-out.txt")

    let failure = #expect(throws: ReadFailure.self) {
      try ClaudeUsageParser.windows(from: output, now: capturedAt)
    }

    let message = try #require(failedMessage(failure))
    #expect(message.contains("Total cost:"))
  }

  /// A readable line sits beside each, so dropping the bad line would still yield a window.
  @Test(arguments: [
    "Current session: 3% used · resets tomorrow at noon (America/New_York)",
    "Current session: 3% used · resets Oct 21 at 6:40 (America/New_York)",
    "Current session: 3% used · resets Oct 21 at 13pm (America/New_York)",
    "Current session: 3% used · resets Oct 21 at 6:40pm (Mars/Olympus_Mons)",
    "Current session: 3% used · resets in 2h",
    "Current session: <1% used · resets Oct 21 at 6:40pm (America/New_York)",
    "Current week (all models): 19% used",
  ])
  func usedLineThatDoesNotParseFailsNamingIt(line: String) {
    let readable = "Current week (Fable): 4% used · resets Oct 23 at 3am (America/New_York)"

    let failure = #expect(throws: ReadFailure.self) {
      try ClaudeUsageParser.windows(from: "Header\n\n\(readable)\n\(line)\n", now: capturedAt)
    }

    #expect(failedMessage(failure)?.contains(line) == true)
  }

  @Test func resetInJanuaryReadInDecemberRollsIntoNextYear() throws {
    let lastWeekOfYear = try utc("2026-12-30T15:00:00Z")

    let windows = try ClaudeUsageParser.windows(
      from: "Current week (all models): 50% used · resets Jan 2 at 3am (America/New_York)",
      now: lastWeekOfYear)

    #expect(windows.map(\.resetsAt) == [try utc("2027-01-02T08:00:00Z")])
  }

  @Test func midnightNoonAndFractionalPercentsParse() throws {
    let windows = try ClaudeUsageParser.windows(
      from: """
        Current session: 12.5% used · resets Oct 22 at 12am (America/New_York)
        Current week (all models): 0% used · resets Oct 22 at 12:15pm (Europe/London)
        """,
      now: capturedAt)

    #expect(windows.map(\.usedPercent) == [12.5, 0])
    #expect(
      windows.map(\.resetsAt) == [try utc("2026-10-22T04:00:00Z"), try utc("2026-10-22T11:15:00Z")]
    )
  }

  @Test(
    arguments: [
      ("Current session", nil, 5 * 60 * 60),
      ("Current week (all models)", nil, 7 * 24 * 60 * 60),
      ("Current week (Sonnet)", "Sonnet", 7 * 24 * 60 * 60),
      ("Extra usage", nil, nil),
    ] as [(String, String?, TimeInterval?)])
  func labelsGiveTheirModelAndDocumentedLength(
    label: String, model: String?, duration: TimeInterval?
  ) throws {
    let windows = try ClaudeUsageParser.windows(
      from: "\(label): 1% used · resets Oct 22 at 3am (America/New_York)", now: capturedAt)

    #expect(windows.map(\.title) == [label])
    #expect(windows.map(\.model) == [model])
    #expect(windows.map(\.duration) == [duration])
  }

  @Test func signedOutAuthStatusIsNotSignedIn() {
    let output = """
      {
        "loggedIn": false,
        "authMethod": "none",
        "apiProvider": "firstParty"
      }
      """

    #expect(throws: ReadFailure.notSignedIn) {
      try ClaudeUsageParser.email(fromAuthStatus: output)
    }
  }

  @Test func signedInAuthStatusGivesTheEmail() throws {
    let output =
      #"{"loggedIn":true,"authMethod":"claude.ai","email":"a@example.com","subscriptionType":"max"}"#

    #expect(try ClaudeUsageParser.email(fromAuthStatus: output) == "a@example.com")
  }

  @Test func authStatusThatIsNotJSONFailsQuotingIt() {
    let failure = #expect(throws: ReadFailure.self) {
      try ClaudeUsageParser.email(fromAuthStatus: "zsh: command not found: claude")
    }

    #expect(failedMessage(failure)?.contains("zsh: command not found: claude") == true)
  }

  @Test func usageOutputGivesItsResultText() throws {
    let output =
      #"{"type":"result","subtype":"success","is_error":false,"result":"Total cost: $0"}"#

    #expect(try ClaudeUsageParser.result(fromUsageOutput: output) == "Total cost: $0")
  }

  @Test func usageOutputMarkedAsErrorFails() {
    let output = #"{"type":"result","is_error":true,"result":"Not logged in"}"#

    let failure = #expect(throws: ReadFailure.self) {
      try ClaudeUsageParser.result(fromUsageOutput: output)
    }

    #expect(failedMessage(failure)?.contains("Not logged in") == true)
  }
}

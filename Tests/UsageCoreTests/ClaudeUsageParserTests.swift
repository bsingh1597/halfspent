import Foundation
import Testing

@testable import UsageCore

struct ClaudeUsageParserTests {
  let week: TimeInterval = 7 * 24 * 60 * 60

  /// A `/usage` stream whose report holds `limits`, a JSON array, after a plugin hook line whose
  /// output holds U+2028 and U+0085, which JSON leaves unescaped.
  func stream(limits: String) -> String {
    """
    {"type":"system","subtype":"hook_response","output":"tip\u{2028}next\u{0085}line"}
    {"type":"system","subtype":"init"}
    {"type":"assistant","usage_report":{"session":{},"rate_limits":{"limits":\(limits)}}}
    {"type":"result","subtype":"success","is_error":false,"result":"Text for people"}
    """
  }

  @Test func signedInStreamGivesEachLimitInTheServersOrder() throws {
    let windows = try ClaudeUsageParser.windows(
      fromUsageStream: Fixture.text("claude-usage-signed-in.jsonl"))

    #expect(windows.map(\.title) == ["weekly_all", "weekly_scoped"])
    #expect(windows.map(\.model) == [nil, "Fable"])
    #expect(windows.map(\.usedPercent) == [55, 0])
    #expect(windows.map(\.duration) == [week, week])
    let reset = try utc("2026-12-17T13:00:00Z")
    let millisecondsPastReset = try windows.map {
      (try #require($0.resetsAt).timeIntervalSince(reset) * 1000).rounded()
    }
    #expect(millisecondsPastReset == [327, 0])
  }

  @Test func rowsOfKindsNotSeenYetAreReadByTheirGroup() throws {
    let windows = try ClaudeUsageParser.windows(
      fromUsageStream: stream(
        limits: """
          [{"kind":"session","group":"session","percent":12.5,"resets_at":"2026-12-14T20:00:00Z",\
          "severity":"warning","is_active":true},\
          {"kind":"monthly_scoped","group":"monthly","percent":40,\
          "resets_at":"2027-01-01T00:00:00Z","severity":"normal","is_active":false,\
          "scope":{"surface":{"display_name":"Claude Code"}}}]
          """))

    #expect(
      windows == [
        UsageWindow(
          title: "session", usedPercent: 12.5, resetsAt: try utc("2026-12-14T20:00:00Z"),
          duration: 5 * 60 * 60),
        UsageWindow(
          title: "monthly_scoped", model: "Claude Code", usedPercent: 40,
          resetsAt: try utc("2027-01-01T00:00:00Z"), duration: nil),
      ])
  }

  @Test func aSessionThatHasNotStartedHasNoResetTime() throws {
    let windows = try ClaudeUsageParser.windows(
      fromUsageStream: stream(
        limits: #"[{"kind":"session","group":"session","percent":0,"resets_at":null,"scope":null}]"#
      ))

    #expect(windows.map(\.resetsAt) == [nil])
    #expect(windows.map(\.duration) == [5 * 60 * 60])
  }

  @Test(
    arguments: [
      (
        #"[{"kind":"session","group":"session","percent":3,"resets_at":null,"scope":null}]"#,
        "session at 3.0% with no reset time"
      ),
      (
        #"[{"kind":"session","group":"session","percent":0,"scope":null}]"#,
        "missing resets_at"
      ),
      (
        #"[{"kind":"weekly_scoped","group":"weekly","percent":3,"resets_at":"2026-12-17T13:00:00Z","scope":{"model":null,"surface":null}}]"#,
        "weekly_scoped limit scoped to neither one model nor one surface"
      ),
      (
        #"[{"kind":"weekly_scoped","group":"weekly","percent":3,"resets_at":"2026-12-17T13:00:00Z","scope":{"model":{"display_name":"Fable"},"surface":{"display_name":"Claude Code"}}}]"#,
        "weekly_scoped limit scoped to neither one model nor one surface"
      ),
      (
        #"[{"kind":"weekly_all","group":"weekly","percent":3,"resets_at":"Dec 17 at 8am","scope":null}]"#,
        "ISO8601"
      ),
      (
        #"[{"kind":"weekly_all","group":"weekly","percent":"3%","resets_at":"2026-12-17T13:00:00Z","scope":null}]"#,
        "wrong type at usage_report.rate_limits.limits.Index 0.percent"
      ),
      ("null", "sent no limit rows"),
      ("[]", "reported no limits"),
    ])
  func limitsThatCannotBeShownFailTheReadSayingWhy(limits: String, reason: String) {
    let failure = #expect(throws: ReadFailure.self) {
      try ClaudeUsageParser.windows(fromUsageStream: stream(limits: limits))
    }

    #expect(failedMessage(failure)?.contains(reason) == true)
  }

  @Test func signedOutStreamHasNoReportAndFails() throws {
    let failure = #expect(throws: ReadFailure.self) {
      try ClaudeUsageParser.windows(
        fromUsageStream: Fixture.text("claude-usage-signed-out.jsonl"))
    }

    #expect(failedMessage(failure)?.contains("no usage report") == true)
  }

  @Test func reportWithoutRateLimitsFails() {
    let output = """
      {"type":"assistant","usage_report":{"session":{},"rate_limits":null}}
      {"type":"result","subtype":"success","is_error":false,"result":"Text for people"}
      """

    let failure = #expect(throws: ReadFailure.self) {
      try ClaudeUsageParser.windows(fromUsageStream: output)
    }

    #expect(failedMessage(failure)?.contains("sent no limit rows") == true)
  }

  @Test(arguments: [
    (
      #"{"type":"result","subtype":"success","is_error":true,"result":"Not logged in"}"#,
      "Not logged in"
    ),
    (
      #"{"type":"result","subtype":"error_during_execution","is_error":true,"errors":["config_file_invalid","~/.claude.json is not valid JSON"]}"#,
      "config_file_invalid; ~/.claude.json is not valid JSON"
    ),
  ])
  func errorResultFailsQuotingItsReason(result: String, reason: String) {
    let output = """
      {"type":"system","subtype":"init"}
      \(result)
      """

    let failure = #expect(throws: ReadFailure.self) {
      try ClaudeUsageParser.windows(fromUsageStream: output)
    }

    #expect(failedMessage(failure)?.contains(reason) == true)
  }

  @Test func lineThatIsNotJSONFailsQuotingAShortExcerptOfIt() throws {
    let line = "error: unknown option '--verbose' " + String(repeating: "x", count: 20_000)

    let failure = #expect(throws: ReadFailure.self) {
      try ClaudeUsageParser.windows(fromUsageStream: line)
    }

    let message = try #require(failedMessage(failure))
    #expect(message.contains("unknown option"))
    #expect(message.count < 500)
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
}

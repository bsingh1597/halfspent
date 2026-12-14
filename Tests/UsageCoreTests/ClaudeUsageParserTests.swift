import Foundation
import Testing

@testable import UsageCore

struct ClaudeUsageParserTests {
  let week: TimeInterval = 7 * 24 * 60 * 60

  /// A `/usage` stream whose report holds `limits`, a JSON array.
  func stream(limits: String) -> String {
    """
    {"type":"system","subtype":"init"}
    {"type":"assistant","usage_report":{"rate_limits":{"limits":\(limits)}}}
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
          "scope":null,"severity":"warning","headline":true},\
          {"kind":"monthly_scoped","group":"monthly","percent":40,\
          "resets_at":"2027-01-01T00:00:00Z",\
          "scope":{"model":null,"surface":{"display_name":"Claude Code"}}}]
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
        limits: #"[{"kind":"session","group":"session","percent":0,"resets_at":null}]"#))

    #expect(windows.map(\.resetsAt) == [nil])
    #expect(windows.map(\.duration) == [5 * 60 * 60])
  }

  @Test(
    arguments: [
      (
        #"[{"kind":"session","group":"session","percent":3,"resets_at":null}]"#,
        "session at 3.0% with no reset time"
      ),
      (
        #"[{"kind":"weekly_scoped","group":"weekly","percent":3,"resets_at":"2026-12-17T13:00:00Z","scope":{"model":null,"surface":null}}]"#,
        "weekly_scoped limit scoped to nothing"
      ),
      (
        #"[{"kind":"weekly_all","group":"weekly","percent":3,"resets_at":"Dec 17 at 8am"}]"#,
        "ISO8601"
      ),
      (
        #"[{"kind":"weekly_all","group":"weekly","percent":"3%","resets_at":"2026-12-17T13:00:00Z"}]"#,
        "percent"
      ),
      ("[]", "reported no limits"),
    ])
  func limitsThatCannotBeShownFailTheReadSayingWhy(limits: String, reason: String) {
    let failure = #expect(throws: ReadFailure.self) {
      try ClaudeUsageParser.windows(fromUsageStream: stream(limits: limits))
    }

    #expect(failedMessage(failure)?.contains(reason) == true)
  }

  @Test func signedOutStreamHasNoReportAndFailsQuotingWhatTheCLIPrinted() throws {
    let output = try Fixture.text("claude-usage-signed-out.jsonl")

    let failure = #expect(throws: ReadFailure.self) {
      try ClaudeUsageParser.windows(fromUsageStream: output)
    }

    let message = try #require(failedMessage(failure))
    #expect(message.contains("no usage report"))
    #expect(message.contains("Estimated cost:"))
  }

  @Test func reportWithoutRateLimitsFails() {
    let output = """
      {"type":"assistant","usage_report":{"session":{},"rate_limits":null}}
      {"type":"result","is_error":false,"result":"Text for people"}
      """

    let failure = #expect(throws: ReadFailure.self) {
      try ClaudeUsageParser.windows(fromUsageStream: output)
    }

    #expect(failedMessage(failure)?.contains("no rate limits") == true)
  }

  @Test func resultMarkedAsErrorFailsQuotingIt() {
    let output = """
      {"type":"system","subtype":"init"}
      {"type":"result","is_error":true,"result":"Not logged in"}
      """

    let failure = #expect(throws: ReadFailure.self) {
      try ClaudeUsageParser.windows(fromUsageStream: output)
    }

    #expect(failedMessage(failure)?.contains("Not logged in") == true)
  }

  @Test func streamThatIsNotJSONFailsQuotingIt() {
    let failure = #expect(throws: ReadFailure.self) {
      try ClaudeUsageParser.windows(fromUsageStream: "error: unknown option '--verbose'")
    }

    #expect(failedMessage(failure)?.contains("unknown option") == true)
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

import Foundation
import Testing

@testable import UsageCore

struct CodexAppServerParserTests {
  let now = Date(timeIntervalSince1970: 1_792_611_950)

  @Test func signedInFixtureYieldsEmailAndWeekWindow() throws {
    let reading = try CodexAppServerParser.reading(
      from: Fixture.lines("codex-app-server-signed-in.jsonl"), now: now)

    #expect(
      reading
        == Reading(
          email: "someone@example.com",
          windows: [
            UsageWindow(
              title: "codex", usedPercent: 3, resetsAt: Date(timeIntervalSince1970: 1_793_082_923),
              duration: 7 * 24 * 60 * 60)
          ],
          fetchedAt: now))
  }

  @Test func signedOutFixtureIsNotSignedIn() throws {
    let lines = try Fixture.lines("codex-app-server-signed-out.jsonl")

    #expect(throws: ReadFailure.notSignedIn) {
      try CodexAppServerParser.reading(from: lines, now: now)
    }
  }

  @Test func responsesAreCompleteOnlyOnceBothRepliesArrive() throws {
    let lines = try Fixture.lines("codex-app-server-signed-in.jsonl")

    #expect(CodexAppServerParser.hasAllResponses(lines))
    #expect(!CodexAppServerParser.hasAllResponses(Array(lines.prefix(3))))
    #expect(!CodexAppServerParser.hasAllResponses([lines[0], lines[3]]))
  }

  @Test func serverRequestReusingOurAccountIDDoesNotReplaceTheReply() throws {
    let lines =
      try Fixture.lines("codex-app-server-signed-in.jsonl")
      + [#"{"id":2,"method":"item/commandExecution/requestApproval","params":{}}"#]

    let reading = try CodexAppServerParser.reading(from: lines, now: now)

    #expect(reading.email == "someone@example.com")
  }

  @Test func serverRequestReusingOurRateLimitsIDIsNotAReply() throws {
    let lines = try Fixture.lines("codex-app-server-signed-in.jsonl").filter {
      !$0.hasPrefix(#"{"id":3"#)
    }
    let withRequest =
      lines + [#"{"id":3,"method":"item/commandExecution/requestApproval","params":{}}"#]

    #expect(!CodexAppServerParser.hasAllResponses(withRequest))
    let failure = #expect(throws: ReadFailure.self) {
      try CodexAppServerParser.reading(from: withRequest, now: now)
    }
    #expect(failedMessage(failure) == "codex app-server sent no reply to account/rateLimits/read")
  }

  @Test func missingRateLimitReplyFailsNamingTheMethod() throws {
    let lines = try Fixture.lines("codex-app-server-signed-in.jsonl").filter {
      !$0.hasPrefix(#"{"id":3"#)
    }

    let failure = #expect(throws: ReadFailure.self) {
      try CodexAppServerParser.reading(from: lines, now: now)
    }

    #expect(failedMessage(failure)?.contains("account/rateLimits/read") == true)
  }

  @Test func lineThatIsNotJSONFailsQuotingIt() throws {
    let lines = try Fixture.lines("codex-app-server-signed-in.jsonl") + ["Error: node not found"]

    let failure = #expect(throws: ReadFailure.self) {
      try CodexAppServerParser.reading(from: lines, now: now)
    }

    #expect(failedMessage(failure)?.contains("Error: node not found") == true)
  }

  @Test func aNamedLimitKeepsItsModelAndEachWindowItsLength() throws {
    let limits = """
      {"id":3,"result":{"rateLimitsByLimitId":{\
      "codex":{"limitName":null,\
      "primary":{"usedPercent":12,"windowDurationMins":300,"resetsAt":1793000000},\
      "secondary":{"usedPercent":3,"windowDurationMins":10080,"resetsAt":1793082923}},\
      "gpt-5.5":{"limitName":"GPT-5.5",\
      "primary":{"usedPercent":40,"windowDurationMins":20,"resetsAt":1793000600},"secondary":null}}}}
      """
    let lines =
      try Fixture.lines("codex-app-server-signed-in.jsonl").filter { !$0.hasPrefix(#"{"id":3"#) }
      + [limits]

    let windows = try CodexAppServerParser.reading(from: lines, now: now).windows

    #expect(windows.map(\.title) == ["codex", "codex", "gpt-5.5"])
    #expect(windows.map(\.model) == [nil, nil, "GPT-5.5"])
    let minutes: [TimeInterval] = [300, 10080, 20]
    #expect(windows.map(\.duration) == minutes.map { $0 * 60 })
  }
}

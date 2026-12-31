import Foundation
import Testing

@testable import UsageCore

struct AntigravityUsageParserTests {
  /// A report with one group, "Gemini Models", holding one bucket.
  func usage(status: String = "SUCCESS", bucket: String) -> String {
    #"{"status":"\#(status)","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","#
      + #""buckets":[\#(bucket)]}]}}}"#
  }

  @Test func signedInFixtureYieldsBothWindowsOfBothGroups() throws {
    let windows = try AntigravityUsageParser.windows(
      fromUsage: Fixture.text("antigravity-usage-signed-in.json"))

    let (week, fiveHours): (TimeInterval, TimeInterval) = (7 * 24 * 60 * 60, 5 * 60 * 60)
    #expect(
      windows == [
        UsageWindow(
          title: "gemini-weekly", model: "Gemini Models", usedPercent: (1 - 0.8961778) * 100,
          resetsAt: try utc("2027-01-04T16:46:19Z"), duration: week),
        UsageWindow(
          title: "gemini-5h", model: "Gemini Models", usedPercent: (1 - 0.99099106) * 100,
          resetsAt: try utc("2026-12-31T21:18:06Z"), duration: fiveHours),
        UsageWindow(
          title: "3p-weekly", model: "Claude and GPT models", usedPercent: 0, resetsAt: nil,
          duration: week),
        UsageWindow(
          title: "3p-5h", model: "Claude and GPT models", usedPercent: 0, resetsAt: nil,
          duration: fiveHours),
      ])
  }

  @Test func signedInStatusYieldsTheEmail() throws {
    let output = CLIOutput(
      status: 0, stdout: "Signed in as someone@example.com (Google OAuth).\n", stderr: "")

    #expect(try AntigravityUsageParser.email(fromLoginStatus: output) == "someone@example.com")
  }

  @Test func statusExitingOneIsNotSignedIn() {
    let output = CLIOutput(
      status: 1, stdout: "", stderr: "Error: not signed in; run 'agy login' to sign in\n")

    #expect(throws: ReadFailure.notSignedIn) {
      try AntigravityUsageParser.email(fromLoginStatus: output)
    }
  }

  @Test(arguments: [
    CLIOutput(status: 0, stdout: "Welcome back!\n", stderr: ""),
    CLIOutput(status: 2, stdout: "", stderr: "flags provided but not defined: -status\n"),
  ])
  func anyOtherStatusOutputFailsQuotingIt(output: CLIOutput) {
    let failure = #expect(throws: ReadFailure.self) {
      try AntigravityUsageParser.email(fromLoginStatus: output)
    }

    #expect(failedMessage(failure)?.contains(excerpt(output.stdout + output.stderr)) == true)
  }

  @Test func aStatusOtherThanSuccessFailsNamingIt() {
    let output = usage(
      status: "ERROR", bucket: #"{"id":"gemini-5h","window":"5h","remaining_fraction":1}"#)

    let failure = #expect(throws: ReadFailure.self) {
      try AntigravityUsageParser.windows(fromUsage: output)
    }

    #expect(failedMessage(failure)?.contains("reported status ERROR") == true)
  }

  @Test(arguments: [
    #"{"status":"SUCCESS","command":{"data":{"groups":[]}}}"#,
    #"{"status":"SUCCESS","command":{"data":{"groups":[{"name":"Gemini Models","buckets":[]}]}}}"#,
  ])
  func aReportWithoutLimitsFails(output: String) {
    #expect(throws: ReadFailure.failed("agy usage --json reported no limits")) {
      try AntigravityUsageParser.windows(fromUsage: output)
    }
  }

  @Test func anUnknownWindowHasNoLength() throws {
    let windows = try AntigravityUsageParser.windows(
      fromUsage: usage(bucket: #"{"id":"gemini-1mo","window":"monthly","remaining_fraction":1}"#))

    #expect(windows.map(\.title) == ["gemini-1mo"])
    #expect(windows.map(\.duration) == [nil])
  }

  @Test func aPartlyUsedBucketWithoutAResetTimeFailsNamingIt() {
    let output = usage(bucket: #"{"id":"gemini-5h","window":"5h","remaining_fraction":0.5}"#)

    #expect(
      throws: ReadFailure.failed(
        "agy usage --json reports gemini-5h at 50.0% with no reset time")
    ) {
      try AntigravityUsageParser.windows(fromUsage: output)
    }
  }

  @Test func aBucketWhoseQuotaIsUnknownFailsRatherThanReadingAsSpentOrFree() {
    let failure = #expect(throws: ReadFailure.self) {
      try AntigravityUsageParser.windows(
        fromUsage: usage(bucket: #"{"id":"gemini-5h","window":"5h"}"#))
    }

    #expect(failedMessage(failure)?.contains("missing remaining_fraction") == true)
  }
}

import Foundation
import Testing

@testable import UsageCore

struct CLIProcessTests {
  func invocation(_ path: String, _ arguments: [String]) -> CLIInvocation {
    CLIInvocation(
      executable: URL(filePath: path), arguments: arguments,
      environment: ProcessInfo.processInfo.environment,
      directory: FileManager.default.temporaryDirectory)
  }

  @Test func runCollectsStdoutStderrAndStatus() async throws {
    let output = try await CLIProcess.run(
      invocation("/bin/sh", ["-c", "echo out; echo err >&2; exit 3"]))

    #expect(output.stdout == "out\n")
    #expect(output.stderr == "err\n")
    #expect(output.status == 3)
  }

  @Test func runThatOutlivesItsTimeoutIsTerminatedAndFails() async {
    let started = ContinuousClock.now

    let failure = await #expect(throws: ReadFailure.self) {
      try await CLIProcess.run(invocation("/bin/sleep", ["20"]), timeout: .seconds(1))
    }

    #expect(failedMessage(failure) == "sleep 20 timed out after 1 s")
    #expect(ContinuousClock.now - started < .seconds(3))
  }

  /// The script ends by itself after about 10 s, so a run that never signals it leaves nothing.
  @Test func runThatOutlivesItsTimeoutIsSentSIGTERM() async throws {
    let marker = FileManager.default.temporaryDirectory
      .appending(path: "halfspent-terminated-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: marker) }
    let script = """
      trap 'echo yes > "$0"; exit' TERM
      i=0; while [ $i -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
      """

    await #expect(throws: ReadFailure.self) {
      try await CLIProcess.run(
        invocation("/bin/sh", ["-c", script, marker.path]), timeout: .seconds(1))
    }

    let deadline = ContinuousClock.now + .seconds(5)
    while !FileManager.default.fileExists(atPath: marker.path), ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(50))
    }
    #expect(FileManager.default.fileExists(atPath: marker.path))
  }

  @Test func runWhoseBackgroundedChildKeepsStdoutOpenFailsAtTheDeadline() async {
    let started = ContinuousClock.now

    let failure = await #expect(throws: ReadFailure.self) {
      try await CLIProcess.run(
        invocation("/bin/sh", ["-c", "sleep 6 & echo started; exit 0"]), timeout: .seconds(1))
    }

    #expect(failedMessage(failure) == "sh -c sleep 6 & echo started; exit 0 timed out after 1 s")
    #expect(ContinuousClock.now - started < .seconds(3))
  }

  @Test func converseWhoseBackgroundedChildKeepsStdoutOpenFailsAtTheDeadline() async {
    let started = ContinuousClock.now

    let failure = await #expect(throws: ReadFailure.self) {
      try await CLIProcess.converse(
        invocation("/bin/sh", ["-c", "sleep 6 & exit 0"]), sending: ["hello"],
        until: { !$0.isEmpty }, timeout: .seconds(1))
    }

    #expect(failedMessage(failure) == "sh -c sleep 6 & exit 0 timed out after 1 s")
    #expect(ContinuousClock.now - started < .seconds(3))
  }

  @Test func cancelledRunTerminatesTheProcessAndSaysSo() async {
    let started = ContinuousClock.now
    let run = Task { try await CLIProcess.run(self.invocation("/bin/sleep", ["20"])) }

    run.cancel()

    let failure = await #expect(throws: ReadFailure.self) { try await run.value }
    #expect(failedMessage(failure) == "sleep 20 was cancelled")
    #expect(ContinuousClock.now - started < .seconds(3))
  }

  @Test func converseStopsOnceRepliesAreCompleteAndTerminatesTheProcess() async throws {
    let lines = try await CLIProcess.converse(
      invocation("/bin/cat", []), sending: ["first", "second", "third"],
      until: { $0.count == 2 })

    #expect(lines == ["first", "second"])
  }

  @Test func converseWithAProcessThatExitsEarlyFailsQuotingStderr() async {
    let failure = await #expect(throws: ReadFailure.self) {
      try await CLIProcess.converse(
        invocation("/bin/sh", ["-c", "echo boom >&2; exit 4"]), sending: ["hello"],
        until: { !$0.isEmpty })
    }

    #expect(failedMessage(failure)?.contains("exited with status 4 before replying: boom") == true)
  }

  /// More than a pipe buffer, so the write is still blocked when the CLI exits and then fails.
  @Test func converseWhoseInputCannotBeWrittenReportsStatusAndStderr() async {
    let failure = await #expect(throws: ReadFailure.self) {
      try await CLIProcess.converse(
        invocation("/bin/sh", ["-c", "echo boom >&2; exit 4"]),
        sending: [String(repeating: "x", count: 200_000)], until: { !$0.isEmpty })
    }

    #expect(
      failedMessage(failure)
        == "sh -c echo boom >&2; exit 4 exited with status 4 before replying: boom")
  }

  @Test func cliInheritsOnlyAllowlistedVariablesWithTheLoginPathAndItsHome() async throws {
    let env = CLIEnvironment(
      searchPath: "/usr/bin:/bin",
      appEnvironment: [
        "HOME": "/Users/someone", "LANG": "en_US.UTF-8", "PATH": "/planted/bin",
        "ANTHROPIC_API_KEY": "planted", "ANTHROPIC_AUTH_TOKEN": "planted",
        "CLAUDE_CODE_OAUTH_TOKEN": "planted", "CLAUDE_CONFIG_DIR": "/planted/claude",
        "OPENAI_API_KEY": "planted", "CODEX_HOME": "/planted/codex",
      ])
    let printEnv = ProviderCLI(
      executableName: "env", homeVariable: "CLAUDE_CONFIG_DIR", environment: [:],
      sandboxProfile: nil, loginArguments: [], logoutArguments: nil)
    let home = FileManager.default.temporaryDirectory

    let invocation = try env.invocation(of: printEnv, ["-0"], home: home)
    let output = try await CLIProcess.run(invocation)

    #expect(
      Set(output.stdout.split(separator: "\0").map(String.init)) == [
        "HOME=/Users/someone", "LANG=en_US.UTF-8", "PATH=/usr/bin:/bin",
        "CLAUDE_CONFIG_DIR=\(home.path)",
      ])
  }

  @Test func agyRunsWithTheAccountsHomeAsItsHOMEAndWithoutItsUpdater() throws {
    let bin = FileManager.default.temporaryDirectory
      .appending(path: "halfspent-bin-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: bin) }
    for provider in [Provider.claude, .antigravity] {
      try FileManager.default.createSymbolicLink(
        at: bin.appending(path: provider.cli.executableName),
        withDestinationURL: URL(filePath: "/usr/bin/true"))
    }
    let env = CLIEnvironment(searchPath: bin.path, appEnvironment: ["HOME": "/Users/someone"])
    let home = URL(filePath: "/Users/someone/.halfspent/account")

    #expect(
      try env.invocation(of: Provider.antigravity.cli, [], home: home).environment == [
        "PATH": bin.path, "HOME": home.path, "AGY_CLI_DISABLE_AUTO_UPDATE": "true",
      ])
    #expect(
      try env.invocation(of: Provider.claude.cli, [], home: home).environment == [
        "PATH": bin.path, "HOME": "/Users/someone", "CLAUDE_CONFIG_DIR": home.path,
      ])
  }

  /// `security help` only prints the tool's usage, so the run that may start it touches no
  /// keychain.
  @Test func agyCannotStartTheKeychainToolAndAnotherCLICan() async throws {
    let bin = FileManager.default.temporaryDirectory
      .appending(path: "halfspent-bin-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: bin) }
    for provider in [Provider.claude, .antigravity] {
      let standIn = bin.appending(path: provider.cli.executableName)
      try Data("#!/bin/sh\n/usr/bin/security help\n".utf8).write(to: standIn)
      try FileManager.default.setAttributes(
        [.posixPermissions: 0o755], ofItemAtPath: standIn.path)
    }
    let env = CLIEnvironment(searchPath: bin.path, appEnvironment: [:])

    let agy = try await CLIProcess.run(
      env.invocation(of: Provider.antigravity.cli, [], home: bin))
    let claude = try await CLIProcess.run(env.invocation(of: Provider.claude.cli, [], home: bin))

    #expect(agy.status == 126)
    #expect(agy.stderr.contains("/usr/bin/security: Operation not permitted"))
    #expect(claude.status == 0)
    #expect(claude.stdout.contains("list-keychains"))
  }

  @Test func missingExecutableFailsNamingTheCLIAndPath() {
    let failure = #expect(throws: ReadFailure.self) {
      try CLIEnvironment(searchPath: "/nonexistent/bin", appEnvironment: [:])
        .executable(named: "claude")
    }

    #expect(
      failedMessage(failure) == "claude is not on the login shell PATH (/nonexistent/bin)")
  }

  @Test func shellPathIsReadFromBetweenSentinels() throws {
    let shell = invocation("/bin/zsh", [])
    let output = CLIOutput(
      status: 0,
      stdout: "Welcome!\n__HALFSPENT_PATH_BEGIN__/a/bin:/b/bin__HALFSPENT_PATH_END__\n",
      stderr: "")

    #expect(try CLIEnvironment.searchPath(fromShellOutput: output, of: shell) == "/a/bin:/b/bin")
  }
}

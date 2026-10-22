import Foundation

public struct ProviderCLI: Sendable {
  public let executableName: String
  public let homeVariable: String
  public let loginArguments: [String]
  public let logoutArguments: [String]
}

extension Provider {
  public func read(home: URL, env: CLIEnvironment) async throws(ReadFailure) -> Reading {
    switch self {
    case .claude: try await readClaude(home: home, env: env)
    case .codex: try await readCodex(home: home, env: env)
    }
  }

  public var cli: ProviderCLI {
    switch self {
    case .claude:
      ProviderCLI(
        executableName: "claude", homeVariable: "CLAUDE_CONFIG_DIR",
        loginArguments: ["auth", "login"], logoutArguments: ["auth", "logout"])
    case .codex:
      ProviderCLI(
        executableName: "codex", homeVariable: "CODEX_HOME",
        loginArguments: ["login"], logoutArguments: ["logout"])
    }
  }
}

private func readClaude(home: URL, env: CLIEnvironment) async throws(ReadFailure) -> Reading {
  let cli = Provider.claude.cli
  let authStatus = try env.invocation(of: cli, ["auth", "status", "--json"], home: home)
  let email = try ClaudeUsageParser.email(
    fromAuthStatus: try await CLIProcess.run(authStatus).requireStdout(of: authStatus))

  let usage = try env.invocation(
    of: cli, ["-p", "/usage", "--output-format", "json", "--no-session-persistence"],
    home: home)
  let usageOutput = try await CLIProcess.run(usage).requireStdout(of: usage)
  let fetchedAt = Date.now
  let windows = try ClaudeUsageParser.windows(
    from: try ClaudeUsageParser.result(fromUsageOutput: usageOutput), now: fetchedAt)
  return Reading(email: email, windows: windows, fetchedAt: fetchedAt)
}

private func readCodex(home: URL, env: CLIEnvironment) async throws(ReadFailure) -> Reading {
  let appServer = try env.invocation(
    of: Provider.codex.cli, ["-s", "read-only", "-a", "never", "app-server"], home: home)
  let lines = try await CLIProcess.converse(
    appServer, sending: CodexAppServerParser.requestLines,
    until: CodexAppServerParser.hasAllResponses)
  return try CodexAppServerParser.reading(from: lines, now: .now)
}

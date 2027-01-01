import Foundation

public struct ProviderCLI: Sendable {
  public let executableName: String
  public let homeVariable: String
  /// Set on every run of the CLI, the sign-in from `login.command` included.
  public let environment: [String: String]
  public let loginArguments: [String]
  public let logoutArguments: [String]
}

extension Provider {
  public func read(home: URL, env: CLIEnvironment) async throws(ReadFailure) -> Reading {
    switch self {
    case .claude: try await readClaude(home: home, env: env)
    case .codex: try await readCodex(home: home, env: env)
    case .antigravity: try await readAntigravity(home: home, env: env)
    }
  }

  public var cli: ProviderCLI {
    switch self {
    case .claude:
      ProviderCLI(
        executableName: "claude", homeVariable: "CLAUDE_CONFIG_DIR", environment: [:],
        loginArguments: ["auth", "login"], logoutArguments: ["auth", "logout"])
    case .codex:
      ProviderCLI(
        executableName: "codex", homeVariable: "CODEX_HOME", environment: [:],
        loginArguments: ["login"], logoutArguments: ["logout"])
    case .antigravity:
      // agy has no variable for its config folder, so the account's home is its whole HOME. That
      // HOME has no keychain, and macOS answers each keychain write, at sign-in and at every
      // renewal of the login, with a "Keychain Not Found" dialog that offers to reset the user's
      // keychain. So agy keeps the login in a file. Each run would otherwise also start a
      // background self-update.
      ProviderCLI(
        executableName: "agy", homeVariable: "HOME",
        environment: [
          "AGY_CLI_DISABLE_AUTO_UPDATE": "true", "AGY_CLI_FORCE_FILE_TOKEN_STORAGE": "true",
        ],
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
    of: cli,
    ["-p", "/usage", "--output-format", "stream-json", "--verbose", "--no-session-persistence"],
    home: home)
  let windows = try ClaudeUsageParser.windows(
    fromUsageStream: try await CLIProcess.run(usage).requireStdout(of: usage))
  return Reading(email: email, windows: windows, fetchedAt: .now)
}

private func readCodex(home: URL, env: CLIEnvironment) async throws(ReadFailure) -> Reading {
  let appServer = try env.invocation(
    of: Provider.codex.cli, ["-s", "read-only", "-a", "never", "app-server"], home: home)
  let lines = try await CLIProcess.converse(
    appServer, sending: CodexAppServerParser.requestLines,
    until: CodexAppServerParser.hasAllResponses)
  return try CodexAppServerParser.reading(from: lines, now: .now)
}

/// Reads the login first, because `agy usage` signed out only prints an error for people.
private func readAntigravity(home: URL, env: CLIEnvironment) async throws(ReadFailure) -> Reading {
  let cli = Provider.antigravity.cli
  let loginStatus = try env.invocation(of: cli, ["login", "--status"], home: home)
  let email = try AntigravityUsageParser.email(
    fromLoginStatus: try await CLIProcess.run(loginStatus))

  let usage = try env.invocation(of: cli, ["usage", "--json"], home: home)
  let windows = try AntigravityUsageParser.windows(
    fromUsage: try await CLIProcess.run(usage).requireStdout(of: usage))
  return Reading(email: email, windows: windows, fetchedAt: .now)
}

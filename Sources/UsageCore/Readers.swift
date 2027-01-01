import Foundation

public struct ProviderCLI: Sendable {
  public let executableName: String
  public let homeVariable: String
  /// Set on every run HalfSpent starts, but not in `login.command`, which the user runs.
  public let environment: [String: String]
  /// A sandbox profile every run of the CLI is confined to, the sign-in from `login.command`
  /// included. Nil for a CLI that runs unconfined.
  public let sandboxProfile: String?
  public let loginArguments: [String]
  /// Nil for a CLI that keeps its whole login inside the account's home, where deleting the home
  /// is the sign-out.
  public let logoutArguments: [String]?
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
        sandboxProfile: nil,
        loginArguments: ["auth", "login"], logoutArguments: ["auth", "logout"])
    case .codex:
      ProviderCLI(
        executableName: "codex", homeVariable: "CODEX_HOME", environment: [:],
        sandboxProfile: nil,
        loginArguments: ["login"], logoutArguments: ["logout"])
    case .antigravity:
      // agy has no variable for its config folder, so the account's home is its whole HOME. That
      // HOME has no keychain, and macOS answers a keychain write, which agy makes at sign-in and
      // at every renewal of the login, with a "Keychain Not Found" dialog that offers to reset
      // the user's keychain. agy reaches the keychain only through /usr/bin/security, so it runs
      // where it cannot start that tool, and keeps the login in a file in its home as it does
      // wherever it finds no keyring. `agy logout` fails there, because it cannot ask the
      // keychain, and has nothing to remove outside the home. Each run would otherwise also start
      // a background self-update.
      ProviderCLI(
        executableName: "agy", homeVariable: "HOME",
        environment: ["AGY_CLI_DISABLE_AUTO_UPDATE": "true"],
        sandboxProfile:
          #"(version 1)(allow default)(deny process-exec (literal "/usr/bin/security"))"#,
        loginArguments: ["login"], logoutArguments: nil)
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

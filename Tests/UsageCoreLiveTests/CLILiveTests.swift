import Foundation
import Testing

@testable import UsageCore

/// Runs the real CLIs found on the login shell PATH, each against a fresh, empty home created
/// under the directory `make test-live` passes in.
final class CLILiveTests {
  let root: URL

  init() throws {
    let base = try #require(
      ProcessInfo.processInfo.environment["HALFSPENT_LIVE_TMPDIR"],
      "Run these with make test-live, which sets HALFSPENT_LIVE_TMPDIR")
    root = URL(filePath: base, directoryHint: .isDirectory)
      .appending(path: "halfspent-live-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
  }

  deinit {
    do {
      try FileManager.default.removeItem(at: root)
    } catch {
      Issue.record(error)
    }
  }

  @Test func loginShellPathFindsEveryCLI() async throws {
    let env = try await CLIEnvironment.fromLoginShell()

    for provider in Provider.allCases {
      #expect(throws: Never.self) { try env.executable(named: provider.cli.executableName) }
    }
  }

  @Test(arguments: Provider.allCases)
  func freshEmptyHomeIsNotSignedIn(provider: Provider) async throws {
    let env = try await CLIEnvironment.fromLoginShell()
    let home = root.appending(path: provider.rawValue)
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false)

    await #expect(throws: ReadFailure.notSignedIn) {
      try await provider.read(home: home, env: env)
    }
  }

  @Test(arguments: Provider.allCases)
  func removingSignsOutAndDeletesTheHome(provider: Provider) async throws {
    let env = try await CLIEnvironment.fromLoginShell()
    let homes = AccountHomes(root: root)
    let account = try homes.createAccount(provider: provider, existing: [])

    try await homes.removeAccount(account, env: env)

    #expect(!FileManager.default.fileExists(atPath: homes.home(of: account).path))
  }

  @Test func removingAnAccountWhoseHomeIsAlreadyGoneSucceeds() async throws {
    let env = try await CLIEnvironment.fromLoginShell()
    let homes = AccountHomes(root: root)
    let account = try homes.createAccount(provider: .claude, existing: [])
    try FileManager.default.removeItem(at: homes.home(of: account))

    try await homes.removeAccount(account, env: env)

    #expect(!FileManager.default.fileExists(atPath: homes.home(of: account).path))
  }

  /// agy must reach the keychain only through the tool its sandbox refuses. If this fails, agy
  /// has another way to the keychain, and the "Keychain Not Found" dialog can come back.
  @Test func agyLogsThatItsSandboxRefusedTheKeychainTool() async throws {
    let env = try await CLIEnvironment.fromLoginShell()
    let home = root.appending(path: "agy-keychain")
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false)

    _ = try await CLIProcess.run(
      env.invocation(of: Provider.antigravity.cli, ["usage", "--json"], home: home))

    let logs = try FileManager.default.contentsOfDirectory(
      at: home.appending(path: ".gemini/antigravity-cli/log"), includingPropertiesForKeys: nil)
    let text = try logs.map { try String(contentsOf: $0, encoding: .utf8) }.joined()
    #expect(text.contains("fork/exec /usr/bin/security: operation not permitted"))
  }
}

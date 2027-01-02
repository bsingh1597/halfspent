import Foundation
import Testing
import UsageCore

final class AccountHomesTests {
  let root: URL
  let homes: AccountHomes

  init() {
    root = FileManager.default.temporaryDirectory
      .appending(path: "halfspent-homes-\(UUID().uuidString)")
    homes = AccountHomes(root: root)
  }

  deinit {
    do {
      if FileManager.default.fileExists(atPath: root.path) {
        try FileManager.default.removeItem(at: root)
      }
    } catch {
      Issue.record(error)
    }
  }

  @Test func addingCreatesTheFolderAndAnExecutableLoginCommand() throws {
    let account = try homes.createAccount(provider: .claude, existing: [])

    #expect(account.folder == "claude-1")
    let loginCommand = homes.loginCommand(of: account)
    #expect(
      try String(contentsOf: loginCommand, encoding: .utf8)
        == "export CLAUDE_CONFIG_DIR='\(root.path)/claude-1'\nclaude auth login\n")
    let permissions = try FileManager.default.attributesOfItem(atPath: loginCommand.path)[
      .posixPermissions]
    #expect(permissions as? Int == 0o755)
  }

  @Test func theLoginCommandOfAgyStartsItInItsSandbox() throws {
    let account = try homes.createAccount(provider: .antigravity, existing: [])

    #expect(
      try String(contentsOf: homes.loginCommand(of: account), encoding: .utf8)
        == """
        export HOME='\(root.path)/antigravity-1'
        /usr/bin/sandbox-exec -p '(version 1)(allow default)(deny process-exec (literal "/usr/bin/security"))' agy login

        """)
  }

  @Test func addingSkipsAFolderAlreadyOnDiskAndLeavesItAlone() throws {
    let existing = root.appending(path: "codex-1")
    try FileManager.default.createDirectory(at: existing, withIntermediateDirectories: true)
    let marker = existing.appending(path: "marker")
    try Data("keep".utf8).write(to: marker)

    let account = try homes.createAccount(provider: .codex, existing: [])

    #expect(account.folder == "codex-2")
    #expect(try String(contentsOf: marker, encoding: .utf8) == "keep")
  }

  @Test func addingFillsTheGapLeftByARemovedAccount() throws {
    let existing = [
      try Account(id: UUID(), provider: .claude, folder: "claude-1"),
      try Account(id: UUID(), provider: .claude, folder: "claude-3"),
    ]

    let account = try homes.createAccount(provider: .claude, existing: existing)

    #expect(account.folder == "claude-2")
    #expect(FileManager.default.fileExists(atPath: homes.home(of: account).path))
  }

  @Test func accountsRoundTripThroughAccountsJSONAsIdProviderAndFolder() throws {
    #expect(try homes.loadAccounts() == [])
    let accounts = [
      try Account(id: UUID(), provider: .claude, folder: "claude-1"),
      try Account(id: UUID(), provider: .codex, folder: "codex-2"),
    ]

    try homes.saveAccounts(accounts)

    #expect(try homes.loadAccounts() == accounts)
    let saved = try JSONDecoder().decode(
      [[String: String]].self, from: Data(contentsOf: homes.accountsFile))
    #expect(saved.map { Set($0.keys) } == Array(repeating: ["id", "provider", "folder"], count: 2))
    #expect(saved.map { $0["folder"] } == ["claude-1", "codex-2"])
  }

  @Test(arguments: [Provider.claude, .codex])
  func removingSignsOutOfTheHomeThenDeletesIt(provider: Provider) async throws {
    let account = try homes.createAccount(provider: provider, existing: [])
    let home = homes.home(of: account)

    try await homes.removeAccount(account, env: try fakeCLI(provider, exitStatus: 0))

    let logout = try #require(provider.cli.logoutArguments).joined(separator: " ")
    #expect(try String(contentsOf: logoutLog, encoding: .utf8) == "\(home.path): \(logout)\n")
    #expect(!FileManager.default.fileExists(atPath: home.path))
  }

  @Test func removingAnAgyAccountDeletesItsHomeWithoutStartingAgy() async throws {
    let account = try homes.createAccount(provider: .antigravity, existing: [])

    try await homes.removeAccount(account, env: try fakeCLI(.antigravity, exitStatus: 1))

    #expect(!FileManager.default.fileExists(atPath: logoutLog.path))
    #expect(!FileManager.default.fileExists(atPath: homes.home(of: account).path))
  }

  @Test(arguments: [Provider.claude, .codex])
  func aFailedLogoutDeletesNothing(provider: Provider) async throws {
    let account = try homes.createAccount(provider: provider, existing: [])

    await #expect(throws: StorageError.self) {
      try await homes.removeAccount(account, env: try fakeCLI(provider, exitStatus: 1))
    }

    #expect(FileManager.default.fileExists(atPath: homes.loginCommand(of: account).path))
  }

  private var logoutLog: URL { root.appending(path: "logout.log") }

  /// A stand-in for the provider's CLI that logs its home and arguments while the home's
  /// `login.command` still exists, then exits with `exitStatus`.
  private func fakeCLI(_ provider: Provider, exitStatus: Int) throws -> CLIEnvironment {
    let bin = root.appending(path: "bin")
    try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
    let executable = bin.appending(path: provider.cli.executableName)
    let script = """
      #!/bin/sh
      home="$\(provider.cli.homeVariable)"
      [ -f "$home/login.command" ] && echo "$home: $*" > '\(logoutLog.path)'
      exit \(exitStatus)

      """
    try Data(script.utf8).write(to: executable)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o755], ofItemAtPath: executable.path)
    return CLIEnvironment(searchPath: bin.path, appEnvironment: [:])
  }

  @Test(arguments: AccountFolderTests.invalidClaudeFolders)
  func handEditedAccountsFileWithABadFolderIsUnreadableNamingIt(folder: String) throws {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let entry = ["id": UUID().uuidString, "provider": "claude", "folder": folder]
    try JSONEncoder().encode([entry]).write(to: homes.accountsFile)

    let error = #expect(throws: StorageError.self) { try self.homes.loadAccounts() }

    #expect(error?.message.contains("“\(folder)”") == true)
  }
}

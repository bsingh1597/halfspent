import Foundation

public struct StorageError: LocalizedError, Sendable {
  public let message: String

  public init(_ message: String) {
    self.message = message
  }

  public var errorDescription: String? { message }
}

public enum BoardFile {
  /// The app group the app and the widget both sign with, which the build writes into each one's
  /// Info.plist from Local.xcconfig.
  static func appGroup() throws(StorageError) -> String {
    guard let group = Bundle.main.object(forInfoDictionaryKey: "HalfSpentAppGroup") as? String,
      !group.isEmpty
    else {
      throw StorageError("\(Bundle.main.bundlePath) has no HalfSpentAppGroup in its Info.plist")
    }
    return group
  }

  public static func url() throws(StorageError) -> URL {
    let appGroup = try appGroup()
    guard
      let container = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: appGroup)
    else { throw StorageError("The app group container \(appGroup) is not available") }
    return container.appending(path: "board.json")
  }

  /// Nil until the app has saved a board for the first time.
  public static func load() throws(StorageError) -> Board? {
    let url = try url()
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    return try decode(Board.self, from: url)
  }

  public static func save(_ board: Board) throws(StorageError) {
    let url = try url()
    try write(board, to: url)
  }
}

public struct AccountHomes: Sendable {
  public let root: URL

  public init(root: URL) {
    self.root = root
  }

  public static var standard: AccountHomes {
    AccountHomes(
      root: FileManager.default.homeDirectoryForCurrentUser.appending(path: ".halfspent"))
  }

  public var accountsFile: URL { root.appending(path: "accounts.json") }

  public func home(of account: Account) -> URL {
    root.appending(path: account.folder, directoryHint: .isDirectory)
  }

  public func loginCommand(of account: Account) -> URL {
    home(of: account).appending(path: "login.command")
  }

  /// Empty until the first account is added.
  public func loadAccounts() throws(StorageError) -> [Account] {
    guard FileManager.default.fileExists(atPath: accountsFile.path) else { return [] }
    return try decode([Account].self, from: accountsFile)
  }

  public func saveAccounts(_ accounts: [Account]) throws(StorageError) {
    try write(accounts, to: accountsFile)
  }

  /// Creates the account's home and its `login.command`, numbered past every folder already in
  /// `existing` or on disk, since a folder left on disk may hold another login.
  public func createAccount(provider: Provider, existing: [Account]) throws(StorageError)
    -> Account
  {
    try createDirectory(root, intermediate: true)
    let onDisk: [String]
    do {
      onDisk = try FileManager.default.contentsOfDirectory(atPath: root.path)
    } catch {
      throw StorageError("Could not list \(root.path): \(error.localizedDescription)")
    }
    let account = Account.numbered(
      provider: provider, taken: Set(onDisk).union(existing.map(\.folder)))
    try createDirectory(home(of: account), intermediate: false)
    try writeLoginCommand(for: account)
    return account
  }

  /// Rewritten on every sign-in so it always points the CLI at this account's home.
  @discardableResult
  public func writeLoginCommand(for account: Account) throws(StorageError) -> URL {
    let cli = account.provider.cli
    let sandbox = cli.sandboxProfile.map { [CLIProcess.sandboxExec.path, "-p", shellQuoted($0)] }
    let script = """
      export \(cli.homeVariable)=\(shellQuoted(home(of: account).path))
      \(((sandbox ?? []) + [cli.executableName] + cli.loginArguments).joined(separator: " "))

      """
    let url = loginCommand(of: account)
    try createDirectory(home(of: account), intermediate: true)
    do {
      try Data(script.utf8).write(to: url, options: .atomic)
      try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    } catch {
      throw StorageError("Could not write \(url.path): \(error.localizedDescription)")
    }
    return url
  }

  /// Signs the CLI out of the account's home, then deletes the home. A failed logout deletes
  /// nothing. A missing home is recreated first, because Claude Code keys its keychain login to
  /// the home's path and only a logout against that path removes it. A CLI without a logout has
  /// its whole login in the home, so only the home is deleted.
  public func removeAccount(_ account: Account, env: CLIEnvironment) async throws {
    let home = home(of: account)
    try createDirectory(home, intermediate: true)
    let cli = account.provider.cli
    if let logoutArguments = cli.logoutArguments {
      let logout = try env.invocation(of: cli, logoutArguments, home: home)
      let output = try await CLIProcess.run(logout)
      guard output.status == 0 else {
        throw StorageError(
          "\(logout.commandLine) exited with status \(output.status): "
            + excerpt(output.stderr + "\n" + output.stdout))
      }
    }
    do {
      try FileManager.default.removeItem(at: home)
    } catch {
      throw StorageError("Could not delete \(home.path): \(error.localizedDescription)")
    }
  }

  private func createDirectory(_ url: URL, intermediate: Bool) throws(StorageError) {
    do {
      try FileManager.default.createDirectory(at: url, withIntermediateDirectories: intermediate)
    } catch {
      throw StorageError("Could not create \(url.path): \(error.localizedDescription)")
    }
  }

  private func shellQuoted(_ text: String) -> String {
    "'" + text.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
  }
}

private func decode<Value: Decodable>(_ type: Value.Type, from url: URL) throws(StorageError)
  -> Value
{
  do {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(type, from: Data(contentsOf: url))
  } catch {
    throw StorageError("Could not read \(url.path): \(error.localizedDescription)")
  }
}

private func write<Value: Encodable>(_ value: Value, to url: URL) throws(StorageError) {
  do {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try encoder.encode(value).write(to: url, options: .atomic)
  } catch {
    throw StorageError("Could not write \(url.path): \(error.localizedDescription)")
  }
}

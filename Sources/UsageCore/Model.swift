import Foundation

public enum Provider: String, Codable, CaseIterable, Sendable {
  case claude
  case codex
  case antigravity

  public var displayName: String {
    switch self {
    case .claude: "Claude"
    case .codex: "Codex"
    case .antigravity: "Antigravity"
    }
  }
}

public struct Account: Codable, Identifiable, Hashable, Sendable {
  public let id: UUID
  public let provider: Provider
  /// The n of the folder `<provider>-<n>`, at least 1.
  public let number: Int
  /// The name the user gave the account, shown in place of its email. Nil until renamed.
  public var name: String?
  /// Fixed at creation because Claude Code keys its login to the home's path.
  public var folder: String { "\(provider.rawValue)-\(number)" }

  /// Refuses any folder but `<provider>-<n>`, because Remove logs out of and deletes
  /// `~/.halfspent/<folder>`, and a hand-edited `../` or empty folder would point elsewhere.
  public init(id: UUID, provider: Provider, folder: String) throws(AccountFolderError) {
    let prefix = "\(provider.rawValue)-"
    guard folder.hasPrefix(prefix),
      let digits = folder.dropFirst(prefix.count).wholeMatch(of: /[1-9][0-9]*/),
      let number = Int(digits.output)
    else { throw .invalidFolder(folder, provider: provider) }
    self.init(id: id, provider: provider, number: number)
  }

  init(id: UUID, provider: Provider, number: Int) {
    self.id = id
    self.provider = provider
    self.number = number
  }

  enum CodingKeys: CodingKey {
    case id, provider, folder, name
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    try self.init(
      id: container.decode(UUID.self, forKey: .id),
      provider: container.decode(Provider.self, forKey: .provider),
      folder: container.decode(String.self, forKey: .folder))
    name = try container.decodeIfPresent(String.self, forKey: .name)
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(id, forKey: .id)
    try container.encode(provider, forKey: .provider)
    try container.encode(folder, forKey: .folder)
    try container.encodeIfPresent(name, forKey: .name)
  }
}

public struct UsageWindow: Codable, Hashable, Sendable {
  /// The CLI's own name for the window, Claude's meter kind ("weekly_all"), Codex's limit id or
  /// Antigravity's bucket id, shown only when its length is unknown.
  public let title: String
  /// What a scoped limit covers, by the CLI's name for it: a model ("Fable"), for Claude also a
  /// surface, or for Antigravity a group of models. Nil for a limit every model draws on.
  public let model: String?
  /// 0...100 exactly as the CLI reports it.
  public let usedPercent: Double
  /// Nil while the window hasn't started: Claude reports no reset for a 5-hour window until the
  /// next request opens one, and Antigravity none for any window until then.
  public let resetsAt: Date?
  /// The window's length in seconds. Nil when neither the CLI nor its documentation says.
  public let duration: TimeInterval?

  public init(
    title: String, model: String? = nil, usedPercent: Double, resetsAt: Date?,
    duration: TimeInterval?
  ) {
    self.title = title
    self.model = model
    self.usedPercent = usedPercent
    self.resetsAt = resetsAt
    self.duration = duration
  }
}

public struct Reading: Codable, Hashable, Sendable {
  public let email: String
  public let windows: [UsageWindow]
  public let fetchedAt: Date

  public init(email: String, windows: [UsageWindow], fetchedAt: Date) {
    self.email = email
    self.windows = windows
    self.fetchedAt = fetchedAt
  }
}

public enum ReadFailure: Error, Codable, Hashable, Sendable {
  case notSignedIn
  case failed(String)
}

extension ReadFailure: LocalizedError {
  public var errorDescription: String? {
    switch self {
    case .notSignedIn: "Not signed in"
    case .failed(let reason): reason
    }
  }
}

public struct AccountStatus: Codable, Identifiable, Sendable {
  public var account: Account
  public var reading: Reading?
  /// Why the latest read failed. `reading` then is the last one that succeeded.
  public var failure: ReadFailure?
  public var id: UUID { account.id }

  public init(account: Account, reading: Reading?, failure: ReadFailure?) {
    self.account = account
    self.reading = reading
    self.failure = failure
  }
}

public struct Board: Codable, Sendable {
  public var accounts: [AccountStatus]

  public init(accounts: [AccountStatus]) {
    self.accounts = accounts
  }
}

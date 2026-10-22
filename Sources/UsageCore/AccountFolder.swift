import Foundation

public enum AccountFolderError: LocalizedError, Equatable, Sendable {
  case invalidFolder(String, provider: Provider)

  public var errorDescription: String? {
    switch self {
    case .invalidFolder(let folder, let provider):
      "The account folder “\(folder)” is not \(provider.rawValue)-1, \(provider.rawValue)-2, "
        + "and so on."
    }
  }
}

extension Account {
  /// A new account in the first folder `<provider>-1`, `<provider>-2`, … not in `taken`, so a
  /// removed account's number is reused and a folder left on disk is never shared.
  public static func numbered(provider: Provider, taken: Set<String>) -> Account {
    var account = Account(id: UUID(), provider: provider, number: 1)
    while taken.contains(account.folder) {
      account = Account(id: account.id, provider: provider, number: account.number + 1)
    }
    return account
  }
}

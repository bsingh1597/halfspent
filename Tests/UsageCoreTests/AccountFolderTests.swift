import Foundation
import Testing
import UsageCore

struct AccountFolderTests {
  static let numbering: [(Provider, Set<String>, String)] = [
    (.claude, [], "claude-1"),
    (.codex, [], "codex-1"),
    (.claude, ["claude-1", "claude-2"], "claude-3"),
    (.claude, ["claude-1", "claude-3"], "claude-2"),
    (.claude, ["codex-1", "codex-2"], "claude-1"),
    (.codex, ["codex-1", "accounts.json", "claude-2"], "codex-2"),
  ]

  @Test(arguments: numbering)
  func newAccountTakesTheLowestFreeNumber(provider: Provider, taken: Set<String>, folder: String) {
    let account = Account.numbered(provider: provider, taken: taken)

    #expect(account.folder == folder)
    #expect(account.provider == provider)
  }

  @Test(arguments: [(Provider.claude, "claude-1", 1), (.codex, "codex-12", 12)])
  func validFolderGivesItsNumber(provider: Provider, folder: String, number: Int) throws {
    let account = try Account(id: UUID(), provider: provider, folder: folder)

    #expect(account.number == number)
    #expect(account.folder == folder)
  }

  static let invalidClaudeFolders = [
    "claude-1/../../.claude", "", "/Users/someone/.claude", "codex-1", "claude-0", "claude-01",
    "claude-", "claude-work", "Claude-1", "claude-1 ", "claude-99999999999999999999",
  ]

  @Test(arguments: invalidClaudeFolders)
  func accountWithAFolderOutsideItsProviderPatternIsRefusedNamingIt(folder: String) {
    let error = #expect(throws: AccountFolderError.invalidFolder(folder, provider: .claude)) {
      try Account(id: UUID(), provider: .claude, folder: folder)
    }

    #expect(error?.localizedDescription.contains("“\(folder)”") == true)
  }
}

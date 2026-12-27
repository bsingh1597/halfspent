import AppKit
import Observation
import ServiceManagement
import UsageCore
import WidgetKit

/// Owns the board. The only writer of `~/.halfspent/accounts.json` and of `board.json`.
@MainActor
@Observable
final class BoardModel {
  private(set) var board = Board(accounts: [])
  /// Set while a refresh or a removal runs, since a read of a folder being logged out and
  /// deleted would bring the folder back.
  private(set) var isBusy = false
  /// Set when `accounts.json` can't be read; adding and removing stay off so it isn't overwritten.
  private(set) var accountsUnreadable: String?
  /// The latest storage, add, sign-in, or remove error, shown until dismissed.
  var problem: String?
  var refreshInterval: RefreshInterval {
    didSet {
      UserDefaults.standard.set(refreshInterval.rawValue, forKey: Self.intervalKey)
      restartRefreshLoop()
    }
  }

  /// The account whose dial figure the menu bar shows, chosen by the user. Nil shows the icon
  /// alone.
  var menuBarAccountID: UUID? {
    didSet {
      UserDefaults.standard.set(menuBarAccountID?.uuidString, forKey: Self.menuBarAccountKey)
    }
  }

  @ObservationIgnored private let homes = AccountHomes.standard
  @ObservationIgnored private var environment: CLIEnvironment?
  @ObservationIgnored private var refreshLoop: Task<Void, Never>?

  private static let intervalKey = "refreshIntervalMinutes"
  private static let menuBarAccountKey = "menuBarAccountID"
  private static let loginDefaultAppliedKey = "openAtLoginDefaultApplied"

  init() {
    UserDefaults.standard.register(defaults: [Self.intervalKey: RefreshInterval.preset.rawValue])
    let storedMinutes = UserDefaults.standard.integer(forKey: Self.intervalKey)
    if let stored = RefreshInterval(rawValue: storedMinutes) {
      refreshInterval = stored
    } else {
      refreshInterval = .preset
      problem =
        "The saved refresh interval of \(storedMinutes) min isn't offered; "
        + "showing \(RefreshInterval.preset.label)."
    }

    let accounts: [Account]
    do {
      accounts = try homes.loadAccounts()
    } catch {
      accountsUnreadable = error.localizedDescription
      return
    }
    var saved: [UUID: AccountStatus] = [:]
    do {
      if let savedBoard = try BoardFile.load() {
        for status in savedBoard.accounts { saved[status.id] = status }
      }
    } catch {
      problem = error.localizedDescription
    }
    board.accounts = accounts.map {
      AccountStatus(account: $0, reading: saved[$0.id]?.reading, failure: saved[$0.id]?.failure)
    }
    let chosen = UserDefaults.standard.string(forKey: Self.menuBarAccountKey)
      .flatMap(UUID.init(uuidString:))
    menuBarAccountID = accounts.contains { $0.id == chosen } ? chosen : nil
  }

  /// Shows `board` without reading or writing any file or default, for snapshots and previews.
  init(showing board: Board) {
    self.board = board
    refreshInterval = .preset
  }

  func start() {
    // A Debug build has its own bundle id, so it would add a second login item.
    #if !DEBUG
      applyOpenAtLoginDefault()
    #endif
    Task { await refresh() }
    restartRefreshLoop()
  }

  func refresh() async {
    guard !isBusy, accountsUnreadable == nil else { return }
    isBusy = true
    defer { isBusy = false }

    let environment = await loadEnvironment()
    let homes = homes
    let accounts = board.accounts.map(\.account)
    await withTaskGroup(of: (UUID, Result<Reading, ReadFailure>).self) { group in
      for account in accounts {
        group.addTask {
          (account.id, await Self.read(account, home: homes.home(of: account), environment))
        }
      }
      // Each dial takes its result as its read ends, so one slow CLI holds back no other dial.
      for await (id, result) in group {
        guard let index = board.accounts.firstIndex(where: { $0.id == id }) else { continue }
        switch result {
        case .success(let reading):
          board.accounts[index].reading = reading
          board.accounts[index].failure = nil
        case .failure(let reason):
          board.accounts[index].failure = reason
        }
      }
    }
    saveBoard()
    // The wait is measured from this read, which may have found an earlier reset.
    restartRefreshLoop()
  }

  /// For the widget's refresh button, which must not return until fresh numbers are saved. A
  /// read already running will save them, so clicks during it don't read again.
  func refreshOrWait() async throws {
    guard isBusy else { return await refresh() }
    while isBusy { try await Task.sleep(for: .milliseconds(200)) }
  }

  func addAccount(provider: Provider) {
    guard accountsUnreadable == nil else { return }
    do {
      let account = try homes.createAccount(
        provider: provider, existing: board.accounts.map(\.account))
      try homes.saveAccounts(board.accounts.map(\.account) + [account])
      board.accounts.append(AccountStatus(account: account, reading: nil, failure: nil))
      saveBoard()
      openLogin(for: account)
    } catch {
      problem = error.localizedDescription
    }
  }

  /// Saves the name the user typed for `account`. Blank clears it, so the email's name shows.
  func rename(_ account: Account, to name: String) {
    guard let index = board.accounts.firstIndex(where: { $0.id == account.id }) else { return }
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    var renamed = account
    renamed.name = trimmed.isEmpty ? nil : trimmed
    do {
      try homes.saveAccounts(board.accounts.map { $0.id == account.id ? renamed : $0.account })
      board.accounts[index].account = renamed
      saveBoard()
    } catch {
      problem = error.localizedDescription
    }
  }

  func signIn(_ account: Account) {
    do {
      try homes.writeLoginCommand(for: account)
      openLogin(for: account)
    } catch {
      problem = error.localizedDescription
    }
  }

  func remove(_ account: Account) async {
    guard !isBusy else {
      problem = "A refresh or removal is running. Remove \(account.folder) again once it ends."
      return
    }
    isBusy = true
    defer { isBusy = false }
    do {
      let env = try await loadEnvironment().get()
      try await homes.removeAccount(account, env: env)
      let remaining = board.accounts.filter { $0.id != account.id }
      try homes.saveAccounts(remaining.map(\.account))
      board.accounts = remaining
      if menuBarAccountID == account.id { menuBarAccountID = nil }
      saveBoard()
    } catch {
      problem = "Could not remove ~/.halfspent/\(account.folder): \(error.localizedDescription)"
    }
  }

  /// Whether macOS opens the app at login. macOS keeps this, under Login Items, so it is read
  /// fresh each time rather than saved here.
  var opensAtLogin: Bool { SMAppService.mainApp.status == .enabled }

  /// Turns Open at Login on at the first launch only, so turning it off later lasts.
  private func applyOpenAtLoginDefault() {
    guard !UserDefaults.standard.bool(forKey: Self.loginDefaultAppliedKey) else { return }
    do {
      try SMAppService.mainApp.register()
      UserDefaults.standard.set(true, forKey: Self.loginDefaultAppliedKey)
    } catch {
      problem = "Could not turn on Open at Login: \(error.localizedDescription)"
    }
  }

  func setOpensAtLogin(_ open: Bool) {
    do {
      if open {
        try SMAppService.mainApp.register()
      } else {
        try SMAppService.mainApp.unregister()
      }
    } catch {
      problem = "Could not change Open at Login: \(error.localizedDescription)"
      return
    }
    if SMAppService.mainApp.status == .requiresApproval {
      problem = "Allow \(appName) under Login Items in System Settings to open it at login."
      SMAppService.openSystemSettingsLoginItems()
    }
  }

  func showInFinder(_ account: Account) {
    let home = homes.home(of: account)
    guard FileManager.default.fileExists(atPath: home.path) else {
      problem = "\(home.path) doesn’t exist."
      return
    }
    NSWorkspace.shared.activateFileViewerSelecting([home])
  }

  private func openLogin(for account: Account) {
    let loginCommand = homes.loginCommand(of: account)
    guard NSWorkspace.shared.open(loginCommand) else {
      problem = "Could not open \(loginCommand.path) in Terminal."
      return
    }
  }

  private func saveBoard() {
    do {
      try BoardFile.save(board)
      WidgetCenter.shared.reloadAllTimelines()
    } catch {
      problem = error.localizedDescription
    }
  }

  /// Runs the login shell on the first refresh, and again only while it keeps failing.
  private func loadEnvironment() async -> Result<CLIEnvironment, ReadFailure> {
    if let environment { return .success(environment) }
    do {
      let loaded = try await CLIEnvironment.fromLoginShell()
      environment = loaded
      return .success(loaded)
    } catch {
      return .failure(error)
    }
  }

  private func restartRefreshLoop() {
    refreshLoop?.cancel()
    refreshLoop = Task { [weak self] in
      while let wait = self?.untilNextRefresh(), (try? await Task.sleep(for: wait)) != nil {
        // Unstructured so that cancelling the loop, as each refresh and interval change does,
        // doesn't cancel the reads of a refresh already in flight.
        await Task { [weak self] in await self?.refresh() }.value
      }
    }
  }

  private func untilNextRefresh() -> Duration {
    let now = Date.now
    return .seconds(
      board.nextRefresh(after: now, every: refreshInterval.seconds).timeIntervalSince(now))
  }

  private nonisolated static func read(
    _ account: Account, home: URL, _ environment: Result<CLIEnvironment, ReadFailure>
  ) async -> Result<Reading, ReadFailure> {
    do {
      return .success(try await account.provider.read(home: home, env: environment.get()))
    } catch {
      return .failure(error)
    }
  }
}

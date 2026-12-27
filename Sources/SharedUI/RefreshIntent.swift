import AppIntents

/// The widget's refresh button. The widget's sandbox can't run the CLIs, so `openAppWhenRun` moves
/// this into the app's process, where `action` is set. WidgetKit reloads the widget when
/// `perform` returns, outside its daily budget, so it waits for the fresh numbers to be saved.
struct RefreshIntent: AppIntent {
  static let title: LocalizedStringResource = "Refresh HalfSpent"
  static let openAppWhenRun = true

  @MainActor static var action: (@MainActor () async throws -> Void)?

  struct NotInTheApp: Error {}

  @MainActor func perform() async throws -> some IntentResult {
    guard let action = Self.action else { throw NotInTheApp() }
    try await action()
    return .result()
  }
}

import SwiftUI
import UsageCore

/// How a surface reveals its figures: with `shown` false the ticks and rings stand at zero and
/// the percents read 0, and flipping it to true sweeps and rolls them with `animation`. The menu
/// does this on each opening, one dial after another. The widget never does, so the default
/// shows all.
struct UsageReveal {
  var shown = true
  var animation: Animation?
}

extension EnvironmentValues {
  @Entry var usageReveal = UsageReveal()
}

/// The name people see. project.yml sets the same name as the bundle's display name.
let appName = "HalfSpent"

func usageStyle(_ usedPercent: Double) -> AnyShapeStyle {
  switch UsageLevel(usedPercent: usedPercent) {
  case .normal: AnyShapeStyle(.primary)
  case .warning: AnyShapeStyle(.orange)
  case .critical: AnyShapeStyle(.red)
  }
}

/// "31%", the figure as the dials round it; "—" when there is none.
func percentText(_ usedPercent: Double?) -> String {
  usedPercent.map { "\(wholePercent($0))%" } ?? "—"
}

func wholePercent(_ usedPercent: Double) -> Int {
  Int(usedPercent.rounded())
}

/// "7 days: 31% used, resets Thu 2:37 AM", the tooltip on a dial and each subdial. A scoped limit
/// says what it covers first: "Fable, 7 days: 8% used, …".
func windowHelp(_ window: UsageWindow, now: Date, calendar: Calendar, locale: Locale) -> String {
  let name = [window.model, window.lengthCaption].compactMap(\.self).joined(separator: ", ")
  guard let used = window.usedPercent(at: now) else { return "\(name): reset since this reading" }
  guard let resetsAt = window.resetsAt else {
    return "\(name): \(percentText(used)) used, starts with the next request"
  }
  let resets = ShortTime.text(resetsAt, now: now, calendar: calendar, locale: locale)
  return "\(name): \(percentText(used)) used, resets \(resets)"
}

func providerGroups(_ board: Board) -> [(provider: Provider, statuses: [AccountStatus])] {
  Provider.allCases.map { provider in
    (provider, board.accounts.filter { $0.account.provider == provider })
  }.filter { !$0.statuses.isEmpty }
}

/// A system relative style, because the widget keeps it current between timeline reloads.
struct UpdatedText: View {
  let updatedAt: Date

  var body: some View {
    Text("Updated \(Text(.currentDate, format: .reference(to: updatedAt)))")
  }
}

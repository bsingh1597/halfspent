import SwiftUI
import UsageCore

@main
struct HalfSpentApp: App {
  @State private var model: BoardModel

  init() {
    let model = BoardModel()
    model.start()
    RefreshIntent.action = { try await model.refreshOrWait() }
    _model = State(initialValue: model)
  }

  var body: some Scene {
    MenuBarExtra {
      MenuWindow(model: model, revealsOnOpen: true)
    } label: {
      MenuBarLabel(
        figure: model.menuBarAccountID.map {
          percentText(model.board.leadPercent(of: $0, at: .now))
        })
    }
    .menuBarExtraStyle(.window)
  }
}

struct MenuBarLabel: View {
  /// The chosen account's dial figure. Nil when no account is chosen, so only the icon shows.
  let figure: String?

  var body: some View {
    Image(systemName: "gauge.with.dots.needle.50percent")
    if let figure {
      Text(figure).monospacedDigit()
    }
  }
}

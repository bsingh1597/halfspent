import Foundation

enum RefreshInterval: Int, CaseIterable {
  case oneMinute = 1
  case fiveMinutes = 5
  case fifteenMinutes = 15
  case thirtyMinutes = 30

  /// Selected until the user picks another under Refresh Every.
  static let preset = RefreshInterval.fiveMinutes

  var seconds: TimeInterval { TimeInterval(rawValue * 60) }
  var label: String { "\(rawValue) min" }
}

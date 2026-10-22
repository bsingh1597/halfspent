import Foundation
import UsageCore

enum Fixture {
  static func text(_ name: String) throws -> String {
    let root = URL(filePath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()
    return try String(contentsOf: root.appending(components: "Fixtures", name), encoding: .utf8)
  }

  static func lines(_ name: String) throws -> [String] {
    try text(name).split(whereSeparator: \.isNewline).map(String.init)
  }
}

func utc(_ iso8601: String) throws -> Date {
  try Date(iso8601, strategy: .iso8601)
}

func failedMessage(_ failure: ReadFailure?) -> String? {
  guard case .failed(let message) = failure else { return nil }
  return message
}

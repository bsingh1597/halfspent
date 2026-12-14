import Foundation

public enum ClaudeUsageParser {
  /// The signed-in email from `claude auth status --json`, which exits 1 but still prints JSON
  /// when signed out.
  public static func email(fromAuthStatus output: String) throws(ReadFailure) -> String {
    struct AuthStatus: Decodable {
      let loggedIn: Bool
      let email: String?
    }
    let status = try decodeJSON(AuthStatus.self, from: output, command: "claude auth status --json")
    guard status.loggedIn else { throw .notSignedIn }
    guard let email = status.email else {
      throw .failed(
        "claude auth status --json reports a login without an email: \(excerpt(output))")
    }
    return email
  }

  static let usageCommand = "claude -p /usage"

  /// One window per row of the `usage_report` that `/usage` attaches to its message in
  /// `--output-format stream-json --verbose`, in the server's order. The text `/usage` prints for
  /// people is never read: its wording changes between Claude Code releases.
  public static func windows(fromUsageStream output: String) throws(ReadFailure) -> [UsageWindow] {
    var messages: [StreamMessage] = []
    for line in output.split(whereSeparator: \.isNewline) {
      messages.append(try decodeJSON(StreamMessage.self, from: String(line), command: usageCommand))
    }
    guard let closing = messages.last(where: { $0.type == "result" }),
      let printed = closing.result
    else { throw .failed("\(usageCommand) ended without a result: \(excerpt(output))") }
    guard closing.isError != true else {
      throw .failed("\(usageCommand) reported an error: \(printed)")
    }
    guard let report = messages.compactMap(\.usageReport).last else {
      throw .failed("\(usageCommand) sent no usage report: \(excerpt(printed))")
    }
    guard let rateLimits = report.rateLimits else {
      throw .failed(
        "\(usageCommand) sent no rate limits, so Claude Code could not fetch them for this login: "
          + excerpt(printed))
    }
    var windows: [UsageWindow] = []
    for limit in rateLimits.limits {
      windows.append(try window(of: limit))
    }
    guard !windows.isEmpty else { throw .failed("\(usageCommand) reported no limits") }
    return windows
  }

  private static func window(of limit: Limit) throws(ReadFailure) -> UsageWindow {
    guard limit.resetsAt != nil || limit.percent == 0 else {
      throw .failed(
        "\(usageCommand) reports \(limit.kind) at \(limit.percent)% with no reset time")
    }
    var covers: String?
    if let scope = limit.scope {
      guard let named = scope.model ?? scope.surface else {
        throw .failed("\(usageCommand) reports a \(limit.kind) limit scoped to nothing it names")
      }
      covers = named.displayName
    }
    return UsageWindow(
      title: limit.kind, model: covers, usedPercent: limit.percent, resetsAt: limit.resetsAt,
      duration: duration(ofGroup: limit.group))
  }

  /// A window's length, by the server's row group. The report says when a window resets but not
  /// how long it is. These lengths come from Anthropic's documentation, read 2026-10-21:
  ///
  /// | Group   | Length  | Source                                                                                     |
  /// |---------|---------|--------------------------------------------------------------------------------------------|
  /// | session | 5 hours | https://claude.com/pricing: "usage limits that reset on a rolling five-hour session window"  |
  /// | weekly  | 7 days  | https://support.claude.com/en/articles/11647753-understanding-claude-code-usage-limits:     |
  /// |         |         | "weekly limits that reset once every week"                                                 |
  ///
  /// Any other group has no documented length.
  static func duration(ofGroup group: String) -> TimeInterval? {
    switch group {
    case "session": 5 * 60 * 60
    case "weekly": 7 * 24 * 60 * 60
    default: nil
    }
  }

  /// One line of the stream. Only `/usage`'s own message carries `usage_report`, and only the
  /// closing `result` message carries `is_error` and `result`.
  private struct StreamMessage: Decodable {
    let type: String
    let usageReport: UsageReport?
    let isError: Bool?
    let result: String?

    enum CodingKeys: String, CodingKey {
      case type, result
      case usageReport = "usage_report"
      case isError = "is_error"
    }
  }

  private struct UsageReport: Decodable {
    /// Null when Claude Code could not fetch the plan's limits.
    let rateLimits: RateLimits?

    enum CodingKeys: String, CodingKey {
      case rateLimits = "rate_limits"
    }
  }

  private struct RateLimits: Decodable {
    let limits: [Limit]
  }

  /// Claude Code's schema: `kind` is "the server's meter kind, e.g. 'session', 'weekly_all' or
  /// 'weekly_scoped'. Classify a row on this, never on a label." `group` is "the server's row
  /// group, e.g. 'session' or 'weekly'".
  private struct Limit: Decodable {
    let kind: String
    let group: String
    let percent: Double
    let resetsAt: Date?
    let scope: Scope?

    enum CodingKeys: String, CodingKey {
      case kind, group, percent, scope
      case resetsAt = "resets_at"
    }
  }

  /// "What a scoped row is for, a model or a surface, with the server's display label."
  private struct Scope: Decodable {
    let model: Named?
    let surface: Named?
  }

  private struct Named: Decodable {
    let displayName: String

    enum CodingKeys: String, CodingKey {
      case displayName = "display_name"
    }
  }
}

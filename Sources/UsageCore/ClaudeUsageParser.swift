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
    var report: UsageReport?
    for line in output.split(separator: "\n") {
      switch try decodeJSON(StreamLine.self, from: String(line), command: usageCommand) {
      case .usageReport(let found): report = found
      case .error(let reason): throw .failed("\(usageCommand) reported an error: \(reason)")
      case .other: continue
      }
    }
    guard let report else {
      throw .failed(
        "\(usageCommand) sent no usage report, which Claude Code attaches only for a claude.ai "
          + "login on a subscription plan")
    }
    guard let limits = report.rateLimits?.limits else {
      throw .failed(
        "\(usageCommand) sent no limit rows: Claude Code could not get the plan's usage")
    }
    let windows = try limits.map(window(of:))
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
      switch (scope.model, scope.surface) {
      case (let named?, nil), (nil, let named?): covers = named.displayName
      default:
        throw .failed(
          "\(usageCommand) reports a \(limit.kind) limit scoped to neither one model nor one surface"
        )
      }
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

  /// A line of the stream, by what the read needs from it. Per `SDKResultMessage`, a `success`
  /// result carries `result` and every other result carries `errors`.
  private enum StreamLine: Decodable {
    case usageReport(UsageReport)
    case error(String)
    case other

    enum CodingKeys: String, CodingKey {
      case type, subtype, result, errors
      case usageReport = "usage_report"
      case isError = "is_error"
    }

    init(from decoder: any Decoder) throws {
      let line = try decoder.container(keyedBy: CodingKeys.self)
      if line.contains(.usageReport) {
        self = .usageReport(try line.decode(UsageReport.self, forKey: .usageReport))
      } else if try line.decode(String.self, forKey: .type) == "result",
        try line.decode(Bool.self, forKey: .isError)
      {
        if try line.decode(String.self, forKey: .subtype) == "success" {
          self = .error(try line.decode(String.self, forKey: .result))
        } else {
          self = .error(try line.decode([String].self, forKey: .errors).joined(separator: "; "))
        }
      } else {
        self = .other
      }
    }
  }

  /// `SDKUsageReport` in the Agent SDK TypeScript reference
  /// (https://code.claude.com/docs/en/agent-sdk/typescript), which calls the type experimental.
  private struct UsageReport: Decodable {
    /// Null when Claude Code could not get the plan's usage.
    let rateLimits: RateLimits?

    enum CodingKeys: String, CodingKey {
      case rateLimits = "rate_limits"
    }
  }

  private struct RateLimits: Decodable {
    /// Null when Claude Code has no rows to report.
    let limits: [Limit]?
  }

  /// One meter. `kind` is "the server's meter kind, such as `session`, `weekly_all`, or
  /// `weekly_scoped`. Classify a row on this, never on a label". `group` is "the server's row
  /// group, such as `session` or `weekly`".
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

    /// `resets_at` is required but may be null, which synthesized decoding cannot tell from a
    /// missing key. `scope` is optional.
    init(from decoder: any Decoder) throws {
      let row = try decoder.container(keyedBy: CodingKeys.self)
      kind = try row.decode(String.self, forKey: .kind)
      group = try row.decode(String.self, forKey: .group)
      percent = try row.decode(Double.self, forKey: .percent)
      resetsAt = try row.decode(Date?.self, forKey: .resetsAt)
      scope = try row.decodeIfPresent(Scope.self, forKey: .scope)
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

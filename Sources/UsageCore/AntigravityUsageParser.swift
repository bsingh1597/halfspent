import Foundation

public enum AntigravityUsageParser {
  /// The signed-in email from `agy login --status`, which exits 0 when signed in and 1 when not.
  /// The line it prints is text for people, but agy offers no structured form of it (agy 1.6.7,
  /// read 2026-12-31), so any other wording fails the read.
  static func email(fromLoginStatus output: CLIOutput) throws(ReadFailure) -> String {
    guard output.status != 1 else { throw .notSignedIn }
    guard output.status == 0,
      let match = output.stdout.prefixMatch(of: /Signed in as (\S+@\S+) \(/)
    else {
      throw .failed(
        "agy login --status exited with status \(output.status) and unexpected output: "
          + excerpt(output.stdout + "\n" + output.stderr))
    }
    return String(match.1)
  }

  static let usageCommand = "agy usage --json"

  /// One window per bucket of `agy usage --json`, in the server's order. Every bucket belongs to
  /// a group of models, so every window is scoped.
  public static func windows(fromUsage output: String) throws(ReadFailure) -> [UsageWindow] {
    let report = try decodeJSON(UsageReport.self, from: output, command: usageCommand)
    guard report.status == "SUCCESS", let groups = report.command?.data.groups else {
      throw .failed("\(usageCommand) reported status \(report.status): \(excerpt(output))")
    }
    var windows: [UsageWindow] = []
    for group in groups {
      for bucket in group.buckets { windows.append(try window(of: bucket, in: group)) }
    }
    guard !windows.isEmpty else { throw .failed("\(usageCommand) reported no limits") }
    return windows
  }

  private static func window(of bucket: Bucket, in group: Group) throws(ReadFailure)
    -> UsageWindow
  {
    let usedPercent = (1 - bucket.remainingFraction) * 100
    guard bucket.resetTime != nil || usedPercent == 0 else {
      throw .failed("\(usageCommand) reports \(bucket.id) at \(usedPercent)% with no reset time")
    }
    return UsageWindow(
      title: bucket.id, model: group.name, usedPercent: usedPercent, resetsAt: bucket.resetTime,
      duration: duration(ofWindow: bucket.window))
  }

  /// A window's length, by the CLI's own name for it. The usage report describes both: "Within
  /// each group, models share a weekly limit and a 5-hour limit" (`data.description`, agy 1.6.7,
  /// read 2026-12-31). Any other window has no documented length.
  static func duration(ofWindow window: String) -> TimeInterval? {
    switch window {
    case "5h": 5 * 60 * 60
    case "weekly": 7 * 24 * 60 * 60
    default: nil
    }
  }

  private struct UsageReport: Decodable {
    let status: String
    let command: Command?
  }

  private struct Command: Decodable {
    let data: UsageData
  }

  private struct UsageData: Decodable {
    let groups: [Group]
  }

  private struct Group: Decodable {
    let name: String
    let buckets: [Bucket]
  }

  private struct Bucket: Decodable {
    let id: String
    let window: String
    /// agy leaves this out when it doesn't know the quota, which fails the read.
    let remainingFraction: Double
    /// Missing while nobody has used the limit.
    let resetTime: Date?

    enum CodingKeys: String, CodingKey {
      case id, window
      case remainingFraction = "remaining_fraction"
      case resetTime = "reset_time"
    }
  }
}

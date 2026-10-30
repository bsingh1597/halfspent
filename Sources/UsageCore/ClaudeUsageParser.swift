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

  public static func result(fromUsageOutput output: String) throws(ReadFailure) -> String {
    struct UsageOutput: Decodable {
      let isError: Bool
      let result: String
      enum CodingKeys: String, CodingKey {
        case isError = "is_error"
        case result
      }
    }
    let usage = try decodeJSON(UsageOutput.self, from: output, command: "claude -p /usage")
    guard !usage.isError else {
      throw .failed("claude -p /usage reported an error: \(usage.result)")
    }
    return usage.result
  }

  public static func windows(from result: String, now: Date) throws(ReadFailure) -> [UsageWindow] {
    let usageLine = /^(.+): (\d+(?:\.\d+)?)% used(?: · resets (.+) \((.+)\))?$/
    var windows: [UsageWindow] = []
    for rawLine in result.split(whereSeparator: \.isNewline) {
      let line = rawLine.trimmingCharacters(in: .whitespaces)
      guard line.contains("% used") else { continue }
      guard let match = line.wholeMatch(of: usageLine) else {
        throw .failed("Unreadable Claude usage line: \(line)")
      }
      let (_, label, percentText, resetText, zoneText) = match.output
      guard let percent = Double(percentText) else {
        throw .failed("Unreadable percent in Claude usage line: \(line)")
      }
      guard resetText != nil || percent == 0 else {
        throw .failed("Claude usage line has usage but no reset time: \(line)")
      }
      var resetsAt: Date?
      if let resetText, let zoneText {
        guard let timeZone = TimeZone(identifier: String(zoneText)) else {
          throw .failed("Unknown time zone in Claude usage line: \(line)")
        }
        guard let date = resetDate(String(resetText), in: timeZone, nearest: now) else {
          throw .failed("Unreadable reset time in Claude usage line: \(line)")
        }
        resetsAt = date
      }
      let (model, duration) = kind(ofLabel: String(label))
      windows.append(
        UsageWindow(
          title: String(label), model: model, usedPercent: percent, resetsAt: resetsAt,
          duration: duration))
    }
    guard !windows.isEmpty else {
      throw .failed("Claude /usage printed no usage lines: \(excerpt(result))")
    }
    return windows
  }

  /// The model a line's limit covers, and the window's length. `/usage` prints when a window
  /// resets but not how long it is. These lengths come from Anthropic's documentation, read
  /// 2026-10-21:
  ///
  /// | Label                       | Length  | Source                                                                                        |
  /// |-----------------------------|---------|-----------------------------------------------------------------------------------------------|
  /// | Current session             | 5 hours | https://claude.com/pricing: "usage limits that reset on a rolling five-hour session window"     |
  /// | Current week (all models)   | 7 days  | https://support.claude.com/en/articles/11647753-understanding-claude-code-usage-limits:        |
  /// | Current week (<model>)      | 7 days  | "weekly limits that reset once every week"; a model's line prints the all-models reset time   |
  ///
  /// Any other label has no documented length.
  static func kind(ofLabel label: String) -> (model: String?, duration: TimeInterval?) {
    if label == "Current session" { return (nil, 5 * 60 * 60) }
    guard let scope = label.wholeMatch(of: /Current week \((.+)\)/)?.output.1 else {
      return (nil, nil)
    }
    return (scope == "all models" ? nil : String(scope), 7 * 24 * 60 * 60)
  }

  /// Accepts `MMM d 'at' h:mma` and `MMM d 'at' ha`. The CLI omits the year, so this picks the
  /// year that puts the date closest to `now`; a reset is always days away, never months.
  static func resetDate(_ text: String, in timeZone: TimeZone, nearest now: Date) -> Date? {
    let form = /([A-Z][a-z]{2}) (\d{1,2}) at (\d{1,2})(?::(\d{2}))?(am|pm)/
    guard let match = text.wholeMatch(of: form) else { return nil }
    let (_, monthText, dayText, hourText, minuteText, meridiem) = match.output

    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = Locale(identifier: "en_US_POSIX")
    calendar.timeZone = timeZone

    guard let monthIndex = calendar.shortMonthSymbols.firstIndex(of: String(monthText)),
      let day = Int(dayText),
      let hour12 = Int(hourText), (1...12).contains(hour12)
    else { return nil }
    let minute: Int
    if let minuteText {
      guard let parsed = Int(minuteText), (0...59).contains(parsed) else { return nil }
      minute = parsed
    } else {
      minute = 0
    }
    let month = monthIndex + 1
    let hour = hour12 % 12 + (meridiem == "pm" ? 12 : 0)

    let year = calendar.component(.year, from: now)
    let candidates = (year - 1...year + 1).compactMap { candidateYear -> Date? in
      let components = DateComponents(
        year: candidateYear, month: month, day: day, hour: hour, minute: minute)
      guard let date = calendar.date(from: components),
        calendar.component(.month, from: date) == month,
        calendar.component(.day, from: date) == day
      else { return nil }
      return date
    }
    return candidates.min { abs($0.timeIntervalSince(now)) < abs($1.timeIntervalSince(now)) }
  }
}

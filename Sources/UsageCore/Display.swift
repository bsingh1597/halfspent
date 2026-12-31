import Foundation

extension Board {
  /// The one name the UI shows for an account: the name the user gave it; otherwise its email's
  /// local part, with the domain's first label added when another account of the same provider
  /// that shows its email shares that local part ("jordan@acme"); before any read, the
  /// provider and folder number ("Claude 1"). Providers sit in separate sections, so the same
  /// email under Claude and Codex needs no telling apart.
  public func displayName(of status: AccountStatus) -> String {
    if let name = status.account.name { return name }
    guard let email = status.reading?.email else {
      return "\(status.account.provider.displayName) \(status.account.number)"
    }
    let local = localPart(email)
    let shared = accounts.contains { other in
      other.id != status.id && other.account.provider == status.account.provider
        && other.account.name == nil
        && other.reading.map { localPart($0.email) == local } == true
    }
    guard shared, let domain = email.split(separator: "@").last?.split(separator: ".").first
    else { return local }
    return "\(local)@\(domain)"
  }
}

private func localPart(_ email: String) -> String {
  String(email.prefix { $0 != "@" })
}

extension AccountStatus {
  public enum Display: Hashable, Sendable {
    case notReadYet
    case notSignedIn
    /// The latest read failed and no earlier read succeeded.
    case unreadable(reason: String)
    /// `failure` is why the latest read failed, when `reading` is an older one.
    case usage(Reading, failure: String?)
  }

  public var display: Display {
    switch (failure, reading) {
    case (.notSignedIn?, _): .notSignedIn
    case (.failed(let reason)?, nil): .unreadable(reason: reason)
    case (.failed(let reason)?, let reading?): .usage(reading, failure: reason)
    case (nil, let reading?): .usage(reading, failure: nil)
    case (nil, nil): .notReadYet
    }
  }
}

extension UsageWindow {
  /// Nil once the window has reset, since the reading no longer says how much of the new window
  /// is used. A window that hasn't started has nothing to reset.
  public func usedPercent(at now: Date) -> Double? {
    guard let resetsAt else { return usedPercent }
    return resetsAt > now ? usedPercent : nil
  }

  /// What a dial prints for the time left: "47m", "3h 20m" or "2d 9h", to the minute and
  /// rounded up so a window about to reset never reads "0m"; "reset" once it has reset; "idle"
  /// while it hasn't started.
  public func timeLeft(at now: Date) -> String {
    guard let resetsAt else { return "idle" }
    let seconds = resetsAt.timeIntervalSince(now)
    guard seconds > 0 else { return "reset" }
    let minutes = Int((seconds / 60).rounded(.up))
    let (days, hours) = (minutes / (24 * 60), minutes / 60 % 24)
    if days > 0 { return hours > 0 ? "\(days)d \(hours)h" : "\(days)d" }
    if minutes >= 60 { return minutes % 60 > 0 ? "\(hours)h \(minutes % 60)m" : "\(hours)h" }
    return "\(minutes)m"
  }

  /// The caption under a dial's main figure: its length spelled out ("7 days", "5 hours"),
  /// otherwise its title.
  public var lengthCaption: String {
    length(.wide) ?? title
  }

  /// The same without the room to spell it out: "7d", "5h".
  fileprivate var shortLengthCaption: String {
    length(.narrow) ?? title
  }

  private func length(_ width: Duration.UnitsFormatStyle.UnitWidth) -> String? {
    duration.map {
      Duration.seconds($0).formatted(.units(allowed: [.days, .hours, .minutes], width: width))
    }
  }
}

/// How one account's dial shows its reading: `main` around the bezel, every other window in a
/// subdial.
public struct DialLayout: Hashable, Sendable {
  public struct Subdial: Hashable, Sendable {
    public let window: UsageWindow
    public let label: String
    /// True on the first subdial of a scope that has several, other than the main window's.
    /// Their labels are lengths, so a hairline before this one tells the scopes apart.
    public let startsScope: Bool
  }

  public let main: UsageWindow
  public let subdials: [Subdial]

  /// What each side of the hairlines covers, one line a side in the dial's order, with the same
  /// "|" before each side that follows a hairline: "Gemini Models", "| Claude and GPT models".
  /// `unscoped` names a side every model draws on. Nil for a dial without a hairline.
  public func legend(unscoped: String) -> [String]? {
    let started = subdials.filter(\.startsScope).map { "| \($0.window.model ?? unscoped)" }
    guard !started.isEmpty else { return nil }
    return [main.model ?? unscoped] + started
  }
}

extension Reading {
  /// The window a compact dial leads with: the live window nearest its limit, or the main one
  /// once every window has reset since this reading.
  public func compactLead(at now: Date) -> UsageWindow? {
    windows.filter { $0.usedPercent(at: now) != nil }.max { $0.usedPercent < $1.usedPercent }
      ?? mainWindow
  }

  /// The longest limit every model draws on leads, Claude's and Codex's week. Without one, the
  /// longest window leads. The other windows keep their order as subdials.
  public var dialLayout: DialLayout? {
    guard let main = mainWindow else { return nil }
    var startedScopes: Set<String?> = [main.model]
    let subdials = windows.filter { $0 != main }.map { window in
      DialLayout.Subdial(
        window: window, label: shortLabel(of: window),
        startsScope: !isAloneInItsScope(window) && startedScopes.insert(window.model).inserted)
    }
    return DialLayout(main: main, subdials: subdials)
  }

  /// The small label of a window: its scope ("Fable") when it is the only window of a scope other
  /// than the main window's, otherwise its length ("5h", "7d"), otherwise its title.
  public func shortLabel(of window: UsageWindow) -> String {
    if let scope = window.model, scope != mainWindow?.model, isAloneInItsScope(window) {
      return scope
    }
    return window.shortLengthCaption
  }

  private var mainWindow: UsageWindow? {
    let longer = { (a: UsageWindow, b: UsageWindow) in (a.duration ?? 0) < (b.duration ?? 0) }
    return windows.filter { $0.model == nil }.max(by: longer) ?? windows.max(by: longer)
  }

  private func isAloneInItsScope(_ window: UsageWindow) -> Bool {
    windows.count { $0.model == window.model } == 1
  }
}

public enum BalancedRows {
  /// Row lengths for `count` items at most `maxPerRow` to a row, as even as possible with the
  /// longer rows first: 4 in rows of 3 is [2, 2], 5 is [3, 2], so no row strands one item.
  public static func lengths(count: Int, maxPerRow: Int) -> [Int] {
    guard count > 0, maxPerRow > 0 else { return [] }
    let rows = (count + maxPerRow - 1) / maxPerRow
    return (0..<rows).map { count / rows + ($0 < count % rows ? 1 : 0) }
  }
}

extension Board {
  /// When the oldest reading the latest refresh confirmed was fetched. Accounts whose latest read
  /// failed show their own age instead.
  public var updatedAt: Date? {
    accounts.filter { $0.failure == nil }.compactMap(\.reading?.fetchedAt).min()
  }

  /// The big number on the dial of account `id`, its main window's percent, which the menu bar
  /// shows for the account the user chose. Nil when the account is gone, needs signing in, has
  /// no reading, or that window has reset since.
  public func leadPercent(of id: UUID, at now: Date) -> Double? {
    guard let status = accounts.first(where: { $0.id == id }),
      case .usage(let reading, _) = status.display
    else { return nil }
    return reading.dialLayout?.main.usedPercent(at: now)
  }

  /// Each moment after `now` when a window resets and must be drawn as "—".
  public func resetTimes(after now: Date) -> [Date] {
    Set(accounts.compactMap(\.reading).flatMap(\.windows).compactMap(\.resetsAt))
      .filter { $0 > now }
      .sorted()
  }

  /// When a widget redraws: often for the first hour, hourly up to 6 hours in case a reload is
  /// late, and at each reset in that span. Each date costs a timeline entry, and WidgetKit leaves
  /// a widget blank when it refuses an oversized timeline, so this stays short.
  public func redrawDates(from now: Date) -> [Date] {
    let hour: TimeInterval = 60 * 60
    let end = now.addingTimeInterval(6 * hour)
    let firstHour = stride(from: now, to: now.addingTimeInterval(hour), by: hour / 6)
    let hourly = stride(from: now.addingTimeInterval(hour), to: end, by: hour)
    return Set(firstHour).union(hourly).union(resetTimes(after: now).filter { $0 < end }).sorted()
  }

  /// When to read every account again: `interval` after `now`, or at the first reset before
  /// then, so no surface keeps showing a window that has reset.
  public func nextRefresh(after now: Date, every interval: TimeInterval) -> Date {
    min(now.addingTimeInterval(interval), resetTimes(after: now).first ?? .distantFuture)
  }
}

public enum ShortTime {
  /// "6:40 PM" on `now`'s day, "Thu 3 AM" on another day. A 12-hour clock drops ":00", a 24-hour
  /// clock keeps it, since "03" alone doesn't read as a time. The time is rounded to the nearest
  /// minute, because Claude stamps a reset up to a second either side of the minute it falls on.
  public static func text(_ date: Date, now: Date, calendar: Calendar, locale: Locale) -> String {
    let date = Date(
      timeIntervalSinceReferenceDate: (date.timeIntervalSinceReferenceDate / 60).rounded() * 60)
    let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
    let twelveHour = [.oneToTwelve, .zeroToEleven].contains(locale.hourCycle)
    let time =
      twelveHour && calendar.component(.minute, from: date) == 0
      ? style.hour() : style.hour().minute()
    if calendar.isDate(date, inSameDayAs: now) { return date.formatted(time) }
    return date.formatted(time.weekday(.abbreviated))
  }
}

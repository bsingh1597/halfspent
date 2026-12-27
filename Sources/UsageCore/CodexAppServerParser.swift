import Foundation

public enum CodexAppServerParser {
  static let accountRequestID = 2
  static let rateLimitsRequestID = 3

  public static let requestLines = [
    #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"halfspent","version":"1"}}}"#,
    #"{"jsonrpc":"2.0","method":"initialized"}"#,
    #"{"jsonrpc":"2.0","id":2,"method":"account/read","params":{}}"#,
    #"{"jsonrpc":"2.0","id":3,"method":"account/rateLimits/read","params":null}"#,
  ]

  public static func hasAllResponses(_ lines: [String]) -> Bool {
    let ids = Set(lines.compactMap(responseID(of:)))
    return ids.isSuperset(of: [accountRequestID, rateLimitsRequestID])
  }

  public static func reading(from lines: [String], now: Date) throws(ReadFailure) -> Reading {
    var responses: [Int: String] = [:]
    for line in lines where !line.isEmpty {
      let envelope = try decodeJSON(Envelope.self, from: line, command: "codex app-server")
      if let id = envelope.responseID { responses[id] = line }
    }

    let accountResult = try result(
      AccountReadResult.self, id: accountRequestID, method: "account/read", in: responses)
    guard let account = accountResult.account else { throw .notSignedIn }
    guard let email = account.email else {
      throw .failed("codex account/read returned a \(account.type) login without an email")
    }

    let limitsResult = try result(
      RateLimitsResult.self, id: rateLimitsRequestID, method: "account/rateLimits/read",
      in: responses)
    let windows = limitsResult.rateLimitsByLimitId
      .sorted { $0.key < $1.key }
      .flatMap { limitID, limit in
        [limit.primary, limit.secondary].compactMap { $0 }.map { window in
          UsageWindow(
            title: limitID, model: limit.limitName, usedPercent: window.usedPercent,
            resetsAt: Date(timeIntervalSince1970: window.resetsAt),
            duration: TimeInterval(window.windowDurationMins) * 60)
        }
      }
    guard !windows.isEmpty else {
      throw .failed("codex account/rateLimits/read returned no limit windows")
    }
    return Reading(email: email, windows: windows, fetchedAt: now)
  }

  private static func responseID(of line: String) -> Int? {
    (try? JSONDecoder().decode(Envelope.self, from: Data(line.utf8)))?.responseID
  }

  private static func result<Result: Decodable>(
    _ type: Result.Type, id: Int, method: String, in responses: [Int: String]
  ) throws(ReadFailure) -> Result {
    guard let line = responses[id] else {
      throw .failed("codex app-server sent no reply to \(method)")
    }
    let response = try decodeJSON(Response<Result>.self, from: line, command: "codex \(method)")
    if let error = response.error {
      throw .failed("codex \(method) failed: \(error.message)")
    }
    guard let result = response.result else {
      throw .failed("codex \(method) replied with neither a result nor an error: \(line)")
    }
    return result
  }

  private struct Envelope: Decodable {
    let id: Int?
    let method: String?

    /// The server numbers its own requests from the same ids as ours, so a line that names a
    /// method is never a reply, even when its id is 2 or 3.
    var responseID: Int? { method == nil ? id : nil }
  }

  private struct Response<Result: Decodable>: Decodable {
    let result: Result?
    let error: RPCError?
  }

  private struct RPCError: Decodable {
    let message: String
  }

  private struct AccountReadResult: Decodable {
    let account: CodexAccount?
  }

  private struct CodexAccount: Decodable {
    let type: String
    let email: String?
  }

  private struct RateLimitsResult: Decodable {
    let rateLimitsByLimitId: [String: RateLimit]
  }

  private struct RateLimit: Decodable {
    let limitName: String?
    let primary: RateWindow?
    let secondary: RateWindow?
  }

  private struct RateWindow: Decodable {
    let usedPercent: Double
    let windowDurationMins: Int
    let resetsAt: TimeInterval
  }
}

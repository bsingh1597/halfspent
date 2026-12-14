import Foundation

let excerptLineCount = 3

func excerpt(_ text: String) -> String {
  let lines = text.split(whereSeparator: \.isNewline)
    .map { $0.trimmingCharacters(in: .whitespaces) }
    .filter { !$0.isEmpty }
  guard !lines.isEmpty else { return "(no output)" }
  return lines.prefix(excerptLineCount).joined(separator: " | ")
}

func decodeJSON<Value: Decodable>(_ type: Value.Type, from output: String, command: String)
  throws(ReadFailure) -> Value
{
  do {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(type, from: Data(output.utf8))
  } catch {
    throw .failed("\(command) printed unexpected output (\(describe(error))): \(excerpt(output))")
  }
}

private func describe(_ error: any Error) -> String {
  guard let decodingError = error as? DecodingError else { return error.localizedDescription }
  switch decodingError {
  case .keyNotFound(let key, _):
    return "missing \(key.stringValue)"
  case .typeMismatch(_, let context), .valueNotFound(_, let context):
    return "wrong type at \(context.codingPath.map(\.stringValue).joined(separator: "."))"
  case .dataCorrupted(let context):
    return context.debugDescription
  @unknown default:
    return "\(decodingError)"
  }
}

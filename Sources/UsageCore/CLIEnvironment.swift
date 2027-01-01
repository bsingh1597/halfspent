import Foundation

/// The PATH every CLI is spawned with. A menu bar app launched from Finder lacks the user's
/// shell PATH, and `codex` is an nvm-installed node script that also needs `node` on it.
public struct CLIEnvironment: Sendable {
  public let searchPath: String
  /// The only part of the app's environment a CLI inherits. A variable such as
  /// ANTHROPIC_API_KEY, CLAUDE_CODE_OAUTH_TOKEN, or OPENAI_API_KEY would otherwise override the
  /// login in the account's folder, which alone must decide the account.
  let inherited: [String: String]

  static let inheritedNames: Set<String> = [
    "HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "LC_ALL", "LC_CTYPE", "SHELL",
    "__CF_USER_TEXT_ENCODING",
  ]

  public init(searchPath: String, appEnvironment: [String: String]) {
    self.searchPath = searchPath
    inherited = appEnvironment.filter { Self.inheritedNames.contains($0.key) }
  }

  /// Runs the user's login shell once and reads `$PATH` from between sentinels, since
  /// interactive startup files may print anything around it.
  public static func fromLoginShell() async throws(ReadFailure) -> CLIEnvironment {
    let environment = ProcessInfo.processInfo.environment
    guard let shell = environment["SHELL"] else {
      throw .failed("SHELL is not set, so the login shell PATH cannot be read")
    }
    let invocation = CLIInvocation(
      executable: URL(filePath: shell),
      arguments: ["-lic", #"printf '\#(pathBegin)%s\#(pathEnd)' "$PATH""#],
      environment: environment,
      directory: FileManager.default.homeDirectoryForCurrentUser)
    let output = try await CLIProcess.run(invocation)
    return CLIEnvironment(
      searchPath: try searchPath(fromShellOutput: output, of: invocation),
      appEnvironment: environment)
  }

  static let pathBegin = "__HALFSPENT_PATH_BEGIN__"
  static let pathEnd = "__HALFSPENT_PATH_END__"

  static func searchPath(fromShellOutput output: CLIOutput, of invocation: CLIInvocation)
    throws(ReadFailure) -> String
  {
    guard let begin = output.stdout.range(of: pathBegin),
      let end = output.stdout.range(of: pathEnd, range: begin.upperBound..<output.stdout.endIndex)
    else {
      throw .failed(
        "The login shell (\(invocation.executable.path) -lic) printed no PATH, exit status "
          + "\(output.status): \(excerpt(output.stderr))")
    }
    return String(output.stdout[begin.upperBound..<end.lowerBound])
  }

  func executable(named name: String) throws(ReadFailure) -> URL {
    for directory in searchPath.split(separator: ":") {
      let candidate = URL(filePath: String(directory)).appending(path: name)
      if FileManager.default.isExecutableFile(atPath: candidate.path) { return candidate }
    }
    throw .failed("\(name) is not on the login shell PATH (\(searchPath))")
  }

  func invocation(of cli: ProviderCLI, _ arguments: [String], home: URL) throws(ReadFailure)
    -> CLIInvocation
  {
    var environment = inherited
    environment.merge(cli.environment) { _, fixed in fixed }
    environment["PATH"] = searchPath
    environment[cli.homeVariable] = home.path
    return CLIInvocation(
      executable: try executable(named: cli.executableName),
      arguments: arguments,
      environment: environment,
      directory: home,
      sandboxProfile: cli.sandboxProfile)
  }
}

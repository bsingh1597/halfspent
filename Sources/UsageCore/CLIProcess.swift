import Foundation

struct CLIInvocation: Sendable {
  let executable: URL
  let arguments: [String]
  let environment: [String: String]
  let directory: URL
  /// A sandbox profile the run is confined to, for a CLI that has one.
  var sandboxProfile: String?

  var commandLine: String {
    ([executable.lastPathComponent] + arguments).joined(separator: " ")
  }
}

struct CLIOutput: Sendable {
  let status: Int32
  let stdout: String
  let stderr: String

  func requireStdout(of invocation: CLIInvocation) throws(ReadFailure) -> String {
    guard stdout.contains(where: { !$0.isWhitespace }) else {
      throw .failed(
        "\(invocation.commandLine) exited with status \(status) and no output: \(excerpt(stderr))")
    }
    return stdout
  }
}

enum CLIProcess {
  /// macOS's tool that starts a command confined to a sandbox profile.
  static let sandboxExec = URL(filePath: "/usr/bin/sandbox-exec")

  /// Every CLI run gets this long, so a hung CLI cannot stall the other accounts' reads.
  static let timeout: Duration = .seconds(30)

  /// Runs to exit. Stdin is /dev/null because `claude -p` otherwise waits to read a prompt from it.
  static func run(_ invocation: CLIInvocation, timeout: Duration = timeout)
    async throws(ReadFailure) -> CLIOutput
  {
    try await spawn(invocation, standardInput: FileHandle.nullDevice, timeout: timeout) {
      child throws(ReadFailure) in
      async let errorText = text(from: child.stderr)
      let outputText = await text(from: child.stdout)
      let status = try await child.exitStatus()
      return CLIOutput(status: status, stdout: outputText, stderr: await errorText)
    }
  }

  static func converse(
    _ invocation: CLIInvocation, sending input: [String],
    until isComplete: @escaping @Sendable ([String]) -> Bool, timeout: Duration = timeout
  ) async throws(ReadFailure) -> [String] {
    let stdin = Pipe()
    // A CLI that dies at launch closes its stdin, so writing must fail rather than SIGPIPE the
    // app. That failure is dropped: the status and stderr reported below say why it died.
    _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
    return try await spawn(invocation, standardInput: stdin, timeout: timeout) {
      child throws(ReadFailure) in
      async let errorText = text(from: child.stderr)
      try? stdin.fileHandleForWriting.write(
        contentsOf: Data((input + [""]).joined(separator: "\n").utf8))

      var lines: [String] = []
      var pending: [UInt8] = []
      for await chunk in child.stdout {
        pending += chunk
        while let newline = pending.firstIndex(of: UInt8(ascii: "\n")) {
          lines.append(String(decoding: pending[..<newline], as: UTF8.self))
          pending.removeSubrange(...newline)
          if isComplete(lines) { return lines }
        }
      }
      let status = try await child.exitStatus()
      throw .failed(
        "\(invocation.commandLine) exited with status \(status) before replying: "
          + excerpt(await errorText))
    }
  }

  /// A launched CLI's output and exit status. Each stream can be read once.
  private struct Child: Sendable {
    let commandLine: String
    let stdout: AsyncStream<[UInt8]>
    let stderr: AsyncStream<[UInt8]>
    let exits: AsyncStream<Int32>

    func exitStatus() async throws(ReadFailure) -> Int32 {
      for await status in exits { return status }
      throw .failed("\(commandLine) ended without an exit status")
    }
  }

  private enum Race<Value: Sendable>: Sendable {
    case finished(Result<Value, ReadFailure>)
    case deadlinePassed
  }

  /// Launches the CLI and races `work` against the timeout. The loser is cancelled and the CLI is
  /// terminated, so a descendant that keeps a pipe open cannot hold the caller past the deadline.
  private static func spawn<Value: Sendable>(
    _ invocation: CLIInvocation, standardInput: Any, timeout: Duration,
    _ work: @escaping @Sendable (Child) async throws(ReadFailure) -> Value
  ) async throws(ReadFailure) -> Value {
    let process = Process()
    let stdout = Pipe()
    let stderr = Pipe()
    if let profile = invocation.sandboxProfile {
      process.executableURL = sandboxExec
      process.arguments = ["-p", profile, invocation.executable.path] + invocation.arguments
    } else {
      process.executableURL = invocation.executable
      process.arguments = invocation.arguments
    }
    process.environment = invocation.environment
    process.currentDirectoryURL = invocation.directory
    process.standardInput = standardInput
    process.standardOutput = stdout
    process.standardError = stderr
    let (exits, continuation) = AsyncStream.makeStream(of: Int32.self)
    process.terminationHandler = { finished in
      continuation.yield(finished.terminationStatus)
      continuation.finish()
    }
    do {
      try process.run()
    } catch {
      throw .failed("Could not start \(invocation.commandLine): \(error.localizedDescription)")
    }
    defer { process.terminate() }
    let child = Child(
      commandLine: invocation.commandLine, stdout: chunks(of: stdout), stderr: chunks(of: stderr),
      exits: exits)

    let race = await withTaskGroup(of: Race<Value>.self) { group in
      group.addTask {
        do throws(ReadFailure) {
          return .finished(.success(try await work(child)))
        } catch {
          return .finished(.failure(error))
        }
      }
      group.addTask {
        try? await Task.sleep(for: timeout)
        return .deadlinePassed
      }
      guard let first = await group.next() else { preconditionFailure("the race has two tasks") }
      group.cancelAll()
      return first
    }
    // Checked first because cancelling the caller also cuts the sleep short.
    guard !Task.isCancelled else { throw .failed("\(invocation.commandLine) was cancelled") }
    switch race {
    case .finished(let result):
      return try result.get()
    case .deadlinePassed:
      throw .failed(
        "\(invocation.commandLine) timed out after \(timeout.components.seconds) s")
    }
  }

  /// A pipe's bytes as they arrive, ending at EOF or when the reader is cancelled.
  /// `FileHandle.bytes` is not used because it holds back a partial buffer until EOF, so a reply
  /// from a still-running process never shows.
  private static func chunks(of pipe: Pipe) -> AsyncStream<[UInt8]> {
    let handle = pipe.fileHandleForReading
    return AsyncStream { continuation in
      continuation.onTermination = { _ in handle.readabilityHandler = nil }
      handle.readabilityHandler = { handle in
        let data = handle.availableData
        if data.isEmpty {
          continuation.finish()
        } else {
          continuation.yield([UInt8](data))
        }
      }
    }
  }

  private static func text(from stream: AsyncStream<[UInt8]>) async -> String {
    var bytes: [UInt8] = []
    for await chunk in stream { bytes += chunk }
    return String(decoding: bytes, as: UTF8.self)
  }
}

import Foundation

enum MediaReadError: Error, Equatable {
    case missingScript(String)
    case permissionDenied
    case timeout
    case executionFailed(Int32)
    case invalidResponse
}

enum AppleScriptRunner {
    static func run(_ name: String, arguments: [String] = []) async throws -> String {
        guard let script = Bundle.main.url(forResource: name, withExtension: "applescript", subdirectory: "Scripts") else {
            throw MediaReadError.missingScript(name)
        }
        return try await execute([script.path] + arguments)
    }

    static func execute(_ arguments: [String], timeout: Duration = .seconds(3)) async throws -> String {
        try Task.checkCancellation()
        let process = Process()
        let output = Pipe()
        let errors = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = errors
        let exits = AsyncStream<Int32> { continuation in
            process.terminationHandler = { child in
                continuation.yield(child.terminationStatus)
                continuation.finish()
            }
        }
        try process.run()
        // Drain both pipes while the child is alive, even if one fills up.
        async let stdout = drain(output)
        async let stderr = drain(errors)
        let status = try await withThrowingTaskGroup(of: Int32.self) { group in
            group.addTask {
                for await status in exits { return status }
                throw CancellationError()
            }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw MediaReadError.timeout
            }
            defer { group.cancelAll() }
            do {
                return try await group.next()!
            } catch {
                if process.isRunning { process.terminate() }
                // A stuck Apple event can ignore SIGTERM. Only target our own live child.
                await Task.detached {
                    try? await Task.sleep(for: .milliseconds(200))
                    if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                    process.waitUntilExit()
                }.value
                throw error
            }
        }
        try Task.checkCancellation()
        guard status == 0 else {
            let message = String(decoding: await stderr, as: UTF8.self)
            if message.contains("(-1743)") { throw MediaReadError.permissionDenied }
            throw MediaReadError.executionFailed(status)
        }
        return String(decoding: await stdout, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func drain(_ pipe: Pipe) async -> Data {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: pipe.fileHandleForReading.readDataToEndOfFile())
            }
        }
    }
}

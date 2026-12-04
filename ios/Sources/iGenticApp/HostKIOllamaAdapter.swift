#if os(macOS) || os(Linux)
import Foundation
import AgentCore

/// Explicit synthetic-only host probe of an owner-operated Ollama service.
/// Loopback does not itself attest that the daemon performs inference offline.
public struct HostKIOllamaAdapter: HostKITextAdapter {
    public enum Model: String, CaseIterable, Sendable {
        case qwen3 = "qwen3:4b"
        case qwen35 = "qwen3.5:4b"
    }
    public static let task = "Synthetischer Ollama-Test: Antworte nur mit PONG."
    static let endpoint = "http://127.0.0.1:11434/api/generate"
    static let maximumResponseBytes = 65_536
    private let model: Model
    private let transport: @Sendable (Data) async throws -> Data
    private let transportAvailable: Bool
    public init(model: Model) {
        self.init(model: model, transportAvailable: FileManager.default.isExecutableFile(atPath: "/usr/bin/curl"),
                  transport: Self.send)
    }
    // Test injection is internal, never accessible through a CLI parameter.
    init(model: Model, transportAvailable: Bool, transport: @escaping @Sendable (Data) async throws -> Data) {
        self.model = model
        self.transport = transport
        self.transportAvailable = transportAvailable
    }
    public var descriptor: LocalModelRuntimeDescriptor {
        .init(identifier: "ollama-loopback-probe", modelFamily: "qwen",
              executionKind: .local, supportedCapabilities: [.textGeneration],
              maximumDataSensitivity: .publicData,
              contextBudgetClass: .compact, memoryBudgetClass: .moderate)
    }
    // This checks the transport prerequisite only, not model readiness.
    public var availability: LocalModelRuntimeAvailability {
        transportAvailable ? .available : .unavailable(.notConfigured)
    }
    @MainActor public func respond(to prompt: String) async throws -> String {
        guard prompt == AgentLoopShortcutExchangeStore.modelPrompt(for: Self.task) else {
            throw HostKIExchange.Failure.policyDenied
        }
        try Task.checkCancellation()
        let body = try JSONSerialization.data(withJSONObject: [
            "model": model.rawValue, "prompt": prompt, "stream": false,
            "think": false, "keep_alive": "0s", "options": ["num_predict": 64, "temperature": 0]
        ], options: [.sortedKeys])
        let response = try await transport(body)
        try Task.checkCancellation()
        return try Self.decode(response, model: model)
    }
    static func decode(_ bytes: Data, model: Model) throws -> String {
        struct Reply: Decodable { let model: String; let done: Bool; let response: String; let error: String? }
        guard bytes.count <= maximumResponseBytes,
              let reply = try? JSONDecoder().decode(Reply.self, from: bytes),
              reply.done, reply.model == model.rawValue, reply.error == nil,
              reply.response.trimmingCharacters(in: .whitespacesAndNewlines) == "PONG" else {
            throw HostKIExchange.Failure.invalidInput
        }
        return reply.response
    }
    private static func send(_ body: Data) async throws -> Data {
        // Fixed system curl, no shell, rc file, proxy, redirect, remote URL,
        // credentials or inherited environment. Bound transfer time and bytes.
        try await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
            process.environment = ["LC_ALL": "C"]
            process.arguments = ["--disable", "--silent", "--fail", "--noproxy", "*", "--proxy", "",
                "--proto", "=http", "--max-time", "90", "--connect-timeout", "4", "--max-filesize", "65536",
                "--header", "Content-Type: application/json", "--data-binary", "@-",
                "--write-out", "\\n%{http_code}", "--url", Self.endpoint]
            let input = Pipe(), output = Pipe()
            process.standardInput = input
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            try process.run()
            try? input.fileHandleForReading.close()
            try? output.fileHandleForWriting.close()
            defer {
                try? input.fileHandleForWriting.close()
                try? output.fileHandleForReading.close()
                if process.isRunning { process.terminate(); process.waitUntilExit() }
            }
            try input.fileHandleForWriting.write(contentsOf: body)
            try input.fileHandleForWriting.close()
            var bytes = Data()
            let limit = maximumResponseBytes + 4
            while bytes.count <= limit {
                guard let chunk = try output.fileHandleForReading.read(upToCount: limit + 1 - bytes.count), !chunk.isEmpty else { break }
                bytes.append(chunk)
            }
            guard bytes.count <= limit else { throw HostKIExchange.Failure.invalidInput }
            process.waitUntilExit()
            let suffix = Data("\n200".utf8)
            guard process.terminationStatus == 0, bytes.suffix(4) == suffix else {
                throw HostKIExchange.Failure.modelUnavailable
            }
            return Data(bytes.dropLast(4))
        }.value
    }
}
#endif

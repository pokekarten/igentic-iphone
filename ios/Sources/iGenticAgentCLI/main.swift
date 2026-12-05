import Foundation
import iGenticApp
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// Deliberately read-only: no model-controlled paths, commands or write access.
// Output contains selected local evidence; use only in a private terminal.
let args = Array(CommandLine.arguments.dropFirst())
if args == ["--help"] {
    publish("Usage: iGenticAgentCLI report WORKSPACE literal|allTerms|adaptive QUERY\nHost KI exchange (local only): ki-begin STATE (task on stdin), ki-ticket STATE, ki-receive STATE ID (answer on stdin), ki-status STATE, ki-review STATE, ki-run-apple STATE ID (explicit local Apple model), ki-run-ollama-probe STATE ID MODEL (fixed synthetic probe), ki-followup STATE ID (new task on stdin), ki-discard STATE ID pending|answered. Ticket/review output contains local text; never forward automatically.\nCheckpoint: iGenticAgentCLI checkpoint STATE WORKSPACE literal|allTerms|adaptive QUERY\nStatus: iGenticAgentCLI status STATE\nRestart interrupted read with fresh input: iGenticAgentCLI restart STATE ID WORKSPACE literal|allTerms|adaptive QUERY\nQueue: iGenticAgentCLI queue-add|queue-list|queue-prune STATE\nRun first slot: iGenticAgentCLI queue-run STATE ID WORKSPACE literal|allTerms|adaptive QUERY [--json]\nRestart first slot: iGenticAgentCLI queue-restart STATE ID ATTEMPT WORKSPACE literal|allTerms|adaptive QUERY [--json]\nCancel abandoned checkpoint: iGenticAgentCLI cancel STATE ID\nCancel first queue slot: iGenticAgentCLI queue-cancel STATE ID [ATTEMPT]\nBatch: iGenticAgentCLI queue-batch STATE WORKSPACE (JSON array of id, mode, query on stdin; results as JSON lines)\nSubmit new batch: iGenticAgentCLI queue-submit STATE WORKSPACE (JSON array of mode, query on stdin; reserved IDs on stderr)\nNote overview: iGenticAgentCLI note-excerpt WORKSPACE NAME\nVerify saved report: iGenticAgentCLI verify-report WORKSPACE NAME (counts only; not authenticated provenance)\nSTATE must be an existing owner-private directory. Local read-only evidence task. Use synthetic queries; command arguments and output may be visible to local processes or logs.")
    exit(0)
}
func fail(_ message: String, code: Int32) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8)); exit(code)
}
// A successful local operation does not imply successful stdout delivery.
// A state mutation may already be durable; never suggest a blind retry.
func publish(_ line: String) {
    do {
        try FileHandle.standardOutput.write(contentsOf: Data((line + "\n").utf8))
    } catch {
        fail("Result delivery failed; output may be incomplete and local state may already have changed. Inspect persisted status before retrying.", code: 5)
    }
}
// Shared by queued single runs and batches. Evidence goes only to private
// stdout, not to the evidence journal or the diagnostic log.
func queuedResultJSON(id: UUID, result: LocalEvidenceTask.Result) throws -> Data {
    try JSONSerialization.data(withJSONObject: [
        "id": id.uuidString, "report": result.report,
        "modes": result.attemptedModes.map(\.rawValue), "included": result.includedLines,
        "matched": result.matchingLines
    ], options: [.sortedKeys])
}
#if os(macOS) || os(Linux)
if let command = args.first, ["ki-begin", "ki-ticket", "ki-receive", "ki-status",
                              "ki-review", "ki-run-apple", "ki-run-ollama-probe", "ki-followup", "ki-discard"].contains(command) {
    let count = ["ki-discard", "ki-run-ollama-probe"].contains(command) ? 4 :
        (["ki-receive", "ki-followup", "ki-run-apple"].contains(command) ? 3 : 2)
    guard args.count == count, !args[1].isEmpty else { fail("Invalid arguments. See --help.", code: 2) }
    let id = count >= 3 ? UUID(uuidString: args[2]) : nil
    guard count == 2 || id != nil else { fail("Invalid task ID.", code: 2) }
    if command == "ki-discard", !["pending", "answered"].contains(args[3]) {
        fail("Invalid discard stage.", code: 2)
    }
    func readText(limit: Int) throws -> String {
        var data = Data()
        while data.count <= limit {
            guard let chunk = try FileHandle.standardInput.read(upToCount: limit + 1 - data.count),
                  !chunk.isEmpty else { break }
            data.append(chunk)
        }
        guard data.count <= limit, let text = String(data: data, encoding: .utf8) else {
            throw HostKIExchange.Failure.invalidInput
        }
        return text
    }
    func json<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }
    do {
        let exchange = try HostKIExchange(directory: URL(fileURLWithPath: args[1], isDirectory: true))
        let result: String
        switch command {
        case "ki-begin": result = try exchange.begin(task: readText(limit: AgentLoopShortcutExchangeStore.maximumTaskBytes))
        case "ki-ticket": result = try exchange.ticket()
        case "ki-receive": result = try exchange.receive(answer: readText(limit: AgentLoopShortcutExchangeStore.maximumAnswerBytes), taskID: args[2])
        case "ki-status": result = try json(exchange.status())
        case "ki-review": result = try json(exchange.review())
        case "ki-run-apple":
            guard let id else { fail("Invalid task ID.", code: 2) }
            result = try await exchange.run(taskID: id, adapter: HostKIAppleAdapter())
        case "ki-run-ollama-probe":
            guard let id, let model = HostKIOllamaAdapter.Model(rawValue: args[3]) else { fail("Invalid model or task ID.", code: 2) }
            result = try await exchange.runOllamaProbe(taskID: id, model: model)
        case "ki-followup":
            guard let id else { fail("Invalid task ID.", code: 2) }
            result = try exchange.followUp(task: readText(limit: AgentLoopShortcutExchangeStore.maximumTaskBytes), after: id)
        case "ki-discard":
            guard let id else { fail("Invalid task ID.", code: 2) }
            try exchange.discard(id: id, answered: args[3] == "answered")
            result = "status=discarded"
        default: fail("Invalid arguments. See --help.", code: 2)
        }
        publish(result)
        exit(0)
    } catch { fail("KI exchange not completed. Inspect local status before retrying.", code: 4) }
}
#endif
if args.first == "verify-report" {
    guard args.count == 3, !args[1].isEmpty else { fail("Invalid arguments. See --help.", code: 2) }
    do {
        let result = try LocalEvidenceVerification.verifySaved(name: args[2], workspace: URL(fileURLWithPath: args[1], isDirectory: true))
        publish("checked=\(result.checked) unchanged=\(result.unchanged) changedOrMissing=\(result.changedOrMissing)")
        exit(0)
    } catch { fail("Saved report verification not completed. No result published.", code: 4) }
}
if args.first == "note-excerpt" {
    guard args.count == 3, !args[1].isEmpty else { fail("Invalid arguments. See --help.", code: 2) }
    do {
        let result = try LocalNoteExcerpt.run(name: args[2], workspace: URL(fileURLWithPath: args[1], isDirectory: true))
        publish(result.report)
        exit(0)
    } catch { fail("Local note overview not completed. No result published.", code: 4) }
}
if args.count == 2, args[0] == "status", !args[1].isEmpty {
    do {
        let journal = LocalEvidenceCheckpoint(directory: URL(fileURLWithPath: args[1], isDirectory: true))
        if let record = try journal.snapshot() {
            publish("id=\(record.id.uuidString) status=\(record.status.rawValue) stages=\(record.stages.map(\.rawValue).joined(separator: ","))")
        } else { publish("status=empty") }
        exit(0)
    } catch { fail("Checkpoint unavailable.", code: 4) }
}
if args.count == 2, ["queue-add", "queue-list", "queue-prune"].contains(args[0]), !args[1].isEmpty {
    do {
        let queue = LocalEvidenceQueue(directory: URL(fileURLWithPath: args[1], isDirectory: true))
        switch args[0] {
        case "queue-add": publish("id=\(try queue.enqueue().id.uuidString) status=pending")
        case "queue-prune": publish("removed=\(try queue.pruneFinished())")
        default:
            for job in try queue.snapshot() {
                publish("id=\(job.id.uuidString) status=\(job.status.rawValue) attempt=\(job.attempt?.uuidString ?? "none") stages=\(job.stages.map(\.rawValue).joined(separator: ","))")
            }
        }
        exit(0)
    } catch { fail("Queue unavailable.", code: 4) }
}
if args.first == "cancel" || args.first == "queue-cancel" {
    guard (args.count == 3 || (args.first == "queue-cancel" && args.count == 4)),
          !args[1].isEmpty, let id = UUID(uuidString: args[2]) else {
        fail("Invalid arguments. See --help.", code: 2)
    }
    let state = URL(fileURLWithPath: args[1], isDirectory: true)
    do {
        if args[0] == "cancel" {
            let record = try LocalEvidenceCheckpoint(directory: state).cancel(id: id)
            publish("id=\(record.id.uuidString) status=\(record.status.rawValue)")
        } else {
            let attempt = args.count == 4 ? UUID(uuidString: args[3]) : nil
            guard args.count == 3 || attempt != nil else { fail("Invalid attempt ID.", code: 2) }
            let job = try LocalEvidenceQueue(directory: state).cancelNext(id: id, attempt: attempt)
            publish("id=\(job.id.uuidString) status=\(job.status.rawValue)")
        }
        exit(0)
    } catch { fail("Cancellation not completed.", code: 4) }
}
if args.first == "queue-batch" || args.first == "queue-submit" {
    guard args.count == 3, !args[1].isEmpty, !args[2].isEmpty else {
        fail("Invalid arguments. See --help.", code: 2)
    }
    let state = URL(fileURLWithPath: args[1], isDirectory: true)
    let root = URL(fileURLWithPath: args[2], isDirectory: true)
    var directory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: root.path, isDirectory: &directory), directory.boolValue else {
        fail("Workspace unavailable.", code: 3)
    }
    do {
        var data = Data()
        let limit = LocalEvidenceBatch.maximumInputBytes
        while data.count <= limit {
            guard let chunk = try FileHandle.standardInput.read(upToCount: limit + 1 - data.count), !chunk.isEmpty else { break }
            data.append(chunk)
        }
        let queue = LocalEvidenceQueue(directory: state)
        let deliver: (UUID, LocalEvidenceTask.Result) throws -> Void = { id, result in
            var line = try queuedResultJSON(id: id, result: result)
            line.append(10)
            try FileHandle.standardOutput.write(contentsOf: line)
        }
        if args[0] == "queue-submit" {
            try LocalEvidenceBatch.submit(data, queue: queue, workspace: root, reserved: { ids in
                let line = "reserved=" + ids.map(\.uuidString).joined(separator: ",") + "\n"
                try FileHandle.standardError.write(contentsOf: Data(line.utf8))
            }, deliver: deliver)
        } else {
            try LocalEvidenceBatch.run(LocalEvidenceBatch.decode(data), queue: queue, workspace: root, deliver: deliver)
        }
        exit(0)
    } catch { fail("Batch stopped. Earlier results may have been delivered; inspect queue status.", code: 4) }
}
// Match only an extra trailing option; a literal query named "--json"
// keeps its existing meaning at the normal argument count.
let queuedJSON = ((args.first == "queue-run" && args.count == 7) ||
                  (args.first == "queue-restart" && args.count == 8)) && args.last == "--json"
let taskCLIArgs = queuedJSON ? Array(args.dropLast()) : args
let taskArgs: [String]
var checkpoint: LocalEvidenceCheckpoint?
var restartID: UUID?
var queue: LocalEvidenceQueue?
var jobID: UUID?
if taskCLIArgs.count == 4, taskCLIArgs[0] == "report" {
    taskArgs = Array(taskCLIArgs.dropFirst())
} else if taskCLIArgs.count == 5, taskCLIArgs[0] == "checkpoint", !taskCLIArgs[1].isEmpty {
    checkpoint = .init(directory: URL(fileURLWithPath: taskCLIArgs[1], isDirectory: true))
    taskArgs = Array(taskCLIArgs.dropFirst(2))
} else if taskCLIArgs.count == 6, taskCLIArgs[0] == "restart", !taskCLIArgs[1].isEmpty, let id = UUID(uuidString: taskCLIArgs[2]) {
    checkpoint = .init(directory: URL(fileURLWithPath: taskCLIArgs[1], isDirectory: true))
    restartID = id
    taskArgs = Array(taskCLIArgs.dropFirst(3))
} else if taskCLIArgs.count == 6, taskCLIArgs[0] == "queue-run", !taskCLIArgs[1].isEmpty, let id = UUID(uuidString: taskCLIArgs[2]) {
    queue = .init(directory: URL(fileURLWithPath: taskCLIArgs[1], isDirectory: true))
    jobID = id
    taskArgs = Array(taskCLIArgs.dropFirst(3))
} else if taskCLIArgs.count == 7, taskCLIArgs[0] == "queue-restart", !taskCLIArgs[1].isEmpty, let id = UUID(uuidString: taskCLIArgs[2]), let attempt = UUID(uuidString: taskCLIArgs[3]) {
    queue = .init(directory: URL(fileURLWithPath: taskCLIArgs[1], isDirectory: true))
    jobID = id; restartID = attempt
    taskArgs = Array(taskCLIArgs.dropFirst(4))
} else { fail("Invalid arguments. See --help.", code: 2) }
guard !taskArgs[0].isEmpty, let mode = LocalEvidenceTask.Mode(rawValue: taskArgs[1]) else {
    fail("Invalid arguments. See --help.", code: 2)
}
let root = URL(fileURLWithPath: taskArgs[0], isDirectory: true)
var directory: ObjCBool = false
guard FileManager.default.fileExists(atPath: root.path, isDirectory: &directory), directory.boolValue else {
    FileHandle.standardError.write(Data("Workspace unavailable.\n".utf8)); exit(3)
}
let result: LocalEvidenceTask.Result
do {
    if let queue, let jobID {
        result = try queue.runNext(id: jobID, query: taskArgs[2], mode: mode, workspace: root, restartAttempt: restartID)
    } else if let checkpoint {
        result = try checkpoint.run(query: taskArgs[2], mode: mode, workspace: root, restartID: restartID)
    } else {
        result = try LocalEvidenceTask.run(query: taskArgs[2], mode: mode, workspace: root)
    }
} catch {
    fail("Local task not completed. No result published.", code: 4)
}
// Completion and delivery are separate: a persisted completed task must not
// be replayed merely because stdout fails or delivers only part of its result.
if queuedJSON, let jobID {
    do {
        publish(String(decoding: try queuedResultJSON(id: jobID, result: result), as: UTF8.self))
    } catch {
        fail("Result encoding failed after local completion. Inspect persisted status before retrying.", code: 5)
    }
} else {
    publish(result.report)
}
let steps = result.completed.map(\.rawValue).joined(separator: ",")
FileHandle.standardError.write(Data("completed=\(steps) evidence=\(result.includedLines)/\(result.matchingLines) modes=\(result.attemptedModes.map(\.rawValue).joined(separator: ","))\n".utf8))

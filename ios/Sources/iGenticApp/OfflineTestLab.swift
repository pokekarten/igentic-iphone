import Foundation
import AgentCore
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Repeatable first-party self-tests. Reports deliberately contain no prompts,
/// notes, observations, model output, paths, identifiers of devices or errors.
@MainActor
enum OfflineTestLab {
    enum CaseID: String, Codable, CaseIterable, Sendable {
        case navigation, ambiguousNavigation, resourceStop, journalFixture, rejectedProposal, deviceDiagnostic
    }
    enum Outcome: String, Codable, Sendable { case passed, failed, unavailable }
    enum Environment: String, Codable, Sendable { case ios, simulator, host }
    struct Measurement: Codable, Equatable, Sendable {
        let test: CaseID
        let outcome: Outcome
        let microseconds: Int
    }
    struct Report: Codable, Equatable, Sendable {
        let schema: Int
        let run: UUID
        let date: Date
        let environment: Environment
        let osVersion: String
        let appBuild: String
        let measurements: [Measurement]
        // Network state is intentionally not inferred. No inference is tested.
        var valid: Bool {
            schema == 1 && measurements.map(\.test) == CaseID.allCases &&
            measurements.allSatisfy { (0...3_600_000_000).contains($0.microseconds) } &&
            Self.safeVersion(osVersion) && Self.safeVersion(appBuild) &&
            (environment != .host || measurements.last?.outcome == .unavailable)
        }
        static func safeVersion(_ value: String) -> Bool {
            value == "unknown" || (!value.isEmpty && value.utf8.count <= 32 &&
                value.utf8.allSatisfy { (48...57).contains($0) || $0 == 46 })
        }
    }

    static func run() async throws -> Report {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("igentic-lab-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: scratch) }
        var rows: [Measurement] = []
        func measure(_ id: CaseID, _ action: @MainActor () async throws -> Bool?) async throws {
            try Task.checkCancellation()
            let start = ContinuousClock.now
            let outcome: Outcome
            do {
                if let result = try await action() { outcome = result ? .passed : .failed }
                else { outcome = .unavailable }
            } catch is CancellationError { throw CancellationError() }
            catch { outcome = .failed }
            try Task.checkCancellation()
            let d = start.duration(to: .now).components
            let us = min(3_600_000_000, max(0, d.seconds * 1_000_000 + d.attoseconds / 1_000_000_000_000))
            rows.append(.init(test: id, outcome: outcome, microseconds: Int(us)))
        }
        try await measure(.navigation) { AgentHomeCommandRouter.preview("Notiz").destination == .offlineTools }
        try await measure(.ambiguousNavigation) { AgentHomeCommandRouter.preview("Notiz senden").destination == .unsupported }
        try await measure(.resourceStop) {
            DeviceModelGovernor.budget(for: .init(thermal: .critical, memory: .normal,
                batteryPercent: 80, isCharging: true, lowPowerMode: false)).maximumMemoryClass == nil
        }
        try await measure(.journalFixture) {
            let url = scratch.appendingPathComponent("fixture.json")
            let journal = AgentLoopDiagnosticJournal(url: url)
            let report = try await journal.run(goal: .extended) { checkpoint in
                await AgentLoopLocalDiagnosticWorkflow.runDeterministic(goal: .extended,
                    readStatus: { .init(batteryFraction: 0.8, lowPowerModeEnabled: false, osVersion: "27") },
                    checkModel: { false }, inspectCapabilities: { 3 }, elapsed: { 0 }, checkpoint: checkpoint)
            }
            let reopened = try AgentLoopDiagnosticJournal(url: url).snapshot()
            return report.outcome == .completed && report.modelTurns == 0 && reopened?.matchesTerminalReport(report) == true
        }
        try await measure(.rejectedProposal) {
            let report = await AgentLoopLocalDiagnosticWorkflow.run(goal: .extended,
                propose: { _ in "finish" }, readStatus: { .init(batteryFraction: 0.8, lowPowerModeEnabled: false, osVersion: "27") },
                checkModel: { false }, elapsed: { 0 })
            return report.outcome == .rejectedProposal && report.steps.isEmpty && report.localReport == nil
        }
        try await measure(.deviceDiagnostic) {
            #if os(iOS) && canImport(UIKit)
            let journal = AgentLoopDiagnosticJournal(url: scratch.appendingPathComponent("device.json"))
            let report = try await journal.run(goal: .extended) { checkpoint in
                await AgentLoopLocalDiagnosticWorkflow.runDeterministicOnDevice(checkpoint: checkpoint)
            }
            let reopened = try journal.snapshot()
            return report.outcome == .completed && report.modelTurns == 0 && reopened?.matchesTerminalReport(report) == true
            #else
            return nil
            #endif
        }
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown"
        #if targetEnvironment(simulator)
        let environment: Environment = .simulator
        #elseif os(iOS)
        let environment: Environment = .ios
        #else
        let environment: Environment = .host
        #endif
        return .init(schema: 1, run: UUID(), date: Date(), environment: environment,
            osVersion: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
            appBuild: Report.safeVersion(build) ? build : "unknown", measurements: rows)
    }
}

/// Private bounded history, separate from production journals and notes.
/// Explicit export only; no upload, background task, or remote access.
@MainActor
struct OfflineTestHistory {
    enum Failure: Error { case invalid }
    static let limit = 10
    private let url: URL
    init(url: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("iGentic/OfflineTestLab/history-v1.json")) { self.url = url }

    func load() throws -> [OfflineTestLab.Report] {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            if errno == ENOENT { return [] }
            throw Failure.invalid
        }
        defer { _ = close(fd) }
        var before = stat()
        guard fstat(fd, &before) == 0, before.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              before.st_nlink == 1, (0...65_536).contains(Int64(before.st_size)) else { throw Failure.invalid }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        let data = try handle.read(upToCount: 65_537) ?? Data()
        var after = stat()
        guard fstat(fd, &after) == 0, after.st_nlink == 1,
              after.st_size == before.st_size, data.count == Int(before.st_size) else { throw Failure.invalid }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let reports = try decoder.decode([OfflineTestLab.Report].self, from: data)
        guard reports.count <= Self.limit, reports.allSatisfy(\.valid),
              Set(reports.map(\.run)).count == reports.count else { throw Failure.invalid }
        return reports
    }
    func append(_ report: OfflineTestLab.Report) throws -> [OfflineTestLab.Report] {
        guard report.valid else { throw Failure.invalid }
        var reports = try load()
        guard !reports.contains(where: { $0.run == report.run }) else { throw Failure.invalid }
        reports.insert(report, at: 0)
        reports = Array(reports.prefix(Self.limit))
        let data = try Self.encode(reports)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: url, options: .atomic)
        #endif
        return reports
    }
    static func encode(_ reports: [OfflineTestLab.Report]) throws -> Data {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(reports)
    }
}

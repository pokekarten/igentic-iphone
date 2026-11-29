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
    print("Usage: iGenticAgentCLI report WORKSPACE literal|allTerms QUERY\nLocal read-only evidence task. Use synthetic queries; command arguments and output may be visible to local processes or logs.")
    exit(0)
}
guard args.count == 4, args[0] == "report", !args[1].isEmpty,
      let mode = LocalEvidenceTask.Mode(rawValue: args[2]) else {
    FileHandle.standardError.write(Data("Invalid arguments. See --help.\n".utf8)); exit(2)
}
let root = URL(fileURLWithPath: args[1], isDirectory: true)
var directory: ObjCBool = false
guard FileManager.default.fileExists(atPath: root.path, isDirectory: &directory), directory.boolValue else {
    FileHandle.standardError.write(Data("Workspace unavailable.\n".utf8)); exit(3)
}
do {
    let result = try LocalEvidenceTask.run(query: args[3], mode: mode, workspace: root)
    print(result.report)
    let steps = result.completed.map(\.rawValue).joined(separator: ",")
    FileHandle.standardError.write(Data("completed=\(steps) evidence=\(result.includedLines)/\(result.matchingLines)\n".utf8))
} catch {
    FileHandle.standardError.write(Data("Local task not completed. No result published.\n".utf8)); exit(4)
}

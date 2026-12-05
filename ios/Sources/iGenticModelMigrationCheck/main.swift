import Foundation
import AgentCore
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// Private local terminal only. Output never includes paths or file hashes.
struct Verification: Encodable {
    let status: String
    let pin: LocalModelMigrationCatalog.Descriptor
    let reason: String?
    let modelAdmission = false
    let deletionAuthorized = false
}

func publish<T: Encodable>(_ value: T, exitCode: Int32) -> Never {
    do {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var bytes = try encoder.encode(value)
        bytes.append(0x0a)
        try FileHandle.standardOutput.write(contentsOf: bytes)
        exit(exitCode)
    } catch { exit(4) }
}

let args = Array(CommandLine.arguments.dropFirst())
if args == ["catalog"] {
    publish(LocalModelMigrationCatalog.descriptors, exitCode: 0)
}
if args.count == 3, args[0] == "verify", !args[2].isEmpty,
   let pin = LocalModelMigrationCatalog.Pin(rawValue: args[1]) {
    let folder = URL(fileURLWithPath: args[2], isDirectory: true)
    switch pin.verifyExport(directory: folder) {
    case .success:
        publish(Verification(status: "verified_bytes", pin: pin.descriptor, reason: nil), exitCode: 0)
    case .failure(let reason):
        publish(Verification(status: "rejected", pin: pin.descriptor, reason: String(describing: reason)), exitCode: 3)
    }
}
FileHandle.standardError.write(Data("Usage: iGenticModelMigrationCheck catalog | verify PIN PRIVATE_FOLDER\n".utf8))
exit(2)

import Foundation

/// Locally measured, strictly limited status. Never a claim that a remote
/// ChatGPT connection or a background execution channel is available.
public struct AgentLoopLocalStatus: Equatable, Sendable {
    public let batteryPercent: Int?
    public let lowPowerModeEnabled: Bool
    public let osVersion: String

    public init(batteryFraction: Float, lowPowerModeEnabled: Bool, osVersion: String) {
        if batteryFraction.isFinite && (0...1).contains(batteryFraction) {
            batteryPercent = Int((batteryFraction * 100).rounded())
        } else {
            batteryPercent = nil
        }
        self.lowPowerModeEnabled = lowPowerModeEnabled
        // The displayed OS version is a bounded system-supplied numeric string,
        // never an arbitrary device name, serial number or attached user data.
        let safe = osVersion.unicodeScalars.allSatisfy {
            CharacterSet.decimalDigits.contains($0) || $0 == "."
        }
        self.osVersion = safe && !osVersion.isEmpty && osVersion.count <= 16
            ? osVersion : "unbekannt"
    }

    public var shortcutSummary: String {
        let battery = batteryPercent.map { "\($0) %" } ?? "nicht verfügbar"
        let lowPower = lowPowerModeEnabled ? "aktiv" : "aus"
        return "iGentic iPhone: Akku \(battery); Stromsparmodus \(lowPower); iOS \(osVersion). " +
            "Lokal gelesen. ChatGPT-Verbindung nicht geprüft. Keine anderen Apps oder persönlichen Daten ausgelesen."
    }
}

/// A Shortcuts-ready planning step. Never turns model text or a Shortcut
/// parameter into automatic iPhone action execution.
public enum AgentLoopTaskBridge {
    public static func preview(_ instruction: String) -> AgentHomeProposal {
        guard !instruction.isEmpty && instruction.count <= 512 else {
            return .init(destination: .unsupported,
                         title: "Auftrag nicht übernommen",
                         explanation: "Der Auftrag ist leer oder zu lang. Keine Ausführung und keine Netzwerkübertragung.")
        }
        return AgentHomeCommandRouter.preview(instruction)
    }

    public static func shortcutSummary(_ instruction: String) -> String {
        let proposal = preview(instruction)
        return "iGentic Vorschau: \(proposal.title). Ziel: \(proposal.destination.rawValue). " +
            "Keine Aktion ausgeführt. \(proposal.explanation)"
    }

    /// Only shown by an explicit ShareLink; the operating system then lets
    /// the owner choose ChatGPT or another destination and review the text.
    public static func shareText(_ instruction: String) -> String? {
        // Validate the entire input before trimming; a small grapheme count
        // is not a byte bound and must not hide oversized or malformed text.
        guard instruction.utf8.count <= AgentHomeCommandRouter.maximumInputBytes,
              instruction.count <= AgentHomeCommandRouter.maximumInputCharacters,
              !instruction.unicodeScalars.contains(where: {
                  ($0.value < 32 && $0.value != 9 && $0.value != 10)
                      || (127...159).contains($0.value)
              }) else { return nil }
        let cleaned = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        let proposal = preview(cleaned)
        return "iGentic – manuell geteilter Auftrag:\n\(cleaned)\n\n" +
            "Vorschlag: \(proposal.title). Bitte nur beraten; keine iPhone-Aktion ohne separate Freigabe."
    }
}


/// An explicit, owner-tapped deep link to a fixed Shortcut by name.
/// No private prompt or user data is ever placed into a URL query.
public enum AgentLoopShortcutLaunch {
    public static let shortcutName = "iGentic ChatGPT Loop Test"

    public static var url: URL? {
        var components = URLComponents()
        components.scheme = "shortcuts"
        components.host = "run-shortcut"
        components.queryItems = [URLQueryItem(name: "name", value: shortcutName)]
        return components.url
    }
}

/// Validates one untrusted ChatGPT/Shortcuts model reply. This does NOT call
/// a model, execute a device operation, persist private text or grant approval.
/// Shortcuts may use the returned JSON to choose its next *explicit* action.
public enum AgentLoopModelHandoff {
    /// Correlates two Shortcuts turns; NOT authentication, a session or a task queue.
    public static func newCorrelationID() -> String {
        UUID().uuidString.lowercased()
    }

    private static let permittedActions: Set<String> = [
        "status.read", "reminder.draft", "finish"
    ]

    public static func review(taskID: String, modelReply: String) -> String {
        guard let identifier = UUID(uuidString: taskID),
              identifier.uuidString.caseInsensitiveCompare(taskID) == .orderedSame else {
            return receipt(id: nil, decision: "rejected", nextAction: "none",
                           reason: "invalidTaskId")
        }
        let canonicalID = identifier.uuidString.lowercased()
        // Require one literal action key and one simple string value. The
        // Foundation JSON parser accepts duplicate object keys, so decoding
        // alone would permit ambiguous model instructions. The shortcut
        // contract intentionally excludes escaped keys/values and extra data.
        let singleActionPattern = #"\A[ \t\r\n]*\{[ \t\r\n]*"action"[ \t\r\n]*:[ \t\r\n]*"[^"\\]*"[ \t\r\n]*\}[ \t\r\n]*\z"#
        guard !modelReply.isEmpty, modelReply.utf8.count <= 1024,
              modelReply.range(of: singleActionPattern, options: .regularExpression) != nil,
              let data = modelReply.data(using: .utf8),
              let candidate = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(candidate.keys) == Set(["action"]),
              let action = candidate["action"] as? String else {
            return receipt(id: canonicalID, decision: "rejected", nextAction: "none",
                           reason: "invalidModelReply")
        }
        guard permittedActions.contains(action) else {
            return receipt(id: canonicalID, decision: "rejected", nextAction: "none",
                           reason: "unsupportedAction")
        }
        if action == "finish" {
            return receipt(id: canonicalID, decision: "stopped", nextAction: "none",
                           reason: "modelSuggestedFinish")
        }
        return receipt(id: canonicalID, decision: "previewOnly", nextAction: action,
                       reason: "requiresSeparateShortcutAction")
    }

    private static func receipt(id: String?, decision: String, nextAction: String,
                                reason: String) -> String {
        // An untrusted model cannot set "approved", "executed", or the device ID.
        // Correlation ID is not authentication or replay prevention.
        let object: [String: Any] = [
            "schema": 1,
            "taskId": id as Any? ?? NSNull(),
            "decision": decision,
            "nextAction": nextAction,
            "reason": reason,
            "executed": false,
            "approved": false
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return #"{"schema":1,"decision":"rejected","nextAction":"none","executed":false,"approved":false}"#
        }
        return text
    }
}

#if os(iOS) && canImport(UIKit)
import UIKit

@MainActor
public enum AgentLoopDeviceStatusReader {
    public static func read() -> AgentLoopLocalStatus {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        return AgentLoopLocalStatus(
            batteryFraction: device.batteryLevel,
            lowPowerModeEnabled: ProcessInfo.processInfo.isLowPowerModeEnabled,
            osVersion: device.systemVersion
        )
    }
}
#endif

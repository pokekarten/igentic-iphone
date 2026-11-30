import AgentCore

/// Fixed, content-free help for a rejected local proposal. The caller still
/// needs an editable draft and explicit human approval for any write.
package enum ReminderDraftProposalFeedback {
    package static func invalidProposalMessage(reason: ReminderDraftRejectionReason?) -> String {
        switch reason {
        case .abstained:
            "Das Modell konnte keinen eindeutigen Entwurf erstellen. Bitte nenne, woran und wann du erinnert werden möchtest."
        case .titleRejected:
            "Der vorgeschlagene Titel fehlt oder ist nicht zulässig. Bitte gib einen kurzen, eindeutigen Titel ein."
        case .invalidLocalDate:
            "Der vorgeschlagene Zeitpunkt ist ungültig oder bei einer Zeitumstellung nicht eindeutig. Bitte wähle Datum und Uhrzeit."
        case .dateNotFuture:
            "Der vorgeschlagene Zeitpunkt liegt nicht in der Zukunft. Bitte wähle einen späteren Zeitpunkt."
        case .invalidExplicitFormat:
            "Bitte nutze das genaue Format: Erinnerung: JJJJ-MM-TT HH:mm | Titel."
        case nil:
            "Der Modellvorschlag war nicht eindeutig oder nicht gültig. Bitte den Entwurf manuell ausfüllen."
        }
    }
}

/// The trusted planner sees only bounded search outcomes, not document text.
/// A future model may propose an action, but it cannot enlarge this envelope.
enum LocalEvidencePlanner {
    enum Action: Equatable, Sendable { case literal, allTerms, finish, stop }
    struct Observation: Equatable, Sendable {
        let action: Action
        let matched: Int
        let included: Int
    }

    static func allowedNext(mode: LocalEvidenceTask.Mode, history: [Observation]) -> Action {
        guard history.count <= 2 else { return .stop }
        let initial: Action = mode == .allTerms ? .allTerms : .literal
        guard let first = history.first else { return initial }
        guard first.action == initial, valid(first) else { return .stop }
        if history.count == 1 {
            if first.included > 0 { return .finish }
            return mode == .adaptive && first.matched == 0 ? .allTerms : .stop
        }
        guard mode == .adaptive, first.matched == 0,
              let last = history.last, last.action == .allTerms, valid(last) else { return .stop }
        return last.included > 0 ? .finish : .stop
    }

    private static func valid(_ observation: Observation) -> Bool {
        observation.matched >= 0 && observation.included >= 0 &&
        observation.included <= observation.matched &&
        observation.included <= LocalWorkspaceSearch.maximumReportLines
    }
}

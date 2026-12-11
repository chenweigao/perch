import Foundation

/// The server queue contains messages that have not appeared in history yet.
/// Local submissions use the same id until the authoritative user message arrives.
public struct KimiPrompt: Decodable, Identifiable, Equatable, Sendable {
    public let promptId: String
    public var userMessageId: String?
    public var status: String
    public var content: [JSONValue]
    public var error: String?
    public var id: String { promptId }
    public var text: String {
        content.compactMap { $0["text"].string ?? $0["name"].string }.joined(separator: "\n")
    }
    public var label: String {
        if let error { return error }
        switch status {
        case "sending": return "Sending"  // l10n-key
        case "queued", "blocked": return "Queued for next turn"  // l10n-key
        case "steering": return "Steering requested"  // l10n-key
        case "steered": return "Accepted · waiting for context"  // l10n-key
        case "running": return "Running"  // l10n-key
        default: return "Send unconfirmed"  // l10n-key
        }
    }
    public init(id: String, content: [JSONValue]) {
        promptId = id; status = "sending"; self.content = content
    }
    /// `messages` must be every history message the client currently holds, not just the
    /// snapshot's trailing page: a long turn pushes the user message out of that window,
    /// and a prompt whose message is never found would stay "running" forever. When the
    /// session has gone idle (`settled`), a prompt the server no longer reports after
    /// running or steering it has its outcome in the transcript, so its bubble is
    /// retired — a steered prompt leaves the server queue the moment it is steered, and
    /// its content enters history under a merged id this client never sees, so the turn
    /// settling is the only retirement evidence available. Queued, blocked and
    /// unacknowledged text is never dropped this way.
    public static func reconcile(local: [Self], remote: [Self], messages: [KimiMessage], settled: Bool = false) -> [Self] {
        let visible = Set(messages.map(\.id))
        let reported = Set(remote.map(\.id))
        var merged = local
        for prompt in remote {
            if let index = merged.firstIndex(where: { $0.id == prompt.id }) {
                // A receipt settles send uncertainty. Only an unresolved steer
                // warning remains relevant while this accepted message is queued.
                let waiting = ["queued", "blocked"]
                let error = waiting.contains(merged[index].status) && waiting.contains(prompt.status) ? merged[index].error : nil
                merged[index] = prompt
                if let error { merged[index].error = error }
            } else if prompt.status != "running" {
                // Recover waiting work, not an already executing turn. Its user
                // message may be outside the loaded history page on first open.
                // Locally tracked sends above still wait for their history echo.
                merged.append(prompt)
            }
        }
        // These receipts mean the server took the prompt into a turn.
        let delivered = ["running", "steered"]
        return merged.filter { prompt in
            let historyID = prompt.userMessageId.flatMap { $0.isEmpty ? nil : $0 } ?? prompt.id
            if visible.contains(historyID) { return false }
            return !(settled && delivered.contains(prompt.status) && !reported.contains(prompt.id))
        }
    }
}

public struct KimiPromptQueue: Decodable {
    public let active: KimiPrompt?
    public let queued: [KimiPrompt]
}

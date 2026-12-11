import Foundation

public enum SessionKind: String, Codable, Sendable {
    // terminal stays only for decoding hosts/sessions saved while the remote
    // terminal layer still existed (removed 2026-11-02); nothing produces it anymore.
    case terminal, kimi, omp, qoder, qoderintl, dsh, codex, claude, agy
    public var symbol: String {
        [Self.terminal: "terminal", .kimi: "sparkles", .omp: "bolt", .qoder: "curlybraces", .qoderintl: "curlybraces",
         .dsh: "brain.head.profile", .codex: "chevron.left.forwardslash.chevron.right", .claude: "sparkle", .agy: "a.circle"][self]!
    }
    public var label: String {
        switch self {
        case .terminal: return L("终端")
        case .kimi: return "Kimi"
        case .omp: return "OMP"
        case .qoder: return "Qoder CN"
        case .qoderintl: return "Qoder"
        case .dsh: return "DeepSeek"
        case .codex: return "Codex"
        case .claude: return "Claude Code"
        case .agy: return "Antigravity"
        }
    }
    /// ACP agents run their advertised commands inside session/prompt: the client
    /// includes the command text in a regular prompt (ACP v1 "Slash Commands"), so
    /// a command draft is an ordinary message for them. The other runtimes need
    /// the bridge's own command route, which only knows /compact.
    public var runsCommandsInPrompt: Bool { self == .kimi || self == .dsh || self == .agy }
}

public struct SessionReference: Codable, Hashable, Identifiable, Sendable {
    public let hostID: UUID
    // Retain the stored key so existing workspaces migrate without losing references.
    public let terminalID: String
    public let kind: SessionKind
    public var id: String { kind == .terminal ? "\(hostID):\(terminalID)" : "\(hostID):\(kind.rawValue):\(terminalID)" }
    public init(hostID: UUID, terminalID: String, kind: SessionKind = .terminal) {
        self.hostID = hostID; self.terminalID = terminalID; self.kind = kind
    }
    private enum CodingKeys: String, CodingKey { case hostID, terminalID, kind }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        hostID = try values.decode(UUID.self, forKey: .hostID)
        terminalID = try values.decode(String.self, forKey: .terminalID)
        kind = try values.decodeIfPresent(SessionKind.self, forKey: .kind) ?? .terminal
    }
}

public enum WorkspaceDestination: String, Codable, Sendable { case home, session }

public enum WorkQueueSection: String, CaseIterable, Sendable {
    case attention = "等你处理", review = "待查看结果", running = "运行中", other = "其他会话"  // l10n-key
}

public struct WorkspaceSession: Identifiable, Equatable, Sendable {
    public let reference: SessionReference
    public let title: String
    public let directory: String
    public let hostName: String
    public let detail: String
    public let online: Bool
    public let section: WorkQueueSection
    public let canMarkReviewed: Bool
    public let archived: Bool
    public let updatedAt: Double
    /// The catalog's turn facts; `section` is derived from them (`SessionTurn.section`).
    public let turn: SessionTurn
    public var id: String { reference.id }
    public func matchesSearch(_ query: String) -> Bool {
        let searchable = "\(title) \(directory) \(hostName) \(detail) \(reference.kind.label)"
        return query.split(whereSeparator: \.isWhitespace).allSatisfy {
            searchable.localizedStandardContains(String($0))
        }
    }
    public init(reference: SessionReference, title: String, directory: String, hostName: String,
                detail: String, online: Bool, section: WorkQueueSection, canMarkReviewed: Bool, archived: Bool = false, updatedAt: Double = 0,
                turn: SessionTurn = SessionTurn()) {
        self.reference = reference; self.title = title; self.directory = directory; self.hostName = hostName
        self.detail = detail; self.online = online; self.section = section; self.canMarkReviewed = canMarkReviewed; self.archived = archived; self.updatedAt = updatedAt
        self.turn = turn
    }
}

public struct WorkItemGroup: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var name: String
    public var goal: String
    public var nextStep: String
    public var sessions: [SessionReference]
    public var criteria: [GroupCriterion] = []
    public var outcomes: [GroupOutcome] = []
    public var stage: GroupStage = .active
    public var lastOpenedAt: Double = 0
    // Groups are no longer pinned; an `isPinned` key in older workspaces is ignored.
    private enum CodingKeys: String, CodingKey { case id, name, goal, nextStep, sessions, criteria, outcomes, stage, lastOpenedAt }
    public init(from decoder: Decoder) throws {
        let v = try decoder.container(keyedBy: CodingKeys.self)
        id = try v.decode(UUID.self, forKey: .id)
        name = try v.decode(String.self, forKey: .name)
        goal = try v.decode(String.self, forKey: .goal)
        nextStep = try v.decode(String.self, forKey: .nextStep)
        sessions = try v.decode([SessionReference].self, forKey: .sessions)
        criteria = try v.decodeIfPresent([GroupCriterion].self, forKey: .criteria) ?? []
        outcomes = try v.decodeIfPresent([GroupOutcome].self, forKey: .outcomes) ?? []
        lastOpenedAt = try v.decodeIfPresent(Double.self, forKey: .lastOpenedAt) ?? 0
        stage = try v.decodeIfPresent(GroupStage.self, forKey: .stage) ?? .active
    }
    public init(name: String, goal: String, nextStep: String, sessions: [SessionReference]) {
        self.name = name; self.goal = goal; self.nextStep = nextStep; self.sessions = sessions
    }
}

public struct SavedTerminal: Codable, Equatable, Sendable {
    public let session: SessionReference
    public let title: String
    public init(session: SessionReference, title: String) { self.session = session; self.title = title }
}

public struct LocalWorkspace: Codable, Equatable, Sendable {
    public var documents: [ProjectDocument] = []
    public var projectBriefs: [String: ProjectBrief] = [:]
    public var companionDrafts: [String: String] = [:]
    public var followedSessions: [SessionReference] = []
    public var deliveries: [DeliveryRecord] = []
    public var followUps: [FollowUpRule] = []
    public var groups: [WorkItemGroup] = []
    public var dashboardSeen: [String: DashboardObservation] = [:]
    public var pinned: [SavedTerminal] = []
    public var selectedTerminalID: String?
    public var selectedGroupID: UUID?
    public var lastSessionByGroup: [String: String] = [:]
    public var starred: [SessionReference] = []
    public var sidebarProjectLocations: [String: SidebarProjectLocation] = [:]
    public var sessionTitles: [String: String] = [:]
    /// Sessions an automatic name was applied to. A manual rename or cleared
    /// title keeps this record, so automation never retitles a session the
    /// user has already touched.
    public var autoNamedSessions: Set<String> = []
    public var archivedTerminals: Set<SessionReference> = []
    public var destination: WorkspaceDestination = .home
    public var reviewedKimiUpdates: [String: String] = [:]
    public var reviewedRevisions: [String: UInt64] = [:]
    public init() {}
    private enum CodingKeys: String, CodingKey {
        case documents, projectBriefs, followedSessions, deliveries, followUps, companionDrafts
        case dashboardSeen, sessionTitles, groups, pinned, selectedTerminalID, selectedGroupID, reviewedRevisions, destination, reviewedKimiUpdates, lastSessionByGroup, starred, archivedTerminals, autoNamedSessions, sidebarProjectLocations
    }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        documents = try values.decodeIfPresent([ProjectDocument].self, forKey: .documents) ?? []
        companionDrafts = try values.decodeIfPresent([String: String].self, forKey: .companionDrafts) ?? [:]
        projectBriefs = try values.decodeIfPresent([String: ProjectBrief].self, forKey: .projectBriefs) ?? [:]
        followedSessions = try values.decodeIfPresent([SessionReference].self, forKey: .followedSessions) ?? []
        deliveries = try values.decodeIfPresent([DeliveryRecord].self, forKey: .deliveries) ?? []
        followUps = try values.decodeIfPresent([FollowUpRule].self, forKey: .followUps) ?? []
        groups = try values.decode([WorkItemGroup].self, forKey: .groups)
        dashboardSeen = try values.decodeIfPresent([String: DashboardObservation].self, forKey: .dashboardSeen) ?? [:]
        pinned = try values.decode([SavedTerminal].self, forKey: .pinned)
        sessionTitles = try values.decodeIfPresent([String: String].self, forKey: .sessionTitles) ?? [:]
        autoNamedSessions = try values.decodeIfPresent(Set<String>.self, forKey: .autoNamedSessions) ?? []
        starred = try values.decodeIfPresent([SessionReference].self, forKey: .starred) ?? pinned.map(\.session)
        sidebarProjectLocations = try values.decodeIfPresent([String: SidebarProjectLocation].self, forKey: .sidebarProjectLocations) ?? [:]
        archivedTerminals = try values.decodeIfPresent(Set<SessionReference>.self, forKey: .archivedTerminals) ?? []
        selectedTerminalID = try values.decodeIfPresent(String.self, forKey: .selectedTerminalID)
        selectedGroupID = try values.decodeIfPresent(UUID.self, forKey: .selectedGroupID)
        reviewedRevisions = try values.decode([String: UInt64].self, forKey: .reviewedRevisions)
        destination = try values.decodeIfPresent(WorkspaceDestination.self, forKey: .destination) ?? (selectedTerminalID == nil ? .home : .session)
        lastSessionByGroup = try values.decodeIfPresent([String: String].self, forKey: .lastSessionByGroup) ?? [:]
        reviewedKimiUpdates = try values.decodeIfPresent([String: String].self, forKey: .reviewedKimiUpdates) ?? [:]
    }

    public mutating func toggleStar(_ reference: SessionReference) {
        if starred.contains(reference) { starred.removeAll { $0 == reference } }
        else { starred.append(reference) }
    }
    public func displayTitle(_ title: String, for reference: SessionReference) -> String {
        sessionTitles[reference.id] ?? title
    }
    public mutating func rename(_ reference: SessionReference, title: String) {
        let value = title.trimmingCharacters(in: .whitespacesAndNewlines)
        sessionTitles[reference.id] = value.isEmpty ? nil : value
    }
    public mutating func removeSession(_ reference: SessionReference) {
        dashboardSeen.removeValue(forKey: reference.id)
        sessionTitles.removeValue(forKey: reference.id)
        sidebarProjectLocations.removeValue(forKey: reference.id)
        autoNamedSessions.remove(reference.id)
        starred.removeAll { $0 == reference }; archivedTerminals.remove(reference)
        pinned.removeAll { $0.session == reference }
        for index in groups.indices { groups[index].sessions.removeAll { $0 == reference } }
        lastSessionByGroup = lastSessionByGroup.filter { $0.value != reference.id }
        reviewedRevisions.removeValue(forKey: reference.id); reviewedKimiUpdates.removeValue(forKey: reference.id)
        if selectedTerminalID == reference.id { selectedTerminalID = nil; destination = .home }
    }

    public func kimiSection(_ session: KimiSession, on hostID: UUID) -> WorkQueueSection {
        let ref = SessionReference(hostID: hostID, terminalID: session.id, kind: .kimi)
        return SessionTurn(kimi: session).section(reviewed: reviewedKimiUpdates[ref.id])
    }
    public func nativeSection(_ session: NativeAgentSession, on hostID: UUID) -> WorkQueueSection {
        let ref = SessionReference(hostID: hostID, terminalID: session.id, kind: session.provider)
        return SessionTurn(native: session).section(reviewed: reviewedKimiUpdates[ref.id])
    }
    public mutating func markReviewed(_ session: KimiSession, on hostID: UUID) {
        guard kimiSection(session, on: hostID) == .review else { return }
        reviewedKimiUpdates[SessionReference(hostID: hostID, terminalID: session.id, kind: .kimi).id] = session.updatedAt
    }

    public mutating func markReviewed(_ snapshot: NativeAgentSnapshot, on hostID: UUID) {
        guard !snapshot.busy, snapshot.interactions.isEmpty, snapshot.error == nil, snapshot.completed > 0 else { return }
        let id = SessionReference(hostID: hostID, terminalID: snapshot.id, kind: snapshot.provider).id
        // A catalog can already know about a newer completion than the displayed transcript.
        if let previous = reviewedKimiUpdates[id].flatMap(Int.init), snapshot.completed <= previous { return }
        reviewedKimiUpdates[id] = String(snapshot.completed)
    }
}

public enum WorkspaceFile {
    public static func load(from url: URL) throws -> LocalWorkspace {
        guard FileManager.default.fileExists(atPath: url.path) else { return LocalWorkspace() }
        return try JSONDecoder().decode(LocalWorkspace.self, from: Data(contentsOf: url))
    }
    public static func save(_ workspace: LocalWorkspace, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(workspace).write(to: url, options: .atomic)
    }
}

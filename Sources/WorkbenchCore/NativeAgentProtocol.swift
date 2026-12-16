import Foundation

public enum NativeAgentWire {
    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try KimiWire.decoder().decode(Response<T>.self, from: data).value
    }
    private struct Response<T: Decodable>: Decodable {
        let value: T
        private enum CodingKeys: String, CodingKey { case id, error }
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            if try container.decodeIfPresent(String.self, forKey: .id) == nil,
               let error = try container.decodeIfPresent(String.self, forKey: .error) {
                throw WorkbenchError(error)
            }
            value = try T(from: decoder)
        }
    }
}

public struct NativeSnapshotResponse: Decodable {
    public let snapshot: NativeAgentSnapshot?
    private enum CodingKeys: String, CodingKey { case unchanged }
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        snapshot = try container.decodeIfPresent(Bool.self, forKey: .unchanged) == true
            ? nil : NativeAgentSnapshot(from: decoder)
    }
}

public struct NativeAgentSession: Decodable, Identifiable, Equatable {
    public let id: String
    public let provider: SessionKind
    public let title: String
    public let cwd: String
    public let busy: Bool
    public let archived: Bool
    public let updated: Double
    public let completed: Int
    public let pending: Int
    public let model: String
    public let qoderRequestedModel: String?
    public let error: String?
    public let cancelled: Bool?
    public let permission: PermissionCapability?
    public let thinking: String?
    public let context: ContextUsage?
    public let turnId: String?
    public let turnState: String?
    public let steer: Bool?
    /// The bridge's own verdict that the runtime owes an answer and has said nothing
    /// past its threshold (bridge protocol 16). Absent from older bridges, and never
    /// set while the turn waits on the reader: a turn that keeps running and can still
    /// finish is not a failed turn.
    public let stalled: Bool?
    /// Wall-clock start of that silence; nil unless `stalled`.
    public let stalledSince: Double?
    /// Subagents still queued or running. Absent from bridges before protocol 7.
    public let runningSubagents: Int?
    public var status: String {
        pending > 0 ? L("等你处理") : stalled == true ? L("无响应") : busy ? L("运行中")
            : error != nil ? L("出错") : cancelled == true ? L("已停止") : L("就绪")
    }
    public var budget: ContextBudget? { ContextBudget(used: context?.tokens, limit: context?.limit) }
}

/// Raw usage as the runtime reported it. Absent until a turn has run, which is why
/// both fields are optional rather than defaulting to zero.
public struct ContextUsage: Decodable, Equatable, Sendable {
    public let tokens: Int?
    public let limit: Int?
    public let reportedAt: Double?
}
public struct NativeAgentSnapshot: Decodable {
    public let id: String
    public let provider: SessionKind
    public let title: String
    public let cwd: String
    public let busy: Bool
    public let revision: Int
    public let completed: Int
    public let model: String
    public let qoderRequestedModel: String?
    public var messages: [KimiMessage]
    public var history: NativeHistoryWindow?
    public let interactions: [JSONValue]
    public let error: String?
    public let permission: PermissionCapability?
    public let thinking: String?
    public let context: ContextUsage?
    /// Terminal evidence can arrive in the selected snapshot before the catalog.
    public let turnId: String?
    public let turnState: String?
    /// The bridge's verdict that the runtime stopped answering (bridge protocol 16);
    /// absent from older bridges and while the turn waits on the reader.
    public let stalled: Bool?
    public let stalledSince: Double?
    /// Absent for runtimes that never announce commands, which is different from a
    /// runtime that announced an empty list.
    public let commands: [AgentCommand]?
    public let commandResult: NativeCommandResult?
    /// The live subagent roster (bridge protocol 7): at most 32 entries ordered by
    /// start, covering the latest main turn, anything still queued or running and
    /// anything a pending interaction names. nil from older bridges. A response
    /// that carries the key replaces the roster wholesale; `applying(to:)` keeps
    /// the previous roster when the key is absent.
    public private(set) var subagents: [NativeSubagent]?
    public var budget: ContextBudget? { ContextBudget(used: context?.tokens, limit: context?.limit) }
}

public struct NativeCommandResult: Decodable {
    public let id: String
    public let status: String
    public let error: String?
}

public struct NativeRequestReceipt: Decodable {
    public let id: String
    public let status: String
    public let error: String?
    /// The server marks real steering receipts; a promoted prompt has no steer mode.
    public let mode: String?
    public let runtimeTurnId: String?
    public let turnId: String?
    public var activeTurnId: String { runtimeTurnId ?? turnId ?? id }
}

/// Absolute message positions belong to one bridge history epoch. Legacy full
/// responses have no window and remain readable by the same client.
public struct NativeHistoryWindow: Decodable {
    public let epoch: String
    public var start: Int
    public let total: Int
    public let end: Int
    public let indices: [Int]?
    public let baseRevision: Int?

    // Local coverage of the joined pages. Only the bridge's fields are decoded.
    fileprivate var joinedRevision: Int?
    private enum CodingKeys: String, CodingKey { case epoch, start, total, end, indices, baseRevision }

    /// Patches `window`, the messages held from absolute index `start`, with
    /// `changes` in ascending index order: an index inside the window replaces,
    /// the index just past it appends. The result is cut to `total` and must end
    /// exactly there. Session snapshots and subagent transcripts share these checks.
    static func merge(_ window: [KimiMessage], start: Int, total: Int,
                      changes: [(index: Int, message: KimiMessage)]) throws -> [KimiMessage] {
        guard total >= start else { throw WorkbenchError("Invalid transcript delta base") }
        var combined = Array(window.prefix(total - start))
        var last = start - 1
        for (index, message) in changes {
            guard index > last, index >= start, index < total,
                  index - start <= combined.count else { throw WorkbenchError("Invalid transcript delta position") }
            let offset = index - start
            if offset == combined.count { combined.append(message) } else { combined[offset] = message }
            last = index
        }
        guard combined.count == total - start else { throw WorkbenchError("Incomplete transcript delta") }
        return combined
    }
}

extension NativeAgentSnapshot {
    public var hasOlder: Bool { (history?.start ?? 0) > 0 }
    /// A late page can predate edits outside the last poll's narrower window.
    public var deltaRevision: Int { history?.joinedRevision ?? revision }

    public func applying(to previous: NativeAgentSnapshot?) throws -> NativeAgentSnapshot {
        var result = self
        // Only a response that carries the roster replaces it.
        if result.subagents == nil, let previous, previous.id == id { result.subagents = previous.subagents }
        guard let window = history, let indices = window.indices else { return result }
        guard let previous, previous.id == id, let old = previous.history,
              old.epoch == window.epoch, previous.deltaRevision == window.baseRevision, revision >= previous.revision,
              old.start == window.start, window.total >= old.start,
              indices.count == messages.count else { throw WorkbenchError("Invalid transcript delta base") }
        result.messages = try NativeHistoryWindow.merge(previous.messages, start: old.start, total: window.total,
                                                        changes: zip(indices, messages).map { ($0, $1) })
        result.history?.start = old.start
        return result
    }

    public func prepending(_ page: NativeAgentSnapshot) throws -> NativeAgentSnapshot {
        guard page.id == id, let old = history, let window = page.history,
              window.indices == nil, window.epoch == old.epoch,
              window.end == old.start, window.start < old.start,
              page.messages.count == old.start - window.start else { throw WorkbenchError("Invalid history page") }
        var result = self
        result.messages = page.messages + messages
        result.history?.start = window.start
        // Keep the live revision and roster. Ask for changes since the oldest
        // page, including when several pages were batched before publication.
        result.history?.joinedRevision = min(deltaRevision, page.deltaRevision)
        return result
    }

    /// The roster entry `key` names: its id, its task id or one of its tool use ids.
    public func subagent(matching key: String) -> NativeSubagent? {
        subagents?.first { $0.matches(key) }
    }
}

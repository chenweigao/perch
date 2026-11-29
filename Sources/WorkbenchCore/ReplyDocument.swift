import Foundation
#if canImport(CoreFoundation)
import CoreFoundation
#endif
import Markdown

/// A semantic document shared by all native conversation providers.
public enum ReplyBlock: Equatable, Sendable {
    case paragraph([ReplyInline])
    case heading(Int, [ReplyInline])
    case code(language: String, source: String)
    /// Display math ($$…$$ / \[…\]); the formula is one atomic block.
    case math(String)
    indirect case list([ReplyListItem])
    indirect case quote([ReplyBlock])
    case table(headers: [[ReplyInline]], rows: [[[ReplyInline]]], alignments: [ReplyAlignment])
    /// GitHub-style alert quote (> [!NOTE] …): kind drives the tinted chrome.
    case alert(kind: ReplyAlertKind, [ReplyBlock])
    case rule
}

public enum ReplyAlertKind: String, Equatable, CaseIterable, Sendable {
    case note, tip, important, warning, caution
}

/// `> [!NOTE]`-style alert detection (ccgui remark-github-alerts parity).
public enum ReplyAlert {
    /// The first line of a quote starts with [!TYPE]; the marker is consumed.
    public static func rewrite(_ blocks: [ReplyBlock]) -> (ReplyAlertKind, [ReplyBlock])? {
        guard case .paragraph(let runs) = blocks.first,
              let first = runs.first, first.text.hasPrefix("[!"),
              let close = first.text.firstIndex(of: "]") else { return nil }
        let marker = first.text.dropFirst(2).prefix(upTo: close).lowercased()
        guard let kind = ReplyAlertKind(rawValue: String(marker)) else { return nil }
        var rest = runs
        var head = first
        head.text = String(first.text[first.text.index(after: close)...])
            .trimmingCharacters(in: .init(charactersIn: " \n"))
        if head.text.isEmpty { rest.removeFirst() } else { rest[0] = head }
        // The soft break after the marker line is layout, not content.
        if rest.first?.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
            rest.removeFirst()
        }
        var inner = blocks
        if rest.isEmpty { inner.removeFirst() } else { inner[0] = .paragraph(rest) }
        return (kind, inner)
    }
}

public struct ReplyListItem: Equatable, Sendable {
    public let marker: String
    public let blocks: [ReplyBlock]
}

public struct ReplyInline: Equatable, Hashable, Sendable {
    public var text: String
    public var strong = false
    public var emphasis = false
    public var code = false
    public var strikethrough = false
    public var link: URL?
    /// Inline TeX ($…$ / \(…\)); the text carries the object replacement char.
    public var math: String? = nil

    public init(text: String, strong: Bool = false, emphasis: Bool = false, code: Bool = false,
                strikethrough: Bool = false, link: URL? = nil, math: String? = nil) {
        self.text = text
        self.strong = strong
        self.emphasis = emphasis
        self.code = code
        self.strikethrough = strikethrough
        self.link = link
        self.math = math
    }
}

public enum ReplyDocument {
    /// Process-wide memoization of `linkMatches`, keyed on the exact UTF-8 bytes of
    /// the run text being detected. A reference type so the recursive `blocks` walk
    /// shares one table.
    ///
    /// Round 9 replaces round 7's per-parse table with this one. The shape is
    /// deliberately copied from `RenderedSourceCache` rather than invented: the same
    /// byte-exact key discipline, the same `Hasher.combine(bytes:)` hashing over a
    /// contiguous buffer, the same lock → produce-outside-the-lock → re-check
    /// generation → insert → batch-LRU sequence, the same 32 MiB default budget and
    /// the same `NSLocale.currentLocaleDidChangeNotification` invalidation. Two
    /// caches in one product that solved the same five problems in different ways
    /// would be a defect, not a choice.
    ///
    /// **What round 7's locality bought, and what now pays for it instead.** The
    /// per-parse table argued that a lifetime of one parse removes the *cross-call*
    /// hazards: never reachable from another call or another thread, so it needed no
    /// lock and no locale-generation invalidation, and it could not serve a result
    /// computed under a stale environment. **Those hazards are real, and this type
    /// re-introduces every one of them.** Each is discharged explicitly rather than
    /// avoided: reachability from other threads → `lock`; a result computed under a
    /// stale environment → `generation`, checked on hit *and* again before insert;
    /// unbounded growth → `byteBudget`, with batch-LRU eviction and refusal to admit
    /// a single value whose cost exceeds the whole budget. What locality did give for
    /// free and cannot be recovered is *scope*: a wrong entry here can outlive the
    /// parse that made it.
    ///
    /// **The purity assumption got wider, and this says so.** Memoization preserves
    /// output only if `linkMatches` returns the same matches for the same input *at
    /// every point in the process*. As `RenderedSourceCache.swift` spells out, the
    /// process-level `static let` detector establishes that it is CONSTRUCTED once;
    /// that its `matches` never consults runtime-mutable locale state is a platform
    /// semantics assumption the `static` does not prove, and link state feeds
    /// ReplyMath's math-split admission, so detector behavior is not irrelevant to
    /// the parsed result. Round 7's per-parse scope *shrank* the window in which that
    /// assumption could break. **This table widens it to the whole process lifetime**
    /// — a new semantic risk relative to round 7, not a continuation of the old one.
    /// The generation counter bounds it only for locale changes the system actually
    /// reports. Nothing here should be read as a non-regression guarantee.
    ///
    /// **Contention was measured on a prototype, not on this code.** Round 8 timed an
    /// instrumented process-wide table of this shape on the 16k cold find-bar
    /// fixture: the primary thread's own lock-region time per acquisition rose by
    /// +106.694 ns corrected / +107.119 ns raw at two concurrent searches (both
    /// series 7 slow / 0 fast, ranges disjoint), extrapolating to at most +20.282ms
    /// on top of a 23.206ms single-search cost — 18.01% of the pre-committed refute
    /// line. **Read that with its three limits**: it was an *instrumented prototype*,
    /// not this implementation; the interval is an *inclusive* contention cost; and
    /// the total is an *extrapolation over a workload that was not measured*, since
    /// the two arms did different amounts of detection work. Round 8 accordingly
    /// recorded the concurrency cost limb as **not established**, so this comment
    /// must not be read as "measured, no problem" — only as "measured on a prototype,
    /// scope and limits in the round-8 page §6.4".
    ///
    /// Keys are exact UTF-8 bytes, never a normalized, case-folded or trimmed form.
    /// The reason is the contract, not a proof of purity: byte-identical input is the
    /// only condition under which a cached result is *known* to be identical, so a
    /// canonicalizing key would make the cache correct only under an extra assumption
    /// about the detector. (A NFC-normalized key is not hypothetical — it was run as a
    /// mutation and it produced wrong link text and an out-of-bounds UTF-16
    /// subscript; the equivalence oracle carries canonically-equivalent-but-byte-
    /// distinct inputs to catch that class.)
    public final class LinkMatchMemo: @unchecked Sendable {
        /// The process-wide table `parse` uses by default. Callers that must observe
        /// a cold table — benchmarks, the equivalence oracle — inject a fresh
        /// instance instead; the default argument keeps every existing call site
        /// unchanged. Same injection shape as `ConversationSearch.init(renderedCache:)`.
        public static let shared = LinkMatchMemo()

        /// Estimated byte budget for stored matches (an estimate, not a hard RSS
        /// limit — see `cost`).
        public let byteBudget: Int

        /// Eviction stops here rather than at `byteBudget`, leaving headroom so that one
        /// sort buys many subsequent inserts instead of exactly one.
        ///
        /// Without this margin a table that reaches its budget parks a few bytes under it,
        /// so *every* following insert crosses the line again and pays a full O(N log N)
        /// sort of the whole table under the lock to evict a single entry. Round 9 measured
        /// that steady state directly: **42.157ms per insert** at ~548,000 entries, one sort
        /// and one eviction per insert, `estimated_bytes` pinned permanently at 32 bytes under
        /// a 32 MiB budget, and a fill loop targeting exactly the budget never terminating.
        /// One real cold search with the table at the line cost **17,453.914ms** against
        /// **837.240ms** for the same search on an empty table — an excess of 16,616.674ms,
        /// about 344x the round-9 acceptance threshold of 48.2865ms, which is why that round
        /// was deferred despite passing all five of its A/B criteria.
        ///
        /// The shape was inherited from `RenderedSourceCache`, which has the same missing
        /// margin. **This round changes only `LinkMatchMemo`**, so the product now has two
        /// eviction policies; that inconsistency is recorded as a deferral cost rather than
        /// quietly left undiscovered.
        ///
        /// Only the **stop** condition uses this value. The **trigger** remains
        /// `estimatedBytes > byteBudget`, so the usable cache is not shrunk — lowering the
        /// trigger would be a budget reduction, which round 8 ruled out and which would
        /// invalidate the amortisation arithmetic this margin is based on.
        public let lowWaterBytes: Int

        private struct Node {
            let matches: [(range: NSRange, url: URL)]
            let cost: Int
            var lastUse: UInt64
            let generation: Int
        }

        /// Table key: the run text's exact UTF-8 bytes. Equality stays byte-wise
        /// (never canonical); hashing goes through `Hasher.combine(bytes:)` over the
        /// contiguous buffer rather than the per-element `Array<UInt8>` walk, as
        /// `RenderedSourceCache.SourceKey` does and for the reason recorded there.
        public struct MatchKey: Hashable {
            public let bytes: [UInt8]
            public init(_ bytes: [UInt8]) { self.bytes = bytes }
            public func hash(into hasher: inout Hasher) {
                bytes.withUnsafeBufferPointer { hasher.combine(bytes: UnsafeRawBufferPointer($0)) }
            }
            public static func == (lhs: MatchKey, rhs: MatchKey) -> Bool { lhs.bytes == rhs.bytes }
        }

        /// Standing in for a retained `URL`'s object header plus a typical short
        /// absolute string. An estimate; see `cost`.
        private static let urlObjectOverheadBytes = 48

        /// Cost model — an ESTIMATE, not RSS. The shape follows the product's own
        /// `RenderedSourceCache` (`produced.utf16.count * 2 + key.bytes.count`): the
        /// stored key's bytes plus a per-unit charge for the value. The per-unit
        /// charge is explicit here instead of a UTF-16 length because the value is
        /// `[(NSRange, URL)]`: `MemoryLayout<NSRange>.size` (16 on 64-bit, two `Int`s)
        /// plus `urlObjectOverheadBytes`. Only the key-bytes term is exact.
        ///
        /// This is deliberately NOT the round-8 probe's `keyBytes + 32 × matches`:
        /// that constant belonged to a throwaway harness, and mixing the two would
        /// make round 8's occupancy figure and this cache's silently incomparable.
        /// **Because the constant differs, round 8's "0.588202 MiB of 32 MiB" does not
        /// transfer to this implementation** — the round-9 memory measurement has to
        /// re-establish it against real values rather than inherit it.
        private static func cost(keyBytes: Int, matches: [(range: NSRange, url: URL)]) -> Int {
            keyBytes + matches.count * (MemoryLayout<NSRange>.size + urlObjectOverheadBytes)
        }

        private let lock = NSLock()
        private var table: [MatchKey: Node] = [:]
        private var estimatedBytes = 0
        private var tick: UInt64 = 0
        private var generation = 0
        private var localeObserver: NSObjectProtocol?

        /// - Parameters:
        ///   - byteBudget: the hard ceiling; eviction is *triggered* above it, unchanged.
        ///   - lowWaterRatio: eviction *stops* at `byteBudget * lowWaterRatio`. Defaults to
        ///     0.9, which round 10's pre-registered arithmetic picked before measuring: the
        ///     measured constants (42.157ms per sort, 10,676 inserts per cold search,
        ///     62.050 bytes per entry, 48.2865ms threshold) put the mathematical minimum
        ///     margin at ~1.73% of budget, and 10% gives a 5.80x safety factor while keeping
        ///     the per-cycle eviction volume at ~54,077 entries rather than the ~108,153 a
        ///     20% margin would drop. `1.0` reproduces the pre-margin behaviour exactly, so
        ///     tests and A/B arms can select either policy through this one parameter.
        ///
        ///     Out-of-range ratios are **clamped, not trapped**: a `precondition` failure
        ///     aborts the whole check suite (rc=132) instead of reporting one failure, which
        ///     round 7 hit, so an unusable ratio is brought into `[0, 1]` and the effective
        ///     result is observable through `lowWaterBytes`. Clamping is handling, not
        ///     refusal, and is described as such.
        public init(byteBudget: Int = 32 * 1024 * 1024, lowWaterRatio: Double = 0.9) {
            self.byteBudget = byteBudget
            let clamped = min(1.0, max(0.0, lowWaterRatio.isFinite ? lowWaterRatio : 1.0))
            self.lowWaterBytes = min(byteBudget, max(0, Int(Double(byteBudget) * clamped)))
            localeObserver = NotificationCenter.default.addObserver(
                forName: NSLocale.currentLocaleDidChangeNotification, object: nil, queue: nil
            ) { [weak self] _ in
                guard let self else { return }
                self.lock.lock()
                self.generation += 1
                self.table.removeAll()
                self.estimatedBytes = 0
                self.lock.unlock()
            }
        }

        deinit {
            if let localeObserver {
                NotificationCenter.default.removeObserver(localeObserver)
            }
        }

        /// Current estimated stored bytes (cost-estimate convention above);
        /// observable for pins, diagnostics and the oracle's eviction witness.
        public var estimatedByteCount: Int {
            lock.lock()
            defer { lock.unlock() }
            return estimatedBytes
        }

        /// Read-only counters, snapshotted under the lock.
        ///
        /// These exist because a cache equivalence test that cannot see whether the
        /// cache was ever *used* passes trivially: a table that is never consulted and
        /// a table that is consulted and correct are indistinguishable by output alone.
        /// The round-9 oracle's non-empty witnesses need `hits` and `insertions` to
        /// assert that a warm parse really was served from the table, and the
        /// eviction/admission counters are what the round-9 memory measurement (§4.4's
        /// accumulated-eviction requirement) reads. They are the same quantities the
        /// round-8 instrumented prototype reported; keeping them here means the
        /// shipped table's behaviour is checkable rather than only the prototype's.
        ///
        /// Cost: one integer increment per operation, on paths that already hold the
        /// lock. They are never read on a hot path by product code.
        public struct Statistics: Equatable {
            public var hits = 0
            public var misses = 0
            public var insertions = 0
            public var evictionSorts = 0
            public var entriesEvicted = 0
            public var admissionsRejected = 0
            /// `hits + misses`; named because the round-8 measurements used it.
            public var acquisitions: Int { hits + misses }
        }

        private var stats = Statistics()

        public func statistics() -> Statistics {
            lock.lock()
            defer { lock.unlock() }
            return stats
        }

        /// The matches for `key`: the stored value on a byte-exact hit in the current
        /// generation, otherwise `produce()`'s result, stored if it fits the budget.
        ///
        /// `produce` runs OUTSIDE the lock, exactly as `RenderedSourceCache.rendered`
        /// does: it drives DataDetectors over the run text, and holding the lock
        /// across it would serialize independent searches. Concurrent misses on one
        /// key may detect it twice; both results are the same pure value and the last
        /// insert wins — benign. The generation is re-checked *after* `produce`
        /// returns, so a locale change during detection drops the result instead of
        /// storing it under a dead generation.
        public func matches(forKey key: MatchKey,
                            produce: () -> [(range: NSRange, url: URL)]) -> [(range: NSRange, url: URL)] {
            lock.lock()
            tick &+= 1
            let stamp = tick
            let currentGeneration = generation
            if let node = table[key], node.generation == currentGeneration {
                var refreshed = node
                refreshed.lastUse = stamp
                table[key] = refreshed
                stats.hits += 1
                lock.unlock()
                return node.matches
            }
            stats.misses += 1
            lock.unlock()

            let produced = produce()

            let cost = Self.cost(keyBytes: key.bytes.count, matches: produced)
            lock.lock()
            defer { lock.unlock() }
            guard generation == currentGeneration else { return produced }
            if cost <= byteBudget {
                if let replaced = table[key] {
                    estimatedBytes -= replaced.cost
                }
                tick &+= 1
                table[key] = Node(matches: produced, cost: cost, lastUse: tick, generation: currentGeneration)
                estimatedBytes += cost
                stats.insertions += 1
                if estimatedBytes > byteBudget {
                    evictLocked()
                }
            } else {
                stats.admissionsRejected += 1
            }
            return produced
        }

        /// Drops every entry (budget, generation and counters unchanged). Benchmarks
        /// and the oracle use fresh instances instead; this exists for diagnostics and
        /// pins, mirroring `RenderedSourceCache.removeAll()`.
        public func removeAll() {
            lock.lock()
            table.removeAll()
            estimatedBytes = 0
            lock.unlock()
        }

        /// Batch LRU: evict least-recently-used entries until at or under budget.
        /// Inherits `RenderedSourceCache`'s honest cost note: eviction stops exactly
        /// AT the budget with no low-water margin, so a table sitting at budget pays a
        /// full O(N log N) sort under the lock on every subsequent insert. Round 8
        /// measured that churn directly on a table of this shape — 0.25 MiB budget
        /// cost +842.257ms over 40,117 in-lock sorts — which is why `byteBudget` must
        /// not be lowered in production and why a low-water margin is left out of this
        /// round rather than quietly changing eviction semantics.
        private func evictLocked() {
            guard estimatedBytes > byteBudget else { return }
            stats.evictionSorts += 1
            let ordered = table.sorted { $0.value.lastUse < $1.value.lastUse }
            for (key, node) in ordered {
                // Round 10: stop at the low-water mark, not at the budget. This is the ONLY
                // behavioural change in this round. The `guard` above (the trigger) still
                // tests `byteBudget`, so the table is still allowed to fill to its ceiling
                // and the usable cache is unchanged; what changes is that one sort now buys
                // `byteBudget - lowWaterBytes` worth of headroom instead of one entry's worth.
                guard estimatedBytes > lowWaterBytes else { break }
                table.removeValue(forKey: key)
                estimatedBytes -= node.cost
                stats.entriesEvicted += 1
            }
        }
    }

    /// - Parameter memoizeLinkDetection: set false to bypass the memo entirely.
    ///   Both settings must produce byte-identical blocks — that equivalence is the
    ///   oracle this change is judged by, so the switch exists to make the two paths
    ///   comparable in tests rather than to offer a product mode. The test compares
    ///   UTF-8 bytes field by field, because `String ==` is canonical equality and
    ///   would be weaker than the byte-exact key it is judging.
    /// - Parameter linkMemo: which table to memoize into. Defaults to the
    ///   process-wide `.shared`; the oracle and benchmarks inject a fresh instance to
    ///   observe a cold table, and inject a small `byteBudget` to force eviction.
    ///   This is an injection point with a default, not a global mode flag — the same
    ///   shape as `ConversationSearch.init(renderedCache:)`.
    public static func parse(_ source: String, documentLinks: Bool = false,
                             memoizeLinkDetection: Bool = true,
                             linkMemo: LinkMatchMemo = .shared) -> [ReplyBlock] {
        blocks(Document(parsing: ReplyMath.normalizeDelimiters(source)), documentLinks: documentLinks,
               memo: memoizeLinkDetection ? linkMemo : nil)
    }

    private static func blocks(_ parent: Markup, documentLinks: Bool, listDepth: Int = 0,
                               memo: LinkMatchMemo?) -> [ReplyBlock] {
        parent.children.flatMap { blocks(from: $0, documentLinks: documentLinks, listDepth: listDepth, memo: memo) }
    }

    public static func blocks(from node: Markup, documentLinks: Bool = false,
                              linkMemo: LinkMatchMemo = .shared) -> [ReplyBlock] {
        blocks(from: node, documentLinks: documentLinks, listDepth: 0, memo: linkMemo)
    }

    private static func blocks(from node: Markup, documentLinks: Bool, listDepth: Int,
                               memo: LinkMatchMemo?) -> [ReplyBlock] {
            switch node {
            case let value as Paragraph:
                let runs = linkBareURLs(inlines(value, documentLinks: documentLinks), memo: memo)
                if let latex = ReplyMath.displayContent(runs.map(\.text).joined()) { return [.math(latex)] }
                return [.paragraph(ReplyMath.splitInline(runs))]
            case let value as Heading: return [.heading(value.level, linkBareURLs(inlines(value, documentLinks: documentLinks), memo: memo))]
            case let value as CodeBlock:
                // Remove the parser's terminal newline, preserving code indentation and blank lines.
                let code = value.code.hasSuffix("\n") ? String(value.code.dropLast()) : value.code
                return [.code(language: value.language ?? "", source: code)]
            case let value as OrderedList:
                return [.list(value.listItems.enumerated().map { index, item in
                    ReplyListItem(marker: "\(Int(value.startIndex) + index).", blocks: blocks(item, documentLinks: documentLinks, listDepth: listDepth + 1, memo: memo))
                })]
            case let value as UnorderedList:
                // Browser UA bullet ladder: disc, circle, then square (DSH keeps it).
                let bullet = ["•", "◦", "▪"][min(listDepth, 2)]
                return [.list(value.listItems.map { item in
                    ReplyListItem(marker: item.checkbox.map { $0 == .checked ? "☑" : "☐" } ?? bullet, blocks: blocks(item, documentLinks: documentLinks, listDepth: listDepth + 1, memo: memo))
                })]
            case let value as BlockQuote:
                let inner = blocks(value, documentLinks: documentLinks, listDepth: listDepth, memo: memo)
                if let (kind, content) = ReplyAlert.rewrite(inner) { return [.alert(kind: kind, content)] }
                return [.quote(inner)]
            case let value as Markdown.Table:
                let alignments: [ReplyAlignment] = value.columnAlignments.map {
                    switch $0 { case .center: return .center; case .right: return .trailing; default: return .leading }
                }
                return [.table(headers: value.head.cells.map { ReplyMath.splitInline(linkBareURLs(inlines($0, documentLinks: documentLinks), memo: memo)) }, rows: value.body.rows.map { $0.cells.map { ReplyMath.splitInline(linkBareURLs(inlines($0, documentLinks: documentLinks), memo: memo)) } }, alignments: alignments)]
            case is ThematicBreak: return [.rule]
            case let value as HTMLBlock: return [.paragraph([ReplyInline(text: value.rawHTML)])]
            default: return blocks(node, documentLinks: documentLinks, listDepth: listDepth, memo: memo)
            }
    }

#if canImport(Darwin)
    private static let linkDetector = try! NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
#else
    // NSDataDetector is unavailable in Linux Foundation. The detection only
    // keeps http/https matches, which this reproduces with the RFC 3986
    // character class after the scheme, plus trailing-punctuation trimming
    // the data detector also applies.
    private static let bareURLRegex = try! NSRegularExpression(pattern: "https?://[A-Za-z0-9\\-._~:/?#\\[\\]@!$&'()*+,;=%]+")
    private static let urlTrailingPunctuation: Set<Character> = [".", ",", ";", ":", "!", "?", "'", "\""]
#endif

    private static func linkMatches(in text: String, memo: LinkMatchMemo?) -> [(range: NSRange, url: URL)] {
        guard let memo else { return detectLinkMatches(in: text) }
        return memo.matches(forKey: LinkMatchMemo.MatchKey(Array(text.utf8))) { detectLinkMatches(in: text) }
    }

    private static func detectLinkMatches(in text: String) -> [(range: NSRange, url: URL)] {
        let ns = text as NSString
        let whole = NSRange(location: 0, length: ns.length)
#if canImport(Darwin)
        // The data detector reads its input through per-character bridging
        // (@objc __StringStorage.character(at:) and getCharacters(_:range:),
        // both paying String.UTF16View index conversions). Round-16 cold
        // find-bar attribution, nearest-product-frame accounting (archived
        // with the trace under docs/performance/20x-loop-rounds/round-16/):
        // linkMatches owns 66.6% of samples in total; the selected
        // bridge/DD hot leaves subtotal 26.6% of all samples, 97.6% of them
        // linkMatches-owned. Handing the detector the same characters in
        // contiguous UTF-16 storage lets it read the buffer directly;
        // detection results are unchanged (pinned by
        // checkLinkScanContiguousUTF16; isolated screening -34.8%).
        return linkDetector.matches(in: contiguousUTF16(text), range: whole).compactMap { match in
            guard let url = match.url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
            return (match.range, url)
        }
#else
        return bareURLRegex.matches(in: text, range: whole).compactMap { match in
            var range = match.range
            while range.length > 0 {
                let candidate = ns.substring(with: range)
                guard let last = candidate.last else { break }
                if urlTrailingPunctuation.contains(last) { range.length -= 1; continue }
                if last == ")", candidate.filter({ $0 == ")" }).count > candidate.filter({ $0 == "(" }).count { range.length -= 1; continue }
                break
            }
            guard range.length > 0, let url = URL(string: ns.substring(with: range)),
                  ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
            return (range, url)
        }
#endif
    }

#if canImport(Darwin)
    /// The same characters in contiguous UTF-16 storage: a materialized
    /// CFString that survives the String round trip, so Objective-C consumers
    /// scan the buffer directly instead of per-character Swift bridging. The
    /// empty string keeps its storage (no buffer to materialize).
    private static func contiguousUTF16(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        var chars = Array(text.utf16)
        let materialized = chars.withUnsafeMutableBufferPointer { buffer in
            CFStringCreateWithCharacters(nil, buffer.baseAddress!, CFIndex(buffer.count)) as NSString
        }
        return materialized as String
    }
#endif

    private static func linkBareURLs(_ runs: [ReplyInline], memo: LinkMatchMemo?) -> [ReplyInline] {
        runs.flatMap { run -> [ReplyInline] in
            guard run.link == nil, !run.code else { return [run] }
            let text = run.text as NSString
            let matches = linkMatches(in: run.text, memo: memo)
            guard !matches.isEmpty else { return [run] }
            var result: [ReplyInline] = []
            var offset = 0
            for match in matches {
                if match.range.location > offset {
                    var prefix = run
                    prefix.text = text.substring(with: NSRange(location: offset, length: match.range.location - offset))
                    result.append(prefix)
                }
                var link = run
                link.text = text.substring(with: match.range)
                link.link = match.url
                result.append(link)
                offset = NSMaxRange(match.range)
            }
            if offset < text.length {
                var suffix = run
                suffix.text = text.substring(from: offset)
                result.append(suffix)
            }
            return result
        }
    }

    private static func inlines(_ parent: Markup, documentLinks: Bool) -> [ReplyInline] {
        parent.children.flatMap { node -> [ReplyInline] in
            switch node {
            case let value as Markdown.Text: return [ReplyInline(text: value.string)]
            case is SoftBreak: return [ReplyInline(text: " ")]
            case is LineBreak: return [ReplyInline(text: "\n")]
            case let value as InlineCode: return [ReplyInline(text: value.code, code: true)]
            case let value as Strong: return inlines(value, documentLinks: documentLinks).map { var run = $0; run.strong = true; return run }
            case let value as Emphasis: return inlines(value, documentLinks: documentLinks).map { var run = $0; run.emphasis = true; return run }
            case let value as Strikethrough: return inlines(value, documentLinks: documentLinks).map { var run = $0; run.strikethrough = true; return run }
            case let value as Link:
                let url = value.destination.flatMap(URL.init(string:))
                let allowed = ["https", "http", "mailto"].contains(url?.scheme?.lowercased() ?? "")
                let file = value.destination.flatMap { ConversationFileReference(text: $0.removingPercentEncoding ?? $0) }
                return inlines(value, documentLinks: documentLinks).map { var run = $0; run.link = documentLinks ? value.destination.flatMap(DocumentLink.url) : (allowed ? url : file?.url); return run }
            case let value as Markdown.Image: return inlines(value, documentLinks: documentLinks) // Render alt text without fetching remote media.
            case let value as InlineHTML: return [ReplyInline(text: value.rawHTML)]
            default: return inlines(node, documentLinks: documentLinks)
            }
        }
    }
}

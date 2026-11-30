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
    /// Per-parse memoization of `linkMatches`. A reference type so the recursive
    /// `blocks` walk shares one table. That is a choice, not a requirement: the
    /// table case maps over headers and then over rows of cells, and nested
    /// synchronous `map`s do not by themselves preclude threading an `inout`
    /// parameter through them. The box was picked because it keeps the walk's
    /// signature uniform; no exclusivity violation was demonstrated for `inout`.
    ///
    /// The lifetime is a single parse. That removes the *cross-call* hazards a
    /// process-wide table would have: it is never reachable from another call or
    /// another thread, so it needs no lock and no locale-generation invalidation,
    /// and it cannot serve a result computed under a stale environment.
    ///
    /// What locality does NOT establish: the table's size is input-dependent. It
    /// holds a copied key plus the detected matches for every distinct eligible
    /// run text in the source, so a large source with high uniqueness produces a
    /// large table for the duration of that parse. There is no fixed byte ceiling
    /// and no independent peak-memory measurement backing one; "bounded" here
    /// means only "dies with the parse", not "small".
    ///
    /// A process-wide table would hit more often (modeled from the 16k cold
    /// find-bar attribution: 94.0% of detector calls vs 56.7% for this one). The
    /// attribution's two net figures — ~1231ms global vs ~748ms local, of a
    /// ~2190ms wall — are **modeled estimates, not upper bounds**: each subtracts
    /// a deliberately overstated table cost from a gross saving ceiling, so a
    /// cheaper bounded implementation could land above them, and neither may be
    /// quoted as a measured gain. Their ratio (60.8%) is a ratio of two modeled
    /// estimates, not a measured share of an implemented global variant. The
    /// global route would also carry a byte budget, eviction, a lock and
    /// locale-generation invalidation, plus ~178k acquisitions per search whose
    /// contention cost was never measured. Choosing local trades a modeled
    /// upside for removing that unmeasured risk, rather than pricing it.
    ///
    /// Keys are exact UTF-8 bytes, never a normalized, case-folded or trimmed
    /// form. The reason is the contract, not a proof of purity: byte-identical
    /// input is the only condition under which a cached result is *known* to be
    /// identical, so a canonicalizing key would make the cache correct only under
    /// an extra assumption about the detector. (A NFC-normalized key is not
    /// hypothetical — it was run as a mutation and it produced wrong link text and
    /// an out-of-bounds UTF-16 subscript; the equivalence oracle now carries
    /// canonically-equivalent-but-byte-distinct inputs to catch that class.)
    /// This follows `RenderedSourceCache.SourceKey`, which ships the same
    /// byte-exact-key discipline.
    ///
    /// Purity is an ASSUMPTION and it is load-bearing here, so it belongs in the
    /// inference rather than in a footnote: memoization preserves output only if
    /// `linkMatches` returns the same matches for the same input *at every point
    /// in the parse*. As `RenderedSourceCache.swift` spells out, the process-level
    /// `static let` detector establishes that it is CONSTRUCTED once; that its
    /// `matches` never consults runtime-mutable locale state is a platform
    /// semantics assumption the `static` does not prove. Scoping the table to one
    /// parse shrinks the window in which that assumption could break. It does not
    /// close it, and nothing here should be read as a non-regression guarantee.
    private final class LinkMatchMemo {
        var table: [[UInt8]: [(range: NSRange, url: URL)]] = [:]
        /// Whether `linkBareURLs` may serve a whole block from ONE detector call over the
        /// separator-joined run texts, instead of one call per run. Carried on the memo box
        /// because the memo already threads through every private hop down to `linkBareURLs`,
        /// so the switch needs no new parameter on four overloads. A `nil` memo therefore means
        /// "no memo AND no batching", which is the pre-change behaviour on both counts.
        let batchLinks: Bool

        init(batchLinks: Bool) {
            self.batchLinks = batchLinks
        }
    }

    /// - Parameter memoizeLinkDetection: set false to bypass the per-parse memo.
    ///   Both settings must produce byte-identical blocks — that equivalence is
    ///   the oracle this change is judged by, so the switch exists to make the two
    ///   paths comparable in tests rather than to offer a product mode. The test
    ///   compares UTF-8 bytes field by field, because `String ==` is canonical
    ///   equality and would be weaker than the byte-exact key it is judging.
    /// - Parameter batchLinkDetection: set false to detect links one inline run at a
    ///   time instead of one call per block over the separator-joined runs. Exactly
    ///   the same reasoning as above: both settings must produce byte-identical
    ///   blocks, and the switch exists so a test can compare the two paths rather
    ///   than to offer a product mode. It only takes effect when
    ///   `memoizeLinkDetection` is true, because the flag rides on the memo box;
    ///   with the memo off there is no batching either, which is the pre-change
    ///   behaviour on both counts.
    public static func parse(_ source: String, documentLinks: Bool = false,
                             memoizeLinkDetection: Bool = true,
                             batchLinkDetection: Bool = true) -> [ReplyBlock] {
        blocks(Document(parsing: ReplyMath.normalizeDelimiters(source)), documentLinks: documentLinks,
               memo: memoizeLinkDetection ? LinkMatchMemo(batchLinks: batchLinkDetection) : nil)
    }

    private static func blocks(_ parent: Markup, documentLinks: Bool, listDepth: Int = 0,
                               memo: LinkMatchMemo?) -> [ReplyBlock] {
        parent.children.flatMap { blocks(from: $0, documentLinks: documentLinks, listDepth: listDepth, memo: memo) }
    }

    public static func blocks(from node: Markup, documentLinks: Bool = false) -> [ReplyBlock] {
        blocks(from: node, documentLinks: documentLinks, listDepth: 0,
               memo: LinkMatchMemo(batchLinks: true))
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
        guard let memo = memo else { return detectLinkMatches(in: text) }
        let key = Array(text.utf8)
        if let hit = memo.table[key] { return hit }
        let detected = detectLinkMatches(in: text)
        memo.table[key] = detected
        return detected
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

    /// Splits one run at its detected links into prefix / link / suffix pieces.
    ///
    /// Extracted verbatim from the old `linkBareURLs` body so that the per-run path and the
    /// batched path below share ONE implementation. That is deliberate: the batched path's
    /// correctness argument is "same matches in, same pieces out", and sharing the splitter
    /// is what makes "same pieces out" true by construction rather than by two copies of the
    /// code happening to agree.
    private static func splitRunAtLinks(_ run: ReplyInline,
                                        _ matches: [(range: NSRange, url: URL)]) -> [ReplyInline] {
        guard !matches.isEmpty else { return [run] }
        let text = run.text as NSString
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

    /// Joins a block's detector-eligible runs with `linkBatchSeparator` so that ONE detector
    /// call serves the whole block instead of one call per run.
    ///
    /// Why: the 16k cold find-bar search spends 604.674ms — 44.36% of its wall — in link
    /// detection, across 77,334 calls averaging 20.25 UTF-16 characters. Decomposing that call
    /// gives roughly 6.55us of fixed per-call cost against 158ns per character, and the corpus
    /// averages 4.833 eligible runs per block, so collapsing those calls removes most of the
    /// fixed cost. The saving is per-call overhead, which is paid whether or not anything is
    /// found, so it does not depend on any property of the benchmark corpus.
    ///
    /// Joining changes what the detector sees: a URL cut in half by an inline boundary becomes
    /// whole, and neighbouring runs can merge into a link neither contained. Measured over
    /// 125,914 exhaustive boundary splits of real link-bearing run text (449,133 matches) and
    /// 48,000 real link-dense groups (282,660 matches), a newline join produced zero matches
    /// crossing a separator and zero runs differing from per-run detection, while the
    /// empty-separator control on the same data produced 95,040 crossings and 72,202 differing
    /// runs — so the comparison had the power to find a difference and found none.
    ///
    /// Correctness nevertheless does NOT rest on that measurement. Two guards make the whole
    /// group fall back to the per-run path:
    ///
    ///   1. Any eligible run whose text contains the separator. This is a real case, not a
    ///      hypothetical: `inlines` maps a cmark `LineBreak` to `ReplyInline(text: "\n")`, which
    ///      passes the `link == nil && !code` filter, so a hard line break inside a block puts
    ///      the separator in a run. U+FFFC measured equally clean but is rejected as a separator
    ///      for the same reason — `ReplyMath.split` uses it as the math object-replacement
    ///      character, so the product itself emits it as run text.
    ///   2. Any match that crosses a separator boundary, checked per match at runtime.
    ///
    /// The separator exists only inside the string handed to the detector and never enters any
    /// output text. Returning `nil` means "not batched"; the caller then runs the per-run path,
    /// so every fallback is to the exact previous behaviour.
    private static let linkBatchSeparator = "\n"

    private static func linkBareURLsBatched(_ runs: [ReplyInline],
                                           memo: LinkMatchMemo?) -> [ReplyInline]? {
        var eligible: [Int] = []
        eligible.reserveCapacity(runs.count)
        for index in runs.indices where runs[index].link == nil && !runs[index].code {
            eligible.append(index)
        }
        // One eligible run means one call either way, so batching would only add the join cost.
        guard eligible.count >= 2 else { return nil }
        for index in eligible where runs[index].text.contains(linkBatchSeparator) { return nil }

        var offsets: [Int] = []
        var lengths: [Int] = []
        offsets.reserveCapacity(eligible.count)
        lengths.reserveCapacity(eligible.count)
        var joined = ""
        // The offset is accumulated, NOT recomputed as `joined.utf16.count` each iteration.
        // The first version of this candidate did recompute it, which is O(length of the join
        // so far) per run and therefore O(n^2) per block; on the link-dense arm that alone cost
        // more than the detector calls it was meant to save, and the candidate measured SLOWER
        // than base. Caught by the A/B rather than by reading the code.
        var offset = 0
        let separatorLength = (linkBatchSeparator as NSString).length
        for (slot, index) in eligible.enumerated() {
            if slot > 0 {
                joined += linkBatchSeparator
                offset += separatorLength
            }
            offsets.append(offset)
            let length = (runs[index].text as NSString).length
            lengths.append(length)
            joined += runs[index].text
            offset += length
        }

        let matches = linkMatches(in: joined, memo: memo)

        // No fast path for an empty result: with zero matches every bucket stays empty and
        // splitRunAtLinks returns each run unchanged, so the general path already produces
        // exactly `runs`. Keeping one code path means the no-link case -- which is the common
        // case and the one the benchmark fixture is entirely made of -- is not a special case
        // whose equivalence has to be argued separately.
        // Bucket each match into its run, in the order the detector returned them, so each
        // bucket is still ascending by location and the shared splitter can consume it as-is.
        var buckets: [[(range: NSRange, url: URL)]] = Array(repeating: [], count: eligible.count)
        // Matches come back in ascending location order, so the owning run is found by advancing
        // a cursor instead of rescanning every offset for every match. The first version rescanned,
        // which is O(matches x runs) per block. The cursor's precondition is CHECKED, not assumed:
        // a match that starts before the previous one, or that starts before the cursor's run,
        // abandons the group, so a detector that ever returned unsorted matches would fall back to
        // the per-run path rather than silently bucket a match into the wrong run.
        var cursor = 0
        var previousStart = 0
        for match in matches {
            let start = match.range.location
            let end = start + match.range.length
            guard start >= previousStart else { return nil }
            previousStart = start
            while cursor < offsets.count && start >= offsets[cursor] + lengths[cursor] {
                cursor += 1
            }
            // A match that starts in no run, or that runs past the end of the run it starts in,
            // crossed a separator. Abandon the whole group rather than emit a partial result.
            guard cursor < offsets.count,
                  start >= offsets[cursor],
                  end <= offsets[cursor] + lengths[cursor] else { return nil }
            buckets[cursor].append((NSRange(location: start - offsets[cursor], length: match.range.length),
                                    match.url))
        }

        var result: [ReplyInline] = []
        result.reserveCapacity(runs.count)
        var slot = 0
        for index in runs.indices {
            if slot < eligible.count && eligible[slot] == index {
                result.append(contentsOf: splitRunAtLinks(runs[index], buckets[slot]))
                slot += 1
            } else {
                result.append(runs[index])
            }
        }
        return result
    }

    private static func linkBareURLs(_ runs: [ReplyInline], memo: LinkMatchMemo?) -> [ReplyInline] {
        if memo?.batchLinks == true, let batched = linkBareURLsBatched(runs, memo: memo) {
            return batched
        }
        return runs.flatMap { run -> [ReplyInline] in
            guard run.link == nil, !run.code else { return [run] }
            return splitRunAtLinks(run, linkMatches(in: run.text, memo: memo))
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

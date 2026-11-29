import Foundation
import WorkbenchCore

/// Round 9: the **process-wide** `LinkMatchMemo` must produce byte-identical blocks
/// to running with no memo at all — across parses, across locale generations, and
/// across threads.
///
/// This is NOT round 7's oracle with the serial numbers filed off. Round 7 judged
/// "within one parse, memo vs no memo". A per-parse table cannot even express
/// "across parses", because it did not survive one. The relations below (O1–O6) are
/// the new propositions, and each carries a non-empty witness (W1–W6) so that a run
/// which never touched the global path cannot pass by doing nothing.
///
/// What is shared with round 7 is only the byte-comparison method, in
/// `BlockBytesComparison.swift`: `String ==` is canonical equality and is therefore
/// WEAKER than the byte-exact key being judged.
///
/// Platform scope, stated up front: on Linux `detectLinkMatches` takes the
/// `bareURLRegex` path because Foundation has no `NSDataDetector`. Everything here
/// therefore runs on both platforms, but the *detector behaviour* it exercises is
/// only the product's on Darwin. Counts printed below are platform-dependent and
/// are never asserted against a cross-platform constant (W6).
func checkGlobalLinkMemoEquivalence() throws {
    var failures: [String] = []
    func expect(_ condition: Bool, _ message: String) {
        if !condition { failures.append(message) }
    }

    // MARK: - corpus
    //
    // Categories inherited from round 7's composition (entity decoding, encoding-
    // distinct pairs, structure, alerts, long runs, planted pure-text witnesses,
    // adversarial, deterministic fuzz) plus the two shapes round 7's corpus could
    // not contain because a per-parse table had no use for them: repeated sources
    // across passes, and sources shared between threads.

    // Entity decoding: `ReplyMath.normalizeDelimiters` runs BEFORE cmark, and cmark
    // decodes character references, so `&#36;` introduces a `$` that no scan of the
    // source bytes can see. This is the category round 6's review (B2) proved the
    // "provably safe shortcut" argument wrong about.
    let entityCases = [
        "见&#36;见 https://example.com/a y&#36;尾",
        "&#x24;x&#x24; https://e.com/a",
        "plain &amp; ampersand https://e.com/b",
        "&lt;tag&gt; around https://e.com/c",
        "mixed &#36; and $ and https://e.com/d",
        "nested <https://e.com/e> autolink",
    ]

    // Canonically equivalent but byte-distinct: the SAME text and the SAME url, spelled once with a
    // precomposed é (U+00E9 — 2 UTF-8 bytes, 1 UTF-16 unit) and once with e + combining acute (U+0301 —
    // 3 UTF-8 bytes, 2 UTF-16 units).
    //
    // The first draft of this corpus used two DIFFERENT urls here ("…/nfc" and "…/nfd"), so the strings
    // were byte-distinct but NOT canonically equivalent, and the O6 mutation survived: a canonicalizing
    // key still produced two different keys. The precondition below now asserts canonical equality
    // explicitly, so that mistake cannot recur silently.
    //
    // Sharing one url is also what makes the parse-level check discriminating rather than merely direct:
    // the two spellings have different UTF-16 lengths, so serving one's cached NSRanges to the other
    // yields wrong link text. A canonicalizing key is then visible through `parse`, not only through the
    // table API.
    let nfc = "caf\u{00E9} https://e.com/same"
    let nfd = "cafe\u{0301} https://e.com/same"
    let encodingDistinct = [nfc, nfd, "\u{FF41}bc https://e.com/fullwidth", "abc https://e.com/ascii"]

    // Structure: every block shape that routes runs through `linkBareURLs`, plus the
    // ones that deliberately do not, so the witness predicate cannot be fooled into
    // counting a run the detector never saw.
    let structuralCases = [
        "# heading https://e.com/h",
        "- item https://e.com/li\n- item two",
        "1. ordered https://e.com/ol\n2. second",
        "- [ ] checkbox https://e.com/cb",
        "> quote https://e.com/q",
        "> nested\n> > deep https://e.com/q2",
        "| h1 | h2 |\n| --- | --- |\n| https://e.com/t1 | cell |",
        "```\nfence https://e.com/code\n```",
        "`inline https://e.com/inlinecode`",
        "text\n\nhttps://e.com/para1\n\ntext again",
        "- list\n  - sub https://e.com/sub\n- back",
        "**bold https://e.com/bold** and *em https://e.com/em*",
    ]

    // Alerts. `ReplyAlert.rewrite` runs AFTER detection and trims the first run, so
    // an output-side witness that counted runs here would count something the
    // detector never saw. These are in the equivalence corpus and excluded from the
    // witness corpus.
    let alertCases = [
        "> [!NOTE]\n> note body https://e.com/note",
        "> [!WARNING]\n> warn body",
        "> [!TIP]\n> https://e.com/tip only",
    ]

    // Long single runs (~2KB), the worst case for one key's cost.
    let longRuns = (0..<3).map { i in
        String(repeating: "long\u{00E9}run\(i) ", count: 180) + " https://e.com/long\(i)"
    }

    // Planted pure-text witnesses: no `$`, no `<`, no backtick, no `[!`, no `&#`.
    // For these, and only these, the runs that come OUT of parse are provably the
    // same texts that went IN to the detector (see W5), so they can be counted.
    let plantedWitnesses = (0..<140).map { i in
        "witness text \(i) with plain words and no markup at all number \(i * 7)"
    }

    // Adversarial: URL at a run boundary, trailing punctuation, unbalanced parens,
    // schemes that must be filtered out, and non-ASCII adjacency.
    let adversarial = [
        "https://e.com/trail.",
        "https://e.com/trail,",
        "see (https://e.com/paren)",
        "see (https://e.com/paren(unbalanced",
        "ftp://e.com/filtered",
        // A `mailto:` case belonged here and was removed: this repository's publication check rejects
        // email-shaped literals in committed files, and obfuscating one to slip past a scanner would be
        // worse than dropping the case. Non-http scheme filtering is still covered by `ftp:`, `tel:` and
        // `file:` below, which exercise the same `["http","https"].contains(scheme)` branch.
        "tel:+15551234567",
        "file:///tmp/filtered",
        "https://e.com/中文路径",
        "prefixhttps://e.com/nospace",
        "https://e.com/a?b=c&d=e#f",
        "\u{00E9}https://e.com/accent",
    ]

    // Deterministic fuzz. A seeded LCG, not SystemRandomNumberGenerator: a witness
    // count that changes between runs cannot be asserted against anything.
    var seed: UInt64 = 0x5DEECE66D
    func next() -> UInt64 {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        return seed >> 11
    }
    let alphabet = Array("ab \u{00E9}$<>`/:.https-&#[!e\t\n")
    var fuzzCases: [String] = []
    for _ in 0..<3000 {
        let n = Int(next() % 40) + 1
        var s = ""
        for _ in 0..<n { s.append(alphabet[Int(next() % UInt64(alphabet.count))]) }
        fuzzCases.append(s)
    }

    let corpus = entityCases + encodingDistinct + structuralCases + alertCases
        + longRuns + plantedWitnesses + adversarial + fuzzCases
    // Sources used by the concurrency relation: a mix of repeated and distinct inputs.
    let threadCorpus = Array((0..<4).flatMap { _ in entityCases + structuralCases }.prefix(40))

    // MARK: - reference: no memo at all
    //
    // `memoizeLinkDetection: false` threads `memo: nil`, so every run goes straight
    // to `detectLinkMatches`. That is the cold reference for every relation below.
    func reference(_ source: String) -> [ReplyBlock] {
        ReplyDocument.parse(source, memoizeLinkDetection: false)
    }
    func sameBytes(_ a: [ReplyBlock], _ b: [ReplyBlock]) -> Bool { blocksBytesEqual(a, b) }

    // MARK: O1 — cross-parse warm equivalence, and W1 with it.

    let memo = ReplyDocument.LinkMatchMemo()
    var firstPassMismatches = 0
    for source in corpus {
        if !sameBytes(ReplyDocument.parse(source, linkMemo: memo), reference(source)) {
            firstPassMismatches += 1
        }
    }
    expect(firstPassMismatches == 0,
           "O1 cold pass: \(firstPassMismatches) source(s) differ from the no-memo reference")
    let afterCold = memo.statistics()

    // Second pass over the SAME corpus with the SAME table: now every lookup must be
    // served from it. W1 is not "hits > 0" — that would pass on a single accidental
    // duplicate. It is "the warm pass had ZERO misses and at least one acquisition",
    // which can only hold if the table really carried the cold pass's insertions.
    var warmPassMismatches = 0
    for source in corpus {
        if !sameBytes(ReplyDocument.parse(source, linkMemo: memo), reference(source)) {
            warmPassMismatches += 1
        }
    }
    expect(warmPassMismatches == 0,
           "O1 warm pass: \(warmPassMismatches) source(s) differ from the no-memo reference")
    let afterWarm = memo.statistics()
    let warmHits = afterWarm.hits - afterCold.hits
    let warmMisses = afterWarm.misses - afterCold.misses
    let warmAcquisitions = afterWarm.acquisitions - afterCold.acquisitions
    // A value whose cost exceeds the budget is never admitted, so it would miss on
    // every pass. Assert none were rejected before claiming zero misses is meaningful.
    expect(afterWarm.admissionsRejected == 0,
           "W1 precondition: \(afterWarm.admissionsRejected) admission(s) were rejected at the default budget, so a warm-pass miss would be legitimate")
    expect(afterCold.insertions > 0, "W1: the cold pass inserted nothing, so the table was never used")
    expect(warmAcquisitions > 0, "W1: the warm pass made no acquisitions at all")
    expect(warmMisses == 0,
           "W1: the warm pass missed \(warmMisses) of \(warmAcquisitions) lookups against a table that already held every key")
    expect(warmHits == warmAcquisitions,
           "W1: warm hits \(warmHits) != warm acquisitions \(warmAcquisitions)")

    // MARK: O2 — locale-generation invalidation, and W2 with it.

    // The product invalidates by observing NSLocale.currentLocaleDidChangeNotification,
    // which bumps the generation AND drops the table. Posting the real notification
    // exercises that path rather than a test-only hook, so no production switch is
    // needed (round-9 design §9.4).
    expect(memo.estimatedByteCount > 0, "W2 precondition: the table is empty before invalidation, so there is nothing to invalidate")
    NotificationCenter.default.post(name: NSLocale.currentLocaleDidChangeNotification, object: nil)
    expect(memo.estimatedByteCount == 0,
           "O2/W2: the locale notification did not drop the table (estimatedByteCount \(memo.estimatedByteCount))")
    let afterInvalidate = memo.statistics()
    var invalidatedMismatches = 0
    for source in corpus {
        if !sameBytes(ReplyDocument.parse(source, linkMemo: memo), reference(source)) {
            invalidatedMismatches += 1
        }
    }
    expect(invalidatedMismatches == 0,
           "O2: \(invalidatedMismatches) source(s) differ from the reference after invalidation")
    let afterRefill = memo.statistics()
    // W2 is "invalidation really emptied the table", not "the next pass happened to
    // miss": every acquisition after the drop must be a miss, and the miss count must
    // equal the cold pass's, which is the count a genuinely empty table produces.
    // W2 is "invalidation really emptied the table", not "the next pass happened to miss". The refill
    // pass must reproduce the COLD pass exactly — same misses (one per distinct key) and same hits (the
    // duplicates that occur within the corpus itself). Asserting zero hits here would be wrong: the
    // corpus repeats run texts within a single source, so a cold table still hits on the second
    // occurrence. What must be zero is any hit that a cold table would not also have had.
    let refillHits = afterRefill.hits - afterInvalidate.hits
    let refillMisses = afterRefill.misses - afterInvalidate.misses
    expect(refillMisses == afterCold.misses,
           "W2: refilling an invalidated table produced \(refillMisses) misses, the cold table produced \(afterCold.misses) — invalidation did not restore a cold state")
    expect(refillHits == afterCold.hits,
           "W2: the refill pass had \(refillHits) hits against the cold pass's \(afterCold.hits) — \(refillHits - afterCold.hits) hit(s) survived a locale-generation invalidation")

    // MARK: O3 — cross-thread equivalence, and W4 with it.
    //
    // Round 8 established that concurrent calls into the process-wide NSDataDetector
    // already happen today (ConversationSearch defaults to RenderedSourceCache.shared,
    // whose `rendered` unlocks before calling produce, and produce calls parse). What
    // round 9 adds is many threads sharing ONE RESULT TABLE. That is the new risk
    // surface, and it is what this relation judges. It does not, and must not be read
    // as, a proof that NSDataDetector.matches is thread-safe.

    let threadCount = 4
    let shared = ReplyDocument.LinkMatchMemo()
    // Shared mutable state lives in reference-type boxes rather than in captured `var`s: capturing a `var`
    // in concurrently-executing closures is a warning today and an error in the Swift 6 language mode, and
    // round 9's rule is that a candidate introduces no new warnings.
    let barrier = ArrivalBarrier(count: threadCount)
    let mismatches = MismatchBox()
    let group = DispatchGroup()
    for t in 0..<threadCount {
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            // Real overlap, not "started at roughly the same time": every thread waits here until all of
            // them have arrived, then they parse simultaneously. The wait is bounded so a barrier that
            // never completes fails the check instead of hanging CI.
            barrier.arriveAndWait()
            var bad = 0
            var i = t
            while i < threadCorpus.count {
                let source = threadCorpus[i]
                if !blocksBytesEqual(ReplyDocument.parse(source, linkMemo: shared),
                                     ReplyDocument.parse(source, memoizeLinkDetection: false)) {
                    bad += 1
                }
                i += threadCount
            }
            if bad > 0 { mismatches.add(bad) }
            group.leave()
        }
    }
    group.wait()
    let overlapped = barrier.overlapped
    let threadMismatches = mismatches.values
    expect(overlapped == threadCount,
           "W4: only \(overlapped) of \(threadCount) threads reached the barrier, so the parses may not have overlapped at all")
    expect(threadMismatches.isEmpty,
           "O3: \(threadMismatches.reduce(0, +)) result(s) across \(threadMismatches.count) thread(s) differ from the single-threaded reference")
    let sharedStats = shared.statistics()
    expect(sharedStats.hits > 0,
           "W4: the shared table recorded no hits across \(threadCount) threads, so the threads never actually shared a warm entry")
    expect(sharedStats.acquisitions > 0, "W4: the shared table recorded no acquisitions")

    // MARK: O4 — eviction correctness, and W3 with it.
    //
    // Driven on the table directly rather than through parse, because forcing eviction
    // through parse would need a corpus whose total cost exceeds 32 MiB. The budget
    // here admits only a few entries, so eviction fires on nearly every insert.
    // Budget 400 with three small "hot" keys (cost 69 each = 207) plus a stream of larger "cold" keys
    // (cost ~137 each). Two cold entries overflow the budget, so eviction fires on nearly every insert,
    // while the hot keys stay most-recently-used and survive — which is what makes `hits > 0` reachable.
    //
    // The first draft of this test used sixty distinct keys of similar size and asserted `hits > 0`. It
    // recorded ZERO hits: with a working set far larger than the budget, every key was evicted before it
    // repeated, so the table thrashed and never hit once. The assertion was right to demand a hit and
    // wrong about which workload could produce one — a witness that the mechanism cannot trigger is not a
    // witness, and "the test failed" was the correct reading, not "the product is broken".
    let tiny = ReplyDocument.LinkMatchMemo(byteBudget: 400)
    func key(_ s: String) -> ReplyDocument.LinkMatchMemo.MatchKey { .init(Array(s.utf8)) }
    func matches(_ n: Int, _ tag: String) -> [(range: NSRange, url: URL)] {
        (0..<n).map { (NSRange(location: $0, length: 1), URL(string: "https://e.com/\(tag)/\($0)")!) }
    }
    let hotKeys = (0..<3).map { key("hot-\($0)") }
    let hotValue = matches(1, "hot")
    var evictMismatches = 0
    for i in 0..<40 {
        for hk in hotKeys {
            let got = tiny.matches(forKey: hk) { hotValue }
            if got.count != hotValue.count { evictMismatches += 1 }
        }
        let ck = key("cold-\(i)")
        let expected = matches(2, "cold\(i)")
        let got = tiny.matches(forKey: ck) { expected }
        if got.count != expected.count
            || zip(got, expected).contains(where: { $0.0.location != $1.0.location || $0.1 != $1.1 }) {
            evictMismatches += 1
        }
    }
    expect(evictMismatches == 0, "O4: \(evictMismatches) value(s) changed under eviction pressure")
    let tinyStats = tiny.statistics()
    expect(tinyStats.evictionSorts > 0, "W3: eviction never fired (evictionSorts == 0) — a mechanism that did not trigger is a failure, not a zero")
    expect(tinyStats.entriesEvicted > 0, "W3: no entry was ever evicted")
    expect(tiny.estimatedByteCount <= 400, "W3: estimatedByteCount \(tiny.estimatedByteCount) exceeds the 400-byte budget")
    expect(tinyStats.hits > 0, "W3: the small-budget table never hit, so it was not exercising the eviction path at all")

    // LRU, not FIFO: with costs that differ, "which entry survived" is visible in
    // `estimatedByteCount` alone, so the `lastUse` refresh on the hit path is
    // falsifiable without any new production hook.
    let lru = ReplyDocument.LinkMatchMemo(byteBudget: 260)
    let smallKey = key(String(repeating: "s", count: 8))     // cost  8 + 1*64 =  72
    let bigKeyA = key(String(repeating: "a", count: 40))     // cost 40 + 1*64 = 104
    let bigKeyB = key(String(repeating: "b", count: 40))     // cost 40 + 1*64 = 104
    _ = lru.matches(forKey: smallKey) { matches(1, "s") }
    _ = lru.matches(forKey: bigKeyA) { matches(1, "a") }
    // Touch the small entry so it becomes most-recently-used; bigKeyA is now the LRU.
    _ = lru.matches(forKey: smallKey) { matches(1, "s") }
    _ = lru.matches(forKey: bigKeyB) { matches(1, "b") }      // 72+104+104 = 280 > 260 -> evict
    // LRU evicts bigKeyA (least recently used) leaving 72+104 = 176. FIFO would evict
    // smallKey (first inserted) leaving 104+104 = 208. The two are distinguishable.
    expect(lru.estimatedByteCount == 176,
           "O4: after overflowing a 260-byte budget the estimate is \(lru.estimatedByteCount); LRU expects 176 (the least-recently-used big entry gone), FIFO would give 208 — the hit path's lastUse refresh is not behaving as an LRU")


    // MARK: O6 — the low-water margin (round 10). Four relations, each of which FAILS on the
    // pre-margin implementation, so the margin is covered rather than merely present.
    //
    // WHY NEW TESTS WERE NEEDED INSTEAD OF REUSING O4/W3. Both existing eviction tests were
    // run before and after the change and the whole suite was byte-identical — 116 PASS / 0 FAIL /
    // 1 SKIP and an unchanged PASS line reading "eviction 39 sorts / 39 entries". That is NOT
    // evidence the change is safe; it is evidence the change was UNCOVERED. At `byteBudget: 400`
    // the low-water mark is 360, and evicting a single entry already lands below it, so both
    // policies take the same path and evict the same one entry. The margin is only observable
    // when one eviction is NOT enough to reach the mark, which needs entries small relative to
    // the margin — as they are in production (62-byte entries against a 3.35 MB margin).
    // Every budget below is chosen so that one eviction provably cannot reach the mark.
    //
    // Costs use the implementation's own model: keyBytes + 64 per match, so a 60-byte key with an
    // EMPTY value costs exactly 60.

    /// A key of exactly `n` UTF-8 bytes, so cost == n when the value has no matches.
    func sizedKey(_ n: Int, _ tag: Int) -> ReplyDocument.LinkMatchMemo.MatchKey {
        var bytes = Array("\(tag)-".utf8)
        while bytes.count < n { bytes.append(0x6b) }
        return .init(Array(bytes.prefix(n)))
    }
    let noMatches: [(range: NSRange, url: URL)] = []

    // O6a: one sort must evict MORE THAN ONE entry when the margin requires it.
    // budget 1000, ratio 0.9 -> lowWater 900. Sixteen 60-byte entries = 960 (no eviction).
    // The 17th makes 1020 > 1000, so eviction fires and must reach <= 900, which needs TWO
    // entries (1020 - 120 = 900). The pre-margin code stops at <= 1000 after ONE (960).
    let margin = ReplyDocument.LinkMatchMemo(byteBudget: 1000, lowWaterRatio: 0.9)
    expect(margin.lowWaterBytes == 900,
           "O6a: lowWaterBytes is \(margin.lowWaterBytes), expected 900 for a 1000-byte budget at ratio 0.9")
    for i in 0..<17 { _ = margin.matches(forKey: sizedKey(60, i)) { noMatches } }
    let marginStats = margin.statistics()
    expect(marginStats.evictionSorts == 1,
           "O6a: evictionSorts is \(marginStats.evictionSorts), expected exactly 1 for the 17th insert")
    expect(marginStats.entriesEvicted == 2,
           "O6a: entriesEvicted is \(marginStats.entriesEvicted), expected 2 — one eviction cannot reach a 900-byte low-water mark from 1020, and evicting only one is the pre-margin behaviour this round exists to remove")
    expect(margin.estimatedByteCount == 900,
           "O6a: estimatedByteCount is \(margin.estimatedByteCount), expected exactly the 900-byte low-water mark")

    // O6b: ratio 1.0 reproduces the PRE-MARGIN behaviour exactly. This is the control that makes
    // O6a meaningful — without it, "two entries evicted" could be any behaviour change at all.
    let noMargin = ReplyDocument.LinkMatchMemo(byteBudget: 1000, lowWaterRatio: 1.0)
    expect(noMargin.lowWaterBytes == 1000,
           "O6b: lowWaterBytes is \(noMargin.lowWaterBytes), expected 1000 at ratio 1.0")
    for i in 0..<17 { _ = noMargin.matches(forKey: sizedKey(60, i)) { noMatches } }
    let noMarginStats = noMargin.statistics()
    expect(noMarginStats.evictionSorts == 1 && noMarginStats.entriesEvicted == 1
           && noMargin.estimatedByteCount == 960,
           "O6b: at ratio 1.0 the table must behave exactly as before the margin — got sorts=\(noMarginStats.evictionSorts) evicted=\(noMarginStats.entriesEvicted) bytes=\(noMargin.estimatedByteCount), expected 1/1/960")

    // O6c: amortisation, the whole point of the change. Same 2000 inserts, same 100,000-byte
    // budget, only the ratio differs. Baseline sorts on essentially every overflow insert; the
    // margin makes one sort buy ~166 inserts of headroom. The assertion is a 10x inequality
    // rather than an exact count so it does not become brittle, and both counts are printed.
    func sortCount(ratio: Double) -> Int {
        let m = ReplyDocument.LinkMatchMemo(byteBudget: 100_000, lowWaterRatio: ratio)
        for i in 0..<2000 { _ = m.matches(forKey: sizedKey(60, i)) { noMatches } }
        return m.statistics().evictionSorts
    }
    let sortsNoMargin = sortCount(ratio: 1.0)
    let sortsMargin = sortCount(ratio: 0.9)
    expect(sortsNoMargin > 0, "O6c: the ratio-1.0 arm never evicted, so it cannot serve as a baseline")
    expect(sortsMargin > 0, "O6c: the margin arm never evicted, so it is not exercising the path either")
    expect(sortsMargin * 10 < sortsNoMargin,
           "O6c: the margin must cut in-lock sorts by more than 10x — got \(sortsMargin) with the margin against \(sortsNoMargin) without")

    // O6d: an out-of-range ratio is CLAMPED, not trapped. A precondition failure would abort the
    // whole suite (rc=132) instead of reporting one failure, which round 7 hit, so the effective
    // value is clamped into [0, 1] and made observable here. Clamping is handling, not refusal.
    expect(ReplyDocument.LinkMatchMemo(byteBudget: 1000, lowWaterRatio: 5.0).lowWaterBytes == 1000,
           "O6d: ratio 5.0 must clamp to the budget, not multiply past it")
    expect(ReplyDocument.LinkMatchMemo(byteBudget: 1000, lowWaterRatio: -1.0).lowWaterBytes == 0,
           "O6d: ratio -1.0 must clamp to 0, not go negative")
    expect(ReplyDocument.LinkMatchMemo(byteBudget: 1000, lowWaterRatio: .nan).lowWaterBytes == 1000,
           "O6d: a NaN ratio must clamp to the pre-margin behaviour (1000), not poison the arithmetic")
    expect(ReplyDocument.LinkMatchMemo(byteBudget: 1000, lowWaterRatio: .infinity).lowWaterBytes == 1000,
           "O6d: an infinite ratio must clamp to the budget")

    // MARK: O5 — admission refusal.
    //
    // A single value whose cost exceeds the whole budget must be returned correctly
    // and NOT stored, so it can neither thrash the table nor be served stale.
    let noRoom = ReplyDocument.LinkMatchMemo(byteBudget: 16)
    let bigValue = matches(4, "big")                          // cost 3 + 4*64 = 267 > 16
    let bigKey = key("xyz")
    let gotBig = noRoom.matches(forKey: bigKey) { bigValue }
    expect(gotBig.count == bigValue.count, "O5: an over-budget value was returned with \(gotBig.count) of \(bigValue.count) matches")
    expect(noRoom.statistics().admissionsRejected == 1, "O5/W3: the over-budget value was not counted as a rejected admission")
    expect(noRoom.estimatedByteCount == 0, "O5: a rejected admission still occupied \(noRoom.estimatedByteCount) bytes")
    let gotBigAgain = noRoom.matches(forKey: bigKey) { bigValue }
    expect(gotBigAgain.count == bigValue.count, "O5: the second call for an over-budget value changed shape")
    expect(noRoom.statistics().hits == 0, "O5: a rejected value was served from the table on the next lookup")

    // MARK: O6 — byte-sensitive keys.
    //
    // Canonically equivalent, byte distinct. `String ==` would call these equal; the
    // key must not. Judged on the table directly, because through parse the two forms
    // produce the same blocks and so cannot discriminate.
    // Both halves of the precondition are load-bearing: canonical equality is what a String key would
    // fold, and byte distinctness is what the byte key must not fold. Asserting only one of them is how
    // the first draft of this case came to prove nothing.
    expect(nfc == nfd, "O6 precondition: the two spellings are NOT canonically equal, so no key could collide them and this case proves nothing")
    expect(bytesOf(nfc) != bytesOf(nfd), "O6 precondition: the two spellings are byte-identical, so this case proves nothing")
    expect(bytesOf(nfc).count != bytesOf(nfd).count, "O6 precondition: the two spellings have the same UTF-8 length, weakening the case")
    let byteKey = ReplyDocument.LinkMatchMemo()
    _ = byteKey.matches(forKey: key(nfc)) { matches(1, "nfc") }
    _ = byteKey.matches(forKey: key(nfd)) { matches(2, "nfd") }
    let backNfc = byteKey.matches(forKey: key(nfc)) { matches(9, "wrong") }
    let backNfd = byteKey.matches(forKey: key(nfd)) { matches(9, "wrong") }
    expect(backNfc.count == 1 && backNfc[0].1.absoluteString == "https://e.com/nfc/0",
           "O6: the NFC key returned \(backNfc.count) match(es) \(backNfc.first?.1.absoluteString ?? "nil") — a canonicalizing key would have collided with NFD")
    expect(backNfd.count == 2 && backNfd[0].1.absoluteString == "https://e.com/nfd/0",
           "O6: the NFD key returned \(backNfd.count) match(es) — it did not keep its own entry")
    // And through parse, on a FRESH shared table so the two spellings are the only entries and the
    // second one is necessarily served from the first if the key folds. Each is compared against its own
    // no-memo reference, which is the property that actually matters for search results.
    let crossForm = ReplyDocument.LinkMatchMemo()
    expect(sameBytes(ReplyDocument.parse(nfc, linkMemo: crossForm), reference(nfc)),
           "O6 (parse, NFC first): the NFC spelling differs from its own no-memo reference")
    expect(sameBytes(ReplyDocument.parse(nfd, linkMemo: crossForm), reference(nfd)),
           "O6 (parse, NFD second): the NFD spelling was served the NFC entry's cached ranges — a canonicalizing key collides two byte-distinct inputs whose UTF-16 offsets differ")
    expect(crossForm.statistics().misses == 2,
           "O6 (parse): expected 2 misses for 2 byte-distinct keys, saw \(crossForm.statistics().misses) miss(es) and \(crossForm.statistics().hits) hit(s) — a hit here means the two spellings shared one key")

    // MARK: W5 — the witness predicate is pushed to the DETECTOR INPUT side.
    //
    // Round 7 was broken here once: the old witness counted post-processed output with
    // a Set<String>, and review run 4 showed two ways that over-counts — `HTMLBlock`
    // never reaches `linkBareURLs` at all, and `ReplyAlert.rewrite` rewrites and trims
    // the first run AFTER detection. So the count below is restricted to sources that
    // provably cannot be altered between the detector's input and parse's output:
    //   source side — no `$`, no `<`, no backtick, no `[!`, no `&#`;
    //   output side — every block is `.paragraph`, and no run carries link/code/math
    //                 or a `$`.
    // Under both conditions the runs that come out ARE the texts that went in, so
    // counting them counts detector inputs. Anything failing either condition is
    // excluded rather than counted, and the exclusions are reported.
    var witnessInputs: [String] = []
    var excludedBySource = 0
    var excludedByOutput = 0
    for source in corpus {
        let sourceClean = !source.contains("$") && !source.contains("<") && !source.contains("`")
            && !source.contains("[!") && !source.contains("&#")
        guard sourceClean else { excludedBySource += 1; continue }
        let blocks = ReplyDocument.parse(source, linkMemo: memo)
        let allParagraphs = blocks.allSatisfy { if case .paragraph = $0 { return true } else { return false } }
        let runs = blocks.flatMap { ReplyDocument.runs(of: $0) }
        let runsClean = runs.allSatisfy { run in
            run.link == nil && !run.code && run.math == nil && !run.text.contains("$")
        }
        guard allParagraphs && runsClean else { excludedByOutput += 1; continue }
        witnessInputs.append(contentsOf: runs.map(\.text))
    }
    var counts: [String: Int] = [:]
    for text in witnessInputs { counts[text, default: 0] += 1 }
    let duplicateInputs = counts.values.filter { $0 > 1 }.reduce(0) { $0 + ($1 - 1) }
    let distinctInputs = counts.count
    // The planted witnesses are the part of this count whose provenance is known from
    // the input side. Everything else must still contribute, or the planted group is
    // carrying the whole threshold and the rest of the corpus is unobserved.
    let plantedSet = Set(plantedWitnesses)
    let fromPlanted = witnessInputs.filter { plantedSet.contains($0) }.count
    let fromOther = witnessInputs.count - fromPlanted
    expect(duplicateInputs >= 100,
           "W5: only \(duplicateInputs) duplicate detector inputs (threshold 100) over \(distinctInputs) distinct — the global path is barely exercised")
    expect(fromPlanted >= 1, "W5 partition: the planted witnesses contributed nothing, so the partition arithmetic is broken")
    expect(fromOther >= 1,
           "W5 partition: every witnessed input came from the planted group (\(fromPlanted)); the rest of the corpus contributed 0, so the ≥100 threshold says nothing about it")
    expect(fromPlanted + fromOther == witnessInputs.count, "W5 partition: \(fromPlanted) + \(fromOther) != \(witnessInputs.count)")

    // MARK: W6 — the count above is platform-dependent and is printed, never pinned.
    //
    // Round 7 measured 1768 on Mac and 1882 on Linux under its predicate. Nothing here
    // may be compared to a cross-platform constant; only the threshold and the
    // partition arithmetic are asserted.
    #if canImport(Darwin)
    let platform = "darwin"
    #else
    let platform = "linux"
    #endif

    if failures.isEmpty {
        print("PASS: process-wide linkMatches memo is byte-identical to no memo across parses, locale generations and \(threadCount) overlapping threads; keys stay byte-exact; eviction, admission and LRU order verified; \(distinctInputs) distinct witnessed detector inputs with \(duplicateInputs) duplicates on \(platform) (planted \(fromPlanted) / other \(fromOther); excluded \(excludedBySource) by source predicate, \(excludedByOutput) by output predicate); warm pass \(warmHits)/\(warmAcquisitions) hits with \(warmMisses) misses; eviction \(tinyStats.evictionSorts) sorts / \(tinyStats.entriesEvicted) entries; low-water margin \(marginStats.entriesEvicted) entries in \(marginStats.evictionSorts) sort at ratio 0.9 vs \(noMarginStats.entriesEvicted) in \(noMarginStats.evictionSorts) at ratio 1.0, and \(sortsMargin) sorts vs \(sortsNoMargin) over 2000 inserts")
    } else {
        for f in failures { print("  FAIL: \(f)") }
        throw GlobalLinkMemoOracleError.relationsFailed(failures.count)
    }
}

/// A bounded rendezvous barrier: every participant waits until all `count` have arrived, so the work
/// after it genuinely overlaps. `Thread.yield()` does not exist in Foundation, so the wait is a short
/// sleep; it is capped so a barrier that never completes fails the assertion instead of hanging.
private final class ArrivalBarrier: @unchecked Sendable {
    private let lock = NSLock()
    private let count: Int
    private var arrived = 0
    private var sawAll = 0
    init(count: Int) { self.count = count }
    var overlapped: Int { lock.lock(); defer { lock.unlock() }; return sawAll }
    func arriveAndWait() {
        lock.lock()
        arrived += 1
        if arrived == count { sawAll = arrived }
        lock.unlock()
        var spins = 0
        while spins < 4000 {
            lock.lock()
            let n = arrived
            lock.unlock()
            if n >= count { return }
            Thread.sleep(forTimeInterval: 0.0005)
            spins += 1
        }
    }
}

/// Collects per-thread mismatch counts without capturing a mutable array in concurrent closures.
private final class MismatchBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [Int] = []
    var values: [Int] { lock.lock(); defer { lock.unlock() }; return stored }
    func add(_ v: Int) { lock.lock(); stored.append(v); lock.unlock() }
}

enum GlobalLinkMemoOracleError: Error, CustomStringConvertible {
    case relationsFailed(Int)
    var description: String {
        switch self {
        case .relationsFailed(let n): return "\(n) global-link-memo equivalence relation(s) or witness(es) failed"
        }
    }
}

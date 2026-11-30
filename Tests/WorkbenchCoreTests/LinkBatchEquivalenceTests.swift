import Foundation
import WorkbenchCore

/// Round 13: batching link detection per block must produce **byte-identical** blocks to
/// detecting one inline run at a time.
///
/// This is the oracle the round-13 design doc requires before any performance claim, and it
/// follows the shape `LinkMemoEquivalenceTests` set for round 7's memo: one switch on
/// `ReplyDocument.parse`, two positions, and a byte-exact comparison of everything the
/// product can observe. The switch exists to make the two paths comparable in tests, not to
/// offer a product mode.
///
/// Why byte-exact rather than `==`: `ReplyInline` and `ReplyBlock` are `Equatable`, but
/// `String ==` is canonical equivalence, so two different UTF-8 byte sequences that are
/// canonically equal would compare equal. The whole argument for batching is that the
/// detector sees the same characters, so the judgement has to be made on the bytes.
///
/// Why the corpus leads with URLs cut in half: batching joins a block's runs before
/// detecting, so the only way it can differ from per-run detection is if a match reaches
/// across a join. A URL split by an inline boundary is exactly that shape, and it is the one
/// a corpus of whole URLs would never exercise.
///
/// NON-VACUITY. An equivalence test passes trivially if the two positions never actually
/// take different paths. Batching engages only for a block with at least two
/// detector-eligible runs (no link already set, not inline code) and no run containing the
/// separator. `witnessMultiRunBlocks` below asserts the corpus really produces such blocks,
/// by counting blocks whose run count is >= 2, so a corpus that silently degraded to
/// single-run blocks would fail here rather than pass vacuously.
func checkLinkBatchEquivalence() throws {
    // MARK: corpus

    // URLs cut in half by an inline boundary — the decisive shape for batching.
    let splitURLCases = [
        "https://exa**mple.com/a**",
        "**https://exa**mple.com/b",
        "see https://sp*lit.test/c* now",
        "https://co`de.test/d`",
        "`https://cod`e.test/e",
        "https://a.test/1**x**https://b.test/2",
        "*em* https://after-em.test/f",
        "https://before-em.test/g *em*",
        "[label](https://link.test/h)https://adjacent.test/i",
        "https://trail.test/j**bold**",
    ]

    // Whole URLs in every inline context the product can produce, so the batched path sees
    // the same shapes the per-run path was already handling.
    let contextCases = [
        "plain https://p.test/1 plain",
        "**bold https://b.test/2 bold**",
        "*em https://e.test/3 em*",
        "~~strike https://s.test/4 strike~~",
        "**_~~https://n.test/5~~_**",
        "inline `code https://c.test/6` and https://c.test/7 outside",
        "[label https://l.test/8](https://target.test/9)",
        "![alt https://i.test/10](https://img.test/11)",
        "> quoted https://q.test/12\n> second https://q.test/13",
        "- https://li.test/14\n- https://li.test/15\n  - nested https://li.test/16",
        "1. https://ol.test/17\n2. https://ol.test/18",
        "# heading https://h.test/19",
        "| a | b |\n| --- | --- |\n| https://t.test/20 | https://t.test/21 |",
        "```swift\nlet u = \"https://fence.test/22\"\n```\n\nafter https://after.test/23",
        "<div>https://html.test/24</div>",
        "---\n\nhttps://rule.test/25\n\n---",
    ]

    // Bare hosts, schemes, unicode and punctuation trimming — the detector's own edge cases,
    // now arriving inside a joined string rather than alone.
    let adversarial = [
        "www.example.com/a(b) more text",
        "visit example.com. Then leave",
        "https://xn--fiq228c.cn/中文 and 中文 https://cjk.test/路径",
        "mailto:a@b\u{2E}com and ftp://c.d/e and file:///tmp/x",
        "tel:+1-555-0100 sms:555 https://after-sms.test/26",
        "trailing http://incomplete",
        "UPPER HTTPS://CAPS.TEST/Path",
        "http://a.b/already处理http://c.d",
        "\u{1F469}\u{200D}\u{1F4BB}https://emoji.test/\u{1F389}",
        "价格$100与http://mixed.test/27混合",
        "e\u{0301}clair https://combining.test/28",
        "https://same.test/29 https://same.test/29 https://same.test/29",
    ]

    // Math interacts with links in one specific place: `ReplyMath.splitInline` skips any run
    // that already carries a link, and math splitting replaces `.text` with U+FFFC. So a
    // change to which runs get a link can change the searchable text. These cases put a `$`
    // pair and a URL in the same block, in both orders, and inside the same run.
    let mathInteraction = [
        "$x$ https://math.test/30",
        "https://math.test/31 $x$",
        "见$见https://example.com/32 y$尾",
        "$https://inside-math.test/33$",
        "见$见https://example.com/a y$尾",
        "$$\\frac{a}{b}$$ and https://display.test/34",
        "价格 $100 与 https://price.test/35 并列",
        "https://a.test/36 $x$ https://b.test/37",
    ]

    // Separators and the shapes that force the fallback guards to fire: a hard line break
    // becomes ReplyInline(text: "\n"), which is detector-eligible and CONTAINS the separator.
    let separatorCases = [
        "before  \nafter https://linebreak.test/38",
        "https://lb.test/39  \nsecond line",
        "a  \nb  \nhttps://lb.test/40",
        "line one\nline two https://soft.test/41",
        "https://two.test/42\n\nhttps://para.test/43",
    ]

    // Entity decoding: round 6 established that cmark decodes character references, so a
    // source-byte argument about what a run can contain is unsafe. Same reason here.
    let entityCases = [
        "&#36;x&#36; https://entity.test/44",
        "&amp; https://amp.test/45 &amp; more",
        "&#60;not-a-tag&#62; https://lt.test/46",
        "&copy; &#8212; https://copy.test/47 &euro;",
    ]

    let corpus = splitURLCases + contextCases + adversarial + mathInteraction
        + separatorCases + entityCases + ["", "   ", "\n\n\n", "no links at all here"]

    // MARK: byte-exact comparison

    func bytes(_ s: String) -> [UInt8] { Array(s.utf8) }
    func inlineEqual(_ x: ReplyInline, _ y: ReplyInline) -> Bool {
        bytes(x.text) == bytes(y.text)
            && x.strong == y.strong && x.emphasis == y.emphasis
            && x.code == y.code && x.strikethrough == y.strikethrough
            && x.math == y.math
            && (x.link == nil) == (y.link == nil)
            && (x.link == nil || bytes(x.link!.absoluteString) == bytes(y.link!.absoluteString))
    }
    func runsOf(_ block: ReplyBlock) -> [ReplyInline] {
        switch block {
        case .paragraph(let runs): return runs
        case .heading(_, let runs): return runs
        case .math: return []
        case .code: return []
        case .rule: return []
        case .list(let items): return items.flatMap { $0.blocks.flatMap(runsOf) }
        case .quote(let children): return children.flatMap(runsOf)
        case .alert(_, let children): return children.flatMap(runsOf)
        case .table(let headers, let rows, _):
            // Table cells are already [ReplyInline], so they concatenate directly; unlike the
            // list/quote/alert cases there is no nested ReplyBlock layer to descend through.
            return (headers + rows.flatMap { $0 }).flatMap { $0 }
        }
    }
    func blockEqual(_ a: ReplyBlock, _ b: ReplyBlock) -> Bool {
        // Compare the discriminator first, then every payload field the two cases carry.
        if case .math(let x) = a, case .math(let y) = b { return bytes(x) == bytes(y) }
        if case .code(let lx, let sx) = a, case .code(let ly, let sy) = b {
            return lx == ly && bytes(sx) == bytes(sy)
        }
        if case .rule = a, case .rule = b { return true }
        let ra = runsOf(a), rb = runsOf(b)
        guard ra.count == rb.count else { return false }
        guard zip(ra, rb).allSatisfy(inlineEqual) else { return false }
        // Headings carry a level and alerts a kind; compare those through the case shapes.
        if case .heading(let la, _) = a, case .heading(let lb, _) = b { return la == lb }
        if case .paragraph = a, case .paragraph = b { return true }
        if case .list = a, case .list = b { return true }
        if case .quote = a, case .quote = b { return true }
        if case .alert(let ka, _) = a, case .alert(let kb, _) = b { return ka == kb }
        if case .table = a, case .table = b { return true }
        return false
    }

    // MARK: the equivalence itself, for both documentLinks settings

    var compared = 0
    var multiRunBlocks = 0
    var linkRuns = 0
    for source in corpus {
        for documentLinks in [false, true] {
            let batched = ReplyDocument.parse(source, documentLinks: documentLinks,
                                              batchLinkDetection: true)
            let perRun = ReplyDocument.parse(source, documentLinks: documentLinks,
                                             batchLinkDetection: false)
            precondition(batched.count == perRun.count,
                         "block count differs for \(String(reflecting: source)): "
                         + "\(batched.count) batched vs \(perRun.count) per-run")
            for (a, b) in zip(batched, perRun) {
                precondition(blockEqual(a, b),
                             "blocks differ byte-wise for \(String(reflecting: source))")
            }
            compared += 1
            // non-vacuity bookkeeping, on the batched output
            for block in batched {
                let runs = runsOf(block)
                if runs.count >= 2 { multiRunBlocks += 1 }
                linkRuns += runs.filter { $0.link != nil }.count
            }
        }
    }

    // MARK: non-vacuity witness

    // If no block ever had two or more runs, batching would never have engaged and every
    // comparison above would have been trivially true. Likewise, if no run ever received a
    // link, the detector was never asked anything and the corpus proved nothing about it.
    precondition(multiRunBlocks > 0,
                 "the corpus produced no block with >= 2 inline runs, so the batched path never "
                 + "engaged and this equivalence check is vacuous")
    precondition(linkRuns > 0,
                 "the corpus produced no run carrying a link, so link detection was never "
                 + "exercised and this equivalence check is vacuous")
    print("PASS: link-batch equivalence — \(compared) parses compared byte-for-byte across both "
          + "documentLinks settings, \(corpus.count) sources, \(multiRunBlocks) multi-run blocks "
          + "witnessing that batching engaged, \(linkRuns) runs carrying a link")
}

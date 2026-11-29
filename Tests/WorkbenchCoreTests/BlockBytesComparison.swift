import Foundation
import WorkbenchCore

// MARK: byte-exact comparison, shared by the round-7 and round-9 memo oracles
//
// Swift's `String ==` is *canonical* equality, not byte equality: `"\u{00E9}"` and
// `"e\u{0301}"` compare equal while their UTF-8 bytes differ. Both memo keys are
// `Array(text.utf8)`, so an oracle that compares with the synthesized `Equatable`
// is WEAKER than the thing it judges: it cannot distinguish two spellings that the
// byte key treats as different inputs.
//
// Round-7 review run 3 (B1) mutated the key to NFC-normalized bytes and the whole
// suite stayed green. The reason, established later in that chain, was NOT that
// `==` compared canonically-equal blocks and so missed a difference — with the
// discriminating input in the corpus, `==` catches that mutation too. The real
// reason was that the corpus contained no canonically-equivalent-but-byte-distinct
// run texts within one parse, so the mutation was never exercised. Byte comparison
// is therefore kept because the judgement should match the key's discipline and
// because it fires first — NOT because it is provably stronger on any given corpus.
//
// Every string-bearing field is compared as UTF-8 bytes, and URLs by their
// `absoluteString` bytes. `==` is still asserted alongside by the callers, since a
// byte-exact match implies it and keeping both costs nothing.
//
// Extracted verbatim from `LinkMemoEquivalenceTests.swift` (round 7) so that the
// two oracles cannot drift apart on what "identical" means. Visibility widened from
// `private`/`fileprivate` to internal; no body changed.

func bytesOf(_ s: String) -> [UInt8] { Array(s.utf8) }
func urlBytes(_ u: URL?) -> [UInt8]? { u.map { Array($0.absoluteString.utf8) } }

// Named per arity rather than overloaded: a single `byteIdentical` name across
// element/array/block forms made the type checker give up ("unable to type-check
// this expression in reasonable time") on the inline comparison, and distinct names
// keep each body small enough to check.
func inlineBytesEqual(_ x: ReplyInline, _ y: ReplyInline) -> Bool {
    guard bytesOf(x.text) == bytesOf(y.text) else { return false }
    guard x.strong == y.strong, x.emphasis == y.emphasis else { return false }
    guard x.code == y.code, x.strikethrough == y.strikethrough else { return false }
    guard urlBytes(x.link) == urlBytes(y.link) else { return false }
    return bytesOf(x.math ?? "") == bytesOf(y.math ?? "") && (x.math == nil) == (y.math == nil)
}

func inlinesBytesEqual(_ a: [ReplyInline], _ b: [ReplyInline]) -> Bool {
    guard a.count == b.count else { return false }
    for (x, y) in zip(a, b) where !inlineBytesEqual(x, y) { return false }
    return true
}

func blockBytesEqual(_ a: ReplyBlock, _ b: ReplyBlock) -> Bool {
    switch (a, b) {
    case (.paragraph(let x), .paragraph(let y)):
        return inlinesBytesEqual(x, y)
    case (.heading(let n1, let x), .heading(let n2, let y)):
        return n1 == n2 && inlinesBytesEqual(x, y)
    case (.code(let l1, let s1), .code(let l2, let s2)):
        return bytesOf(l1) == bytesOf(l2) && bytesOf(s1) == bytesOf(s2)
    case (.math(let m1), .math(let m2)):
        return bytesOf(m1) == bytesOf(m2)
    case (.list(let l1), .list(let l2)):
        guard l1.count == l2.count else { return false }
        for (x, y) in zip(l1, l2) {
            guard bytesOf(x.marker) == bytesOf(y.marker) else { return false }
            guard blocksBytesEqual(x.blocks, y.blocks) else { return false }
        }
        return true
    case (.quote(let x), .quote(let y)):
        return blocksBytesEqual(x, y)
    case (.table(let h1, let r1, let a1), .table(let h2, let r2, let a2)):
        guard a1 == a2, h1.count == h2.count, r1.count == r2.count else { return false }
        for (x, y) in zip(h1, h2) where !inlinesBytesEqual(x, y) { return false }
        for (row1, row2) in zip(r1, r2) {
            guard row1.count == row2.count else { return false }
            for (x, y) in zip(row1, row2) where !inlinesBytesEqual(x, y) { return false }
        }
        return true
    case (.alert(let k1, let x), .alert(let k2, let y)):
        return k1 == k2 && blocksBytesEqual(x, y)
    case (.rule, .rule):
        return true
    default:
        return false
    }
}

func blocksBytesEqual(_ a: [ReplyBlock], _ b: [ReplyBlock]) -> Bool {
    guard a.count == b.count else { return false }
    for (x, y) in zip(a, b) where !blockBytesEqual(x, y) { return false }
    return true
}

extension ReplyDocument {
    /// Every inline run a block carries, for the oracles' repetition witnesses.
    static func runs(of block: ReplyBlock) -> [ReplyInline] {
        switch block {
        case .paragraph(let runs): return runs
        case .heading(_, let runs): return runs
        case .list(let items): return items.flatMap { $0.blocks.flatMap(runs(of:)) }
        case .quote(let blocks): return blocks.flatMap(runs(of:))
        case .alert(_, let blocks): return blocks.flatMap(runs(of:))
        case .table(let headers, let rows, _): return headers.flatMap { $0 } + rows.flatMap { $0.flatMap { $0 } }
        default: return []
        }
    }
}

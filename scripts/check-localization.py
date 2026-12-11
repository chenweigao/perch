#!/usr/bin/env python3
"""Localization coverage check for Perch.

Most localization keys are the Simplified Chinese source text; labels written
in English keep their English text as the key. This script verifies, for every
app and Core source except the acceptance fixtures:

1. Every string literal containing CJK has an entry in
   Resources/Localization/en.lproj/Localizable.strings.
2. Every literal passed to L(...) anywhere under Sources/ has an entry.
3. English text in a lookup position (Text, Button, Label, .help, L(...), ...)
   has an entry whose Chinese value is a translation. Names that read the same
   in both languages, example values and fragments are skipped.

Lines marked `// l10n-ignore` hold data, not UI text, and are skipped.

4. A table key used as a plain String value — assigned to a property, returned,
   or passed to a parameter that is not a lookup type — only reaches a reader if
   some display site looks it up. The check cannot follow that path, so every
   such line must say what it is: `// l10n-key` when the place that shows the
   value looks it up, `// l10n-ignore` when the line holds data. An unreviewed
   one fails, and so does a marked key the table does not carry. This is the
   blind spot the review used to close by hand: labels built as String and shown
   verbatim (`Text(string)`, `.help(string)`).

Interpolation holes `\\(...)` in sources and `%@`/`%lld`/`%f` in the strings
table are all normalized to `<P>` before comparison, for source coverage. Both tables must also have matching keys and preserve
placeholder types and positions; duplicate keys fail the check.

Exits non-zero when a key is missing. Runs anywhere (no macOS required).
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EN_TABLE = ROOT / "Resources/Localization/en.lproj/Localizable.strings"
ZH_TABLE = ROOT / "Resources/Localization/zh-Hans.lproj/Localizable.strings"

# Every app and Core source is bilingual. Acceptance fixtures drive synthetic
# sessions that users never see, so they stay monolingual. Previews under Tests/
# are not scanned. A literal that is data rather than UI text (a pattern matched
# against agent output, a protocol value) carries `// l10n-ignore` on its line.
MONOLINGUAL = {
    "Sources/AgentWorkbench/NativeAcceptance.swift",
    "Sources/AgentWorkbench/KimiAcceptance.swift",
    "Sources/AgentWorkbench/InputAcceptance.swift",
    "Sources/AgentWorkbench/AcceptanceSidebarTable.swift",
    "Sources/AgentWorkbench/AcceptanceResponsiveness.swift",
}
SCOPED_FILES = sorted(
    str(path.relative_to(ROOT))
    for folder in ("Sources/AgentWorkbench", "Sources/WorkbenchCore")
    for path in (ROOT / folder).glob("*.swift")
    if str(path.relative_to(ROOT)) not in MONOLINGUAL
)
IGNORE = "l10n-ignore"
# A table key carried as a plain String: the place that shows it looks it up.
CARRY = "l10n-key"
# Types whose literals are looked up in the strings table by Swift itself.
LOOKUP_TYPES = {"LocalizedStringKey", "String.LocalizationValue", "LocalizedStringResource"}
# Calls that look their first argument up, whatever its declared type is.
LOOKUP_CALLS = {
    "L", "LocalizedStringKey", "LocalizedStringResource", "Text", "Button", "Label", "Toggle", "Menu", "Section",
    "Picker", "TextField", "SecureField", "DisclosureGroup", "LabeledContent", "Link", "ProgressView",
    "ContentUnavailableView", "Stepper", "DatePicker", "help", "accessibilityLabel", "accessibilityHint",
    "accessibilityValue", "navigationTitle", "alert", "confirmationDialog",
}
# English text in a lookup position needs a Chinese translation. Names and
# notation that read the same in both languages are allowed untranslated.
UI_LITERAL = re.compile(
    r'(?:\b(?:Text|Button|Label|Toggle|Menu|Section|Picker|TextField|SecureField|DisclosureGroup|LabeledContent|Link)\(\s*'
    r'|\.(?:help|accessibilityLabel|accessibilityHint|navigationTitle)\(\s*'
    r'|\bL\(\s*(?:key:\s*)?)"((?:[^"\\]|\\.)*)"')
ENGLISH_WORD = re.compile(r"[A-Za-z]{2,}")
SAME_IN_BOTH = {
    "Agent", "Antigravity", "Claude", "Claude Code", "Codex", "DeepSeek", "DSH", "Git", "GitHub", "HEAD", "Herdr", "Kimi",
    "Markdown", "OMP", "OpenAI", "Perch", "Qoder", "Recap", "SSH", "Shell", "macOS", "Mac", "URL", "API", "TeX",
}

CJK = re.compile(r"[一-鿿]")
# A Swift string literal on one line (interpolation contents may nest parens,
# which the literal regex tolerates because it only stops at a quote).
LITERAL = re.compile(r'"((?:[^"\\]|\\.)*)"')
# Interpolation hole, tolerating two levels of nested parens (e.g. \(L("…"))).
HOLE = re.compile(r"\\\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)")
# Entry in a .strings file.
ENTRY = re.compile(r'^\s*"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;')
FORMAT_SPEC = re.compile(r"%(?:(\d+)\$)?(@|lld|ld|d|f)")
L_CALL = re.compile(r'L\(\s*(?:key:\s*)?"((?:[^"\\]|\\.)*)"')


def normalize(key: str) -> str:
    key = HOLE.sub("<P>", key)
    key = FORMAT_SPEC.sub("<P>", key)
    # A literal percent sign is `%%` in a table key and `%` in source.
    return key.replace("%%", "%")


def format_signature(value: str) -> list[tuple[int, str]]:
    return sorted((int(m.group(1)) if m.group(1) else i, m.group(2))
                  for i, m in enumerate(FORMAT_SPEC.finditer(value.replace("%%", "")), 1))


def table_entries(path: Path) -> dict[str, str]:
    entries = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        m = ENTRY.match(line)
        if m:
            key, value = m.groups()
            if key in entries:
                raise ValueError(f"{path.name}: duplicate key: {key}")
            if format_signature(key) != format_signature(value):
                raise ValueError(f"{path.name}: placeholder type/order mismatch: {key}")
            entries[key] = value
    return entries


def scoped_lines(rel: str) -> list[str]:
    """Source lines that can carry UI text: comments and ignored data lines are dropped."""
    lines = []
    for line in (ROOT / rel).read_text(encoding="utf-8").splitlines():
        if IGNORE in line or line.lstrip().startswith("//") or line.lstrip().startswith("///"):
            continue
        lines.append(line)
    return lines


def scoped_literals() -> dict[str, str]:
    found: dict[str, str] = {}
    for rel in SCOPED_FILES:
        for line in scoped_lines(rel):
            for m in LITERAL.finditer(line):
                raw = m.group(1)
                if CJK.search(raw):
                    found.setdefault(normalize(raw), f"{rel}")
    return found


def code_like(raw: str) -> bool:
    return bool(re.fullmatch(r"[\w.:/~\-@%+]+", raw)) and bool(re.search(r"[/:~_@]|\w\.\w", raw))


def english_ui_literals() -> dict[str, str]:
    """English literals in lookup positions: they are keys whose Chinese value must be a translation."""
    found: dict[str, str] = {}
    for rel in SCOPED_FILES:
        for line in scoped_lines(rel):
            for m in UI_LITERAL.finditer(line):
                raw = m.group(1)
                words = ENGLISH_WORD.findall(HOLE.sub("", raw))
                if CJK.search(raw) or not words or raw in SAME_IN_BOTH or all(w in SAME_IN_BOTH for w in words):
                    continue
                # A literal nested in an interpolation ends the match early; such a
                # fragment is not a key. Example values (URLs, paths, model ids) are not prose.
                if raw.count("\\(") != len(HOLE.findall(raw)) or code_like(raw):
                    continue
                found.setdefault(normalize(raw), rel)
    return found


def l_literals() -> dict[str, str]:
    found: dict[str, str] = {}
    for path in sorted((ROOT / "Sources").rglob("*.swift")):
        text = path.read_text(encoding="utf-8")
        calls = list(L_CALL.finditer(text))
        calls += list(re.finditer(r'stateMessage(?:\s*:\s*String.LocalizationValue)?\s*=\s*"((?:[^"\\]|\\.)*)"', text))
        for m in calls:
            raw = m.group(1)
            found.setdefault(normalize(raw), str(path.relative_to(ROOT)))
    return found


# --- Table keys carried as a plain String ------------------------------------
# A literal localizes itself only where Swift looks it up: a SwiftUI lookup
# initializer, L(...), a parameter or property typed LocalizedStringKey /
# String.LocalizationValue / LocalizedStringResource, or a declaration of one of
# those types. Anywhere else it is an ordinary String, and whether a reader ever
# sees the translation depends on a display site this check cannot follow. Those
# lines used to pass silently; now each one must be reviewed and marked.

def _scan_literal(text: str, i: int) -> int:
    """`i` is an opening quote; returns the index just past the closing quote."""
    n, j = len(text), i + 1
    while j < n:
        if text[j] == "\\":
            j = _scan_interpolation(text, j + 2) if text.startswith("\\(", j) else j + 2
            continue
        if text[j] == '"':
            return j + 1
        j += 1
    return n


def _scan_multiline(text: str, i: int) -> int:
    """`i` opens a `\"\"\"` literal; returns the index just past its closing quotes."""
    n, j = len(text), i + 3
    while j < n:
        if text[j] == "\\" and text.startswith("\\(", j):
            j = _scan_interpolation(text, j + 2)
            continue
        if text.startswith('"""', j):
            return j + 3
        j += 1
    return n


def _scan_interpolation(text: str, i: int) -> int:
    """`i` is just past `\\(`; returns the index just past the matching `)`."""
    n, depth, j = len(text), 1, i
    while j < n:
        c = text[j]
        if c == '"':
            j = _scan_multiline(text, j) if text.startswith('"""', j) else _scan_literal(text, j)
            continue
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0:
                return j + 1
        j += 1
    return n


def _literal_end(text: str, i: int) -> int:
    return _scan_multiline(text, i) if text.startswith('"""', i) else _scan_literal(text, i)


def _blank(out: list[str], start: int, end: int) -> None:
    for k in range(start, end):
        if out[k] != "\n":
            out[k] = " "


def mask_comments(text: str) -> str:
    """Comments blanked, length and newlines preserved; literals left alone."""
    out, n, i = list(text), len(text), 0
    while i < n:
        if text[i] == '"':
            i = _literal_end(text, i)
            continue
        if text.startswith("//", i):
            end = text.find("\n", i)
            end = n if end < 0 else end
            _blank(out, i, end)
            i = end
            continue
        if text.startswith("/*", i):
            end = text.find("*/", i + 2)
            end = n if end < 0 else end + 2
            _blank(out, i, end)
            i = end
            continue
        i += 1
    return "".join(out)


def mask_source(text: str) -> str:
    """Comments and literal bodies blanked, length and newlines preserved, so
    bracket matching and declaration scanning never trip over their contents.
    Interpolation interiors stay: `\\(L(\"…\"))` is still a lookup."""
    out, n, i = list(mask_comments(text)), len(text), 0
    while i < n:
        if text[i] != '"':
            i += 1
            continue
        end = _literal_end(text, i)
        pos = i
        j = i + 3 if text.startswith('"""', i) else i + 1
        while j < end:
            if text[j] == "\\" and text.startswith("\\(", j):
                hole = _scan_interpolation(text, j + 2)
                _blank(out, pos, j + 2)
                _blank(out, hole - 1, hole)
                pos = j = hole
                continue
            j += 1
        _blank(out, pos, end)
        i = end
    return "".join(out)


def _match(masked: str, start: int, opener: str, closer: str) -> int:
    depth = 0
    for j in range(start, len(masked)):
        if masked[j] == opener:
            depth += 1
        elif masked[j] == closer:
            depth -= 1
            if depth == 0:
                return j
    return len(masked) - 1


def _arguments(masked: str, start: int, end: int, raw: str | None = None) -> list[tuple[str | None, int, int]]:
    """Top-level arguments of the call whose parentheses span `start`..`end`, as
    (label, from, to); the label is None for a positional argument. `raw` is the
    unmasked source: a lone string literal looks empty once its body is blanked."""
    raw = masked if raw is None else raw
    spans, depth, begin = [], 0, start + 1
    for j in range(start + 1, end):
        c = masked[j]
        if c in "([{":
            depth += 1
        elif c in ")]}":
            depth -= 1
        elif c == "," and depth == 0:
            spans.append((begin, j))
            begin = j + 1
    spans.append((begin, end))
    out = []
    for a, b in spans:
        if not raw[a:b].strip():
            continue
        label = re.match(r"\s*(\w+)\s*:", masked[a:b])
        out.append((label.group(1) if label else None, a, b))
    return out


DECL = re.compile(r"\b(?:func\s+(\w+)|init)\s*(?:<[^>]*>)?\s*\(")
PARAM = re.compile(r"(?:(\w+)\s+)?(\w+)\s*:\s*(?:(?:inout|some|any|borrowing|consuming|isolated)\s+)?"
                   r"([A-Za-z_][\w.]*)\s*$")
STORED = re.compile(r"^\s*(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|private|internal|fileprivate|open|static|final|weak|lazy)\s+)*"
                    r"(?:let|var)\s+(\w+)\s*:\s*([A-Za-z_][\w.]*)")
TYPE_DECL = re.compile(r"\b(?:struct|class|enum)\s+(\w+)[^{]*\{")


def _param(masked_arg: str) -> tuple[str | None, str] | None:
    """(external label, type) of one declared parameter; None when unreadable."""
    head = masked_arg.split("=")[0].strip()
    m = PARAM.search(head)
    if not m:
        return None
    external = m.group(1) or m.group(2)
    return (None if external == "_" else external), m.group(3)


def swift_signatures() -> tuple[dict[str, list[list[tuple[str | None, str]]]],
                                  dict[str, list[tuple[str | None, str]]],
                                  dict[str, list[list[tuple[str | None, str]]]]]:
    """Declared parameter lists, stored properties for memberwise inits, and each
    type's own initializers, so a call's argument can be matched to the type its
    parameter declares."""
    funcs: dict[str, list[list[tuple[str | None, str]]]] = {}
    members: dict[str, list[tuple[str | None, str]]] = {}
    inits: dict[str, list[list[tuple[str | None, str]]]] = {}
    for rel in SCOPED_FILES:
        text = (ROOT / rel).read_text(encoding="utf-8")
        masked = mask_source(text)

        def params_of(start: int) -> list[tuple[str | None, str]]:
            close = _match(masked, start, "(", ")")
            return [p for p in (_param(masked[a:b]) for _, a, b in _arguments(masked, start, close, text)) if p]

        for m in DECL.finditer(masked):
            funcs.setdefault(m.group(1) or "init", []).append(params_of(m.end() - 1))
        for m in TYPE_DECL.finditer(masked):
            brace = masked.index("{", m.start())
            end = _match(masked, brace, "{", "}")
            props: list[tuple[str | None, str]] = []
            for line in masked[brace + 1:end].splitlines():
                stored = STORED.match(line)
                # A computed property opens a body; a stored one does not.
                if stored and "{" not in line[stored.end():]:
                    props.append((stored.group(1), stored.group(2)))
            if props:
                members.setdefault(m.group(1), []).extend(props)
            for d in DECL.finditer(masked, brace, end):
                if d.group(1) is None:
                    inits.setdefault(m.group(1), []).append(params_of(d.end() - 1))
    return funcs, members, inits


def _resolves_to_lookup(overloads, label: str | None, index: int, count: int) -> bool:
    for params in overloads:
        kind = None
        if label is not None:
            kind = next((kind for external, kind in params if external == label), None)
        elif index < len(params) and params[index][0] is None:
            kind = params[index][1]
        elif len(params) == count:
            unlabelled = [kind for external, kind in params if external is None]
            if len(unlabelled) == 1:
                kind = unlabelled[0]
        if kind in LOOKUP_TYPES:
            return True
    return False


def lookup_spans(text: str, funcs, members, inits) -> list[tuple[int, int]]:
    """Ranges in which a literal is looked up rather than carried."""
    masked = mask_source(text)
    spans: list[tuple[int, int]] = []
    for m in re.finditer(r"(?:\b(\w+)|\.\s*(\w+))\s*\(", masked):
        name = m.group(1) or m.group(2)
        open_paren = m.end() - 1
        close = _match(masked, open_paren, "(", ")")
        args = _arguments(masked, open_paren, close, text)
        if name in LOOKUP_CALLS:
            # `Text(verbatim:)` shows its argument as written, everything else looks it up.
            spans.extend((a, b) for label, a, b in args if label != "verbatim")
            continue
        overloads = list(funcs.get(name, [])) + list(inits.get(name, []))
        if name in members:
            overloads.append(members[name])
        for index, (label, a, b) in enumerate(args):
            if _resolves_to_lookup(overloads, label, index, len(args)):
                spans.append((a, b))
    lookup_type = "(?:" + "|".join(re.escape(kind) for kind in LOOKUP_TYPES) + ")"
    for m in re.finditer(r"\b(?:let|var)\s+\w+\s*:\s*" + lookup_type + r"\b", masked):
        brace, assign = masked.find("{", m.end()), masked.find("=", m.end())
        newline = masked.find("\n", m.end())
        newline = len(masked) if newline < 0 else newline
        if 0 <= assign < min(brace if brace >= 0 else newline, newline):
            spans.append((m.start(), newline))
        elif brace >= 0:
            spans.append((m.start(), _match(masked, brace, "{", "}")))
    # A body whose declared return type mentions a lookup type, in any shape:
    # `-> LocalizedStringKey`, `-> (label: LocalizedStringKey, text: String)`, `-> [LocalizedStringKey]`.
    for m in DECL.finditer(masked):
        close = _match(masked, m.end() - 1, "(", ")")
        arrow, brace = masked.find("->", close), masked.find("{", close)
        if arrow < 0 or brace < 0 or arrow > brace or "\n\n" in masked[arrow:brace]:
            continue
        if any(kind in masked[arrow:brace] for kind in LOOKUP_TYPES):
            spans.append((m.start(), _match(masked, brace, "{", "}")))
    for m in re.finditer(r"stateMessage(?:\s*:\s*String\.LocalizationValue)?\s*=", masked):
        newline = masked.find("\n", m.end())
        spans.append((m.start(), len(masked) if newline < 0 else newline))
    return spans


def carried_in(text: str, keys: set[str], spans: list[tuple[int, int]], rel: str) -> list[tuple[str, str, int, bool]]:
    """Table keys used as plain String values in one source: (key, file, line, marked)."""
    found: list[tuple[str, str, int, bool]] = []
    code = mask_comments(text)
    lines = text.splitlines()
    i = 0
    while i < len(code):
        if code[i] != '"':
            i += 1
            continue
        end = _literal_end(code, i)
        raw = code[i + 1:end - 1]
        start = i
        i = end
        key = normalize(raw)
        if key not in keys or any(a <= start <= b for a, b in spans):
            continue
        number = text.count("\n", 0, start) + 1
        line = lines[number - 1] if number <= len(lines) else ""
        if IGNORE in line or line.lstrip().startswith("//"):
            continue
        found.append((key, rel, number, CARRY in line))
    return found


def carried_literals(keys: set[str], funcs, members, inits) -> list[tuple[str, str, int, bool]]:
    """Table keys used as plain String values: (key, file, line, marked)."""
    found: list[tuple[str, str, int, bool]] = []
    for rel in SCOPED_FILES:
        text = (ROOT / rel).read_text(encoding="utf-8")
        found += carried_in(text, keys, lookup_spans(text, funcs, members, inits), rel)
    return found


def main() -> int:
    try:
        en = table_entries(EN_TABLE)
        zh = table_entries(ZH_TABLE)
        if set(en) != set(zh):
            raise ValueError("English and Chinese tables must contain the same keys")
    except (ValueError, OSError) as error:
        print(error)
        return 1
    keys = {normalize(key) for key in en}
    english = english_ui_literals()
    funcs, members, inits = swift_signatures()
    carried = carried_literals(keys, funcs, members, inits)
    wanted = scoped_literals() | l_literals() | english | {key: rel for key, rel, _, _ in carried}
    missing = sorted(set(wanted) - keys)
    for key in missing:
        print(f"MISSING  {wanted[key]}: {key}")
    chinese = {normalize(key): value for key, value in zh.items()}
    untranslated = sorted(key for key in english if key in chinese and not CJK.search(chinese[key]))
    for key in untranslated:
        print(f"NO-ZH    {english[key]}: {key}")
    unmarked = [(rel, number, key) for key, rel, number, marked in carried if not marked]
    for rel, number, key in unmarked:
        print(f"CARRIED  {rel}:{number}: {key}")
    unused = sorted(keys - set(wanted))
    if "--unused" in sys.argv:
        for key in unused:
            print(f"unused?  {key}")
    if missing or untranslated or unmarked:
        if missing:
            print(f"\n{len(missing)} key(s) missing from {EN_TABLE.relative_to(ROOT)}")
        if untranslated:
            print(f"{len(untranslated)} English key(s) without a Chinese translation in {ZH_TABLE.relative_to(ROOT)}")
        if unmarked:
            print(f"{len(unmarked)} table key(s) carried as a plain String without a "
                  f"`// {CARRY}` (localized where it is shown) or `// {IGNORE}` (data) mark")
        return 1
    print(f"OK: {len(wanted)} scoped/L()/carried keys covered by en.lproj "
          f"({len(keys)} entries, {len(unused)} without a scoped source)")
    return 0


if __name__ == "__main__":
    sys.exit(main())

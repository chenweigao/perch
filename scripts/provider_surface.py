"""What the bridge and its workers require from each provider package.

Shared by scripts/generate-provider-manifests.py, which verifies the surface
against the published artifacts, and scripts/check-provider-versions.py, which
re-reads the sources and fails when they drift from the verified manifest.
Both run without credentials and without a provider CLI installed.
"""
from __future__ import annotations

import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "remote" / "provider-manifests.json"
PACKAGE_JSON = "remote/package.json"
INSTALLER = "scripts/install-native-service.sh"
BRIDGE = "remote/native-agent-service.py"
WORKER = "remote/claude-worker.mjs"
QODER_WORKER = "remote/qoder-worker.mjs"

# Provider key -> (package, worker or None, pin file or None). dsh, kimi and agy
# speak ACP to the bridge, so their surface is the protocol methods below rather
# than a JavaScript SDK.
PROVIDERS = {
    "claude": {"package": "@anthropic-ai/claude-agent-sdk", "source": WORKER, "pin": PACKAGE_JSON},
    "qodercn": {"package": "@qodercn-ai/qodercn-agent-sdk", "source": QODER_WORKER, "pin": PACKAGE_JSON},
    "qoder": {"package": "@qoder-ai/qoder-agent-sdk", "source": QODER_WORKER, "pin": PACKAGE_JSON},
    "dsh": {"package": "deepseek-harness-sdk", "source": None, "pin": INSTALLER},
    "kimi": {"package": "@moonshot-ai/kimi-code", "source": None, "pin": None},
    "agy": {"package": None, "source": None, "pin": None},
}
ACP_PROVIDERS = ("dsh", "kimi", "agy")

# Values whose own object keys are not options of the call they sit in.
SKIP_SUBTREES = {"hooks", "canUseTool", "resolveModel"}
# Calls whose first argument is an options object of the SDK.
OPTION_CALLS = ("query", "startDaemon", "getModels")

# Shapes the workers build inside a skipped subtree; verified by name so a
# rename or a dropped field in the SDK still fails the check.
EXTRAS = {
    "claude": {"canUseToolContext": ["agentID", "decisionReason", "signal", "toolUseID"],
               "permissionResult": ["behavior", "message", "updatedInput"]},
    "qodercn": {"canUseToolContext": ["description", "signal", "title", "toolUseID"],
                "permissionResult": ["behavior", "message", "updatedInput"],
                "resolveModelResult": ["model", "parameters"],
                "modelParameters": ["contextWindow", "outerProvider", "reasoningEffort"]},
}
EXTRAS["qoder"] = EXTRAS["qodercn"]

METHOD = re.compile(r"^(?:(?:session|fs|terminal)/[a-z_]+|initialize|authenticate)$")
IDENTIFIER = re.compile(r"[A-Za-z_$][\w$]*")


def _skip_string(text: str, index: int) -> int:
    quote = text[index]
    index += 1
    while index < len(text):
        if text[index] == "\\":
            index += 2
            continue
        if text[index] == quote:
            return index + 1
        index += 1
    return index


def _skip_comment(text: str, index: int) -> int:
    if text[index + 1] == "/":
        end = text.find("\n", index)
        return len(text) if end < 0 else end + 1
    end = text.find("*/", index)
    return len(text) if end < 0 else end + 2


def object_keys(text: str, start: int) -> tuple[set[str], int]:
    """Keys of the object literal whose `{` sits at `start`, plus its end.

    Reads the literal's own keys and the keys of object literals one level
    deeper, which is where conditional spreads put them. Anything below that,
    and everything inside a `hooks`, `canUseTool` or `resolveModel` value, is
    somebody else's shape.
    """
    keys: set[str] = set()
    depth = 0
    containers: list[str] = []
    skip_depth: int | None = None
    property_start = True
    index = start
    while index < len(text):
        char = text[index]
        if char in "\"'`":
            index = _skip_string(text, index)
            property_start = False
            continue
        if char == "/" and index + 1 < len(text) and text[index + 1] in "/*":
            index = _skip_comment(text, index)
            continue
        if char in "{([":
            containers.append(char)
            if char == "{":
                depth += 1
                property_start = True
            else:
                property_start = False
            index += 1
            continue
        if char in "})]":
            if containers:
                containers.pop()
            if char == "}":
                depth -= 1
                if depth == 0:
                    return keys, index + 1
                if skip_depth is not None and depth <= skip_depth:
                    skip_depth = None
            property_start = False
            index += 1
            continue
        if char == ",":
            property_start = bool(containers) and containers[-1] == "{"
            index += 1
            continue
        if char in " \t\r\n":
            index += 1
            continue
        if property_start and (char.isalpha() or char in "_$"):
            name = IDENTIFIER.match(text, index).group(0)
            after = index + len(name)
            while after < len(text) and text[after] in " \t\r\n":
                after += 1
            if after < len(text) and text[after] in ":,}":
                if depth <= 2 and (skip_depth is None or depth <= skip_depth):
                    keys.add(name)
                if depth == 1 and name in SKIP_SUBTREES and text[after] == ":":
                    skip_depth = depth
                index = after + 1 if text[after] == ":" else after
                property_start = False
                continue
        property_start = False
        index += 1
    return keys, index


def worker_surface(text: str) -> dict[str, list[str]]:
    """Exports, handle methods and option keys one worker takes from its SDK."""
    exports = set()
    for match in re.finditer(r"const\s*\{([^}]*)\}\s*=\s*await\s+import\(", text):
        exports |= {name.strip() for name in match.group(1).split(",") if name.strip()}
    exports |= set(re.findall(r"\bsdk\.([A-Za-z_$][\w$]*)", text))
    handles = set(re.findall(r"\b(?:active|target|daemon)\.([A-Za-z_$][\w$]*)\s*\(", text))
    options: set[str] = set()
    for match in re.finditer(r"\boptions\s*:\s*\{", text):
        options |= object_keys(text, match.end() - 1)[0]
    for name in OPTION_CALLS:
        for match in re.finditer(rf"\b{name}\s*\(\s*\{{", text):
            options |= object_keys(text, match.end() - 1)[0]
    return {"exports": sorted(exports), "handleMethods": sorted(handles), "options": sorted(options)}


def acp_methods(text: str) -> list[str]:
    """ACP method names the bridge sends or matches on."""
    found = {literal for literal in re.findall(r"['\"]([a-z]+(?:/[a-z_]+)?)['\"]", text) if METHOD.match(literal)}
    return sorted(found)


def extras_used(text: str, extras: dict[str, list[str]]) -> dict[str, list[str]]:
    """Declared extra shapes that the source still builds."""
    return {group: sorted(name for name in names if re.search(rf"\b{re.escape(name)}\b", text))
            for group, names in extras.items()}


def package_pins() -> dict[str, str]:
    """Versions the installer and the bridge package actually install."""
    data = json.loads((ROOT / PACKAGE_JSON).read_text(encoding="utf-8"))
    pins = dict(data.get("dependencies", {}))
    installer = (ROOT / INSTALLER).read_text(encoding="utf-8")
    match = re.search(r'"(deepseek-harness-sdk)==([^"]+)"', installer)
    if match:
        pins[match.group(1)] = match.group(2)
    return pins


def bridge_package_names() -> set[str]:
    """Scoped package names the bridge names in its own messages."""
    text = (ROOT / BRIDGE).read_text(encoding="utf-8")
    return set(re.findall(r"@[a-z0-9-]+/[a-z0-9-]+", text))

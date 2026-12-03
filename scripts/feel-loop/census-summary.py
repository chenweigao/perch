#!/usr/bin/env python3
"""Print a feel-loop census report (LOOP/evidence/census-<date>.json) as short tables.

    census-summary.py CENSUS_JSON [--scenario S1] [--rows 8] [--stacks 10]

The census counts, per concrete class and during the measured window, layer
redraws, layout passes, frame changes and dirty-marking requests, with the call
stacks behind the requests. Its hooks slow every call they wrap: compare counts
and shares between classes or between builds, never its milliseconds with an
A/B or a baseline.
"""
import argparse
import json
import re

TABLES = [("display", "ms"), ("layout", "ms_exclusive"), ("layer_needs_display", "count"),
          ("display_fully_visible", "ms"), ("display_partly_visible", "ms"), ("display_offscreen", "ms"), ("display_hidden", "ms"),
          ("layer_dirty_fully_visible", "count"), ("layer_dirty_partly_visible", "count"), ("layer_dirty_offscreen", "count"), ("layer_dirty_hidden", "count"),
          ("needs_display", "count"), ("needs_layout", "count"), ("invalidate_intrinsic", "count"), ("frame_size_changed", "count")]


MODULES = {"SwiftUI", "SwiftUICore", "NavigationPreview", "AgentWorkbench", "WorkbenchCore", "Swift"}


def readable(name):
    """`_TtGC7SwiftUI13NSHostingViewV17NavigationPreview...22NativeAssistantActions_` (an ObjC
    name, as KVO subclasses report it) -> `NSHostingView<NativeAssistantActions>`."""
    name = re.sub(r"^(\.\.)?NSKVONotifying_", "", name)
    if not name.startswith("_Tt"):
        return name
    words, index = [], 3
    while index < len(name):
        if name[index].isdigit():
            end = index
            while end < len(name) and name[end].isdigit():
                end += 1
            length = int(name[index:end])
            word = name[end:end + length]
            index = end + length
            if word and word not in MODULES and not word.startswith("$"):
                words.append(word)
        else:
            index += 1
    if not words:
        return name
    return words[0] + "".join("<" + word for word in words[1:]) + ">" * (len(words) - 1)


def short(name, width=72):
    name = readable(name)
    return name if len(name) <= width else name[:width - 3] + "..."


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("census")
    parser.add_argument("--scenario", action="append")
    parser.add_argument("--rows", type=int, default=8)
    parser.add_argument("--stacks", type=int, default=10)
    args = parser.parse_args(argv)
    report = json.load(open(args.census))
    print("census %s  sha %s" % (report.get("job"), (report.get("sha") or "")[:10]))
    for scenario, entry in report.get("scenarios", {}).items():
        if args.scenario and scenario not in args.scenario:
            continue
        census = entry.get("census") or {}
        print("\n## %s  status=%s  window=%ss" % (scenario, entry.get("status"), census.get("window_s")))
        for table, metric in TABLES:
            rows = census.get(table) or []
            total = census.get(table + "_total") or {}
            if not rows:
                continue
            print("\n%s  (total count %s, ms %s)" % (table, total.get("count"), total.get("ms")))
            for row in sorted(rows, key=lambda r: -(r.get(metric) or 0))[:args.rows]:
                extra = ", ".join("%s=%s" % (k, row[k]) for k in ("ms", "ms_exclusive", "megapixels", "dirty_fraction_sum")
                                  if k in row)
                print("  %7d  %-72s %s" % (row.get("count", 0), short(row.get("class", "?")), extra))
        stacks = census.get("stacks") or []
        if stacks and args.stacks:
            print("\nstacks behind dirty marks (top %d)" % args.stacks)
            for stack in stacks[:args.stacks]:
                print("  %6d  %s  %s" % (stack["count"], stack["event"], short(stack["class"], 60)))
                for frame in stack["frames"][1:7]:
                    print("            %s" % frame[:150])


if __name__ == "__main__":
    main()

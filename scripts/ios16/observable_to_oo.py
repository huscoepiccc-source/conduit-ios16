#!/usr/bin/env python3
"""Convert an `@Observable` class to `ObservableObject` (conduit-ios16).

The Observation framework is iOS 17+. For each class named on the command
line (FILE:CLASS), this:

  * drops `@Observable` and adds `ObservableObject` to the conformances,
  * drops `@ObservationIgnored` (those properties stay unpublished),
  * marks every other stored `var` in the class body `@Published`,
  * drops `import Observation`.

It is a one-time helper (upstream rarely adds @Observable classes); run it
again for a class upstream adds, then fix its views by hand
(docs/fork/iOS16兼容清单.md, "Observation").

    python3 scripts/ios16/observable_to_oo.py Conduit/Services/KanbanStore.swift:KanbanStore
"""
from __future__ import annotations

import re
import sys

VAR_RE = re.compile(
    r"^(?P<indent>\s*)(?P<attrs>(?:@\w+(?:\([^)]*\))?\s+)*)"
    r"(?P<mods>(?:(?:private|fileprivate|internal|public)(?:\(set\))?\s+|nonisolated\s+)*)"
    r"var\s+(?P<name>\w+)(?P<rest>.*)$"
)


def strip_strings(line: str) -> str:
    """The line without string literals and a trailing // comment, for brace counting."""
    line = re.sub(r'"(?:\\.|[^"\\])*"', '""', line)
    idx = line.find("//")
    return line if idx < 0 else line[:idx]


def is_stored(rest: str, following: list[str]) -> bool:
    code = strip_strings(rest)
    if "{" not in code:
        return True  # `var x: T` or `var x = 1`
    after = code.split("{", 1)[1].strip()
    if not after:
        for nxt in following:
            nxt = nxt.strip()
            if nxt:
                after = nxt
                break
    return after.startswith(("willSet", "didSet"))


def convert(path: str, cls: str) -> None:
    with open(path, encoding="utf-8", newline="") as fh:
        text = fh.read()
    nl = "\r\n" if "\r\n" in text else "\n"
    lines = text.split(nl)

    decl = re.compile(rf"^(\s*)((?:public |internal |private |fileprivate )?final class {cls}\b)(.*)$")
    start = next(i for i, l in enumerate(lines) if decl.match(l))
    # Drop @Observable on the lines above the declaration.
    j = start - 1
    while j >= 0 and lines[j].strip().startswith("@"):
        if lines[j].strip() == "@Observable":
            del lines[j]
            start -= 1
        j -= 1
    m = decl.match(lines[start])
    indent, head, tail = m.group(1), m.group(2), m.group(3)
    if "ObservableObject" not in tail:
        if tail.lstrip().startswith(":"):
            tail = re.sub(r":\s*", ": ObservableObject, ", tail, count=1)
        else:
            tail = ": ObservableObject" + tail
    lines[start] = indent + head + tail

    depth = 0
    i = start
    published = 0
    while i < len(lines):
        line = lines[i]
        code = strip_strings(line)
        if i > start and depth == 1:
            stripped = line.strip()
            if stripped.startswith("@ObservationIgnored"):
                lines[i] = line.replace("@ObservationIgnored ", "", 1).replace("@ObservationIgnored", "", 1)
            else:
                vm = VAR_RE.match(line)
                if (vm and "static" not in line.split("var")[0] and "lazy" not in line.split("var")[0]
                        and "@Published" not in vm.group("attrs")
                        and is_stored(vm.group("rest"), lines[i + 1:i + 4])):
                    lines[i] = vm.group("indent") + "@Published " + line.lstrip()
                    published += 1
        depth += code.count("{") - code.count("}")
        if i > start and depth == 0:
            break
        i += 1

    out = nl.join(lines)
    out = re.sub(r"^import Observation\r?\n", "", out, flags=re.M)
    with open(path, "w", encoding="utf-8", newline="") as fh:
        fh.write(out)
    print(f"{path}: {cls} -> ObservableObject, {published} @Published")


if __name__ == "__main__":
    for arg in sys.argv[1:]:
        p, c = arg.rsplit(":", 1)
        convert(p, c)

#!/usr/bin/env python3
"""iOS 16 codemod for the conduit-ios16 fork.

Rewrites iOS 17+ SwiftUI calls in the iOS targets to the shims in
Shared/Compat/. Idempotent: run it again after every upstream merge.

    python3 scripts/ios16/codemod.py            # rewrite in place
    python3 scripts/ios16/codemod.py --check    # exit 1 if anything is left

See docs/fork/iOS16兼容清单.md for what it covers and what is done by hand.
"""
from __future__ import annotations

import argparse
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]

# Folders whose Swift files are compiled into an iOS target.
SCOPES = [
    "Conduit",
    "Shared",
    "ConduitWidgets",
    "ConduitShareExtension",
    "ConduitNotificationService",
    "ConduitLocationPush",
]
SKIP = ["Shared/Compat"]

# (pattern, replacement). Each pattern must not match its own output.
RULES: list[tuple[re.Pattern[str], str]] = [
    (re.compile(r"\.onChange\((\s*)of:"), r".onChangeCompat(\1of:"),
    (re.compile(r"AccessibilityNotification\.Announcement\("), "AccessibilityAnnouncementCompat("),
    (re.compile(r"@Environment\(\\\.dismissWindow\)"), r"@Environment(\\.dismissWindowCompat)"),
    (re.compile(r"CASpringAnimation\(perceptualDuration:"), "CASpringAnimation.compat(perceptualDuration:"),
    (re.compile(r"\bContentUnavailableView\b(?!Compat)"), "ContentUnavailableViewCompat"),
    (re.compile(r"\.topBarTrailing\b(?!Compat)"), ".topBarTrailingCompat"),
    (re.compile(r"\.topBarLeading\b(?!Compat)"), ".topBarLeadingCompat"),
    (re.compile(r"\.safeAreaPadding\("), ".safeAreaPaddingCompat("),
    (re.compile(r"\.scrollClipDisabled\("), ".scrollClipDisabledCompat("),
    (re.compile(r"\.defaultScrollAnchor\("), ".defaultScrollAnchorCompat("),
    (re.compile(r"\.scrollIndicatorsFlash\("), ".scrollIndicatorsFlashCompat("),
    (re.compile(r"\.scrollTargetLayout\("), ".scrollTargetLayoutCompat("),
    (re.compile(r"\.navigationDestination\(item:"), ".navigationDestinationCompat(item:"),
    (re.compile(r"\bUnevenRoundedRectangle\b(?!Compat)"), "UnevenRoundedRectangleCompat"),
    # AVAudioApplication (iOS 17+) -> AudioApplicationCompat
    (re.compile(r"AVAudioApplication\.shared\.recordPermission"), "AudioApplicationCompat.recordPermission"),
    (re.compile(r"AVAudioApplication\.requestRecordPermission\(\)"), "AudioApplicationCompat.requestRecordPermission()"),
    (re.compile(r"AVAudioApplication\.recordPermission\b"), "AudioApplicationCompat.RecordPermission"),
    (re.compile(r"AVAudioApplication\.inputMuteStateChangeNotification"), "AudioApplicationCompat.inputMuteStateChangeNotification"),
    (re.compile(r"object: AVAudioApplication\.shared\b"), "object: AudioApplicationCompat.notificationObject"),
    (re.compile(r"AVAudioApplication\.shared\.isInputMuted"), "AudioApplicationCompat.isInputMuted"),
    (re.compile(r"AVAudioApplication\.shared\.setInputMuted\("), "AudioApplicationCompat.setInputMuted("),
]


def swift_files() -> list[pathlib.Path]:
    out = []
    for scope in SCOPES:
        for path in sorted((ROOT / scope).rglob("*.swift")):
            rel = path.relative_to(ROOT).as_posix()
            if any(rel.startswith(s + "/") for s in SKIP):
                continue
            out.append(path)
    return out


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true", help="report only, exit 1 if a rewrite is due")
    args = parser.parse_args()

    total = 0
    per_rule = [0] * len(RULES)
    touched = []
    for path in swift_files():
        with open(path, encoding="utf-8", newline="") as fh:
            text = fh.read()
        new = text
        for i, (pattern, repl) in enumerate(RULES):
            new, n = pattern.subn(repl, new)
            per_rule[i] += n
            total += n
        if new != text:
            touched.append(path.relative_to(ROOT).as_posix())
            if not args.check:
                path.write_bytes(new.encode("utf-8"))

    for (pattern, repl), n in zip(RULES, per_rule):
        if n:
            print(f"{n:5d}  {pattern.pattern}  ->  {repl}")
    print(f"{total} rewrites in {len(touched)} files" + (" (check only)" if args.check else ""))
    return 1 if (args.check and total) else 0


if __name__ == "__main__":
    sys.exit(main())

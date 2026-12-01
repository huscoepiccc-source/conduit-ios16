#!/usr/bin/env python3
"""List likely iOS 17+ API uses the codemod doesn't cover (conduit-ios16).

A heuristic for a human: the compiler (deployment target 16.4) is the real
judge. Lines already inside an `if #available(iOS 17` (or a newer one) on
the few lines above, or in a type/func marked `@available(iOS 17`, are
skipped as best it can tell; the rest are printed as file:line: [api] text.

    python3 scripts/ios16/scan_ios17.py                  # whole iOS source tree
    python3 scripts/ios16/scan_ios17.py --since main@{1} # only files changed since a ref
    python3 scripts/ios16/scan_ios17.py --summary        # counts per API

See docs/fork/iOS16移植手册.md, section 3, for what to do with each.
"""
from __future__ import annotations

import argparse
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SCOPES = ["Conduit", "Shared", "ConduitWidgets", "ConduitShareExtension",
          "ConduitNotificationService", "ConduitLocationPush"]
SKIP = ["Shared/Compat/"]

# (label, regex). iOS 17.0 unless noted. Keep in step with the handbook.
APIS: list[tuple[str, str]] = [
    ("Observation @Observable", r"@Observable\b"),
    ("Observation @Bindable", r"@Bindable\b"),
    ("Observation @Environment(Type.self)", r"@Environment\([A-Z]\w*\.self\)"),
    ("Observation .environment(object)", r"\.environment\([a-z][\w.]*\)"),
    ("Observation withObservationTracking", r"withObservationTracking"),
    ("Observation import", r"^import Observation"),
    ("onChange (not rewritten)", r"\.onChange\(of:"),
    ("ContentUnavailableView (not rewritten)", r"\bContentUnavailableView\b(?!Compat)"),
    ("TipKit", r"\bTipView\b|\bTips\.|: Tip\b|\.popoverTip|import TipKit"),
    ("SwiftData", r"import SwiftData|@Model\b|@Query\b|ModelContainer"),
    ("symbolEffect", r"\.symbolEffect\(|\.contentTransition\(\.symbolEffect"),
    ("sensoryFeedback", r"\.sensoryFeedback\("),
    ("scrollPosition / scrollTargetBehavior", r"\.scrollPosition\(|\.scrollTargetBehavior\("),
    ("containerRelativeFrame", r"\.containerRelativeFrame\("),
    ("contentMargins", r"\.contentMargins\("),
    ("phase/keyframe animator", r"phaseAnimator|keyframeAnimator|PhaseAnimator|KeyframeAnimator"),
    ("animation with body / completion", r"\.animation\([^)]*\)\s*\{|withAnimation\([^)]*completion:"),
    ("visualEffect / geometryGroup", r"\.visualEffect\s*\{|\.geometryGroup\("),
    ("inspector", r"\.inspector\("),
    ("onKeyPress", r"\.onKeyPress\("),
    ("focusEffectDisabled / focusable(interactions:)", r"\.focusEffectDisabled|\.focusable\([^)]*interactions"),
    ("toolbar(removing:) / toolbarTitleDisplayMode", r"\.toolbar\(removing:|\.toolbarTitleDisplayMode\("),
    ("searchable(isPresented:)", r"\.searchable\([^)]*isPresented:"),
    ("selectionDisabled / listSectionSpacing", r"\.selectionDisabled\(|\.listSectionSpacing\(|\.listRowSpacing\("),
    ("typesettingLanguage / textScale", r"\.typesettingLanguage\(|\.textScale\("),
    ("presentationContentInteraction / presentationSizing", r"\.presentationContentInteraction\(|\.presentationSizing\("),
    ("MapKit for SwiftUI 17", r"MapCameraPosition|Map\((position|initialPosition)|\bMarker\(|\bAnnotation\(|MapPolyline|MapCircle|UserAnnotation|\.mapControls|\.mapStyle"),
    ("CLMonitor / CLLocationUpdate / CLBackgroundActivitySession", r"\bCLMonitor\b|CLLocationUpdate|CLBackgroundActivitySession|CLServiceSession"),
    ("AVAudioApplication (not rewritten)", r"\bAVAudioApplication\b"),
    ("Widget: AppIntentConfiguration / AppIntentTimelineProvider", r"AppIntentConfiguration|AppIntentTimelineProvider|WidgetConfigurationIntent"),
    ("Widget: Button/Toggle(intent:)", r"Button\(intent:|Toggle\([^)]*intent:"),
    ("Widget: containerBackground", r"\.containerBackground\("),
    ("Widget: invalidatableContent / widgetAccentable", r"\.invalidatableContent\("),
    ("AppIntents 17: LiveActivityIntent / IntentParameterDependency", r"LiveActivityIntent|IntentParameterDependency|AudioPlaybackIntent"),
    ("Asset symbols ImageResource / ColorResource", r"\bImage\(\.[a-z]\w*\)|\bColor\(\.[a-z]\w*\)|ImageResource|ColorResource"),
    ("Text.foregroundStyle in concatenation", r"Text\([^)]*\)\.foregroundStyle\([^)]*\)\s*\+|\+\s*Text\([^)]*\)\.foregroundStyle"),
    ("UnevenRoundedRectangle (not rewritten)", r"\bUnevenRoundedRectangle\b(?!Compat)"),
    ("topBarTrailing/Leading (not rewritten)", r"\.topBar(Trailing|Leading)\b(?!Compat)"),
    ("navigationDestination(item:) (not rewritten)", r"\.navigationDestination\(item:"),
    ("StoreKit views", r"SubscriptionStoreView|StoreView\(|ProductView\("),
    ("UIKit 17: UITraitChangeObservable / registerForTraitChanges", r"registerForTraitChanges|UITraitChangeObservable"),
    ("UIKit 17: UIContentUnavailableConfiguration", r"UIContentUnavailableConfiguration"),
    ("Foundation 17: Calendar.RecurrenceRule / Predicate", r"Calendar\.RecurrenceRule|#Predicate"),
]

AVAIL_RE = re.compile(r"#available\(iOS (1[7-9]|2\d)|@available\(iOS (1[7-9]|2\d)")


def files(since: str | None) -> list[pathlib.Path]:
    if since:
        out = subprocess.run(["git", "diff", "--name-only", since, "--", *SCOPES],
                             cwd=ROOT, capture_output=True, text=True, check=True).stdout.split()
        paths = [ROOT / p for p in out if p.endswith(".swift")]
    else:
        paths = [p for s in SCOPES for p in (ROOT / s).rglob("*.swift")]
    return sorted(p for p in paths if p.exists()
                  and not any(p.relative_to(ROOT).as_posix().startswith(s) for s in SKIP))


def guarded(lines: list[str], i: int) -> bool:
    # Same line or up to 6 lines above mention an iOS 17+ availability check.
    return any(AVAIL_RE.search(lines[j]) for j in range(max(0, i - 6), i + 1))


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--since", help="only files changed since this git ref")
    ap.add_argument("--summary", action="store_true")
    args = ap.parse_args()

    compiled = [(label, re.compile(rx, re.M)) for label, rx in APIS]
    counts: dict[str, int] = {}
    for path in files(args.since):
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        rel = path.relative_to(ROOT).as_posix()
        for i, line in enumerate(lines):
            s = line.strip()
            if s.startswith("//") or s.startswith("///"):
                continue
            for label, rx in compiled:
                if rx.search(line) and not guarded(lines, i):
                    counts[label] = counts.get(label, 0) + 1
                    if not args.summary:
                        print(f"{rel}:{i + 1}: [{label}] {s[:140]}")
    print("\n== summary", file=sys.stderr)
    for label, n in sorted(counts.items(), key=lambda kv: -kv[1]):
        print(f"{n:5d}  {label}", file=sys.stderr)
    print(f"{sum(counts.values())} candidate lines", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())

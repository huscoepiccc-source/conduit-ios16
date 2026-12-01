#!/usr/bin/env python3
"""Write the entitlements each binary is fake-signed with for TrollStore.

TrollStore installs an app with whatever entitlements its code signature
carries; there is no provisioning profile. An unsigned build carries none,
so the app group containers, the Keychain and push registration would all
fail. This takes each target's .entitlements file and adds what a
provisioning profile would have supplied (application-identifier, team
identifier, a Keychain access group).

    python3 scripts/ios16/make_entitlements.py --out build/entitlements

Writes <out>/<Target>.plist for each iOS target. The workflow
(.github/workflows/trollstore-ipa.yml) signs each binary with `ldid -S<plist>`.
See docs/fork/决策记录.md D-004 for why the bundle ids and team stay upstream's.
"""
from __future__ import annotations

import argparse
import pathlib
import plistlib

ROOT = pathlib.Path(__file__).resolve().parents[2]
TEAM_ID = "U2TH557QA8"  # upstream's team, kept so bundle ids and push topic match
APP_ID = "com.milim.relay"

# Target -> (entitlements file, bundle id)
TARGETS = {
    "Conduit": ("Conduit/Conduit.entitlements", APP_ID),
    "ConduitNotificationService": (
        "ConduitNotificationService/ConduitNotificationService.entitlements",
        APP_ID + ".NotificationService",
    ),
    "ConduitLocationPush": ("ConduitLocationPush/ConduitLocationPush.entitlements", APP_ID + ".LocationPush"),
    "ConduitWidgets": ("ConduitWidgets/ConduitWidgets.entitlements", APP_ID + ".widgets"),
    "ConduitShareExtension": (
        "ConduitShareExtension/ConduitShareExtension.entitlements",
        APP_ID + ".ShareExtension",
    ),
}


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", required=True)
    args = parser.parse_args()
    out = pathlib.Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    for target, (path, bundle_id) in TARGETS.items():
        with open(ROOT / path, "rb") as fh:
            ents = plistlib.load(fh)
        ents["application-identifier"] = f"{TEAM_ID}.{bundle_id}"
        ents["com.apple.developer.team-identifier"] = TEAM_ID
        groups = [f"{TEAM_ID}.{bundle_id}"]
        if bundle_id != APP_ID:
            groups.append(f"{TEAM_ID}.{APP_ID}")
        ents["keychain-access-groups"] = groups
        with open(out / f"{target}.plist", "wb") as fh:
            plistlib.dump(ents, fh)
        print(f"{target}: {len(ents)} entitlements -> {out / (target + '.plist')}")


if __name__ == "__main__":
    main()

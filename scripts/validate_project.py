#!/usr/bin/env python3
"""Validate CaptionFloat project files that can be checked without Xcode."""

from __future__ import annotations

import plistlib
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
errors: list[str] = []


def fail(message: str) -> None:
    errors.append(message)


def load_plist(path: Path) -> dict:
    try:
        with path.open("rb") as handle:
            data = plistlib.load(handle)
    except Exception as exc:  # noqa: BLE001
        fail(f"{path.relative_to(ROOT)} is not a valid plist: {exc}")
        return {}
    if not isinstance(data, dict):
        fail(f"{path.relative_to(ROOT)} is not a plist dictionary")
        return {}
    return data


def check_yaml() -> None:
    try:
        import yaml
    except ImportError:
        fail("PyYAML is required to validate project.yml")
        return

    project = ROOT / "project.yml"
    workflow = ROOT / ".github/workflows/build-ipa.yml"
    for path in (project, workflow):
        if not path.exists():
            fail(f"missing {path.relative_to(ROOT)}")
            continue
        try:
            with path.open("r", encoding="utf-8") as handle:
                yaml.safe_load(handle)
        except Exception as exc:  # noqa: BLE001
            fail(f"{path.relative_to(ROOT)} YAML error: {exc}")

    if project.exists():
        with project.open("r", encoding="utf-8") as handle:
            spec = yaml.safe_load(handle)
        targets = spec.get("targets", {})
        for name in ("CaptionFloat", "CaptionFloatBroadcast"):
            if name not in targets:
                fail(f"project.yml is missing target {name}")
        for name in ("CaptionFloat", "CaptionFloatBroadcast"):
            if "info" in targets.get(name, {}):
                fail(
                    f"project.yml target {name} must not contain an 'info:' block; "
                    "XcodeGen would rewrite the checked-in Info.plist and drop NSExtension keys"
                )
        app = targets.get("CaptionFloat", {})
        deps = app.get("dependencies", [])
        if not any(dep.get("target") == "CaptionFloatBroadcast" and dep.get("embed") for dep in deps if isinstance(dep, dict)):
            fail("CaptionFloat must embed CaptionFloatBroadcast")


def check_plists() -> None:
    app = load_plist(ROOT / "CaptionFloat/Info.plist")
    ext = load_plist(ROOT / "CaptionFloatBroadcast/Info.plist")
    app_ent = load_plist(ROOT / "CaptionFloat/CaptionFloat.entitlements")
    ext_ent = load_plist(ROOT / "CaptionFloatBroadcast/CaptionFloatBroadcast.entitlements")

    modes = app.get("UIBackgroundModes", [])
    if "audio" not in modes:
        fail("CaptionFloat Info.plist must include audio background mode")
    if "picture-in-picture" not in modes:
        fail("CaptionFloat Info.plist must include picture-in-picture background mode")
    if app.get("CaptionFloatAppGroupIdentifier") != "group.com.captionfloat.shared":
        fail("CaptionFloat Info.plist App Group identifier mismatch")

    extension = ext.get("NSExtension", {})
    if not isinstance(extension, dict):
        fail("Broadcast Info.plist NSExtension must be a dictionary")
        return
    if extension.get("NSExtensionPointIdentifier") != "com.apple.broadcast-services-upload":
        fail("Broadcast extension point identifier is wrong")
    if extension.get("RPBroadcastProcessMode") != "RPBroadcastProcessModeSampleBuffer":
        fail("RPBroadcastProcessMode must be a direct child of NSExtension")
    attributes = extension.get("NSExtensionAttributes")
    if isinstance(attributes, dict) and "RPBroadcastProcessMode" in attributes:
        fail("RPBroadcastProcessMode must not be nested inside NSExtensionAttributes")
    if "RPBroadcastProcessMode" in ext:
        fail("RPBroadcastProcessMode must live under NSExtension, not at the plist root")

    for label, entitlements in (("app", app_ent), ("broadcast", ext_ent)):
        groups = entitlements.get("com.apple.security.application-groups", [])
        if "group.com.captionfloat.shared" not in groups:
            fail(f"{label} entitlements missing group.com.captionfloat.shared")


def check_sources() -> None:
    required = [
        "CaptionFloat/CaptionFloatApp.swift",
        "CaptionFloat/ContentView.swift",
        "CaptionFloat/SettingsView.swift",
        "CaptionFloat/LiveTranslator.swift",
        "CaptionFloat/PictureInPictureSession.swift",
        "CaptionFloatBroadcast/SampleHandler.swift",
        "CaptionFloatBroadcast/CaptionFrameProcessor.swift",
        "Shared/AppGroupResolver.swift",
        "Shared/DarwinBridge.swift",
        "Shared/LoopbackIPC.swift",
        "Shared/CaptureSettings.swift",
        "README.md",
    ]
    for relative in required:
        if not (ROOT / relative).exists():
            fail(f"missing {relative}")

    sample = (ROOT / "CaptionFloatBroadcast/SampleHandler.swift").read_text(encoding="utf-8")
    if "RPBroadcastSampleHandler" not in sample:
        fail("SampleHandler must subclass RPBroadcastSampleHandler")
    if "autoreleasepool" not in sample:
        fail("SampleHandler must wrap frame handling in autoreleasepool")

    translator = (ROOT / "CaptionFloat/LiveTranslator.swift").read_text(encoding="utf-8")
    if "zh-Hant" not in (ROOT / "Shared/CaptionFloatConfig.swift").read_text(encoding="utf-8"):
        fail("Traditional Chinese target language zh-Hant is missing")
    if "translationTask" not in (ROOT / "CaptionFloat/ContentView.swift").read_text(encoding="utf-8"):
        fail("ContentView must attach translationTask")
    if "LRUCache" not in translator and "LRUCache" not in (ROOT / "CaptionFloat/LRUCache.swift").read_text(encoding="utf-8"):
        fail("LRU cache is missing")

    loopback = ROOT / "Shared/LoopbackIPC.swift"
    if loopback.exists():
        text = loopback.read_text(encoding="utf-8")
        for needle in ("NWListener", "NWConnection", "loopback"):
            if needle not in text:
                fail(f"Shared/LoopbackIPC.swift is missing {needle}")

    processor = (ROOT / "CaptionFloatBroadcast/CaptionFrameProcessor.swift").read_text(encoding="utf-8")
    if "rightVerticalStrip" not in processor:
        fail("CaptionFrameProcessor must support the right-side vertical subtitle strip")

    for path in list((ROOT / "CaptionFloat").glob("*.swift")) + list((ROOT / "CaptionFloatBroadcast").glob("*.swift")) + list((ROOT / "Shared").glob("*.swift")):
        text = path.read_text(encoding="utf-8")
        if text.count("{") != text.count("}"):
            fail(f"{path.relative_to(ROOT)} has unbalanced braces")
        if text.count("(") != text.count(")"):
            fail(f"{path.relative_to(ROOT)} has unbalanced parentheses")


def main() -> int:
    check_yaml()
    check_plists()
    check_sources()
    if errors:
        print("Validation failed:")
        for item in errors:
            print(f" - {item}")
        return 1
    print("CaptionFloat project validation passed.")
    return 0


if __name__ == "__main__":
    sys.exit(main())

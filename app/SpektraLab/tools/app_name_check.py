#!/usr/bin/env python3
"""Verify the installed/exported app's names, not source keys.

Upstream (2026-10-22) named the app SpektraLab in every language. This iPad fork is its owner's own
app since 2026-12: Still in English and Japanese (定格 reads as "rated" in Japanese), 定格 in Chinese.
The bundle identifier is unchanged, so the installed app, its library and its Files folder carry over."""
import plistlib
import sys
from pathlib import Path

NAME = "Still"
NAMES = {"en": "Still", "ja": "Still", "zh-Hans": "定格", "zh-Hant": "定格"}
app = Path(sys.argv[1]).resolve()
bundles = [app]
problems = []
for bundle in bundles:
    try:
        info = plistlib.loads((bundle / "Info.plist").read_bytes())
        if info.get("CFBundleDisplayName") != NAME:
            problems.append(f"{bundle.name}: fallback display name is not {NAME}")
        if info.get("CFBundleDevelopmentRegion") != "en":
            problems.append(f"{bundle.name}: unsupported languages do not have the English fallback")
        for language in ("en", "zh-Hans", "zh-Hant", "ja"):
            table = plistlib.loads((bundle / f"{language}.lproj/InfoPlist.strings").read_bytes())
            if table.get("CFBundleDisplayName") != NAMES[language]:
                problems.append(f"{bundle.name}: {language} display name is not {NAMES[language]}")
            for key, value in table.items():
                if "Spek" in value:
                    problems.append(f"{bundle.name}: {language} {key} still says Spek")
    except (OSError, ValueError) as error:
        problems.append(f"{bundle.name}: incomplete localized metadata ({type(error).__name__})")
if problems:
    sys.exit("FAIL: " + "\n".join(problems))
print(f"PASS: {' and '.join(b.name for b in bundles)} are Still ｜ 定格 in all bundled languages")

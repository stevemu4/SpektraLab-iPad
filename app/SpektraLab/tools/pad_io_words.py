#!/usr/bin/env python3
"""Check the iPad import/export pages, including the iPad code in their shared hosts."""
import json
import re
from pathlib import Path

from localization_check import LANGUAGES, key_of, lookups, scan
from pad_settings_words import FORBIDDEN

APP = Path(__file__).resolve().parents[1]
PAD = "#if os(iOS) && !targetEnvironment(macCatalyst)"


def ipad_blocks(source):
    stack = []
    for line in source.splitlines():
        directive = line.strip()
        if directive.startswith("#if "):
            stack.append(True if directive == PAD else None)
        elif directive == "#else" and stack and stack[-1] is not None:
            stack[-1] = not stack[-1]
        elif directive == "#endif" and stack:
            stack.pop()
        elif True in stack and False not in stack:
            yield line


def check(app=APP):
    src = app / "Sources"
    strings = json.loads((app / "Resources/Localizable.xcstrings").read_text())["strings"]
    issues = []
    total = 0
    for area, host in (("Import", "MacImportFlow"), ("Export", "MacExportPage")):
        path = src / "Mac" / area / (host + ".swift")
        host_code = "\n".join(ipad_blocks(path.read_text()))
        # Direct Save to Photos is a separate editor action, outside the Export page.
        if area == "Export":
            host_code = "\n".join(ipad_blocks(path.read_text().split("struct MacExportPage:", 1)[1]))
        pages = [(path.name, host_code)]
        pages.extend((p.name, p.read_text()) for p in sorted((src / "Pad" / area).glob("*.swift")))
        if area == "Export":
            size = src / "Features/Export/SizePage.swift"
            pages.append((size.name, "\n".join(ipad_blocks(size.read_text()))))
        for name, code in pages:
            if "session.captureOneNote" in code:
                issues.append(f"{name}: Capture One help reaches the iPad import page")
            spans = set()
            for _, key, literals in lookups(code):
                spans.update(literals)
                # The shared run returns this legacy localized error. Only its equality comparison
                # is allowed; using the same key as a label or message must still fail.
                if name == "PadExportPage.swift" and key == "Allow SpektraLab to add photos in Settings.":
                    first = min(start for start, _ in literals)
                    if code[code.rfind("\n", 0, first) + 1:first].strip() == "if reason == L(":
                        continue
                total += 1
                values = strings.get(key, {}).get("localizations", {})
                for lang in ("en", *LANGUAGES):
                    value = key if lang == "en" else values.get(lang, {}).get("stringUnit", {}).get("value")
                    if not value or FORBIDDEN.search(value):
                        issues.append(f"{name}: {lang}: {value or 'missing ' + key}")
            for literal in scan(code):
                start, end = literal[:2]
                prefix = code[code.rfind("\n", 0, start) + 1:start].rstrip()
                if prefix.endswith(".accessibilityIdentifier("):
                    continue
                word = key_of([literal])
                if (start, end) not in spans and FORBIDDEN.search(word):
                    issues.append(f"{name}: {word!r}")
    if not total:
        issues.append("No iPad import/export words were checked")
    if issues:
        raise SystemExit("\n".join(issues))
    print(f"pad_io_words: {total} source lookups checked in 4 languages")


if __name__ == "__main__":
    check()

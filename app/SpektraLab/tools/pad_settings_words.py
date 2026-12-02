#!/usr/bin/env python3
"""Check the app-authored words reachable from iPad Settings in all four languages."""
import json
import re
from pathlib import Path

from localization_check import LANGUAGES, key_of, lookups, scan

APP = Path(__file__).resolve().parents[1]
SRC = APP / "Sources"
CATALOG = json.loads((APP / "Resources/Localizable.xcstrings").read_text())["strings"]
FORBIDDEN = re.compile(r"mac|访达|訪達|Finder|Capture\s*One|SpektraLab", re.I)
# Exactly the upstream notices in the credits, including the derivative's provenance.
CREDITS = {
    "Based on SpektraLab 2.4.2",
    "The SpektraLab engine is a C++/Metal implementation derived from spektrafilm by Andrea Volpato (GPL-3.0-or-later).",
    "The black-and-white films and their paper are SpektraLab's own profiles, built from their makers' published data sheets, under CC BY-SA 4.0 as well.",
}


def check():
    pages = sorted((SRC / "Pad/Settings").glob("*.swift"))
    route = (SRC / "App/Routes.swift").read_text().split("case .settings:", 1)[1].split("case .crop", 1)[0]
    problems = []
    if not pages or not re.search(r"#if os\(iOS\) && !targetEnvironment\(macCatalyst\)\s+PadSettingsRoot\(\)", route):
        problems.append("iPad Settings still uses the desktop settings route")
        pages = [SRC / "Mac/Settings/MacSettingsGeneral.swift"]
    keys = set()
    credits_seen = set()
    for page in pages:
        source = page.read_text()
        spans = set()
        for _, key, literals in lookups(source):
            keys.add((page.name, key))
            if page.name == "PadSettingsCredits.swift":
                credits_seen.add(key)
            spans.update(literals)
        for literal in scan(source):
            start, end = literal[:2]
            word = key_of([literal])
            # These two legacy values are compared to stored data, never passed to a text control.
            prefix = source[source.rfind("\n", 0, start) + 1:start].strip()
            if page.name == "PadSettingsSources.swift" and (
                (prefix == "let oldDefault =" and word == "SpektraLab Catalog")
                or (prefix.endswith("filter { $0.volume !=") and word == "Capture One")
            ):
                continue
            is_settings_identifier = prefix.endswith(".accessibilityIdentifier(") and word.startswith("mac.settings.")
            if (start, end) not in spans and FORBIDDEN.search(word) and not is_settings_identifier:
                problems.append(f"{page.name}: unlocalized {word!r}")

    # Reused pickers, sidebar and alerts get their labels from these models, outside Pad/Settings.
    shared = [
        ("Mac/Settings/SettingsWindowRoot.swift", "enum MacSettingsSection", "struct SettingsWindowRoot"),
        ("DesignSystem/AppearanceTokens.swift", "enum AppAppearance", "private struct AppColorScheme"),
        ("Services/AppSettings.swift", "enum SpaceOriginal", "    init(defaults:"),
        ("Model/ExportRecipe.swift", "struct ExportRecipe", None),
        ("Services/ExportRecipeStore.swift", "final class ExportRecipeStore", None),
        # RecipeWords.makes calls ExportWords.size with no cap; only the switch is reachable.
        ("Features/Export/ExportSheet.swift", "switch size {", "static func short("),
        ("Features/Import/LinkedFolderActions.swift", "var statusWord:", "var statusHint:"),
        ("Features/Import/LinkedFolderActions.swift", "var statusLine:", None),
        ("Features/Settings/DiagnosticsPage.swift", "static var never:", "#if SPK_LOG_UPLOAD"),
        ("Mac/Settings/MacSettingsStorage.swift", "static func budgets(", "private static let shades"),
        ("Services/WatermarkStore.swift", "enum WatermarkRefusal", "enum WatermarkAdded"),
        ("Mac/Settings/MacSettingsWatermarks.swift", "static func deleteMessage", "// MARK: the grid"),
    ]
    for path, begin, end in shared:
        source = (SRC / path).read_text().split(begin, 1)[1]
        if end:
            source = source.split(end, 1)[0]
        keys.update((path, key) for _, key, _ in lookups(source))
    # ExportRecipe.Destination localizes these persisted raw values with L(shown:).
    recipe = (SRC / "Model/ExportRecipe.swift").read_text().split("enum Destination:", 1)[1]
    choices = re.search(r"^\s*case (.+)$", recipe, re.M).group(1)
    keys.update(("Model/ExportRecipe.swift", key) for key in re.findall(r'"([^"]+)"', choices))
    for page, key in sorted(keys):
        values = CATALOG.get(key, {}).get("localizations", {})
        for lang in ("en", *LANGUAGES):
            value = key if lang == "en" else values.get(lang, {}).get("stringUnit", {}).get("value")
            if not value:
                problems.append(f"{page}: {lang} missing {key!r}")
            elif FORBIDDEN.search(value) and not (page == "PadSettingsCredits.swift" and key in CREDITS):
                problems.append(f"{page}: {lang}: {value!r}")
    required = CREDITS | {"The colour film and paper profiles are from spektrafilm by Andrea Volpato, under CC BY-SA 4.0."}
    for key in sorted(required - credits_seen):
        problems.append(f"Missing credit: {key}")
    if problems:
        raise SystemExit("\n".join(problems))
    print(f"pad_settings_words: {len(keys)} source/key pairs checked in 4 languages")


if __name__ == "__main__":
    check()

"""WCAG contrast of the shipped iPad theme, including text on the gradient."""
from pathlib import Path
import re

design = Path(__file__).resolve().parents[1] / "Sources/DesignSystem"


def ios_source(file):
    return (design / file).read_text().split("#if os(iOS)", 1)[1].split("#else", 1)[0]


def luminance(rgb):
    channels = [((rgb >> shift) & 255) / 255 for shift in (16, 8, 0)]
    linear = [c / 12.92 if c <= .04045 else ((c + .055) / 1.055) ** 2.4 for c in channels]
    return sum(c * w for c, w in zip(linear, (.2126, .7152, .0722)))


def contrast(fg, bg):
    low, high = sorted([luminance(fg), luminance(bg)])
    return (high + .05) / (low + .05)


theme = ios_source("Theme.swift")
defaults = ios_source("AppBackground.swift")
pairs = {name: tuple(int(n, 16) for n in values)
         for name, *values in re.findall(
             r"static let (\w+) = (?:ground|tone)\(dark: 0x(\w+), light: 0x(\w+)\)", theme)}
pairs["background"] = tuple(int(re.search(mode + r"Default: UInt32 = 0x(\w+)", defaults)[1], 16)
                            for mode in ("dark", "light"))
pairs["accentFill"] = (int(re.search(r"accentFill = Color\(hex: 0x(\w+)\)", theme)[1], 16),) * 2
for role, values in zip(("accentHigh", "accent"), re.findall(r"dark \? 0x(\w+) : 0x(\w+)", theme)):
    pairs[role] = tuple(int(n, 16) for n in values)

checks = []


def check(role, rgb, bg_name, bg, minimum=4.5):
    ratio = contrast(rgb, bg)
    assert ratio >= minimum, f"{role} on {bg_name}: {ratio:.2f} < {minimum}"
    checks.append(ratio)


for i in (0, 1):
    for surface in ("background", "panel", "card", "plot", "field", "glassFallback"):
        for role in ("text", "secondaryText", "dim", "accent", "accentHigh"):
            check(role, pairs[role][i], surface, pairs[surface][i])
        # A frame or a knob carries no label: WCAG 1.4.11's 3:1 against every surface it lies on.
        check("selection frame", pairs["selectionFrame"][i], surface, pairs[surface][i], 3)
    for fg, bg in (("onAccent", "accentFill"), ("onSelection", "selection")):
        check(fg, pairs[fg][i], bg, pairs[bg][i])

gradient = (design / "Theme.swift").read_text().split("struct AuroraBackground:", 1)[1]
base = int(re.search(r"lightBase: UInt32 = 0x(\w+)", gradient)[1], 16)
strength = float(re.search(r"lightStrength = ([0-9.]+)", gradient)[1])
assert 0 < strength <= 0.6, f"light gradient at {strength}: a wallpaper, not morning light"


def over(stop, alpha, ground):
    return sum(round(((stop >> k) & 255) * alpha + ((ground >> k) & 255) * (1 - alpha)) << k for k in (16, 8, 0))


stops = re.findall(r'Color\(hex: 0x(\w+)\), location:', gradient)
assert len(stops) == 4
for stop in stops:
    shown = over(int(stop, 16), strength, base)
    for role in ("text", "onAuroraSecondary"):
        check(role, pairs[role][1], f"{stop} at {strength}", shown)
# A thumbnail's and a proof's surround stays achromatic in both appearances.
for value in pairs["pictureBackground"]:
    r, g, b = ((value >> k) & 255 for k in (16, 8, 0))
    assert r == g == b, f"pictureBackground {value:06X} is not grey"
assert "static let faint = dim" in theme and "static let knob = selectionFrame" in theme
print(f"Aurora contrast: {len(checks)} pairs passed")

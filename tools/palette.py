"""Generates Shared/Colors.xcassets and checks contrast. Run: python3 tools/palette.py"""
import json, pathlib, sys

# name: (light, dark, light high-contrast, dark high-contrast)
COLORS = {
    "Paper":      ("F5F4F0", "0A1220", None, None),
    "Card":       ("FFFFFF", "141C2B", None, None),
    "Hairline":   ("DCD9D1", "2A3447", "8C8A84", "5D6A80"),
    "Ink":        ("17181C", "F2F5FA", "000000", "FFFFFF"),
    "Ink2":       ("5A5D64", "A7B2C5", "3F4248", "C9D1DE"),
    "Signal":     ("1E5AA8", "6CC4FF", "144582", "9AD6FF"),
    "Outline":    ("8C8A84", "5D6A80", "5A5D64", "8A97AD"),
    "MicroFill":  ("E9E7E1", "26314A", None, None),
    "MinorFill":  ("F1DFB4", "3A3F72", None, None),
    "LightFill":  ("E7B466", "8A4A2E", None, None),
    "ModerateFill": ("B65422", "E07A3C", None, None),
    "StrongFill": ("8E3419", "F4A340", None, None),
    "MajorFill":  ("561A10", "FFD866", None, None),
    "MicroText":  ("17181C", "F2F5FA", None, None),
    "MinorText":  ("17181C", "F2F5FA", None, None),
    "LightText":  ("17181C", "FFFFFF", None, None),
    "ModerateText": ("FFFFFF", "0A1220", None, None),
    "StrongText": ("FFFFFF", "0A1220", None, None),
    "MajorText":  ("FFFFFF", "0A1220", None, None),
    # USGS PAGER alert swatches, 3:1 on Paper and Card. Always shown with the level's word.
    "PagerGreen":  ("2E8540", "4CC870", None, None),
    "PagerYellow": ("B08200", "F5D33D", None, None),
    "PagerOrange": ("C45A00", "FF9440", None, None),
    "PagerRed":    ("C62828", "FF6B5C", None, None),
}

def lum(h):
    c = [int(h[i:i+2], 16) / 255 for i in (0, 2, 4)]
    c = [x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c]
    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]

def ratio(a, b):
    la, lb = sorted((lum(a), lum(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)

def comp(h):
    return {"color-space": "srgb", "components": {"red": f"0x{h[0:2]}", "green": f"0x{h[2:4]}", "blue": f"0x{h[4:6]}", "alpha": "1.000"}}

root = pathlib.Path(__file__).resolve().parent.parent / "Shared" / "Colors.xcassets"
root.mkdir(parents=True, exist_ok=True)
(root / "Contents.json").write_text(json.dumps({"info": {"author": "xcode", "version": 1}}, indent=2))
for name, (light, dark, lhc, dhc) in COLORS.items():
    entries = [{"idiom": "universal", "color": comp(light)},
               {"idiom": "universal", "appearances": [{"appearance": "luminosity", "value": "dark"}], "color": comp(dark)}]
    if lhc:
        entries.append({"idiom": "universal", "appearances": [{"appearance": "contrast", "value": "high"}], "color": comp(lhc)})
        entries.append({"idiom": "universal", "appearances": [{"appearance": "luminosity", "value": "dark"}, {"appearance": "contrast", "value": "high"}], "color": comp(dhc)})
    d = root / f"{name}.colorset"
    d.mkdir(exist_ok=True)
    (d / "Contents.json").write_text(json.dumps({"colors": entries, "info": {"author": "xcode", "version": 1}}, indent=2))

fail = False
def check(label, a, b, need):
    global fail
    r = ratio(a, b)
    ok = r >= need
    fail |= not ok
    print(f"{'ok ' if ok else 'BAD'} {r:5.2f} (need {need}) {label}")

for mode, i in (("light", 0), ("dark", 1)):
    bg, card = COLORS["Paper"][i], COLORS["Card"][i]
    for t in ("Ink", "Ink2", "Signal"):
        check(f"{mode} {t} on Paper", COLORS[t][i], bg, 4.5)
        check(f"{mode} {t} on Card", COLORS[t][i], card, 4.5)
    check(f"{mode} Outline on Paper", COLORS["Outline"][i], bg, 3.0)
    check(f"{mode} Outline on Card", COLORS["Outline"][i], card, 3.0)
    for band in ("Micro", "Minor", "Light", "Moderate", "Strong", "Major"):
        check(f"{mode} {band} text on fill", COLORS[band + "Text"][i], COLORS[band + "Fill"][i], 4.5)
    for level in ("Green", "Yellow", "Orange", "Red"):
        check(f"{mode} Pager{level} on Card", COLORS["Pager" + level][i], card, 3.0)
        check(f"{mode} Pager{level} on Paper", COLORS["Pager" + level][i], bg, 3.0)
    fills = [lum(COLORS[b + "Fill"][i]) for b in ("Micro", "Minor", "Light", "Moderate", "Strong", "Major")]
    mono = all(x > y for x, y in zip(fills, fills[1:])) if i == 0 else all(x < y for x, y in zip(fills, fills[1:]))
    print(("ok " if mono else "BAD"), mode, "band fill lightness strictly ordered")
    fail |= not mono
sys.exit(1 if fail else 0)

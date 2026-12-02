#!/usr/bin/env python3
"""Nuanced: validator for season-palettes.json, with the decision procedure and a simulation.

Usage:  python3 validate_season_palettes.py [path/to/season-palettes.json]

Independent of the generator: it has its own colour maths and reads only the JSON. It checks the
colours, the season definitions, the drape rounds and the makeup, then runs the decision procedure
from twelve-seasons-spec.md over synthetic people and choice patterns and reports the numbers.
Exit code 0 when every check passes, 1 otherwise. Standard library only.

What this does and does not show: it shows the data is internally sound and the logic keeps its
promises (every season reachable at every depth, choices outrank the photo, contradictions lower
confidence). It cannot show that real people see what the model assumes; nothing here is
validated against real faces.
"""
import itertools
import json
import math
import os
import random
import re
import sys
from collections import Counter, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
PATH = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "season-palettes.json")

# --------------------------------------------------------------------------------------------
# Colour maths (written separately from the generator so the two check each other)
# --------------------------------------------------------------------------------------------

M = ((0.4124564, 0.3575761, 0.1804375), (0.2126729, 0.7151522, 0.0721750), (0.0193339, 0.1191920, 0.9503041))
MI = ((3.2404548360, -1.5371388501, -0.4985315469), (-0.9692663899, 1.8760109288, 0.0415560823),
      (0.0556434196, -0.2040258543, 1.0572251625))
WHITE = tuple(sum(r) for r in M)
E, K = 216.0 / 24389.0, 24389.0 / 27.0


def hex_to_lab(h):
    v = [int(h[i:i + 2], 16) / 255.0 for i in (1, 3, 5)]
    lin = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in v]
    xyz = [sum(M[i][j] * lin[j] for j in range(3)) / WHITE[i] for i in range(3)]
    f = [t ** (1.0 / 3.0) if t > E else (K * t + 16) / 116 for t in xyz]
    return (116 * f[1] - 16, 500 * (f[0] - f[1]), 200 * (f[1] - f[2]))


def lab_to_srgb(lab):
    fy = (lab[0] + 16) / 116
    fx, fz = fy + lab[1] / 500, fy - lab[2] / 200

    def inv(t):
        return t ** 3 if t ** 3 > E else (116 * t - 16) / K

    xyz = (inv(fx) * WHITE[0], inv(fy) * WHITE[1], inv(fz) * WHITE[2])
    lin = [sum(MI[i][j] * xyz[j] for j in range(3)) for i in range(3)]
    return [(1.055 * (c ** (1 / 2.4)) - 0.055 if c > 0.0031308 else 12.92 * c) if c >= 0
            else -(1.055 * ((-c) ** (1 / 2.4)) - 0.055 if -c > 0.0031308 else 12.92 * -c) for c in lin]


def lab_to_hex(lab):
    return "#%02X%02X%02X" % tuple(int(round(min(max(c, 0), 1) * 255)) for c in lab_to_srgb(lab))


def lch(lab):
    return (lab[0], math.hypot(lab[1], lab[2]), math.degrees(math.atan2(lab[2], lab[1])) % 360)


def from_lch(l, c, h):
    return (l, c * math.cos(math.radians(h)), c * math.sin(math.radians(h)))


def hue_dist(a, b):
    d = abs(a % 360 - b % 360)
    return 360 - d if d > 180 else d


def signed_hue(a, b):
    """a - b in degrees, wrapped to -180...180."""
    return ((a - b + 180) % 360) - 180


def de00(x, y):
    l1, a1, b1 = x
    l2, a2, b2 = y
    c1, c2 = math.hypot(a1, b1), math.hypot(a2, b2)
    cb7 = ((c1 + c2) / 2) ** 7
    g = 0.5 * (1 - math.sqrt(cb7 / (cb7 + 6103515625.0)))
    a1p, a2p = (1 + g) * a1, (1 + g) * a2
    c1p, c2p = math.hypot(a1p, b1), math.hypot(a2p, b2)
    h1 = math.degrees(math.atan2(b1, a1p)) % 360 if (a1p or b1) else 0.0
    h2 = math.degrees(math.atan2(b2, a2p)) % 360 if (a2p or b2) else 0.0
    dl, dc = l2 - l1, c2p - c1p
    dh = 0.0
    if c1p * c2p:
        dh = h2 - h1
        dh = dh - 360 if dh > 180 else dh + 360 if dh < -180 else dh
    dH = 2 * math.sqrt(c1p * c2p) * math.sin(math.radians(dh / 2))
    lb, cb = (l1 + l2) / 2, (c1p + c2p) / 2
    if not c1p * c2p:
        hb = h1 + h2
    elif abs(h1 - h2) <= 180:
        hb = (h1 + h2) / 2
    else:
        hb = (h1 + h2 + 360) / 2 if h1 + h2 < 360 else (h1 + h2 - 360) / 2
    t = (1 - 0.17 * math.cos(math.radians(hb - 30)) + 0.24 * math.cos(math.radians(2 * hb))
         + 0.32 * math.cos(math.radians(3 * hb + 6)) - 0.20 * math.cos(math.radians(4 * hb - 63)))
    dth = 30 * math.exp(-(((hb - 275) / 25) ** 2))
    rc = 2 * math.sqrt(cb ** 7 / (cb ** 7 + 6103515625.0))
    sl = 1 + 0.015 * (lb - 50) ** 2 / math.sqrt(20 + (lb - 50) ** 2)
    sc, sh = 1 + 0.045 * cb, 1 + 0.015 * cb * t
    rt = -math.sin(math.radians(2 * dth)) * rc
    return math.sqrt(max((dl / sl) ** 2 + (dc / sc) ** 2 + (dH / sh) ** 2 + rt * (dc / sc) * (dH / sh), 0))


# --------------------------------------------------------------------------------------------
# Reporting
# --------------------------------------------------------------------------------------------

RESULTS = []


def check(name, ok, detail=""):
    RESULTS.append((name, bool(ok), detail))
    print("%s  %s%s" % ("PASS" if ok else "FAIL", name, ("  [" + detail + "]") if detail else ""))


def section(title):
    print("\n== " + title)


with open(PATH, encoding="utf-8") as fh:
    D = json.load(fh)

SEASONS = D["seasons"]
BY_ID = {s["id"]: s for s in SEASONS}
RING = D["ring"]
BANDS = ["fairLight", "medium", "deep", "veryDeep"]
EXPECTED = [("lightSpring", "Light Spring", "spring"), ("warmSpring", "Warm Spring", "spring"),
            ("brightSpring", "Bright Spring", "spring"), ("lightSummer", "Light Summer", "summer"),
            ("coolSummer", "Cool Summer", "summer"), ("softSummer", "Soft Summer", "summer"),
            ("softAutumn", "Soft Autumn", "autumn"), ("warmAutumn", "Warm Autumn", "autumn"),
            ("deepAutumn", "Deep Autumn", "autumn"), ("deepWinter", "Deep Winter", "winter"),
            ("coolWinter", "Cool Winter", "winter"), ("brightWinter", "Bright Winter", "winter")]
AXES = ["temperature", "value", "chroma"]


def lab_of(c):
    return (c["lab"]["l"], c["lab"]["a"], c["lab"]["b"])


def walk_colours(node, path=""):
    """Every colour object (a dict with name, hex and lab) anywhere in the data."""
    if isinstance(node, dict):
        if "hex" in node and "lab" in node and "name" in node:
            yield path, node
        for k, v in node.items():
            yield from walk_colours(v, path + "/" + k)
    elif isinstance(node, list):
        for i, v in enumerate(node):
            yield from walk_colours(v, path + "/%d" % i)


def typical_skin(l):
    pts = sorted((p["lightness"], p["hueDegrees"], p["saturation"]) for p in D["referenceSkinCurve"])
    if l <= pts[0][0]:
        hue, sat = pts[0][1], pts[0][2]
    elif l >= pts[-1][0]:
        hue, sat = pts[-1][1], pts[-1][2]
    else:
        for (l0, h0, s0), (l1, h1, s1) in zip(pts, pts[1:]):
            if l0 <= l < l1:
                f = (l - l0) / (l1 - l0)
                hue, sat = h0 + f * (h1 - h0), s0 + f * (s1 - s0)
    return from_lch(l, sat * (l + 16), hue)


def skin_variants(l):
    b = lch(typical_skin(l))
    return ([from_lch(*b)] + [from_lch(b[0], b[1], b[2] + dh) for dh in (-8, 8)]
            + [from_lch(b[0], b[1] * k, b[2]) for k in (0.8, 1.25)])


# --------------------------------------------------------------------------------------------
# A. Structure
# --------------------------------------------------------------------------------------------
section("A. Structure")
check("all twelve seasons present, once each, with the app's names",
      [(s["id"], s["name"], s["family"]) for s in SEASONS] == EXPECTED, "%d seasons" % len(SEASONS))
check("the two deepest seasons are named Deep Autumn and Deep Winter, with no other word for deep",
      all("Dark" not in s["name"] for s in SEASONS))
need = ["id", "name", "family", "dominant", "secondary", "tagline", "description", "colours", "metals", "makeup"]
check("every season has id, name, family, dominant, secondary, tagline, description, colours, metals, makeup",
      all(all(k in s and s[k] for k in need) for s in SEASONS))
check("colour groups are neutrals (5), core (8), accents (3), skip (3)",
      all([len(s["colours"][g]) for g in ("neutrals", "core", "accents", "skip")] == [5, 8, 3, 3] for s in SEASONS))
check("metals have best, alsoWorks and skip",
      all(all(s["metals"][g] for g in ("best", "alsoWorks", "skip")) for s in SEASONS))
check("makeup has lips, blush, eyes and liner for fairLight, medium, deep and veryDeep",
      all(all(s["makeup"][g][b] for g in ("lips", "blush", "eyes", "liner") for b in BANDS) for s in SEASONS))
check("ring lists all twelve and each season's neighbours are its ring neighbours",
      sorted(RING) == sorted(BY_ID) and all(
          set(BY_ID[sid]["neighbours"]) == {RING[(i - 1) % 12], RING[(i + 1) % 12]} for i, sid in enumerate(RING)))
check("sisters are mutual", all(BY_ID[s["sister"]]["sister"] == s["id"] for s in SEASONS))
check("exactly one axis sits at +/-1 (the dominant trait) for every season",
      all(sum(1 for a in AXES if abs(s["coordinates"][a]) == 1.0) == 1
          and abs(s["coordinates"][s["dominantAxis"]]) == 1.0 for s in SEASONS))
fam_sign = {"spring": (1, -1, 1), "summer": (-1, -1, -1), "autumn": (1, 1, -1), "winter": (-1, 1, 1)}
check("family signs hold (spring warm-light-bright, summer cool-light-soft, autumn warm-deep-soft, winter cool-deep-bright)",
      all(all(s["coordinates"][a] * sg > 0 for a, sg in zip(AXES, fam_sign[s["family"]])) for s in SEASONS))
taglines = [s["tagline"] for s in SEASONS]
check("taglines are one line, unique and end with a full stop",
      len(set(taglines)) == 12 and all("\n" not in t and t.endswith(".") and len(t) < 110 for t in taglines))

# --------------------------------------------------------------------------------------------
# B. Colour integrity
# --------------------------------------------------------------------------------------------
section("B. Colour integrity")
ALL = list(walk_colours(D))
bad_hex, bad_lab, bad_gamut, bad_lch, worst = [], [], [], [], 0.0
for path, c in ALL:
    if not re.fullmatch(r"#[0-9A-F]{6}", c["hex"]):
        bad_hex.append(path)
        continue
    true_lab = hex_to_lab(c["hex"])
    err = max(abs(a - b) for a, b in zip(true_lab, lab_of(c)))
    worst = max(worst, err)
    if err > 0.0051:
        bad_lab.append(path)
    rgb = lab_to_srgb(lab_of(c))
    if not all(-0.002 <= v <= 1.002 for v in rgb) or lab_to_hex(lab_of(c)) != c["hex"]:
        bad_gamut.append(path)
    if "lch" in c:
        l_, c_, h_ = lch(true_lab)
        if abs(l_ - c["lch"]["l"]) > 0.06 or abs(c_ - c["lch"]["c"]) > 0.06 or (c_ > 0.5 and hue_dist(h_, c["lch"]["h"]) > 0.06 + 3 / max(c_, 1)):
            bad_lch.append(path)
check("every colour has a #RRGGBB hex", not bad_hex, "%d colours" % len(ALL))
check("every colour's Lab is its hex's Lab (D65), to rounding", not bad_lab, "largest error %.4f" % worst)
check("every colour is inside the sRGB gamut and its Lab converts back to the same hex", not bad_gamut,
      "%d outside" % len(bad_gamut))
check("every colour's LCh agrees with its Lab", not bad_lch, "%d disagree" % len(bad_lch))
banned = D["wording"]["bannedInColourNames"]
name_problems = [c["name"] for _, c in ALL if "reference only" not in c["name"]
                 and (not re.fullmatch(r"[a-z][a-z\- ]*[a-z]", c["name"]) or any(re.search(r"\b%s\b" % w, c["name"]) for w in banned))]
check("every colour name is plain lower-case words with no banned word (dark, dull, muddy, nude, coffee and chocolate names, ...)",
      not name_problems, ", ".join(sorted(set(name_problems))[:6]))

# --------------------------------------------------------------------------------------------
# C. Each season's defining properties
# --------------------------------------------------------------------------------------------
section("C. Defining temperature, value and chroma")
SLOTS = {s["id"]: s for s in D["slots"]}
PM = D["paletteModel"]
CHROMATIC = ["red", "pink", "green", "teal", "blue", "purple"]


def warmth(slot, hue):
    """Position of a hue between its slot's neutral point (0) and its warm (+1) or cool (-1) pole."""
    h = SLOTS[slot]["hue"]
    to_warm, to_cool = signed_hue(h["warm"], h["neutral"]), signed_hue(h["cool"], h["neutral"])
    d = signed_hue(hue, h["neutral"])
    return d / to_warm if d * to_warm > 0 else -(d / to_cool) if d * to_cool > 0 else 0.0


STATS = {}
bad_w, bad_l, bad_c = [], [], []
for s in SEASONS:
    core = {c["slot"]: lch(lab_of(c)) for c in s["colours"]["core"]}
    ws = {slot: warmth(slot, v[2]) for slot, v in core.items()}
    mean_l = sum(v[0] for v in core.values()) / 8
    mean_c = sum(core[k][1] for k in CHROMATIC) / 6
    mean_w = sum(ws.values()) / 8
    STATS[s["id"]] = dict(meanL=mean_l, meanC=mean_c, meanW=mean_w, minL=min(v[0] for v in core.values()),
                          maxL=max(v[0] for v in core.values()))
    d = s["defining"]
    lo, hi = d["warmthRange"]
    for slot, w in ws.items():
        tol = 0.30 if slot == "yellow" else 0.10        # the yellow slot spans only 10 degrees per unit
        if not (lo - tol <= w <= hi + tol):
            bad_w.append("%s %s %.2f" % (s["id"], slot, w))
    if not (lo <= mean_w <= hi):
        bad_w.append("%s mean %.2f" % (s["id"], mean_w))
    if not (d["meanLightnessRange"][0] <= mean_l <= d["meanLightnessRange"][1]):
        bad_l.append("%s %.1f" % (s["id"], mean_l))
    if not (d["meanChromaRange"][0] <= mean_c <= d["meanChromaRange"][1]):
        bad_c.append("%s %.1f" % (s["id"], mean_c))
check("core colours sit in their season's temperature range (every slot, and on average)", not bad_w, "; ".join(bad_w[:4]))
check("core colours' mean L* sits in their season's value range", not bad_l, "; ".join(bad_l))
check("core colours' mean C* sits in their season's chroma range", not bad_c, "; ".join(bad_c))


def stat(sid, key):
    return STATS[sid][key]


dom = lambda trait: [s["id"] for s in SEASONS if s["dominant"] == trait]
others = lambda ids: [s["id"] for s in SEASONS if s["id"] not in ids]
light, deep, soft, bright, warm_, cool_ = (dom(t) for t in ("Light", "Deep", "Soft", "Bright", "Warm", "Cool"))
check("the Light seasons have the highest mean L* (and at least 68)",
      min(stat(x, "meanL") for x in light) >= 68 and min(stat(x, "meanL") for x in light) > max(stat(x, "meanL") for x in others(light)),
      "Light %.1f-%.1f, highest other %.1f" % (min(stat(x, "meanL") for x in light), max(stat(x, "meanL") for x in light),
                                             max(stat(x, "meanL") for x in others(light))))
check("the Deep seasons have the lowest mean L* (and at most 44)",
      max(stat(x, "meanL") for x in deep) <= 44 and max(stat(x, "meanL") for x in deep) < min(stat(x, "meanL") for x in others(deep)),
      "Deep %.1f-%.1f, lowest other %.1f" % (min(stat(x, "meanL") for x in deep), max(stat(x, "meanL") for x in deep),
                                           min(stat(x, "meanL") for x in others(deep))))
check("the Soft seasons have the lowest mean C*",
      max(stat(x, "meanC") for x in soft) < min(stat(x, "meanC") for x in others(soft)),
      "Soft %.1f-%.1f, lowest other %.1f" % (min(stat(x, "meanC") for x in soft), max(stat(x, "meanC") for x in soft),
                                           min(stat(x, "meanC") for x in others(soft))))
check("the Bright seasons have the highest mean C*",
      min(stat(x, "meanC") for x in bright) > max(stat(x, "meanC") for x in others(bright)),
      "Bright %.1f-%.1f, highest other %.1f" % (min(stat(x, "meanC") for x in bright), max(stat(x, "meanC") for x in bright),
                                              max(stat(x, "meanC") for x in others(bright))))
check("the Warm and Cool seasons sit at the temperature poles (warmth of at least 0.86 either way), the other eight lean (0.25-0.75)",
      all(abs(stat(x, "meanW")) >= 0.86 for x in warm_ + cool_)
      and all(0.25 <= abs(stat(x, "meanW")) <= 0.75 for x in others(warm_ + cool_))
      and all(stat(s["id"], "meanW") * s["coordinates"]["temperature"] > 0 for s in SEASONS),
      "poles %.2f-%.2f, leaning %.2f-%.2f" % (min(abs(stat(x, "meanW")) for x in warm_ + cool_), max(abs(stat(x, "meanW")) for x in warm_ + cool_),
                                              min(abs(stat(x, "meanW")) for x in others(warm_ + cool_)),
                                              max(abs(stat(x, "meanW")) for x in others(warm_ + cool_))))
neutral = lambda sid, role: next(lch(lab_of(c)) for c in BY_ID[sid]["colours"]["neutrals"] if c["id"] == "neutral." + role)
check("Light seasons have no very deep neutral (deepest L* >= 38); Winters have white (>= 96) and black (<= 10)",
      all(neutral(x, "deep")[0] >= 38 for x in light)
      and all(neutral(s["id"], "light")[0] >= 96 and neutral(s["id"], "deep")[0] <= 10 for s in SEASONS if s["family"] == "winter"))
nudge = D["personalisation"]["paletteDepthNudge"]
check("after the depth nudge at either extreme, every Light palette is still lighter than every Deep palette",
      min(stat(x, "meanL") for x in light) + nudge["min"] > max(stat(x, "meanL") for x in deep) + nudge["max"] + 15,
      "gap %.1f L*" % (min(stat(x, "meanL") for x in light) + nudge["min"] - max(stat(x, "meanL") for x in deep) - nudge["max"]))
print("     season          mean L*  mean C*  warmth")
for s in SEASONS:
    print("     %-14s  %6.1f   %6.1f   %+.2f" % (s["name"], stat(s["id"], "meanL"), stat(s["id"], "meanC"), stat(s["id"], "meanW")))

# --------------------------------------------------------------------------------------------
# D. Neighbouring seasons are measurably different
# --------------------------------------------------------------------------------------------
section("D. Neighbouring seasons differ")


def slot_distances(a, b):
    ca = {c["slot"]: lab_of(c) for c in BY_ID[a]["colours"]["core"]}
    cb = {c["slot"]: lab_of(c) for c in BY_ID[b]["colours"]["core"]}
    return [de00(ca[k], cb[k]) for k in ca]


pairs_near = set()
for i, sid in enumerate(RING):
    pairs_near.add(tuple(sorted((sid, RING[(i + 1) % 12]))))
for s in SEASONS:
    pairs_near.add(tuple(sorted((s["id"], s["sister"]))))
MIN_NEAR_MEAN, MIN_NEAR_SLOTS, NEAR_SLOT_DE = 7.0, 5, 6.0
bad_near, rows = [], []
for a, b in sorted(pairs_near):
    ds = slot_distances(a, b)
    mean = sum(ds) / len(ds)
    big = sum(1 for d in ds if d >= NEAR_SLOT_DE)
    dL, dC, dW = (abs(stat(a, k) - stat(b, k)) for k in ("meanL", "meanC", "meanW"))
    defining = dL >= 5 or dC >= 6 or dW >= 0.4
    rows.append((mean, a, b, big, dL, dC, dW))
    if mean < MIN_NEAR_MEAN or big < MIN_NEAR_SLOTS or not defining:
        bad_near.append("%s/%s mean %.1f, %d slots" % (a, b, mean, big))
check("every ring neighbour and sister pair: mean same-slot CIEDE2000 >= %.0f, at least %d of 8 slots >= %.0f, and a defining gap "
      "(mean L* >= 5, mean C* >= 6 or warmth >= 0.4)" % (MIN_NEAR_MEAN, MIN_NEAR_SLOTS, NEAR_SLOT_DE), not bad_near,
      "; ".join(bad_near[:3]) or "closest pair %.1f (%s / %s)" % min(rows)[:3])
all_means = [(sum(slot_distances(a, b)) / 8, a, b) for a, b in itertools.combinations(BY_ID, 2)]
check("all 66 season pairs: mean same-slot CIEDE2000 >= 7", min(all_means)[0] >= 7.0,
      "smallest %.1f (%s / %s)" % min(all_means))
for mean, a, b, big, dL, dC, dW in sorted(rows):
    print("     %-13s %-13s mean dE00 %5.1f  slots>=6: %d  dL %4.1f  dC %4.1f  dWarmth %.2f" % (a, b, mean, big, dL, dC, dW))

# --------------------------------------------------------------------------------------------
# E. Skip colours
# --------------------------------------------------------------------------------------------
section("E. Skip colours")
WARM_HUES = (25.0, 115.0)                         # orange through yellow


def cool_hue(h):
    return h >= 200 or h <= 12                    # blue, violet, magenta, blue-based pink and red


bad_skip_pair, bad_skip_sem, min_skip_wardrobe = [], [], 999.0
for s in SEASONS:
    core = [lch(lab_of(c)) for c in s["colours"]["core"]]
    wardrobe = [lab_of(c) for g in ("neutrals", "core", "accents") for c in s["colours"][g]]
    t = s["coordinates"]["temperature"]
    for c in s["colours"]["skip"]:
        l_, c_, h_ = lch(lab_of(c))
        for k in core:
            hue_ok = hue_dist(h_, k[2]) >= 25 and min(c_, k[1]) >= 8
            if not (hue_ok or abs(c_ - k[1]) >= 15):
                bad_skip_pair.append("%s %s" % (s["id"], c["name"]))
        opposite = (cool_hue(h_) if t > 0 else WARM_HUES[0] <= h_ <= WARM_HUES[1]) and c_ >= 8
        far_value = abs(l_ - stat(s["id"], "meanL")) >= 25
        far_chroma = abs(c_ - stat(s["id"], "meanC")) >= 20
        if "temperature" in c["flips"] and not opposite:
            bad_skip_sem.append("%s %s is not on the opposite temperature side" % (s["id"], c["name"]))
        if not (opposite or far_value or far_chroma):
            bad_skip_sem.append("%s %s differs in nothing" % (s["id"], c["name"]))
        min_skip_wardrobe = min(min_skip_wardrobe, min(de00(lab_of(c), w) for w in wardrobe))
check("every skip colour is >= 25 degrees of hue or >= 15 C* from every core colour of its season", not bad_skip_pair,
      "; ".join(bad_skip_pair[:3]))
check("every skip colour is on the opposite temperature side, or >= 25 L* or >= 20 C* from the season's core mean",
      not bad_skip_sem, "; ".join(bad_skip_sem[:3]))
check("every skip colour is >= 10 CIEDE2000 from every neutral, core and accent colour of its season",
      min_skip_wardrobe >= 10, "smallest %.1f" % min_skip_wardrobe)
ward_min = min(de00(lab_of(a), lab_of(b)) for s in SEASONS
               for a, b in itertools.combinations([c for g in ("neutrals", "core", "accents") for c in s["colours"][g]], 2))
check("within a season, no two neutrals, core colours or accents are closer than 5 CIEDE2000", ward_min >= 5,
      "smallest %.1f" % ward_min)

# --------------------------------------------------------------------------------------------
# F. Drape rounds
# --------------------------------------------------------------------------------------------
section("F. Drape rounds")
DR = D["drapes"]
RECIPE = DR["recipe"]
ROUND = {r["id"]: r for r in DR["rounds"]}
MIN_OPT = RECIPE["minOptionDeltaE"]
MIN_CH, MIN_CSTEP = RECIPE["chromaRoundMinDeltaE"], RECIPE["chromaRoundMinChromaStep"]
CLEAR = RECIPE["skinClearance"]


def leaf_lists(node):
    if isinstance(node, list):
        yield node
    else:
        for v in node.values():
            yield from leaf_lists(v)


def shown_groups(rid, band):
    """Every set of options that can be on screen together in this round, for a depth band."""
    r = ROUND[rid]
    for leaf in leaf_lists(r["optionsByBand"][band]):
        by_id = {c["id"]: c for c in leaf}
        for bname, branch in r["branches"].items():
            yield bname, [by_id[o["option"]] for o in branch]


min_seen = defaultdict(lambda: 999.0)
viol = defaultdict(list)
skin_min = 999.0
skin_var_min = 999.0
for band in BANDS:
    skin_l = D["depthBands"][band]["anchorSkinL"]
    skin = typical_skin(skin_l)
    variants = skin_variants(skin_l)
    for rid in ("metals", "temp.poles", "temp.strength", "temp.tiebreak", "value.triad", "value.refine", "chroma.triad",
                "chroma.refine", "olive"):
        for bname, group in shown_groups(rid, band):
            labs = [lab_of(c) for c in group]
            lchs = [lch(x) for x in labs]
            dmin = min(de00(a, b) for a, b in itertools.combinations(labs, 2))
            min_seen[rid] = min(min_seen[rid], dmin)
            ls, cs, hs = [x[0] for x in lchs], [x[1] for x in lchs], [x[2] for x in lchs]
            hue_spread = max(hue_dist(a, b) for a, b in itertools.combinations(hs, 2))
            names = [c["name"] for c in group]
            if len(set(names)) != len(names):
                viol["names"].append("%s %s %s" % (rid, band, names))
            if rid == "metals":
                pass
            elif rid.startswith("temp"):
                if max(ls) - min(ls) > 1.5 or max(cs) - min(cs) > 3.0 or hue_spread < 20:
                    viol["one-variable"].append("%s %s %s" % (rid, band, bname))
            elif rid.startswith("value"):
                if hue_spread > 6 or min(abs(a - b) for a, b in itertools.combinations(ls, 2)) < 12:
                    viol["one-variable"].append("%s %s %s" % (rid, band, bname))
                order = [o["option"].split(".")[-1] for o in ROUND[rid]["branches"][bname]]
                rank = {"lighter": 5, "bitLighter": 4, "middle": 3, "bitDeeper": 2, "deeper": 1}
                if any((rank[a] > rank[b]) != (la > lb) for (a, la), (b, lb) in itertools.combinations(zip(order, ls), 2)):
                    viol["order"].append("%s %s %s" % (rid, band, bname))
            elif rid.startswith("chroma"):
                step = min(abs(a - b) for a, b in itertools.combinations(cs, 2))
                min_seen[rid + " C* step"] = min(min_seen[rid + " C* step"], step)
                if max(ls) - min(ls) > 1.5 or hue_spread > 6:
                    viol["one-variable"].append("%s %s %s" % (rid, band, bname))
            for x in labs:
                skin_min = min(skin_min, de00(x, skin))
                skin_var_min = min(skin_var_min, min(de00(x, v) for v in variants))
    # Opener suits: three per side and chroma level, clear of the skin and of each other.
    for side, levels in ROUND["opener"]["suitsByBand"][band].items():
        for level, row in levels.items():
            labs = [lab_of(c) for c in row]
            min_seen["opener suits"] = min(min_seen["opener suits"], min(de00(a, b) for a, b in itertools.combinations(labs, 2)))
            for x in labs:
                skin_min = min(skin_min, de00(x, skin))
                skin_var_min = min(skin_var_min, min(de00(x, v) for v in variants))
    # The clash (or the two extremes) against the suits it is shown with, by the opener's rules.
    for rule in ROUND["opener"]["clashRules"]:
        clashes = [lab_of(ROUND["opener"]["clashes"][k]) for k in rule["clashes"]]
        for level, row in ROUND["opener"]["suitsByBand"][band][rule["suits"]].items():
            for x in (lab_of(c) for c in row):
                min_seen["clash to suit"] = min(min_seen["clash to suit"], min(de00(k, x) for k in clashes))
        if len(clashes) == 2:
            min_seen["clash to clash"] = min(min_seen["clash to clash"], de00(*clashes))
    for key, clash in ROUND["opener"]["clashes"].items():
        skin_min = min(skin_min, de00(lab_of(clash), skin))

for rid in ("temp.poles", "temp.strength", "temp.tiebreak", "value.triad", "value.refine", "olive", "metals", "opener suits"):
    check("%s: options shown together are >= %.0f CIEDE2000 apart" % (rid, MIN_OPT), min_seen[rid] >= MIN_OPT,
          "smallest %.1f" % min_seen[rid])
for rid in ("chroma.triad", "chroma.refine"):
    check("%s: options are >= %.0f CIEDE2000 and >= %.0f C* apart" % (rid, MIN_CH, MIN_CSTEP),
          min_seen[rid] >= MIN_CH and min_seen[rid + " C* step"] >= MIN_CSTEP,
          "smallest %.1f dE00, %.1f C*" % (min_seen[rid], min_seen[rid + " C* step"]))
check("the opener's clash is >= 15 CIEDE2000 from every suit it is shown with, and the two extremes >= 30 from each other",
      min_seen["clash to suit"] >= 15 and min_seen["clash to clash"] >= 30,
      "smallest %.1f; extremes %.1f" % (min_seen["clash to suit"], min_seen["clash to clash"]))
check("each comparison changes one property only (temperature: hue; value: L*; chroma: C*)", not viol["one-variable"],
      "; ".join(viol["one-variable"][:3]))
check("value options are ordered lighter to deeper", not viol["order"], "; ".join(viol["order"][:3]))
check("drape names are unique within every set shown together", not viol["names"], "; ".join(viol["names"][:2]))
check("every drape is >= %.0f CIEDE2000 from typical skin at its depth band" % CLEAR, skin_min >= CLEAR,
      "smallest %.1f; against cooler, warmer, softer and richer skin %.1f" % (skin_min, skin_var_min))
check("every drape is >= 9 CIEDE2000 from cooler, warmer, softer and more saturated skin at its depth band", skin_var_min >= 9,
      "smallest %.1f" % skin_var_min)

# The personal value ladder at every depth, from the recipe.
pm = RECIPE["personalMid"]
ladder_bad = []
for skin_l in range(18, 93):
    m = pm["mid"] + pm["follow"] * (skin_l - pm["mid"])

    def g(l):
        lo_, hi_ = RECIPE["lightness"]
        if abs(l - skin_l) < RECIPE["guard"]:
            up = l >= skin_l
            if up and skin_l + RECIPE["guard"] > hi_:
                up = False
            elif not up and skin_l - RECIPE["guard"] < lo_:
                up = True
            l = skin_l + RECIPE["guard"] if up else skin_l - RECIPE["guard"]
        return min(max(l, lo_), hi_)
    hi, mid, lo = g(m + RECIPE["valueStep"]), g(m), g(m - RECIPE["valueStep"])
    if not (hi - mid >= 12 and mid - lo >= 12 and min(abs(x - skin_l) for x in (hi, mid, lo)) >= RECIPE["guard"] - 1e-9):
        ladder_bad.append(skin_l)
check("the lighter / middle / deeper ladder keeps >= 12 L* between steps and >= %.0f L* from the skin at every skin L* 18-92"
      % RECIPE["guard"], not ladder_bad, "fails at %s" % ladder_bad[:5] if ladder_bad else "75 depths")

fo_min, fo_bad = 999.0, []
for key, pairs in DR["faceOffs"].items():
    a, b = key.split("|")
    if len(pairs) != 3:
        fo_bad.append(key)
    for p in pairs:
        x, y = (lab_of(o) for o in p["options"])
        d = de00(x, y)
        fo_min = min(fo_min, d)
        if [o["season"] for o in p["options"]] != [a, b] or not all(20 <= lab_of(o)[0] <= 92 for o in p["options"]) \
                or abs(d - p["deltaE"]) > 0.06 or p["options"][0]["name"] == p["options"][1]["name"]:
            fo_bad.append(key)
check("face-offs: all 66 season pairs have three matched pairs, each >= %.0f CIEDE2000 apart" % D["decision"]["faceOff"]["minDeltaE"],
      len(DR["faceOffs"]) == 66 and not fo_bad and fo_min >= D["decision"]["faceOff"]["minDeltaE"], "smallest %.1f" % fo_min)

opt_missing = []
for rid in ("metals", "temp.poles", "temp.strength", "temp.tiebreak", "value.triad", "value.refine", "chroma.triad",
            "chroma.refine", "olive"):
    r = ROUND[rid]
    for band in BANDS:
        for leaf in leaf_lists(r["optionsByBand"][band]):
            ids = {c["id"] for c in leaf}
            for branch in r["branches"].values():
                opt_missing += [o["option"] for o in branch if o["option"] not in ids]
    for branch in r["branches"].values():
        for o in branch:
            for v in o["votes"]:
                if v["axis"] not in ("temperature", "value", "chroma") or not -1 <= v["value"] <= 1 or v["weight"] <= 0:
                    opt_missing.append("bad vote in " + rid)
check("every option a round's branches name exists for every depth band, and every vote is an axis, a value in -1...1 and a positive weight",
      not opt_missing, ", ".join(opt_missing[:4]))

# --------------------------------------------------------------------------------------------
# G. Makeup by depth band
# --------------------------------------------------------------------------------------------
section("G. Makeup by depth band")
MM = D["makeupModel"]
mk_bad_visible, mk_bad_deep, mk_bad_chalky, mk_bad_eyes, mk_bad_mono, mk_min = [], [], [], [], [], defaultdict(lambda: 999.0)
for s in SEASONS:
    for bi, band in enumerate(BANDS):
        skin_l = D["depthBands"][band]["anchorSkinL"]
        variants = skin_variants(skin_l)
        for group in ("lips", "blush", "eyes", "liner"):
            for c in s["makeup"][group][band]:
                role = group + "." + c["role"]
                l_, c_, h_ = lch(lab_of(c))
                d = min(de00(lab_of(c), v) for v in variants)
                mk_min[(group, band)] = min(mk_min[(group, band)], d)
                need = MM["roles"].get(role, {}).get("minDeltaE", [14, 14, 12, 10] if role == "liner.everyday" else [14] * 4)[bi]
                if d < need - 0.05:
                    mk_bad_visible.append("%s %s %s %.1f<%s" % (s["id"], band, role, d, need))
                if band in ("deep", "veryDeep") and group in ("lips", "blush"):
                    if role == "lips.natural":
                        # A natural lip is meant to sit close to her own: never much paler than her skin, never unpigmented.
                        if not (l_ <= skin_l + 8 and c_ >= 22):
                            mk_bad_deep.append("%s %s %s L%.0f C%.0f" % (s["id"], band, role, l_, c_))
                    elif not (l_ <= skin_l + 2 or c_ >= 40):
                        mk_bad_deep.append("%s %s %s L%.0f C%.0f" % (s["id"], band, role, l_, c_))
                    if l_ > skin_l + 12 and c_ < 30:
                        mk_bad_chalky.append("%s %s %s" % (s["id"], band, role))
                if band in ("deep", "veryDeep") and role == "eyes.lid" and not (l_ <= 70 and c_ >= 12):
                    mk_bad_eyes.append("%s %s lid L%.0f C%.0f" % (s["id"], band, l_, c_))
                if band in ("deep", "veryDeep") and role in ("liner.everyday", "eyes.definer") and not (l_ <= skin_l - 10 or l_ <= 16):
                    mk_bad_eyes.append("%s %s %s L%.0f" % (s["id"], band, role, l_))
    for group, role in (("lips", "everyday"), ("lips", "natural"), ("lips", "deep"), ("blush", "everyday"), ("blush", "bolder")):
        seq = [lch(lab_of(next(c for c in s["makeup"][group][b] if c["role"] == role))) for b in BANDS]
        if any(seq[i][0] < seq[i + 1][0] - 0.6 for i in range(3)):
            mk_bad_mono.append("%s %s.%s lightness" % (s["id"], group, role))
        sat = [x[1] / (x[0] + 16) for x in seq]             # pigment strength for its lightness
        if group == "blush" and any(sat[i] > sat[i + 1] + 0.01 for i in range(3)):
            mk_bad_mono.append("%s %s.%s pigment" % (s["id"], group, role))
        if max(hue_dist(a[2], b[2]) for a, b in itertools.combinations(seq, 2)) > 25:
            mk_bad_mono.append("%s %s.%s hue drifts" % (s["id"], group, role))
check("every makeup colour is clear of the skin at its depth band (typical skin and four variants), by its role's minimum",
      not mk_bad_visible, "; ".join(mk_bad_visible[:3]) or "lips >= %.1f, blush >= %.1f on deep; lips >= %.1f, blush >= %.1f on very deep"
      % (mk_min[("lips", "deep")], mk_min[("blush", "deep")], mk_min[("lips", "veryDeep")], mk_min[("blush", "veryDeep")]))
check("deep and very-deep lips and blush are deep enough or saturated enough to show (L* <= skin + 2, or C* >= 40; "
      "the natural lip: L* <= skin + 8 and C* >= 22)",
      not mk_bad_deep, "; ".join(mk_bad_deep[:3]))
check("no deep or very-deep lip or blush is a pale, low-chroma (chalky) colour", not mk_bad_chalky, "; ".join(mk_bad_chalky[:3]))
check("deep and very-deep eye colours: no pale frost on the lid; definer and liner deeper than the skin", not mk_bad_eyes,
      "; ".join(mk_bad_eyes[:3]))
check("across bands, lips and blush get deeper and blush more pigmented, and the hue stays the season's", not mk_bad_mono,
      "; ".join(mk_bad_mono[:3]))


def mk(sid, group, role, band):
    return lch(lab_of(next(c for c in BY_ID[sid]["makeup"][group][band] if c["role"] == role)))


season_bad = []
for band in BANDS:
    for li, de in (("lightSummer", "deepWinter"), ("lightSpring", "deepAutumn")):
        if mk(li, "lips", "everyday", band)[0] - mk(de, "lips", "everyday", band)[0] < 6:
            season_bad.append("%s vs %s lips %s" % (li, de, band))
    for so, br in (("softSummer", "brightWinter"), ("softAutumn", "brightSpring")):
        if mk(br, "blush", "everyday", band)[1] - mk(so, "blush", "everyday", band)[1] < 6:
            season_bad.append("%s vs %s blush %s" % (so, br, band))
    if signed_hue(mk("warmAutumn", "lips", "everyday", band)[2], mk("coolSummer", "lips", "everyday", band)[2]) < 20:
        season_bad.append("warm vs cool lips %s" % band)
check("at every depth band the season still shows: Light lips lighter than Deep, Bright blush clearer than Soft, Warm lips warmer than Cool",
      not season_bad, "; ".join(season_bad[:3]))
ls_vd = mk("lightSummer", "lips", "everyday", "veryDeep")
dw_vd = mk("deepWinter", "lips", "everyday", "veryDeep")
print("     Light Summer on very deep skin: everyday lip L* %.0f C* %.0f h %.0f; Deep Winter on the same skin: L* %.0f C* %.0f h %.0f"
      % (ls_vd + dw_vd))

# --------------------------------------------------------------------------------------------
# H. Names
# --------------------------------------------------------------------------------------------
section("H. Names")
dupes = []
for s in SEASONS:
    seen = {}
    cols = [c for g in ("neutrals", "core", "accents", "skip") for c in s["colours"][g]]
    cols += [c for g in ("best", "alsoWorks", "skip") for c in s["metals"][g]]
    cols += [c for g in s["makeup"].values() for b in g.values() for c in b]
    for c in cols:
        if seen.setdefault(c["name"], c["hex"]) != c["hex"]:
            dupes.append("%s: %s" % (s["id"], c["name"]))
    ward = [c["name"] for g in ("neutrals", "core", "accents", "skip") for c in s["colours"][g]]
    if len(set(ward)) != len(ward):
        dupes.append("%s wardrobe" % s["id"])
check("no duplicate names within a season: a name never refers to two different colours (wardrobe, metals and all makeup bands)",
      not dupes, "; ".join(dupes[:4]))

# --------------------------------------------------------------------------------------------
# I. Metals
# --------------------------------------------------------------------------------------------
section("I. Metals")
metal_bad = []
for s in SEASONS:
    t = s["coordinates"]["temperature"]
    best = s["metals"]["best"][0]
    if best["side"] != ("warm" if t > 0 else "cool"):
        metal_bad.append("%s best %s" % (s["id"], best["name"]))
    if abs(t) == 1.0 and not all(m["side"] == ("cool" if t > 0 else "warm") for m in s["metals"]["skip"]):
        metal_bad.append("%s skip" % s["id"])
    c = s["coordinates"]["chroma"]
    if (c >= 0.3 and best["finish"] != "polished") or (c <= -0.4 and best["finish"] == "polished" and s["id"] != "lightSummer"):
        metal_bad.append("%s finish %s" % (s["id"], best["finish"]))
    ids = [m["id"] for g in ("best", "alsoWorks", "skip") for m in s["metals"][g]]
    if len(ids) != len(set(ids)):
        metal_bad.append("%s repeats a metal" % s["id"])
check("best metal follows temperature (gold family when warm, silver family when cool); the four true seasons skip the other side; "
      "finish follows chroma", not metal_bad, "; ".join(metal_bad[:3]))

# --------------------------------------------------------------------------------------------
# J. The decision procedure (twelve-seasons-spec.md, section 4)
# --------------------------------------------------------------------------------------------
DEC = D["decision"]
COORD = {s["id"]: s["coordinates"] for s in SEASONS}
AXW = {s["id"]: {a: (DEC["axisWeights"]["dominant"] if a == s["dominantAxis"] else
                     DEC["axisWeights"]["secondary"] if a == s["secondaryAxis"] else DEC["axisWeights"]["third"])
                 for a in AXES} for s in SEASONS}
ORDER = {sid: i for i, sid in enumerate(BY_ID)}
CANT = "cantTell"


def prior_of(profile):
    """The photo prior: temperature and chroma only. Value is never read from the photo; skin depth
    and contrast are not inputs to the season at all."""
    p = {"temperature": None, "value": None, "chroma": None}
    P = DEC["prior"]
    if not profile.get("isStated", False):
        return p
    t = P["temperatureByFamily"][profile["family"]]
    if t is not None and profile.get("oliveLean") == "slight":
        t *= P["slightOliveFactor"]
    p["temperature"] = t
    p["chroma"] = max(-P["chromaLimit"], min(P["chromaLimit"], P["chromaScale"] * profile.get("chromaScore", 0.0)))
    return p                # profile["contrastRatio"] and profile["skinL"] are deliberately never read


def branch_of(rid, choices):
    if rid == "temp.strength":
        return {"temp.poles.warm": "afterWarm", "temp.poles.cool": "afterCool"}.get(choices.get("temp.poles"), "afterCantTell")
    if rid == "value.refine":
        return {"value.triad.lighter": "afterLighter", "value.triad.deeper": "afterDeeper"}.get(choices.get("value.triad"), "afterMiddle")
    if rid == "chroma.refine":
        return {"chroma.triad.soft": "afterSoft", "chroma.triad.bright": "afterBright"}.get(choices.get("chroma.triad"), "afterMiddle")
    return "default"


def options_of(rid, choices):
    return ROUND[rid]["branches"][branch_of(rid, choices)]


def votes_of(choices):
    out = []
    for rid, picked in choices.items():
        if rid.startswith("faceoff") or rid in ("opener", "olive"):
            continue
        r = ROUND[rid]
        if picked == CANT:
            ct = r.get("cantTellByBranch", {}).get(branch_of(rid, choices)) if "cantTellByBranch" in r else r["cantTell"]
            out += ct or []
        else:
            out += next(o["votes"] for o in options_of(rid, choices) if o["option"] == picked)
    return out


def second_look_needed(choices):
    poles, strength, metal = choices.get("temp.poles"), choices.get("temp.strength"), choices.get("metals")
    if poles is None:
        return False
    psign = {"temp.poles.warm": 1, "temp.poles.cool": -1}.get(poles, 0)
    if psign == 0:
        return True
    if strength and strength != CANT:
        sval = next(o["votes"][0]["value"] for o in options_of("temp.strength", choices) if o["option"] == strength)
        if sval * psign < 0:
            return True
    msign = {"metal.yellowGold": 1, "metal.silver": -1}.get(metal, 0)
    return msign * psign < 0


def state_of(prior, choices):
    """Axis estimates e, evidence k, and whether the photo prior is retired."""
    votes = votes_of(choices)
    e, k, w = {}, {}, {}
    for a in AXES:
        vs = [v for v in votes if v["axis"] == a]
        w[a] = sum(v["weight"] for v in vs)
        if w[a] > 0:
            e[a] = sum(v["value"] * v["weight"] for v in vs) / w[a]
            k[a] = min(1.0, w[a] / DEC["fullEvidenceWeight"])
    R = DEC["prior"]["retire"]
    contradicted = sum(1 for a in AXES if prior[a] is not None and w[a] >= R["minAxisEvidence"] and abs(e[a] - prior[a]) >= R["axisGap"])
    retired = str(choices.get("opener", "")).startswith("opener.clash") or contradicted >= R["axesNeeded"]
    for a in AXES:
        if w[a] == 0:
            if prior[a] is not None and not retired:
                e[a], k[a] = prior[a], DEC["prior"]["fillWeight"]
            else:
                e[a], k[a] = 0.0, 0.0
    return e, k, w, retired


def rank(prior, choices):
    e, k, w, retired = state_of(prior, choices)
    d = {sid: sum(AXW[sid][a] * k[a] * (e[a] - COORD[sid][a]) ** 2 for a in AXES) for sid in COORD}
    dp = {sid: 0.0 if retired else sum(AXW[sid][a] * (prior[a] - COORD[sid][a]) ** 2 for a in AXES if prior[a] is not None)
          for sid in COORD}
    tie = DEC["prior"]["tieWindow"]
    remaining = sorted(COORD, key=lambda s: (d[s], ORDER[s]))
    ordered = []
    while remaining:                                   # ties within the window go to the photo, then to a fixed order
        best = d[remaining[0]]
        group = sorted((s for s in remaining if d[s] <= best + tie), key=lambda s: (dp[s], ORDER[s]))
        ordered.append(group[0])
        remaining.remove(group[0])
    return ordered, d, e, k, retired


AXIS_ROUNDS = ["metals", "temp.poles", "temp.strength", "temp.tiebreak", "value.triad", "value.refine", "chroma.triad", "chroma.refine"]


def axis_choices(choices):
    return {r: c for r, c in choices.items() if r in AXIS_ROUNDS or r == "opener"}


def finalists(prior, choices):
    ordered, d, e, k, retired = rank(prior, axis_choices(choices))
    a, b = ordered[0], ordered[1]
    margin = (d[b] - d[a]) / (d[b] + d[a]) if d[a] + d[b] > 0 else 0.0
    return a, b, margin, sum(k.values()) / 3, d, e, k, retired


def faceoff_score(choices, a, b):
    wa = sum(1 for n in (1, 2, 3) if choices.get("faceoff.%d" % n) == "faceoff.%d.%s" % (n, a))
    wb = sum(1 for n in (1, 2, 3) if choices.get("faceoff.%d" % n) == "faceoff.%d.%s" % (n, b))
    n = sum(1 for i in (1, 2, 3) if "faceoff.%d" % i in choices)
    return wa, wb, n


def next_round(profile, choices):
    """The next round id to show after the opener, or None when the season is decided."""
    prior = prior_of(profile)
    for rid in ("metals", "temp.poles", "temp.strength"):
        if rid not in choices:
            return rid
    if second_look_needed(choices) and "temp.tiebreak" not in choices:
        return "temp.tiebreak"
    for rid in ("value.triad", "value.refine", "chroma.triad", "chroma.refine"):
        if rid not in choices:
            return rid
    a, b, margin, kappa, d, e, k, retired = finalists(prior, choices)
    if profile.get("isStated") and profile.get("oliveLean") in ("slight", "olive") and not retired and "olive" not in choices:
        return "olive"
    wa, wb, n = faceoff_score(choices, a, b)
    F = DEC["faceOff"]
    if wa >= F["winsNeeded"] or wb >= F["winsNeeded"] or n >= F["maxPairs"]:
        return None
    es = F["earlyStop"]
    if n == es["afterPairs"] and wa == 1 and margin * kappa >= es["minMarginTimesEvidence"]:
        return None
    return "faceoff.%d" % (n + 1)


def verdict(profile, choices):
    prior = prior_of(profile)
    a, b, margin, kappa, d, e, k, retired = finalists(prior, choices)
    wa, wb, n = faceoff_score(choices, a, b)
    season, runner = (b, a) if wb > wa else (a, b)
    C = DEC["confidence"]
    voted = [x for x in AXES if state_of(prior, axis_choices(choices))[2][x] > 0]
    if season == a:
        early = n == 1 and wa == 1
        f = (C["faceOff"]["leaderTwoNil"] if (wa == 2 and wb == 0) else C["faceOff"]["leaderConfirmedEarly"] if early
             else C["faceOff"]["leaderTwoOne"] if wa > wb else C["faceOff"]["tie"])
        m = C["marginForLeader"]
    else:
        f = C["faceOff"]["challengerTwoNil"] if (wb == 2 and wa == 0) else C["faceOff"]["challengerTwoOne"]
        m = C["marginAgainstLeader"]
    cant = sum(1 for v in choices.values() if v == CANT)
    conf = (C["base"] + C["evidence"] * kappa + m * margin * kappa + f + C["perCantTell"] * min(cant, C["maxCantTell"])
            + (C["secondLookNeeded"] if "temp.tiebreak" in choices else 0.0))
    if d[season] > C["poorFitDistance"]:
        conf = min(conf, C["poorFitCap"])
    conf = max(C["floor"], min(C["cap"], conf))
    if kappa == 0:
        conf = C["floor"]                               # nothing is known
    if not voted:
        conf = min(conf, DEC["prior"]["photoOnlyConfidenceCap"])
    basis = "photoEstimate" if not voted else "yourChoices" if (len(voted) == 3 or wa != wb) else "both"
    leans = [x for x in AXES if k[x] >= 1.0 and abs(e[x] - COORD[season][x]) >= DEC["leanNote"]["axisGap"]]
    ordered = rank(prior, axis_choices(choices))[0]
    tie = DEC["prior"]["tieWindow"]
    tied = wa == wb or d[ordered[1]] - d[ordered[0]] <= tie or d[ordered[2]] - d[ordered[1]] <= tie
    return dict(season=season, runnerUp=runner, confidence=round(conf, 2), basis=basis, leader=a, margin=margin,
                estimate=e, leans=leans, retired=retired, tied=tied)


# ---- synthetic people ----

def nearest(options, value, eps=0.05):
    """The option whose vote value is nearest; can't tell when the best two are within eps."""
    scored = sorted((abs(o["votes"][0]["value"] - value), i) for i, o in enumerate(options))
    if len(scored) > 1 and scored[1][0] - scored[0][0] <= eps:
        return CANT
    return options[scored[0][1]]["option"]


def euclid(truth, sid):
    return math.sqrt(sum((truth[a] - COORD[sid][a]) ** 2 for a in AXES))


def simulate(profile, truth, noise=0.0, rng=None, opener=None, faceoff_bias=None):
    """Runs one session. truth: her real position on the three axes, which the photo cannot see.
    She picks the option nearest it; with noise, each pick is replaced by another option at random."""
    choices = {}
    if opener:
        choices["opener"] = opener
    flips = 4 if (profile.get("isStated") and (profile.get("family") == "olive" or abs(prior_of(profile)["temperature"] or 0) >= 0.4
                                                 or (prior_of(profile)["chroma"] or 0) <= -0.4)) else 5
    for _ in range(40):
        rid = next_round(profile, choices)
        if rid is None:
            break
        if rid.startswith("faceoff"):
            a, b = finalists(prior_of(profile), choices)[:2]
            n = int(rid[-1])
            da, db = euclid(truth, a), euclid(truth, b)
            pick = CANT if abs(da - db) <= 0.03 else "faceoff.%d.%s" % (n, a if da < db else b)
            if faceoff_bias == "challenger":
                pick = "faceoff.%d.%s" % (n, b)
            opts = ["faceoff.%d.%s" % (n, a), "faceoff.%d.%s" % (n, b)]
            flips += 2
        elif rid == "olive":
            pick = "olive.softened" if truth["chroma"] < 0 else "olive.clear"
            opts = ["olive.softened", "olive.clear"]
            flips += 2
        else:
            options = options_of(rid, choices)
            axis = options[0]["votes"][0]["axis"]
            pick = nearest(options, truth[axis])
            opts = [o["option"] for o in options]
            flips += len(options)
        if noise and rng.random() < noise:
            pick = rng.choice([o for o in opts if o != pick])
        choices[rid] = pick
    out = verdict(profile, choices)
    out["choices"] = choices
    out["flips"] = flips
    out["picks"] = len(choices) - (1 if opener else 0)
    return out


DEPTH_LEVELS = [("veryFair", 89), ("fair", 83), ("light", 79), ("lightMedium", 76), ("medium", 73), ("mediumDeep", 64.5),
                ("deep", 51), ("veryDeep", 40), ("extraDeep", 33), ("ultraDeep", 24)]
DEEP_BAND_LEVELS = ["deep", "veryDeep", "extraDeep", "ultraDeep"]


def profile(family, chroma, contrast, skin_l, stated=True, olive_lean="none"):
    return dict(family=family, isStated=stated, oliveLean=olive_lean, chromaScore=chroma, contrastRatio=contrast, skinL=skin_l)


PRIORS = [
    ("warm, muted, high contrast (the old app's reading of everyone)", lambda l: profile("warm", -0.8, 2.6, l)),
    ("cool, clear, low contrast", lambda l: profile("cool", 0.9, 1.2, l)),
    ("neutral, balanced, medium contrast", lambda l: profile("neutral", 0.0, 1.8, l)),
    ("neutral-warm, clear, contrast absent", lambda l: profile("neutralWarm", 0.8, None, l)),
    ("neutral-cool, muted, medium contrast", lambda l: profile("neutralCool", -0.7, 1.7, l)),
    ("olive, muted", lambda l: profile("olive", -0.9, 1.9, l, olive_lean="olive")),
    ("neutral-warm with a slight olive lean", lambda l: profile("neutralWarm", -0.2, 1.6, l, olive_lean="slight")),
    ("undertone not stated, contrast absent", lambda l: profile("neutral", 0.0, None, l, stated=False)),
]
NO_PHOTO = profile("neutral", 0.0, None, 55, stated=False)

# ---- J1. every answer pattern ----
section("J1. Every answer pattern (no photo): who leads, who reaches the final two")


def patterns():
    """Every combination of answers to the axis rounds, including can't tell."""
    def rec(choices):
        rid = next((r for r in AXIS_ROUNDS if r not in choices and (r != "temp.tiebreak" or second_look_needed(choices))
                    and (r != "temp.tiebreak" or all(x in choices for x in ("metals", "temp.poles", "temp.strength")))), None)
        if rid == "temp.tiebreak" and not second_look_needed(choices):
            rid = None
        if rid is None:
            yield dict(choices)
            return
        picks = [o["option"] for o in options_of(rid, choices)] + [CANT]
        for p in picks:
            choices[rid] = p
            yield from rec(choices)
            del choices[rid]
    yield from rec({})


prior_none = prior_of(NO_PHOTO)
lead, final2, wins, margins, npat = Counter(), Counter(), Counter(), [], 0
for ch in patterns():
    a, b, margin, kappa, d, e, k, retired = finalists(prior_none, ch)
    lead[a] += 1
    final2[a] += 1
    final2[b] += 1
    wins[a] += 1
    wins[b] += 1
    margins.append(margin)
    npat += 1
margins.sort()
check("every season leads after the axis rounds for some answer pattern", all(lead[s] > 0 for s in COORD),
      "%d patterns; smallest share %.1f%% (%s)" % (npat, 100 * min(lead.values()) / npat, min(lead, key=lead.get)))
check("every season can be the verdict (it reaches a face-off it can win)", all(wins[s] > 0 for s in COORD))
print("     %d answer patterns; median margin between the top two %.2f; %.0f%% of patterns have margin < 0.25 (why the face-off always runs)"
      % (npat, margins[len(margins) // 2], 100 * sum(1 for m in margins if m < 0.25) / npat))
print("     season          leads    in the final two")
for s in SEASONS:
    print("     %-14s  %5.1f%%   %5.1f%%" % (s["name"], 100 * lead[s["id"]] / npat, 100 * final2[s["id"]] / npat))

# ---- J2. synthetic people on a grid ----
section("J2. Synthetic people: 137 true colourings x 10 depth levels x 8 photo readings")
truths = [("season:" + sid, dict(COORD[sid])) for sid in COORD]
for t, v, c in itertools.product((-1.0, -0.5, 0.0, 0.5, 1.0), repeat=3):
    truths.append(("grid", dict(temperature=t, value=v, chroma=c)))
reach = defaultdict(set)
recovered, recover_total = 0, 0
depth_changes, prior_changes, prior_changes_untied, prior_groups_tied, sessions = 0, 0, 0, 0, 0
flips_all, conf_all = [], []
grid_match, grid_match2, grid_total = 0, 0, 0
by_truth = defaultdict(dict)
tied_at = defaultdict(dict)
for ti, (label, truth) in enumerate(truths):
    for level, skin_l in DEPTH_LEVELS:
        for pi, (pname, make) in enumerate(PRIORS):
            res = simulate(make(skin_l), truth)
            sessions += 1
            reach[level].add(res["season"])
            by_truth[ti][(level, pi)] = res["season"]
            tied_at[ti][(level, pi)] = res["tied"]
            flips_all.append(res["flips"])
            conf_all.append(res["confidence"])
            if label.startswith("season:"):
                recover_total += 1
                recovered += res["season"] == label[7:]
            else:
                ranked_truth = sorted(COORD, key=lambda s: (sum(AXW[s][a] * (truth[a] - COORD[s][a]) ** 2 for a in AXES), ORDER[s]))
                grid_total += 1
                grid_match += res["season"] == ranked_truth[0]
                grid_match2 += res["season"] in ranked_truth[:2]
    seasons_by_prior = [{by_truth[ti][(level, pi)] for level, _ in DEPTH_LEVELS} for pi in range(len(PRIORS))]
    depth_changes += sum(1 for s in seasons_by_prior if len(s) > 1)
    for level, _ in DEPTH_LEVELS:
        got = {by_truth[ti][(level, pi)] for pi in range(len(PRIORS))}
        any_tie = any(tied_at[ti][(level, pi)] for pi in range(len(PRIORS)))
        prior_groups_tied += any_tie
        if len(got) > 1:
            prior_changes += 1
            prior_changes_untied += not any_tie
check("a person whose true colouring is a season's own is given that season, at every depth and whatever the photo said",
      recovered == recover_total, "%d of %d sessions" % (recovered, recover_total))
check("every one of the twelve seasons is reached at every one of the ten depth levels",
      all(len(reach[level]) == 12 for level, _ in DEPTH_LEVELS),
      ", ".join("%s %d" % (level, len(reach[level])) for level, _ in DEPTH_LEVELS))
deep_reach = {level: len(reach[level]) for level in DEEP_BAND_LEVELS}
check("deep and very-deep skin (levels deep, very deep, extra deep, ultra deep) reach all twelve seasons",
      all(v == 12 for v in deep_reach.values()), ", ".join("%s %d/12" % kv for kv in deep_reach.items()))
check("skin depth never changes the result: same colouring, same photo reading, ten depths, one season",
      depth_changes == 0, "%d of %d colouring-and-reading combinations changed with depth" % (depth_changes, len(truths) * len(PRIORS)))
groups = len(truths) * len(DEPTH_LEVELS)
check("choices outrank the prior: across eight photo readings the season changes only where her own answers left a tie for the photo to break",
      prior_changes_untied == 0,
      "%d of %d colouring-and-depth combinations changed with the photo reading, all %d among the %d where her answers tied two seasons; "
      "%d changed without a tie" % (prior_changes, groups, prior_changes, prior_groups_tied, prior_changes_untied))
print("     %d sessions; flips %d-%d (mean %.1f); confidence %.2f-%.2f (mean %.2f)"
      % (sessions, min(flips_all), max(flips_all), sum(flips_all) / len(flips_all), min(conf_all), max(conf_all), sum(conf_all) / len(conf_all)))
print("     grid colourings (many sit between seasons): verdict is the nearest season in %.0f%% of sessions, nearest or second-nearest in %.0f%%"
      % (100 * grid_match / grid_total, 100 * grid_match2 / grid_total))

# ---- J3. the photo against the choices ----
section("J3. The photo against the choices")
photo_only_diff, total, adversarial_ok = 0, 0, 0
for sid in COORD:
    truth = dict(COORD[sid])
    for level, skin_l in DEPTH_LEVELS:
        # A photo that reads the opposite on temperature and chroma.
        fam = "cool" if truth["temperature"] > 0 else "warm"
        wrong = profile(fam, -1.0 if truth["chroma"] > 0 else 1.0, 2.6 if truth["chroma"] < 0 else 1.1, skin_l)
        guess = verdict(wrong, {})
        final = simulate(wrong, truth)
        total += 1
        photo_only_diff += guess["season"] != sid
        adversarial_ok += final["season"] == sid
check("with a photo that reads the opposite temperature and chroma, her choices still give her season",
      adversarial_ok == total, "%d of %d; the photo alone would have been wrong in %d of %d" % (adversarial_ok, total, photo_only_diff, total))
old_app = [verdict(profile("warm", -0.8, 2.6, l), {}) for _, l in DEPTH_LEVELS]
check("a photo-only estimate is capped at %.2f confidence and marked as the photo's" % DEC["prior"]["photoOnlyConfidenceCap"],
      all(v["confidence"] <= DEC["prior"]["photoOnlyConfidenceCap"] and v["basis"] == "photoEstimate" for v in old_app))
unstated = verdict(NO_PHOTO, {})
check("with no stated undertone and no choices the confidence is at the floor (nothing is known)", unstated["confidence"] == DEC["confidence"]["floor"],
      "confidence %.2f" % unstated["confidence"])
p1, p2, p3 = prior_of(profile("warm", 0.5, None, 30)), prior_of(profile("warm", 0.5, 2.6, 30)), prior_of(profile("warm", 0.5, 1.1, 84))
check("the photo never reads light or deep: the value prior is absent for every profile",
      all(prior_of(make(l))["value"] is None for _, make in PRIORS for _, l in DEPTH_LEVELS))
check("contrast and skin depth are not inputs: absent, low or high contrast and any depth give the same prior",
      p1 == p2 == p3 and abs(p1["chroma"] - 0.4) < 1e-9)
check("olive: no temperature prior (olive is not treated as warm); a slight olive lean halves the temperature prior",
      prior_of(profile("olive", -0.9, 1.9, 40, olive_lean="olive"))["temperature"] is None
      and prior_of(profile("neutralWarm", 0.0, None, 40, olive_lean="slight"))["temperature"] == 0.2)
check("undertone not stated: no prior on any axis", all(v is None for v in prior_of(NO_PHOTO).values()))
clash = simulate(profile("warm", -0.8, 2.6, 33), dict(COORD["coolWinter"]), opener="opener.clash.electricFuchsia")
check("preferring the opener's clash retires the photo prior for the session", clash["retired"] and clash["season"] == "coolWinter")

# ---- J4. contradictions ----
section("J4. Contradictions and can't-tell")
deep_w = dict(COORD["deepWinter"])
base = simulate(NO_PHOTO, deep_w)
over = simulate(NO_PHOTO, deep_w, faceoff_bias="challenger")
check("a face-off that goes 2-0 against the leader overturns it, at lower confidence",
      over["season"] == base["runnerUp"] and over["runnerUp"] == base["season"] and over["confidence"] < base["confidence"] - 0.2,
      "%s %.2f -> %s %.2f" % (base["season"], base["confidence"], over["season"], over["confidence"]))
split = dict(base["choices"])
if "faceoff.2" not in split:                       # force a 2-1 by losing the first pair
    a, b = base["season"], base["runnerUp"]
    split.update({"faceoff.1": "faceoff.1.%s" % b, "faceoff.2": "faceoff.2.%s" % a, "faceoff.3": "faceoff.3.%s" % a})
v21 = verdict(NO_PHOTO, split)
check("a 2-1 face-off for the leader keeps the leader, with less confidence than a clean win",
      v21["season"] == base["season"] and v21["confidence"] < base["confidence"], "%.2f against %.2f" % (v21["confidence"], base["confidence"]))
all_cant = {}
while True:
    rid = next_round(NO_PHOTO, all_cant)
    if rid is None:
        break
    all_cant[rid] = CANT
vc = verdict(NO_PHOTO, all_cant)
check("can't tell on everything still names one season, at the confidence floor", vc["season"] in COORD and vc["confidence"] == DEC["confidence"]["floor"],
      "%s, confidence %.2f" % (BY_ID[vc["season"]]["name"], vc["confidence"]))
mixed = {"metals": "metal.silver", "temp.poles": "temp.poles.warm", "temp.strength": "temp.strength.warmLean"}
check("gold-or-silver against warm-or-cool triggers the second look", next_round(NO_PHOTO, mixed) == "temp.tiebreak")
mixed2 = {"metals": "metal.yellowGold", "temp.poles": "temp.poles.warm", "temp.strength": "temp.strength.coolLean"}
check("warm, then the cool-leaning green, triggers the second look", next_round(NO_PHOTO, mixed2) == "temp.tiebreak")
agree = {"metals": "metal.yellowGold", "temp.poles": "temp.poles.warm", "temp.strength": "temp.strength.warmPole"}
check("consistent temperature answers skip the second look", next_round(NO_PHOTO, agree) == "value.triad")
uncovered = simulate(NO_PHOTO, dict(temperature=-1.0, value=1.0, chroma=-1.0))
check("a colouring the twelve do not cover (cool, deep and soft) gets its nearest season with the unmatched trait reported as a lean",
      uncovered["season"] in ("softSummer", "coolSummer", "deepWinter", "coolWinter") and len(uncovered["leans"]) >= 1,
      "%s, runner-up %s, lean on %s, confidence %.2f" % (BY_ID[uncovered["season"]]["name"], BY_ID[uncovered["runnerUp"]]["name"],
                                                         ", ".join(uncovered["leans"]), uncovered["confidence"]))
again = simulate(make(40) if False else profile("neutralCool", 0.2, 1.7, 40), deep_w)
again2 = simulate(profile("neutralCool", 0.2, 1.7, 40), deep_w)
check("the same photo and the same choices always give the same result", again["season"] == again2["season"] and again["confidence"] == again2["confidence"])

# ---- J5. unsteady eyes ----
section("J5. Unsteady eyes (seeded Monte Carlo)")
rng = random.Random(20261201)
RUNS = 500
for noise in (0.10, 0.20):
    exact = in_two = exact_or_runner = 0
    conf_right, conf_wrong = [], []
    per_season = {}
    for sid in COORD:
        ok = 0
        for _ in range(RUNS):
            res = simulate(profile("neutral", 0.0, None, 40, stated=False), dict(COORD[sid]), noise=noise, rng=rng)
            hit = res["season"] == sid
            ok += hit
            exact += hit
            exact_or_runner += hit or res["runnerUp"] == sid
            (conf_right if hit else conf_wrong).append(res["confidence"])
        per_season[sid] = ok / RUNS
    n = RUNS * 12
    print("     each pick wrong %2.0f%% of the time: right season %.0f%% (by season %.0f%%-%.0f%%); right or named runner-up %.0f%%; "
          "mean confidence when right %.2f, when wrong %.2f"
          % (100 * noise, 100 * exact / n, 100 * min(per_season.values()), 100 * max(per_season.values()),
             100 * exact_or_runner / n, sum(conf_right) / max(len(conf_right), 1), sum(conf_wrong) / max(len(conf_wrong), 1)))
    if noise == 0.10:
        check("at 10% pick noise the right season is still the result at least 70% of the time, and is named (result or runner-up) 85%",
              exact / n >= 0.70 and exact_or_runner / n >= 0.85, "%.0f%%, %.0f%%" % (100 * exact / n, 100 * exact_or_runner / n))
        check("confidence is higher on average when the result is right than when it is wrong",
              sum(conf_right) / len(conf_right) > sum(conf_wrong) / max(len(conf_wrong), 1))

# ---- J6. the naive method, for comparison ----
section("J6. For comparison: fixed thresholds on the skin reading (the earlier app's approach)")


def naive(skin):
    """Absolute rules: warm unless a* exceeds b*; value from skin L*; chroma from skin C*."""
    l_, c_, h_ = lch(skin)
    t = -0.8 if skin[1] > skin[2] else 0.8
    v = 1.0 if l_ < 50 else -1.0 if l_ > 70 else 0.0
    c = -0.6 if c_ < 16 else 0.6 if c_ > 22 else 0.0
    return min(COORD, key=lambda s: ((t - COORD[s]["temperature"]) ** 2 + (v - COORD[s]["value"]) ** 2 + (c - COORD[s]["chroma"]) ** 2, ORDER[s]))


naive_deep, naive_all = Counter(), Counter()
for level, skin_l in DEPTH_LEVELS:
    for skin in skin_variants(skin_l):
        res = naive(skin)
        naive_all[res] += 1
        if level in DEEP_BAND_LEVELS:
            naive_deep[res] += 1
ours_deep = set().union(*(reach[l] for l in DEEP_BAND_LEVELS))
print("     fixed thresholds send deep and very-deep skin (4 levels x 5 undertone variants) to %d season(s): %s"
      % (len(naive_deep), ", ".join("%s %d" % (BY_ID[k]["name"], v) for k, v in naive_deep.most_common())))
print("     this design: the same depths reach %d of 12, because depth is not an input to the decision" % len(ours_deep))
check("fixed thresholds confine deep skin to a few seasons; this design does not", len(naive_deep) <= 3 and len(ours_deep) == 12,
      "%d against %d" % (len(naive_deep), len(ours_deep)))

# ---- J7. session length ----
section("J7. Session length")
T = DR["timing"]


def seconds(flips, picks):
    return (T["capeAtStartSeconds"] + flips * (T["flipSeconds"] + T["lookSeconds"]) + (T["clashHoldSeconds"] - T["lookSeconds"])
            + picks * (T["pickSecondsAssumed"] + T["capeBetweenRoundsSeconds"]) + T["revealSecondsAssumed"])


lengths = []
for label, truth in truths:
    for pname, make in PRIORS:
        res = simulate(make(40), truth)
        lengths.append((res["flips"], res["picks"]))
fmin, fmax = min(lengths), max(lengths)
mean_f = sum(f for f, _ in lengths) / len(lengths)
mean_p = sum(p for _, p in lengths) / len(lengths)
secs = sorted(seconds(f, p) for f, p in lengths)
fmt = lambda s: "%d:%02d" % (int(s) // 60, int(s) % 60)
print("     flips %d-%d (mean %.1f), picks %d-%d (mean %.1f); time %s-%s (median %s) at %.1f s a flip and %.0f s a pick"
      % (fmin[0], fmax[0], mean_f, min(p for _, p in lengths), max(p for _, p in lengths), mean_p, fmt(secs[0]), fmt(secs[-1]),
         fmt(secs[len(secs) // 2]), T["flipSeconds"] + T["lookSeconds"], T["pickSecondsAssumed"]))
check("a session is at most 33 flips and under three and a half minutes at the assumed pace", fmax[0] <= 33 and secs[-1] < 210)

# --------------------------------------------------------------------------------------------
failed = [r for r in RESULTS if not r[1]]
print("\n%d checks, %d passed, %d failed" % (len(RESULTS), len(RESULTS) - len(failed), len(failed)))
for name, _, detail in failed:
    print("  FAILED: %s  [%s]" % (name, detail))
sys.exit(1 if failed else 0)

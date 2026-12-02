#!/usr/bin/env python3
"""Nuanced: generator for the twelve-season palettes, the drape rounds and the decision parameters.

Usage:  python3 generate_season_palettes.py            (writes season-palettes.json next to this file)

Everything is built in CIELAB / LCh (D65, 2 degree observer) from each season's three defining
properties (temperature, value, chroma) and converted to sRGB with the same matrices FaceScan's
LabColor.swift uses, so a hex here and a hex in the app are the same colour. No published swatch
set is used anywhere: every colour is derived from the parametric definitions in this file.

Standard library only. All values are provisional: they come from colour-analysis convention and
colour reasoning, and none has been validated against real people. See twelve-seasons-spec.md.
"""
import json
import math
import os
from functools import lru_cache

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "season-palettes.json")

# --------------------------------------------------------------------------------------------
# 1. Colour maths: sRGB (IEC 61966-2-1) <-> linear <-> XYZ (D65) <-> CIELAB (D65)
# --------------------------------------------------------------------------------------------

RGB_TO_XYZ = [
    [0.4124564, 0.3575761, 0.1804375],
    [0.2126729, 0.7151522, 0.0721750],
    [0.0193339, 0.1191920, 0.9503041],
]
XYZ_TO_RGB = [
    [3.2404548360, -1.5371388501, -0.4985315469],
    [-0.9692663899, 1.8760109288, 0.0415560823],
    [0.0556434196, -0.2040258543, 1.0572251625],
]
# The white point is the row sums, so sRGB white is exactly L* 100, a* = b* = 0 (as in LabColor.swift).
WHITE = [sum(row) for row in RGB_TO_XYZ]
EPSILON = 216.0 / 24389.0
KAPPA = 24389.0 / 27.0


def linearize(v):
    return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4


def encode(v):
    return v * 12.92 if v <= 0.0031308 else 1.055 * (v ** (1 / 2.4)) - 0.055


def _f(t):
    return t ** (1 / 3) if t > EPSILON else (KAPPA * t + 16) / 116


def _f_inv(t):
    t3 = t * t * t
    return t3 if t3 > EPSILON else (116 * t - 16) / KAPPA


def lab_from_rgb8(r, g, b):
    lin = [linearize(c / 255.0) for c in (r, g, b)]
    x, y, z = (sum(RGB_TO_XYZ[i][j] * lin[j] for j in range(3)) for i in range(3))
    fx, fy, fz = _f(x / WHITE[0]), _f(y / WHITE[1]), _f(z / WHITE[2])
    return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))


def srgb_from_lab(l, a, b):
    """Gamma-encoded sRGB components; outside 0...1 means out of gamut."""
    fy = (l + 16) / 116
    fx = fy + a / 500
    fz = fy - b / 200
    x, y, z = _f_inv(fx) * WHITE[0], _f_inv(fy) * WHITE[1], _f_inv(fz) * WHITE[2]
    lin = [XYZ_TO_RGB[i][0] * x + XYZ_TO_RGB[i][1] * y + XYZ_TO_RGB[i][2] * z for i in range(3)]
    return [encode(v) if v >= 0 else -encode(-v) for v in lin]


def lab_from_lch(l, c, h):
    r = math.radians(h)
    return (l, c * math.cos(r), c * math.sin(r))


def lch_from_lab(l, a, b):
    h = math.degrees(math.atan2(b, a)) % 360
    return (l, math.hypot(a, b), h)


def in_gamut(l, c, h):
    return all(-1e-7 <= v <= 1 + 1e-7 for v in srgb_from_lab(*lab_from_lch(l, c, h)))


@lru_cache(maxsize=None)
def _max_chroma(l10, h10):
    l, h = l10 / 10.0, h10 / 10.0
    if l <= 0 or l >= 100:
        return 0.0
    lo, hi = 0.0, 160.0
    for _ in range(32):
        mid = (lo + hi) / 2
        if in_gamut(l, mid, h):
            lo = mid
        else:
            hi = mid
    return lo


def max_chroma(l, h):
    """The highest chroma sRGB can show at this lightness and hue."""
    return _max_chroma(round(l * 10), round((h % 360) * 10))


def hex_from_lab(l, a, b):
    rgb = [min(max(v, 0.0), 1.0) for v in srgb_from_lab(l, a, b)]
    return "#%02X%02X%02X" % tuple(int(round(v * 255)) for v in rgb)


def rgb8_from_hex(hex_):
    s = hex_.lstrip("#")
    return int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16)


def hue_distance(a, b):
    d = abs((a % 360) - (b % 360))
    return 360 - d if d > 180 else d


def lerp_hue(a, b, t):
    d = (b % 360) - (a % 360)
    if d > 180:
        d -= 360
    if d < -180:
        d += 360
    return (a + d * t) % 360


def delta_e00(x, y):
    """CIEDE2000 (Sharma, Wu and Dalal 2005). x and y are (L, a, b)."""
    l1, a1, b1 = x
    l2, a2, b2 = y
    c1, c2 = math.hypot(a1, b1), math.hypot(a2, b2)
    cbar7 = ((c1 + c2) / 2) ** 7
    g = 0.5 * (1 - math.sqrt(cbar7 / (cbar7 + 25.0 ** 7)))
    a1p, a2p = (1 + g) * a1, (1 + g) * a2
    c1p, c2p = math.hypot(a1p, b1), math.hypot(a2p, b2)

    def hue(bv, av):
        if av == 0 and bv == 0:
            return 0.0
        return math.degrees(math.atan2(bv, av)) % 360

    h1, h2 = hue(b1, a1p), hue(b2, a2p)
    dl = l2 - l1
    dc = c2p - c1p
    dh = 0.0
    if c1p * c2p != 0:
        dh = h2 - h1
        if dh > 180:
            dh -= 360
        elif dh < -180:
            dh += 360
    dH = 2 * math.sqrt(c1p * c2p) * math.sin(math.radians(dh / 2))
    lbar = (l1 + l2) / 2
    cbarp = (c1p + c2p) / 2
    if c1p * c2p == 0:
        hbar = h1 + h2
    elif abs(h1 - h2) <= 180:
        hbar = (h1 + h2) / 2
    else:
        hbar = (h1 + h2 + 360) / 2 if h1 + h2 < 360 else (h1 + h2 - 360) / 2
    t = (1 - 0.17 * math.cos(math.radians(hbar - 30)) + 0.24 * math.cos(math.radians(2 * hbar))
         + 0.32 * math.cos(math.radians(3 * hbar + 6)) - 0.20 * math.cos(math.radians(4 * hbar - 63)))
    dtheta = 30 * math.exp(-(((hbar - 275) / 25) ** 2))
    cbarp7 = cbarp ** 7
    rc = 2 * math.sqrt(cbarp7 / (cbarp7 + 25.0 ** 7))
    l50 = (lbar - 50) ** 2
    sl = 1 + 0.015 * l50 / math.sqrt(20 + l50)
    sc = 1 + 0.045 * cbarp
    sh = 1 + 0.015 * cbarp * t
    rt = -math.sin(math.radians(2 * dtheta)) * rc
    terms = (dl / sl) ** 2 + (dc / sc) ** 2 + (dH / sh) ** 2 + rt * (dc / sc) * (dH / sh)
    return math.sqrt(max(terms, 0.0))


def clamp(v, lo, hi):
    return min(max(v, lo), hi)


class Swatch:
    """An in-gamut colour whose Lab is exactly its hex (what is shown is what is measured)."""

    def __init__(self, l, c, h, gamut_margin=1.0):
        l = clamp(l, 1.0, 99.0)
        c = clamp(c, 0.0, max_chroma(l, h) * gamut_margin)
        self.target = (l, c, h % 360)
        self.hex = hex_from_lab(*lab_from_lch(l, c, h))
        self.lab = lab_from_rgb8(*rgb8_from_hex(self.hex))
        self.lch = lch_from_lab(*self.lab)

    @property
    def l(self):
        return self.lab[0]

    @property
    def c(self):
        return self.lch[1]

    @property
    def h(self):
        return self.lch[2]


def colour_json(name, sw, **extra):
    out = {"name": name, "hex": sw.hex,
           "lab": {"l": round(sw.lab[0], 2), "a": round(sw.lab[1], 2), "b": round(sw.lab[2], 2)},
           "lch": {"l": round(sw.lch[0], 1), "c": round(sw.lch[1], 1), "h": round(sw.lch[2], 1)}}
    out.update(extra)
    return out


# --------------------------------------------------------------------------------------------
# 2. Plain colour names
# --------------------------------------------------------------------------------------------
# Names have no standard values. Each anchor below is this project's own placement of an everyday
# fashion or paint word in LCh; a colour takes the nearest free name (CIEDE2000). No name describes
# skin, none uses "dark", and browns are named after woods, earths and spices rather than coffee or
# chocolate (food and drink names cluster on deep shades in beauty naming; see the research notes).

NAME_ANCHORS = [
    # whites, greys, blacks
    ("optic white", 98, 1, 265), ("crisp white", 96.8, 1.5, 270), ("soft white", 94.5, 3, 285),
    ("warm white", 95.5, 5, 95), ("ivory", 93.5, 9, 92), ("cream", 91.5, 14, 90), ("oyster", 89, 6, 78),
    ("pearl", 86, 5, 300), ("icy grey", 85, 3, 262), ("pale grey", 87, 3, 280), ("pearl grey", 79, 5, 262),
    ("light grey", 76, 2, 270), ("silver grey", 73, 6, 258), ("dove grey", 68, 3, 280),
    ("pewter grey", 61, 4, 262), ("mid grey", 54, 3, 268), ("slate grey", 53, 8, 262),
    ("blue-grey", 54, 11, 258), ("slate", 45, 10, 256), ("steel grey", 40, 6, 262),
    ("charcoal", 27, 4, 265), ("soft charcoal", 31, 6, 295), ("blue charcoal", 30, 8, 265),
    ("warm charcoal", 30, 6, 65), ("graphite", 20, 3, 268), ("soft black", 12, 3, 290),
    ("black", 6, 1, 290), ("black-brown", 13, 7, 52),
    # warm neutrals, browns (woods, earths, spices)
    ("warm sand", 85, 12, 82), ("sand", 81, 18, 82), ("buff", 82, 22, 84), ("oatmeal", 78, 13, 80),
    ("stone", 79, 8, 85), ("warm stone", 68, 10, 74), ("greige", 64, 8, 72), ("mushroom", 61, 10, 62),
    ("taupe", 49, 10, 70), ("warm taupe", 43, 14, 62), ("rose taupe", 55, 10, 18), ("rose beige", 68, 15, 32),
    ("fawn", 66, 20, 76), ("tan", 68, 28, 74), ("golden tan", 62, 32, 73), ("camel", 60, 37, 72),
    ("golden camel", 70, 38, 76), ("teak", 50, 28, 64), ("bronze brown", 43, 25, 68),
    ("golden brown", 46, 31, 68), ("walnut", 38, 19, 62), ("sepia", 34, 17, 68), ("umber", 29, 15, 60),
    ("deep umber", 21, 13, 56), ("bark", 25, 11, 52), ("deep brown", 17, 10, 50), ("soft brown", 39, 14, 54),
    ("mink", 46, 12, 55), ("nutmeg", 42, 22, 56), ("cinnamon", 48, 34, 54), ("chestnut", 33, 28, 46),
    ("cedar", 41, 27, 48), ("russet", 42, 40, 46), ("sienna", 49, 43, 52), ("ginger", 58, 50, 62),
    ("mahogany", 28, 30, 34), ("deep mahogany", 21, 24, 36), ("rose brown", 40, 16, 22),
    ("mulberry brown", 33, 30, 20), ("red-brown", 36, 38, 36), ("cedar rose", 38, 24, 30),
    ("clay", 63, 30, 57), ("soft tan", 57, 20, 72), ("rose mink", 49, 15, 32), ("deep brick", 32, 48, 35),
    ("flint grey", 47, 3, 275), ("ink", 10, 4, 272), ("soft ink", 16, 4, 270), ("deep bark", 16, 9, 52),
    ("black walnut", 10, 10, 55), ("deep sepia", 16, 13, 54), ("deep garnet", 21, 30, 12),
    # olives and khakis
    ("khaki", 56, 22, 100), ("soft khaki", 65, 22, 94), ("khaki gold", 63, 34, 90),
    ("mustard khaki", 61, 41, 90), ("olive", 45, 30, 105), ("deep olive", 28, 23, 108),
    ("soft olive", 43, 18, 104), ("olive green", 44, 32, 114), ("moss green", 44, 36, 124),
    ("soft moss", 50, 25, 135), ("moss", 52, 44, 118), ("golden olive", 52, 40, 100),
    # reds
    ("true red", 44, 72, 26), ("bright red", 50, 82, 32), ("scarlet", 53, 88, 36), ("poppy red", 57, 78, 40),
    ("tomato red", 50, 70, 37), ("orange-red", 60, 80, 43), ("coral red", 56, 62, 37),
    ("cherry red", 42, 68, 20), ("ruby", 40, 66, 16), ("deep ruby", 32, 57, 20), ("crimson", 37, 62, 23),
    ("raspberry red", 43, 62, 10), ("cool red", 46, 72, 14), ("cranberry", 35, 53, 14),
    ("raspberry", 45, 56, 3), ("soft raspberry", 48, 44, 12), ("deep raspberry", 39, 52, 2),
    ("brick red", 40, 44, 38), ("soft brick", 47, 29, 33), ("rust", 43, 50, 45), ("rust red", 46, 40, 41),
    ("oxblood", 27, 40, 28), ("burgundy", 27, 45, 16), ("wine", 30, 36, 10), ("black cherry", 24, 38, 16),
    ("garnet", 32, 46, 26), ("warm red", 45, 62, 34), ("geranium", 53, 80, 20), ("watermelon", 59, 62, 18),
    ("strawberry", 62, 50, 22), ("rose red", 52, 54, 12), ("wine red", 30, 46, 22), ("deep wine", 22, 34, 14),
    # oranges and terracottas
    ("terracotta", 56, 46, 44), ("soft terracotta", 56, 30, 38), ("dusty terracotta", 52, 25, 38),
    ("salmon terracotta", 59, 38, 34), ("burnt orange", 52, 66, 54), ("pumpkin", 60, 70, 58),
    ("tangerine", 66, 78, 60), ("bright orange", 67, 84, 57), ("apricot", 74, 46, 62),
    ("apricot orange", 68, 52, 62), ("soft apricot", 70, 34, 62), ("spice orange", 55, 58, 50),
    # corals, peaches, pinks
    ("coral", 65, 56, 36), ("warm coral", 68, 42, 34), ("bright coral", 67, 60, 34), ("hot coral", 63, 68, 32),
    ("coral pink", 70, 45, 24), ("salmon", 72, 38, 37), ("salmon pink", 74, 34, 24),
    ("dusty salmon", 62, 24, 26), ("peach", 79, 31, 54), ("light peach", 86, 20, 50),
    ("peach pink", 80, 28, 28), ("apricot cream", 86, 22, 62), ("blush pink", 82, 20, 16),
    ("pale blush", 89, 12, 22), ("dusty blush", 73, 15, 23), ("ballet pink", 83, 19, 4),
    ("powder pink", 86, 14, 355), ("icy pink", 91, 9, 350), ("petal pink", 78, 26, 4),
    ("pastel pink", 81, 24, 356), ("rose pink", 66, 42, 4), ("soft rose", 70, 28, 16),
    ("cool pink", 72, 31, 352), ("orchid pink", 70, 31, 344), ("bubblegum pink", 77, 38, 348),
    ("hot pink", 59, 66, 356), ("shocking pink", 55, 82, 354), ("fuchsia", 49, 74, 352),
    ("electric fuchsia", 54, 82, 348), ("fuchsia pink", 62, 60, 349), ("magenta", 52, 80, 340),
    ("deep rose", 48, 44, 4), ("dusty rose", 62, 23, 6), ("antique rose", 58, 24, 14),
    ("mauve pink", 64, 22, 356), ("rosewood", 45, 25, 18), ("berry rose", 40, 44, 4), ("berry", 36, 46, 358),
    ("deep berry", 30, 42, 0), ("mulberry", 27, 37, 350), ("brick rose", 43, 36, 26),
    ("cinnamon rose", 47, 33, 34), ("terracotta rose", 50, 38, 26), ("spiced coral", 52, 50, 34),
    ("deep coral", 50, 57, 32), ("cranberry rose", 37, 49, 8), ("plum rose", 40, 34, 350),
    ("tea rose", 68, 34, 24), ("rose petal", 74, 30, 10), ("deep fuchsia", 40, 62, 352),
    ("mauve rose", 54, 28, 358), ("soft berry", 44, 34, 2), ("spiced rose", 52, 40, 20),
    ("warm rose", 60, 36, 24), ("clay rose", 56, 28, 28), ("peony", 62, 50, 2),
    ("strawberry pink", 71, 44, 15), ("soft cranberry", 53, 31, 18), ("raspberry pink", 54, 50, 354),
    # yellows and limes
    ("lemon", 92, 68, 101), ("bright lemon", 88, 78, 98), ("icy lemon", 92, 32, 98), ("pale lemon", 88, 38, 100),
    ("soft lemon", 86, 40, 103), ("primrose", 85, 25, 97), ("butter yellow", 89, 37, 90),
    ("buttercup", 86, 58, 88), ("buttermilk", 87, 23, 88), ("sunflower", 82, 66, 84),
    ("golden yellow", 79, 73, 82), ("saffron", 72, 68, 76), ("marigold", 72, 76, 70), ("old gold", 66, 42, 84),
    ("soft gold", 75, 29, 86), ("ochre", 62, 46, 80), ("mustard", 64, 56, 86), ("deep mustard", 58, 48, 86),
    ("maize", 84, 40, 85), ("lemon-lime", 90, 55, 106), ("acid lime", 84, 86, 115), ("lime", 80, 78, 122),
    ("chartreuse", 76, 66, 110), ("champagne", 86, 13, 80),
    # greens
    ("leaf green", 60, 58, 128), ("apple green", 68, 54, 134), ("spring green", 72, 50, 138),
    ("vivid green", 52, 70, 138), ("kelly green", 50, 66, 142), ("emerald", 46, 46, 158),
    ("deep emerald", 38, 34, 168), ("jade", 56, 30, 164), ("soft jade", 58, 22, 170), ("sea green", 57, 34, 160),
    ("mint", 78, 30, 160), ("sea-mist green", 69, 30, 158), ("sage", 62, 16, 135), ("sage green", 55, 20, 150),
    ("eucalyptus", 51, 23, 158), ("forest green", 30, 36, 140), ("pine green", 30, 31, 158),
    ("bottle green", 26, 26, 166), ("fern green", 50, 40, 132), ("spring leaf", 62, 36, 130),
    ("light jade", 70, 34, 166), ("pistachio", 76, 34, 128), ("meadow green", 56, 46, 146),
    ("deep jade", 44, 30, 166), ("grass green", 58, 40, 122), ("soft fern", 58, 30, 128),
    ("ivy green", 38, 30, 134), ("celadon", 72, 22, 150),
    # teals and aquas
    ("teal", 48, 30, 195), ("deep teal", 38, 25, 198), ("deepest teal", 29, 21, 196), ("teal-black", 20, 17, 193),
    ("smoky teal", 57, 16, 206), ("dusty teal", 56, 20, 194), ("muted teal", 43, 23, 195),
    ("petrol blue", 38, 28, 255), ("deep petrol", 27, 26, 262), ("peacock", 40, 30, 215),
    ("turquoise", 65, 40, 188), ("bright turquoise", 61, 37, 195), ("deep turquoise", 50, 33, 188),
    ("light turquoise", 76, 40, 191), ("aqua", 76, 30, 200), ("light aqua", 77, 26, 207),
    ("jade teal", 51, 28, 186), ("blue teal", 50, 28, 218), ("soft blue-teal", 63, 24, 218),
    ("bright teal", 52, 31, 208), ("ocean teal", 44, 28, 191), ("sea teal", 48, 29, 193),
    ("lagoon", 58, 34, 200), ("sea blue", 60, 30, 228), ("deep lagoon", 44, 27, 225),
    # blues
    ("sky blue", 72, 30, 262), ("bright sky blue", 64, 47, 264), ("powder blue", 82, 14, 258),
    ("icy blue", 90, 11, 264), ("icy periwinkle", 86, 17, 287), ("periwinkle", 66, 33, 283),
    ("cornflower", 55, 40, 282), ("azure", 52, 44, 264), ("cerulean", 51, 37, 255), ("bright blue", 47, 42, 266),
    ("cobalt", 36, 54, 288), ("bright cobalt", 41, 50, 278), ("royal blue", 35, 46, 280),
    ("sapphire", 30, 48, 286), ("soft sapphire", 40, 44, 285), ("denim", 46, 22, 268),
    ("dusty denim", 48, 19, 265), ("slate blue", 49, 23, 278), ("smoky blue", 49, 21, 284),
    ("steel blue", 50, 28, 258), ("marine blue", 34, 30, 262), ("navy", 18, 30, 286), ("deep navy", 14, 25, 286),
    ("soft navy", 32, 22, 276), ("smoky navy", 30, 15, 278), ("bright navy", 22, 42, 288),
    ("warm navy", 30, 28, 266), ("light navy", 37, 27, 268), ("marine navy", 26, 28, 267), ("indigo", 26, 50, 298), ("ultramarine", 24, 74, 302),
    ("pale sky", 84, 16, 270), ("soft sky", 76, 22, 272), ("lake blue", 58, 30, 262), ("deep sea blue", 30, 22, 250),
    ("hyacinth", 58, 40, 292), ("soft cobalt", 46, 40, 284), ("midnight blue", 22, 28, 282),
    ("lapis", 39, 54, 284), ("bright sapphire", 44, 56, 284), ("electric blue", 48, 60, 286),
    # purples
    ("lilac", 70, 30, 315), ("icy lilac", 88, 15, 312), ("dusty lilac", 78, 22, 316), ("greyed lilac", 72, 14, 308),
    ("lavender", 65, 35, 308), ("soft violet", 50, 36, 304), ("violet", 40, 60, 308), ("blue-violet", 30, 70, 304),
    ("electric violet", 28, 88, 310), ("royal purple", 30, 72, 314), ("vivid violet", 34, 80, 318),
    ("amethyst", 48, 46, 316), ("orchid", 58, 55, 330), ("light orchid", 64, 46, 326), ("warm orchid", 53, 50, 338),
    ("grape", 31, 50, 316), ("deep grape", 22, 42, 316), ("smoky grape", 42, 25, 312), ("plum", 32, 40, 335),
    ("warm plum", 35, 34, 338), ("dusty plum", 42, 25, 323), ("smoky plum", 37, 29, 326),
    ("aubergine", 20, 35, 328), ("blackberry", 18, 46, 312), ("deep purple", 17, 52, 312), ("mauve", 58, 22, 335),
    ("dusty mauve", 56, 16, 338), ("cool mauve", 59, 27, 344), ("warm magenta", 46, 64, 338),
    ("heather", 60, 24, 318), ("dusty violet", 48, 27, 312), ("pale lilac", 80, 20, 312),
    ("pale orchid", 76, 30, 330), ("iris", 52, 50, 300), ("deep plum", 26, 32, 338), ("mulberry plum", 30, 40, 346),
    ("soft orchid", 62, 34, 330), ("wisteria", 62, 40, 310), ("deep orchid", 44, 56, 328),
    ("bright violet", 44, 62, 308), ("purple", 38, 60, 312), ("bright amethyst", 48, 62, 310),
    ("bright lavender", 68, 58, 305), ("bright orchid", 68, 74, 322),
    ("ultramarine blue", 47, 61, 291), ("bright iris", 45, 60, 303), ("bright apple green", 74, 76, 129),
]

_ANCHOR_LAB = [(n, lab_from_lch(l, min(c, max_chroma(l, h)), h)) for n, l, c, h in NAME_ANCHORS]
_ANCHOR_LCH = {n: (l, c, h) for n, l, c, h in NAME_ANCHORS}
assert len({n for n, *_ in NAME_ANCHORS}) == len(NAME_ANCHORS), "duplicate anchor name"

# Words that never appear in a colour name (see the wording rules in the spec).
BANNED_WORDS = ["dark", "dull", "muddy", "dirty", "ashy", "ashen", "drab", "nude", "flesh", "skin",
                "sallow", "chocolate", "cocoa", "mocha", "espresso", "coffee", "latte", "caramel", "toffee"]

NAME_STATS = {"max_distance": 0.0, "fallbacks": 0, "count": 0}


class Namer:
    """Gives each distinct hex one plain name; a name never refers to two hexes within its scope."""

    def __init__(self):
        self.by_hex = {}
        self.used = set()

    def reserve(self, name, hex_):
        self.by_hex[hex_] = name
        self.used.add(name)

    def name(self, sw):
        if sw.hex in self.by_hex:
            return self.by_hex[sw.hex]
        ranked = sorted(((delta_e00(sw.lab, lab), n) for n, lab in _ANCHOR_LAB))
        best_d, best = ranked[0]
        NAME_STATS["count"] += 1
        NAME_STATS["max_distance"] = max(NAME_STATS["max_distance"], best_d)
        chosen = None
        for d, n in ranked:
            if d > max(best_d + 4.5, 7.5):
                break
            if n not in self.used:
                chosen = n
                break
        if chosen is None:
            chosen = self._modified(sw, ranked)
            NAME_STATS["fallbacks"] += 1
        self.reserve(chosen, sw.hex)
        return chosen

    MODIFIER_WORDS = {"light", "deep", "soft", "rich", "warm", "cool", "pale", "bright", "dusty", "smoky", "icy",
                      "muted", "vivid", "hot", "electric", "deepest", "greyed", "clear", "gentle", "true"}

    def _modified(self, sw, ranked):
        l, c, h = sw.lch
        # Prefer a plain base name ("teal", "violet") over one that already carries a modifier.
        plain = [r for r in ranked[:10] if r[1].split(" ")[0] not in self.MODIFIER_WORDS]
        for _, base in plain[:5] + ranked[:6]:
            al, ac, ah = _ANCHOR_LCH[base]
            mods = []
            dl, dc = l - al, c - ac
            dh = ((h - ah + 180) % 360) - 180
            mods.append((abs(dl) / 4.0, "light" if dl > 0 else "deep"))
            mods.append((abs(dc) / 5.0, "rich" if dc > 0 else "soft"))
            if c >= 12 and ac >= 12:                       # warmer or cooler means nothing for a near-neutral
                mods.append((abs(dh) / 8.0, "warm" if _warmer(ah, dh) else "cool"))
            mods.sort(reverse=True)
            for _, word in mods + [(0, "clear"), (0, "gentle"), (0, "true")]:
                first = base.split(" ")[0]
                if word == first or (word, first) in {("light", "pale"), ("deep", "deepest"), ("soft", "dusty")}:
                    continue
                candidate = word + " " + base
                if candidate not in self.used:
                    return candidate
        raise RuntimeError("could not name colour %s" % sw.hex)


def _warmer(anchor_hue, dh):
    """Whether moving the hue by dh from anchor_hue moves it toward yellow-orange (hue 70)."""
    return hue_distance(anchor_hue + dh, 70) < hue_distance(anchor_hue, 70)


# --------------------------------------------------------------------------------------------
# 3. The season model
# --------------------------------------------------------------------------------------------
# Axes, each -1...+1:  T temperature (cool...warm), V value (light...deep), C chroma (soft...bright).
# Exactly one axis sits at +/-1: the dominant trait. Coordinates follow the ordinal descriptions in
# the research notes; the numbers themselves are this project's derivation.

SEASONS = [
    dict(id="lightSpring", name="Light Spring", family="spring", dominant="Light", secondary="Warm",
         t=0.45, v=-1.00, c=0.35, contrast="low", synonyms=[],
         tagline="Light, fresh and gently warm, like peach blossom in morning sun.",
         description="Light, clear colours with a touch of warmth. Nothing in the palette is very deep: its deepest neutral is a soft warm brown, not black."),
    dict(id="warmSpring", name="Warm Spring", family="spring", dominant="Warm", secondary="Bright",
         t=1.00, v=-0.40, c=0.55, contrast="medium", synonyms=["True Spring"],
         tagline="Golden, clear and lively, like a sunny afternoon.",
         description="Fully warm, clear colours at light-to-middle depth. Every colour carries yellow warmth; ivory and golden browns take the place of white and black."),
    dict(id="brightSpring", name="Bright Spring", family="spring", dominant="Bright", secondary="Warm",
         t=0.40, v=-0.10, c=1.00, contrast="high", synonyms=["Clear Spring"],
         tagline="Vivid, sparkling and warm-leaning, like tropical flowers and bright water.",
         description="The clearest, most saturated warm-leaning colours, set against a clean warm white and a deep neutral for contrast."),
    dict(id="lightSummer", name="Light Summer", family="summer", dominant="Light", secondary="Cool",
         t=-0.45, v=-1.00, c=-0.30, contrast="low", synonyms=[],
         tagline="Light, airy and gently cool, like sea glass under a pale sky.",
         description="Light, gentle colours with a cool lean. The palette has no very deep colours: soft greys and a soft navy do the work of black."),
    dict(id="coolSummer", name="Cool Summer", family="summer", dominant="Cool", secondary="Soft",
         t=-1.00, v=-0.40, c=-0.40, contrast="medium", synonyms=["True Summer"],
         tagline="Cool, calm and rosy, like roses in evening shade.",
         description="Fully cool, softly blended colours at light-to-middle depth, with blue-greys and a soft navy as neutrals."),
    dict(id="softSummer", name="Soft Summer", family="summer", dominant="Soft", secondary="Cool",
         t=-0.40, v=-0.05, c=-1.00, contrast="low", synonyms=["Muted Summer"],
         tagline="Soft, smoky and cool-leaning, like mist over water.",
         description="The most blended cool-leaning colours, at middle depth, with dove grey and a soft navy as neutrals."),
    dict(id="softAutumn", name="Soft Autumn", family="autumn", dominant="Soft", secondary="Warm",
         t=0.40, v=0.05, c=-1.00, contrast="low", synonyms=["Muted Autumn"],
         tagline="Soft, mellow and warm-leaning, like late light on sand and sage.",
         description="The most blended warm-leaning colours, at middle depth, with warm stone and a soft olive as neutrals."),
    dict(id="warmAutumn", name="Warm Autumn", family="autumn", dominant="Warm", secondary="Soft",
         t=1.00, v=0.40, c=-0.40, contrast="medium", synonyms=["True Autumn"],
         tagline="Golden, earthy and rich, like spice and turning leaves.",
         description="Fully warm, earthy colours at middle-to-deep depth, with cream, tan and a deep brown as neutrals."),
    dict(id="deepAutumn", name="Deep Autumn", family="autumn", dominant="Deep", secondary="Warm",
         t=0.45, v=1.00, c=-0.10, contrast="high", synonyms=[],
         tagline="Deep, warm and rich, like garnet, forest and old gold.",
         description="Deep, rich colours with a warm lean, lifted by ivory and grounded by a black-brown."),
    dict(id="deepWinter", name="Deep Winter", family="winter", dominant="Deep", secondary="Cool",
         t=-0.45, v=1.00, c=0.35, contrast="high", synonyms=[],
         tagline="Deep, cool and striking, like jewels against midnight.",
         description="Deep, saturated colours with a cool lean, set against white, black and an icy light."),
    dict(id="coolWinter", name="Cool Winter", family="winter", dominant="Cool", secondary="Bright",
         t=-1.00, v=0.40, c=0.55, contrast="high", synonyms=["True Winter"],
         tagline="Cool, crisp and clear, like snow under a bright blue sky.",
         description="Fully cool, clear colours with strong contrast, with white, black and navy as neutrals."),
    dict(id="brightWinter", name="Bright Winter", family="winter", dominant="Bright", secondary="Cool",
         t=-0.40, v=0.10, c=1.00, contrast="high", synonyms=["Clear Winter"],
         tagline="Vivid, clear and cool-leaning, like city lights on a clear night.",
         description="The clearest, most saturated cool-leaning colours, with white, black and a bright navy for contrast."),
]

# The ring: every season has two neighbours. Sisters share the dominant trait across the
# temperature line (or, for the four true seasons, share the temperature across the ring).
RING = ["lightSpring", "warmSpring", "brightSpring", "brightWinter", "coolWinter", "deepWinter",
        "deepAutumn", "warmAutumn", "softAutumn", "softSummer", "coolSummer", "lightSummer"]
SISTERS = {"lightSpring": "lightSummer", "lightSummer": "lightSpring",
           "brightSpring": "brightWinter", "brightWinter": "brightSpring",
           "deepAutumn": "deepWinter", "deepWinter": "deepAutumn",
           "softAutumn": "softSummer", "softSummer": "softAutumn",
           "warmSpring": "warmAutumn", "warmAutumn": "warmSpring",
           "coolSummer": "coolWinter", "coolWinter": "coolSummer"}
AXIS_OF_TRAIT = {"Light": "value", "Deep": "value", "Warm": "temperature", "Cool": "temperature",
                 "Bright": "chroma", "Soft": "chroma"}

# Palette geometry (all provisional).
PALETTE = dict(
    valueCentreMid=55.0, valueCentrePerUnit=20.0,          # centre L* = 55 - 20 V
    spreadBase=16.0, spreadPerChroma=4.0, spreadPerValue=3.0,  # half-range of core L* = 16 + 4C + 3V
    chromaRate=0.55,                                       # C* = base x exp(0.55 C)
    gamutMargin=0.95,                                      # core colours stay inside 95% of the sRGB edge
    temperatureHueExponent=0.75,                           # hue position = sign(T) |T|^0.75
    coreLightness=[18.0, 90.0],
    coolYellowChromaLoss=0.40,                             # yellow loses 40% of its chroma at T = -1
    yellowMinLightness=dict(warm=62.0, cool=86.0, warmFrom=0.4, coolFrom=-0.4),
)

# One core colour per slot: a hue at the cool pole, the neutral point and the warm pole (warm leans
# toward yellow, cool toward blue), a base chroma and a position in the season's lightness range.
SLOTS = [
    dict(id="red", hue=dict(cool=10, neutral=27, warm=42), chroma=52, offset=-0.20),
    dict(id="pink", hue=dict(cool=348, neutral=8, warm=32), chroma=44, offset=0.60),
    dict(id="yellow", hue=dict(cool=102, neutral=92, warm=82), chroma=56, offset=1.00),
    dict(id="green", hue=dict(cool=168, neutral=146, warm=126), chroma=44, offset=-0.30),
    dict(id="teal", hue=dict(cool=218, neutral=200, warm=185), chroma=34, offset=0.10),
    dict(id="blue", hue=dict(cool=288, neutral=273, warm=255), chroma=46, offset=-0.50),
    dict(id="purple", hue=dict(cool=304, neutral=318, warm=336), chroma=44, offset=-0.80),
    dict(id="earth", hue=dict(cool=18, neutral=50, warm=66), chroma=26, offset=-0.60),
]
SLOT = {s["id"]: s for s in SLOTS}


def hue_position(t):
    e = PALETTE["temperatureHueExponent"]
    return math.copysign(abs(clamp(t, -1.3, 1.3)) ** e, t)


def slot_hue(slot, t):
    """Hue for temperature t: linear from the neutral point to the pole in hue position."""
    p = hue_position(t)
    hue = SLOT[slot]["hue"]
    return lerp_hue(hue["neutral"], hue["warm"], p) if p >= 0 else lerp_hue(hue["neutral"], hue["cool"], -p)


def value_centre(v):
    return PALETTE["valueCentreMid"] - PALETTE["valueCentrePerUnit"] * v


def spread(v, c):
    return PALETTE["spreadBase"] + PALETTE["spreadPerChroma"] * c + PALETTE["spreadPerValue"] * v


def chroma_factor(c):
    return math.exp(PALETTE["chromaRate"] * c)


def yellow_min_l(t):
    y = PALETTE["yellowMinLightness"]
    f = clamp((t - y["coolFrom"]) / (y["warmFrom"] - y["coolFrom"]), 0, 1)
    return y["cool"] + f * (y["warm"] - y["cool"])


def core_swatch(slot, t, v, c):
    s = SLOT[slot]
    lo, hi = PALETTE["coreLightness"]
    l = clamp(value_centre(v) + s["offset"] * spread(v, c), lo, hi)
    chroma = s["chroma"] * chroma_factor(c)
    if slot == "yellow":
        l = max(l, yellow_min_l(t))
        chroma *= 1 - PALETTE["coolYellowChromaLoss"] * max(0.0, -clamp(t, -1, 1))
    h = slot_hue(slot, t)
    return Swatch(l, chroma, h, PALETTE["gamutMargin"])


def neutral_swatches(season):
    t, v, c = season["t"], season["v"], season["c"]
    fam = season["family"]
    lc, s = value_centre(v), spread(v, c)
    warm = t > 0
    tint = 3 + 2 * abs(t) + (7 * t if warm else 0)
    cool_hue = 262 + 30 * (1 + t)
    light_l = {"winter": 97.5, "spring": 95.0 + (1.5 if c >= 0.9 else 0), "summer": 94.5, "autumn": 92.0}[fam]
    light_c = {"winter": 1.0, "spring": (3 if c >= 0.9 else 5 + 6 * t), "summer": 3.0, "autumn": 8 + 5 * t}[fam]
    floor = {"winter": 6.0}.get(fam, 20.0)
    if season["id"] == "deepAutumn":
        floor = 12.0
    if season["id"] == "brightSpring":
        floor = 14.0
    out = []
    out.append(("light", Swatch(light_l, light_c, 90 if warm else cool_hue)))
    out.append(("midLight", Swatch(clamp(lc + 1.2 * s, 60, 86), (1.3 if warm else 0.9) * tint, 82 if warm else cool_hue)))
    # Warm seasons' middle neutral is a tan, kept lighter than their earth core colour (a brown).
    mid_l = clamp(lc + 0.3 * s, 34, 70) if warm else clamp(lc - 0.3 * s, 28, 70)
    out.append(("mid", Swatch(mid_l, (1.6 if warm else 1.2) * tint, 72 if warm else cool_hue)))
    deep_l = max(lc - 2.3 * s, floor)
    deep_c = (1.1 * tint if warm else 0.8 * tint) if fam != "winter" else 1.5
    out.append(("deep", Swatch(deep_l, deep_c, 55 if warm else cool_hue)))
    if not warm:
        out.append(("coloured", Swatch(clamp(lc - 1.5 * s, 15, 40), 26 + 8 * c, 284)))          # a navy
    elif fam == "spring":
        out.append(("coloured", Swatch(clamp(lc - 1.6 * s, 22, 38), 28 + 8 * c, 268)))          # a warm navy
    else:
        out.append(("coloured", Swatch(clamp(lc - 0.6 * s, 24, 44), 22 + 4 * c, 104)))          # an olive
    return out


JEWEL_SLOT = {"spring": "teal", "summer": "blue", "autumn": "teal", "winter": "purple"}


def accent_swatches(season):
    t, v, c = season["t"], season["v"], season["c"]
    fam = season["family"]
    lc, s = value_centre(v), spread(v, c)
    warm = t > 0
    out = []
    # A deep, rich jewel tone.
    js = JEWEL_SLOT[fam]
    jl = clamp(lc + 0.5 * s, 30, 54) if v >= 0.8 else clamp(lc - 1.3 * s, 30, 54)
    out.append(("jewel", js, Swatch(jl, SLOT[js]["chroma"] * chroma_factor(c + 0.4) * 1.15, slot_hue(js, t), 0.97)))
    # The brightest colour in the palette.
    ps = "red" if warm else "pink"
    pl = clamp(lc + 0.1 * s, 44, 68)
    out.append(("pop", ps, Swatch(pl, SLOT[ps]["chroma"] * chroma_factor(c + 0.5) * 1.1, slot_hue(ps, t), 0.97)))
    # A light accent: icy for winters, pastel for summers and springs, a soft gold for autumns.
    if fam == "winter":
        ls = "purple" if season["id"] == "brightWinter" else "blue"
        out.append(("light", ls, Swatch(90, 13, slot_hue(ls, t))))
    elif fam == "summer":
        out.append(("light", "blue", Swatch(clamp(lc + 1.8 * s, 78, 88), 46 * chroma_factor(c - 0.5), slot_hue("blue", t), 0.97)))
    elif fam == "spring":
        out.append(("light", "pink", Swatch(88, 44 * chroma_factor(c - 0.5), slot_hue("pink", t), 0.97)))
    else:
        out.append(("light", "yellow", Swatch(85, 56 * chroma_factor(c - 0.4), slot_hue("yellow", t), 0.97)))
    return out


def clash_swatch(side, kind):
    """A colour from the opposite corner. side: 'warm' or 'cool'; kind: light, deep, bright, soft."""
    if side == "cool":
        return {"light": Swatch(90, 10, 350), "deep": Swatch(26, 42, 14),
                "bright": Swatch(54, 200, 350, 0.97), "soft": Swatch(66, 14, 310)}[kind]
    return {"light": Swatch(80, 34, 58), "deep": Swatch(42, 50, 46),
            "bright": Swatch(66, 200, 58, 0.97), "soft": Swatch(61, 40, 90)}[kind]


OPPOSITE_KIND = {"Light": "deep", "Deep": "light", "Bright": "soft", "Soft": "bright"}


def skip_swatches(season, core):
    """Three colours to skip, each from the opposite of the season's main traits.

    1. both main traits flipped (the season's clash);
    2. temperature alone flipped to the opposite pole, at the season's own depth and chroma;
    3. the other main trait flipped (or, for the four true seasons, the opposite corner in value).
    Each is then checked against every core colour: 25 degrees of hue or 15 of chroma apart.
    """
    t, v, c = season["t"], season["v"], season["c"]
    lc, s = value_centre(v), spread(v, c)
    warm = t > 0
    other = "cool" if warm else "warm"
    dom, sec = season["dominant"], season["secondary"]
    non_temp = dom if dom in OPPOSITE_KIND else sec
    out = []
    out.append((["temperature", AXIS_OF_TRAIT[non_temp]], clash_swatch(other, OPPOSITE_KIND[non_temp])))

    own_l = clamp(lc + 0.2 * s, 40, 78)
    if warm:
        out.append((["temperature"], Swatch(own_l, 44 * chroma_factor(c) * 1.15, 348, 0.97)))
    else:
        out.append((["temperature"], Swatch(own_l, 50 * chroma_factor(c) * 1.15, 64, 0.97)))

    if dom == "Light":
        third = (["value"], Swatch(12, 3, 290))
    elif dom == "Deep":
        third = (["value", "chroma"], Swatch(74, 14, 308) if warm else Swatch(66, 30, 74))
    elif dom == "Bright":
        third = (["chroma"], Swatch(clamp(lc, 50, 62), 20, slot_hue("red" if warm else "blue", t)))
    elif dom == "Soft":
        third = (["chroma"], Swatch(clamp(lc, 50, 58), 200, slot_hue("red" if warm else "pink", t), 0.97))
    elif dom == "Warm":
        third = (["value"], Swatch(12, 3, 290)) if v < 0 else (["value", "temperature"], Swatch(90, 10, 250))
    else:  # Cool
        third = (["value", "temperature"], Swatch(42, 50, 46)) if v < 0 else (["chroma", "temperature"], Swatch(61, 36, 72))
    out.append(third)

    def far(sw):
        for k in core:
            hue_ok = hue_distance(sw.h, k.h) >= 25 and min(sw.c, k.c) >= 8
            if not (hue_ok or abs(sw.c - k.c) >= 15):
                return False
        return True

    fixed = []
    for flips, sw in out:
        if not far(sw) or any(delta_e00(sw.lab, o.lab) < 12 for _, o in fixed):
            # Search nearby hues and chromas for a version that is clear of the palette.
            l0, c0, h0 = sw.target
            done = False
            for dh in (0, 8, -8, 16, -16, 24, -24, 32, -32):
                for dc in (0, 8, -6, 16, -10, 24):
                    cand = Swatch(l0, max(c0 + dc, 2), h0 + dh, 0.97)
                    if far(cand) and all(delta_e00(cand.lab, o.lab) >= 12 for _, o in fixed):
                        sw, done = cand, True
                        break
                if done:
                    break
            if not done:
                raise RuntimeError("no clear skip colour for %s" % season["id"])
        fixed.append((flips, sw))
    return fixed


# --------------------------------------------------------------------------------------------
# 4. Metals
# --------------------------------------------------------------------------------------------
# Typical renderings of each metal as a flat base colour with a highlight for drawing sheen.
# The per-season lists follow colour-analysis convention (practitioner guidance, not data): the
# four true seasons are one-sided, the eight neutral-leaning seasons can wear both with a lean,
# and finish follows chroma (polished for clear seasons, brushed or antique for soft ones).

METALS = {
    "yellowGold": dict(name="polished yellow gold", lch=(74, 58, 87), highlight=(90, 36, 94), side="warm", finish="polished"),
    "paleGold": dict(name="pale gold", lch=(81, 30, 88), highlight=(93, 16, 92), side="warm", finish="polished"),
    "brushedGold": dict(name="brushed gold", lch=(70, 40, 86), highlight=(84, 26, 90), side="warm", finish="brushed"),
    "antiqueGold": dict(name="antique gold", lch=(60, 40, 82), highlight=(76, 30, 86), side="warm", finish="antique"),
    "roseGold": dict(name="rose gold", lch=(68, 25, 42), highlight=(86, 14, 45), side="bridge", finish="polished"),
    "copper": dict(name="copper", lch=(55, 46, 58), highlight=(74, 32, 62), side="warm", finish="polished"),
    "bronze": dict(name="bronze", lch=(47, 32, 76), highlight=(66, 26, 80), side="warm", finish="antique"),
    "silver": dict(name="polished silver", lch=(80, 3, 265), highlight=(95, 1, 265), side="cool", finish="polished"),
    "brushedSilver": dict(name="brushed silver", lch=(70, 2.5, 263), highlight=(84, 2, 263), side="cool", finish="brushed"),
    "whiteGold": dict(name="white gold", lch=(88, 3, 98), highlight=(97, 1, 98), side="cool", finish="polished"),
    "pewter": dict(name="pewter", lch=(58, 3, 250), highlight=(74, 2, 250), side="cool", finish="brushed"),
    "gunmetal": dict(name="gunmetal", lch=(38, 4, 262), highlight=(58, 3, 262), side="cool", finish="polished"),
}

SEASON_METALS = {
    "lightSpring": dict(best=["paleGold"], alsoWorks=["roseGold", "whiteGold"], skip=["bronze", "gunmetal"],
                        note="Light, polished gold leads; rose gold and white gold also sit lightly. Keep metals light and fine."),
    "warmSpring": dict(best=["yellowGold"], alsoWorks=["copper", "roseGold"], skip=["silver", "pewter"],
                       note="Bright yellow gold with a high polish; copper and warm rose gold also work."),
    "brightSpring": dict(best=["yellowGold"], alsoWorks=["silver", "roseGold"], skip=["antiqueGold", "pewter"],
                         note="High-shine yellow gold first, polished silver second: the shine matters more than the metal."),
    "lightSummer": dict(best=["whiteGold"], alsoWorks=["brushedSilver", "roseGold", "paleGold"], skip=["copper", "bronze"],
                        note="White gold or light silver with a soft sheen; rose gold and a pale gold also work."),
    "coolSummer": dict(best=["brushedSilver"], alsoWorks=["whiteGold", "roseGold"], skip=["yellowGold", "copper"],
                       note="Silver or white gold with a satin finish; a pale, pink-leaning rose gold also works."),
    "softSummer": dict(best=["brushedSilver"], alsoWorks=["pewter", "roseGold"], skip=["yellowGold", "copper"],
                       note="Brushed silver and pewter; rose gold bridges to the warm side. Matte beats mirror-bright."),
    "softAutumn": dict(best=["brushedGold"], alsoWorks=["roseGold", "bronze", "pewter"], skip=["silver"],
                       note="Brushed or matte gold; rose gold, antique bronze and pewter also work as long as the finish is soft."),
    "warmAutumn": dict(best=["antiqueGold"], alsoWorks=["copper", "bronze"], skip=["silver", "whiteGold"],
                       note="Antique gold, copper and bronze: warm metals with a burnished finish."),
    "deepAutumn": dict(best=["antiqueGold"], alsoWorks=["bronze", "copper", "pewter"], skip=["silver", "whiteGold"],
                       note="Rich antique gold, bronze and copper; a deep pewter can work too."),
    "deepWinter": dict(best=["silver"], alsoWorks=["gunmetal", "pewter", "whiteGold"], skip=["copper", "bronze"],
                       note="Polished silver, gunmetal and pewter; a deep gold that is not very yellow can work beside cool colours."),
    "coolWinter": dict(best=["silver"], alsoWorks=["whiteGold", "gunmetal"], skip=["yellowGold", "copper"],
                       note="Polished silver, platinum and white gold with a crisp shine."),
    "brightWinter": dict(best=["silver"], alsoWorks=["whiteGold", "paleGold"], skip=["antiqueGold", "bronze"],
                         note="High-shine silver, platinum and white gold; a light, shiny gold is fine too."),
}


def metal_json(key):
    m = METALS[key]
    sw = Swatch(*m["lch"])
    hl = Swatch(*m["highlight"])
    return colour_json(m["name"], sw, id="metal." + key, side=m["side"], finish=m["finish"], highlightHex=hl.hex)


# --------------------------------------------------------------------------------------------
# 5. Depth bands and typical skin
# --------------------------------------------------------------------------------------------
# The four bands are how makeup variants and example drape sets are stored. In the app, values are
# interpolated on the person's confirmed skin L* between the band anchors, so nothing jumps at a
# band edge. Band ids are internal; the app shows ToneProfile's own depth names.

BANDS = ["fairLight", "medium", "deep", "veryDeep"]
BAND_ANCHOR_L = {"fairLight": 82.0, "medium": 66.0, "deep": 46.0, "veryDeep": 28.0}
BAND_LEVELS = {
    "fairLight": ["veryFair", "fair", "light", "lightMedium"],
    "medium": ["medium", "mediumDeep"],
    "deep": ["deep", "veryDeep"],
    "veryDeep": ["extraDeep", "ultraDeep"],
}
# ToneProfile's provisional reference curve (ToneProfileConfiguration.referenceAnchors):
# lightness, hue in degrees, saturation C*/(L*+16).
REFERENCE_ANCHORS = [(85, 45, 0.16), (75, 50, 0.24), (65, 54, 0.30), (50, 57, 0.33), (35, 57, 0.32), (20, 57, 0.28)]


def typical_skin(l):
    pts = sorted(REFERENCE_ANCHORS)
    if l <= pts[0][0]:
        hue, sat = pts[0][1], pts[0][2]
    elif l >= pts[-1][0]:
        hue, sat = pts[-1][1], pts[-1][2]
    else:
        for (l0, h0, s0), (l1, h1, s1) in zip(pts, pts[1:]):
            if l0 <= l < l1:
                f = (l - l0) / (l1 - l0)
                hue, sat = h0 + f * (h1 - h0), s0 + f * (s1 - s0)
                break
    return lab_from_lch(l, sat * (l + 16), hue)


def skin_variants(l):
    """Typical skin at this depth plus cooler, warmer, softer and more saturated versions."""
    base = lch_from_lab(*typical_skin(l))
    out = [lab_from_lch(*base)]
    for dh in (-8, 8):
        out.append(lab_from_lch(base[0], base[1], base[2] + dh))
    for k in (0.8, 1.25):
        out.append(lab_from_lch(base[0], base[1] * k, base[2]))
    return out


# --------------------------------------------------------------------------------------------
# 6. Makeup by depth band
# --------------------------------------------------------------------------------------------
# The season sets hue (temperature) and clarity (chroma); the depth band sets how deep and how
# pigmented the colour must be to show. Depth never changes the season, only the rung.

MAKEUP = dict(
    warmShiftDegrees=[0, 3, 9, 12],   # warm lip and blush hues turn this far toward red per unit of T
    chromaRate=0.35,
    roles={
        # hue: cool pole, neutral, warm pole. lightness: one anchor per band, minus perValue x V.
        "lips.natural": dict(hue=(12, 28, 46), l=[66, 55, 42, 31], perValue=3, chroma=20, rate=0.30,
                             boost=[1.0, 1.05, 1.2, 1.3], floor=[0, 0, 23, 25], cap=0.60, warmShift=True,
                             minDeltaE=[8, 8, 8, 8]),
        "lips.everyday": dict(hue=(352, 12, 36), l=[59, 51, 41, 29], perValue=5, chroma=36, rate=0.35,
                              boost=[1.0, 1.05, 1.2, 1.3], cap=0.80, warmShift=True, minDeltaE=[10, 10, 11, 12]),
        "lips.statement": dict(hue=(5, 22, 40), l=[48, 45, 42, 39], perValue=5, chroma=60, rate=0.40,
                               boost=[1.0, 1.05, 1.12, 1.18], cap=0.95, warmShift=True, minDeltaE=[16, 16, 16, 16]),
        "lips.deep": dict(hue=(345, 8, 32), l=[36, 32, 26, 20], perValue=4, chroma=34, rate=0.30,
                          boost=[1.0, 1.05, 1.15, 1.2], cap=0.85, warmShift=True, minDeltaE=[16, 16, 14, 12]),
        "blush.everyday": dict(hue=(355, 14, 42), l=[74, 61, 44, 35], perValue=4, chroma=28, rate=0.35,
                               boost=[1.0, 1.2, 1.6, 1.9], floor=[0, 24, 34, 42], cap=0.85, warmShift=True,
                               minDeltaE=[8, 10, 12, 13]),
        "blush.bolder": dict(hue=(348, 10, 36), l=[68, 56, 40, 31], perValue=4, chroma=34, rate=0.35,
                             boost=[1.0, 1.2, 1.55, 1.8], floor=[0, 28, 38, 46], cap=0.90, warmShift=True,
                             minDeltaE=[10, 12, 13, 14]),
        "eyes.lid": dict(hue=(335, 30, 75), l=[86, 76, 60, 48], perValue=0, chroma=11, rate=0.30,
                         boost=[1.0, 1.3, 1.9, 2.3], cap=0.60, warmShift=False, minDeltaE=[5, 5, 6, 8]),
        "eyes.shadow": dict(hue=(320, 350, 40), l=[62, 50, 34, 22], perValue=3, chroma=22, rate=0.30,
                            boost=[1.0, 1.1, 1.4, 1.7], cap=0.80, warmShift=False, minDeltaE=[10, 10, 10, 9]),
        "eyes.definer": dict(hue=(285, 330, 55), l=[34, 26, 18, 12], perValue=0, chroma=12, rate=0.0,
                             boost=[1.0, 1.0, 1.0, 1.0], cap=0.60, warmShift=False, minDeltaE=[14, 14, 12, 10]),
    },
    popLightness=[58, 52, 46, 42], popPerValue=3, popChroma=46, popRate=0.5, popBoost=[1.0, 1.1, 1.2, 1.3],
    linerMaxLightness=[30, 26, 16, 10],
    colourLinerLightness=[38, 38, 44, 48],
    colourLinerChromaCap=60,
)
MAKEUP_ORDER = {"lips": ["natural", "everyday", "statement", "deep"], "blush": ["everyday", "bolder"],
                "eyes": ["lid", "shadow", "definer", "colour"], "liner": ["everyday", "colour"]}


ADJUSTED_ROLES = {}


def makeup_hue(poles, t):
    cool, neutral, warm = poles
    p = clamp(t, -1, 1)
    return lerp_hue(neutral, warm, p) if p >= 0 else lerp_hue(neutral, cool, -p)


def visible(sw, skins, minimum):
    return min(delta_e00(sw.lab, s) for s in skins) >= minimum


def make_visible(l, c, h, cap_fraction, skins, minimum, soft):
    """Moves a makeup colour until it is clear of the skin, keeping the season's character:
    soft seasons turn the hue first, then the lightness, then the chroma; others add chroma first."""
    skin_l = skins[0][0]
    skin_h = lch_from_lab(*skins[0])[2]

    def build(l_, c_, h_):
        return Swatch(l_, min(c_, cap_fraction * max_chroma(clamp(l_, 1, 99), h_)), h_)

    sw = build(l, c, h)
    if visible(sw, skins, minimum):
        return sw, 0
    direction = -1 if (((h - skin_h + 180) % 360) - 180) < 0 else 1
    away = 1 if l >= skin_l else -1
    steps = []
    hue_steps = [(0, 0, direction * d) for d in (3, 6, 9, 12, 15)]
    l_steps = [(away * d, 0, 0) for d in (2, 4, 6, 8)]
    c_steps = [(0, d, 0) for d in (4, 8, 12, 16, 20, 26)]
    order = (hue_steps, l_steps, c_steps) if soft else (c_steps, l_steps, hue_steps)
    base = (0, 0, 0)
    n = 0
    for group in order:
        last = base
        for dl, dc, dh in group:
            n += 1
            cand = build(l + base[0] + dl, c + base[1] + dc, h + base[2] + dh)
            last = (base[0] + dl, base[1] + dc, base[2] + dh)
            if visible(cand, skins, minimum):
                return cand, n
        base = last
    raise RuntimeError("makeup colour cannot be made visible at L %.0f C %.0f h %.0f" % (l, c, h))


def makeup_for(season, deep_neutral, jewel_hue):
    t, v, c = season["t"], season["v"], season["c"]
    soft = c < 0
    out = {g: {b: [] for b in BANDS} for g in MAKEUP_ORDER}
    adjusted = 0
    for bi, band in enumerate(BANDS):
        skins = skin_variants(BAND_ANCHOR_L[band])
        shift = max(t, 0) * MAKEUP["warmShiftDegrees"][bi]
        made = {}
        for role, r in MAKEUP["roles"].items():
            h = makeup_hue(r["hue"], t) - (shift if r["warmShift"] else 0)
            l = r["l"][bi] - r["perValue"] * v
            chroma = r["chroma"] * math.exp(r["rate"] * c) * r["boost"][bi]
            chroma = max(chroma, r.get("floor", [0, 0, 0, 0])[bi])
            sw, n = make_visible(l, chroma, h, r["cap"], skins, r["minDeltaE"][bi], soft)
            adjusted += 1 if n else 0
            if n:
                ADJUSTED_ROLES[(role, band)] = ADJUSTED_ROLES.get((role, band), 0) + 1
            made[role] = sw
        # A colour pop for the eyes in the season's jewel hue.
        pl = MAKEUP["popLightness"][bi] - MAKEUP["popPerValue"] * v
        pc = MAKEUP["popChroma"] * math.exp(MAKEUP["popRate"] * c) * MAKEUP["popBoost"][bi]
        made["eyes.colour"], n = make_visible(pl, pc, jewel_hue, 0.95, skins, 14, soft)
        # Liner: the season's deepest neutral, never lighter than the band allows.
        limit = [14, 14, 12, 10][bi]
        if deep_neutral.target[0] <= MAKEUP["linerMaxLightness"][bi] and visible(deep_neutral, skins, limit):
            made["liner.everyday"] = deep_neutral
        else:
            ll = min(deep_neutral.target[0], MAKEUP["linerMaxLightness"][bi])
            made["liner.everyday"], n = make_visible(ll, max(deep_neutral.target[1], 2), deep_neutral.target[2], 0.9,
                                                     skins, limit, False)
        cl = MAKEUP["colourLinerLightness"][bi]
        made["liner.colour"], n = make_visible(cl, MAKEUP["colourLinerChromaCap"], jewel_hue, 0.95, skins, 14, False)
        for group, roles in MAKEUP_ORDER.items():
            for role in roles:
                out[group][band].append((role, made[group + "." + role]))
    return out, adjusted


# --------------------------------------------------------------------------------------------
# 7. Drapes
# --------------------------------------------------------------------------------------------
# Every comparison changes one property only, is built around the person's own depth and stays
# clear of her skin. Drapes are generated here for the four band anchors; the app should build
# them from the same recipe at the person's exact skin L*.

DRAPE = dict(
    personalMid=dict(mid=55.0, follow=0.25),      # M = 55 + 0.25 (skin L* - 55)
    guard=7.0,                                    # no drape within 7 L* of the skin
    lightness=[14.0, 93.0],
    skinClearance=12.0,                           # minimum CIEDE2000 from the skin
    minOptionDeltaE=10.0,                         # between any two options shown together
    chromaRoundMinDeltaE=7.0, chromaRoundMinChromaStep=14.0,
    valueStep=25.0, valueHalfStep=15.0, chromaLevelStep=16.0,
    valueGamutShare=0.70, valueChromaCap=45.0,
    chromaFractions=dict(soft=0.28, bitSofter=0.42, middle=0.60, bitBrighter=0.85, bright=1.00),
    chromaCap=78.0, softChromaFloor=14.0,
    poles=dict(warmHue=40, coolHue=356, chroma=56, lightnessOffset=-3, lightnessRange=[44, 56]),
    strength=dict(hues=dict(coolPole=194, coolStrong=180, coolLean=164, balanced=146, warmLean=126, warmStrong=112,
                            warmPole=98),
                  lightnessOffset=6, lightnessRange=[54, 66], gamutShare=0.92, chromaCap=40),
    tiebreak=dict(warmHue=58, coolHue=348, chroma=66, lightnessOffset=8, lightnessRange=[56, 68]),
    valueHues=dict(triad=dict(cool=282, balanced=312, warm=145), refine=dict(cool=172, balanced=205, warm=338)),
    chromaHueCandidates=dict(cool=[352, 305, 165, 282], balanced=[322, 148, 282, 352], warm=[128, 338, 110, 185]),
    chromaSecondFamilyMinHueApart=40.0, chromaSecondFamilyMinRoom=50.0,
    olive=dict(clear=(52, 62), softened=(30, 88), lightnessOffset=10),
    suits=dict(lightnessOffsets=[22, -3, -22], chromaCap=70,
               gamutShare=dict(soft=0.45, mid=0.65, clear=0.90),
               hues=dict(warm=[188, 38, 150], cool=[265, 5, 318], balanced=[200, 22, 300])),
    temperatureSideFrom=0.2,                      # e.T >= +0.2 warm, <= -0.2 cool, else balanced
    valueLevelFrom=0.4,                           # e.V <= -0.4 lighter, >= +0.4 deeper, else middle
)


def personal_mid(skin_l):
    pm = DRAPE["personalMid"]
    return pm["mid"] + pm["follow"] * (skin_l - pm["mid"])


def guard(l, skin_l):
    """Keeps a drape at least `guard` L* from the skin: pushed to the same side it was on, or to the
    other side when that would leave the usable lightness range."""
    g = DRAPE["guard"]
    lo, hi = DRAPE["lightness"]
    if abs(l - skin_l) < g:
        up = l >= skin_l
        if up and skin_l + g > hi:
            up = False
        elif not up and skin_l - g < lo:
            up = True
        l = skin_l + g if up else skin_l - g
    return clamp(l, lo, hi)


def clear_of_skin(l, c, h, skin, cap=1.0):
    """The drape at (l, c, h), moved in lightness away from the skin until it is clear of it."""
    skin_l = skin[0]
    lo, hi = DRAPE["lightness"]
    away = 1 if l >= skin_l else -1
    for step in range(0, 9):
        sw = Swatch(clamp(l + away * 2 * step, lo, hi), c, h, cap)
        if delta_e00(sw.lab, skin) >= DRAPE["skinClearance"]:
            return sw
    return sw


def strength_hue(key):
    return DRAPE["strength"]["hues"][key]


STRENGTH_STEPS = [("coolPole", -1.0), ("coolStrong", -0.7), ("coolLean", -0.4), ("balanced", 0.0),
                  ("warmLean", 0.4), ("warmStrong", 0.7), ("warmPole", 1.0)]
VALUE_LEVELS = [("lighter", 1.0), ("bitLighter", 0.6), ("middle", 0.0), ("bitDeeper", -0.6), ("deeper", -1.0)]
CHROMA_LEVELS = ["soft", "bitSofter", "middle", "bitBrighter", "bright"]


def chroma_hues(side, l, skin):
    """Candidate hue families for a soft-or-bright round at lightness l, best first: the most chroma
    sRGB can show there, skipping hues within 50 degrees of the skin's own hue."""
    skin_h = lch_from_lab(*skin)[2]
    cands = [h for h in DRAPE["chromaHueCandidates"][side] if hue_distance(h, skin_h) >= 50]
    ranked = sorted(cands, key=lambda h: -min(max_chroma(l, h), DRAPE["chromaCap"]))
    first = ranked[0]
    apart = DRAPE["chromaSecondFamilyMinHueApart"]
    room = DRAPE["chromaSecondFamilyMinRoom"]
    # A second colour family when one has room in sRGB at this lightness; otherwise the first again.
    second = next((h for h in ranked[1:] if hue_distance(h, first) >= apart and max_chroma(l, h) >= room), first)
    return [first, second]


def value_level_l(level_share, skin_l):
    step = DRAPE["valueStep"] if abs(level_share) == 1.0 else DRAPE["valueHalfStep"]
    m = personal_mid(skin_l)
    return guard(m + (step if level_share > 0 else -step if level_share < 0 else 0), skin_l)


def drape_sets(band):
    skin_l = BAND_ANCHOR_L[band]
    skin = typical_skin(skin_l)
    m = personal_mid(skin_l)
    out = {}

    # Opener: three suits per temperature side and chroma level, lighter to deeper.
    suits = {}
    for side, hues in DRAPE["suits"]["hues"].items():
        suits[side] = {}
        for level, share in DRAPE["suits"]["gamutShare"].items():
            namer = Namer()
            row = []
            for i, (off, h) in enumerate(zip(DRAPE["suits"]["lightnessOffsets"], hues)):
                l = guard(m + off, skin_l)
                c = min(share * max_chroma(l, h), DRAPE["suits"]["chromaCap"])
                sw = clear_of_skin(l, c, h, skin)
                row.append(colour_json(namer.name(sw), sw, id="opener.suit.%d" % (i + 1)))
            suits[side][level] = row
    out["opener.suits"] = suits

    # Metals: the same three for everyone. A metal that would sit on her skin (rose gold on medium
    # skin is nearly the skin's own colour) is moved in lightness until it is clear of it.
    row = []
    for key in ("yellowGold", "silver", "roseGold"):
        mdef = METALS[key]
        sw = clear_of_skin(mdef["lch"][0], mdef["lch"][1], mdef["lch"][2], skin)
        shift = sw.target[0] - mdef["lch"][0]
        hl = Swatch(min(mdef["highlight"][0] + shift, 97), mdef["highlight"][1], mdef["highlight"][2])
        row.append(colour_json(mdef["name"], sw, id="metal." + key, side=mdef["side"], finish=mdef["finish"],
                               highlightHex=hl.hex, lightnessShift=round(shift, 1)))
    out["metals"] = row

    # Warm or cool: the two poles in red, one lightness, one chroma.
    p = DRAPE["poles"]
    l = guard(clamp(m + p["lightnessOffset"], *p["lightnessRange"]), skin_l)
    namer = Namer()
    c = min(p["chroma"], 0.97 * max_chroma(l, p["warmHue"]), 0.97 * max_chroma(l, p["coolHue"]))
    warm = clear_of_skin(l, c, p["warmHue"], skin)
    cool = clear_of_skin(l, c, p["coolHue"], skin)
    out["temp.poles"] = [colour_json(namer.name(warm), warm, id="temp.poles.warm"),
                         colour_json(namer.name(cool), cool, id="temp.poles.cool")]

    # How warm, how cool: a green ladder, one lightness, one chroma, hue only.
    s = DRAPE["strength"]
    l = guard(clamp(m + s["lightnessOffset"], *s["lightnessRange"]), skin_l)
    c = min(min(s["gamutShare"] * max_chroma(l, strength_hue(k)) for k, _ in STRENGTH_STEPS), s["chromaCap"])
    namer = Namer()
    ladder = []
    for key, t in STRENGTH_STEPS:
        sw = Swatch(l, c, strength_hue(key))
        ladder.append(colour_json(namer.name(sw), sw, id="temp.strength." + key, temperature=t))
    out["temp.strength"] = ladder

    # Second look: the two extremes.
    tb = DRAPE["tiebreak"]
    l = guard(clamp(m + tb["lightnessOffset"], *tb["lightnessRange"]), skin_l)
    namer = Namer()
    c = min(tb["chroma"], 0.97 * max_chroma(l, tb["warmHue"]), 0.97 * max_chroma(l, tb["coolHue"]))
    warm = clear_of_skin(l, c, tb["warmHue"], skin)
    cool = clear_of_skin(l, c, tb["coolHue"], skin)
    out["temp.tiebreak"] = [colour_json(namer.name(warm), warm, id="temp.tiebreak.warm"),
                            colour_json(namer.name(cool), cool, id="temp.tiebreak.cool")]

    # Lighter or deeper: one hue, five lightness levels around her personal mid.
    for rid in ("triad", "refine"):
        by_side = {}
        for side, h in DRAPE["valueHues"][rid].items():
            namer = Namer()
            row = []
            for key, share in VALUE_LEVELS:
                if rid == "triad" and key not in ("lighter", "middle", "deeper"):
                    continue
                l = value_level_l(share, skin_l)
                c = min(DRAPE["valueGamutShare"] * max_chroma(l, h), DRAPE["valueChromaCap"])
                sw = clear_of_skin(l, c, h, skin)
                row.append(colour_json(namer.name(sw), sw, id="value.%s.%s" % (rid, key)))
            by_side[side] = row
        out["value." + rid] = by_side

    # Soft or bright: one hue, one lightness, five chroma levels. The lightness is the level she
    # chose in the value rounds; the hue is the family with the most room at that lightness.
    for idx, rid in enumerate(("triad", "refine")):
        by_side = {}
        for side in ("cool", "balanced", "warm"):
            by_level = {}
            for level, off in (("lighter", DRAPE["chromaLevelStep"]), ("middle", 0.0), ("deeper", -DRAPE["chromaLevelStep"])):
                l = guard(m + off, skin_l)
                h = chroma_hues(side, l, skin)[idx]
                avail = min(max_chroma(l, h), DRAPE["chromaCap"])
                namer = Namer()
                row = []
                for key in CHROMA_LEVELS:
                    c = DRAPE["chromaFractions"][key] * avail
                    if key == "soft":
                        c = max(c, DRAPE["softChromaFloor"])
                    sw = Swatch(l, c, h)
                    row.append(colour_json(namer.name(sw), sw, id="chroma.%s.%s" % (rid, key)))
                by_level[level] = row
            by_side[side] = by_level
        out["chroma." + rid] = by_side

    # Olive check: the same warmth, clear against softened and greened.
    o = DRAPE["olive"]
    l = guard(m + o["lightnessOffset"], skin_l)
    namer = Namer()
    clear = clear_of_skin(l, o["clear"][0], o["clear"][1], skin)
    soft = clear_of_skin(l, o["softened"][0], o["softened"][1], skin)
    out["olive"] = [colour_json(namer.name(clear), clear, id="olive.clear"),
                    colour_json(namer.name(soft), soft, id="olive.softened")]
    return out


# Fixed colours: the opener's clashes and the metal drapes.
CLASHES = {
    "electricFuchsia": dict(lch=(54, 200, 350), cap=0.97, traits="cool and loud",
                            line="This fuchsia is cool and loud: watch whether it arrives before you do."),
    "greyedLilac": dict(lch=(74, 14, 308), cap=1.0, traits="cool and greyed",
                        line="This lilac is cool and greyed: watch whether it sits on top of your skin."),
    "tangerine": dict(lch=(66, 200, 60), cap=0.97, traits="warm and loud",
                      line="This tangerine is warm and loud: watch whether it takes the attention from your face."),
    "mustardKhaki": dict(lch=(61, 41, 90), cap=1.0, traits="warm and muted",
                         line="This mustard is warm and muted: watch whether it goes flat here."),
    "acidLime": dict(lch=(84, 200, 115), cap=0.97, traits="loud and sharp",
                     line="This lime is loud and sharp: watch whether it shouts over you."),
}
CLASH_RULES = [
    dict(when="the photo's family is olive", variant="calledShot", clashes=["tangerine"], suits="balanced"),
    dict(when="warm side (pT >= +0.4) and pC < +0.2", variant="calledShot", clashes=["electricFuchsia"], suits="warm"),
    dict(when="warm side (pT >= +0.4) and pC >= +0.2", variant="calledShot", clashes=["greyedLilac"], suits="warm"),
    dict(when="cool side (pT <= -0.4) and pC < +0.2", variant="calledShot", clashes=["tangerine"], suits="cool"),
    dict(when="cool side (pT <= -0.4) and pC >= +0.2", variant="calledShot", clashes=["mustardKhaki"], suits="cool"),
    dict(when="balanced (|pT| < 0.4) and pC <= -0.4", variant="calledShot", clashes=["acidLime"], suits="balanced"),
    dict(when="otherwise: balanced, or the undertone is not stated", variant="twoExtremes",
         clashes=["tangerine", "electricFuchsia"], suits="balanced"),
]


# --------------------------------------------------------------------------------------------
# 8. Decision parameters
# --------------------------------------------------------------------------------------------

def vote(axis, value, weight):
    return {"axis": axis, "value": value, "weight": weight}


DECISION = dict(
    axes=["temperature", "value", "chroma"],
    axisWeights=dict(dominant=1.4, secondary=1.0, third=0.7),
    fullEvidenceWeight=2.0,
    prior=dict(
        temperatureByFamily=dict(cool=-0.8, neutralCool=-0.4, neutral=0.0, neutralWarm=0.4, warm=0.8, olive=None),
        slightOliveFactor=0.5,
        chromaScale=0.8, chromaLimit=0.8,
        value=None,           # the photo never reads light or deep
        contrast=None,        # contrast is not an input to the season at all (see the spec, section 4.2)
        fillWeight=0.35,
        tieWindow=0.02,
        retire=dict(onClashPreferred=True, axisGap=1.0, axesNeeded=2, minAxisEvidence=1.5),
        photoOnlyConfidenceCap=0.35,
    ),
    secondLook=dict(roundId="temp.tiebreak",
                    when=["temp.poles answered can't tell",
                          "temp.poles and temp.strength picked opposite sides",
                          "gold or silver picked the side opposite to temp.poles"]),
    oliveCheck=dict(roundId="olive", when="profile.oliveLean is slight or olive, the undertone is stated and the prior is not retired",
                    votes=[], effect="sets the palette's olive variant only"),
    faceOff=dict(maxPairs=3, winsNeeded=2, minDeltaE=10.0,
                 earlyStop=dict(afterPairs=1, leaderWonPair=True, minMarginTimesEvidence=0.5)),
    confidence=dict(base=0.20, evidence=0.15, marginForLeader=0.25, marginAgainstLeader=-0.10,
                    faceOff=dict(leaderTwoNil=0.30, leaderConfirmedEarly=0.30, leaderTwoOne=0.18,
                                 challengerTwoNil=0.15, challengerTwoOne=0.08, tie=0.0),
                    perCantTell=-0.05, maxCantTell=4, secondLookNeeded=-0.05, poorFitCap=0.60, poorFitDistance=0.60,
                    floor=0.15, cap=0.90,
                    words=[dict(atLeast=0.75, say="a clear match"), dict(atLeast=0.55, say="a strong lean"),
                           dict(atLeast=0.0, say="a close call")]),
    leanNote=dict(axisGap=0.6),
    finalTieBreak="the order of the seasons array (Season.allCases)",
)

TIMING = dict(capeAtStartSeconds=1.5, capeBetweenRoundsSeconds=0.3, flipSeconds=0.6, lookSeconds=2.4,
              clashHoldSeconds=4.0, pickSecondsAssumed=6.0, revealCascadeSecondsPerColour=0.5,
              revealCascadeColours=6, revealSecondsAssumed=15.0)

CUE = ("Look at your face, not the fabric: under your eyes, your jawline, how even your skin looks, "
       "the whites of your eyes, and whether the colour arrives before you do.")

ROUNDS = [
    dict(id="opener", dimension="overall", question="Watch what colour can do.",
         teaches="What a clash looks like next to colours that sit with you, so every later round has a reference.",
         flips="4 (called shot) or 5 (two extremes)", pick="optional",
         options="one clash (or the two extremes), then three suits, lighter to deeper",
         branches=dict(default=[dict(option="opener.clash.<key>", votes=[], effect="retires the photo prior for the session"),
                                dict(option="opener.suit.1", votes=[]), dict(option="opener.suit.2", votes=[]),
                                dict(option="opener.suit.3", votes=[])]),
         cantTell=[]),
    dict(id="metals", dimension="metal", question="Are you a gold girl or a silver girl?",
         teaches="Which metal melts into your skin and which sits on top of it: a first, light reading of warm or cool.",
         flips="3", pick="yes",
         branches=dict(default=[dict(option="metal.yellowGold", votes=[vote("temperature", 0.7, 0.5)]),
                                dict(option="metal.silver", votes=[vote("temperature", -0.7, 0.5)]),
                                dict(option="metal.roseGold", votes=[vote("temperature", 0.0, 0.25)])]),
         cantTell=[vote("temperature", 0.0, 0.25)], cantTellLabel="Both look good"),
    dict(id="temp.poles", dimension="undertone", question="Warm or cool?",
         teaches="Whether yellow-based or blue-based colour makes your skin look clearest and most even.",
         flips="2", pick="yes",
         branches=dict(default=[dict(option="temp.poles.warm", votes=[vote("temperature", 0.7, 1.0)]),
                                dict(option="temp.poles.cool", votes=[vote("temperature", -0.7, 1.0)])]),
         cantTell=[vote("temperature", 0.0, 0.5)]),
    dict(id="temp.strength", dimension="undertone", question="How warm? / How cool? / Which way do you lean?",
         teaches="Whether you are fully warm or cool, or lean that way: the same question in a second colour family.",
         flips="3", pick="yes",
         branches=dict(
             afterWarm=[dict(option="temp.strength.coolLean", votes=[vote("temperature", -0.4, 1.25)]),
                        dict(option="temp.strength.warmLean", votes=[vote("temperature", 0.4, 1.25)]),
                        dict(option="temp.strength.warmPole", votes=[vote("temperature", 1.0, 1.25)])],
             afterCool=[dict(option="temp.strength.warmLean", votes=[vote("temperature", 0.4, 1.25)]),
                        dict(option="temp.strength.coolLean", votes=[vote("temperature", -0.4, 1.25)]),
                        dict(option="temp.strength.coolPole", votes=[vote("temperature", -1.0, 1.25)])],
             afterCantTell=[dict(option="temp.strength.coolStrong", votes=[vote("temperature", -0.7, 1.25)]),
                            dict(option="temp.strength.balanced", votes=[vote("temperature", 0.0, 1.25)]),
                            dict(option="temp.strength.warmStrong", votes=[vote("temperature", 0.7, 1.25)])]),
         cantTell=[]),
    dict(id="temp.tiebreak", dimension="undertone", question="One more look: which is kinder to your face?",
         teaches="Your warm-or-cool answers pulled in different directions, so here are the two extremes.",
         flips="2", pick="yes", conditional=True,
         branches=dict(default=[dict(option="temp.tiebreak.warm", votes=[vote("temperature", 1.0, 1.0)]),
                                dict(option="temp.tiebreak.cool", votes=[vote("temperature", -1.0, 1.0)])]),
         cantTell=[]),
    dict(id="value.triad", dimension="depth", question="Lighter or deeper?",
         teaches="Whether lighter colours light your face or float in front of it, and whether deeper colours enrich you or weigh on you, judged around your own depth.",
         flips="3", pick="yes",
         branches=dict(default=[dict(option="value.triad.lighter", votes=[vote("value", -1.0, 1.0)]),
                                dict(option="value.triad.middle", votes=[vote("value", 0.0, 1.0)]),
                                dict(option="value.triad.deeper", votes=[vote("value", 1.0, 1.0)])]),
         cantTell=[vote("value", 0.0, 0.5)]),
    dict(id="value.refine", dimension="depth", question="And between these two?",
         teaches="Whether light or deep is your main trait or only a lean, checked in a second colour family.",
         flips="2", pick="yes",
         branches=dict(
             afterLighter=[dict(option="value.refine.lighter", votes=[vote("value", -1.0, 1.0)]),
                           dict(option="value.refine.middle", votes=[vote("value", -0.2, 1.0)])],
             afterMiddle=[dict(option="value.refine.bitLighter", votes=[vote("value", -0.6, 1.0)]),
                          dict(option="value.refine.bitDeeper", votes=[vote("value", 0.6, 1.0)])],
             afterDeeper=[dict(option="value.refine.middle", votes=[vote("value", 0.2, 1.0)]),
                          dict(option="value.refine.deeper", votes=[vote("value", 1.0, 1.0)])]),
         cantTell="the midpoint of the two options at weight 0.5",
         cantTellByBranch=dict(afterLighter=[vote("value", -0.6, 0.5)], afterMiddle=[vote("value", 0.0, 0.5)],
                               afterDeeper=[vote("value", 0.6, 0.5)])),
    dict(id="chroma.triad", dimension="chroma", question="Soft or bright?",
         teaches="Whether blended colour looks effortless on you or faded, and whether clear colour makes your eyes stand out or shouts over you.",
         flips="3", pick="yes",
         branches=dict(default=[dict(option="chroma.triad.soft", votes=[vote("chroma", -1.0, 1.0)]),
                                dict(option="chroma.triad.middle", votes=[vote("chroma", 0.0, 1.0)]),
                                dict(option="chroma.triad.bright", votes=[vote("chroma", 1.0, 1.0)])]),
         cantTell=[vote("chroma", 0.0, 0.5)]),
    dict(id="chroma.refine", dimension="chroma", question="And between these two?",
         teaches="Whether soft or bright is your main trait or only a lean, checked in a second colour family.",
         flips="2", pick="yes",
         branches=dict(
             afterSoft=[dict(option="chroma.refine.soft", votes=[vote("chroma", -1.0, 1.0)]),
                        dict(option="chroma.refine.middle", votes=[vote("chroma", -0.2, 1.0)])],
             afterMiddle=[dict(option="chroma.refine.bitSofter", votes=[vote("chroma", -0.6, 1.0)]),
                          dict(option="chroma.refine.bitBrighter", votes=[vote("chroma", 0.6, 1.0)])],
             afterBright=[dict(option="chroma.refine.middle", votes=[vote("chroma", 0.2, 1.0)]),
                          dict(option="chroma.refine.bright", votes=[vote("chroma", 1.0, 1.0)])]),
         cantTell="the midpoint of the two options at weight 0.5",
         cantTellByBranch=dict(afterSoft=[vote("chroma", -0.6, 0.5)], afterMiddle=[vote("chroma", 0.0, 0.5)],
                               afterBright=[vote("chroma", 0.6, 0.5)])),
    dict(id="olive", dimension="undertone", question="Clear or softened?",
         teaches="Whether a clear warm colour or its softened, greener version sits better with you. It shapes your palette, not your season.",
         flips="2", pick="yes", conditional=True,
         branches=dict(default=[dict(option="olive.clear", votes=[], effect="olive variant off"),
                                dict(option="olive.softened", votes=[], effect="olive variant on")]),
         cantTell=[]),
    dict(id="faceoff", dimension="faceOff", question="It's between these two.",
         teaches="Your two closest seasons in their own colours, one pair at a time: best of three.",
         flips="2, 4 or 6", pick="yes", roundIds=["faceoff.1", "faceoff.2", "faceoff.3"],
         branches=dict(default=[dict(option="faceoff.<n>.<leaderSeasonId>", votes=[], effect="one pair to the leader"),
                                dict(option="faceoff.<n>.<challengerSeasonId>", votes=[], effect="one pair to the challenger")]),
         cantTell=[]),
]

# Face-off pairs are drawn from three groups so the three looks differ in hue.
# Each pair is the same role in both seasons (a matched comparison), never two unrelated colours.
FACEOFF_GROUPS = [["red", "pink", "accent.pop"], ["green", "teal", "blue", "purple"],
                  ["yellow", "earth", "neutral.mid"]]
FACEOFF_EXAGGERATION = [0.25, 0.5, 0.75, 1.0, 1.5, 2.0]

OLIVE_VARIANT = dict(
    appliesTo="any season, when the olive check chose 'softened' (or was skipped and the photo's family is olive)",
    warmHueBand=[40, 95], chromaFactor=0.85,
    hueShift=[dict(fromHue=40, toHue=70, degrees=-8, toward="brick"), dict(fromHue=70, toHue=95, degrees=10, toward="ochre")],
    addToSkip=dict(name="bright orange", lch=[66, 80, 58]),
    makeup=dict(maxHue=40, chromaFactor=0.9),
)

PERSONALISATION = dict(
    paletteDepthNudge=dict(perSkinL=0.2, referenceSkinL=60.0, min=-7.0, max=5.0,
                           appliesTo=["core", "accents"], neverMoves=["light neutral", "deep neutral", "skip"]),
    tonalTag=dict(maxDeltaEFromSkin=12.0, note="tonal on you: lovely away from the face, or with one of your accents near it"),
    leadWithFurthestFromSkinBelowL=44.0,
    makeupInterpolation="linear in confirmed skin L* between the band anchors; clamp beyond the end anchors",
    lipAnchor=dict(role="lips.natural", rule="when lips were measured: the mean of the band value and (lower lip L* + 4)"),
    twoToneLips="keep ToneProfile's two-tone note; suggest an opaque formula with a liner in the deeper shade of the same family",
)


# --------------------------------------------------------------------------------------------
# 9. Build everything
# --------------------------------------------------------------------------------------------

def build_season(season):
    sid = season["id"]
    t, v, c = season["t"], season["v"], season["c"]
    namer = Namer()
    for key in sorted({k for group in SEASON_METALS[sid].values() if isinstance(group, list) for k in group}):
        m = METALS[key]
        namer.reserve(m["name"], Swatch(*m["lch"]).hex)

    core = [(slot["id"], core_swatch(slot["id"], t, v, c)) for slot in SLOTS]
    neutrals = neutral_swatches(season)
    accents = accent_swatches(season)

    # Accents must be told apart from the core colours and from each other.
    placed = [sw for _, sw in core] + [sw for _, sw in neutrals]
    fixed_accents = []
    for role, slot, sw in accents:
        if min(delta_e00(sw.lab, o.lab) for o in placed) < 7:
            l0, c0, h0 = sw.target
            sign = 1 if t > 0 else -1
            for dl, dh in ((4, 0), (-4, 0), (6, 6 * sign), (-6, 6 * sign), (8, 0), (-8, 0), (8, 10 * sign), (-8, 10 * sign), (12, 0), (-12, 0)):
                cand = Swatch(l0 + dl, c0, h0 + dh, 0.97)
                if min(delta_e00(cand.lab, o.lab) for o in placed) >= 7:
                    sw = cand
                    break
        placed.append(sw)
        fixed_accents.append((role, slot, sw))
    skips = skip_swatches(season, [sw for _, sw in core])

    colours = {
        "neutrals": [colour_json(namer.name(sw), sw, id="neutral." + role) for role, sw in neutrals],
        "core": [colour_json(namer.name(sw), sw, id="core." + slot, slot=slot) for slot, sw in core],
        "accents": [colour_json(namer.name(sw), sw, id="accent." + role, slot=slot) for role, slot, sw in fixed_accents],
        "skip": [colour_json(namer.name(sw), sw, id="skip.%d" % (i + 1), flips=flips) for i, (flips, sw) in enumerate(skips)],
    }

    deep_neutral = dict(neutrals)["deep"]
    jewel_hue = slot_hue(JEWEL_SLOT[season["family"]], t)
    makeup_raw, adjusted = makeup_for(season, deep_neutral, jewel_hue)
    makeup = {}
    for group in MAKEUP_ORDER:
        makeup[group] = {}
        for band in BANDS:
            makeup[group][band] = [colour_json(namer.name(sw), sw, id="%s.%s" % (group, role), role=role)
                                   for role, sw in makeup_raw[group][band]]

    lc, s = value_centre(v), spread(v, c)
    level = "warm" if t >= 0.8 else "neutralWarm" if t > 0 else "cool" if t <= -0.8 else "neutralCool"
    p = hue_position(t)
    nominal_chroma = 44.0 * chroma_factor(c)
    defining = {
        "temperatureLevel": level,
        "huePosition": round(p, 3),
        "warmthRange": [round(p - 0.14, 3), round(p + 0.14, 3)],
        "meanLightnessRange": [round(lc - 4, 1), round(lc + 6, 1)],
        # sRGB clips the most saturated colours, and deep ones sooner, so the floor allows for it.
        "meanChromaRange": [round(nominal_chroma * (0.62 if c >= 0.9 else 0.72 if v >= 0.8 else 0.80), 1), round(nominal_chroma * 1.10, 1)],
        "valueCentre": round(lc, 2), "spread": round(s, 2),
    }
    axis = {"temperature": 0, "value": 1, "chroma": 2}
    idx = RING.index(sid)
    metals = SEASON_METALS[sid]
    return {
        "id": sid, "name": season["name"], "family": season["family"],
        "dominant": season["dominant"], "secondary": season["secondary"],
        "dominantAxis": AXIS_OF_TRAIT[season["dominant"]], "secondaryAxis": AXIS_OF_TRAIT[season["secondary"]],
        "coordinates": {"temperature": t, "value": v, "chroma": c},
        "neighbours": [RING[(idx - 1) % 12], RING[(idx + 1) % 12]], "sister": SISTERS[sid],
        "contrast": season["contrast"], "alsoKnownAs": season["synonyms"],
        "tagline": season["tagline"],
        "description": "%s Think %s, %s, %s and %s, with %s as the brightest accent." % (
            season["description"], colours["core"][0]["name"], colours["core"][3]["name"], colours["core"][5]["name"],
            colours["core"][6]["name"], colours["accents"][1]["name"]),
        "defining": defining,
        "colours": colours,
        "metals": {"best": [metal_json(k) for k in metals["best"]],
                   "alsoWorks": [metal_json(k) for k in metals["alsoWorks"]],
                   "skip": [metal_json(k) for k in metals["skip"]],
                   "note": metals["note"]},
        "makeup": makeup,
    }, adjusted


def role_swatch(role, t, v, c, season):
    """The colour a season wears in a face-off role, at coordinates (t, v, c)."""
    if role in SLOT:
        return core_swatch(role, t, v, c)
    probe = dict(season, t=t, v=v, c=c)
    if role.startswith("accent."):
        return {r: sw for r, _, sw in accent_swatches(probe)}[role.split(".")[1]]
    return dict(neutral_swatches(probe))[role.split(".")[1]]


def build_faceoffs(seasons_by_id):
    out = {}
    min_seen = 999.0
    exaggerated = 0
    ids = [s["id"] for s in SEASONS]
    for i, a in enumerate(ids):
        for b in ids[i + 1:]:
            sa, sb = seasons_by_id[a], seasons_by_id[b]
            ca = (sa["t"], sa["v"], sa["c"])
            cb = (sb["t"], sb["v"], sb["c"])
            pairs = []
            for group in FACEOFF_GROUPS:
                best = None
                for role in group:
                    xa = role_swatch(role, *ca, sa)
                    xb = role_swatch(role, *cb, sb)
                    if not (20 <= xa.l <= 92 and 20 <= xb.l <= 92):
                        continue
                    d = delta_e00(xa.lab, xb.lab)
                    if best is None or d > best[0]:
                        best = (d, role, xa, xb, 0.0)
                if best[0] < DECISION["faceOff"]["minDeltaE"]:
                    # Too alike to judge on a phone: push both along the line between the seasons.
                    core_roles = [r for r in group if r in SLOT]
                    found = None
                    for f in FACEOFF_EXAGGERATION:
                        pa = tuple(clamp(x + f * (x - y), -1.3, 1.3) for x, y in zip(ca, cb))
                        pb = tuple(clamp(y + f * (y - x), -1.3, 1.3) for x, y in zip(ca, cb))
                        cands = []
                        for role in core_roles:
                            xa, xb = core_swatch(role, *pa), core_swatch(role, *pb)
                            if 20 <= xa.l <= 92 and 20 <= xb.l <= 92:
                                cands.append((delta_e00(xa.lab, xb.lab), role, xa, xb, f))
                        if cands and max(cands)[0] >= DECISION["faceOff"]["minDeltaE"]:
                            found = max(cands, key=lambda z: z[0])
                            break
                    if found is None:
                        raise RuntimeError("no face-off pair for %s / %s" % (a, b))
                    best = found
                    exaggerated += 1
                pairs.append(best)
            pairs.sort(key=lambda z: -z[0])
            entry = []
            for n, (d, role, xa, xb, f) in enumerate(pairs, start=1):
                namer = Namer()
                min_seen = min(min_seen, d)
                entry.append({
                    "pair": n, "role": role, "deltaE": round(d, 1), "exaggeration": f,
                    "options": [colour_json(namer.name(xa), xa, id="faceoff.%d.%s" % (n, a), season=a),
                                colour_json(namer.name(xb), xb, id="faceoff.%d.%s" % (n, b), season=b)],
                })
            out[a + "|" + b] = entry
    return out, min_seen, exaggerated


def to_json(node, depth=0):
    """JSON with one colour, vote or short list per line, so the file can be read and diffed."""
    pad = " " * (depth + 1)

    def flat(x):
        return not isinstance(x, (dict, list)) or (isinstance(x, list) and all(not isinstance(i, (dict, list)) for i in x))

    if isinstance(node, dict):
        if not node:
            return "{}"
        if ("hex" in node and "lab" in node) or all(flat(v) for v in node.values()) and len(json.dumps(node)) <= 150:
            return json.dumps(node, ensure_ascii=False)
        items = ["%s%s: %s" % (pad, json.dumps(k), to_json(v, depth + 1)) for k, v in node.items()]
        return "{\n" + ",\n".join(items) + "\n" + " " * depth + "}"
    if isinstance(node, list):
        if flat(node) and len(json.dumps(node)) <= 150:
            return json.dumps(node, ensure_ascii=False)
        return "[\n" + ",\n".join(pad + to_json(v, depth + 1) for v in node) + "\n" + " " * depth + "]"
    return json.dumps(node, ensure_ascii=False)


def main():
    seasons_by_id = {s["id"]: s for s in SEASONS}
    built = []
    total_adjusted = 0
    for season in SEASONS:
        b, adjusted = build_season(season)
        built.append(b)
        total_adjusted += adjusted

    faceoffs, min_faceoff, exaggerated = build_faceoffs(seasons_by_id)

    clashes = {}
    for key, cdef in CLASHES.items():
        sw = Swatch(*cdef["lch"], cdef["cap"])
        name = {"electricFuchsia": "electric fuchsia", "greyedLilac": "greyed lilac", "tangerine": "tangerine",
                "mustardKhaki": "mustard khaki", "acidLime": "acid lime"}[key]
        clashes[key] = colour_json(name, sw, id="opener.clash." + key, key=key, traits=cdef["traits"], line=cdef["line"])
    metal_drapes = [metal_json(k) for k in ("yellowGold", "silver", "roseGold")]
    cape = Swatch(60, 0, 0)

    band_info = {}
    for band in BANDS:
        l = BAND_ANCHOR_L[band]
        skin = typical_skin(l)
        sw = Swatch(*lch_from_lab(*skin))
        band_info[band] = {"anchorSkinL": l, "depthLevels": BAND_LEVELS[band],
                           "personalMid": round(personal_mid(l), 2),
                           "typicalSkin": colour_json("typical skin at this depth (reference only)", sw)}

    drape_band_sets = {band: drape_sets(band) for band in BANDS}

    rounds = []
    for r in ROUNDS:
        entry = dict(r)
        rid = r["id"]
        if rid == "opener":
            entry["clashes"] = clashes
            entry["clashRules"] = CLASH_RULES
            entry["suitsByBand"] = {band: drape_band_sets[band]["opener.suits"] for band in BANDS}
        elif rid == "metals":
            entry["optionsByBand"] = {band: drape_band_sets[band]["metals"] for band in BANDS}
            entry["reference"] = metal_drapes
        elif rid == "faceoff":
            entry["pairsBySeasons"] = "see drapes.faceOffs"
        else:
            entry["optionsByBand"] = {band: drape_band_sets[band][rid] for band in BANDS}
        rounds.append(entry)

    data = {
        "schemaVersion": 1,
        "status": "provisional",
        "generatedBy": "docs/design/generate_season_palettes.py",
        "about": ("Nuanced twelve-season data: season definitions, palettes, metals, makeup by depth band, "
                  "drape rounds and decision parameters. Every colour is derived in CIELAB/LCh (D65) from the "
                  "season's temperature, value and chroma and converted to sRGB; nothing is taken from a "
                  "published swatch set. Every number is provisional and unvalidated."),
        "colourSpace": {"working": "CIELAB / LCh, D65, 2 degree observer", "display": "sRGB (IEC 61966-2-1)",
                        "difference": "CIEDE2000"},
        "axes": {"temperature": "-1 cool ... +1 warm", "value": "-1 light ... +1 deep (which colours harmonise, never how deep the skin is)",
                 "chroma": "-1 soft ... +1 bright"},
        "ring": RING,
        "depthBands": band_info,
        "referenceSkinCurve": [{"lightness": l, "hueDegrees": h, "saturation": s} for l, h, s in REFERENCE_ANCHORS],
        "paletteModel": PALETTE,
        "slots": SLOTS,
        "seasons": built,
        "metalCatalogue": [metal_json(k) for k in METALS],
        "makeupModel": {**{k: v for k, v in MAKEUP.items() if k != "roles"},
                        "roles": {k: {kk: (list(vv) if isinstance(vv, tuple) else vv) for kk, vv in r.items()}
                                  for k, r in MAKEUP["roles"].items()},
                        "order": MAKEUP_ORDER},
        "personalisation": PERSONALISATION,
        "oliveVariant": OLIVE_VARIANT,
        "drapes": {
            "cape": colour_json("neutral grey cape", cape),
            "cue": CUE,
            "timing": TIMING,
            "recipe": DRAPE,
            "strengthSteps": [{"key": k, "temperature": t} for k, t in STRENGTH_STEPS],
            "valueLevels": [{"key": k, "share": s} for k, s in VALUE_LEVELS],
            "chromaLevels": CHROMA_LEVELS,
            "sequence": ["opener", "metals", "temp.poles", "temp.strength", "temp.tiebreak (only when the second look is needed)",
                         "value.triad", "value.refine", "chroma.triad", "chroma.refine",
                         "olive (only with an olive reading)", "faceoff.1", "faceoff.2 and faceoff.3 (until one season has two pairs)"],
            "suitChromaLevel": {"soft": "pC <= -0.4", "clear": "pC >= +0.4", "mid": "otherwise, and always for the two-extremes opener"},
            "branchBy": {"temp.strength": "the temp.poles answer", "value.refine": "the value.triad answer",
                         "chroma.refine": "the chroma.triad answer",
                         "value hue family": "e.T so far: cool <= -0.2, warm >= +0.2, else balanced",
                         "chroma hue family": "the same temperature side; the lightness level follows e.V so far: lighter <= -0.4, deeper >= +0.4, else middle"},
            "reservedChoiceIds": {"cantTell": "<roundId>.cantTell (may vote; see each round's cantTell)",
                                  "skipped": "<roundId>.skipped (answered, no vote; counts as a can't tell for confidence)"},
            "rounds": rounds,
            "faceOffGroups": FACEOFF_GROUPS,
            "faceOffs": faceoffs,
        },
        "decision": DECISION,
        "wording": {
            "bannedInColourNames": BANNED_WORDS,
            "neverAboutAPerson": ["dark", "washed out", "ashy", "lifeless", "dirty", "muddy", "sallow", "dull", "flaw", "drab"],
            "spelling": "colour, grey",
            "traitSynonymsElsewhere": {"Warm": "True", "Cool": "True", "Bright": "Clear", "Soft": "Muted"},
            "note": "Other systems call the Deep seasons by another word; Nuanced always says Deep. See the spec's open questions.",
        },
    }

    with open(OUT, "w", encoding="utf-8") as f:
        f.write(to_json(data))
        f.write("\n")

    print("wrote %s (%d bytes)" % (OUT, os.path.getsize(OUT)))
    print("colours named: %d; furthest from its name anchor: %.1f dE00; modifier fallbacks: %d"
          % (NAME_STATS["count"], NAME_STATS["max_distance"], NAME_STATS["fallbacks"]))
    print("makeup colours moved by the visibility pass: %d of %d" % (total_adjusted, 12 * 4 * len(MAKEUP["roles"])))
    print("  by role and band: " + ", ".join("%s %s x%d" % (r, b, n) for (r, b), n in sorted(ADJUSTED_ROLES.items())))
    print("face-off pairs: %d, smallest dE00 %.1f, exaggerated pairs %d" % (3 * len(faceoffs), min_faceoff, exaggerated))


if __name__ == "__main__":
    main()

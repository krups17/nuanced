import { CORRECTOR_BY_DEPTH } from "./nuances.ts";
import {
  CATEGORIES,
  type Category,
  type Depth,
  type Market,
  MARKETS,
  type NuanceKind,
  PRODUCT_TYPES_BY_CATEGORY,
  type ProductType,
} from "./types.ts";

// A cell is one slice of the catalogue the research call fills in: a category in a market, for a band of
// depths and an undertone group, or around a nuance. Each run refreshes the cells refreshed longest ago.

/** Four bands: the deep end keeps two of its own, so deep and deepest skin are researched separately. */
export const DEPTH_BANDS = {
  light: ["veryFair", "fair", "light"],
  medium: ["lightMedium", "medium", "mediumDeep"],
  deep: ["deep", "veryDeep"],
  deepest: ["extraDeep", "ultraDeep"],
} as const satisfies Record<string, readonly Depth[]>;
export type DepthBand = keyof typeof DEPTH_BANDS;
export const BAND_NAMES = Object.keys(DEPTH_BANDS) as DepthBand[];

/** ToneProfile's undertone families, grouped. Olive is its own group, never folded into warm. */
export const UNDERTONE_GROUPS = {
  cool: ["cool", "neutralCool"],
  neutral: ["neutral"],
  warm: ["neutralWarm", "warm"],
  olive: ["olive"],
} as const;
export type UndertoneGroup = keyof typeof UNDERTONE_GROUPS;
export const UNDERTONE_GROUP_NAMES = Object.keys(UNDERTONE_GROUPS) as UndertoneGroup[];

export interface Cell {
  id: string;
  market: Market;
  category: Category;
  productTypes: ProductType[];
  /** Null when the cell is about a nuance rather than a depth. */
  depthBand: DepthBand | null;
  /** Null when any undertone. */
  undertone: UndertoneGroup | null;
  /** Each product in the answer gets one note per nuance here. */
  nuances: NuanceKind[];
  /** What to look for, in plain words. */
  focus: string;
}

const DEPTH_WORDS: Record<Depth, string> = {
  veryFair: "very fair",
  fair: "fair",
  light: "light",
  lightMedium: "light-medium",
  medium: "medium",
  mediumDeep: "medium-deep",
  deep: "deep",
  veryDeep: "very deep",
  extraDeep: "extra deep",
  ultraDeep: "ultra deep",
};

export function bandWords(band: DepthBand): string {
  const levels = DEPTH_BANDS[band].map((d) => DEPTH_WORDS[d]);
  return `${levels.slice(0, -1).join(", ")}${levels.length > 1 ? " or " : ""}${levels.at(-1)}`;
}

const UNDERTONE_WORDS: Record<UndertoneGroup, string> = {
  cool: "a cool or neutral-cool undertone",
  neutral: "a neutral undertone",
  warm: "a warm or neutral-warm undertone",
  olive: "an olive undertone (greenish or greyish, less red than typical)",
};

function correctorGuidance(band: DepthBand): string {
  return DEPTH_BANDS[band].map((d) => `${DEPTH_WORDS[d]}: ${CORRECTOR_BY_DEPTH[d]}`).join("; ");
}

/** Every cell, in a fixed order. */
export function allCells(): Cell[] {
  const cells: Cell[] = [];
  for (const market of MARKETS) {
    for (const category of CATEGORIES) {
      const productTypes = PRODUCT_TYPES_BY_CATEGORY[category].filter((t) => t !== "colorCorrector");
      for (const band of BAND_NAMES) {
        for (const undertone of UNDERTONE_GROUP_NAMES) {
          cells.push({
            id: `base:${market}:${category}:${band}:${undertone}`,
            market,
            category,
            productTypes,
            depthBand: band,
            undertone,
            nuances: [],
            focus: `Products and the specific shades that suit ${bandWords(band)} skin with ${
              UNDERTONE_WORDS[undertone]
            }.`,
          });
        }
      }
    }
    for (const band of BAND_NAMES) {
      cells.push({
        id: `corrector:${market}:${band}`,
        market,
        category: "foundationConcealer",
        productTypes: ["colorCorrector"],
        depthBand: band,
        undertone: null,
        nuances: ["underEyeDarkness", "darkSpots", "darknessAroundMouth"],
        focus: `Colour correctors for ${
          bandWords(band)
        } skin. Usual starting colours by depth (a rough guide to confirm with wearers, not a rule): ${
          correctorGuidance(band)
        }.`,
      });
      cells.push({
        id: `undereye:${market}:${band}`,
        market,
        category: "foundationConcealer",
        productTypes: ["concealer", "colorCorrector"],
        depthBand: band,
        undertone: null,
        nuances: ["fineLines", "underEyeDarkness"],
        focus: `Concealers and correctors for under-eye darkness on ${
          bandWords(band)
        } skin with fine lines under the eyes: the colour has to be right and the consistency thin, flexible and hydrating, because thick or drying formulas settle into lines.`,
      });
    }
    cells.push({
      id: `lips-twotone:${market}`,
      market,
      category: "lips",
      productTypes: ["lipstick", "liquidLipstick", "lipLiner", "lipTint"],
      depthBand: null,
      undertone: null,
      nuances: ["twoToneLips"],
      focus:
        "Lip products that wearers with two-tone lips (one lip deeper or browner than the other) say even out both lips: opaque formulas and liners. Give each product's coverage, and how sheer shades read on each lip.",
    });
    for (const band of ["deep", "deepest"] as const) {
      cells.push({
        id: `lips-deep:${market}:${band}`,
        market,
        category: "lips",
        productTypes: ["lipstick", "liquidLipstick", "lipGloss", "lipTint"],
        depthBand: band,
        undertone: null,
        nuances: [],
        focus: `Lip shades that show up on ${
          bandWords(band)
        } skin and naturally deep lips, including nudes that don't go chalky. Give each product's coverage: sheer shades mostly show the wearer's own lip colour.`,
      });
    }
  }
  return cells;
}

export interface CellState {
  /** Last run that tried this cell, whether it worked or not, so a cell that keeps failing can't block the rest. */
  lastAttemptedAt: string | null;
}

/** Cells never tried first, then the ones tried longest ago; ties by id, so the order is stable. */
export function cellsDue(cells: readonly Cell[], states: ReadonlyMap<string, CellState>): Cell[] {
  const at = (c: Cell) => states.get(c.id)?.lastAttemptedAt ?? null;
  return [...cells].sort((a, b) => {
    const ta = at(a), tb = at(b);
    if (ta === null && tb !== null) return -1;
    if (tb === null && ta !== null) return 1;
    const byTime = ta !== null && tb !== null ? Date.parse(ta) - Date.parse(tb) : 0;
    if (byTime !== 0) return byTime;
    return a.id < b.id ? -1 : a.id > b.id ? 1 : 0;
  });
}

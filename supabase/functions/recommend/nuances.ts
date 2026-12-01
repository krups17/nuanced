import type {
  Category,
  ConsideredNuance,
  Depth,
  KnownNuanceArea,
  KnownNuanceKind,
  Nuance,
  NuanceSeverity,
  SkippedNuance,
} from "./types.ts";
import { NUANCE_AREAS, NUANCE_KINDS, NUANCE_SEVERITIES } from "./types.ts";

// User-facing wording: neutral and descriptive. A nuance is a feature to plan around, never a flaw,
// and nothing here should read as a diagnosis.
export const NUANCE_LABELS: Record<KnownNuanceKind, string> = {
  fineLines: "fine lines",
  dryness: "dryness",
  visiblePores: "visible pores",
  textureOrScarring: "skin texture or scarring",
  underEyeDarkness: "under-eye darkness",
  darkSpots: "dark spots",
  unevenTone: "uneven tone",
  darknessAroundMouth: "darkness around the mouth",
  twoToneLips: "two-tone lips (one lip deeper or browner than the other)",
  other: "other",
};

export const AREA_LABELS: Record<KnownNuanceArea, string> = {
  underEye: "under the eyes",
  cheeks: "on the cheeks",
  aroundMouth: "around the mouth",
  lips: "on the lips",
  forehead: "on the forehead",
  overall: "all over",
};

const CATEGORY_NOUNS: Record<Category, string> = {
  lips: "lip products",
  foundationConcealer: "foundation, concealer or corrector",
  blushBronzer: "blush or bronzer",
  eyes: "eye products",
};

// Which nuances change the choice of product in each category, and where those products are worn.
// Provisional: a first cut to keep prompts focused, not a rule from testing.
const RELEVANT_KINDS: Record<Category, readonly KnownNuanceKind[]> = {
  foundationConcealer: [
    "fineLines",
    "dryness",
    "visiblePores",
    "textureOrScarring",
    "underEyeDarkness",
    "darkSpots",
    "unevenTone",
    "darknessAroundMouth",
  ],
  blushBronzer: ["fineLines", "dryness", "visiblePores", "textureOrScarring", "unevenTone"],
  eyes: ["fineLines", "dryness", "textureOrScarring"],
  lips: ["twoToneLips", "dryness", "fineLines", "darknessAroundMouth"],
};
const RELEVANT_AREAS: Record<Category, readonly KnownNuanceArea[]> = {
  foundationConcealer: ["underEye", "cheeks", "aroundMouth", "forehead", "overall"],
  blushBronzer: ["cheeks", "forehead", "overall"],
  eyes: ["underEye", "overall"],
  lips: ["lips", "aroundMouth", "overall"],
};

/**
 * Starting-point corrector colours for under-eye darkness, dark spots and darkness around the mouth,
 * by skin depth. Provisional: common makeup-artist guidance, not validated. The model is told to
 * confirm with wearer evidence. Packages/Recs CorrectorGuide holds the same names (plus hue ranges) for
 * on-device checks; both are tested against Packages/Recs/Tests/RecsTests/Fixtures/corrector-guide.json.
 */
export const CORRECTOR_BY_DEPTH: Record<Depth, string> = {
  veryFair: "pink to peach",
  fair: "pink to peach",
  light: "peach",
  lightMedium: "peach",
  medium: "peach to apricot",
  mediumDeep: "apricot to orange",
  deep: "orange",
  veryDeep: "orange to red-orange",
  extraDeep: "red-orange to red",
  ultraDeep: "red",
};

export const CORRECTOR_NUANCES: readonly KnownNuanceKind[] = ["underEyeDarkness", "darkSpots", "darknessAroundMouth"];

export function isKnownKind(kind: string): kind is KnownNuanceKind {
  return (NUANCE_KINDS as readonly string[]).includes(kind);
}

export function isKnownArea(area: string): area is KnownNuanceArea {
  return (NUANCE_AREAS as readonly string[]).includes(area);
}

function words(identifier: string): string {
  return identifier.replace(/([a-z0-9])([A-Z])/g, "$1 $2").toLowerCase();
}

export function describeNuance(n: { kind: string; area: string | null; detail: string | null }): string {
  const what = n.kind === "other"
    ? `described by the person as ${JSON.stringify(n.detail ?? "")}`
    : isKnownKind(n.kind)
    ? NUANCE_LABELS[n.kind]
    : words(n.kind);
  if (n.area === null) return what;
  return `${what} ${isKnownArea(n.area) ? AREA_LABELS[n.area] : `(${words(n.area)})`}`;
}

function isRelevant(n: Nuance, category: Category): boolean {
  if (!isKnownKind(n.kind) || n.kind === "other") return true;
  if (!RELEVANT_KINDS[category].includes(n.kind)) return false;
  const area = n.area ?? null;
  return area === null || !isKnownArea(area) || RELEVANT_AREAS[category].includes(area);
}

function moreProminent(a: NuanceSeverity | null, b: NuanceSeverity | null): NuanceSeverity | null {
  if (a === null) return b;
  if (b === null) return a;
  return NUANCE_SEVERITIES.indexOf(a) >= NUANCE_SEVERITIES.indexOf(b) ? a : b;
}

export interface NuancePlan {
  considered: ConsideredNuance[];
  skipped: SkippedNuance[];
  /** False when any nuance carries free text or a kind/area this function doesn't know (kept out of the shared cache). */
  cacheable: boolean;
}

/** Deduplicates, sorts and splits the request's nuances into those that matter for this category and those that don't. */
export function planNuances(nuances: readonly Nuance[], category: Category): NuancePlan {
  const merged = new Map<string, ConsideredNuance>();
  const skipped = new Map<string, SkippedNuance>();
  let cacheable = true;
  for (const n of nuances) {
    const area = n.area ?? null;
    const detail = n.kind === "other" ? (n.detail ?? "").trim() : null;
    if (n.kind === "other" || !isKnownKind(n.kind) || (area !== null && !isKnownArea(area))) cacheable = false;
    const id = JSON.stringify([n.kind, area, detail?.toLowerCase() ?? null]);
    if (!isRelevant(n, category)) {
      skipped.set(id, {
        kind: n.kind,
        area,
        reason: `Not a factor for ${CATEGORY_NOUNS[category]}: ${describeNuance({ kind: n.kind, area, detail })}.`,
      });
      continue;
    }
    const existing = merged.get(id);
    merged.set(id, {
      ref: "",
      kind: n.kind,
      area,
      severity: moreProminent(existing?.severity ?? null, n.severity ?? null),
      detail,
    });
  }
  const considered = [...merged.entries()]
    .sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0))
    .map(([, n], i) => ({ ...n, ref: `n${i + 1}` }));
  const skippedList = [...skipped.entries()].sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0)).map(([, s]) => s);
  return { considered, skipped: skippedList, cacheable };
}

const SAME_AREA = (a: ConsideredNuance, b: ConsideredNuance) =>
  a.area === null || b.area === null || a.area === "overall" || b.area === "overall" || a.area === b.area;

const COMBINATION_HINTS: { kinds: [KnownNuanceKind[], KnownNuanceKind[]]; hint: string }[] = [
  {
    kinds: [["fineLines", "dryness"], ["underEyeDarkness", "darkSpots", "darknessAroundMouth", "unevenTone"]],
    hint:
      "the corrector or concealer has to be the right colour AND a thin, flexible, hydrating consistency; thick or drying formulas settle into lines, so consistency matters as much as colour",
  },
  {
    kinds: [["visiblePores", "textureOrScarring"], ["darkSpots", "unevenTone", "underEyeDarkness"]],
    hint:
      "look for formulas that cover the colour without shimmer or heavy layers that sit on texture; note how wearers apply them (spot-concealing, thin layers)",
  },
  {
    kinds: [["twoToneLips"], ["darknessAroundMouth"]],
    hint:
      "look at lip liner and opaque formulas that even out the deeper lip and the lip line, as wearers describe them",
  },
  {
    kinds: [["twoToneLips"], ["dryness"]],
    hint:
      "opaque formulas that even out the two tones are often drying; look for ones wearers describe as both opaque and comfortable",
  },
  {
    kinds: [["fineLines"], ["twoToneLips"]],
    hint: "look for formulas that don't feather or bleed into lines around the mouth while still evening out both lips",
  },
];

/** Plain-language search angles for pairs of nuances in the same area. */
export function combinationHints(considered: readonly ConsideredNuance[]): string[] {
  const hints: string[] = [];
  for (let i = 0; i < considered.length; i++) {
    for (let j = i + 1; j < considered.length; j++) {
      const a = considered[i], b = considered[j];
      if (!SAME_AREA(a, b)) continue;
      const rule = COMBINATION_HINTS.find(({ kinds: [x, y] }) =>
        (x.includes(a.kind as KnownNuanceKind) && y.includes(b.kind as KnownNuanceKind)) ||
        (x.includes(b.kind as KnownNuanceKind) && y.includes(a.kind as KnownNuanceKind))
      );
      const hint = rule?.hint ??
        "search for how products handle both together, not only each one alone";
      hints.push(`${a.ref} + ${b.ref} (${describeNuance(a)} with ${describeNuance(b)}): ${hint}`);
    }
  }
  return hints;
}

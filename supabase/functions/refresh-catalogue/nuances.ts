import type { Depth, NuanceKind } from "./types.ts";

// User-facing wording: neutral and descriptive. A nuance is a feature to plan around, never a flaw,
// and nothing here should read as a diagnosis.
export const NUANCE_LABELS: Record<NuanceKind, string> = {
  fineLines: "fine lines",
  dryness: "dryness",
  visiblePores: "visible pores",
  textureOrScarring: "skin texture or scarring",
  underEyeDarkness: "under-eye darkness",
  darkSpots: "dark spots",
  unevenTone: "uneven tone",
  darknessAroundMouth: "darkness around the mouth",
  twoToneLips: "two-tone lips (one lip deeper or browner than the other)",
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

const COMBINATION_HINTS: { kinds: [NuanceKind[], NuanceKind[]]; hint: string }[] = [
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
];

/** Plain-language search angles for each pair of a cell's nuances. */
export function combinationHints(kinds: readonly NuanceKind[]): string[] {
  const hints: string[] = [];
  for (let i = 0; i < kinds.length; i++) {
    for (let j = i + 1; j < kinds.length; j++) {
      const a = kinds[i], b = kinds[j];
      const rule = COMBINATION_HINTS.find(({ kinds: [x, y] }) =>
        (x.includes(a) && y.includes(b)) || (x.includes(b) && y.includes(a))
      );
      const hint = rule?.hint ?? "search for how products handle both together, not only each one alone";
      hints.push(`${NUANCE_LABELS[a]} with ${NUANCE_LABELS[b]}: ${hint}`);
    }
  }
  return hints;
}

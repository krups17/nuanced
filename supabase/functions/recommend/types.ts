// Wire types shared with the app. The Swift mirror lives in Packages/Recs/Sources/Recs (RecRequest.swift,
// Recommendation.swift); keep both in step. Enum lists are defined once here and reused by the request
// validator, the output JSON schema and the prompts.

export const CATEGORIES = ["lips", "foundationConcealer", "blushBronzer", "eyes"] as const;
export type Category = typeof CATEGORIES[number];

export const MARKETS = ["CA", "US"] as const;
export type Market = typeof MARKETS[number];

export const CURRENCIES = ["CAD", "USD"] as const;
export type Currency = typeof CURRENCIES[number];
export const CURRENCY_BY_MARKET: Record<Market, Currency> = { CA: "CAD", US: "USD" };

/** Ten equal steps in skin L*, so the deep end has as many names as the fair end (same levels as ToneProfile). */
export const DEPTHS = [
  "veryFair",
  "fair",
  "light",
  "lightMedium",
  "medium",
  "mediumDeep",
  "deep",
  "veryDeep",
  "extraDeep",
  "ultraDeep",
] as const;
export type Depth = typeof DEPTHS[number];

export const CONTRAST_LEVELS = ["low", "medium", "high"] as const;
export type ContrastLevel = typeof CONTRAST_LEVELS[number];

export const BUDGETS = ["drugstore", "midRange", "prestige"] as const;
export type Budget = typeof BUDGETS[number];

// Nuance kinds and areas are open-ended on the wire: an app newer than this function may send kinds it
// doesn't know yet. Known ones get tailored prompts; unknown ones are passed through by name.
export const NUANCE_KINDS = [
  "fineLines",
  "dryness",
  "visiblePores",
  "textureOrScarring",
  "underEyeDarkness",
  "darkSpots",
  "unevenTone",
  "darknessAroundMouth",
  "twoToneLips",
  "other",
] as const;
export type KnownNuanceKind = typeof NUANCE_KINDS[number];

export const NUANCE_AREAS = ["underEye", "cheeks", "aroundMouth", "lips", "forehead", "overall"] as const;
export type KnownNuanceArea = typeof NUANCE_AREAS[number];

export const NUANCE_SEVERITIES = ["subtle", "moderate", "pronounced"] as const;
export type NuanceSeverity = typeof NUANCE_SEVERITIES[number];

export const NUANCE_SOURCES = ["scan", "user"] as const;
export type NuanceSource = typeof NUANCE_SOURCES[number];

export interface Lab {
  l: number;
  a: number;
  b: number;
}

export interface Nuance {
  kind: string;
  area?: string | null;
  severity?: NuanceSeverity | null;
  source: NuanceSource;
  /** Free text, only for kind "other". */
  detail?: string | null;
}

// The three scores are relative to typical skin at the same depth (0 = typical, ±1 = clearly so), so no
// bucket ends up describing depth twice. Each is null when the photo couldn't support it (colour cast,
// washed out): then nothing is claimed about it.
export interface RecRequest {
  depth: Depth;
  /** False while depth is the scan's estimate; true once the person has confirmed it. */
  depthConfirmed: boolean;
  /** Negative cool, positive warm. */
  undertoneScore?: number | null;
  /** Negative olive, positive rosy (same sign as ToneProfile's redness). */
  rednessScore?: number | null;
  /** Negative muted, positive clear. */
  chromaScore?: number | null;
  /** Skin vs hair and eyes; null when neither was measured. */
  contrast?: ContrastLevel | null;
  skinLab: Lab;
  upperLipLab?: Lab | null;
  lowerLipLab?: Lab | null;
  nuances?: Nuance[];
  market: Market;
  category: Category;
  budget?: Budget | null;
}

// ---- Model output (one source of truth for the JSON schema in schema.ts) ----

export const PRODUCT_TYPES_BY_CATEGORY = {
  lips: ["lipstick", "liquidLipstick", "lipGloss", "lipTint", "lipBalm", "lipLiner"],
  foundationConcealer: ["foundation", "skinTint", "concealer", "colorCorrector", "powder"],
  blushBronzer: ["blush", "bronzer"],
  eyes: ["eyeshadow", "eyeliner", "mascara", "brow"],
} as const satisfies Record<Category, readonly string[]>;
export const PRODUCT_TYPES = Object.values(PRODUCT_TYPES_BY_CATEGORY).flat();
export type ProductType = typeof PRODUCT_TYPES[number];

export const VERDICTS = ["great", "good", "caution", "skip"] as const;
export const CONFIDENCES = ["high", "medium", "low"] as const;
export const SHADE_METHODS = [
  "publishedHex",
  "estimatedFromShadeDescription",
  "estimatedFromReviews",
  "unknown",
] as const;
export const FINISHES = [
  "matte",
  "satin",
  "natural",
  "radiant",
  "dewy",
  "glossy",
  "shimmer",
  "metallic",
  "unknown",
] as const;
export const COVERAGES = ["sheer", "light", "medium", "full", "buildable", "unknown"] as const;
export const CONSISTENCIES = ["thin", "medium", "thick", "unknown"] as const;
export const TRI_STATES = ["yes", "no", "unknown"] as const;
export const HYDRATION = ["hydrating", "neutral", "drying", "unknown"] as const;
export const OXIDATION = ["none", "slight", "noticeable", "unknown"] as const;
export const TRANSFER = ["low", "medium", "high", "unknown"] as const;
export const DEEP_SKIN_EVIDENCE = ["wearerReports", "brandClaim", "none"] as const;
export const FLAGS = [
  "runsWarm",
  "runsCool",
  "ashyRisk",
  "whiteCast",
  "sheerOnDeepLips",
  "tooLight",
  "tooDark",
] as const;
export const CLAIMS = ["shade", "formula", "wear", "price", "deepSkin", "flags"] as const;
export const NUANCE_HANDLING = ["suited", "workable", "conflicts", "noEvidence"] as const;

type OneOf<T extends readonly string[]> = T[number];

export interface Product {
  brand: string;
  productName: string;
  category: Category;
  productType: ProductType;
  shadeName: string | null;
  shadeColor: {
    hex: string | null;
    plainName: string | null;
    method: OneOf<typeof SHADE_METHODS>;
    confidence: OneOf<typeof CONFIDENCES>;
  };
  formula: {
    finish: OneOf<typeof FINISHES>;
    coverage: OneOf<typeof COVERAGES>;
    consistency: OneOf<typeof CONSISTENCIES>;
    texture: string | null;
    settlesIntoLines: OneOf<typeof TRI_STATES>;
    emphasisesTexture: OneOf<typeof TRI_STATES>;
    hydration: OneOf<typeof HYDRATION>;
  };
  wear: {
    wearTime: string | null;
    oxidation: OneOf<typeof OXIDATION>;
    transfer: OneOf<typeof TRANSFER>;
    notes: string | null;
  };
  price: { amount: number | null; currency: Currency; market: Market };
  whereToBuy: { store: string; url: string }[];
  deepSkin: { evidence: OneOf<typeof DEEP_SKIN_EVIDENCE>; summary: string | null };
  twoToneLips: { upperLip: string; lowerLip: string } | null;
  nuanceNotes: { ref: string; handling: OneOf<typeof NUANCE_HANDLING>; note: string; sourceUrls: string[] }[];
  flags: { flag: OneOf<typeof FLAGS>; note: string }[];
  verdict: OneOf<typeof VERDICTS>;
  reasons: string[];
  sources: { url: string; title: string | null; supports: OneOf<typeof CLAIMS>[] }[];
}

export interface ModelOutput {
  products: Product[];
  notes: string | null;
}

/** A nuance as considered for one request: deduplicated, given a ref the model's notes point at. */
export interface ConsideredNuance {
  ref: string;
  kind: string;
  area: string | null;
  severity: NuanceSeverity | null;
  detail: string | null;
}

export interface SkippedNuance {
  kind: string;
  area: string | null;
  reason: string;
}

/** What the client sees about rejected products: a count and short reason codes, never model text. */
export interface DroppedSummary {
  count: number;
  reasons: string[];
}

export interface RecResponse {
  products: Product[];
  notes: string | null;
  meta: {
    cached: boolean;
    model: string;
    promptVersion: string;
    category: Category;
    market: Market;
    generatedAt: string;
    expiresAt: string;
    searches: number;
    nuances: ConsideredNuance[];
    /** From the current request, never from the cache. */
    nuancesNotApplicable: SkippedNuance[];
    dropped: DroppedSummary;
  };
}

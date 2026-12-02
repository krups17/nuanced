// Catalogue types. The rows are what the app downloads; the Swift mirror is Packages/Recs/Sources/Recs/Catalogue.swift,
// so keep both in step. Enum lists are defined once here and reused by the JSON schema, the validator and the prompts.

export const CATEGORIES = ["lips", "foundationConcealer", "blushBronzer", "eyes"] as const;
export type Category = typeof CATEGORIES[number];

export const MARKETS = ["CA", "US"] as const;
export type Market = typeof MARKETS[number];

export const CURRENCIES = ["CAD", "USD"] as const;
export type Currency = typeof CURRENCIES[number];
export const CURRENCY_BY_MARKET: Record<Market, Currency> = { CA: "CAD", US: "USD" };

/** ToneProfile's ten depth levels, lightest first. */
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
] as const;
export type NuanceKind = typeof NUANCE_KINDS[number];

export const PRODUCT_TYPES_BY_CATEGORY = {
  lips: ["lipstick", "liquidLipstick", "lipGloss", "lipTint", "lipBalm", "lipLiner"],
  foundationConcealer: ["foundation", "skinTint", "concealer", "colorCorrector", "powder"],
  blushBronzer: ["blush", "bronzer"],
  eyes: ["eyeshadow", "eyeliner", "mascara", "brow"],
} as const satisfies Record<Category, readonly string[]>;
export const PRODUCT_TYPES = Object.values(PRODUCT_TYPES_BY_CATEGORY).flat();
export type ProductType = typeof PRODUCT_TYPES[number];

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
/** Observations reported by wearers or retailers about a shade (the app also checks colours itself). */
export const FLAGS = [
  "runsWarm",
  "runsCool",
  "ashyRisk",
  "whiteCast",
  "sheerOnDeepLips",
  "tooLight",
  "tooDark",
] as const;
export const CLAIMS = ["shade", "formula", "wear", "price", "deepSkin", "range", "flags"] as const;
export const NUANCE_HANDLING = ["suited", "workable", "conflicts", "noEvidence"] as const;

type OneOf<T extends readonly string[]> = T[number];

export interface ShadeColor {
  hex: string | null;
  plainName: string | null;
  method: OneOf<typeof SHADE_METHODS>;
  confidence: OneOf<typeof CONFIDENCES>;
}

export interface Formula {
  finish: OneOf<typeof FINISHES>;
  coverage: OneOf<typeof COVERAGES>;
  consistency: OneOf<typeof CONSISTENCIES>;
  texture: string | null;
  settlesIntoLines: OneOf<typeof TRI_STATES>;
  emphasisesTexture: OneOf<typeof TRI_STATES>;
  hydration: OneOf<typeof HYDRATION>;
}

export interface Wear {
  wearTime: string | null;
  oxidation: OneOf<typeof OXIDATION>;
  transfer: OneOf<typeof TRANSFER>;
  notes: string | null;
}

export interface DeepSkin {
  evidence: OneOf<typeof DEEP_SKIN_EVIDENCE>;
  summary: string | null;
}

/** What the range offers people at the deep end, as the research found it. */
export interface RangeInfo {
  shadeCount: number | null;
  /** Shades for deep to ultra deep skin. */
  deepShadeCount: number | null;
  /** "yes" when the deep shades all lean one way (often all warm or all red), which leaves some people out. */
  deepShadesShareUndertone: OneOf<typeof TRI_STATES>;
  notes: string | null;
}

export interface FlagNote {
  flag: OneOf<typeof FLAGS>;
  note: string;
}

export interface Source {
  url: string;
  title: string | null;
  supports: OneOf<typeof CLAIMS>[];
}

export interface BuyLink {
  store: string;
  url: string;
}

export interface NuanceNote {
  kind: NuanceKind;
  handling: OneOf<typeof NUANCE_HANDLING>;
  note: string;
  sourceUrls: string[];
}

// ---- Model output for one cell ----

export interface ModelShade {
  shadeName: string;
  shadeColor: ShadeColor;
  flags: FlagNote[];
}

export interface ModelProduct {
  brand: string;
  productName: string;
  category: Category;
  productType: ProductType;
  formula: Formula;
  wear: Wear;
  price: { amount: number | null; currency: Currency; market: Market };
  whereToBuy: BuyLink[];
  deepSkin: DeepSkin;
  range: RangeInfo;
  nuanceNotes: NuanceNote[];
  sources: Source[];
  shades: ModelShade[];
}

export interface ModelOutput {
  products: ModelProduct[];
  notes: string | null;
}

// ---- Catalogue rows (the database and the app see exactly these) ----

export interface Offer {
  price: number | null;
  currency: Currency;
  buyLinks: BuyLink[];
}

export interface ProductRow {
  id: string;
  brand: string;
  product_name: string;
  category: Category;
  product_type: ProductType;
  formula: Formula;
  wear: Wear;
  deep_skin: DeepSkin;
  range_info: RangeInfo;
  offers: Partial<Record<Market, Offer>>;
  markets: Market[];
  nuance_notes: NuanceNote[];
  sources: Source[];
  /** The cells whose latest research listed this product; empty means stale. */
  cells: string[];
  first_seen_at: string;
  last_verified_at: string;
  stale: boolean;
}

export interface ShadeRow {
  id: string;
  product_id: string;
  shade_name: string;
  shade_color: ShadeColor;
  flags: FlagNote[];
  cells: string[];
  first_seen_at: string;
  last_verified_at: string;
  stale: boolean;
}

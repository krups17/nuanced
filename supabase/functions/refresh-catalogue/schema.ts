import {
  BRAND_SITES,
  MAX_NOTES_LENGTH,
  MAX_PRODUCTS_PER_CELL,
  MAX_SHADES_PER_PRODUCT,
  MAX_SOURCES_PER_PRODUCT,
  MAX_TEXT_LENGTH,
  RETAILERS,
} from "./config.ts";
import type { Cell } from "./cells.ts";
import {
  CATEGORIES,
  CLAIMS,
  CONFIDENCES,
  CONSISTENCIES,
  COVERAGES,
  CURRENCIES,
  CURRENCY_BY_MARKET,
  DEEP_SKIN_EVIDENCE,
  FINISHES,
  FLAGS,
  HYDRATION,
  type Market,
  MARKETS,
  type ModelOutput,
  type ModelProduct,
  NUANCE_HANDLING,
  NUANCE_KINDS,
  OXIDATION,
  PRODUCT_TYPES,
  SHADE_METHODS,
  TRANSFER,
  TRI_STATES,
} from "./types.ts";

// The schema uses only keywords structured outputs accept (type, enum, anyOf, properties, required,
// additionalProperties: false, items). Length, range and pattern rules live in validateOutput instead.
type Schema = Record<string, unknown>;
const str: Schema = { type: "string" };
const num: Schema = { type: "number" };
const nullable = (s: Schema): Schema => ({ anyOf: [s, { type: "null" }] });
const enumOf = (values: readonly string[]): Schema => ({ type: "string", enum: [...values] });
const arr = (items: Schema): Schema => ({ type: "array", items });
const obj = (properties: Record<string, Schema>): Schema => ({
  type: "object",
  properties,
  required: Object.keys(properties),
  additionalProperties: false,
});

const SHADE_SCHEMA = obj({
  shadeName: str,
  shadeColor: obj({
    hex: nullable(str),
    plainName: nullable(str),
    method: enumOf(SHADE_METHODS),
    confidence: enumOf(CONFIDENCES),
  }),
  flags: arr(obj({ flag: enumOf(FLAGS), note: str })),
});

const PRODUCT_SCHEMA = obj({
  brand: str,
  productName: str,
  category: enumOf(CATEGORIES),
  productType: enumOf(PRODUCT_TYPES),
  formula: obj({
    finish: enumOf(FINISHES),
    coverage: enumOf(COVERAGES),
    consistency: enumOf(CONSISTENCIES),
    texture: nullable(str),
    settlesIntoLines: enumOf(TRI_STATES),
    emphasisesTexture: enumOf(TRI_STATES),
    hydration: enumOf(HYDRATION),
  }),
  wear: obj({
    wearTime: nullable(str),
    oxidation: enumOf(OXIDATION),
    transfer: enumOf(TRANSFER),
    notes: nullable(str),
  }),
  price: obj({ amount: nullable(num), currency: enumOf(CURRENCIES), market: enumOf(MARKETS) }),
  whereToBuy: arr(obj({ store: str, url: str })),
  deepSkin: obj({ evidence: enumOf(DEEP_SKIN_EVIDENCE), summary: nullable(str) }),
  range: obj({
    shadeCount: nullable(num),
    deepShadeCount: nullable(num),
    deepShadesShareUndertone: enumOf(TRI_STATES),
    notes: nullable(str),
  }),
  nuanceNotes: arr(
    obj({ kind: enumOf(NUANCE_KINDS), handling: enumOf(NUANCE_HANDLING), note: str, sourceUrls: arr(str) }),
  ),
  sources: arr(obj({ url: str, title: nullable(str), supports: arr(enumOf(CLAIMS)) })),
  shades: arr(SHADE_SCHEMA),
});

export const OUTPUT_SCHEMA: Schema = obj({ products: arr(PRODUCT_SCHEMA), notes: nullable(str) });

/** Checks a value against the subset of JSON Schema used above. Returns problems with JSON paths. */
export function checkSchema(value: unknown, schema: Schema, path = "$"): string[] {
  if (Array.isArray(schema.anyOf)) {
    const branches = (schema.anyOf as Schema[]).map((s) => checkSchema(value, s, path));
    return branches.some((p) => p.length === 0) ? [] : branches.flat();
  }
  switch (schema.type) {
    case "null":
      return value === null ? [] : [`${path}: expected null`];
    case "number":
      return typeof value === "number" && Number.isFinite(value) ? [] : [`${path}: expected a number`];
    case "string": {
      if (typeof value !== "string") return [`${path}: expected a string`];
      const allowed = schema.enum as string[] | undefined;
      return allowed && !allowed.includes(value) ? [`${path}: "${value}" is not one of ${allowed.join(", ")}`] : [];
    }
    case "array":
      if (!Array.isArray(value)) return [`${path}: expected an array`];
      return value.flatMap((v, i) => checkSchema(v, schema.items as Schema, `${path}[${i}]`));
    case "object": {
      if (typeof value !== "object" || value === null || Array.isArray(value)) return [`${path}: expected an object`];
      const record = value as Record<string, unknown>;
      const props = schema.properties as Record<string, Schema>;
      const problems: string[] = [];
      for (const key of schema.required as string[]) {
        if (!(key in record)) problems.push(`${path}.${key}: missing`);
      }
      for (const key of Object.keys(record)) {
        if (!(key in props)) problems.push(`${path}.${key}: unexpected field`);
        else problems.push(...checkSchema(record[key], props[key], `${path}.${key}`));
      }
      return problems;
    }
    default:
      throw new Error(`schema type ${String(schema.type)} not supported by checkSchema`);
  }
}

/** Origin + path (no trailing slash) + query, fragment dropped. Used to compare URLs the model cites with URLs search returned. */
export function normalizeUrl(raw: string): string | null {
  let u: URL;
  try {
    u = new URL(raw);
  } catch {
    return null;
  }
  if (u.protocol !== "https:" && u.protocol !== "http:") return null;
  const path = u.pathname.length > 1 ? u.pathname.replace(/\/+$/, "") : "";
  return `${u.protocol}//${u.host.toLowerCase()}${path}${u.search}`;
}

/** Lowercase letters and digits joined by hyphens: the stable part of catalogue keys. */
export function slug(text: string): string {
  // NFKD splits "é" into "e" plus a combining accent; dropping the accent keeps the letter in the word.
  return text.normalize("NFKD").replace(/\p{M}+/gu, "").toLowerCase().replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "");
}

export function productKey(brand: string, productName: string): string {
  return `${slug(brand)}/${slug(productName)}`;
}

const HEX = /^#[0-9A-Fa-f]{6}$/;
export const NO_EVIDENCE_NOTE = "No evidence found.";

// Framing a nuance as a flaw, or medical/diagnostic language. Kept to phrases with few innocent uses.
const BANNED_WORDING = [
  /\bflaws?\b/i,
  /\bimperfections?\b/i,
  /\bproblem (?:areas?|skin)\b/i,
  /\bbad skin\b/i,
  /\bdiagnos/i,
  /\bdisorders?\b/i,
  /\bdiseases?\b/i,
  /\bsuffer/i,
  /\bcures?\b/i,
];

export function wordingProblems(text: string): string[] {
  return BANNED_WORDING.filter((re) => re.test(text)).map((re) => `wording: "${text.match(re)![0]}"`);
}

/** Short, fixed reasons a product or answer was rejected. */
export type ProblemCode =
  | "schema"
  | "too_many_products"
  | "text"
  | "wording"
  | "category_mismatch"
  | "shades"
  | "shade_colour"
  | "price"
  | "range"
  | "flag_category"
  | "bad_url"
  | "url_not_from_search"
  | "unsourced_claim"
  | "deep_skin"
  | "nuance_notes"
  | "duplicate";

/** `detail` can quote model output and URLs: logs only. */
export interface Problem {
  code: ProblemCode;
  detail: string;
}

export interface DroppedDetail {
  brand: string;
  productName: string;
  problems: Problem[];
}

/** What the validated output came from: each URL search returned, with search's own title for it. */
export interface Grounding {
  sources: ReadonlyMap<string, string | null>;
}

/** Domains whose pages may be buy links in this market: the listed retailers and the listed brand sites. */
export function buyDomainsFor(market: Market): string[] {
  return [...RETAILERS[market].map((r) => r.domain), ...BRAND_SITES];
}

/** The listed domain itself or a subdomain of it; anything merely resembling one doesn't count. */
export function isAllowedBuyUrl(url: string, domains: readonly string[]): boolean {
  let h: string;
  try {
    h = new URL(url).hostname.toLowerCase();
  } catch {
    return false;
  }
  return domains.some((d) => h === d || h.endsWith(`.${d}`));
}

function isCount(n: number | null): boolean {
  return n === null || (Number.isInteger(n) && n >= 0 && n <= 300);
}

function productProblems(p: ModelProduct, cell: Cell, grounding: Grounding): Problem[] {
  const problems: Problem[] = [];
  const add = (code: ProblemCode, detail: string) => problems.push({ code, detail });
  const texts: [string, string | null][] = [
    ["brand", p.brand],
    ["productName", p.productName],
    ["formula.texture", p.formula.texture],
    ["wear.wearTime", p.wear.wearTime],
    ["wear.notes", p.wear.notes],
    ["deepSkin.summary", p.deepSkin.summary],
    ["range.notes", p.range.notes],
    ...p.nuanceNotes.map((n, i): [string, string] => [`nuanceNotes[${i}].note`, n.note]),
    ...p.whereToBuy.map((w, i): [string, string] => [`whereToBuy[${i}].store`, w.store]),
    ...p.shades.flatMap((s, i): [string, string | null][] => [
      [`shades[${i}].shadeName`, s.shadeName],
      [`shades[${i}].shadeColor.plainName`, s.shadeColor.plainName],
      ...s.flags.map((f, j): [string, string] => [`shades[${i}].flags[${j}].note`, f.note]),
    ]),
  ];
  for (const [name, text] of texts) {
    if (text === null) continue;
    if (text.trim().length === 0) add("text", `${name} is empty`);
    if (text.length > MAX_TEXT_LENGTH) add("text", `${name} is longer than ${MAX_TEXT_LENGTH} characters`);
    for (const w of wordingProblems(text)) add("wording", `${name}: ${w}`);
  }

  if (p.category !== cell.category) add("category_mismatch", `category ${p.category} doesn't match ${cell.category}`);
  if (!(cell.productTypes as readonly string[]).includes(p.productType)) {
    add("category_mismatch", `productType ${p.productType} isn't one this cell asked for`);
  }

  if (p.shades.length === 0) add("shades", "no shades");
  if (p.shades.length > MAX_SHADES_PER_PRODUCT) add("shades", `more than ${MAX_SHADES_PER_PRODUCT} shades`);
  const shadeKeys = new Set<string>();
  p.shades.forEach((s, i) => {
    const key = slug(s.shadeName);
    if (key.length === 0) add("shades", `shades[${i}] has no usable name`);
    if (shadeKeys.has(key)) add("shades", `shades[${i}] repeats "${s.shadeName}"`);
    shadeKeys.add(key);
    const { hex, method, confidence, plainName } = s.shadeColor;
    if (hex !== null && !HEX.test(hex)) add("shade_colour", `shades[${i}].hex "${hex}" is not #RRGGBB`);
    if ((hex === null) !== (method === "unknown")) {
      add("shade_colour", `shades[${i}].hex must be null exactly when method is unknown`);
    }
    if (confidence === "high" && method !== "publishedHex") {
      add("shade_colour", `shades[${i}] confidence can only be high for a published hex`);
    }
    // A colour is never conveyed by its swatch alone.
    if (hex !== null && (plainName === null || plainName.trim().length === 0)) {
      add("shade_colour", `shades[${i}].plainName is required when there is a hex`);
    }
    if (cell.category !== "lips" && s.flags.some((f) => f.flag === "sheerOnDeepLips")) {
      add("flag_category", "sheerOnDeepLips is only for lip products");
    }
  });

  const currency = CURRENCY_BY_MARKET[cell.market];
  if (p.price.market !== cell.market || p.price.currency !== currency) {
    add("price", `price must be in ${currency} for market ${cell.market}`);
  }
  if (p.price.amount !== null && !(p.price.amount > 0 && p.price.amount < 1000)) {
    add("price", `price.amount ${p.price.amount} is not a plausible price`);
  }

  const { shadeCount, deepShadeCount } = p.range;
  if (!isCount(shadeCount) || !isCount(deepShadeCount)) add("range", "shade counts must be whole numbers 0–300");
  if (shadeCount !== null && deepShadeCount !== null && deepShadeCount > shadeCount) {
    add("range", "more deep shades than shades");
  }

  // Every URL must be one search returned: the model may not cite a page it never saw.
  const ground = (url: string, where: string) => {
    const n = normalizeUrl(url);
    if (n === null) add("bad_url", `${where}: "${url}" is not an http(s) URL`);
    else if (!grounding.sources.has(n)) add("url_not_from_search", `${where}: "${url}" was not in the search results`);
  };
  p.whereToBuy.forEach((w, i) => ground(w.url, `whereToBuy[${i}].url`));
  p.sources.forEach((s, i) => ground(s.url, `sources[${i}].url`));
  p.nuanceNotes.forEach((n, i) => n.sourceUrls.forEach((u, j) => ground(u, `nuanceNotes[${i}].sourceUrls[${j}]`)));

  // Each kind of claim that isn't "unknown" needs a source that backs it. Naming a shade is itself a claim.
  const supported = new Set(p.sources.flatMap((s) => s.supports));
  const claimed: [string, boolean][] = [
    ["shade", p.shades.length > 0],
    [
      "formula",
      p.formula.finish !== "unknown" || p.formula.coverage !== "unknown" || p.formula.consistency !== "unknown" ||
      p.formula.texture !== null || p.formula.settlesIntoLines !== "unknown" ||
      p.formula.emphasisesTexture !== "unknown" || p.formula.hydration !== "unknown",
    ],
    [
      "wear",
      p.wear.wearTime !== null || p.wear.oxidation !== "unknown" || p.wear.transfer !== "unknown" ||
      p.wear.notes !== null,
    ],
    ["price", p.price.amount !== null],
    ["deepSkin", p.deepSkin.evidence !== "none"],
    [
      "range",
      shadeCount !== null || deepShadeCount !== null || p.range.deepShadesShareUndertone !== "unknown" ||
      p.range.notes !== null,
    ],
    ["flags", p.shades.some((s) => s.flags.length > 0)],
  ];
  for (const [claim, made] of claimed) {
    if (made && !supported.has(claim as typeof CLAIMS[number])) {
      add("unsourced_claim", `no source supports the ${claim} claims`);
    }
  }
  if (p.deepSkin.evidence === "none" && p.deepSkin.summary !== null) {
    add("deep_skin", "deepSkin.summary must be null when there is no evidence");
  }

  // One note per nuance the cell is about, each either sourced or an explicit "no evidence found".
  const seen = new Map<string, number>();
  for (const n of p.nuanceNotes) {
    if (!cell.nuances.includes(n.kind)) add("nuance_notes", `nuanceNotes has ${n.kind}, which this cell isn't about`);
    seen.set(n.kind, (seen.get(n.kind) ?? 0) + 1);
    if (n.handling === "noEvidence" && n.sourceUrls.length > 0) {
      add("nuance_notes", `nuanceNotes ${n.kind}: noEvidence can't cite sources`);
    }
    if (n.handling !== "noEvidence" && n.sourceUrls.length === 0) {
      add("nuance_notes", `nuanceNotes ${n.kind}: ${n.handling} needs a source, or "noEvidence"`);
    }
  }
  for (const kind of cell.nuances) {
    const count = seen.get(kind) ?? 0;
    if (count !== 1) add("nuance_notes", `nuanceNotes must have exactly one note for ${kind} (found ${count})`);
  }
  return problems;
}

/**
 * The accepted product as it is stored: buy links only on allowed domains (any other purchase page becomes a
 * source instead, so the product stays but has no buy link), search's own page titles in place of the
 * model's, every "no evidence" note in one fixed wording, and at most MAX_SOURCES_PER_PRODUCT sources.
 */
function cleaned(p: ModelProduct, grounding: Grounding, buyDomains: readonly string[]): ModelProduct {
  const titled = (url: string) => grounding.sources.get(normalizeUrl(url)!) ?? null;
  const sources = p.sources.map((s) => ({ ...s, title: titled(s.url) }));
  const cited = new Set(p.sources.map((s) => normalizeUrl(s.url)));
  for (const w of p.whereToBuy) {
    if (isAllowedBuyUrl(w.url, buyDomains) || cited.has(normalizeUrl(w.url))) continue;
    sources.push({ url: w.url, title: titled(w.url), supports: [] });
    cited.add(normalizeUrl(w.url));
  }
  return {
    ...p,
    whereToBuy: p.whereToBuy.filter((w) => isAllowedBuyUrl(w.url, buyDomains)),
    sources: sources.slice(0, MAX_SOURCES_PER_PRODUCT),
    nuanceNotes: p.nuanceNotes.map((n) => n.handling === "noEvidence" ? { ...n, note: NO_EVIDENCE_NOTE } : n),
  };
}

export type Validation =
  | { ok: true; products: ModelProduct[]; notes: string | null; dropped: DroppedDetail[]; adjustments: string[] }
  | { ok: false; problems: Problem[] };

/**
 * Validates the model's JSON for one cell. A structural mismatch rejects the whole output; a product that
 * breaks a content rule (an unsourced claim, a URL search never returned…) is dropped. If the model offered
 * products and none survive, the output is rejected too.
 */
export function validateOutput(
  raw: unknown,
  cell: Cell,
  grounding: Grounding,
  buyDomains: readonly string[] = buyDomainsFor(cell.market),
): Validation {
  const structural = checkSchema(raw, OUTPUT_SCHEMA);
  if (structural.length) return { ok: false, problems: structural.map((detail) => ({ code: "schema", detail })) };
  const output = raw as ModelOutput;
  if (output.products.length > MAX_PRODUCTS_PER_CELL) {
    return { ok: false, problems: [{ code: "too_many_products", detail: `${output.products.length} products` }] };
  }

  const products: ModelProduct[] = [];
  const dropped: DroppedDetail[] = [];
  const adjustments: string[] = [];
  const seen = new Set<string>();
  for (const p of output.products) {
    const problems = productProblems(p, cell, grounding);
    const key = productKey(p.brand, p.productName);
    if (seen.has(key)) problems.push({ code: "duplicate", detail: "duplicate of an earlier product" });
    seen.add(key);
    if (problems.length) {
      dropped.push({ brand: p.brand, productName: p.productName, problems });
      continue;
    }
    const kept = cleaned(p, grounding, buyDomains);
    if (kept.whereToBuy.length < p.whereToBuy.length) {
      adjustments.push(`${p.brand} ${p.productName}: buy links off the allow-list kept as sources only`);
    }
    products.push(kept);
  }
  if (output.products.length > 0 && products.length === 0) {
    return { ok: false, problems: dropped.flatMap((d) => d.problems) };
  }

  let notes = output.notes;
  if (notes !== null && wordingProblems(notes).length > 0) {
    adjustments.push(`notes removed: ${wordingProblems(notes).join(", ")}`);
    notes = null;
  } else if (notes !== null && notes.length > MAX_NOTES_LENGTH) {
    adjustments.push(`notes cut from ${notes.length} characters`);
    notes = `${notes.slice(0, MAX_NOTES_LENGTH - 1)}…`;
  }
  return { ok: true, products, notes, dropped, adjustments };
}

export function uniqueCodes(problems: readonly Problem[]): ProblemCode[] {
  return [...new Set(problems.map((p) => p.code))].sort().slice(0, 10);
}

import { MAX_NOTES_LENGTH, MAX_PRODUCTS, MAX_TEXT_LENGTH, RETAILERS } from "./config.ts";
import type { RecPlan } from "./bucket.ts";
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
  NUANCE_HANDLING,
  OXIDATION,
  type Product,
  PRODUCT_TYPES,
  PRODUCT_TYPES_BY_CATEGORY,
  SHADE_METHODS,
  TRANSFER,
  TRI_STATES,
  VERDICTS,
} from "./types.ts";

// The schema uses only keywords structured outputs accept (type, enum, anyOf, properties, required,
// additionalProperties: false, items). Length, range and pattern rules live in validateOutput instead.
type Schema = Record<string, unknown>;
const str: Schema = { type: "string" };
const nullable = (s: Schema): Schema => ({ anyOf: [s, { type: "null" }] });
const enumOf = (values: readonly string[]): Schema => ({ type: "string", enum: [...values] });
const arr = (items: Schema): Schema => ({ type: "array", items });
const obj = (properties: Record<string, Schema>): Schema => ({
  type: "object",
  properties,
  required: Object.keys(properties),
  additionalProperties: false,
});

const PRODUCT_SCHEMA = obj({
  brand: str,
  productName: str,
  category: enumOf(CATEGORIES),
  productType: enumOf(PRODUCT_TYPES),
  shadeName: nullable(str),
  shadeColor: obj({
    hex: nullable(str),
    plainName: nullable(str),
    method: enumOf(SHADE_METHODS),
    confidence: enumOf(CONFIDENCES),
  }),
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
  price: obj({ amount: nullable({ type: "number" }), currency: enumOf(CURRENCIES), market: enumOf(MARKETS) }),
  whereToBuy: arr(obj({ store: str, url: str })),
  deepSkin: obj({ evidence: enumOf(DEEP_SKIN_EVIDENCE), summary: nullable(str) }),
  twoToneLips: nullable(obj({ upperLip: str, lowerLip: str })),
  nuanceNotes: arr(obj({ ref: str, handling: enumOf(NUANCE_HANDLING), note: str, sourceUrls: arr(str) })),
  flags: arr(obj({ flag: enumOf(FLAGS), note: str })),
  verdict: enumOf(VERDICTS),
  reasons: arr(str),
  sources: arr(obj({ url: str, title: nullable(str), supports: arr(enumOf(CLAIMS)) })),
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

/** Short, fixed reasons a product or answer was rejected. Only these reach the client. */
export type ProblemCode =
  | "schema"
  | "too_many_products"
  | "text"
  | "wording"
  | "category_mismatch"
  | "shade_colour"
  | "price"
  | "two_tone_lips"
  | "flag_category"
  | "no_reasons"
  | "no_store"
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
  shadeName: string | null;
  problems: Problem[];
}

/** What the validated output came from: each URL search returned, with search's own title for it. */
export interface Grounding {
  sources: ReadonlyMap<string, string | null>;
}

function host(url: string): string | null {
  try {
    return new URL(url).hostname.toLowerCase().replace(/^www\./, "");
  } catch {
    return null;
  }
}

function isRetailer(h: string, market: Market): boolean {
  return RETAILERS[market].some(({ domain }) => h === domain || h.endsWith(`.${domain}`));
}

const BRAND_DOMAIN_SUFFIXES = ["", "cosmetics", "beauty", "makeup", "official", "us", "usa", "ca", "canada"];

/** The brand's own site: the domain's name is the brand's name, optionally followed by a word like "cosmetics". */
export function isBrandSite(h: string, brand: string): boolean {
  const key = brand.normalize("NFKD").toLowerCase().replace(/[^a-z0-9]/g, "");
  const labels = h.split(".");
  if (key.length < 2 || labels.length < 2) return false;
  const name = labels[labels.length - 2];
  return name.startsWith(key) && BRAND_DOMAIN_SUFFIXES.includes(name.slice(key.length));
}

function productProblems(p: Product, plan: RecPlan, grounding: Grounding): Problem[] {
  const problems: Problem[] = [];
  const add = (code: ProblemCode, detail: string) => problems.push({ code, detail });
  const texts: [string, string | null][] = [
    ["brand", p.brand],
    ["productName", p.productName],
    ["shadeName", p.shadeName],
    ["shadeColor.plainName", p.shadeColor.plainName],
    ["formula.texture", p.formula.texture],
    ["wear.wearTime", p.wear.wearTime],
    ["wear.notes", p.wear.notes],
    ["deepSkin.summary", p.deepSkin.summary],
    ["twoToneLips.upperLip", p.twoToneLips?.upperLip ?? null],
    ["twoToneLips.lowerLip", p.twoToneLips?.lowerLip ?? null],
    ...p.reasons.map((r, i): [string, string] => [`reasons[${i}]`, r]),
    ...p.flags.map((f, i): [string, string] => [`flags[${i}].note`, f.note]),
    ...p.nuanceNotes.map((n, i): [string, string] => [`nuanceNotes[${i}].note`, n.note]),
    ...p.whereToBuy.map((w, i): [string, string] => [`whereToBuy[${i}].store`, w.store]),
  ];
  for (const [name, text] of texts) {
    if (text === null) continue;
    if (text.trim().length === 0) add("text", `${name} is empty`);
    if (text.length > MAX_TEXT_LENGTH) add("text", `${name} is longer than ${MAX_TEXT_LENGTH} characters`);
    for (const w of wordingProblems(text)) add("wording", `${name}: ${w}`);
  }

  if (p.category !== plan.category) add("category_mismatch", `category ${p.category} doesn't match ${plan.category}`);
  if (!(PRODUCT_TYPES_BY_CATEGORY[plan.category] as readonly string[]).includes(p.productType)) {
    add("category_mismatch", `productType ${p.productType} doesn't belong to ${plan.category}`);
  }

  const { hex, method, confidence, plainName } = p.shadeColor;
  if (hex !== null && !HEX.test(hex)) add("shade_colour", `shadeColor.hex "${hex}" is not #RRGGBB`);
  if ((hex === null) !== (method === "unknown")) {
    add("shade_colour", "shadeColor.hex must be null exactly when method is unknown");
  }
  if (confidence === "high" && method !== "publishedHex") {
    add("shade_colour", "shadeColor.confidence can only be high for a published hex");
  }
  // A colour is never conveyed by its swatch alone.
  if (hex !== null && (plainName === null || plainName.trim().length === 0)) {
    add("shade_colour", "shadeColor.plainName is required when there is a hex");
  }

  const currency = CURRENCY_BY_MARKET[plan.market];
  if (p.price.market !== plan.market || p.price.currency !== currency) {
    add("price", `price must be in ${currency} for market ${plan.market}`);
  }
  if (p.price.amount !== null && !(p.price.amount > 0 && p.price.amount < 1000)) {
    add("price", `price.amount ${p.price.amount} is not a plausible price`);
  }

  const hasTwoToneLips = plan.nuances.considered.some((n) => n.kind === "twoToneLips");
  if (plan.category === "lips" && hasTwoToneLips && p.twoToneLips === null) {
    add("two_tone_lips", "twoToneLips is required for lip products when the person has two-tone lips");
  }
  if (plan.category !== "lips" && p.twoToneLips !== null) add("two_tone_lips", "twoToneLips is only for lip products");
  if (plan.category !== "lips" && p.flags.some((f) => f.flag === "sheerOnDeepLips")) {
    add("flag_category", "sheerOnDeepLips is only for lip products");
  }

  if (p.reasons.length === 0) add("no_reasons", "reasons is empty");

  // Every URL must be one search returned: the model may not cite a page it never saw.
  const ground = (url: string, where: string) => {
    const n = normalizeUrl(url);
    if (n === null) add("bad_url", `${where}: "${url}" is not an http(s) URL`);
    else if (!grounding.sources.has(n)) add("url_not_from_search", `${where}: "${url}" was not in the search results`);
  };
  p.whereToBuy.forEach((w, i) => ground(w.url, `whereToBuy[${i}].url`));
  p.sources.forEach((s, i) => ground(s.url, `sources[${i}].url`));
  p.nuanceNotes.forEach((n, i) => n.sourceUrls.forEach((u, j) => ground(u, `nuanceNotes[${i}].sourceUrls[${j}]`)));
  if (buyLinks(p, plan.market).length === 0) {
    add("no_store", `no buy link on a listed ${plan.market} retailer or the brand's own site`);
  }

  // Each kind of claim that isn't "unknown" needs a source that backs it.
  const supported = new Set(p.sources.flatMap((s) => s.supports));
  const claimed: [string, boolean][] = [
    ["shade", p.shadeName !== null || method !== "unknown"],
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
    ["flags", p.flags.length > 0],
  ];
  for (const [claim, made] of claimed) {
    if (made && !supported.has(claim as typeof CLAIMS[number])) {
      add("unsourced_claim", `no source supports the ${claim} claims`);
    }
  }
  if (p.deepSkin.evidence === "none" && p.deepSkin.summary !== null) {
    add("deep_skin", "deepSkin.summary must be null when there is no evidence");
  }

  // One note per considered nuance, each either sourced or an explicit "no evidence found".
  const refs = plan.nuances.considered.map((n) => n.ref);
  const seen = new Map<string, number>();
  for (const n of p.nuanceNotes) {
    if (!refs.includes(n.ref)) add("nuance_notes", `nuanceNotes has unknown ref ${n.ref}`);
    seen.set(n.ref, (seen.get(n.ref) ?? 0) + 1);
    if (n.handling === "noEvidence" && n.sourceUrls.length > 0) {
      add("nuance_notes", `nuanceNotes ${n.ref}: noEvidence can't cite sources`);
    }
    if (n.handling !== "noEvidence" && n.sourceUrls.length === 0) {
      add("nuance_notes", `nuanceNotes ${n.ref}: ${n.handling} needs a source, or "noEvidence"`);
    }
  }
  for (const ref of refs) {
    const count = seen.get(ref) ?? 0;
    if (count !== 1) add("nuance_notes", `nuanceNotes must have exactly one note for ${ref} (found ${count})`);
  }
  return problems;
}

/** Buy links that point at a listed retailer for the market, or at the brand's own site. */
function buyLinks(p: Product, market: Market): Product["whereToBuy"] {
  return p.whereToBuy.filter((w) => {
    const h = host(w.url);
    return h !== null && (isRetailer(h, market) || isBrandSite(h, p.brand));
  });
}

/**
 * The accepted product as it is shown: only retailer or brand buy links, search's own page titles in place of
 * the model's, and every "no evidence" note in one fixed wording so it can't carry an unsourced claim.
 */
function cleaned(p: Product, plan: RecPlan, grounding: Grounding): Product {
  return {
    ...p,
    whereToBuy: buyLinks(p, plan.market),
    sources: p.sources.map((s) => ({ ...s, title: grounding.sources.get(normalizeUrl(s.url)!) ?? null })),
    nuanceNotes: p.nuanceNotes.map((n) => n.handling === "noEvidence" ? { ...n, note: NO_EVIDENCE_NOTE } : n),
  };
}

export type Validation =
  | { ok: true; products: Product[]; notes: string | null; dropped: DroppedDetail[]; adjustments: string[] }
  | { ok: false; problems: Problem[] };

/**
 * Validates the model's JSON. A structural mismatch rejects the whole output; a product that breaks a
 * content rule (an unsourced claim, a URL search never returned, no retailer to buy from…) is dropped.
 * If the model offered products and none survive, the output is rejected too.
 */
export function validateOutput(raw: unknown, plan: RecPlan, grounding: Grounding): Validation {
  const structural = checkSchema(raw, OUTPUT_SCHEMA);
  if (structural.length) return { ok: false, problems: structural.map((detail) => ({ code: "schema", detail })) };
  const output = raw as ModelOutput;
  if (output.products.length > MAX_PRODUCTS) {
    return { ok: false, problems: [{ code: "too_many_products", detail: `${output.products.length} products` }] };
  }

  const products: Product[] = [];
  const dropped: DroppedDetail[] = [];
  const adjustments: string[] = [];
  const seen = new Set<string>();
  for (const p of output.products) {
    const problems = productProblems(p, plan, grounding);
    const id = JSON.stringify([p.brand, p.productName, p.shadeName].map((s) => s?.trim().toLowerCase() ?? null));
    if (seen.has(id)) problems.push({ code: "duplicate", detail: "duplicate of an earlier product" });
    seen.add(id);
    if (problems.length) {
      dropped.push({ brand: p.brand, productName: p.productName, shadeName: p.shadeName, problems });
      continue;
    }
    const kept = cleaned(p, plan, grounding);
    if (kept.whereToBuy.length < p.whereToBuy.length) {
      adjustments.push(`${p.brand} ${p.productName}: removed buy links that aren't a listed retailer or the brand`);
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

/** For the client: how many products were rejected and why, as fixed codes only. */
export function summarizeDropped(dropped: readonly DroppedDetail[]): { count: number; reasons: string[] } {
  return { count: dropped.length, reasons: uniqueCodes(dropped.flatMap((d) => d.problems)) };
}

export function uniqueCodes(problems: readonly Problem[]): ProblemCode[] {
  return [...new Set(problems.map((p) => p.code))].sort().slice(0, 10);
}

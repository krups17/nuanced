import { assert, assertEquals, assertFalse } from "@std/assert";
import { MAX_PRODUCTS_PER_CELL, MAX_SHADES_PER_PRODUCT } from "../config.ts";
import {
  buyDomainsFor,
  checkSchema,
  isAllowedBuyUrl,
  normalizeUrl,
  OUTPUT_SCHEMA,
  productKey,
  slug,
  validateOutput,
  wordingProblems,
} from "../schema.ts";
import type { ModelProduct } from "../types.ts";
import { cellById, groundingFor, readCellOutput, twoToneCell, urlsIn } from "./fakes.ts";

const cell = twoToneCell;
const grounding = () => groundingFor(urlsIn(readCellOutput()));

/** Validates one edited copy of the first fixture product alongside two untouched ones; returns problem details. */
function droppedProblems(edit: (p: ModelProduct) => void, extraUrls: string[] = []): string[] {
  const out = readCellOutput();
  edit(out.products[0]);
  const v = validateOutput(out, cell(), groundingFor([...urlsIn(readCellOutput()), ...extraUrls]));
  assert(v.ok, JSON.stringify(v));
  assertEquals(v.products.length, out.products.length - v.dropped.length);
  return v.dropped.flatMap((d) => d.problems.map((p) => `${p.code}: ${p.detail}`));
}

function assertDropped(edit: (p: ModelProduct) => void, fragment: string, extraUrls: string[] = []) {
  const problems = droppedProblems(edit, extraUrls);
  assert(problems.some((p) => p.includes(fragment)), `expected "${fragment}" in ${JSON.stringify(problems)}`);
}

Deno.test("accepts the fixture answer for its cell", () => {
  const v = validateOutput(readCellOutput(), cell(), grounding());
  assert(v.ok, JSON.stringify(v));
  assertEquals(v.products.length, 3);
  assertEquals(v.dropped, []);
});

Deno.test("a product type the cell didn't ask for, or another category, is dropped", () => {
  assertDropped((p) => (p.productType = "lipGloss"), "isn't one this cell asked for");
  assertDropped((p) => (p.category = "eyes"), "doesn't match lips");
});

Deno.test("rejects a product whose claims have no source; naming shades is a claim too", () => {
  assertDropped((p) => (p.sources = []), "unsourced_claim: no source supports the shade claims");
  assertDropped((p) => (p.sources = p.sources.filter((s) => !s.supports.includes("price"))), "price claims");
  assertDropped((p) => (p.sources = p.sources.filter((s) => !s.supports.includes("range"))), "range claims");
  assertDropped((p) => (p.shades[0].flags = [{ flag: "runsWarm", note: "Pulls orange." }]), "flags claims");
});

Deno.test("rejects URLs that search never returned", () => {
  assertDropped((p) => (p.whereToBuy[0].url = "https://www.shoppersdrugmart.ca/made-up"), "url_not_from_search");
  assertDropped((p) => (p.sources[0].url = "https://invented.example/page"), "url_not_from_search");
  assertDropped((p) => (p.nuanceNotes[0].sourceUrls = ["https://invented.example/review"]), "url_not_from_search");
  assertDropped((p) => (p.sources[0].url = "javascript:alert(1)"), "bad_url");
});

Deno.test("shades: at least one, at most the cap, named, no repeats, colours with words", () => {
  assertDropped((p) => (p.shades = []), "no shades");
  assertDropped(
    (
      p,
    ) => (p.shades = Array.from(
      { length: MAX_SHADES_PER_PRODUCT + 1 },
      (_, i) => ({ ...p.shades[0], shadeName: `S${i}` }),
    )),
    `more than ${MAX_SHADES_PER_PRODUCT} shades`,
  );
  assertDropped((p) => (p.shades[1].shadeName = "Cocoa  ROSE"), "repeats");
  assertDropped((p) => (p.shades[0].shadeName = "!!!"), "no usable name");
  assertDropped((p) => (p.shades[0].shadeColor.hex = "8A4B4A"), "is not #RRGGBB");
  assertDropped((p) => (p.shades[0].shadeColor.method = "unknown"), "null exactly when method is unknown");
  assertDropped((p) => (p.shades[0].shadeColor.confidence = "high"), "only be high for a published hex");
  assertDropped((p) => (p.shades[0].shadeColor.plainName = null), "plainName is required");
});

Deno.test("range counts must be plausible whole numbers", () => {
  assertDropped((p) => (p.range.shadeCount = 4.5), "range: shade counts must be whole numbers");
  assertDropped((p) => (p.range.deepShadeCount = 30), "more deep shades than shades");
  assertDropped((p) => (p.range.shadeCount = -1), "range");
});

Deno.test("price must be in the cell's market currency and plausible", () => {
  assertDropped((p) => (p.price.currency = "USD"), "price must be in CAD for market CA");
  assertDropped((p) => (p.price.amount = 0), "not a plausible price");
});

Deno.test("each product needs one note per nuance the cell is about", () => {
  assertDropped((p) => (p.nuanceNotes = []), "exactly one note for twoToneLips (found 0)");
  assertDropped((p) => p.nuanceNotes.push(p.nuanceNotes[0]), "(found 2)");
  assertDropped((p) => (p.nuanceNotes[0].kind = "fineLines"), "which this cell isn't about");
  assertDropped((p) => (p.nuanceNotes[0].sourceUrls = []), "suited needs a source");
  // A base cell has no nuances, so no notes are expected.
  const base = cellById("base:CA:lips:deep:warm");
  const out = readCellOutput();
  for (const p of out.products) p.nuanceNotes = [];
  out.products[0].productType = "lipstick";
  out.products = [out.products[0]];
  assert(validateOutput(out, base, grounding()).ok);
});

Deno.test("a 'no evidence' note is always the fixed wording, and page titles are search's own", () => {
  const out = readCellOutput();
  out.products[0].nuanceNotes[0] = {
    kind: "twoToneLips",
    handling: "noEvidence",
    note: "Evens out any lip!",
    sourceUrls: [],
  };
  const v = validateOutput(out, cell(), grounding());
  assert(v.ok);
  assertEquals(v.products[0].nuanceNotes[0].note, "No evidence found.");
  assertEquals(v.products[0].sources[0].title, `Title of ${out.products[0].sources[0].url}`);
});

Deno.test("buy links: only listed retailers and brand sites; anything else is kept as a source only", () => {
  const v = validateOutput(readCellOutput(), cell(), grounding());
  assert(v.ok);
  const tint = v.products.find((p) => p.brand === "Placeholder Labs")!;
  assertEquals(tint.whereToBuy, [], "placeholderlabs.example isn't on the list");
  assert(tint.sources.some((s) => s.url === "https://placeholderlabs.example/water-lip-tint"));
  assertEquals(v.products[0].whereToBuy.length, 1, "Shoppers Drug Mart is");
  assert(v.adjustments.some((a) => a.includes("kept as sources only")));
  const ca = buyDomainsFor("CA");
  for (const fake of ["https://fentybeauty.xyz/x", "https://mac.shop/x", "https://www.sephora.com.deals.example/x"]) {
    assertFalse(isAllowedBuyUrl(fake, ca), fake);
  }
  assert(isAllowedBuyUrl("https://ca.fentybeauty.com/x", ca));
  assertFalse(isAllowedBuyUrl("https://www.ulta.com/x", ca));
});

Deno.test("wording that frames a nuance as a flaw, or reads as a diagnosis, is rejected", () => {
  assertDropped((p) => (p.nuanceNotes[0].note = "Covers every flaw."), "wording");
  assertDropped((p) => (p.deepSkin.summary = "Good for people who suffer from dry lips."), "wording");
  assertEquals(wordingProblems("Under-eye darkness shows less with a peach corrector."), []);
});

Deno.test("duplicates are dropped; too many products, or none surviving, rejects the output", () => {
  const dup = readCellOutput();
  dup.products.push(structuredClone(dup.products[0]));
  const v = validateOutput(dup, cell(), grounding());
  assert(v.ok && v.products.length === 3 && v.dropped[0].problems[0].code === "duplicate");

  const many = readCellOutput();
  many.products = Array.from(
    { length: MAX_PRODUCTS_PER_CELL + 1 },
    (_, i) => ({ ...many.products[0], productName: `P${i}` }),
  );
  const v2 = validateOutput(many, cell(), grounding());
  assert(!v2.ok && v2.problems[0].code === "too_many_products");

  const allBad = readCellOutput();
  allBad.products.forEach((p) => (p.sources = []));
  assertFalse(validateOutput(allBad, cell(), grounding()).ok);
});

Deno.test("an empty answer is valid; a structurally wrong one isn't", () => {
  assert(validateOutput({ products: [], notes: "Nothing confirmed." }, cell(), grounding()).ok);
  const extra = readCellOutput() as unknown as { products: Record<string, unknown>[] };
  extra.products[0].rating = 4.8;
  const v = validateOutput(extra, cell(), grounding());
  assert(!v.ok && v.problems.some((p) => p.code === "schema" && p.detail.includes("rating: unexpected field")));
});

Deno.test("every required field, at every depth, is enforced", () => {
  type S = { type?: string; properties?: Record<string, S>; required?: string[]; items?: S; anyOf?: S[] };
  const paths: string[][] = [];
  const walk = (s: S, path: string[]) => {
    const obj = s.anyOf?.find((b) => b.type === "object") ?? s;
    if (obj.type === "object") {
      for (const k of obj.required!) {
        paths.push([...path, k]);
        walk(obj.properties![k], [...path, k]);
      }
    } else if (obj.type === "array") walk(obj.items!, [...path, "0"]);
  };
  walk(OUTPUT_SCHEMA as S, []);
  let checked = 0;
  for (const path of paths) {
    const out = readCellOutput() as unknown as Record<string, unknown>;
    let parent: Record<string, unknown> | undefined = out;
    for (const k of path.slice(0, -1)) parent = parent?.[k] as Record<string, unknown> | undefined;
    if (!parent || !(path.at(-1)! in parent)) continue;
    delete parent[path.at(-1)!];
    assert(checkSchema(out, OUTPUT_SCHEMA).some((p) => p.endsWith(": missing")), path.join("."));
    checked++;
  }
  assert(checked > 45, `only ${checked} deletions checked`);
});

Deno.test("the schema sent to the API uses only keywords structured outputs accept", () => {
  const allowed = new Set(["type", "properties", "required", "additionalProperties", "items", "enum", "anyOf"]);
  let nullable = 0;
  const walk = (s: unknown): void => {
    if (Array.isArray(s)) return s.forEach(walk);
    if (typeof s !== "object" || s === null) return;
    const o = s as Record<string, unknown>;
    if (o.type === "object") assertEquals(o.additionalProperties, false);
    if (Array.isArray(o.anyOf)) nullable++;
    for (const [k, v] of Object.entries(o)) {
      if (k === "properties") Object.values(v as object).forEach(walk);
      else {
        assert(allowed.has(k), `unsupported keyword ${k}`);
        walk(v);
      }
    }
  };
  walk(OUTPUT_SCHEMA);
  assert(nullable <= 16, `${nullable} union types`);
});

Deno.test("stable keys: slugs ignore case, accents and punctuation", () => {
  assertEquals(slug("L'Oréal Paris"), "l-oreal-paris");
  assertEquals(productKey("Sample Beauty", "Velvet Cream Lipstick"), "sample-beauty/velvet-cream-lipstick");
  assertEquals(productKey(" sample BEAUTY ", "Velvet-Cream  Lipstick!"), "sample-beauty/velvet-cream-lipstick");
  assertEquals(normalizeUrl("https://WWW.Example.com/a/b/#x"), "https://www.example.com/a/b");
});

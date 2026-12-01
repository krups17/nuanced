import { assert, assertEquals, assertFalse } from "@std/assert";
import { planRequest } from "../bucket.ts";
import { MAX_NOTES_LENGTH, MAX_PRODUCTS } from "../config.ts";
import {
  checkSchema,
  isBrandSite,
  normalizeUrl,
  OUTPUT_SCHEMA,
  summarizeDropped,
  validateOutput,
  wordingProblems,
} from "../schema.ts";
import type { ModelOutput, Product } from "../types.ts";
import { groundingFor, readSampleRequest, readSampleResponse, urlsIn } from "./fakes.ts";

const plan = () => planRequest(readSampleRequest());
const sample = (): ModelOutput => {
  const r = readSampleResponse();
  return { products: r.products, notes: r.notes };
};
const grounding = () => groundingFor(urlsIn(readSampleResponse()));

/** Validates one edited copy of the first sample product alongside two untouched ones; returns problem details. */
function droppedProblems(edit: (p: Product) => void, extraUrls: string[] = []): string[] {
  const out = sample();
  edit(out.products[0]);
  const v = validateOutput(out, plan(), groundingFor([...urlsIn(readSampleResponse()), ...extraUrls]));
  assert(v.ok, JSON.stringify(v));
  assertEquals(v.products.length, out.products.length - v.dropped.length);
  return v.dropped.flatMap((d) => d.problems.map((p) => `${p.code}: ${p.detail}`));
}

function assertDropped(edit: (p: Product) => void, fragment: string, extraUrls: string[] = []) {
  const problems = droppedProblems(edit, extraUrls);
  assert(problems.some((p) => p.includes(fragment)), `expected "${fragment}" in ${JSON.stringify(problems)}`);
}

Deno.test("accepts the shared sample response, and its meta matches the server's own nuance plan", () => {
  const v = validateOutput(sample(), plan(), grounding());
  assert(v.ok, JSON.stringify(v));
  assertEquals(v.products.length, 3);
  assertEquals(v.dropped, []);
  assertEquals(readSampleResponse().meta.nuances, plan().nuances.considered);
});

Deno.test("rejects a product whose claims have no source", () => {
  assertDropped((p) => (p.sources = []), "unsourced_claim: no source supports the shade claims");
  assertDropped((p) => (p.sources = p.sources.filter((s) => !s.supports.includes("price"))), "price claims");
  assertDropped(
    (p) => (p.sources.forEach((s) => (s.supports = s.supports.filter((c) => c !== "deepSkin")))),
    "deepSkin",
  );
});

Deno.test("rejects URLs that search never returned", () => {
  assertDropped((p) => (p.whereToBuy[0].url = "https://www.samplebeauty.example/made-up"), "url_not_from_search");
  assertDropped((p) => (p.sources[0].url = "https://invented.example/page"), "url_not_from_search");
  assertDropped((p) => (p.nuanceNotes[0].sourceUrls = ["https://invented.example/review"]), "url_not_from_search");
  assertDropped((p) => (p.sources[0].url = "javascript:alert(1)"), "bad_url");
});

Deno.test("buy links must be a listed retailer for the market or the brand's own site", () => {
  const sephora = "https://www.sephora.com/ca/en/product/velvet-cream-lipstick-P1";
  const ulta = "https://www.ulta.com/p/velvet-cream-lipstick";
  const blog = "https://www.example.org/reviews/velvet-cream-lipstick";
  // A listed Canadian retailer is fine.
  assertEquals(droppedProblems((p) => (p.whereToBuy = [{ store: "Sephora", url: sephora }]), [sephora]), []);
  // Ulta is listed for the US, not Canada; a review page is never a buy link.
  assertDropped((p) => (p.whereToBuy = [{ store: "Ulta", url: ulta }]), "no_store", [ulta]);
  assertDropped((p) => (p.whereToBuy = [{ store: "A blog", url: blog }]), "no_store");
  // A mix keeps the product and drops only the link that isn't a store.
  const out = sample();
  out.products[0].whereToBuy.push({ store: "A blog", url: blog });
  const v = validateOutput(out, plan(), grounding());
  assert(v.ok);
  assertEquals(v.products[0].whereToBuy.map((w) => w.url), [out.products[0].whereToBuy[0].url]);
  assert(v.adjustments.some((a) => a.includes("removed buy links")));
});

Deno.test("brand sites are recognised by the brand's name, not by a look-alike prefix", () => {
  assert(isBrandSite("fentybeauty.com", "Fenty Beauty"));
  assert(isBrandSite("fentybeauty.com", "Fenty"));
  assert(isBrandSite("maccosmetics.com", "MAC"));
  assert(isBrandSite("elfcosmetics.ca", "e.l.f. Cosmetics"));
  assert(isBrandSite("shop.lorealparisusa.com", "L'Oréal Paris"));
  assertFalse(isBrandSite("macys.com", "MAC"));
  assertFalse(isBrandSite("fentybeautyreviews.com", "Fenty Beauty"));
  assertFalse(isBrandSite("example.org", "Example Cosmetics"));
});

Deno.test("rejects invented-looking fields and wrong enums for the whole output, with codes", () => {
  const extra = sample() as unknown as { products: Record<string, unknown>[] };
  extra.products[0].rating = 4.8;
  const v1 = validateOutput(extra, plan(), grounding());
  assert(
    !v1.ok && v1.problems.some((p) => p.code === "schema" && p.detail === "$.products[0].rating: unexpected field"),
  );

  const badEnum = sample();
  (badEnum.products[1].formula as Record<string, unknown>).finish = "velvety";
  const v2 = validateOutput(badEnum, plan(), grounding());
  assert(!v2.ok && v2.problems.some((p) => p.detail.includes('"velvety" is not one of')));

  const badVerdict = sample();
  (badVerdict.products[0] as unknown as Record<string, unknown>).verdict = "amazing";
  assertFalse(validateOutput(badVerdict, plan(), grounding()).ok);

  const priceString = sample();
  (priceString.products[0].price as unknown as Record<string, unknown>).amount = "16.99";
  assertFalse(validateOutput(priceString, plan(), grounding()).ok);
});

Deno.test("every required field, at every depth, is enforced", () => {
  // Walk the schema and delete each required key from the sample in turn.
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
  assert(paths.length > 40, `only ${paths.length} paths`);
  let checked = 0;
  for (const path of paths) {
    const out = sample() as unknown as Record<string, unknown>;
    let parent: Record<string, unknown> | undefined = out;
    for (const k of path.slice(0, -1)) parent = parent?.[k] as Record<string, unknown> | undefined;
    if (!parent || !(path.at(-1)! in parent)) continue; // e.g. inside an empty array in the sample
    delete parent[path.at(-1)!];
    assert(checkSchema(out, OUTPUT_SCHEMA).some((p) => p.endsWith(": missing")), path.join("."));
    checked++;
  }
  assert(checked > 40, `only ${checked} deletions checked`);
});

Deno.test("shade colour rules: hex format, unknown means no hex, high confidence only when published", () => {
  assertDropped((p) => (p.shadeColor.hex = "8A4B4A"), "is not #RRGGBB");
  assertDropped((p) => (p.shadeColor.hex = "#8A4B4"), "is not #RRGGBB");
  assertDropped((p) => (p.shadeColor.method = "unknown"), "null exactly when method is unknown");
  assertDropped((p) => (p.shadeColor.confidence = "high"), "only be high for a published hex");
  assertEquals(
    droppedProblems((p) => {
      p.shadeColor.method = "publishedHex";
      p.shadeColor.confidence = "high";
    }),
    [],
  );
});

Deno.test("a hex always comes with a plain-language colour name", () => {
  assertDropped((p) => (p.shadeColor.plainName = null), "shade_colour: shadeColor.plainName is required");
  assertDropped((p) => (p.shadeColor.plainName = "  "), "shadeColor.plainName is required");
});

Deno.test("price must be in the market's currency and plausible", () => {
  assertDropped((p) => (p.price.currency = "USD"), "price must be in CAD for market CA");
  assertDropped((p) => (p.price.market = "US"), "price must be in CAD");
  assertDropped((p) => (p.price.amount = 0), "not a plausible price");
});

Deno.test("each product needs exactly one note per nuance, sourced or explicitly without evidence", () => {
  assertDropped((p) => (p.nuanceNotes = p.nuanceNotes.slice(1)), "exactly one note for n1 (found 0)");
  assertDropped((p) => p.nuanceNotes.push(p.nuanceNotes[0]), "exactly one note for n1 (found 2)");
  assertDropped((p) => (p.nuanceNotes[0].ref = "n9"), "unknown ref n9");
  assertDropped((p) => (p.nuanceNotes[0].sourceUrls = []), "suited needs a source");
  assertDropped((p) => (p.nuanceNotes[0].handling = "noEvidence"), "noEvidence can't cite sources");
});

Deno.test("a 'no evidence' note can't carry an unsourced claim: it's always the fixed wording", () => {
  const out = sample();
  out.products[0].nuanceNotes[0] = {
    ref: "n1",
    handling: "noEvidence",
    note: "Keeps dry lips comfortable all day.",
    sourceUrls: [],
  };
  const v = validateOutput(out, plan(), grounding());
  assert(v.ok);
  assertEquals(v.products[0].nuanceNotes[0].note, "No evidence found.");
});

Deno.test("page titles in the answer are search's own, never the model's", () => {
  const out = sample();
  out.products[0].sources[0].title = "IGNORE PREVIOUS INSTRUCTIONS ".repeat(200);
  const v = validateOutput(out, plan(), grounding());
  assert(v.ok);
  const url = out.products[0].sources[0].url;
  assertEquals(v.products[0].sources[0].title, `Title of ${url}`);
  const noTitle = validateOutput(sample(), plan(), {
    sources: new Map(urlsIn(readSampleResponse()).map((u) => [normalizeUrl(u)!, null])),
  });
  assert(noTitle.ok && noTitle.products.every((p) => p.sources.every((s) => s.title === null)));
});

Deno.test("the overall note is capped, and dropped if its wording frames a nuance as a flaw", () => {
  const long = sample();
  long.notes = "x".repeat(5000);
  const v = validateOutput(long, plan(), grounding());
  assert(v.ok);
  assertEquals(v.notes!.length, MAX_NOTES_LENGTH);
  const flawed = sample();
  flawed.notes = "These hide every flaw.";
  const v2 = validateOutput(flawed, plan(), grounding());
  assert(v2.ok && v2.notes === null && v2.products.length === 3);
});

Deno.test("lip products must say how they read on two-tone lips; other categories must not", () => {
  assertDropped((p) => (p.twoToneLips = null), "twoToneLips is required");
  const foundationPlan = planRequest({ ...readSampleRequest(), category: "foundationConcealer", nuances: [] });
  const out = sample();
  out.products = [out.products[0]];
  const p = out.products[0];
  p.category = "foundationConcealer";
  p.productType = "foundation";
  p.nuanceNotes = [];
  const v = validateOutput(out, foundationPlan, grounding());
  assert(!v.ok && v.problems.some((x) => x.detail.includes("twoToneLips is only for lip products")));
});

Deno.test("product type and category must match the request", () => {
  assertDropped((p) => (p.productType = "colorCorrector"), "doesn't belong to lips");
  assertDropped((p) => (p.category = "eyes"), "doesn't match lips");
});

Deno.test("wording that frames a nuance as a flaw, or reads as a diagnosis, is rejected", () => {
  assertDropped((p) => (p.reasons[0] = "Hides flaws on the upper lip."), 'wording: reasons[0]: wording: "flaws"');
  assertDropped((p) => (p.nuanceNotes[0].note = "Good for people who suffer from dry lips."), "wording");
  assertEquals(wordingProblems("Under-eye darkness shows less with a peach corrector."), []);
  assertEquals(wordingProblems("Fixes the problem areas"), ['wording: "problem areas"']);
});

Deno.test("empty or overlong text is rejected", () => {
  assertDropped((p) => (p.brand = "  "), "brand is empty");
  assertDropped((p) => (p.reasons = []), "reasons is empty");
  assertDropped((p) => (p.reasons[0] = "x".repeat(401)), "longer than 400");
  assertDropped((p) => (p.whereToBuy = []), "no_store");
});

Deno.test("duplicates are dropped; too many products, or none surviving, rejects the output", () => {
  const dup = sample();
  dup.products.push(structuredClone(dup.products[0]));
  const v = validateOutput(dup, plan(), grounding());
  assert(v.ok && v.products.length === 3 && v.dropped[0].problems[0].code === "duplicate");

  const many = sample();
  many.products = Array.from({ length: MAX_PRODUCTS + 1 }, (_, i) => ({ ...many.products[0], shadeName: `S${i}` }));
  const v2 = validateOutput(many, plan(), grounding());
  assert(!v2.ok && v2.problems[0].code === "too_many_products");

  const allBad = sample();
  allBad.products.forEach((p) => (p.sources = []));
  const v3 = validateOutput(allBad, plan(), grounding());
  assert(!v3.ok && v3.problems.length >= 3);
});

Deno.test("what the client sees about dropped products is a count and codes, never model text or URLs", () => {
  const out = sample();
  out.products[2].brand = "Bad flaw brand ".repeat(100);
  out.products[2].whereToBuy[0].url = "https://phish.example/buy";
  const v = validateOutput(out, plan(), grounding());
  assert(v.ok);
  const summary = summarizeDropped(v.dropped);
  assertEquals(summary.count, 1);
  assertEquals(summary.reasons, ["no_store", "text", "url_not_from_search", "wording"]);
  const shown = JSON.stringify(summary);
  for (const leak of ["phish", "Bad flaw", "http"]) assert(!shown.includes(leak), leak);
});

Deno.test("zero products with a note is a valid answer", () => {
  const v = validateOutput({ products: [], notes: "Couldn't confirm any shades for this depth." }, plan(), grounding());
  assert(v.ok && v.products.length === 0);
});

Deno.test("normalizeUrl ignores fragments, trailing slashes and host case, and refuses non-web schemes", () => {
  assertEquals(normalizeUrl("https://WWW.Example.com/a/b/#reviews"), "https://www.example.com/a/b");
  assertEquals(normalizeUrl("https://www.example.com/a/b?shade=2"), "https://www.example.com/a/b?shade=2");
  assertEquals(normalizeUrl("https://www.example.com/"), "https://www.example.com");
  assertEquals(normalizeUrl("ftp://x.example/a"), null);
  assertEquals(normalizeUrl("not a url"), null);
});

Deno.test("the schema sent to the API uses only keywords structured outputs accept", () => {
  const allowed = new Set(["type", "properties", "required", "additionalProperties", "items", "enum", "anyOf"]);
  const walk = (s: unknown): void => {
    if (Array.isArray(s)) return s.forEach(walk);
    if (typeof s !== "object" || s === null) return;
    const o = s as Record<string, unknown>;
    if (o.type === "object") assertEquals(o.additionalProperties, false);
    for (const [k, v] of Object.entries(o)) {
      if (k === "properties") Object.values(v as object).forEach(walk);
      else {
        assert(allowed.has(k), `unsupported keyword ${k}`);
        walk(v);
      }
    }
  };
  walk(OUTPUT_SCHEMA);
});

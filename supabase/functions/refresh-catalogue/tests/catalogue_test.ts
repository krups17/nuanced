import { assert, assertEquals } from "@std/assert";
import { mergeCell, shadeKey } from "../catalogue.ts";
import { validateOutput } from "../schema.ts";
import type { ModelProduct, ProductRow, ShadeRow } from "../types.ts";
import { cellById, groundingFor, readCellOutput, twoToneCell, urlsIn } from "./fakes.ts";

const T1 = new Date("2026-12-01T10:00:00Z");
const T2 = new Date("2026-12-08T10:00:00Z");

function validated(): ModelProduct[] {
  const v = validateOutput(readCellOutput(), twoToneCell(), groundingFor(urlsIn(readCellOutput())));
  if (!v.ok) throw new Error(JSON.stringify(v.problems));
  return v.products;
}

Deno.test("a first run adds every product and shade, keyed by brand, product and shade", () => {
  const m = mergeCell(twoToneCell(), validated(), [], [], T1);
  assertEquals(m.products.map((p) => p.id), [
    "example-cosmetics/satin-lip-liner",
    "placeholder-labs/water-lip-tint",
    "sample-beauty/velvet-cream-lipstick",
  ]);
  assertEquals(m.shades.map((s) => s.id), [
    "example-cosmetics/satin-lip-liner/espresso",
    "placeholder-labs/water-lip-tint/berry-wash",
    "sample-beauty/velvet-cream-lipstick/cocoa-rose",
    "sample-beauty/velvet-cream-lipstick/deep-fig",
  ]);
  assertEquals(m.stats, {
    productsAdded: 3,
    productsUpdated: 0,
    productsMarkedStale: 0,
    shadesAdded: 4,
    shadesUpdated: 0,
    shadesMarkedStale: 0,
  });
  const lipstick = m.products[2];
  assertEquals(lipstick.cells, ["lips-twotone:CA"]);
  assertEquals(lipstick.markets, ["CA"]);
  assertEquals(lipstick.offers.CA?.price, 16.99);
  assertEquals(lipstick.first_seen_at, T1.toISOString());
  assertEquals(lipstick.stale, false);
});

Deno.test("a later run updates in place, keeps what was known before, and never resets first_seen_at", () => {
  const first = mergeCell(twoToneCell(), validated(), [], [], T1);
  const again = validated();
  again[0].formula.finish = "unknown";
  again[0].formula.coverage = "medium";
  again[0].price.amount = null;
  again[0].range.shadeCount = null;
  const second = mergeCell(twoToneCell(), again, first.products, first.shades, T2);
  const lipstick = second.products.find((p) => p.id === "sample-beauty/velvet-cream-lipstick")!;
  assertEquals(lipstick.formula.finish, "satin", "an unknown doesn't overwrite a known finish");
  assertEquals(lipstick.formula.coverage, "medium", "a new known value wins");
  assertEquals(lipstick.offers.CA?.price, 16.99, "a missing price keeps the last known one");
  assertEquals(lipstick.range_info.shadeCount, 24);
  assertEquals(lipstick.first_seen_at, T1.toISOString());
  assertEquals(lipstick.last_verified_at, T2.toISOString());
  assertEquals(second.stats.productsUpdated, 3);
  assertEquals(second.stats.productsAdded, 0);
});

Deno.test("what a cell no longer lists is marked stale (only once no cell lists it), never deleted", () => {
  const cell = twoToneCell();
  const first = mergeCell(cell, validated(), [], [], T1);
  // The liner and its shade are also listed by another cell.
  const liner = first.products.find((p) => p.id === "example-cosmetics/satin-lip-liner")!;
  liner.cells = [...liner.cells, "base:CA:lips:deep:warm"];
  const espresso = first.shades.find((s) => s.product_id === liner.id)!;
  espresso.cells = [...espresso.cells, "base:CA:lips:deep:warm"];
  const onlyLipstick = validated().filter((p) => p.brand === "Sample Beauty");
  onlyLipstick[0].shades = onlyLipstick[0].shades.slice(0, 1); // Deep Fig not seen this time
  const second = mergeCell(cell, onlyLipstick, first.products, first.shades, T2);

  const byId = new Map(second.products.map((p) => [p.id, p]));
  assertEquals(byId.get("placeholder-labs/water-lip-tint")?.stale, true);
  assertEquals(byId.get("placeholder-labs/water-lip-tint")?.cells, []);
  assertEquals(byId.get("example-cosmetics/satin-lip-liner")?.stale, false, "still listed by another cell");
  assertEquals(byId.get("example-cosmetics/satin-lip-liner")?.cells, ["base:CA:lips:deep:warm"]);
  const shades = new Map(second.shades.map((s) => [s.id, s]));
  assertEquals(shades.get("sample-beauty/velvet-cream-lipstick/deep-fig")?.stale, true);
  assertEquals(shades.get("sample-beauty/velvet-cream-lipstick/cocoa-rose")?.stale, false);
  assertEquals(second.stats.productsMarkedStale, 1);
  assertEquals(second.stats.shadesMarkedStale, 2, "Deep Fig and the tint's only shade");

  // Seen again later: no longer stale.
  const third = mergeCell(cell, validated(), second.products, second.shades, T2);
  assert(third.products.every((p) => !p.stale) && third.shades.every((s) => !s.stale));
});

Deno.test("offers are kept per market: a US cell adds a US offer without touching the Canadian one", () => {
  const ca = mergeCell(twoToneCell(), validated(), [], [], T1);
  const us = validated().filter((p) => p.brand === "Sample Beauty");
  us[0].price = { amount: 14, currency: "USD", market: "US" };
  us[0].whereToBuy = [{ store: "Ulta", url: "https://www.ulta.com/p/sample-velvet" }];
  const merged = mergeCell(cellById("lips-twotone:US"), us, ca.products, ca.shades, T2);
  const lipstick = merged.products.find((p) => p.id === "sample-beauty/velvet-cream-lipstick")!;
  assertEquals(lipstick.markets, ["CA", "US"]);
  assertEquals(lipstick.offers.CA?.price, 16.99);
  assertEquals(lipstick.offers.US, { price: 14, currency: "USD", buyLinks: us[0].whereToBuy });
  assertEquals(lipstick.cells, ["lips-twotone:CA", "lips-twotone:US"]);
});

Deno.test("a published hex isn't replaced by a later estimate; a later published one replaces an estimate", () => {
  const products = validated();
  products[0].shades[0].shadeColor = {
    hex: "#8A4C4B",
    plainName: "medium rosy brown",
    method: "publishedHex",
    confidence: "high",
  };
  const first = mergeCell(twoToneCell(), products, [], [], T1);
  const estimate = validated(); // Cocoa Rose as an estimate again
  const second = mergeCell(twoToneCell(), estimate, first.products, first.shades, T2);
  const cocoa = second.shades.find((s) => s.id === shadeKey("sample-beauty/velvet-cream-lipstick", "Cocoa Rose"))!;
  assertEquals(cocoa.shade_color.hex, "#8A4C4B");
  const fig = second.shades.find((s) => s.id.endsWith("/deep-fig"))!;
  assertEquals(fig.shade_color.method, "estimatedFromShadeDescription");
});

Deno.test("nuance notes are replaced only for the nuances this cell is about; sources merge without repeats", () => {
  const first = mergeCell(twoToneCell(), validated(), [], [], T1);
  const lipstick = first.products.find((p) => p.id === "sample-beauty/velvet-cream-lipstick")!;
  lipstick.nuance_notes.push({
    kind: "dryness",
    handling: "suited",
    note: "Comfortable.",
    sourceUrls: ["https://x.example/r"],
  });
  const again = validated();
  again[0].nuanceNotes[0].note = "Covers both lips.";
  const second = mergeCell(twoToneCell(), again, first.products, first.shades, T2);
  const updated = second.products.find((p) => p.id === lipstick.id)!;
  assertEquals(updated.nuance_notes.map((n) => `${n.kind}: ${n.note}`), [
    "dryness: Comfortable.",
    "twoToneLips: Covers both lips.",
  ]);
  assertEquals(updated.sources.length, lipstick.sources.length, "same URLs, no duplicates");
});

Deno.test("merging is deterministic", () => {
  const a = mergeCell(twoToneCell(), validated(), [], [], T1);
  const b = mergeCell(twoToneCell(), [...validated()].reverse(), [], [], T1);
  assertEquals(a, b);
});

Deno.test("the Swift sample catalogue has exactly the row fields this function writes", () => {
  const rows = mergeCell(twoToneCell(), validated(), [], [], T1);
  const sample = JSON.parse(
    Deno.readTextFileSync(
      new URL("../../../../Packages/Recs/Sources/Recs/Resources/sample-catalogue.json", import.meta.url),
    ),
  ) as (ProductRow & { shades: ShadeRow[] })[];
  const productKeys = Object.keys(rows.products[0]).sort();
  const shadeKeys = Object.keys(rows.shades[0]).sort();
  assert(sample.length > 0);
  for (const p of sample) {
    const { shades, ...product } = p;
    assertEquals(Object.keys(product).sort(), productKeys, p.id);
    for (const s of shades) assertEquals(Object.keys(s).sort(), shadeKeys, s.id);
    assertEquals(Object.keys(product.formula).sort(), Object.keys(rows.products[0].formula).sort(), p.id);
    assertEquals(Object.keys(product.range_info).sort(), Object.keys(rows.products[0].range_info).sort(), p.id);
  }
});

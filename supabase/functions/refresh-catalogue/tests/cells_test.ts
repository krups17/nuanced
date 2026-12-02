import { assert, assertEquals } from "@std/assert";
import { allCells, cellsDue, type CellState, DEPTH_BANDS } from "../cells.ts";
import { DEPTHS, PRODUCT_TYPES_BY_CATEGORY } from "../types.ts";

Deno.test("the cell list covers every category, market, depth band and undertone group, plus nuance cells", () => {
  const cells = allCells();
  assertEquals(new Set(cells.map((c) => c.id)).size, cells.length, "ids are unique");
  const base = cells.filter((c) => c.id.startsWith("base:"));
  assertEquals(base.length, 2 * 4 * 4 * 4);
  assertEquals(cells.length, 150);
  assert(base.some((c) => c.undertone === "olive" && c.depthBand === "deepest"), "olive is its own group");
  for (const id of ["corrector:CA:deepest", "undereye:US:light", "lips-twotone:CA", "lips-deep:US:deep"]) {
    assert(cells.some((c) => c.id === id), id);
  }
  assertEquals(
    cells.filter((c) => c.id.startsWith("corrector:")).every((c) => c.productTypes.join() === "colorCorrector"),
    true,
  );
  // Base foundation cells leave correctors to their own cells.
  assert(
    base.filter((c) => c.category === "foundationConcealer").every((c) => !c.productTypes.includes("colorCorrector")),
  );
});

Deno.test("depth bands cover all ten depths once, and the deep end has two bands of its own", () => {
  const banded = Object.values(DEPTH_BANDS).flat();
  assertEquals([...banded].sort(), [...DEPTHS].sort());
  assertEquals(DEPTH_BANDS.deep, ["deep", "veryDeep"]);
  assertEquals(DEPTH_BANDS.deepest, ["extraDeep", "ultraDeep"]);
});

Deno.test("every cell asks only for product types of its own category", () => {
  for (const c of allCells()) {
    for (const t of c.productTypes) {
      assert((PRODUCT_TYPES_BY_CATEGORY[c.category] as readonly string[]).includes(t), c.id);
    }
    assert(c.productTypes.length > 0, c.id);
  }
});

Deno.test("cells never tried come first, then the ones tried longest ago, ties broken by id", () => {
  const cells = allCells().slice(0, 4);
  const [a, b, c, d] = cells;
  const states = new Map<string, CellState>([
    [a.id, { lastAttemptedAt: "2026-12-01T10:00:00Z" }],
    [b.id, { lastAttemptedAt: "2026-11-30T10:00:00Z" }],
    [c.id, { lastAttemptedAt: null }],
    // d never tried either (no row).
  ]);
  const neverTried = [c.id, d.id].sort();
  assertEquals(cellsDue(cells, states).map((x) => x.id), [...neverTried, b.id, a.id]);
});

Deno.test("the order is the same however the input is ordered, and equal times fall back to id", () => {
  const cells = allCells().slice(0, 6);
  const same = "2026-12-01T10:00:00Z";
  const states = new Map<string, CellState>(cells.map((c) => [c.id, { lastAttemptedAt: same }]));
  // Same instant written differently.
  states.set(cells[3].id, { lastAttemptedAt: "2026-12-01T10:00:00.000+00:00" });
  const forward = cellsDue(cells, states).map((c) => c.id);
  const backward = cellsDue([...cells].reverse(), states).map((c) => c.id);
  assertEquals(forward, backward);
  assertEquals(forward, [...forward].sort());
});

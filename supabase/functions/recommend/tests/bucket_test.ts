import { assert, assertEquals, assertMatch, assertNotEquals } from "@std/assert";
import { cacheKey, planRequest } from "../bucket.ts";
import type { RecRequest } from "../types.ts";
import { readSampleRequest } from "./fakes.ts";

const base = (): RecRequest => readSampleRequest();
const keyOf = (r: RecRequest) => cacheKey(planRequest(r));

Deno.test("cache key is a sha-256 hex string", async () => {
  assertMatch((await keyOf(base()))!, /^recs:[0-9a-f]{64}$/);
});

Deno.test("the sample request lands in the expected buckets", () => {
  assertEquals(planRequest(base()).bucket, {
    depth: "extraDeep",
    depthConfirmed: true,
    undertone: "neutral",
    redness: "balanced",
    chroma: "muted",
    contrast: "high",
    lipDepth: "similar",
  });
});

Deno.test("raw values inside the same bucket share a key", async () => {
  const b = {
    ...base(),
    undertoneScore: 0.35,
    rednessScore: 0.1,
    chromaScore: -0.9,
    skinLab: { l: 36, a: 12, b: 18 },
    upperLipLab: { l: 30, a: 11, b: 10 },
    lowerLipLab: { l: 41, a: 20, b: 11 },
  };
  assertEquals(await keyOf(base()), await keyOf(b));
});

Deno.test("anything that changes the prompt changes the key", async () => {
  const k = await keyOf(base());
  const variants: Partial<RecRequest>[] = [
    { depth: "veryDeep" },
    { depth: "ultraDeep" },
    { depthConfirmed: false },
    { undertoneScore: 0.6 },
    { undertoneScore: null },
    { rednessScore: 1.2 },
    { rednessScore: -0.5 },
    { rednessScore: null },
    { chromaScore: 0 },
    { chromaScore: null },
    { contrast: "low" },
    { contrast: null },
    { market: "US" },
    { budget: "prestige" },
    { budget: null },
    { upperLipLab: { l: 20, a: 12, b: 10 }, lowerLipLab: { l: 26, a: 20, b: 10 } },
    { nuances: [] },
    {
      nuances: [
        { kind: "twoToneLips", area: "lips", severity: "pronounced", source: "scan" },
        { kind: "dryness", area: "lips", source: "user" },
      ],
    },
  ];
  const keys = new Set<string | null>([k]);
  for (const v of variants) {
    const vk = await keyOf({ ...base(), ...v });
    assertNotEquals(vk, k, JSON.stringify(v));
    keys.add(vk);
  }
  assertEquals(keys.size, variants.length + 1, "every variant gets its own key");
});

Deno.test("every deep level is its own bucket", async () => {
  const deepLevels = ["deep", "veryDeep", "extraDeep", "ultraDeep"] as const;
  const keys = await Promise.all(deepLevels.map((depth) => keyOf({ ...base(), depth })));
  assertEquals(new Set(keys).size, deepLevels.length);
});

Deno.test("scores are graded with ToneProfile's thresholds (±0.4 slightly, ±1 clearly)", () => {
  const u = (s: number | null) => planRequest({ ...base(), undertoneScore: s }).bucket.undertone;
  assertEquals([u(-2), u(-1), u(-0.4), u(-0.39), u(0.39), u(0.4), u(1), u(3), u(null)], [
    "cool",
    "cool",
    "coolNeutral",
    "neutral",
    "neutral",
    "warmNeutral",
    "warm",
    "warm",
    "unknown",
  ]);
  const r = (s: number | null) => planRequest({ ...base(), rednessScore: s }).bucket.redness;
  assertEquals([r(-1.5), r(-0.4), r(0), r(0.4), r(1), r(null)], [
    "olive",
    "slightlyOlive",
    "balanced",
    "slightlyRosy",
    "rosy",
    "unknown",
  ]);
  const c = (s: number | null) => planRequest({ ...base(), chromaScore: s }).bucket.chroma;
  assertEquals([c(-1), c(-0.4), c(0), c(0.4), c(null)], ["muted", "muted", "balanced", "clear", "unknown"]);
});

Deno.test("lip depth is relative to the skin, not absolute", () => {
  const lipDepth = (skinL: number, lipL: number) =>
    planRequest({
      ...base(),
      skinLab: { l: skinL, a: 12, b: 18 },
      upperLipLab: { l: lipL, a: 15, b: 10 },
      lowerLipLab: { l: lipL, a: 15, b: 10 },
    }).bucket.lipDepth;
  // Same lip L*, different skin: lighter than deep skin, much deeper than fair skin.
  assertEquals(lipDepth(30, 40), "lighter");
  assertEquals(lipDepth(70, 40), "muchDeeper");
  assertEquals(lipDepth(40, 40), "similar");
  assertEquals(lipDepth(45, 36), "deeper");
});

Deno.test("contrast is left out for foundation; lip depth only for lips", () => {
  const f = planRequest({ ...base(), category: "foundationConcealer" }).bucket;
  assertEquals([f.contrast, f.lipDepth], [null, null]);
  const noLips = planRequest({ ...base(), upperLipLab: null, lowerLipLab: null, contrast: null }).bucket;
  assertEquals([noLips.contrast, noLips.lipDepth], ["unknown", "unknown"]);
});

Deno.test("the stored bucket holds no raw scan values", () => {
  const stored = JSON.stringify(planRequest(base()).bucket);
  for (const raw of ["38.2", "13.1", "19.4", "0.3", "0.2", "-0.4", "43.5"]) assert(!stored.includes(raw), raw);
});

Deno.test("nuances are deduplicated, merged to the most prominent severity and given stable refs", () => {
  const plan = planRequest({
    ...base(),
    category: "foundationConcealer",
    nuances: [
      { kind: "underEyeDarkness", area: "underEye", severity: "subtle", source: "scan" },
      { kind: "fineLines", area: "underEye", source: "user" },
      { kind: "underEyeDarkness", area: "underEye", severity: "pronounced", source: "user" },
    ],
  });
  assertEquals(plan.nuances.considered, [
    { ref: "n1", kind: "fineLines", area: "underEye", severity: null, detail: null },
    { ref: "n2", kind: "underEyeDarkness", area: "underEye", severity: "pronounced", detail: null },
  ]);
});

Deno.test("order of nuances in the request doesn't change the key", async () => {
  const r = base();
  assertEquals(await keyOf(r), await keyOf({ ...r, nuances: [...r.nuances!].reverse() }));
});

Deno.test("nuances that don't apply to the category are skipped with a neutral reason", () => {
  const plan = planRequest({
    ...base(),
    nuances: [
      { kind: "visiblePores", area: "cheeks", source: "scan" },
      { kind: "darkSpots", source: "scan" },
      { kind: "twoToneLips", area: "lips", source: "scan" },
    ],
  });
  assertEquals(plan.nuances.considered.map((n) => n.kind), ["twoToneLips"]);
  assertEquals(plan.nuances.skipped.map((s) => s.reason), [
    "Not a factor for lip products: dark spots.",
    "Not a factor for lip products: visible pores on the cheeks.",
  ]);
});

Deno.test("free-text and unrecognised nuances stay out of the shared cache", async () => {
  assertEquals(await keyOf({ ...base(), nuances: [{ kind: "other", detail: "freckles", source: "user" }] }), null);
  assertEquals(await keyOf({ ...base(), nuances: [{ kind: "freckles", source: "user" }] }), null);
  assertEquals(await keyOf({ ...base(), nuances: [{ kind: "dryness", area: "chin", source: "user" }] }), null);
  // Still considered for the prompt.
  assertEquals(
    planRequest({ ...base(), nuances: [{ kind: "freckles", source: "user" }] }).nuances.considered.length,
    1,
  );
});

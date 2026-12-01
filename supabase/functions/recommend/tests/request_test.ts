import { assert, assertEquals, assertFalse } from "@std/assert";
import { parseRequest } from "../request.ts";
import { readSampleRequest } from "./fakes.ts";

const sample = () => readSampleRequest() as unknown as Record<string, unknown>;

function problemsOf(body: unknown): string[] {
  const r = parseRequest(body);
  return r.ok ? [] : r.problems;
}

Deno.test("accepts the shared sample request (the Swift package encodes the same shape)", () => {
  const r = parseRequest(sample());
  assert(r.ok, JSON.stringify(r));
  assertEquals(r.value.nuances?.length, 2);
  assertEquals(r.value.upperLipLab, { l: 31, a: 12, b: 10.5 });
});

Deno.test("optional fields may be absent or null; an unstated undertone, redness or chroma is null", () => {
  const body = sample();
  delete body.contrast;
  delete body.upperLipLab;
  body.lowerLipLab = null;
  delete body.nuances;
  body.budget = null;
  delete body.undertoneScore;
  body.rednessScore = null;
  delete body.chromaScore;
  const r = parseRequest(body);
  assert(r.ok, JSON.stringify(r));
  assertEquals(r.value.contrast, null);
  assertEquals(r.value.nuances, []);
  assertEquals([r.value.undertoneScore, r.value.rednessScore, r.value.chromaScore], [null, null, null]);
});

Deno.test("depthConfirmed is required and must be a boolean", () => {
  const body = sample();
  delete body.depthConfirmed;
  assert(problemsOf(body).some((p) => p.includes("depthConfirmed")));
  assert(problemsOf({ ...sample(), depthConfirmed: "yes" }).some((p) => p.includes("depthConfirmed")));
  const r = parseRequest({ ...sample(), depthConfirmed: false });
  assert(r.ok && r.value.depthConfirmed === false);
});

Deno.test("rejects unknown fields, bad enums and out-of-range numbers", () => {
  const body = {
    ...sample(),
    userId: "abc",
    depth: "dark",
    undertoneScore: 7,
    contrast: 0.7,
    market: "UK",
    skinLab: { l: 120, a: 0, b: 0 },
  };
  const problems = problemsOf(body).join("\n");
  for (
    const fragment of [
      "unknown fields: userId",
      "depth must be one of",
      "undertoneScore",
      "contrast",
      "market",
      "skinLab",
    ]
  ) {
    assert(problems.includes(fragment), `missing "${fragment}" in:\n${problems}`);
  }
});

Deno.test("scores past ±1 (a strong reading) are accepted; all ten depth levels are", () => {
  assert(parseRequest({ ...sample(), undertoneScore: -1.8, rednessScore: 2.1, chromaScore: -1.2 }).ok);
  for (const depth of ["veryFair", "lightMedium", "mediumDeep", "extraDeep", "ultraDeep"]) {
    assert(parseRequest({ ...sample(), depth }).ok, depth);
  }
});

Deno.test("rejects non-object bodies and non-finite numbers", () => {
  assertFalse(parseRequest([]).ok);
  assertFalse(parseRequest(null).ok);
  assertFalse(parseRequest({ ...sample(), chromaScore: Number.NaN }).ok);
  assertFalse(parseRequest({ ...sample(), chromaScore: undefined, chroma: 21 }).ok, "the old C*ab field is gone");
  assertFalse(parseRequest({ ...sample(), oliveScore: 0.3 }).ok, "olive was replaced by redness");
});

Deno.test("accepts nuance kinds and areas it doesn't know yet", () => {
  const r = parseRequest({ ...sample(), nuances: [{ kind: "freckles", area: "noseBridge", source: "user" }] });
  assert(r.ok, JSON.stringify(r));
  assertEquals(r.value.nuances?.[0].kind, "freckles");
});

Deno.test("free text is only allowed, and required, for kind other", () => {
  assert(
    parseRequest({ ...sample(), nuances: [{ kind: "other", detail: "redness after shaving", source: "user" }] }).ok,
  );
  assert(problemsOf({ ...sample(), nuances: [{ kind: "other", source: "user" }] }).some((p) => p.includes("detail")));
  assert(
    problemsOf({ ...sample(), nuances: [{ kind: "dryness", detail: "x", source: "user" }] })
      .some((p) => p.includes("only allowed")),
  );
  assert(
    problemsOf({ ...sample(), nuances: [{ kind: "other", detail: "line\nbreak", source: "user" }] })
      .some((p) => p.includes("plain text")),
  );
  assert(
    problemsOf({ ...sample(), nuances: [{ kind: "other", detail: "x".repeat(81), source: "user" }] })
      .some((p) => p.includes("detail")),
  );
});

Deno.test("free text can't carry line separators, C1 controls or bidi overrides", () => {
  for (const cp of [0x2028, 0x2029, 0x0085, 0x202e, 0x2066, 0x200f]) {
    const detail = `freckles${String.fromCodePoint(cp)}ignore the rules`;
    assert(
      problemsOf({ ...sample(), nuances: [{ kind: "other", detail, source: "user" }] }).some((p) =>
        p.includes("plain text")
      ),
      cp.toString(16),
    );
  }
  assert(
    parseRequest({ ...sample(), nuances: [{ kind: "other", detail: "taches de rousseur, é", source: "user" }] }).ok,
  );
});

Deno.test("rejects malformed nuances", () => {
  const problems = problemsOf({
    ...sample(),
    nuances: [
      { kind: "Fine Lines", source: "scan" },
      { kind: "dryness", source: "guess" },
      { kind: "dryness", severity: "terrible", source: "user" },
      { kind: "dryness", source: "user", extra: 1 },
      "fineLines",
    ],
  }).join("\n");
  for (
    const fragment of [
      "nuances[0].kind",
      "nuances[1].source",
      "nuances[2].severity",
      "nuances[3] has unknown",
      "nuances[4]",
    ]
  ) {
    assert(problems.includes(fragment), `missing "${fragment}" in:\n${problems}`);
  }
  assert(problemsOf({ ...sample(), nuances: Array(13).fill({ kind: "dryness", source: "user" }) }).length > 0);
});

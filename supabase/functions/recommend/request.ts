import { MAX_NUANCE_DETAIL_LENGTH, MAX_NUANCES } from "./config.ts";
import { hasUnsafeCharacters } from "./text.ts";
import {
  BUDGETS,
  CATEGORIES,
  CONTRAST_LEVELS,
  DEPTHS,
  type Lab,
  MARKETS,
  type Nuance,
  NUANCE_SEVERITIES,
  NUANCE_SOURCES,
  type RecRequest,
} from "./types.ts";

export type Parsed<T> = { ok: true; value: T } | { ok: false; problems: string[] };

const TOP_LEVEL_KEYS = new Set([
  "depth",
  "depthConfirmed",
  "undertoneScore",
  "rednessScore",
  "chromaScore",
  "contrast",
  "skinLab",
  "upperLipLab",
  "lowerLipLab",
  "nuances",
  "market",
  "category",
  "budget",
]);
const NUANCE_KEYS = new Set(["kind", "area", "severity", "source", "detail"]);
const SCORE_LIMIT = 5;
/** Kind and area identifiers, known or not. Keeps arbitrary text out of the parts that aren't free text. */
const IDENTIFIER = /^[a-z][A-Za-z0-9]{0,39}$/;

function isRecord(v: unknown): v is Record<string, unknown> {
  return typeof v === "object" && v !== null && !Array.isArray(v);
}

function number(
  body: Record<string, unknown>,
  key: string,
  min: number,
  max: number,
  problems: string[],
): number {
  const v = body[key];
  if (typeof v !== "number" || !Number.isFinite(v) || v < min || v > max) {
    problems.push(`${key} must be a number from ${min} to ${max}`);
    return NaN;
  }
  return v;
}

/** Null when absent or null: the profile couldn't state it. */
function optionalScore(body: Record<string, unknown>, key: string, problems: string[]): number | null {
  return body[key] === undefined || body[key] === null ? null : number(body, key, -SCORE_LIMIT, SCORE_LIMIT, problems);
}

function oneOf<T extends string>(v: unknown, allowed: readonly T[], name: string, problems: string[]): T {
  if (typeof v !== "string" || !(allowed as readonly string[]).includes(v)) {
    problems.push(`${name} must be one of: ${allowed.join(", ")}`);
  }
  return v as T;
}

function lab(v: unknown, name: string, problems: string[]): Lab | null {
  if (!isRecord(v)) {
    problems.push(`${name} must be an object {l, a, b}`);
    return null;
  }
  const extra = Object.keys(v).filter((k) => !["l", "a", "b"].includes(k));
  if (extra.length) problems.push(`${name} has unknown fields: ${extra.join(", ")}`);
  const ok = (x: unknown, lo: number, hi: number) => typeof x === "number" && Number.isFinite(x) && x >= lo && x <= hi;
  if (!ok(v.l, 0, 100) || !ok(v.a, -128, 128) || !ok(v.b, -128, 128)) {
    problems.push(`${name} must have l in 0…100 and a, b in −128…128`);
    return null;
  }
  return { l: v.l as number, a: v.a as number, b: v.b as number };
}

function optionalLab(body: Record<string, unknown>, key: string, problems: string[]): Lab | null {
  return body[key] === undefined || body[key] === null ? null : lab(body[key], key, problems);
}

function nuance(v: unknown, i: number, problems: string[]): Nuance | null {
  const name = `nuances[${i}]`;
  if (!isRecord(v)) {
    problems.push(`${name} must be an object`);
    return null;
  }
  const extra = Object.keys(v).filter((k) => !NUANCE_KEYS.has(k));
  if (extra.length) problems.push(`${name} has unknown fields: ${extra.join(", ")}`);
  if (typeof v.kind !== "string" || !IDENTIFIER.test(v.kind)) {
    problems.push(`${name}.kind must be an identifier such as "fineLines"`);
  }
  const area = v.area ?? null;
  if (area !== null && (typeof area !== "string" || !IDENTIFIER.test(area))) {
    problems.push(`${name}.area must be an identifier such as "underEye"`);
  }
  const severity = v.severity ?? null;
  if (severity !== null) oneOf(severity, NUANCE_SEVERITIES, `${name}.severity`, problems);
  oneOf(v.source, NUANCE_SOURCES, `${name}.source`, problems);
  const detail = v.detail ?? null;
  if (v.kind === "other") {
    // Free text is quoted into a prompt line, so it must not break the line or hide what it says.
    if (
      typeof detail !== "string" || detail.trim().length === 0 || detail.length > MAX_NUANCE_DETAIL_LENGTH ||
      hasUnsafeCharacters(detail)
    ) {
      problems.push(`${name}.detail must be 1–${MAX_NUANCE_DETAIL_LENGTH} characters of plain text for kind "other"`);
    }
  } else if (detail !== null) {
    problems.push(`${name}.detail is only allowed for kind "other"`);
  }
  return {
    kind: v.kind as string,
    area: area as string | null,
    severity: severity as Nuance["severity"],
    source: v.source as Nuance["source"],
    detail: typeof detail === "string" ? detail.trim() : null,
  };
}

/** Validates the request body. Unknown fields are rejected so a drifted client fails loudly. */
export function parseRequest(body: unknown): Parsed<RecRequest> {
  if (!isRecord(body)) return { ok: false, problems: ["body must be a JSON object"] };
  const problems: string[] = [];
  const extra = Object.keys(body).filter((k) => !TOP_LEVEL_KEYS.has(k));
  if (extra.length) problems.push(`unknown fields: ${extra.join(", ")}`);

  const depth = oneOf(body.depth, DEPTHS, "depth", problems);
  if (typeof body.depthConfirmed !== "boolean") problems.push("depthConfirmed must be true or false");
  // ±1 means "clearly"; stronger readings go past it, so only absurd values are rejected.
  const undertoneScore = optionalScore(body, "undertoneScore", problems);
  const rednessScore = optionalScore(body, "rednessScore", problems);
  const chromaScore = optionalScore(body, "chromaScore", problems);
  const contrast = body.contrast === undefined || body.contrast === null
    ? null
    : oneOf(body.contrast, CONTRAST_LEVELS, "contrast", problems);
  const skinLab = lab(body.skinLab, "skinLab", problems);
  const upperLipLab = optionalLab(body, "upperLipLab", problems);
  const lowerLipLab = optionalLab(body, "lowerLipLab", problems);
  const market = oneOf(body.market, MARKETS, "market", problems);
  const category = oneOf(body.category, CATEGORIES, "category", problems);
  const budget = body.budget === undefined || body.budget === null
    ? null
    : oneOf(body.budget, BUDGETS, "budget", problems);

  let nuances: Nuance[] = [];
  if (body.nuances !== undefined && body.nuances !== null) {
    if (!Array.isArray(body.nuances)) {
      problems.push("nuances must be an array");
    } else if (body.nuances.length > MAX_NUANCES) {
      problems.push(`nuances may have at most ${MAX_NUANCES} entries`);
    } else {
      nuances = body.nuances.map((n, i) => nuance(n, i, problems)).filter((n): n is Nuance => n !== null);
    }
  }

  if (problems.length) return { ok: false, problems };
  return {
    ok: true,
    value: {
      depth,
      depthConfirmed: body.depthConfirmed as boolean,
      undertoneScore,
      rednessScore,
      chromaScore,
      contrast,
      skinLab: skinLab!,
      upperLipLab,
      lowerLipLab,
      nuances,
      market,
      category,
      budget,
    },
  };
}

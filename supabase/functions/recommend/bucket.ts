import { MODEL, PROMPT_VERSION } from "./config.ts";
import { type NuancePlan, planNuances } from "./nuances.ts";
import type { Budget, Category, ContrastLevel, Depth, Market, RecRequest } from "./types.ts";

// Bucket edges. Provisional, not validated on real scans. The scores use ToneProfile's own label thresholds
// (±0.4 "slightly", ±1 "clearly"), so the words in the prompt match what the app shows. The scores are
// relative to the person's depth and lip depth is relative to their skin, so no bucket is a coarser copy of
// depth.
export const BUCKET_EDGES = {
  slightScore: 0.4,
  clearScore: 1,
  /** (skin L*+16) / (mean lip L*+16) edges: lighter | similar | deeper | muchDeeper than the skin. */
  lipDepthRatio: [0.95, 1.1, 1.3],
} as const;

export type Undertone = "cool" | "coolNeutral" | "neutral" | "warmNeutral" | "warm" | "unknown";
export type Redness = "olive" | "slightlyOlive" | "balanced" | "slightlyRosy" | "rosy" | "unknown";

export interface ProfileBucket {
  depth: Depth;
  depthConfirmed: boolean;
  undertone: Undertone;
  redness: Redness;
  chroma: "muted" | "balanced" | "clear" | "unknown";
  /** Not used for foundation/concealer, where it doesn't change the pick. */
  contrast: ContrastLevel | "unknown" | null;
  /** Lips only. */
  lipDepth: "lighter" | "similar" | "deeper" | "muchDeeper" | "unknown" | null;
}

export interface RecPlan {
  bucket: ProfileBucket;
  category: Category;
  market: Market;
  budget: Budget | null;
  nuances: NuancePlan;
}

function bin<T>(value: number, edges: readonly number[], labels: readonly T[]): T {
  const i = edges.findIndex((e) => value < e);
  return labels[i === -1 ? edges.length : i];
}

/** Five steps, strongly negative to strongly positive, graded exactly as ToneProfile grades its labels. */
function graded<T>(score: number | null | undefined, labels: readonly [T, T, T, T, T]): T | "unknown" {
  if (score == null) return "unknown";
  const { slightScore: s, clearScore: c } = BUCKET_EDGES;
  return score <= -c ? labels[0] : score <= -s ? labels[1] : score < s ? labels[2] : score < c ? labels[3] : labels[4];
}

/**
 * Reduces a request to the coarse profile the prompt is built from. The prompt sees only this, so
 * everyone in the same bucket gets the same answer and a cached answer is never "someone else's".
 * Exact colours stay on the device, where Packages/Recs judges each shade against them.
 */
export function planRequest(req: RecRequest): RecPlan {
  const lips = [req.upperLipLab, req.lowerLipLab].filter((l) => l != null);
  const lipL = lips.length ? lips.reduce((s, l) => s + l!.l, 0) / lips.length : null;
  const chroma = graded(req.chromaScore, ["muted", "muted", "balanced", "clear", "clear"] as const);
  return {
    bucket: {
      depth: req.depth,
      depthConfirmed: req.depthConfirmed,
      undertone: graded(req.undertoneScore, ["cool", "coolNeutral", "neutral", "warmNeutral", "warm"] as const),
      redness: graded(req.rednessScore, ["olive", "slightlyOlive", "balanced", "slightlyRosy", "rosy"] as const),
      chroma,
      contrast: req.category === "foundationConcealer" ? null : req.contrast ?? "unknown",
      lipDepth: req.category !== "lips" ? null : lipL === null ? "unknown" : bin(
        (req.skinLab.l + 16) / (lipL + 16),
        BUCKET_EDGES.lipDepthRatio,
        ["lighter", "similar", "deeper", "muchDeeper"] as const,
      ),
    },
    category: req.category,
    market: req.market,
    budget: req.budget ?? null,
    nuances: planNuances(req.nuances ?? [], req.category),
  };
}

/** `null` when the plan must not use the shared cache (free-text or unrecognised nuances). */
export async function cacheKey(plan: RecPlan): Promise<string | null> {
  if (!plan.nuances.cacheable) return null;
  // Fixed key order: this string is hashed, so it must not depend on how the plan object was built.
  const canonical = JSON.stringify([
    PROMPT_VERSION,
    MODEL,
    plan.category,
    plan.market,
    plan.budget,
    [
      plan.bucket.depth,
      plan.bucket.depthConfirmed,
      plan.bucket.undertone,
      plan.bucket.redness,
      plan.bucket.chroma,
      plan.bucket.contrast,
      plan.bucket.lipDepth,
    ],
    plan.nuances.considered.map((n) => [n.kind, n.area, n.severity]),
  ]);
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(canonical));
  return `recs:${[...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("")}`;
}

// Every tunable for the function. Cost reasoning for these numbers is in supabase/README.md.
import type { Market } from "./types.ts";

export const MODEL = "claude-opus-5-5";

/** Bump when prompts or the output schema change: it is part of the cache key, so old entries stop matching. */
export const PROMPT_VERSION = "recs-2026-12-01b";

/** Server-side refusal fallback (beta). The "default" form needs this exact header version. */
export const FALLBACK_BETA = "server-side-fallback-2026-07-01";

/**
 * Lets a resumed research turn carry a smaller `max_uses` than the turn before. Changing `tools` changes the
 * conversation prefix, which otherwise makes the replayed thinking blocks a 400 on new accounts; with
 * `drop_block` the API drops them instead.
 */
export const THINKING_BINDING_BETA = "thinking-binding-controls-2026-08-01";

export const RESEARCH = {
  /** Thinking counts toward this, so it is sized for thinking plus the notes. */
  maxTokens: 32_000,
  effort: "medium",
  /** Across all turns of one research call, `pause_turn` resumes included. */
  maxSearches: 8,
  /** pause_turn resumptions before giving up. */
  maxContinuations: 3,
  /** Wall-clock budget for all research turns, enforced with an abort signal that covers the whole streamed
   * answer. With STRUCTURE.timeoutMs it stays under Supabase's request time limit (about 150 s as I
   * understand it; not verified here). */
  timeoutMs: 95_000,
} as const;

export const STRUCTURE = {
  maxTokens: 16_000,
  effort: "low",
  /** Wall-clock budget for the whole streamed answer, enforced the same way. */
  timeoutMs: 40_000,
} as const;

/** A retry would start a second attempt inside the same time budget; the app retries on 503/504 instead. */
export const SDK_MAX_RETRIES = 0;

export const MAX_PRODUCTS = 6;
export const MAX_TEXT_LENGTH = 400;
/** The answer's overall note. */
export const MAX_NOTES_LENGTH = 600;
/** Page titles from search, after newlines are removed. */
export const MAX_TITLE_LENGTH = 120;
export const MAX_NUANCES = 12;
export const MAX_NUANCE_DETAIL_LENGTH = 80;
export const MAX_BODY_BYTES = 8 * 1024;

export const CACHE_TTL_SECONDS = 7 * 24 * 60 * 60;

/** Per signed-in user, counted only for requests that reach the model (cache misses). */
export const RATE_LIMIT = { windowSeconds: 24 * 60 * 60, maxModelCalls: 10 } as const;

/** All users together, per UTC day: a backstop on spend. See the cost section of the README. */
export const GLOBAL_DAILY_MODEL_CALLS = 40;

/**
 * Stores whose pages may appear as buy links, per market. A starting set: extend it as needed. Any other page
 * search returns may be cited as a source but not offered as a place to buy, except the brand's own site
 * (see `isBrandSite` in schema.ts).
 */
export const RETAILERS: Record<Market, readonly { name: string; domain: string }[]> = {
  CA: [
    { name: "Sephora Canada", domain: "sephora.com" },
    { name: "Shoppers Drug Mart", domain: "shoppersdrugmart.ca" },
    { name: "Beauty Boutique by Shoppers", domain: "beautyboutique.ca" },
    { name: "Walmart Canada", domain: "walmart.ca" },
    { name: "Amazon.ca", domain: "amazon.ca" },
    { name: "Well.ca", domain: "well.ca" },
    { name: "London Drugs", domain: "londondrugs.com" },
  ],
  US: [
    { name: "Sephora", domain: "sephora.com" },
    { name: "Ulta", domain: "ulta.com" },
    { name: "Target", domain: "target.com" },
    { name: "Walmart", domain: "walmart.com" },
    { name: "Amazon", domain: "amazon.com" },
    { name: "Nordstrom", domain: "nordstrom.com" },
    { name: "Macy's", domain: "macys.com" },
    { name: "CVS", domain: "cvs.com" },
    { name: "Walgreens", domain: "walgreens.com" },
  ],
};

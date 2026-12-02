// Every tunable for the refresh function. Cost reasoning for these numbers is in supabase/README.md.
import type { Market } from "./types.ts";

/** The cheapest current model. Raise it here (e.g. to "claude-sonnet-5-5") if research quality is too low. */
export const MODEL = "claude-haiku-5-5";

/** Bump when prompts or the output schema change, so the runs table shows which version filled a row. */
export const PROMPT_VERSION = "catalogue-2026-12-02";

/**
 * Lets a resumed research turn carry a smaller `max_uses` than the turn before. Changing `tools` changes the
 * conversation prefix, which otherwise makes the replayed thinking blocks a 400 on new accounts; with
 * `drop_block` the API drops them instead. Needs adaptive thinking, which these calls use.
 */
export const THINKING_BINDING_BETA = "thinking-binding-controls-2026-08-01";

/**
 * The reference lists `web_search_20260209` (dynamic filtering) for Opus, Sonnet, Fable and Mythos models but
 * not for Claude Haiku 5.5, so this uses the basic version it names as the alternative.
 */
export const SEARCH_TOOL_TYPE = "web_search_20250305";

export const RESEARCH = {
  /** Thinking counts toward this, so it is sized for thinking plus the notes. */
  maxTokens: 16_000,
  effort: "medium",
  /** Across all turns of one cell's research, `pause_turn` resumes included. */
  maxSearches: 4,
  maxContinuations: 2,
  /** Wall-clock budget for all of a cell's research turns, enforced with an abort signal. */
  timeoutMs: 55_000,
} as const;

export const STRUCTURE = {
  maxTokens: 12_000,
  effort: "low",
  timeoutMs: 25_000,
} as const;

/** A retry would start a second attempt inside the same time budget; the next scheduled run retries instead. */
export const SDK_MAX_RETRIES = 0;

/**
 * Claude Haiku 5.5 list prices per million tokens, from the bundled API reference: the rate card depends on the
 * request's prompt length. Used to log an estimated cost per run; the bill is the source of truth.
 */
export const PRICES = {
  longPromptTokens: 100_000,
  standard: { inputPerMTok: 0.10, outputPerMTok: 0.50 },
  long: { inputPerMTok: 0.50, outputPerMTok: 2.50 },
} as const;

/** Limits for one invocation. A cell only starts if its worst case still fits. */
export const RUN = {
  /** Under Supabase's request time limit (about 150 s as I understand it; not verified here). */
  timeBudgetMs: 140_000,
  maxCells: 3,
  maxSearches: 12,
  maxTokens: 400_000,
  /** Tokens set aside for a cell before starting it: an upper estimate of research plus structuring. */
  tokensPerCellReserve: 150_000,
} as const;

/** Limits for all runs in one UTC day, read back from the runs table. */
export const DAILY = {
  maxSearches: 100,
  maxTokens: 3_000_000,
} as const;

export const MAX_PRODUCTS_PER_CELL = 6;
export const MAX_SHADES_PER_PRODUCT = 4;
export const MAX_SOURCES_PER_PRODUCT = 20;
export const MAX_TEXT_LENGTH = 400;
/** The answer's overall note (kept in the run log only). */
export const MAX_NOTES_LENGTH = 600;
/** Page titles from search, after newlines are removed. */
export const MAX_TITLE_LENGTH = 120;

/**
 * Stores whose pages may appear as buy links, per market. A starting set: extend it as needed. Together with
 * BRAND_SITES these are the only places to buy; any other page search returns can be a source, never a buy
 * link.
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

/**
 * Brand-owned shop domains that may appear as buy links in either market. A starting set of brands known for
 * deep shade ranges, to extend as needed: add a brand's exact registrable domain (subdomains are accepted
 * automatically). Matched exactly, never by brand name, so a look-alike domain can't pass.
 */
export const BRAND_SITES: readonly string[] = [
  "fentybeauty.com",
  "maccosmetics.com",
  "maccosmetics.ca",
  "narscosmetics.com",
  "narscosmetics.ca",
  "rarebeauty.com",
  "danessamyricksbeauty.com",
  "juviasplace.com",
  "blackopalbeauty.com",
  "uomabeauty.com",
  "patmcgrath.com",
  "hudabeauty.com",
  "hauslabs.com",
  "maybelline.com",
  "maybelline.ca",
  "lorealparisusa.com",
  "lorealparis.ca",
  "elfcosmetics.com",
  "elfcosmetics.ca",
  "nyxcosmetics.com",
  "nyxcosmetics.ca",
  "bobbibrowncosmetics.com",
  "bobbibrown.ca",
  "esteelauder.com",
  "esteelauder.ca",
  "clinique.com",
  "clinique.ca",
  "makeupforever.com",
];

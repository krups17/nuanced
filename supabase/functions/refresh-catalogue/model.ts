import Anthropic from "@anthropic-ai/sdk";
import type {
  BetaContentBlock,
  BetaContentBlockParam,
  BetaMessage,
  BetaMessageParam,
  BetaMessageStreamParams,
} from "@anthropic-ai/sdk/resources/beta/messages/messages";
import type { Cell } from "./cells.ts";
import { MODEL, PRICES, RESEARCH, SEARCH_TOOL_TYPE, STRUCTURE, THINKING_BINDING_BETA } from "./config.ts";
import {
  cleanTitle,
  researchPrompt,
  researchSystem,
  type SourceRef,
  STRUCTURE_SYSTEM,
  structurePrompt,
} from "./prompt.ts";
import { normalizeUrl, OUTPUT_SCHEMA, type Problem, validateOutput, type Validation } from "./schema.ts";

/** The slice of the Anthropic client this module uses. The real client satisfies it; tests pass a fake. */
export interface ModelClient {
  beta: {
    messages: {
      stream(
        body: BetaMessageStreamParams,
        // `signal`, not `timeout`: the SDK's timeout stops once response headers arrive, so it doesn't bound
        // a streamed answer.
        options?: { signal?: AbortSignal },
      ): { finalMessage(): Promise<BetaMessage> };
    };
  };
}

export type CellErrorKind =
  | "refused"
  | "truncated"
  | "incomplete"
  | "timed_out"
  | "search_failed"
  | "no_sources"
  | "invalid_output"
  | "unexpected_stop";

/** Why a cell's refresh failed; recorded against the cell and in the run. */
export class CellError extends Error {
  constructor(readonly kind: CellErrorKind, message: string, readonly problems: Problem[] = []) {
    super(message);
  }
}

export interface Usage {
  inputTokens: number;
  outputTokens: number;
  searches: number;
  /** Token cost at list prices, using the rate card each request's prompt length selects. Searches excluded. */
  tokenCostUsd: number;
}

export interface Research {
  notes: string;
  sources: SourceRef[];
  usage: Usage;
}

export const emptyUsage = (): Usage => ({ inputTokens: 0, outputTokens: 0, searches: 0, tokenCostUsd: 0 });

export function addUsage(total: Usage, m: BetaMessage): void {
  const prompt = m.usage.input_tokens + (m.usage.cache_creation_input_tokens ?? 0) +
    (m.usage.cache_read_input_tokens ?? 0);
  const card = prompt > PRICES.longPromptTokens ? PRICES.long : PRICES.standard;
  total.inputTokens += prompt;
  total.outputTokens += m.usage.output_tokens;
  total.searches += m.usage.server_tool_use?.web_search_requests ?? 0;
  total.tokenCostUsd += (prompt * card.inputPerMTok + m.usage.output_tokens * card.outputPerMTok) / 1_000_000;
}

/** Throws for every stop reason except the ones the caller can continue from. */
function checkStop(m: BetaMessage, phase: string): void {
  switch (m.stop_reason) {
    case "end_turn":
    case "pause_turn":
      return;
    case "refusal":
      // Claude Haiku 5.5 has no server-side fallback: the cell is skipped and retried on a later run.
      throw new CellError("refused", `${phase}: declined (${m.stop_details?.category ?? "no category"})`);
    case "max_tokens":
    case "model_context_window_exceeded":
      throw new CellError("truncated", `${phase}: output cut off (${m.stop_reason})`);
    default:
      throw new CellError("unexpected_stop", `${phase}: unexpected stop_reason ${m.stop_reason}`);
  }
}

/** Text, cited URLs and search results across all blocks of the research turn. */
export function collectResearch(blocks: readonly BetaContentBlock[]): {
  notes: string;
  sources: SourceRef[];
  searchErrors: string[];
  resultCount: number;
} {
  const sources = new Map<string, SourceRef>();
  const add = (url: string, title: string | null) => {
    const key = normalizeUrl(url);
    // href percent-encodes anything that could break a prompt line; titles are cleaned the same way.
    if (key !== null && !sources.has(key)) sources.set(key, { url: new URL(url).href, title: cleanTitle(title) });
  };
  const text: string[] = [];
  const searchErrors: string[] = [];
  let resultCount = 0;
  for (const b of blocks) {
    if (b.type === "web_search_tool_result") {
      // A failed search is a normal 200 response whose content is an error object, not an array.
      if (Array.isArray(b.content)) {
        for (const r of b.content) {
          resultCount++;
          add(r.url, r.title);
        }
      } else {
        searchErrors.push(b.content.error_code);
      }
    } else if (b.type === "text") {
      text.push(b.text);
      for (const c of b.citations ?? []) {
        if (c.type === "web_search_result_location") add(c.url, c.title);
      }
    }
  }
  return { notes: text.join("").trim(), sources: [...sources.values()], searchErrors, resultCount };
}

function finishResearch(blocks: readonly BetaContentBlock[], usage: Usage, paused: boolean): Research {
  const { notes, sources, searchErrors, resultCount } = collectResearch(blocks);
  if (resultCount === 0) {
    if (searchErrors.length) {
      throw new CellError("search_failed", `web search failed: ${[...new Set(searchErrors)].join(", ")}`);
    }
    throw new CellError("no_sources", "the model answered without searching");
  }
  if (notes.length === 0) {
    throw paused
      ? new CellError("incomplete", "the search budget ran out before the research was written up")
      : new CellError("invalid_output", "research produced no notes");
  }
  return { notes, sources, usage };
}

export interface CallOptions {
  timeoutMs?: number;
  now?: Date;
  /** Added to as each request completes, so usage is counted even when a later step fails. */
  usage?: Usage;
}

export async function runResearch(
  client: ModelClient,
  cell: Cell,
  { timeoutMs = RESEARCH.timeoutMs, now = new Date(), usage = emptyUsage() }: CallOptions = {},
): Promise<Research> {
  const messages: BetaMessageParam[] = [{ role: "user", content: researchPrompt(cell) }];
  const blocks: BetaContentBlock[] = [];
  const system = researchSystem(now);
  const searchesBefore = usage.searches;
  // One signal for every turn: it aborts a streamed answer mid-body, and continuations share its budget.
  const signal = AbortSignal.timeout(timeoutMs);
  for (let turn = 0; turn <= RESEARCH.maxContinuations; turn++) {
    if (signal.aborted) throw new CellError("timed_out", "research ran out of time between turns");
    // max_uses applies per request, so each resume gets only what's left of the cell's search budget.
    const searchesLeft = RESEARCH.maxSearches - (usage.searches - searchesBefore);
    const message = await client.beta.messages.stream({
      model: MODEL,
      max_tokens: RESEARCH.maxTokens,
      betas: [THINKING_BINDING_BETA],
      thinking: { type: "adaptive", block_binding: { prefix_mismatch_behavior: "drop_block" } },
      output_config: { effort: RESEARCH.effort },
      system,
      tools: [{
        type: SEARCH_TOOL_TYPE,
        name: "web_search",
        max_uses: searchesLeft,
        user_location: { type: "approximate", country: cell.market },
      }],
      messages,
    }, { signal }).finalMessage();
    addUsage(usage, message);
    checkStop(message, "research");
    blocks.push(...message.content);
    if (message.stop_reason === "end_turn") return finishResearch(blocks, usage, false);
    if (usage.searches - searchesBefore >= RESEARCH.maxSearches) return finishResearch(blocks, usage, true);
    // pause_turn: send the turn back as-is and the server resumes it. No extra "continue" message.
    messages.push({ role: "assistant", content: message.content as BetaContentBlockParam[] });
  }
  throw new CellError("incomplete", `research still paused after ${RESEARCH.maxContinuations} continuations`);
}

export async function runStructure(
  client: ModelClient,
  cell: Cell,
  research: Research,
  { timeoutMs = STRUCTURE.timeoutMs, usage = emptyUsage() }: CallOptions = {},
): Promise<{ validation: Validation; usage: Usage }> {
  const message = await client.beta.messages.stream({
    model: MODEL,
    max_tokens: STRUCTURE.maxTokens,
    thinking: { type: "adaptive" },
    output_config: { effort: STRUCTURE.effort, format: { type: "json_schema", schema: OUTPUT_SCHEMA } },
    system: STRUCTURE_SYSTEM,
    // Plain text only: on API version 2026-10-21 a user text block carrying citations is a 400.
    messages: [{ role: "user", content: structurePrompt(cell, research.notes, research.sources) }],
  }, { signal: AbortSignal.timeout(timeoutMs) }).finalMessage();
  addUsage(usage, message);
  checkStop(message, "structure");
  if (message.stop_reason !== "end_turn") {
    throw new CellError("unexpected_stop", `structure: stop_reason ${message.stop_reason}`);
  }

  const text = message.content.filter((b) => b.type === "text").map((b) => b.text).join("");
  let parsed: unknown;
  try {
    parsed = JSON.parse(text);
  } catch (e) {
    throw new CellError("invalid_output", `structured output is not JSON: ${(e as Error).message}`);
  }
  const sources = new Map<string, string | null>();
  for (const s of research.sources) {
    const key = normalizeUrl(s.url);
    if (key !== null) sources.set(key, s.title);
  }
  return { validation: validateOutput(parsed, cell, { sources }), usage };
}

export function createAnthropicClient(apiKey: string, maxRetries: number): ModelClient {
  return new Anthropic({ apiKey, maxRetries });
}

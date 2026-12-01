import Anthropic from "@anthropic-ai/sdk";
import type {
  BetaContentBlock,
  BetaContentBlockParam,
  BetaMessage,
  BetaMessageParam,
  BetaMessageStreamParams,
} from "@anthropic-ai/sdk/resources/beta/messages/messages";
import { FALLBACK_BETA, MODEL, RESEARCH, STRUCTURE, THINKING_BINDING_BETA } from "./config.ts";
import type { RecPlan } from "./bucket.ts";
import {
  cleanTitle,
  RESEARCH_SYSTEM,
  researchPrompt,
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

export type RecsErrorKind =
  | "refused"
  | "truncated"
  | "incomplete"
  | "search_failed"
  | "no_sources"
  | "invalid_output"
  | "unexpected_stop";

/** A failure the HTTP layer can report without exposing internals. */
export class RecsError extends Error {
  constructor(readonly kind: RecsErrorKind, message: string, readonly problems: Problem[] = []) {
    super(message);
  }
}

export interface Usage {
  inputTokens: number;
  outputTokens: number;
  searches: number;
  /** Models that produced output; differs from MODEL when the refusal fallback served the turn. */
  models: Set<string>;
}

export interface Research {
  notes: string;
  sources: SourceRef[];
  usage: Usage;
}

const emptyUsage = (): Usage => ({ inputTokens: 0, outputTokens: 0, searches: 0, models: new Set() });

function addUsage(total: Usage, m: BetaMessage): void {
  total.inputTokens += m.usage.input_tokens + (m.usage.cache_creation_input_tokens ?? 0) +
    (m.usage.cache_read_input_tokens ?? 0);
  total.outputTokens += m.usage.output_tokens;
  total.searches += m.usage.server_tool_use?.web_search_requests ?? 0;
  total.models.add(m.model);
}

/** Throws for every stop reason except the ones the caller says it can continue from. */
function checkStop(m: BetaMessage, phase: string): void {
  switch (m.stop_reason) {
    case "end_turn":
    case "pause_turn":
      return;
    case "refusal":
      // Branch on stop_reason; stop_details is informational and may be null.
      throw new RecsError("refused", `${phase}: declined (${m.stop_details?.category ?? "no category"})`);
    case "max_tokens":
    case "model_context_window_exceeded":
      throw new RecsError("truncated", `${phase}: output cut off (${m.stop_reason})`);
    default:
      throw new RecsError("unexpected_stop", `${phase}: unexpected stop_reason ${m.stop_reason}`);
  }
}

/** A server tool's result block (web search, or the code execution web search uses for filtering). */
function serverResultId(b: BetaContentBlock): string | null {
  return b.type.endsWith("_tool_result") && "tool_use_id" in b ? b.tool_use_id : null;
}

/**
 * The assistant content to send back when resuming a paused turn. After a mid-output fallback the API
 * wants thinking, tool_use and unpaired server_tool_use blocks before the last `fallback` block left
 * out, with the fallback block kept where it was; text and paired server-tool blocks are echoed, and so is
 * everything after the fallback block.
 */
export function echoableContent(content: readonly BetaContentBlock[]): BetaContentBlockParam[] {
  const boundary = content.findLastIndex((b) => b.type === "fallback");
  if (boundary === -1) return content as BetaContentBlockParam[];
  const answered = new Set(content.map(serverResultId).filter((id) => id !== null));
  return content.filter((b, i) =>
    i >= boundary || b.type === "text" || b.type === "fallback" || serverResultId(b) !== null ||
    (b.type === "server_tool_use" && answered.has(b.id))
  ) as BetaContentBlockParam[];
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
      throw new RecsError("search_failed", `web search failed: ${[...new Set(searchErrors)].join(", ")}`);
    }
    throw new RecsError("no_sources", "the model answered without searching");
  }
  if (notes.length === 0) {
    throw paused
      ? new RecsError("incomplete", "the search budget ran out before the research was written up")
      : new RecsError("invalid_output", "research produced no notes");
  }
  return { notes, sources, usage };
}

export async function runResearch(
  client: ModelClient,
  plan: RecPlan,
  { timeoutMs = RESEARCH.timeoutMs }: { timeoutMs?: number } = {},
): Promise<Research> {
  const messages: BetaMessageParam[] = [{ role: "user", content: researchPrompt(plan) }];
  const blocks: BetaContentBlock[] = [];
  const usage = emptyUsage();
  // One signal for every turn: it aborts a streamed answer mid-body, and continuations share its budget.
  const signal = AbortSignal.timeout(timeoutMs);
  for (let turn = 0; turn <= RESEARCH.maxContinuations; turn++) {
    if (signal.aborted) throw new RecsError("incomplete", "research ran out of time");
    // max_uses applies per request, so each resume gets only what's left of the overall search budget.
    const searchesLeft = RESEARCH.maxSearches - usage.searches;
    const message = await client.beta.messages.stream({
      model: MODEL,
      max_tokens: RESEARCH.maxTokens,
      betas: [FALLBACK_BETA, THINKING_BINDING_BETA],
      fallbacks: "default",
      thinking: { type: "adaptive", block_binding: { prefix_mismatch_behavior: "drop_block" } },
      output_config: { effort: RESEARCH.effort },
      system: RESEARCH_SYSTEM,
      tools: [{
        type: "web_search_20260209",
        name: "web_search",
        max_uses: searchesLeft,
        user_location: { type: "approximate", country: plan.market },
      }],
      messages,
    }, { signal }).finalMessage();
    addUsage(usage, message);
    checkStop(message, "research");
    blocks.push(...message.content);
    if (message.stop_reason === "end_turn") return finishResearch(blocks, usage, false);
    if (usage.searches >= RESEARCH.maxSearches) return finishResearch(blocks, usage, true);
    // pause_turn: send the turn back as-is and the server resumes it. No extra "continue" message.
    messages.push({ role: "assistant", content: echoableContent(message.content) });
  }
  throw new RecsError("incomplete", `research still paused after ${RESEARCH.maxContinuations} continuations`);
}

export async function runStructure(
  client: ModelClient,
  plan: RecPlan,
  research: Research,
  { timeoutMs = STRUCTURE.timeoutMs }: { timeoutMs?: number } = {},
): Promise<{ validation: Validation; usage: Usage }> {
  const usage = emptyUsage();
  const message = await client.beta.messages.stream({
    model: MODEL,
    max_tokens: STRUCTURE.maxTokens,
    betas: [FALLBACK_BETA],
    fallbacks: "default",
    thinking: { type: "adaptive" },
    output_config: { effort: STRUCTURE.effort, format: { type: "json_schema", schema: OUTPUT_SCHEMA } },
    system: STRUCTURE_SYSTEM,
    // Plain text only: on API version 2026-10-21 a user text block carrying citations is a 400.
    messages: [{ role: "user", content: structurePrompt(plan, research.notes, research.sources) }],
  }, { signal: AbortSignal.timeout(timeoutMs) }).finalMessage();
  addUsage(usage, message);
  checkStop(message, "structure");
  if (message.stop_reason !== "end_turn") {
    throw new RecsError("unexpected_stop", `structure: stop_reason ${message.stop_reason}`);
  }

  const text = message.content.filter((b) => b.type === "text").map((b) => b.text).join("");
  let parsed: unknown;
  try {
    parsed = JSON.parse(text);
  } catch (e) {
    throw new RecsError("invalid_output", `structured output is not JSON: ${(e as Error).message}`);
  }
  const sources = new Map<string, string | null>();
  for (const s of research.sources) {
    const key = normalizeUrl(s.url);
    if (key !== null) sources.set(key, s.title);
  }
  return { validation: validateOutput(parsed, plan, { sources }), usage };
}

export function createAnthropicClient(apiKey: string, maxRetries: number): ModelClient {
  return new Anthropic({ apiKey, maxRetries });
}

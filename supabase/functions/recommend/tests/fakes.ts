import type {
  BetaContentBlock,
  BetaMessage,
  BetaMessageStreamParams,
} from "@anthropic-ai/sdk/resources/beta/messages/messages";
import type { Authenticator, AuthResult, CacheEntry, CacheStore, Deps, RateDecision, RateLimiter } from "../handler.ts";
import type { ModelClient } from "../model.ts";
import { type Grounding, normalizeUrl } from "../schema.ts";
import type { RecRequest, RecResponse } from "../types.ts";

const FIXTURES = new URL("../../../../Packages/Recs/", import.meta.url);

export function readSampleRequest(): RecRequest {
  return JSON.parse(Deno.readTextFileSync(new URL("Tests/RecsTests/Fixtures/sample-request.json", FIXTURES)));
}

export function readSampleResponse(): RecResponse {
  return JSON.parse(Deno.readTextFileSync(new URL("Sources/Recs/Resources/sample-response.json", FIXTURES)));
}

/** Every URL in a response, as search would have returned them. */
export function urlsIn(response: Pick<RecResponse, "products">): string[] {
  return response.products.flatMap((p) => [
    ...p.whereToBuy.map((w) => w.url),
    ...p.sources.map((s) => s.url),
    ...p.nuanceNotes.flatMap((n) => n.sourceUrls),
  ]);
}

/** What search would have returned for these URLs, with the titles `searchResults` gives them. */
export function groundingFor(urls: string[]): Grounding {
  return { sources: new Map(urls.map((u) => [normalizeUrl(u)!, `Title of ${u}`])) };
}

export function message(
  stopReason: BetaMessage["stop_reason"],
  content: BetaContentBlock[],
  extra: Partial<BetaMessage> = {},
): BetaMessage {
  return {
    id: "msg_test",
    type: "message",
    role: "assistant",
    model: "claude-opus-5-5",
    container: null,
    context_management: null,
    diagnostics: null,
    stop_details: null,
    stop_sequence: null,
    stop_reason: stopReason,
    content,
    usage: {
      input_tokens: 1000,
      output_tokens: 200,
      cache_creation_input_tokens: 0,
      cache_read_input_tokens: 0,
      server_tool_use: {
        web_search_requests: content.filter((b) => b.type === "server_tool_use").length,
        web_fetch_requests: 0,
      },
    } as BetaMessage["usage"],
    ...extra,
  };
}

export const text = (t: string): BetaContentBlock => ({ type: "text", text: t, citations: null });
export const thinking =
  (): BetaContentBlock => ({ type: "thinking", thinking: "", signature: "sig" } as BetaContentBlock);
export const searchCall = (id: string): BetaContentBlock =>
  ({ type: "server_tool_use", id, name: "web_search", input: { query: "q" } }) as BetaContentBlock;
export const searchResults = (id: string, urls: string[]): BetaContentBlock => ({
  type: "web_search_tool_result",
  tool_use_id: id,
  content: urls.map((url) => ({
    type: "web_search_result",
    url,
    title: `Title of ${url}`,
    encrypted_content: "x",
    page_age: null,
  })),
});
export const searchError = (id: string, code: "unavailable" | "too_many_requests"): BetaContentBlock => ({
  type: "web_search_tool_result",
  tool_use_id: id,
  content: { type: "web_search_tool_result_error", error_code: code },
});
export const fallback = (): BetaContentBlock =>
  ({
    type: "fallback",
    from: { model: "claude-opus-5-5" },
    to: { model: "claude-opus-5" },
    trigger: { type: "refusal" },
  }) as unknown as BetaContentBlock;

export type Scripted = BetaMessage | Error;

/** Returns scripted messages in order and records every request. */
export class FakeModel implements ModelClient {
  readonly calls: { body: BetaMessageStreamParams; options?: { signal?: AbortSignal } }[] = [];
  constructor(private readonly script: Scripted[]) {}
  beta = {
    messages: {
      stream: (body: BetaMessageStreamParams, options?: { signal?: AbortSignal }) => {
        // Snapshot: the caller keeps appending to the same messages array.
        this.calls.push({ body: structuredClone(body), options });
        const next = this.script.shift();
        return {
          finalMessage: () => {
            if (next === undefined) return Promise.reject(new Error("FakeModel: no scripted response left"));
            return next instanceof Error ? Promise.reject(next) : Promise.resolve(next);
          },
        };
      },
    },
  };
}

/** A research turn that searched the given URLs, then a structuring turn returning `output`. */
export function scriptFor(output: unknown, urls: string[]): BetaMessage[] {
  return [
    message("end_turn", [searchCall("s1"), searchResults("s1", urls), text("PRODUCT: notes…")]),
    message("end_turn", [thinking(), text(JSON.stringify(output))]),
  ];
}

export class MemoryCache implements CacheStore {
  readonly entries = new Map<string, CacheEntry>();
  reads = 0;
  failReads = false;
  get(key: string, now: Date): Promise<RecResponse | null> {
    this.reads++;
    if (this.failReads) return Promise.reject(new Error("cache down"));
    const e = this.entries.get(key);
    return Promise.resolve(e && e.expiresAt > now ? structuredClone(e.response) : null);
  }
  put(entry: CacheEntry): Promise<void> {
    this.entries.set(entry.key, structuredClone(entry));
    return Promise.resolve();
  }
}

/** Mirrors rec_take_model_call: the user limit first, then the global one, which doesn't charge the user. */
export class CountingLimiter implements RateLimiter {
  readonly counts = new Map<string, number>();
  daily = 0;
  fail = false;
  constructor(private readonly max: number, private readonly maxDaily = 1000) {}
  take(userId: string): Promise<RateDecision> {
    if (this.fail) return Promise.reject(new Error("db down"));
    const n = (this.counts.get(userId) ?? 0) + 1;
    this.counts.set(userId, n);
    if (n > this.max) return Promise.resolve("user");
    if (++this.daily > this.maxDaily) {
      this.counts.set(userId, n - 1);
      return Promise.resolve("global");
    }
    return Promise.resolve("ok");
  }
}

export class TokenAuth implements Authenticator {
  constructor(private readonly users: Record<string, AuthResult>) {}
  verify(token: string): Promise<AuthResult> {
    return Promise.resolve(this.users[token] ?? { kind: "invalid" });
  }
}

export const USER_TOKEN = "token-user-1";
export const OTHER_USER_TOKEN = "token-user-2";

export function testDeps(model: ModelClient | null, overrides: Partial<Deps> = {}) {
  const logs: Record<string, unknown>[] = [];
  const cache = new MemoryCache();
  const limiter = new CountingLimiter(10);
  const deps: Deps = {
    auth: new TokenAuth({
      [USER_TOKEN]: { kind: "ok", userId: "00000000-0000-4000-8000-000000000001", anonymous: false },
      [OTHER_USER_TOKEN]: { kind: "ok", userId: "00000000-0000-4000-8000-000000000003", anonymous: false },
      "token-anon": { kind: "ok", userId: "00000000-0000-4000-8000-000000000002", anonymous: true },
      "token-auth-down": { kind: "unavailable" },
    }),
    cache,
    rateLimiter: limiter,
    model,
    now: () => new Date("2026-12-01T18:00:00.123Z"),
    log: (e) => logs.push(e),
    ...overrides,
  };
  return { deps, cache, limiter, logs };
}

export function post(body: unknown, token: string | null = USER_TOKEN): Request {
  return new Request("http://localhost/recommend", {
    method: "POST",
    headers: { "content-type": "application/json", ...(token ? { authorization: `Bearer ${token}` } : {}) },
    body: typeof body === "string" ? body : JSON.stringify(body),
  });
}

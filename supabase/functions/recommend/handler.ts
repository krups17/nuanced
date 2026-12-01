import Anthropic from "@anthropic-ai/sdk";
import { cacheKey, planRequest, type ProfileBucket } from "./bucket.ts";
import { CACHE_TTL_SECONDS, MAX_BODY_BYTES, PROMPT_VERSION, RATE_LIMIT } from "./config.ts";
import { type ModelClient, RecsError, runResearch, runStructure } from "./model.ts";
import { parseRequest } from "./request.ts";
import { type DroppedDetail, summarizeDropped, uniqueCodes } from "./schema.ts";
import type { Category, Market, RecResponse } from "./types.ts";

export type AuthResult =
  | { kind: "ok"; userId: string; anonymous: boolean }
  | { kind: "invalid" }
  | { kind: "unavailable" };

export interface Authenticator {
  verify(token: string): Promise<AuthResult>;
}

export interface CacheEntry {
  key: string;
  category: Category;
  market: Market;
  promptVersion: string;
  bucket: ProfileBucket;
  response: RecResponse;
  expiresAt: Date;
}

export interface CacheStore {
  /** A fresh (unexpired) response or null. */
  get(key: string, now: Date): Promise<RecResponse | null>;
  put(entry: CacheEntry): Promise<void>;
}

/** "user": this user's daily limit; "global": everyone's daily spend backstop. */
export type RateDecision = "ok" | "user" | "global";

export interface RateLimiter {
  /** Counts one model call if allowed. Throws if it can't tell. */
  take(userId: string): Promise<RateDecision>;
}

export interface Deps {
  auth: Authenticator;
  cache: CacheStore;
  rateLimiter: RateLimiter;
  /** Null when ANTHROPIC_API_KEY isn't set. */
  model: ModelClient | null;
  now(): Date;
  log(event: Record<string, unknown>): void;
}

/** ISO 8601 without milliseconds: Swift's JSONDecoder .iso8601 strategy rejects fractional seconds. */
export function isoSeconds(d: Date): string {
  return d.toISOString().replace(/\.\d{3}Z$/, "Z");
}

function json(status: number, body: unknown, headers: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", ...headers },
  });
}

function error(
  status: number,
  code: string,
  message: string,
  extra: Record<string, unknown> = {},
  headers: Record<string, string> = {},
) {
  return json(status, { error: code, message, ...extra }, headers);
}

function messageOf(e: unknown): string {
  return e instanceof Error ? e.message : String(e);
}

/** Rejected model output goes to logs in full (bounded), never to the client or the cache. */
function logDropped(log: Deps["log"], dropped: readonly DroppedDetail[]): void {
  if (dropped.length === 0) return;
  log({
    event: "products_dropped",
    products: dropped.slice(0, 10).map((d) => ({
      product: `${d.brand} ${d.productName}`.slice(0, 120),
      problems: d.problems.slice(0, 10).map((p) => `${p.code}: ${p.detail.slice(0, 200)}`),
    })),
  });
}

/** Maps a model-call failure to a response. SDK error classes are checked most specific first. */
export function modelErrorResponse(e: unknown, log: Deps["log"]): Response {
  if (e instanceof RecsError) {
    log({
      event: "model_failed",
      kind: e.kind,
      message: e.message,
      problems: e.problems.slice(0, 20).map((p) => `${p.code}: ${p.detail.slice(0, 200)}`),
    });
    switch (e.kind) {
      case "search_failed":
        return error(503, "search_unavailable", "Web search failed. Try again later.");
      case "invalid_output":
        return error(502, "model_output_invalid", "The recommendations didn't pass validation.", {
          problems: uniqueCodes(e.problems),
        });
      case "refused":
        return error(502, "model_refused", "The model declined this request.");
      default:
        return error(502, "model_incomplete", "The model didn't finish a usable answer.");
    }
  }
  if (e instanceof Anthropic.APIUserAbortError) {
    // Our own time budget ran out (the abort signal), not the caller's.
    log({ event: "anthropic_error", type: "time_budget" });
    return error(504, "upstream_timeout", "The model took too long.");
  }
  if (e instanceof Anthropic.RateLimitError) {
    log({ event: "anthropic_error", type: "rate_limit", status: e.status });
    return error(503, "upstream_busy", "Too many requests to the model right now. Try again later.");
  }
  if (e instanceof Anthropic.AuthenticationError || e instanceof Anthropic.PermissionDeniedError) {
    log({ event: "anthropic_error", type: "auth", status: e.status });
    return error(500, "server_misconfigured", "The server's model credentials were rejected.");
  }
  if (e instanceof Anthropic.BadRequestError) {
    // Our request was malformed: a bug, not the caller's fault. The SDK message is safe to log (no key).
    log({ event: "anthropic_error", type: "bad_request", status: e.status, message: e.message });
    return error(500, "upstream_rejected_request", "The model service rejected the request.");
  }
  if (e instanceof Anthropic.InternalServerError) {
    log({ event: "anthropic_error", type: "server", status: e.status });
    return error(503, "upstream_busy", "The model service is unavailable. Try again later.");
  }
  if (e instanceof Anthropic.APIConnectionTimeoutError) {
    log({ event: "anthropic_error", type: "timeout" });
    return error(504, "upstream_timeout", "The model took too long.");
  }
  if (e instanceof Anthropic.APIConnectionError) {
    log({ event: "anthropic_error", type: "connection" });
    return error(502, "upstream_unreachable", "Couldn't reach the model service.");
  }
  if (e instanceof Anthropic.APIError) {
    log({ event: "anthropic_error", type: "other", status: e.status });
    return error(502, "upstream_error", "The model service returned an error.");
  }
  log({ event: "unexpected_error", message: messageOf(e) });
  return error(500, "internal_error", "Something went wrong.");
}

/**
 * The body as text, or null when it is over `max` bytes. A declared Content-Length is checked before reading;
 * otherwise reading stops (and the stream is cancelled) as soon as the cap is passed.
 */
export async function readBodyCapped(req: Request, max: number): Promise<string | null> {
  const declared = Number(req.headers.get("content-length"));
  if (Number.isFinite(declared) && declared > max) {
    await req.body?.cancel();
    return null;
  }
  if (!req.body) return "";
  const reader = req.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.byteLength;
    if (total > max) {
      await reader.cancel();
      return null;
    }
    chunks.push(value);
  }
  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const c of chunks) {
    bytes.set(c, offset);
    offset += c.byteLength;
  }
  return new TextDecoder().decode(bytes);
}

function secondsToNextUtcDay(now: Date): number {
  return RATE_LIMIT.windowSeconds - (Math.floor(now.getTime() / 1000) % RATE_LIMIT.windowSeconds);
}

export function createHandler(deps: Deps): (req: Request) => Promise<Response> {
  return async (req) => {
    if (req.method !== "POST") return error(405, "method_not_allowed", "Use POST.", {}, { allow: "POST" });

    const token = req.headers.get("authorization")?.match(/^Bearer\s+(\S+)$/i)?.[1];
    if (!token) return error(401, "unauthorized", "Sign in first.");
    const auth = await deps.auth.verify(token);
    if (auth.kind === "unavailable") return error(503, "auth_unavailable", "Couldn't check your sign-in. Try again.");
    if (auth.kind === "invalid") return error(401, "unauthorized", "Sign in first.");
    // Anonymous accounts are free to mint, which would turn the per-user limit into no limit.
    if (auth.anonymous) return error(403, "account_required", "Recommendations need a full account.");

    const raw = await readBodyCapped(req, MAX_BODY_BYTES);
    if (raw === null) return error(413, "too_large", `Request body is over ${MAX_BODY_BYTES} bytes.`);
    let body: unknown;
    try {
      body = JSON.parse(raw);
    } catch {
      return error(400, "invalid_json", "Body must be JSON.");
    }
    const parsed = parseRequest(body);
    if (!parsed.ok) return error(400, "invalid_request", "The request didn't validate.", { problems: parsed.problems });

    const plan = planRequest(parsed.value);
    const key = await cacheKey(plan);
    const now = deps.now();
    // Which nuances were considered or skipped belongs to this request, not to whoever filled the cache.
    const forThisRequest = (r: RecResponse, cached: boolean): RecResponse => ({
      ...r,
      meta: { ...r.meta, cached, nuances: plan.nuances.considered, nuancesNotApplicable: plan.nuances.skipped },
    });

    if (key !== null) {
      try {
        const hit = await deps.cache.get(key, now);
        if (hit) return json(200, forThisRequest(hit, true));
      } catch (e) {
        // A cache outage only costs money; the rate limits below still bound it.
        deps.log({ event: "cache_read_failed", message: messageOf(e) });
      }
    }

    if (deps.model === null) {
      deps.log({ event: "not_configured", missing: "ANTHROPIC_API_KEY" });
      return error(500, "server_not_configured", "The model isn't configured on the server.");
    }

    let decision: RateDecision;
    try {
      decision = await deps.rateLimiter.take(auth.userId);
    } catch (e) {
      // Fail closed: an unknown count must not become unlimited model calls.
      deps.log({ event: "rate_limit_failed", message: messageOf(e) });
      return error(503, "rate_limit_unavailable", "Couldn't check your request limit. Try again.");
    }
    if (decision !== "ok") {
      // Both limits are per UTC day, as in rec_take_model_call.
      const retryAfter = { "retry-after": String(secondsToNextUtcDay(now)) };
      if (decision === "user") {
        return error(429, "rate_limited", "You've reached today's limit for new recommendations.", {}, retryAfter);
      }
      deps.log({ event: "global_daily_limit_reached" });
      return error(
        429,
        "daily_budget_reached",
        "Nuanced has reached today's limit for new recommendations. Please try again tomorrow.",
        {},
        retryAfter,
      );
    }

    let response: RecResponse;
    try {
      const started = Date.now();
      const research = await runResearch(deps.model, plan);
      const researchMs = Date.now() - started;
      const { validation, usage } = await runStructure(deps.model, plan, research);
      const servedBy = [...new Set([...research.usage.models, ...usage.models])].join(", ");
      deps.log({
        event: "model_usage",
        servedBy,
        inputTokens: research.usage.inputTokens + usage.inputTokens,
        outputTokens: research.usage.outputTokens + usage.outputTokens,
        searches: research.usage.searches,
        researchMs,
        totalMs: Date.now() - started,
      });
      if (!validation.ok) throw new RecsError("invalid_output", "output failed validation", validation.problems);
      logDropped(deps.log, validation.dropped);
      if (validation.adjustments.length) deps.log({ event: "output_adjusted", adjustments: validation.adjustments });
      const expiresAt = new Date(now.getTime() + CACHE_TTL_SECONDS * 1000);
      response = {
        products: validation.products,
        notes: validation.notes,
        meta: {
          cached: false,
          model: servedBy,
          promptVersion: PROMPT_VERSION,
          category: plan.category,
          market: plan.market,
          generatedAt: isoSeconds(now),
          expiresAt: isoSeconds(expiresAt),
          searches: research.usage.searches,
          nuances: plan.nuances.considered,
          nuancesNotApplicable: plan.nuances.skipped,
          dropped: summarizeDropped(validation.dropped),
        },
      };
      // Written before responding: work after the response isn't guaranteed to run.
      if (key !== null && response.products.length > 0) {
        try {
          await deps.cache.put({
            key,
            category: plan.category,
            market: plan.market,
            promptVersion: PROMPT_VERSION,
            bucket: plan.bucket,
            response: { ...response, meta: { ...response.meta, nuancesNotApplicable: [] } },
            expiresAt,
          });
        } catch (e) {
          deps.log({ event: "cache_write_failed", message: messageOf(e) });
        }
      }
    } catch (e) {
      return modelErrorResponse(e, deps.log);
    }
    return json(200, response);
  };
}

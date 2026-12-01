import { createClient } from "@supabase/supabase-js";
import { GLOBAL_DAILY_MODEL_CALLS, RATE_LIMIT } from "./config.ts";
import type { AuthResult, CacheStore, Deps, RateDecision, RateLimiter } from "./handler.ts";
import type { RecResponse } from "./types.ts";

/**
 * The token's own `is_anonymous` claim, or null if the payload can't be read. Only used after the Auth server
 * has accepted the token, so the signature is already checked.
 */
export function anonymousClaim(token: string): boolean | null {
  const payload = token.split(".")[1];
  if (!payload) return null;
  try {
    const b64 = payload.replace(/-/g, "+").replace(/_/g, "/").padEnd(Math.ceil(payload.length / 4) * 4, "=");
    const bytes = Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
    const claims = JSON.parse(new TextDecoder().decode(bytes));
    return typeof claims === "object" && claims !== null && claims.is_anonymous === true;
  } catch {
    return null;
  }
}

/**
 * Auth, cache and rate limit backed by the project's Supabase. Uses the service-role key, which bypasses
 * row-level security; the tables themselves grant nothing to app users (see the migration).
 */
export function supabaseDeps(
  url: string,
  serviceRoleKey: string,
  fetchImpl?: typeof fetch,
): Pick<Deps, "auth" | "cache" | "rateLimiter"> {
  const admin = createClient(url, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
    ...(fetchImpl ? { global: { fetch: fetchImpl } } : {}),
  });

  const auth = {
    async verify(token: string): Promise<AuthResult> {
      try {
        // Asks the Auth server, so revoked sessions and deleted users are rejected too.
        const { data, error } = await admin.auth.getUser(token);
        if (error) {
          const status = error.status ?? 0;
          return status >= 400 && status < 500 ? { kind: "invalid" } : { kind: "unavailable" };
        }
        if (!data.user) return { kind: "invalid" };
        // Either signal is enough: anonymous users must not pass because one of them was left out.
        const claim = anonymousClaim(token);
        if (claim === null) return { kind: "invalid" };
        return { kind: "ok", userId: data.user.id, anonymous: data.user.is_anonymous === true || claim };
      } catch (e) {
        console.error(
          JSON.stringify({ event: "auth_check_threw", message: e instanceof Error ? e.message : String(e) }),
        );
        return { kind: "unavailable" };
      }
    },
  };

  const cache: CacheStore = {
    async get(key, now) {
      const { data, error } = await admin
        .from("rec_cache")
        .select("response")
        .eq("cache_key", key)
        .gt("expires_at", now.toISOString())
        .maybeSingle();
      if (error) throw new Error(`rec_cache read: ${error.message}`);
      return data ? (data.response as RecResponse) : null;
    },
    async put(entry) {
      const { error } = await admin.from("rec_cache").upsert({
        cache_key: entry.key,
        category: entry.category,
        market: entry.market,
        prompt_version: entry.promptVersion,
        bucket: entry.bucket,
        response: entry.response,
        created_at: entry.response.meta.generatedAt,
        expires_at: entry.expiresAt.toISOString(),
      });
      if (error) throw new Error(`rec_cache write: ${error.message}`);
      // Expired rows are never read again; a write always expires in the future, so this can't hit one.
      const sweep = await admin.from("rec_cache").delete().lt("expires_at", entry.response.meta.generatedAt);
      if (sweep.error) throw new Error(`rec_cache sweep: ${sweep.error.message}`);
    },
  };

  const rateLimiter: RateLimiter = {
    async take(userId) {
      const { data, error } = await admin.rpc("rec_take_model_call", {
        p_user_id: userId,
        p_window_seconds: RATE_LIMIT.windowSeconds,
        p_max_user_calls: RATE_LIMIT.maxModelCalls,
        p_max_daily_calls: GLOBAL_DAILY_MODEL_CALLS,
      });
      if (error) throw new Error(`rec_take_model_call: ${error.message}`);
      if (data !== "ok" && data !== "user" && data !== "global") {
        throw new Error("rec_take_model_call returned an unexpected value");
      }
      return data as RateDecision;
    },
  };

  return { auth, cache, rateLimiter };
}

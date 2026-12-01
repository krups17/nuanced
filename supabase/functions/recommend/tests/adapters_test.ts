import { assert, assertEquals, assertRejects } from "@std/assert";
import { GLOBAL_DAILY_MODEL_CALLS, RATE_LIMIT } from "../config.ts";
import { anonymousClaim, supabaseDeps } from "../supabase_adapters.ts";
import { readSampleResponse } from "./fakes.ts";

// supabase-js against a recording fetch: checks the REST calls the adapters make. The SQL behind them is
// covered by supabase/tests/recs_cache_test.sql.

interface Seen {
  method: string;
  url: URL;
  headers: Headers;
  body: unknown;
}

function recordingFetch(reply: (seen: Seen) => Response | Promise<Response>) {
  const seen: Seen[] = [];
  const fetchImpl = (async (input: RequestInfo | URL, init?: RequestInit) => {
    const req = new Request(input, init);
    const text = await req.text();
    const s = { method: req.method, url: new URL(req.url), headers: req.headers, body: text ? JSON.parse(text) : null };
    seen.push(s);
    return reply(s);
  }) as typeof fetch;
  return { seen, fetchImpl };
}

/** An unsigned token with the given claims; the Auth server stand-in is what accepts or rejects it. */
function jwt(claims: Record<string, unknown>): string {
  const b64 = (v: unknown) =>
    btoa(String.fromCharCode(...new TextEncoder().encode(JSON.stringify(v))))
      .replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  return `${b64({ alg: "HS256", typ: "JWT" })}.${b64(claims)}.signature`;
}

const URL_BASE = "http://supabase.test";
const SERVICE_KEY = "service-role-key-for-tests";
const USER = "00000000-0000-4000-8000-000000000001";

Deno.test("auth: asks the Auth server about the caller's token", async () => {
  const token = jwt({ sub: USER, is_anonymous: false });
  const { seen, fetchImpl } = recordingFetch(() =>
    Response.json({ id: USER, aud: "authenticated", is_anonymous: false })
  );
  const { auth } = supabaseDeps(URL_BASE, SERVICE_KEY, fetchImpl);
  assertEquals(await auth.verify(token), { kind: "ok", userId: USER, anonymous: false });
  assertEquals(seen[0].url.pathname, "/auth/v1/user");
  assertEquals(seen[0].headers.get("authorization"), `Bearer ${token}`);
});

Deno.test("auth: anonymous if either the user record or the token's own claim says so", async () => {
  const anonUser = recordingFetch(() => Response.json({ id: USER, is_anonymous: true }));
  assertEquals(
    await supabaseDeps(URL_BASE, SERVICE_KEY, anonUser.fetchImpl).auth.verify(jwt({ sub: USER })),
    { kind: "ok", userId: USER, anonymous: true },
  );
  // Auth leaves the field out of the user record; the claim still catches it.
  const fieldMissing = recordingFetch(() => Response.json({ id: USER }));
  assertEquals(
    await supabaseDeps(URL_BASE, SERVICE_KEY, fieldMissing.fetchImpl).auth.verify(
      jwt({ sub: USER, is_anonymous: true }),
    ),
    { kind: "ok", userId: USER, anonymous: true },
  );
  // A token whose claims can't be read isn't trusted, even though Auth answered.
  assertEquals(
    await supabaseDeps(URL_BASE, SERVICE_KEY, fieldMissing.fetchImpl).auth.verify("not-a-jwt"),
    { kind: "invalid" },
  );
});

Deno.test("anonymousClaim reads base64url payloads and refuses garbage", () => {
  assertEquals(anonymousClaim(jwt({ is_anonymous: true })), true);
  assertEquals(anonymousClaim(jwt({ is_anonymous: false, name: "Zoë ✓" })), false);
  assertEquals(anonymousClaim(jwt({})), false);
  assertEquals(anonymousClaim("a.%%%.c"), null);
  assertEquals(anonymousClaim("single-part"), null);
});

Deno.test("auth: a rejected token is invalid; an Auth outage is unavailable (never a pass)", async () => {
  const rejected = recordingFetch(() => Response.json({ code: 403, msg: "invalid JWT" }, { status: 403 }));
  assertEquals(await supabaseDeps(URL_BASE, SERVICE_KEY, rejected.fetchImpl).auth.verify("bad"), { kind: "invalid" });
  const down = recordingFetch(() => new Response("upstream down", { status: 503 }));
  assertEquals(await supabaseDeps(URL_BASE, SERVICE_KEY, down.fetchImpl).auth.verify(jwt({})), { kind: "unavailable" });
  const thrown = recordingFetch(() => {
    throw new TypeError("network");
  });
  assertEquals(await supabaseDeps(URL_BASE, SERVICE_KEY, thrown.fetchImpl).auth.verify(jwt({})), {
    kind: "unavailable",
  });
});

Deno.test("cache: reads only unexpired rows for the key, upserts on write, then clears expired rows", async () => {
  const response = readSampleResponse();
  const { seen, fetchImpl } = recordingFetch((s) =>
    s.method === "GET" ? Response.json([{ response }]) : new Response(null, { status: s.method === "POST" ? 201 : 204 })
  );
  const { cache } = supabaseDeps(URL_BASE, SERVICE_KEY, fetchImpl);
  const now = new Date("2026-12-01T18:00:00Z");
  assertEquals(await cache.get("recs:abc", now), response);
  const get = seen[0];
  assertEquals(get.url.pathname, "/rest/v1/rec_cache");
  assertEquals(get.url.searchParams.get("cache_key"), "eq.recs:abc");
  assertEquals(get.url.searchParams.get("expires_at"), "gt.2026-12-01T18:00:00.000Z");
  assertEquals(get.headers.get("apikey"), SERVICE_KEY);

  await cache.put({
    key: "recs:abc",
    category: "lips",
    market: "CA",
    promptVersion: "v",
    bucket: {
      depth: "deep",
      depthConfirmed: true,
      undertone: "warm",
      redness: "balanced",
      chroma: "muted",
      contrast: "high",
      lipDepth: "similar",
    },
    response,
    expiresAt: new Date("2026-12-08T18:00:00Z"),
  });
  const put = seen[1];
  assertEquals([put.method, put.url.pathname], ["POST", "/rest/v1/rec_cache"]);
  assert(put.headers.get("prefer")?.includes("resolution=merge-duplicates"));
  const row = put.body as Record<string, unknown>;
  assertEquals(Object.keys(row).sort(), [
    "bucket",
    "cache_key",
    "category",
    "created_at",
    "expires_at",
    "market",
    "prompt_version",
    "response",
  ]);
  const sweep = seen[2];
  assertEquals([sweep.method, sweep.url.pathname], ["DELETE", "/rest/v1/rec_cache"]);
  assertEquals(sweep.url.searchParams.get("expires_at"), `lt.${response.meta.generatedAt}`);
});

Deno.test("cache: a missing row is null; a REST error throws", async () => {
  const empty = recordingFetch(() => Response.json([]));
  assertEquals(await supabaseDeps(URL_BASE, SERVICE_KEY, empty.fetchImpl).cache.get("recs:x", new Date()), null);
  const failing = recordingFetch(() =>
    Response.json({ message: "relation does not exist", code: "42P01" }, { status: 404 })
  );
  await assertRejects(() => supabaseDeps(URL_BASE, SERVICE_KEY, failing.fetchImpl).cache.get("recs:x", new Date()));
});

Deno.test("rate limit: calls the SQL function with parameter names that match the migration", async () => {
  const { seen, fetchImpl } = recordingFetch(() => Response.json("ok"));
  assertEquals(await supabaseDeps(URL_BASE, SERVICE_KEY, fetchImpl).rateLimiter.take("user-1"), "ok");
  assertEquals(seen[0].url.pathname, "/rest/v1/rpc/rec_take_model_call");
  assertEquals(seen[0].body, {
    p_user_id: "user-1",
    p_window_seconds: RATE_LIMIT.windowSeconds,
    p_max_user_calls: RATE_LIMIT.maxModelCalls,
    p_max_daily_calls: GLOBAL_DAILY_MODEL_CALLS,
  });

  const migration = Deno.readTextFileSync(
    new URL("../../../migrations/20261201000000_recs_cache.sql", import.meta.url),
  );
  const signature = migration.match(/create function public\.rec_take_model_call\(([^)]*)\)/)?.[1];
  assertEquals(signature?.split(",").map((p) => p.trim().split(/\s+/)[0]), Object.keys(seen[0].body as object));
});

Deno.test("rate limit: passes on the user and global decisions; an error or an unknown answer throws", async () => {
  for (const decision of ["user", "global"]) {
    const f = recordingFetch(() => Response.json(decision));
    assertEquals(await supabaseDeps(URL_BASE, SERVICE_KEY, f.fetchImpl).rateLimiter.take("u"), decision);
  }
  const failing = recordingFetch(() => Response.json({ message: "permission denied" }, { status: 401 }));
  await assertRejects(() => supabaseDeps(URL_BASE, SERVICE_KEY, failing.fetchImpl).rateLimiter.take("u"));
  const odd = recordingFetch(() => Response.json(true));
  await assertRejects(() => supabaseDeps(URL_BASE, SERVICE_KEY, odd.fetchImpl).rateLimiter.take("u"));
});

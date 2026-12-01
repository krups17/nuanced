// Local stand-ins for Supabase (Auth + the REST calls the function makes) and the Anthropic API, so the
// real entry point (index.ts) can be run and curled with no project, no keys and no network:
//
//   deno run --allow-net=127.0.0.1 --allow-read=../../../Packages/Recs tests/local_stack.ts
//   SUPABASE_URL=http://127.0.0.1:54400 SUPABASE_SERVICE_ROLE_KEY=local-service-key \
//   ANTHROPIC_API_KEY=local-dummy-key ANTHROPIC_BASE_URL=http://127.0.0.1:54401 \
//     deno run --allow-net --allow-env index.ts
//
// It prints two unsigned test tokens on start: a signed-in user and an anonymous one. The fake model answers
// with the sample response, once per uncached request.
import { startFakeAnthropic } from "./fake_anthropic_server.ts";
import { readSampleResponse, scriptFor, urlsIn } from "./fakes.ts";

const SUPABASE_PORT = 54400;
const ANTHROPIC_PORT = 54401;

function unsignedJwt(claims: Record<string, unknown>): string {
  const b64 = (v: unknown) => btoa(JSON.stringify(v)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  return `${b64({ alg: "none", typ: "JWT" })}.${b64(claims)}.local`;
}

const USER_TOKEN = unsignedJwt({ sub: "00000000-0000-4000-8000-00000000000a", is_anonymous: false });
const ANON_TOKEN = unsignedJwt({ sub: "00000000-0000-4000-8000-00000000000b", is_anonymous: true });
const users: Record<string, { id: string; is_anonymous: boolean }> = {
  [USER_TOKEN]: { id: "00000000-0000-4000-8000-00000000000a", is_anonymous: false },
  [ANON_TOKEN]: { id: "00000000-0000-4000-8000-00000000000b", is_anonymous: true },
};
const cache = new Map<string, { response: unknown; expires_at: string }>();
const calls = new Map<string, number>();
let daily = 0;

Deno.serve({ hostname: "127.0.0.1", port: SUPABASE_PORT }, async (req) => {
  const url = new URL(req.url);
  if (url.pathname === "/auth/v1/user") {
    const user = users[req.headers.get("authorization")?.replace(/^Bearer /, "") ?? ""];
    return user
      ? Response.json({ ...user, aud: "authenticated" })
      : Response.json({ code: 401, msg: "invalid JWT" }, { status: 401 });
  }
  if (url.pathname === "/rest/v1/rec_cache" && req.method === "GET") {
    const key = url.searchParams.get("cache_key")!.replace(/^eq\./, "");
    const after = url.searchParams.get("expires_at")!.replace(/^gt\./, "");
    const row = cache.get(key);
    return Response.json(row && row.expires_at > after ? [{ response: row.response }] : []);
  }
  if (url.pathname === "/rest/v1/rec_cache" && req.method === "POST") {
    const row = await req.json();
    cache.set(row.cache_key, { response: row.response, expires_at: new Date(row.expires_at).toISOString() });
    console.log(`[supabase] cached ${row.cache_key} (columns: ${Object.keys(row).sort().join(", ")})`);
    return new Response(null, { status: 201 });
  }
  if (url.pathname === "/rest/v1/rec_cache" && req.method === "DELETE") {
    console.log(`[supabase] sweep expired rows (${url.searchParams.get("expires_at")})`);
    return new Response(null, { status: 204 });
  }
  if (url.pathname === "/rest/v1/rpc/rec_take_model_call") {
    const { p_user_id, p_max_user_calls, p_max_daily_calls } = await req.json();
    const n = (calls.get(p_user_id) ?? 0) + 1;
    calls.set(p_user_id, n);
    const decision = n > p_max_user_calls ? "user" : ++daily > p_max_daily_calls ? "global" : "ok";
    console.log(
      `[supabase] model call: user ${n}/${p_max_user_calls}, all ${daily}/${p_max_daily_calls} → ${decision}`,
    );
    return Response.json(decision);
  }
  return Response.json({ message: `no stub for ${req.method} ${url.pathname}` }, { status: 404 });
});

const sample = readSampleResponse();
const script = Array.from(
  { length: 5 },
  () => scriptFor({ products: sample.products, notes: sample.notes }, urlsIn(sample)),
)
  .flat();
const api = startFakeAnthropic(script, ANTHROPIC_PORT);
console.log(`[stack] Supabase stand-in on http://127.0.0.1:${SUPABASE_PORT}, Anthropic stand-in on ${api.url}`);
console.log(`[stack] USER_TOKEN=${USER_TOKEN}`);
console.log(`[stack] ANON_TOKEN=${ANON_TOKEN}`);

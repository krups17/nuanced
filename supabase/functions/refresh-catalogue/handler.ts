import type { RunSummary } from "./refresh.ts";

export interface HandlerDeps {
  /** CATALOGUE_REFRESH_SECRET; null when it isn't set, which refuses every call. */
  secret: string | null;
  /** Null when ANTHROPIC_API_KEY isn't set. */
  refresh: (() => Promise<RunSummary>) | null;
  log(event: Record<string, unknown>): void;
}

function json(status: number, body: unknown, headers: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", ...headers },
  });
}

/** Equal strings, compared without an early exit (on fixed-length digests, so length leaks nothing either). */
export async function sameSecret(given: string, expected: string): Promise<boolean> {
  const digest = async (s: string) =>
    new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s)));
  const [a, b] = await Promise.all([digest(given), digest(expected)]);
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a[i] ^ b[i];
  return diff === 0;
}

/**
 * Starts one catalogue refresh run. Only the scheduler calls this: it must send the shared secret in
 * `x-refresh-secret`. The app never calls it; it reads the catalogue tables directly.
 */
export function createHandler(deps: HandlerDeps): (req: Request) => Promise<Response> {
  return async (req) => {
    if (req.method !== "POST") return json(405, { error: "method_not_allowed" }, { allow: "POST" });
    if (deps.secret === null || deps.secret.length < 32) {
      deps.log({ event: "not_configured", missing: "CATALOGUE_REFRESH_SECRET (at least 32 characters)" });
      return json(500, { error: "server_not_configured" });
    }
    const given = req.headers.get("x-refresh-secret");
    if (given === null || !(await sameSecret(given, deps.secret))) {
      return json(401, { error: "unauthorized" });
    }
    await req.body?.cancel();
    if (deps.refresh === null) {
      deps.log({ event: "not_configured", missing: "ANTHROPIC_API_KEY" });
      return json(500, { error: "server_not_configured" });
    }
    try {
      // Finished before responding: work after the response isn't guaranteed to run.
      return json(200, await deps.refresh());
    } catch (e) {
      deps.log({ event: "refresh_crashed", message: e instanceof Error ? e.message : String(e) });
      return json(500, { error: "internal_error" });
    }
  };
}

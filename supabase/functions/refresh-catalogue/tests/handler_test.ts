import { assert, assertEquals, assertFalse } from "@std/assert";
import { createHandler, type HandlerDeps, sameSecret } from "../handler.ts";
import type { RunSummary } from "../refresh.ts";

const SECRET = "s".repeat(40);

function setup(overrides: Partial<HandlerDeps> = {}) {
  const logs: Record<string, unknown>[] = [];
  let runs = 0;
  const summary = { status: "ok", cells: [] } as unknown as RunSummary;
  const deps: HandlerDeps = {
    secret: SECRET,
    refresh: () => {
      runs++;
      return Promise.resolve(summary);
    },
    log: (e) => logs.push(e),
    ...overrides,
  };
  return { handler: createHandler(deps), logs, runs: () => runs };
}

const post = (headers: Record<string, string> = { "x-refresh-secret": SECRET }) =>
  new Request("http://localhost/refresh-catalogue", { method: "POST", headers, body: "{}" });

Deno.test("only POST is accepted", async () => {
  const { handler, runs } = setup();
  const res = await handler(new Request("http://localhost/refresh-catalogue"));
  assertEquals(res.status, 405);
  assertEquals(res.headers.get("allow"), "POST");
  assertEquals(runs(), 0);
});

Deno.test("a missing or wrong secret is 401 and starts nothing", async () => {
  for (
    const headers of [
      {} as Record<string, string>,
      { "x-refresh-secret": "" },
      { "x-refresh-secret": "s".repeat(39) },
      { "x-refresh-secret": `${SECRET}x` },
      { authorization: `Bearer ${SECRET}` },
    ]
  ) {
    const { handler, runs } = setup();
    const res = await handler(post(headers));
    assertEquals(res.status, 401, JSON.stringify(headers));
    assertEquals((await res.json()).error, "unauthorized");
    assertEquals(runs(), 0);
  }
});

Deno.test("with no secret configured, or a short one, every call is refused", async () => {
  for (const secret of [null, "", "short-secret"]) {
    const { handler, logs, runs } = setup({ secret });
    const res = await handler(post({ "x-refresh-secret": secret ?? "anything" }));
    assertEquals(res.status, 500);
    assertEquals((await res.json()).error, "server_not_configured");
    assertEquals(runs(), 0);
    assertEquals(logs[0].event, "not_configured");
  }
});

Deno.test("with no API key configured, an authorised call is refused without running", async () => {
  const { handler, logs } = setup({ refresh: null });
  const res = await handler(post());
  assertEquals(res.status, 500);
  assertEquals(logs, [{ event: "not_configured", missing: "ANTHROPIC_API_KEY" }]);
});

Deno.test("the right secret runs one refresh and returns its summary", async () => {
  const { handler, runs } = setup();
  const res = await handler(post());
  assertEquals(res.status, 200);
  assertEquals(await res.json(), { status: "ok", cells: [] });
  assertEquals(runs(), 1);
});

Deno.test("a crash in the run is a 500 that doesn't leak the message", async () => {
  const { handler, logs } = setup({ refresh: () => Promise.reject(new Error("db password is hunter2")) });
  const res = await handler(post());
  assertEquals(res.status, 500);
  const body = await res.text();
  assertEquals(JSON.parse(body), { error: "internal_error" });
  assertFalse(body.includes("hunter2"));
  assertEquals(logs[0].event, "refresh_crashed");
});

Deno.test("secret comparison", async () => {
  assert(await sameSecret(SECRET, SECRET));
  assertFalse(await sameSecret(SECRET.slice(1), SECRET));
  assertFalse(await sameSecret("", SECRET));
  assertFalse(await sameSecret(`${SECRET.slice(0, -1)}t`, SECRET));
});

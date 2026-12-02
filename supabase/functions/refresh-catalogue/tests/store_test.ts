import { assert, assertEquals, assertRejects } from "@std/assert";
import { mergeCell } from "../catalogue.ts";
import type { RunSummary } from "../refresh.ts";
import { validateOutput } from "../schema.ts";
import { supabaseStore } from "../supabase_store.ts";
import { groundingFor, readCellOutput, twoToneCell, urlsIn } from "./fakes.ts";

// The Supabase store against a recording fetch: checks the PostgREST requests supabase-js sends.

const KEY = "local-service-role-key-for-tests";

interface Sent {
  method: string;
  path: string;
  params: URLSearchParams;
  headers: Headers;
  body: unknown;
}

function recorder(reply: (req: Sent) => { status?: number; body: unknown } = () => ({ body: [] })) {
  const sent: Sent[] = [];
  const fetchImpl: typeof fetch = async (input, init) => {
    const req = new Request(input, init);
    const url = new URL(req.url);
    const raw = await req.text();
    const s: Sent = {
      method: req.method,
      path: url.pathname,
      params: url.searchParams,
      headers: req.headers,
      body: raw ? JSON.parse(raw) : null,
    };
    sent.push(s);
    const r = reply(s);
    return new Response(JSON.stringify(r.body), {
      status: r.status ?? 200,
      headers: { "content-type": "application/json" },
    });
  };
  return { sent, store: supabaseStore("http://127.0.0.1:54321", KEY, fetchImpl) };
}

Deno.test("every request uses the service-role key", async () => {
  const { sent, store } = recorder();
  await store.cellStates();
  assertEquals(sent[0].headers.get("apikey"), KEY);
  assertEquals(sent[0].headers.get("authorization"), `Bearer ${KEY}`);
});

Deno.test("cell states and today's usage are read from their tables", async () => {
  const { sent, store } = recorder((s) =>
    s.path.endsWith("/catalogue_cells")
      ? { body: [{ id: "a", last_attempted_at: "2026-12-01T00:00:00Z" }, { id: "b", last_attempted_at: null }] }
      : {
        body: [{ searches: 3, input_tokens: 100, output_tokens: 10 }, {
          searches: 1,
          input_tokens: 5,
          output_tokens: 5,
        }],
      }
  );
  assertEquals(
    await store.cellStates(),
    new Map([["a", { lastAttemptedAt: "2026-12-01T00:00:00Z" }], ["b", { lastAttemptedAt: null }]]),
  );
  assertEquals(await store.usageSince(new Date("2026-12-01T00:00:00Z")), { searches: 4, tokens: 120 });
  assertEquals(sent[0].path, "/rest/v1/catalogue_cells");
  assertEquals(sent[0].params.get("select"), "id,last_attempted_at");
  assertEquals(sent[1].path, "/rest/v1/catalogue_runs");
  assertEquals(sent[1].params.get("started_at"), "gte.2026-12-01T00:00:00.000Z");
});

Deno.test("a run is inserted as running and then updated with its summary", async () => {
  const { sent, store } = recorder((s) => (s.method === "POST" ? { status: 201, body: { id: 42 } } : { body: null }));
  const id = await store.startRun(new Date("2026-12-01T10:00:00Z"));
  assertEquals(id, 42);
  assertEquals(sent[0].body, { started_at: "2026-12-01T10:00:00.000Z", status: "running" });
  await store.finishRun(
    42,
    {
      status: "partial",
      model: "claude-haiku-5-5",
      promptVersion: "v",
      cells: [],
      productsAdded: 1,
      productsUpdated: 2,
      productsMarkedStale: 3,
      productsDropped: 4,
      shadesAdded: 0,
      shadesUpdated: 0,
      shadesMarkedStale: 0,
      inputTokens: 5,
      outputTokens: 6,
      searches: 7,
      tokenCostUsd: 0.1234567891,
      stoppedBecause: "max_cells",
    } satisfies RunSummary,
  );
  const update = sent[1];
  assertEquals([update.method, update.params.get("id")], ["PATCH", "eq.42"]);
  const body = update.body as Record<string, unknown>;
  assertEquals(body.status, "partial");
  assertEquals(body.token_cost_usd, 0.123457);
  assertEquals(body.stopped_because, "max_cells");
  assertEquals([body.products_added, body.products_marked_stale, body.products_dropped], [1, 3, 4]);
  assert(typeof body.finished_at === "string");
});

Deno.test("loading a cell's rows asks for what the cell listed and for the named products", async () => {
  const { sent, store } = recorder((s) =>
    s.path.endsWith("/catalogue_products")
      ? {
        body: s.params.has("cells")
          ? [{ id: "a/x", cells: ["c1"] }]
          : [{ id: "a/x", cells: ["c1"] }, { id: "b/y", cells: [] }],
      }
      : { body: [{ id: "a/x/s", product_id: "a/x" }] }
  );
  const rows = await store.loadForCell("lips-twotone:CA", ["a/x", "b/y"]);
  assertEquals(rows.products.map((p) => p.id), ["a/x", "b/y"], "no duplicates");
  assertEquals(rows.shades.map((s) => s.id), ["a/x/s"]);
  assertEquals(
    sent.map((s) =>
      `${s.path.split("/").at(-1)} ${
        [...s.params].filter(([k]) => k !== "select").map(([k, v]) => `${k}=${v}`).join("&")
      }`
    ),
    [
      "catalogue_products cells=cs.{lips-twotone:CA}",
      "catalogue_products id=in.(a/x,b/y)",
      "catalogue_shades cells=cs.{lips-twotone:CA}",
      "catalogue_shades product_id=in.(a/x,b/y)",
    ],
  );

  const none = recorder();
  await none.store.loadForCell("c", []);
  assertEquals(none.sent.length, 2, "no `in` filter with an empty list");
});

Deno.test("saving upserts products before shades, merging on the primary key", async () => {
  const v = validateOutput(readCellOutput(), twoToneCell(), groundingFor(urlsIn(readCellOutput())));
  assert(v.ok);
  const merged = mergeCell(twoToneCell(), v.products, [], [], new Date("2026-12-01T10:00:00Z"));
  const { sent, store } = recorder(() => ({ status: 201, body: null }));
  await store.save(merged.products, merged.shades);
  assertEquals(sent.map((s) => `${s.method} ${s.path}`), [
    "POST /rest/v1/catalogue_products",
    "POST /rest/v1/catalogue_shades",
  ]);
  for (const s of sent) {
    assert(s.headers.get("prefer")?.includes("resolution=merge-duplicates"), s.headers.get("prefer")!);
  }
  assertEquals(sent[0].body, JSON.parse(JSON.stringify(merged.products)));
  assertEquals((sent[1].body as unknown[]).length, 4);

  const empty = recorder();
  await empty.store.save([], []);
  assertEquals(empty.sent.length, 0);
});

Deno.test("marking a cell sets last_refreshed_at only when it worked", async () => {
  const { sent, store } = recorder(() => ({ status: 201, body: null }));
  const at = new Date("2026-12-01T10:00:00Z");
  await store.markCell("c1", at, "ok", null);
  await store.markCell("c2", at, "failed", "refused");
  assertEquals(sent[0].body, {
    id: "c1",
    last_attempted_at: at.toISOString(),
    last_refreshed_at: at.toISOString(),
    last_status: "ok",
    last_error: null,
  });
  assertEquals(sent[1].body, {
    id: "c2",
    last_attempted_at: at.toISOString(),
    last_status: "failed",
    last_error: "refused",
  });
});

Deno.test("a database error is thrown with what failed, never swallowed", async () => {
  const { store } = recorder(() => ({ status: 500, body: { message: "relation does not exist", code: "42P01" } }));
  await assertRejects(() => store.cellStates(), Error, "catalogue_cells read: relation does not exist");
  await assertRejects(() => store.save([{ id: "a/b" } as never], []), Error, "catalogue_products upsert");
});

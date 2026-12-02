import type {
  BetaContentBlock,
  BetaMessage,
  BetaMessageStreamParams,
} from "@anthropic-ai/sdk/resources/beta/messages/messages";
import { allCells, type Cell, type CellState } from "../cells.ts";
import type { ModelClient } from "../model.ts";
import type { CatalogueDb, CellStatus, RunSummary } from "../refresh.ts";
import { type Grounding, normalizeUrl } from "../schema.ts";
import type { ModelOutput, ProductRow, ShadeRow } from "../types.ts";

export function readCellOutput(): ModelOutput {
  return JSON.parse(Deno.readTextFileSync(new URL("./fixtures/cell-output.json", import.meta.url)));
}

/** The cell the fixture answers. */
export function twoToneCell(): Cell {
  return allCells().find((c) => c.id === "lips-twotone:CA")!;
}

export function cellById(id: string): Cell {
  const cell = allCells().find((c) => c.id === id);
  if (!cell) throw new Error(`no cell ${id}`);
  return cell;
}

/** Every URL in an output, as search would have returned them. */
export function urlsIn(output: Pick<ModelOutput, "products">): string[] {
  return output.products.flatMap((p) => [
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
    model: "claude-haiku-5-5",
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

/** One search returning the given URLs, then a structuring turn returning `output`. */
export function scriptFor(output: unknown, urls: string[], searches = 1): BetaMessage[] {
  const calls = Array.from({ length: searches }, (_, i) => [searchCall(`s${i}`), searchResults(`s${i}`, urls)]).flat();
  return [
    message("end_turn", [...calls, text("PRODUCT: notes…")]),
    message("end_turn", [thinking(), text(JSON.stringify(output))]),
  ];
}

/** The catalogue tables in memory, with the same semantics the Supabase store relies on. */
export class MemoryDb implements CatalogueDb {
  products = new Map<string, ProductRow>();
  shades = new Map<string, ShadeRow>();
  cells = new Map<
    string,
    { lastAttemptedAt: string | null; lastRefreshedAt: string | null; status: CellStatus | null; error: string | null }
  >();
  runs: { id: number; startedAt: string; summary: RunSummary | null }[] = [];
  failSave = false;

  cellStates(): Promise<Map<string, CellState>> {
    return Promise.resolve(new Map([...this.cells].map(([id, c]) => [id, { lastAttemptedAt: c.lastAttemptedAt }])));
  }
  usageSince(since: Date) {
    const rows = this.runs.filter((r) => Date.parse(r.startedAt) >= since.getTime() && r.summary);
    return Promise.resolve(rows.reduce(
      (t, r) => ({
        searches: t.searches + r.summary!.searches,
        tokens: t.tokens + r.summary!.inputTokens + r.summary!.outputTokens,
      }),
      { searches: 0, tokens: 0 },
    ));
  }
  startRun(at: Date) {
    const id = this.runs.length + 1;
    this.runs.push({ id, startedAt: at.toISOString(), summary: null });
    return Promise.resolve(id);
  }
  finishRun(id: number, summary: RunSummary) {
    this.runs.find((r) => r.id === id)!.summary = structuredClone(summary);
    return Promise.resolve();
  }
  loadForCell(cellId: string, productIds: string[]) {
    const products = [...this.products.values()].filter((p) => p.cells.includes(cellId) || productIds.includes(p.id));
    const shades = [...this.shades.values()].filter((s) =>
      s.cells.includes(cellId) || productIds.includes(s.product_id)
    );
    return Promise.resolve(structuredClone({ products, shades }));
  }
  save(products: ProductRow[], shades: ShadeRow[]) {
    if (this.failSave) return Promise.reject(new Error("database unavailable"));
    for (const p of products) this.products.set(p.id, structuredClone(p));
    for (const s of shades) {
      if (!this.products.has(s.product_id)) return Promise.reject(new Error(`shade ${s.id} has no product`));
      this.shades.set(s.id, structuredClone(s));
    }
    return Promise.resolve();
  }
  markCell(cellId: string, at: Date, status: CellStatus, error: string | null) {
    const prev = this.cells.get(cellId);
    this.cells.set(cellId, {
      lastAttemptedAt: at.toISOString(),
      lastRefreshedAt: status === "ok" ? at.toISOString() : prev?.lastRefreshedAt ?? null,
      status,
      error,
    });
    return Promise.resolve();
  }
}

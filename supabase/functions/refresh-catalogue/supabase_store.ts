import { createClient } from "@supabase/supabase-js";
import type { CellState } from "./cells.ts";
import type { CatalogueDb, CellStatus, RunSummary } from "./refresh.ts";
import type { ProductRow, ShadeRow } from "./types.ts";

function check<T>(what: string, res: { data: T; error: { message: string } | null }): T {
  if (res.error) throw new Error(`${what}: ${res.error.message}`);
  return res.data;
}

/** The catalogue tables through the project's REST API, with the service-role key (which bypasses RLS). */
export function supabaseStore(url: string, serviceRoleKey: string, fetchImpl?: typeof fetch): CatalogueDb {
  const db = createClient(url, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
    ...(fetchImpl ? { global: { fetch: fetchImpl } } : {}),
  });

  return {
    async cellStates() {
      const rows = check("catalogue_cells read", await db.from("catalogue_cells").select("id, last_attempted_at"));
      return new Map(
        (rows ?? []).map((r: { id: string; last_attempted_at: string | null }) => [
          r.id,
          { lastAttemptedAt: r.last_attempted_at } satisfies CellState,
        ]),
      );
    },

    async usageSince(since) {
      const rows = check(
        "catalogue_runs read",
        await db.from("catalogue_runs").select("searches, input_tokens, output_tokens").gte(
          "started_at",
          since.toISOString(),
        ),
      ) as { searches: number; input_tokens: number; output_tokens: number }[];
      return rows.reduce(
        (t, r) => ({ searches: t.searches + r.searches, tokens: t.tokens + r.input_tokens + r.output_tokens }),
        { searches: 0, tokens: 0 },
      );
    },

    async startRun(at) {
      const row = check(
        "catalogue_runs insert",
        await db.from("catalogue_runs").insert({ started_at: at.toISOString(), status: "running" }).select("id")
          .single(),
      ) as { id: number };
      return row.id;
    },

    async finishRun(id, s: RunSummary) {
      check(
        "catalogue_runs update",
        await db.from("catalogue_runs").update({
          finished_at: new Date().toISOString(),
          status: s.status,
          model: s.model,
          prompt_version: s.promptVersion,
          cells: s.cells,
          products_added: s.productsAdded,
          products_updated: s.productsUpdated,
          products_marked_stale: s.productsMarkedStale,
          products_dropped: s.productsDropped,
          input_tokens: s.inputTokens,
          output_tokens: s.outputTokens,
          searches: s.searches,
          token_cost_usd: Number(s.tokenCostUsd.toFixed(6)),
          stopped_because: s.stoppedBecause,
        }).eq("id", id),
      );
    },

    async loadForCell(cellId, productIds) {
      const products = new Map<string, ProductRow>();
      const shades = new Map<string, ShadeRow>();
      const listed = check(
        "catalogue_products read",
        await db.from("catalogue_products").select("*").contains("cells", [cellId]),
      ) as ProductRow[];
      for (const p of listed) products.set(p.id, p);
      if (productIds.length) {
        const named = check(
          "catalogue_products read",
          await db.from("catalogue_products").select("*").in("id", productIds),
        ) as ProductRow[];
        for (const p of named) products.set(p.id, p);
      }
      const listedShades = check(
        "catalogue_shades read",
        await db.from("catalogue_shades").select("*").contains("cells", [cellId]),
      ) as ShadeRow[];
      for (const s of listedShades) shades.set(s.id, s);
      if (productIds.length) {
        const named = check(
          "catalogue_shades read",
          await db.from("catalogue_shades").select("*").in("product_id", productIds),
        ) as ShadeRow[];
        for (const s of named) shades.set(s.id, s);
      }
      return { products: [...products.values()], shades: [...shades.values()] };
    },

    async save(products, shades) {
      // Products first: shades reference them.
      if (products.length) check("catalogue_products upsert", await db.from("catalogue_products").upsert(products));
      if (shades.length) check("catalogue_shades upsert", await db.from("catalogue_shades").upsert(shades));
    },

    async markCell(cellId, at, status: CellStatus, error) {
      const row: Record<string, unknown> = {
        id: cellId,
        last_attempted_at: at.toISOString(),
        last_status: status,
        last_error: error,
      };
      if (status === "ok") row.last_refreshed_at = at.toISOString();
      check("catalogue_cells upsert", await db.from("catalogue_cells").upsert(row));
    },
  };
}

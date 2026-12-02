import type { Cell } from "./cells.ts";
import { MAX_SOURCES_PER_PRODUCT } from "./config.ts";
import { normalizeUrl, productKey, slug } from "./schema.ts";
import type {
  DeepSkin,
  Formula,
  Market,
  ModelProduct,
  ModelShade,
  ProductRow,
  RangeInfo,
  ShadeColor,
  ShadeRow,
  Source,
  Wear,
} from "./types.ts";

export function shadeKey(productId: string, shadeName: string): string {
  return `${productId}/${slug(shadeName)}`;
}

export interface MergeStats {
  productsAdded: number;
  productsUpdated: number;
  productsMarkedStale: number;
  shadesAdded: number;
  shadesUpdated: number;
  shadesMarkedStale: number;
}

export interface CellMerge {
  /** Every row to write: new, updated, and those this cell no longer lists. */
  products: ProductRow[];
  shades: ShadeRow[];
  stats: MergeStats;
}

/** A new value unless it is unknown, in which case what was known before stays. */
function known<T>(next: T, previous: T): T {
  return next === "unknown" || next === null ? previous : next;
}

function mergeFormula(next: Formula, prev: Formula): Formula {
  return {
    finish: known(next.finish, prev.finish),
    coverage: known(next.coverage, prev.coverage),
    consistency: known(next.consistency, prev.consistency),
    texture: known(next.texture, prev.texture),
    settlesIntoLines: known(next.settlesIntoLines, prev.settlesIntoLines),
    emphasisesTexture: known(next.emphasisesTexture, prev.emphasisesTexture),
    hydration: known(next.hydration, prev.hydration),
  };
}

function mergeWear(next: Wear, prev: Wear): Wear {
  return {
    wearTime: known(next.wearTime, prev.wearTime),
    oxidation: known(next.oxidation, prev.oxidation),
    transfer: known(next.transfer, prev.transfer),
    notes: known(next.notes, prev.notes),
  };
}

function mergeDeepSkin(next: DeepSkin, prev: DeepSkin): DeepSkin {
  return next.evidence === "none" ? prev : next;
}

function mergeRange(next: RangeInfo, prev: RangeInfo): RangeInfo {
  return {
    shadeCount: known(next.shadeCount, prev.shadeCount),
    deepShadeCount: known(next.deepShadeCount, prev.deepShadeCount),
    deepShadesShareUndertone: known(next.deepShadesShareUndertone, prev.deepShadesShareUndertone),
    notes: known(next.notes, prev.notes),
  };
}

/** Newest first, one per URL, capped. */
function mergeSources(next: Source[], prev: Source[]): Source[] {
  const seen = new Set<string>();
  const out: Source[] = [];
  for (const s of [...next, ...prev]) {
    const key = normalizeUrl(s.url) ?? s.url;
    if (seen.has(key)) continue;
    seen.add(key);
    out.push(s);
  }
  return out.slice(0, MAX_SOURCES_PER_PRODUCT);
}

const METHOD_RANK: Record<ShadeColor["method"], number> = {
  publishedHex: 3,
  estimatedFromShadeDescription: 2,
  estimatedFromReviews: 1,
  unknown: 0,
};

/** The better-founded colour: a published hex beats an estimate, and a new reading wins a tie. */
function mergeShadeColor(next: ShadeColor, prev: ShadeColor): ShadeColor {
  return METHOD_RANK[next.method] >= METHOD_RANK[prev.method] ? next : prev;
}

function withCell(cells: readonly string[], cellId: string): string[] {
  return [...new Set([...cells, cellId])].sort();
}

function productRow(cell: Cell, p: ModelProduct, prev: ProductRow | undefined, now: string): ProductRow {
  const market: Market = cell.market;
  const prevOffer = prev?.offers[market];
  const offers = {
    ...prev?.offers,
    [market]: {
      price: p.price.amount ?? prevOffer?.price ?? null,
      currency: p.price.currency,
      // A fresh answer with no allowed buy link keeps the earlier links rather than losing them.
      buyLinks: p.whereToBuy.length ? p.whereToBuy : prevOffer?.buyLinks ?? [],
    },
  };
  const nuanceNotes = [
    ...(prev?.nuance_notes ?? []).filter((n) => !cell.nuances.includes(n.kind)),
    ...p.nuanceNotes,
  ].sort((a, b) => (a.kind < b.kind ? -1 : a.kind > b.kind ? 1 : 0));
  return {
    id: productKey(p.brand, p.productName),
    brand: prev?.brand ?? p.brand,
    product_name: prev?.product_name ?? p.productName,
    category: p.category,
    product_type: p.productType,
    formula: prev ? mergeFormula(p.formula, prev.formula) : p.formula,
    wear: prev ? mergeWear(p.wear, prev.wear) : p.wear,
    deep_skin: prev ? mergeDeepSkin(p.deepSkin, prev.deep_skin) : p.deepSkin,
    range_info: prev ? mergeRange(p.range, prev.range_info) : p.range,
    offers,
    markets: (Object.keys(offers) as Market[]).sort(),
    nuance_notes: nuanceNotes,
    sources: mergeSources(p.sources, prev?.sources ?? []),
    cells: withCell(prev?.cells ?? [], cell.id),
    first_seen_at: prev?.first_seen_at ?? now,
    last_verified_at: now,
    stale: false,
  };
}

function shadeRow(cell: Cell, productId: string, s: ModelShade, prev: ShadeRow | undefined, now: string): ShadeRow {
  const flags = new Map((prev?.flags ?? []).map((f) => [f.flag, f]));
  for (const f of s.flags) flags.set(f.flag, f);
  return {
    id: shadeKey(productId, s.shadeName),
    product_id: productId,
    shade_name: prev?.shade_name ?? s.shadeName,
    shade_color: prev ? mergeShadeColor(s.shadeColor, prev.shade_color) : s.shadeColor,
    flags: [...flags.values()].sort((a, b) => (a.flag < b.flag ? -1 : 1)),
    cells: withCell(prev?.cells ?? [], cell.id),
    first_seen_at: prev?.first_seen_at ?? now,
    last_verified_at: now,
    stale: false,
  };
}

/** Takes this cell off a row it no longer lists; a row no cell lists any more becomes stale (never deleted). */
function unlisted<T extends { cells: string[]; stale: boolean }>(
  row: T,
  cellId: string,
): { row: T; newlyStale: boolean } {
  const cells = row.cells.filter((c) => c !== cellId);
  const stale = cells.length === 0;
  return { row: { ...row, cells, stale: row.stale || stale }, newlyStale: stale && !row.stale };
}

/**
 * Folds one cell's validated research into the catalogue rows it touches: `existingProducts` and
 * `existingShades` must hold every row this cell listed before and every row with a key in `found`.
 */
export function mergeCell(
  cell: Cell,
  found: readonly ModelProduct[],
  existingProducts: readonly ProductRow[],
  existingShades: readonly ShadeRow[],
  now: Date,
): CellMerge {
  const at = now.toISOString();
  const prevProducts = new Map(existingProducts.map((r) => [r.id, r]));
  const prevShades = new Map(existingShades.map((r) => [r.id, r]));
  const products = new Map<string, ProductRow>();
  const shades = new Map<string, ShadeRow>();
  const stats: MergeStats = {
    productsAdded: 0,
    productsUpdated: 0,
    productsMarkedStale: 0,
    shadesAdded: 0,
    shadesUpdated: 0,
    shadesMarkedStale: 0,
  };

  for (const p of found) {
    const id = productKey(p.brand, p.productName);
    const prev = products.get(id) ?? prevProducts.get(id);
    if (!products.has(id)) prev ? stats.productsUpdated++ : stats.productsAdded++;
    products.set(id, productRow(cell, p, prev, at));
    for (const s of p.shades) {
      const sid = shadeKey(id, s.shadeName);
      const prevShade = shades.get(sid) ?? prevShades.get(sid);
      if (!shades.has(sid)) prevShade ? stats.shadesUpdated++ : stats.shadesAdded++;
      shades.set(sid, shadeRow(cell, id, s, prevShade, at));
    }
  }

  for (const r of existingProducts) {
    if (products.has(r.id) || !r.cells.includes(cell.id)) continue;
    const { row, newlyStale } = unlisted(r, cell.id);
    if (newlyStale) stats.productsMarkedStale++;
    products.set(r.id, row);
  }
  for (const r of existingShades) {
    if (shades.has(r.id) || !r.cells.includes(cell.id)) continue;
    const { row, newlyStale } = unlisted(r, cell.id);
    if (newlyStale) stats.shadesMarkedStale++;
    shades.set(r.id, row);
  }

  const byId = <T extends { id: string }>(a: T, b: T) => (a.id < b.id ? -1 : a.id > b.id ? 1 : 0);
  return { products: [...products.values()].sort(byId), shades: [...shades.values()].sort(byId), stats };
}

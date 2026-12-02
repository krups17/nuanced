-- The shared product catalogue the app matches people against on the phone, and the bookkeeping for the
-- scheduled function that keeps it fresh.
--
-- No personal data at all: products, shades and where to buy them, as research found them. The app reads
-- the catalogue with the anon key (read-only); only the refresh function, using the service role, writes.

create table public.catalogue_products (
  id text primary key check (id ~ '^[a-z0-9-]+/[a-z0-9-]+$'),
  brand text not null,
  product_name text not null,
  category text not null check (category in ('lips', 'foundationConcealer', 'blushBronzer', 'eyes')),
  product_type text not null check (product_type in (
    'lipstick', 'liquidLipstick', 'lipGloss', 'lipTint', 'lipBalm', 'lipLiner',
    'foundation', 'skinTint', 'concealer', 'colorCorrector', 'powder',
    'blush', 'bronzer', 'eyeshadow', 'eyeliner', 'mascara', 'brow'
  )),
  formula jsonb not null,
  wear jsonb not null,
  deep_skin jsonb not null,
  -- Shade count, deep shade count, whether the deep shades all lean one way.
  range_info jsonb not null,
  -- Per market: {"CA": {"price": 16.99, "currency": "CAD", "buyLinks": [{"store": …, "url": …}]}}.
  offers jsonb not null default '{}'::jsonb,
  markets text[] not null default '{}' check (markets <@ array['CA', 'US']),
  nuance_notes jsonb not null default '[]'::jsonb,
  sources jsonb not null default '[]'::jsonb,
  -- The cells whose latest research listed this product. Empty means stale: kept, never deleted.
  cells text[] not null default '{}',
  first_seen_at timestamptz not null default now(),
  last_verified_at timestamptz not null default now(),
  stale boolean not null default false
);

create index catalogue_products_category_idx on public.catalogue_products (category);
create index catalogue_products_markets_idx on public.catalogue_products using gin (markets);
create index catalogue_products_cells_idx on public.catalogue_products using gin (cells);

create table public.catalogue_shades (
  id text primary key,
  product_id text not null references public.catalogue_products (id) on delete cascade,
  shade_name text not null,
  -- {"hex": "#8A4B4A" | null, "plainName": …, "method": …, "confidence": …}
  shade_color jsonb not null,
  -- What wearers or retailers report about the shade (runs warm, ashy, white cast…).
  flags jsonb not null default '[]'::jsonb,
  cells text[] not null default '{}',
  first_seen_at timestamptz not null default now(),
  last_verified_at timestamptz not null default now(),
  stale boolean not null default false
);

create index catalogue_shades_product_idx on public.catalogue_shades (product_id);
create index catalogue_shades_cells_idx on public.catalogue_shades using gin (cells);

-- Read-only to the app; writes only by the service role (which bypasses row-level security).
alter table public.catalogue_products enable row level security;
alter table public.catalogue_shades enable row level security;
create policy catalogue_products_read on public.catalogue_products for select to anon, authenticated using (true);
create policy catalogue_shades_read on public.catalogue_shades for select to anon, authenticated using (true);
revoke all on table public.catalogue_products, public.catalogue_shades from anon, authenticated;
grant select on table public.catalogue_products, public.catalogue_shades to anon, authenticated;

-- When each research cell was last tried and last refreshed. Private to the function.
create table public.catalogue_cells (
  id text primary key,
  last_attempted_at timestamptz,
  last_refreshed_at timestamptz,
  last_status text check (last_status in ('ok', 'failed')),
  last_error text
);

-- One row per scheduled run: what it did and what it used. Private to the function.
create table public.catalogue_runs (
  id bigint generated always as identity primary key,
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  status text not null check (status in ('running', 'ok', 'partial', 'failed')),
  model text,
  prompt_version text,
  cells jsonb not null default '[]'::jsonb,
  products_added integer not null default 0,
  products_updated integer not null default 0,
  products_marked_stale integer not null default 0,
  products_dropped integer not null default 0,
  input_tokens bigint not null default 0,
  output_tokens bigint not null default 0,
  searches integer not null default 0,
  token_cost_usd numeric(12, 6) not null default 0,
  stopped_because text
);

create index catalogue_runs_started_at_idx on public.catalogue_runs (started_at);

alter table public.catalogue_cells enable row level security;
alter table public.catalogue_runs enable row level security;
revoke all on table public.catalogue_cells, public.catalogue_runs from anon, authenticated;

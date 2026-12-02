-- Checks the catalogue migration: the app's roles can read the catalogue and nothing else, and can't write.
-- Run against a database with the migrations applied (local Supabase, or any Postgres with the
-- anon/authenticated/service_role roles):
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/catalogue_test.sql
-- Everything happens in one transaction that is rolled back.

begin;

-- Seed as the service role, as the refresh function does.
set local role service_role;
insert into public.catalogue_products
  (id, brand, product_name, category, product_type, formula, wear, deep_skin, range_info, offers, markets)
values
  ('sample-beauty/velvet-cream-lipstick', 'Sample Beauty', 'Velvet Cream Lipstick', 'lips', 'lipstick',
   '{}', '{}', '{"evidence": "none", "summary": null}', '{}',
   '{"CA": {"price": 16.99, "currency": "CAD", "buyLinks": []}}', array['CA']);
insert into public.catalogue_shades (id, product_id, shade_name, shade_color)
values ('sample-beauty/velvet-cream-lipstick/cocoa-rose', 'sample-beauty/velvet-cream-lipstick', 'Cocoa Rose',
        '{"hex": "#8A4B4A", "plainName": "medium rosy brown", "method": "unknown", "confidence": "low"}');
insert into public.catalogue_cells (id, last_attempted_at, last_status) values ('base:CA:lips:deep:warm', now(), 'ok');
insert into public.catalogue_runs (status) values ('ok');
update public.catalogue_products set stale = true where id = 'sample-beauty/velvet-cream-lipstick';
reset role;

do $$
begin
  assert (select relrowsecurity from pg_class where oid = 'public.catalogue_products'::regclass), 'RLS off on products';
  assert (select relrowsecurity from pg_class where oid = 'public.catalogue_shades'::regclass), 'RLS off on shades';
  assert (select relrowsecurity from pg_class where oid = 'public.catalogue_cells'::regclass), 'RLS off on cells';
  assert (select relrowsecurity from pg_class where oid = 'public.catalogue_runs'::regclass), 'RLS off on runs';
end $$;

-- The app's roles: read the catalogue, write nothing, see nothing private.
set local role anon;
do $$
begin
  assert (select count(*) from public.catalogue_products) = 1, 'anon cannot read products';
  assert (select count(*) from public.catalogue_shades) = 1, 'anon cannot read shades';
  begin
    insert into public.catalogue_products (id, brand, product_name, category, product_type, formula, wear, deep_skin, range_info)
    values ('x/y', 'X', 'Y', 'lips', 'lipstick', '{}', '{}', '{}', '{}');
    assert false, 'anon could insert a product';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.catalogue_products set brand = 'Changed';
    assert false, 'anon could update products';
  exception when insufficient_privilege then null;
  end;
  begin
    delete from public.catalogue_shades;
    assert false, 'anon could delete shades';
  exception when insufficient_privilege then null;
  end;
  begin
    perform 1 from public.catalogue_runs;
    assert false, 'anon could read runs';
  exception when insufficient_privilege then null;
  end;
  begin
    perform 1 from public.catalogue_cells;
    assert false, 'anon could read cells';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

set local role authenticated;
do $$
begin
  assert (select count(*) from public.catalogue_products) = 1, 'authenticated cannot read products';
  begin
    update public.catalogue_shades set shade_name = 'Changed';
    assert false, 'authenticated could update shades';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.catalogue_runs (status) values ('ok');
    assert false, 'authenticated could write runs';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

-- Constraints, and shades go with their product.
set local role service_role;
do $$
begin
  begin
    insert into public.catalogue_products (id, brand, product_name, category, product_type, formula, wear, deep_skin, range_info, markets)
    values ('a/b', 'A', 'B', 'lips', 'lipstick', '{}', '{}', '{}', '{}', array['UK']);
    assert false, 'unknown market accepted';
  exception when check_violation then null;
  end;
  begin
    insert into public.catalogue_products (id, brand, product_name, category, product_type, formula, wear, deep_skin, range_info)
    values ('Not A Key', 'A', 'B', 'lips', 'lipstick', '{}', '{}', '{}', '{}');
    assert false, 'free-form product key accepted';
  exception when check_violation then null;
  end;
  delete from public.catalogue_products where id = 'sample-beauty/velvet-cream-lipstick';
  assert (select count(*) from public.catalogue_shades) = 0, 'shades outlived their product';
end $$;
reset role;

select 'catalogue_test: all checks passed' as result;
rollback;

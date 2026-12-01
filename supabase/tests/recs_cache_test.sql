-- Checks the recs cache migration: privileges, row-level security, constraints and the model-call limits.
-- Run against a database with the migrations applied (local Supabase, or any Postgres with the auth.users
-- table and the anon/authenticated/service_role roles):
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/recs_cache_test.sql
-- Everything happens in one transaction that is rolled back.

begin;

insert into auth.users (id) values
  ('00000000-0000-4000-8000-0000000000a1'),
  ('00000000-0000-4000-8000-0000000000a2');

do $$
begin
  assert (select relrowsecurity from pg_class where oid = 'public.rec_cache'::regclass), 'RLS off on rec_cache';
  assert (select relrowsecurity from pg_class where oid = 'public.rec_rate_limits'::regclass), 'RLS off on rec_rate_limits';
  assert (select relrowsecurity from pg_class where oid = 'public.rec_daily_model_calls'::regclass),
    'RLS off on rec_daily_model_calls';
end $$;

-- App users can't read the cache, write a counter, or call the limit function.
set local role authenticated;
do $$
begin
  begin
    perform 1 from public.rec_cache;
    assert false, 'authenticated could read rec_cache';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.rec_rate_limits values ('00000000-0000-4000-8000-0000000000a1', now(), 1);
    assert false, 'authenticated could write rec_rate_limits';
  exception when insufficient_privilege then null;
  end;
  begin
    delete from public.rec_daily_model_calls;
    assert false, 'authenticated could reset rec_daily_model_calls';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.rec_take_model_call('00000000-0000-4000-8000-0000000000a1', 86400, 10, 100);
    assert false, 'authenticated could call rec_take_model_call';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

set local role anon;
do $$
begin
  begin
    perform 1 from public.rec_cache;
    assert false, 'anon could read rec_cache';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

set local role service_role;
do $$
declare
  i integer;
  a constant uuid := '00000000-0000-4000-8000-0000000000a1';
  b constant uuid := '00000000-0000-4000-8000-0000000000a2';
  today constant date := (now() at time zone 'utc')::date;
begin
  -- Cache round trip and constraints.
  insert into public.rec_cache (cache_key, category, market, prompt_version, bucket, response, expires_at)
  values ('recs:' || repeat('a', 64), 'lips', 'CA', 'v', '{}'::jsonb, '{}'::jsonb, now() + interval '7 days');
  assert (select count(*) from public.rec_cache where expires_at > now()) = 1, 'cache row not readable';
  begin
    insert into public.rec_cache (cache_key, category, market, prompt_version, bucket, response, expires_at)
    values ('user-123', 'lips', 'CA', 'v', '{}', '{}', now() + interval '1 day');
    assert false, 'free-form cache key accepted';
  exception when check_violation then null;
  end;
  begin
    insert into public.rec_cache (cache_key, category, market, prompt_version, bucket, response, expires_at)
    values ('recs:' || repeat('b', 64), 'lips', 'UK', 'v', '{}', '{}', now() + interval '1 day');
    assert false, 'unknown market accepted';
  exception when check_violation then null;
  end;

  -- Per user: ten calls allowed, the eleventh refused, and refusals don't touch the global count.
  for i in 1..10 loop
    assert public.rec_take_model_call(a, 86400, 10, 12) = 'ok', format('call %s refused', i);
  end loop;
  assert public.rec_take_model_call(a, 86400, 10, 12) = 'user', 'call 11 allowed';
  assert public.rec_take_model_call(a, 86400, 10, 12) = 'user', 'call 12 allowed';
  assert (select calls from public.rec_daily_model_calls where day = today) = 10, 'refused calls counted globally';

  -- Globally: twelve a day in this test. B gets two, then the global limit stops B without charging B.
  assert public.rec_take_model_call(b, 86400, 10, 12) = 'ok', 'B call 1 refused';
  assert public.rec_take_model_call(b, 86400, 10, 12) = 'ok', 'B call 2 refused';
  assert public.rec_take_model_call(b, 86400, 10, 12) = 'global', 'global limit not applied';
  assert (select calls from public.rec_rate_limits where user_id = b) = 2, 'B charged for a refused call';

  -- An old window is cleared when a new one starts.
  insert into public.rec_rate_limits values (b, now() - interval '3 days', 5);
  perform public.rec_take_model_call(b, 86400, 10, 12);
  assert (select count(*) from public.rec_rate_limits where user_id = b) = 1, 'old window not cleared';

  begin
    perform public.rec_take_model_call(a, 0, 10, 12);
    assert false, 'zero window accepted';
  exception when raise_exception then null;
  end;
  begin
    perform public.rec_take_model_call(a, 86400, 10, 0);
    assert false, 'zero daily limit accepted';
  exception when raise_exception then null;
  end;
end $$;
reset role;

-- Deleting the account deletes its counters.
delete from auth.users where id = '00000000-0000-4000-8000-0000000000a1';
do $$
begin
  assert (select count(*) from public.rec_rate_limits where user_id = '00000000-0000-4000-8000-0000000000a1') = 0,
    'rate-limit rows survived account deletion';
end $$;

select 'recs_cache_test: all checks passed' as result;
rollback;

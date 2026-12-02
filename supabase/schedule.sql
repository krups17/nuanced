-- Turns on the catalogue refresh schedule. Run once, in the dashboard's SQL editor, after the migration is
-- pushed and refresh-catalogue is deployed. Not a migration: it reads the project URL and the refresh secret
-- from Vault, and those never go in the repo.
--
-- First, in the SQL editor, store the two values in Vault (type them there; don't save them in a file):
--   select vault.create_secret('https://<project-ref>.supabase.co', 'catalogue_project_url');
--   select vault.create_secret('<same value as the CATALOGUE_REFRESH_SECRET function secret>', 'catalogue_refresh_secret');
--
-- Every 3 hours, at 7 minutes past: 8 runs a day of up to 3 cells is 24 cells a day, so all 150 cells are
-- refreshed in about 6 days and each one roughly weekly. To pause: select cron.unschedule('refresh-catalogue');

create extension if not exists pg_cron;
create extension if not exists pg_net;

select cron.schedule(
  'refresh-catalogue',
  '7 */3 * * *',
  $job$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'catalogue_project_url')
      || '/functions/v1/refresh-catalogue',
    headers := jsonb_build_object(
      'content-type', 'application/json',
      'x-refresh-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'catalogue_refresh_secret')
    ),
    body := '{}'::jsonb,
    -- A run takes up to about 140 s; pg_net's default timeout is a few seconds.
    timeout_milliseconds := 150000
  );
  $job$
);

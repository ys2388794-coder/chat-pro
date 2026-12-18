-- ═══════════════════════════════════════════════════════════════════════════
-- Chat Pro: expired notes and stories are cleaned up on a schedule.
--
-- Notes and stories carry expires_at, and nothing was removing them, so an
-- expired note stayed readable to anyone whose visibility rule still matched.
-- pg_cron deletes them every 30 minutes. Scheduling by job name is an upsert in
-- pg_cron, so a re-run updates the existing job instead of adding a second one.
--
-- The job removes rows only. A note's music file or a story's image stays in
-- the bucket; cleaning those needs a function or an app-side step.
--
-- WHAT IT DESTROYS: expired notes and stories only, once the job runs.
-- SAFE TO RUN TWICE: create extension if not exists, schedule by name.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    execute 'create extension if not exists pg_cron';
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
      perform cron.schedule(
        'purge-expired-notes-stories',
        '*/30 * * * *',
        'delete from public.notes where expires_at < now(); delete from public.stories where expires_at < now();'
      );
    end if;
  end if;
end $$;

commit;

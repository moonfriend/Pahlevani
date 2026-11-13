-- ═══════════════════════════════════════════════════════════════════════════
-- READ BEFORE RUNNING
--
-- Not applied automatically — paste into the Supabase SQL Editor (staging
-- first, then production). Needs 0035 (path tables) and 0045
-- (is_activated). Verified with scripts/db/test_path_item_progress.sh on a
-- throwaway Postgres.
--
-- Purely additive: one new table. Older app versions never touch it.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── Path progress, per user and checklist item ────────────────────────────
-- How often a user has done one path_node_item: a session item is done once
-- done_count reaches its repeat_count; a video or quote item once it is 1.
-- Replaces the device-only progress of 0035, so progress survives a
-- reinstall and follows the user to the web app.
--
-- Status (done / in progress / current stop) is derived in the app from
-- these counts, never stored, so an admin adding an item to a stop simply
-- makes that stop unfinished again.
create table if not exists public.path_item_progress (
  user_id            uuid not null default auth.uid()
                       references auth.users(id) on delete cascade,
  path_node_item_id  bigint not null
                       references public.path_node_item(id) on delete cascade,
  done_count         integer not null default 0
                       check (done_count between 0 and 1000),
  updated_at         timestamptz not null default now(),
  primary key (user_id, path_node_item_id)
);

-- Set by the database on every write, so a device's clock never matters.
create or replace function public.path_item_progress_touch()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists path_item_progress_touch on public.path_item_progress;
create trigger path_item_progress_touch
  before insert or update on public.path_item_progress
  for each row execute function public.path_item_progress_touch();

alter table public.path_item_progress enable row level security;

-- Own rows only. Writing also needs an activated account (or a trainer),
-- like reading the path content itself (0045).
drop policy if exists "path_item_progress_select_own" on public.path_item_progress;
create policy "path_item_progress_select_own" on public.path_item_progress
  for select to authenticated
  using (user_id = auth.uid());

drop policy if exists "path_item_progress_insert_own" on public.path_item_progress;
create policy "path_item_progress_insert_own" on public.path_item_progress
  for insert to authenticated
  with check (user_id = auth.uid() and (select public.is_activated()));

drop policy if exists "path_item_progress_update_own" on public.path_item_progress;
create policy "path_item_progress_update_own" on public.path_item_progress
  for update to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid() and (select public.is_activated()));
-- No delete policy: un-ticking an item writes done_count = 0.

-- Supabase grants everything on new public tables to anon/authenticated by
-- default; narrow that to what the app's upsert needs, for signed-in users
-- only. user_id can be inserted but never changed. path_node_item_id needs
-- an update grant only because PostgREST's upsert rewrites every column it
-- sent (`do update set path_node_item_id = excluded.path_node_item_id`); RLS
-- still keeps every row the caller's own.
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on public.path_item_progress from anon;
  end if;
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    revoke all on public.path_item_progress from authenticated;
    grant select on public.path_item_progress to authenticated;
    grant insert (user_id, path_node_item_id, done_count)
      on public.path_item_progress to authenticated;
    grant update (path_node_item_id, done_count) on public.path_item_progress to authenticated;
  end if;
end $$;

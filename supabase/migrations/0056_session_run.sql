-- ═══════════════════════════════════════════════════════════════════════════
-- READ BEFORE RUNNING
--
-- Needs 0055. Not applied automatically — paste into the Supabase SQL Editor
-- (staging first, then production). Verified with
-- scripts/db/test_progression.sh.
--
-- PRODUCTION: review the privacy text first. This stores each person's
-- confirmed reps on the server.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── Finished workouts with confirmed reps ─────────────────────────────────
-- A person can't finish two workouts at the same moment, so (user, finish
-- time) recognises a workout that an offline phone sends twice.
create table if not exists public.session_run (
  id            bigint generated always as identity primary key,
  user_id       uuid not null default auth.uid() references auth.users(id) on delete cascade,
  session_id    int references public.training_session(id) on delete set null,
  session_title text not null,
  completed_at  timestamptz not null,
  created_at    timestamptz not null default now(),
  unique (user_id, completed_at)
);

-- Which level of a ladder the workout was at. Levels people trained at can't
-- be deleted: their next session is worked out from these rows.
create table if not exists public.session_run_progression (
  run_id            bigint not null references public.session_run(id) on delete cascade,
  progression_id    bigint not null references public.progression(id),
  level_id          bigint not null references public.progression_level(id),
  went_back_a_level boolean not null default false,
  primary key (run_id, progression_id)
);

create table if not exists public.session_run_set (
  run_id         bigint not null references public.session_run(id) on delete cascade,
  position       int    not null,
  exercise_id    bigint not null references public.exercise(id),
  progression_id bigint references public.progression(id),
  target_reps    int    not null check (target_reps >= 0),
  actual_reps    int    not null check (actual_reps between 0 and 10000),
  primary key (run_id, position)
);

-- ── Access: own rows, add and read only ───────────────────────────────────
alter table public.session_run             enable row level security;
alter table public.session_run_progression enable row level security;
alter table public.session_run_set         enable row level security;

drop policy if exists "session_run_select_own" on public.session_run;
create policy "session_run_select_own" on public.session_run
  for select to authenticated using (user_id = (select auth.uid()));
drop policy if exists "session_run_insert_own" on public.session_run;
create policy "session_run_insert_own" on public.session_run
  for insert to authenticated with check (user_id = (select auth.uid()));

do $$
declare
  t text;
begin
  foreach t in array array['session_run_progression', 'session_run_set'] loop
    execute format('drop policy if exists %I on public.%I', t || '_select_own', t);
    execute format('drop policy if exists %I on public.%I', t || '_insert_own', t);
    execute format(
      'create policy %I on public.%I for select to authenticated using (exists (
         select 1 from public.session_run r where r.id = run_id and r.user_id = (select auth.uid())))',
      t || '_select_own', t);
    execute format(
      'create policy %I on public.%I for insert to authenticated with check (exists (
         select 1 from public.session_run r where r.id = run_id and r.user_id = (select auth.uid())))',
      t || '_insert_own', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select, insert on public.%I to authenticated', t);
  end loop;
end $$;
revoke all on public.session_run from anon, authenticated;
grant select, insert on public.session_run to authenticated;

-- ── Save a workout: all of it or nothing, once ────────────────────────────
-- Runs with the caller's own rights, so the policies above still decide.
create or replace function public.save_session_run(run jsonb)
returns bigint
language plpgsql
security invoker
set search_path = public
as $$
declare
  finished timestamptz := (run->>'completed_at')::timestamptz;
  new_id bigint;
begin
  insert into public.session_run (user_id, session_id, session_title, completed_at)
  values (
    auth.uid(),
    -- Deleted (or no longer visible) since the workout: the title remains.
    (select s.id from public.training_session s where s.id = (run->>'session_id')::bigint),
    run->>'session_title',
    finished)
  on conflict (user_id, completed_at) do nothing
  returning id into new_id;

  if new_id is null then
    select id into new_id from public.session_run
      where user_id = auth.uid() and completed_at = finished;
    return new_id;
  end if;

  insert into public.session_run_progression (run_id, progression_id, level_id, went_back_a_level)
  select new_id, (p->>'progression_id')::bigint, (p->>'level_id')::bigint,
         coalesce((p->>'went_back_a_level')::boolean, false)
  from jsonb_array_elements(coalesce(run->'progressions', '[]'::jsonb)) p;

  insert into public.session_run_set
    (run_id, position, exercise_id, progression_id, target_reps, actual_reps)
  select new_id, (s->>'position')::int, (s->>'exercise_id')::bigint,
         (s->>'progression_id')::bigint, (s->>'target_reps')::int, (s->>'actual_reps')::int
  from jsonb_array_elements(coalesce(run->'sets', '[]'::jsonb)) s;

  return new_id;
end;
$$;

revoke all on function public.save_session_run(jsonb) from public, anon;
grant execute on function public.save_session_run(jsonb) to authenticated;

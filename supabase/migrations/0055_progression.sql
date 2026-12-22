-- ═══════════════════════════════════════════════════════════════════════════
-- READ BEFORE RUNNING
--
-- Not applied automatically — paste into the Supabase SQL Editor (staging
-- first, then production). Verified with scripts/db/test_progression.sh.
--
-- Purely additive. Older app versions ignore the new columns and play the
-- item's own exercise_id and reps_to_do.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── Progression ladders ───────────────────────────────────────────────────
-- A ladder leads to a goal through levels, one exercise each. A level's
-- standards are the milestones; the app works out the sessions in between
-- (lib/domain/usecases/progression/), so no steps are stored.

-- Shape check: [[30,30],[50,50]] — whole positive reps, totals that rise.
create or replace function public.valid_standards(standards jsonb)
returns boolean
language plpgsql
immutable
set search_path = public
as $$
declare
  standard jsonb;
  reps jsonb;
  total numeric;
  previous_total numeric := 0;
begin
  if jsonb_typeof(standards) is distinct from 'array'
     or jsonb_array_length(standards) = 0 then
    return false;
  end if;
  for standard in select value from jsonb_array_elements(standards) loop
    if jsonb_typeof(standard) <> 'array' or jsonb_array_length(standard) = 0 then
      return false;
    end if;
    total := 0;
    for reps in select value from jsonb_array_elements(standard) loop
      if jsonb_typeof(reps) <> 'number' then return false; end if;
      if reps::numeric < 1 or reps::numeric <> trunc(reps::numeric) then
        return false;
      end if;
      total := total + reps::numeric;
    end loop;
    if total <= previous_total then return false; end if;
    previous_total := total;
  end loop;
  return true;
end;
$$;

create table if not exists public.progression (
  id               bigint generated always as identity primary key,
  name             text not null check (length(trim(name)) > 0),
  goal             text not null check (length(trim(goal)) > 0),  -- "On your way to: <goal>"
  owner_trainer_id uuid references auth.users(id) on delete set null,
  updated_at       timestamptz not null default now()
);

create table if not exists public.progression_level (
  id                        bigint generated always as identity primary key,
  progression_id            bigint not null references public.progression(id) on delete cascade,
  position                  int    not null check (position >= 1),
  exercise_id               bigint not null references public.exercise(id),
  standards                 jsonb  not null check (public.valid_standards(standards)),
  growth_percent            int    not null default 12 check (growth_percent between 1 and 100),
  regress_below_percent     int    not null default 80 check (regress_below_percent between 0 and 100),
  regress_below_set_percent int    not null default 70 check (regress_below_set_percent between 0 and 100),
  updated_at                timestamptz not null default now(),
  -- Deferred: admin swaps two levels in one statement.
  unique (progression_id, position) deferrable initially deferred
);

-- ── Session items: what an item is, and which ladder it belongs to ────────
-- On a ladder's item, exercise_id and reps_to_do are only the fallback for
-- app versions that don't know ladders. Its set number is its order among
-- the ladder's items in the session.
alter table public.training_session_item
  add column if not exists kind text not null default 'exercise',
  add column if not exists progression_id bigint references public.progression(id);

alter table public.training_session_item
  drop constraint if exists training_session_item_kind_check;
alter table public.training_session_item
  add constraint training_session_item_kind_check
  check (kind in ('exercise', 'learn') and (kind = 'exercise' or progression_id is null));

create index if not exists training_session_item_progression_idx
  on public.training_session_item (progression_id) where progression_id is not null;

-- ── Access: read like the other content (0045), written by admin only ─────
alter table public.progression       enable row level security;
alter table public.progression_level enable row level security;

drop policy if exists "progression_select_activated" on public.progression;
create policy "progression_select_activated" on public.progression
  for select using ((select public.is_activated()));
drop policy if exists "progression_level_select_activated" on public.progression_level;
create policy "progression_level_select_activated" on public.progression_level
  for select using ((select public.is_activated()));

-- ── Save a ladder from admin: all of it or nothing ────────────────────────
-- Existing levels keep their id (workouts refer to it), new ones get one,
-- missing ones are deleted — refused if someone trained at them. Also
-- refreshes the fallback on the session items that use the ladder.
create or replace function public.save_progression(ladder jsonb)
returns bigint
language plpgsql
security invoker
set search_path = public
as $$
declare
  ladder_id bigint := (ladder->>'id')::bigint;
  levels jsonb := ladder->'levels';
  level jsonb;
  level_position int := 0;
begin
  if jsonb_typeof(levels) is distinct from 'array' or jsonb_array_length(levels) = 0 then
    raise exception 'A ladder needs at least one level';
  end if;

  if ladder_id is null then
    insert into public.progression (name, goal)
    values (ladder->>'name', ladder->>'goal') returning id into ladder_id;
  else
    update public.progression
      set name = ladder->>'name', goal = ladder->>'goal', updated_at = now()
      where id = ladder_id;
    if not found then raise exception 'No ladder with id %', ladder_id; end if;
  end if;

  delete from public.progression_level l
    where l.progression_id = ladder_id
      and l.id not in (select (x->>'id')::bigint from jsonb_array_elements(levels) x
                       where x->>'id' is not null);

  for level in select value from jsonb_array_elements(levels) loop
    level_position := level_position + 1;
    if level->>'id' is null then
      insert into public.progression_level
        (progression_id, position, exercise_id, standards,
         growth_percent, regress_below_percent, regress_below_set_percent)
      values (ladder_id, level_position, (level->>'exercise_id')::bigint, level->'standards',
              (level->>'growth_percent')::int, (level->>'regress_below_percent')::int,
              (level->>'regress_below_set_percent')::int);
    else
      update public.progression_level set
        position = level_position,
        exercise_id = (level->>'exercise_id')::bigint,
        standards = level->'standards',
        growth_percent = (level->>'growth_percent')::int,
        regress_below_percent = (level->>'regress_below_percent')::int,
        regress_below_set_percent = (level->>'regress_below_set_percent')::int,
        updated_at = now()
      where id = (level->>'id')::bigint and progression_id = ladder_id;
      if not found then raise exception 'Level % is not on this ladder', level->>'id'; end if;
    end if;
  end loop;

  update public.training_session_item set
    exercise_id = (levels->0->>'exercise_id')::bigint,
    reps_to_do = (levels->0->'standards'->0->>0)::int
  where progression_id = ladder_id;

  return ladder_id;
end;
$$;

revoke all on function public.save_progression(jsonb) from public;
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on function public.save_progression(jsonb) from anon, authenticated;
  end if;
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on function public.save_progression(jsonb) to service_role;
  end if;
end $$;

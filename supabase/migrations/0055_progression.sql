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

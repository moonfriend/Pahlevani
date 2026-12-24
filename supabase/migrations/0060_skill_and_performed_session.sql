-- ═══════════════════════════════════════════════════════════════════════════
-- READ BEFORE RUNNING
--
-- Not applied automatically — paste into the Supabase SQL Editor (staging
-- first, then production), after 0035-0038 (Path) and 0055-0059. Verified with
-- scripts/db/test_performed_session.sh. Safe to run twice.
--
-- * What was called a ladder ("progression") is a SKILL. Existing ones are
--   renamed and kept.
-- * training_session is the recipe a trainer writes (a CLASS); what one person
--   did is a performed_session, complete by itself.
-- * DELETES the workouts stored so far (session_run, session_run_set,
--   session_run_progression). They exist only on staging, from testing.
--
-- See docs/decisions/class_and_session.md.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

-- ── Ladder → skill ────────────────────────────────────────────────────────
do $$
begin
  if to_regclass('public.progression') is not null then
    alter table public.progression rename to skill;
    alter table public.progression_level rename to skill_level;
    alter table public.skill_level rename column progression_id to skill_id;
    alter table public.training_session_item rename column progression_id to skill_id;
    alter index if exists public.training_session_item_progression_idx
      rename to training_session_item_skill_idx;
    alter policy "progression_select_activated" on public.skill
      rename to "skill_select_activated";
    alter policy "progression_level_select_activated" on public.skill_level
      rename to "skill_level_select_activated";
  end if;
end $$;

drop function if exists public.save_progression(jsonb);

-- As in 0057, with the new names.
create or replace function public.save_skill(details jsonb)
returns bigint
language plpgsql
security invoker
set search_path = public
as $$
declare
  target bigint := (details->>'id')::bigint;
  levels jsonb := details->'levels';
  level jsonb;
  level_position int := 0;
begin
  if jsonb_typeof(levels) is distinct from 'array' or jsonb_array_length(levels) = 0 then
    raise exception 'A skill needs at least one level';
  end if;

  if target is null then
    insert into public.skill (name, goal)
    values (details->>'name', details->>'goal') returning id into target;
  else
    update public.skill
      set name = details->>'name', goal = details->>'goal', updated_at = now()
      where id = target;
    if not found then raise exception 'No skill with id %', target; end if;
  end if;

  delete from public.skill_level l
    where l.skill_id = target
      and l.id not in (select (x->>'id')::bigint from jsonb_array_elements(levels) x
                       where x->>'id' is not null);

  for level in select value from jsonb_array_elements(levels) loop
    level_position := level_position + 1;
    if level->>'id' is null then
      insert into public.skill_level
        (skill_id, position, movement_id, standards,
         growth_percent, regress_below_percent, regress_below_set_percent)
      values (target, level_position, (level->>'movement_id')::bigint, level->'standards',
              (level->>'growth_percent')::int, (level->>'regress_below_percent')::int,
              (level->>'regress_below_set_percent')::int);
    else
      update public.skill_level set
        position = level_position,
        movement_id = (level->>'movement_id')::bigint,
        standards = level->'standards',
        growth_percent = (level->>'growth_percent')::int,
        regress_below_percent = (level->>'regress_below_percent')::int,
        regress_below_set_percent = (level->>'regress_below_set_percent')::int,
        updated_at = now()
      where id = (level->>'id')::bigint and skill_id = target;
      if not found then raise exception 'Level % is not part of this skill', level->>'id'; end if;
    end if;
  end loop;

  update public.training_session_item set
    movement_id = (levels->0->>'movement_id')::bigint,
    reps_to_do = (levels->0->'standards'->0->>0)::int
  where skill_id = target;

  return target;
end;
$$;

create or replace function public.save_session_items(session bigint, items jsonb)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  item jsonb;
  place int := 0;
begin
  if jsonb_typeof(items) is distinct from 'array' or jsonb_array_length(items) = 0 then
    raise exception 'A session needs at least one item';
  end if;
  delete from public.training_session_item i
    where i.training_session_id = session
      and i.id not in (select (x->>'id')::bigint from jsonb_array_elements(items) x
                       where x->>'id' is not null);
  for item in select value from jsonb_array_elements(items) loop
    if item->>'id' is null then
      insert into public.training_session_item
        (training_session_id, position, movement_id, reps_to_do, is_tracked, kind, skill_id)
      values (session, place, (item->>'movement_id')::bigint, (item->>'reps_to_do')::int,
              (item->>'is_tracked')::boolean, item->>'kind', (item->>'skill_id')::bigint);
    else
      update public.training_session_item set
        position = place,
        movement_id = (item->>'movement_id')::bigint,
        reps_to_do = (item->>'reps_to_do')::int,
        is_tracked = (item->>'is_tracked')::boolean,
        kind = item->>'kind',
        skill_id = (item->>'skill_id')::bigint,
        updated_at = now()
      where id = (item->>'id')::bigint and training_session_id = session;
      if not found then raise exception 'Item % is not in this session', item->>'id'; end if;
    end if;
    place := place + 1;
  end loop;
end;
$$;

-- ── What a person did ─────────────────────────────────────────────────────
drop function if exists public.save_session_run(jsonb);
drop table if exists public.session_run_set, public.session_run_progression, public.session_run;

comment on table public.training_session is
  'Means CLASS: the recipe a trainer writes. What a person did is performed_session. To be renamed once older app versions are locked out.';

create table if not exists public.performed_session (
  id                  bigint generated always as identity primary key,
  user_id             uuid not null default auth.uid() references auth.users(id) on delete cascade,
  training_session_id int references public.training_session(id) on delete set null,
  -- The stop on the Path it was started from; empty from Home or the Library.
  path_node_id        bigint references public.path_node(id) on delete set null,
  started_at          timestamptz not null,
  -- Empty: left in the middle, and saved because the person wanted to.
  completed_at        timestamptz,
  -- Nobody starts two sessions at one moment, so a repeated send is recognised.
  unique (user_id, started_at)
);
create index if not exists performed_session_node_idx on public.performed_session (path_node_id);

create table if not exists public.performed_session_item (
  performed_session_id bigint not null references public.performed_session(id) on delete cascade,
  position             int    not null,
  movement_id          bigint not null references public.movement(id),
  -- The level tells the skill; empty for an item that is not part of one.
  skill_level_id       bigint references public.skill_level(id),
  -- In the class item's own unit: reps where is_tracked, else repeats of the
  -- recording (about minutes). A learning video is 1.
  asked                int    not null check (asked >= 0),
  done                 int    not null check (done between 0 and 10000),
  primary key (performed_session_id, position)
);

alter table public.performed_session      enable row level security;
alter table public.performed_session_item enable row level security;

drop policy if exists "performed_session_select_own" on public.performed_session;
create policy "performed_session_select_own" on public.performed_session
  for select to authenticated using (user_id = (select auth.uid()));
drop policy if exists "performed_session_insert_own" on public.performed_session;
create policy "performed_session_insert_own" on public.performed_session
  for insert to authenticated with check (user_id = (select auth.uid()));

drop policy if exists "performed_session_item_select_own" on public.performed_session_item;
create policy "performed_session_item_select_own" on public.performed_session_item
  for select to authenticated using (exists (
    select 1 from public.performed_session s
    where s.id = performed_session_id and s.user_id = (select auth.uid())));
drop policy if exists "performed_session_item_insert_own" on public.performed_session_item;
create policy "performed_session_item_insert_own" on public.performed_session_item
  for insert to authenticated with check (exists (
    select 1 from public.performed_session s
    where s.id = performed_session_id and s.user_id = (select auth.uid())));

-- Stores a session with its items, all or nothing. Sending it again returns
-- the stored one.
create or replace function public.save_performed_session(session jsonb)
returns bigint
language plpgsql
security invoker
set search_path = public
as $$
declare
  started timestamptz := (session->>'started_at')::timestamptz;
  new_id bigint;
begin
  insert into public.performed_session
    (user_id, training_session_id, path_node_id, started_at, completed_at)
  values (
    auth.uid(),
    -- Deleted (or no longer visible) since the workout: stays empty.
    (select t.id from public.training_session t where t.id = (session->>'training_session_id')::bigint),
    (select n.id from public.path_node n where n.id = (session->>'path_node_id')::bigint),
    started,
    (session->>'completed_at')::timestamptz)
  on conflict (user_id, started_at) do nothing
  returning id into new_id;

  if new_id is null then
    select s.id into new_id from public.performed_session s
      where s.user_id = auth.uid() and s.started_at = started;
    return new_id;
  end if;

  insert into public.performed_session_item
    (performed_session_id, position, movement_id, skill_level_id, asked, done)
  select new_id, (i->>'position')::int, (i->>'movement_id')::bigint,
         (i->>'skill_level_id')::bigint, (i->>'asked')::int, (i->>'done')::int
  from jsonb_array_elements(session->'items') i;
  return new_id;
end;
$$;

-- ── Grants: the app reads and adds, admin's functions are admin's ─────────
revoke all on function public.save_skill(jsonb) from public;
revoke all on function public.save_performed_session(jsonb) from public;
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on public.performed_session, public.performed_session_item from anon, authenticated;
    grant select, insert on public.performed_session, public.performed_session_item to authenticated;
    revoke all on function public.save_skill(jsonb) from anon, authenticated;
    revoke all on function public.save_performed_session(jsonb) from anon;
    grant execute on function public.save_performed_session(jsonb) to authenticated;
  end if;
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on function public.save_skill(jsonb) to service_role;
  end if;
end $$;

commit;

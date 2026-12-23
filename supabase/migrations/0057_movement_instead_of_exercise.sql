-- ═══════════════════════════════════════════════════════════════════════════
-- READ BEFORE RUNNING
--
-- Not applied automatically — paste into the Supabase SQL Editor (staging
-- first, then production), after 0055 and 0056. Verified with
-- scripts/db/test_movement_instead_of_exercise.sh. Safe to run twice.
--
-- `exercise` was once "a recording of a movement". Its audio moved out
-- (0022/0034) and only a link to the movement was left. From here on session
-- items, ladders and workouts point at the movement itself.
--
-- App versions already out keep working: they still read the `exercise`
-- table and training_session_item.exercise_id, which the triggers below keep
-- filled. Once those versions are gone, both can be dropped.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

-- ── Every movement has its exercise, under the same number ────────────────
-- New movements start above every number either table has used, so the two
-- never disagree (exercise 75, for one, belongs to movement 41).
do $$
declare
  t text;
  seq text;
  highest bigint;
begin
  select greatest((select coalesce(max(id), 0) from public.movement),
                  (select coalesce(max(id), 0) from public.exercise)) into highest;
  foreach t in array array['movement', 'exercise'] loop
    seq := pg_get_serial_sequence('public.' || t, 'id');
    if seq is null then
      raise exception 'public.%.id has no number generator of its own', t;
    end if;
    execute format('select setval(%L, greatest(%s, (select last_value from %s)))', seq, highest + 1, seq);
  end loop;
  if exists (select 1 from public.exercise where movement_id is null) then
    raise exception 'An exercise has no movement: link it first';
  end if;
end $$;

create or replace function public.movement_add_exercise() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.exercise (id, movement_id) values (new.id, new.id)
  on conflict (id) do nothing;
  if not exists (select 1 from public.exercise where id = new.id and movement_id = new.id) then
    raise exception 'Number % already belongs to an exercise of another movement', new.id;
  end if;
  return new;
end $$;
revoke all on function public.movement_add_exercise() from public;
drop trigger if exists movement_add_exercise on public.movement;
create trigger movement_add_exercise after insert on public.movement
  for each row execute function public.movement_add_exercise();

insert into public.exercise (id, movement_id)
  select m.id, m.id from public.movement m
  where not exists (select 1 from public.exercise e where e.id = m.id);

-- Deleting a movement takes its exercise along (still refused while a
-- session, ladder or workout uses it).
do $$
declare c record;
begin
  for c in select conname from pg_constraint
    where conrelid = 'public.exercise'::regclass and contype = 'f'
      and confrelid = 'public.movement'::regclass loop
    execute format('alter table public.exercise drop constraint %I', c.conname);
  end loop;
end $$;
alter table public.exercise add constraint exercise_movement_id_fkey
  foreign key (movement_id) references public.movement(id) on delete cascade;

-- ── Session items: the movement, and an id of their own ───────────────────
alter table public.training_session_item
  add column if not exists movement_id bigint references public.movement(id);
update public.training_session_item i set movement_id = e.movement_id
  from public.exercise e where e.id = i.exercise_id and i.movement_id is null;
alter table public.training_session_item alter column movement_id set not null;
create index if not exists training_session_item_movement_idx
  on public.training_session_item (movement_id);

do $$
declare pk text;
begin
  if not exists (select 1 from information_schema.columns where table_schema = 'public'
                 and table_name = 'training_session_item' and column_name = 'id') then
    select conname into pk from pg_constraint
      where conrelid = 'public.training_session_item'::regclass and contype = 'p';
    if pk is not null then
      execute format('alter table public.training_session_item drop constraint %I', pk);
    end if;
    alter table public.training_session_item
      add column id bigint generated always as identity primary key,
      -- Deferred: reordering swaps positions within one save.
      add constraint training_session_item_place unique (training_session_id, position)
        deferrable initially deferred;
  end if;
end $$;

-- Whoever writes only one of the two (older admin and apps know just
-- exercise_id) gets the other filled in.
create or replace function public.training_session_item_match_movement() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.movement_id is null
     or (tg_op = 'UPDATE' and new.exercise_id is distinct from old.exercise_id
         and new.movement_id is not distinct from old.movement_id) then
    select e.movement_id into new.movement_id from public.exercise e where e.id = new.exercise_id;
  elsif new.exercise_id is null
     or (tg_op = 'UPDATE' and new.movement_id is distinct from old.movement_id) then
    new.exercise_id := new.movement_id;
  end if;
  return new;
end $$;
drop trigger if exists training_session_item_match_movement on public.training_session_item;
create trigger training_session_item_match_movement
  before insert or update on public.training_session_item
  for each row execute function public.training_session_item_match_movement();

-- ── Ladders and workouts: no released app knows them, so no old column ────
do $$
declare t text;
begin
  foreach t in array array['progression_level', 'session_run_set'] loop
    execute format('alter table public.%I add column if not exists movement_id bigint references public.movement(id)', t);
    if exists (select 1 from information_schema.columns where table_schema = 'public'
               and table_name = t and column_name = 'exercise_id') then
      execute format('update public.%I x set movement_id = e.movement_id from public.exercise e where e.id = x.exercise_id', t);
      execute format('alter table public.%I drop column exercise_id', t);
    end if;
    execute format('alter table public.%I alter column movement_id set not null', t);
  end loop;
end $$;

-- ── Save a session's items: all of them or nothing ────────────────────────
-- Items keep their id when they move or change; the ones left out go.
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
        (training_session_id, position, movement_id, reps_to_do, is_tracked, kind, progression_id)
      values (session, place, (item->>'movement_id')::bigint, (item->>'reps_to_do')::int,
              (item->>'is_tracked')::boolean, item->>'kind', (item->>'progression_id')::bigint);
    else
      update public.training_session_item set
        position = place,
        movement_id = (item->>'movement_id')::bigint,
        reps_to_do = (item->>'reps_to_do')::int,
        is_tracked = (item->>'is_tracked')::boolean,
        kind = item->>'kind',
        progression_id = (item->>'progression_id')::bigint,
        updated_at = now()
      where id = (item->>'id')::bigint and training_session_id = session;
      if not found then raise exception 'Item % is not in this session', item->>'id'; end if;
    end if;
    place := place + 1;
  end loop;
end;
$$;
revoke all on function public.save_session_items(bigint, jsonb) from public;
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on function public.save_session_items(bigint, jsonb) from anon, authenticated;
  end if;
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on function public.save_session_items(bigint, jsonb) to service_role;
  end if;
end $$;

-- ── 0055's and 0056's functions, now with movement_id ─────────────────────
-- (create or replace keeps who may call them.)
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
        (progression_id, position, movement_id, standards,
         growth_percent, regress_below_percent, regress_below_set_percent)
      values (ladder_id, level_position, (level->>'movement_id')::bigint, level->'standards',
              (level->>'growth_percent')::int, (level->>'regress_below_percent')::int,
              (level->>'regress_below_set_percent')::int);
    else
      update public.progression_level set
        position = level_position,
        movement_id = (level->>'movement_id')::bigint,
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
    movement_id = (levels->0->>'movement_id')::bigint,
    reps_to_do = (levels->0->'standards'->0->>0)::int
  where progression_id = ladder_id;

  return ladder_id;
end;
$$;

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
    (run_id, position, movement_id, progression_id, target_reps, actual_reps)
  select new_id, (s->>'position')::int, (s->>'movement_id')::bigint,
         (s->>'progression_id')::bigint, (s->>'target_reps')::int, (s->>'actual_reps')::int
  from jsonb_array_elements(coalesce(run->'sets', '[]'::jsonb)) s;

  return new_id;
end;
$$;

commit;

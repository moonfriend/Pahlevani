-- ═══════════════════════════════════════════════════════════════════════════
-- READ BEFORE RUNNING
--
-- Not applied automatically — paste into the Supabase SQL Editor (staging
-- first, then production), after 0057. Verified with
-- scripts/db/test_movement_family_and_equipment.sh. Purely additive, safe to
-- run twice.
--
-- * A family orders the easier and harder versions of one move. Each version
--   is a normal movement with its own recording and learning video; a
--   movement is in at most one family.
-- * Equipment belongs to the movement. What a session needs follows from its
--   moves; training_session.needs_meel stays only for app versions already
--   out and is no longer edited.
--
-- AFTERWARDS look at the guesses it made (moves named after the meel):
--   select m.id, m.name from public.movement m
--     join public.movement_equipment me on me.movement_id = m.id order by m.name;
-- and at sessions whose old mark disagrees with their moves:
--   select s.id, s.title, s.needs_meel from public.training_session s
--   where s.needs_meel <> exists (
--     select 1 from public.training_session_item i
--     join public.movement_equipment me on me.movement_id = i.movement_id
--     where i.training_session_id = s.id and i.kind = 'exercise');
-- ═══════════════════════════════════════════════════════════════════════════

begin;

-- ── Families ──────────────────────────────────────────────────────────────
create table if not exists public.movement_family (
  id               bigint generated always as identity primary key,
  name             text not null check (length(trim(name)) > 0),
  main_movement_id bigint not null,
  updated_at       timestamptz not null default now()
);
create unique index if not exists movement_family_name on public.movement_family (lower(trim(name)));

create table if not exists public.movement_family_member (
  movement_id bigint primary key references public.movement(id) on delete cascade,
  family_id   bigint not null references public.movement_family(id) on delete cascade,
  position    int    not null check (position >= 1),  -- 1 = easiest
  -- Deferred: placing one version moves the others within the same save.
  unique (family_id, position) deferrable initially deferred,
  unique (family_id, movement_id)
);

-- The main move is one of the family, so it can't leave or be deleted while
-- others remain. Deferred: a new family is stored before its first member.
alter table public.movement_family drop constraint if exists movement_family_main_is_member;
alter table public.movement_family add constraint movement_family_main_is_member
  foreign key (id, main_movement_id)
  references public.movement_family_member (family_id, movement_id)
  deferrable initially deferred;

-- A family without moves means nothing: it goes with its last one.
create or replace function public.movement_family_drop_empty() returns trigger
language plpgsql set search_path = public as $$
begin
  delete from public.movement_family f where f.id = old.family_id
    and not exists (select 1 from public.movement_family_member m where m.family_id = f.id);
  return null;
end $$;
drop trigger if exists movement_family_drop_empty on public.movement_family_member;
create trigger movement_family_drop_empty after delete or update of family_id
  on public.movement_family_member
  for each row execute function public.movement_family_drop_empty();

-- ── Equipment ─────────────────────────────────────────────────────────────
create table if not exists public.equipment (
  id   bigint generated always as identity primary key,
  name text not null check (length(trim(name)) > 0)
);
create unique index if not exists equipment_name on public.equipment (lower(trim(name)));

create table if not exists public.movement_equipment (
  movement_id  bigint not null references public.movement(id) on delete cascade,
  equipment_id bigint not null references public.equipment(id),
  primary key (movement_id, equipment_id)
);
create index if not exists movement_equipment_equipment_idx on public.movement_equipment (equipment_id);

-- First run only: moves named after the meel need one.
do $$
declare meel bigint;
begin
  if not exists (select 1 from public.equipment) then
    insert into public.equipment (name) values ('Meel') returning id into meel;
    insert into public.movement_equipment (movement_id, equipment_id)
      select id, meel from public.movement
      where name ~* '\m(meel|mile|mil)\M' or title_fa like '%میل%';
  end if;
end $$;

-- ── Access: read like the other content (0045), written by admin only ─────
do $$
declare t text;
begin
  foreach t in array array['movement_family', 'movement_family_member', 'equipment', 'movement_equipment'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I on public.%I', t || '_select_activated', t);
    execute format('create policy %I on public.%I for select using ((select public.is_activated()))',
      t || '_select_activated', t);
  end loop;
end $$;

-- ── Save a movement's details from admin: all of it or nothing ────────────
-- {id|null, name, title_fa,
--  family: null | {id, name, place, is_main},   id null: that name, new or not
--  equipment: ["Meel", ...]}                    names, new or not
-- place: 1 = easiest. is_main only ever makes this the main move; to change
-- it, make another one the main move.
create or replace function public.save_movement(details jsonb)
returns bigint
language plpgsql
security invoker
set search_path = public
as $$
declare
  saved_id bigint := (details->>'id')::bigint;
  family jsonb := nullif(details->'family', 'null'::jsonb);
  target bigint := (family->>'id')::bigint;
  current_family record;
  others bigint[];
  place int;
begin
  if coalesce(trim(details->>'name'), '') = '' then raise exception 'A movement needs a name'; end if;
  if saved_id is null then
    insert into public.movement (name, title_fa)
      values (trim(details->>'name'), nullif(trim(details->>'title_fa'), '')) returning id into saved_id;
  else
    update public.movement
      set name = trim(details->>'name'), title_fa = nullif(trim(details->>'title_fa'), '')
      where id = saved_id;
    if not found then raise exception 'No movement with id %', saved_id; end if;
  end if;

  insert into public.equipment (name)
    select distinct on (lower(trim(e))) trim(e) from jsonb_array_elements_text(details->'equipment') e
    on conflict do nothing;
  delete from public.movement_equipment where movement_id = saved_id;
  insert into public.movement_equipment (movement_id, equipment_id)
    select saved_id, q.id from public.equipment q
    where lower(trim(q.name)) in (select lower(trim(e)) from jsonb_array_elements_text(details->'equipment') e);

  if family is not null and target is null then
    select id into target from public.movement_family where lower(trim(name)) = lower(trim(family->>'name'));
  end if;
  select f.id, f.name, f.main_movement_id,
         (select count(*) from public.movement_family_member x where x.family_id = f.id) as members
    into current_family
    from public.movement_family_member m join public.movement_family f on f.id = m.family_id
    where m.movement_id = saved_id;
  if current_family.id is not null and (family is null or target is distinct from current_family.id) then
    if current_family.main_movement_id = saved_id and current_family.members > 1 then
      raise exception 'This is the main move of “%”. Make another version the main move first.', current_family.name;
    end if;
    delete from public.movement_family_member where movement_id = saved_id;
  end if;
  if family is null then return saved_id; end if;

  if target is null then
    insert into public.movement_family (name, main_movement_id)
      values (trim(family->>'name'), saved_id) returning id into target;
  else
    update public.movement_family
      set updated_at = now(),
          name = case when family->>'id' is null then name else trim(family->>'name') end,
          main_movement_id = case when (family->>'is_main')::boolean then saved_id else main_movement_id end
      where id = target;
    if not found then raise exception 'No family with id %', target; end if;
  end if;

  select coalesce(array_agg(m.movement_id order by m.position), '{}') into others
    from public.movement_family_member m where m.family_id = target and m.movement_id <> saved_id;
  place := least(greatest(coalesce((family->>'place')::int, cardinality(others) + 1), 1), cardinality(others) + 1);
  insert into public.movement_family_member (movement_id, family_id, position)
    select m, target, at
    from unnest(others[:place - 1] || saved_id || others[place:]) with ordinality as x(m, at)
  on conflict (movement_id) do update set position = excluded.position;
  return saved_id;
end;
$$;
revoke all on function public.save_movement(jsonb) from public;
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on function public.save_movement(jsonb) from anon, authenticated;
  end if;
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on function public.save_movement(jsonb) to service_role;
  end if;
end $$;

commit;

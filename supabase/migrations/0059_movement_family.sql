-- ═══════════════════════════════════════════════════════════════════════════
-- READ BEFORE RUNNING
--
-- Not applied automatically — paste into the Supabase SQL Editor (staging
-- first, then production), after 0057. Verified with
-- scripts/db/test_movement_family.sh. Purely additive, safe to run twice.
--
-- A family orders the easier and harder versions of one move. Each version
-- is a normal movement with its own recording and learning video; a movement
-- is in at most one family.
-- ═══════════════════════════════════════════════════════════════════════════

begin;

create table if not exists public.movement_family (
  id               bigint generated always as identity primary key,
  name             text not null check (length(trim(name)) > 0),
  main_movement_id bigint not null,
  updated_at       timestamptz not null default now()
);

create table if not exists public.movement_family_member (
  movement_id bigint primary key references public.movement(id) on delete cascade,
  family_id   bigint not null references public.movement_family(id) on delete cascade,
  position    int    not null check (position >= 1),  -- 1 = easiest
  unique (family_id, position),
  unique (family_id, movement_id)
);

-- The main move is one of the family, so it can't be deleted before another
-- one is chosen. Deferred: a new family is stored before its members.
alter table public.movement_family drop constraint if exists movement_family_main_is_member;
alter table public.movement_family add constraint movement_family_main_is_member
  foreign key (id, main_movement_id)
  references public.movement_family_member (family_id, movement_id)
  deferrable initially deferred;

-- ── Access: read like the other content (0045), written by admin only ─────
alter table public.movement_family        enable row level security;
alter table public.movement_family_member enable row level security;
drop policy if exists "movement_family_select_activated" on public.movement_family;
create policy "movement_family_select_activated" on public.movement_family
  for select using ((select public.is_activated()));
drop policy if exists "movement_family_member_select_activated" on public.movement_family_member;
create policy "movement_family_member_select_activated" on public.movement_family_member
  for select using ((select public.is_activated()));

-- ── Save a family from admin: all of it or nothing ────────────────────────
-- {id|null, name, main: 1-based place, members: [{movement_id} | {name}]},
-- easiest first. A member with only a name is a new movement.
create or replace function public.save_movement_family(family jsonb)
returns bigint
language plpgsql
security invoker
set search_path = public
as $$
declare
  saved_id bigint := (family->>'id')::bigint;
  member jsonb;
  movement_ids bigint[] := '{}';
  added bigint;
  main bigint;
begin
  if jsonb_typeof(family->'members') is distinct from 'array' then
    raise exception 'A family needs members';
  end if;
  for member in select value from jsonb_array_elements(family->'members') loop
    added := (member->>'movement_id')::bigint;
    if added is null then
      if coalesce(trim(member->>'name'), '') = '' then raise exception 'A new movement needs a name'; end if;
      insert into public.movement (name) values (trim(member->>'name')) returning id into added;
    end if;
    movement_ids := movement_ids || added;
  end loop;
  main := movement_ids[(family->>'main')::int];
  if main is null then raise exception 'Choose the main move'; end if;

  if saved_id is null then
    insert into public.movement_family (name, main_movement_id)
      values (trim(family->>'name'), main) returning id into saved_id;
  else
    update public.movement_family
      set name = trim(family->>'name'), main_movement_id = main, updated_at = now()
      where id = saved_id;
    if not found then raise exception 'No family with id %', saved_id; end if;
    delete from public.movement_family_member where family_id = saved_id;
  end if;
  insert into public.movement_family_member (movement_id, family_id, position)
    select m, saved_id, place from unnest(movement_ids) with ordinality as x(m, place);
  return saved_id;
end;
$$;
revoke all on function public.save_movement_family(jsonb) from public;
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on function public.save_movement_family(jsonb) from anon, authenticated;
  end if;
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on function public.save_movement_family(jsonb) to service_role;
  end if;
end $$;

commit;

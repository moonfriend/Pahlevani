-- ═══════════════════════════════════════════════════════════════════════════
-- READ BEFORE RUNNING
--
-- Not applied automatically — paste into the Supabase SQL Editor (staging
-- first, then production), after 0057. Verified with
-- scripts/db/test_movement_equipment.sh. Purely additive, safe to
-- run twice.
--
-- Equipment belongs to the movement. What a session needs follows from its
-- moves; training_session.needs_meel stays only for app versions already out
-- and is no longer edited.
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
  foreach t in array array['equipment', 'movement_equipment'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I on public.%I', t || '_select_activated', t);
    execute format('create policy %I on public.%I for select using ((select public.is_activated()))',
      t || '_select_activated', t);
  end loop;
end $$;

-- ── Save a movement's details from admin: all of it or nothing ────────────
-- {id|null, name, title_fa, equipment: ["Meel", ...]}   equipment: names, new or not
create or replace function public.save_movement(details jsonb)
returns bigint
language plpgsql
security invoker
set search_path = public
as $$
declare
  saved_id bigint := (details->>'id')::bigint;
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

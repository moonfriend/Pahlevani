#!/usr/bin/env bash
# ════════════════════════════════════════════════════════════════════════════
# Tests skills and performed sessions (0060) on a throwaway Postgres: ladders
# survive as skills, a session and its items are stored together exactly once,
# everyone sees only their own, and deleting the account deletes them.
# Usage:  bash scripts/db/test_performed_session.sh      (needs Docker)
# ════════════════════════════════════════════════════════════════════════════
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MIG="${REPO_ROOT}/supabase/migrations"
CONTAINER="pahlevani_performed_test"

cleanup() { docker rm -f "${CONTAINER}" >/dev/null 2>&1 || true; }
trap cleanup EXIT
cleanup
docker run -d --name "${CONTAINER}" -e POSTGRES_PASSWORD=pahlevani_test postgres:15 >/dev/null
for _ in $(seq 1 30); do
  docker exec "${CONTAINER}" pg_isready -U postgres >/dev/null 2>&1 && break
  sleep 1
done
sleep 1

psql_file() { docker exec -i "${CONTAINER}" psql -U postgres -d postgres -q -v ON_ERROR_STOP=1 < "$1"; }
psql_sql()  { docker exec -i "${CONTAINER}" psql -U postgres -d postgres -q -v ON_ERROR_STOP=1; }

echo "── Supabase stand-ins (roles, auth schema, default grants)"
psql_sql <<'SQL'
create role anon nologin;
create role authenticated nologin;
create role service_role nologin;
create schema auth;
create table auth.users (
  id uuid primary key, email text,
  raw_user_meta_data jsonb not null default '{}'::jsonb);
create function auth.uid() returns uuid language sql stable as
  $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema auth, public to anon, authenticated, service_role;
grant execute on function auth.uid() to anon, authenticated;
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;
SQL

echo "── Schema up to 0059, with a ladder and a stored workout"
psql_file "${MIG}/0001_initial_schema.sql"
psql_file "${REPO_ROOT}/supabase/seed.sql"
for m in 0005_movement_info 0013_profiles_and_consent 0014_session_assignment \
         0016_invite_code_signup 0017_training_session_item_is_tracked 0035_path_backbone \
         0036_seed_default_path 0037_simplify_path_node_kind 0038_drop_path_node_milestone_number \
         0045_activation_gate 0054_path_item_progress 0055_progression 0056_session_run \
         0057_movement_instead_of_exercise 0059_movement_equipment; do
  psql_file "${MIG}/${m}.sql"
done
psql_sql <<'SQL'
insert into public.progression (name, goal) values ('Wall push-up', 'wall push-up');
insert into public.progression_level (progression_id, position, movement_id, standards)
  select id, 1, (select min(id) from public.movement), '[[30,30],[50,50,50]]' from public.progression;
update public.training_session_item set progression_id = (select id from public.progression)
  where id = (select min(id) from public.training_session_item);
insert into public.path_node (path_id, kind, position, title) values (1, 'godar', 0, 'Godar 1');
SQL

echo "── Migration 0060 (twice: it must be re-runnable)"
for _ in 1 2; do psql_file "${MIG}/0060_skill_and_performed_session.sql"; done

echo "── Checks"
psql_sql <<'SQL'
create function pg_temp.as_user(uid text) returns void language sql as
  $$ select set_config('request.jwt.claim.sub', coalesce(uid, ''), false) $$;
create function pg_temp.check(ok boolean, what text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'FAILED: %', what; end if;
  raise notice 'ok  %', what;
end $$;
create function pg_temp.refused(sql text, what text) returns void language plpgsql as $$
begin
  execute sql;
  raise exception 'FAILED (was allowed): %', what;
exception when others then
  if sqlerrm like 'FAILED%' then raise; end if;
  raise notice 'ok  refused: %', what;
end $$;

insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'ali@example.com'),
  ('00000000-0000-0000-0000-00000000000b', 'sara@example.com'),
  ('00000000-0000-0000-0000-00000000000c', 'locked@example.com');
insert into public.activations (user_id, code, email) values
  ('00000000-0000-0000-0000-00000000000a', 'X', 'ali@example.com'),
  ('00000000-0000-0000-0000-00000000000b', 'X', 'sara@example.com');

-- ── Skills ──
select pg_temp.check((select count(*) = 1 from public.skill s join public.skill_level l on l.skill_id = s.id
  join public.training_session_item i on i.skill_id = s.id where s.name = 'Wall push-up'), 'a ladder lives on as a skill');
select pg_temp.check(to_regclass('public.session_run') is null, 'the old workout tables are gone');
select set_config('t.skill', public.save_skill('{"id":null,"name":"Squat","goal":"squat","levels":[
  {"movement_id":2,"standards":[[10],[20]],"growth_percent":12,"regress_below_percent":80,"regress_below_set_percent":70}]}')::text, false);
select pg_temp.check((select l.standards = '[[10],[20]]' from public.skill_level l
  where l.skill_id = current_setting('t.skill')::bigint), 'admin saves a skill');
select public.save_session_items(1, jsonb_build_array(jsonb_build_object('movement_id', 2, 'reps_to_do', 10,
  'is_tracked', true, 'kind', 'exercise', 'skill_id', current_setting('t.skill')::bigint)));
select pg_temp.check((select skill_id = current_setting('t.skill')::bigint from public.training_session_item
  where training_session_id = 1), 'and puts it in a class');

set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
select pg_temp.check((select count(*) = 2 from public.skill) and (select count(*) = 2 from public.skill_level),
  'activated account reads skills');
select pg_temp.refused($q$ insert into public.skill (name, goal) values ('x', 'y') $q$, 'app writes a skill');
select pg_temp.refused($q$ select public.save_skill('{}') $q$, 'app calls the admin save');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000c');
select pg_temp.check((select count(*) = 0 from public.skill), 'locked account reads none');
reset role;

-- ── Performed sessions ──
create function pg_temp.session(started text, completed text, class int default 1, node int default 1) returns jsonb
language sql as $$ select jsonb_build_object(
  'training_session_id', class, 'path_node_id', node, 'started_at', started, 'completed_at', completed,
  'items', jsonb_build_array(
    jsonb_build_object('position', 0, 'movement_id', 1, 'skill_level_id', null, 'asked', 2, 'done', 2),
    jsonb_build_object('position', 3, 'movement_id', 2, 'skill_level_id', (select min(id) from public.skill_level), 'asked', 30, 'done', 21))) $$;

set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
select set_config('t.s', public.save_performed_session(pg_temp.session('2026-12-24T18:05:00.123456Z', '2026-12-24T18:40:00Z'))::text, false);
select pg_temp.check((select path_node_id = 1 and training_session_id = 1 and completed_at > started_at
  from public.performed_session) and (select count(*) = 2 from public.performed_session_item), 'a session is stored with its items');
select pg_temp.check(public.save_performed_session(pg_temp.session('2026-12-24T18:05:00.123456Z', '2026-12-24T18:40:00Z'))::text = current_setting('t.s')
  and (select count(*) = 1 from public.performed_session) and (select count(*) = 2 from public.performed_session_item),
  'sending it again stores nothing twice');
select public.save_performed_session(pg_temp.session('2026-12-25T18:00:00Z', null));
select pg_temp.check((select count(*) = 1 from public.performed_session where completed_at is null), 'one left in the middle has no end');
select public.save_performed_session(pg_temp.session('2026-12-26T18:00:00Z', null, 98765, 98765));
select pg_temp.check((select training_session_id is null and path_node_id is null from public.performed_session
  where started_at = '2026-12-26T18:00:00Z'), 'a class and godar deleted meanwhile do no harm');
select pg_temp.refused($q$ select public.save_performed_session(jsonb_set(
  pg_temp.session('2026-12-27T18:00:00Z', null), '{items,1,done}', '-1')) $q$, 'negative reps');
select pg_temp.check(not exists (select 1 from public.performed_session
  where started_at = '2026-12-27T18:00:00Z'), 'and nothing of it is kept');
select pg_temp.refused($q$ insert into public.performed_session (user_id, started_at)
  values ('00000000-0000-0000-0000-00000000000b', now()) $q$, 'a session for someone else');
select pg_temp.refused($q$ update public.performed_session_item set done = 99 $q$, 'changing a stored item');
select pg_temp.refused($q$ delete from public.performed_session $q$, 'deleting a stored session');

select pg_temp.as_user('00000000-0000-0000-0000-00000000000b');
select pg_temp.check((select count(*) = 0 from public.performed_session)
  and (select count(*) = 0 from public.performed_session_item), 'another account sees none of it');
select pg_temp.refused(format($q$ insert into public.performed_session_item
  (performed_session_id, position, movement_id, asked, done) values (%s, 7, 1, 1, 1) $q$, current_setting('t.s')),
  'adding an item to someone else''s session');
select public.save_performed_session(pg_temp.session('2026-12-24T18:05:00.123456Z', null));
select pg_temp.check((select count(*) = 1 from public.performed_session), 'two people may start at the same moment');
reset role;

set role anon;
select pg_temp.as_user(null);
select pg_temp.refused($q$ select public.save_performed_session('{}') $q$, 'signed-out save');
select pg_temp.refused($q$ select * from public.performed_session $q$, 'signed-out read');
reset role;

delete from auth.users where id = '00000000-0000-0000-0000-00000000000a';
select pg_temp.check((select count(*) = 1 from public.performed_session)
  and (select count(*) = 2 from public.performed_session_item), 'deleting the account deletes its sessions');
SQL
echo "── All good"

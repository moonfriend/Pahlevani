#!/usr/bin/env bash
# ════════════════════════════════════════════════════════════════════════════
# Tests 0057 (sessions, ladders and workouts point at the movement) and 0058
# (no gloss) on a throwaway Postgres, on data shaped like the live one: old
# double exercises, a ladder and a workout from before. Older apps and admins,
# which only know exercise_id, must keep reading and writing.
#
# Usage:  bash scripts/db/test_movement_instead_of_exercise.sh   (needs Docker)
# ════════════════════════════════════════════════════════════════════════════
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MIG="${REPO_ROOT}/supabase/migrations"
CONTAINER="pahlevani_movement_test"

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

echo "── Schema as it is live, with old double exercises"
psql_file "${MIG}/0001_initial_schema.sql"
psql_file "${REPO_ROOT}/supabase/seed.sql"
for m in 0005_movement_info 0013_profiles_and_consent 0014_session_assignment 0017_training_session_item_is_tracked \
         0016_invite_code_signup 0045_activation_gate 0055_progression 0056_session_run; do
  psql_file "${MIG}/${m}.sql"
done
psql_sql <<'SQL'
insert into auth.users (id, email) values ('00000000-0000-0000-0000-00000000000a', 'ali@example.com');
insert into public.activations (user_id, code, email) values ('00000000-0000-0000-0000-00000000000a', 'X', 'a');
insert into public.exercise (id, movement_id) values (75, 1);
insert into public.movement (id, name) values (40, 'No exercise yet');  -- the live admin can make these
insert into public.training_session (id, title) values (50, 'Old');
insert into public.training_session_item (training_session_id, exercise_id, position, reps_to_do)
  values (50, 2, 0, 10), (50, 75, 1, 20), (50, 1, 2, 30);
insert into public.progression (name, goal) values ('L', 'g');
insert into public.progression_level (progression_id, position, exercise_id, standards) values (1, 1, 75, '[[5]]');
insert into public.session_run (user_id, session_title, completed_at)
  values ('00000000-0000-0000-0000-00000000000a', 'Old', '2026-12-23T10:00Z');
insert into public.session_run_set values (1, 1, 75, 1, 5, 4);
SQL

echo "── Migrations 0057 and 0058 (twice)"
for _ in 1 2; do
  psql_file "${MIG}/0057_movement_instead_of_exercise.sql"
  psql_file "${MIG}/0058_drop_movement_gloss.sql"
done

echo "── Checks"
psql_sql <<'SQL'
create function pg_temp.check(ok boolean, what text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'FAILED: %', what; end if;
  raise notice 'ok  %', what;
end $$;
create function pg_temp.refused(sql text, what text) returns void language plpgsql as $$
begin
  execute sql;
  set constraints all immediate;
  raise exception 'FAILED (was allowed): %', what;
exception when others then
  if sqlerrm like 'FAILED%' then raise; end if;
  raise notice 'ok  refused: %', what;
end $$;
create function pg_temp.items() returns text language sql as $$
  select string_agg(movement_id || '/' || exercise_id || 'x' || reps_to_do, ' ' order by position)
  from public.training_session_item where training_session_id = 50 $$;

select pg_temp.check(pg_temp.items() = '2/2x10 1/75x20 1/1x30', 'items got their movement and kept their exercise');
select pg_temp.check((select movement_id = 1 from public.progression_level), 'ladder levels too');
select pg_temp.check((select movement_id = 1 and actual_reps = 4 from public.session_run_set), 'workouts too');

insert into public.movement (name) values ('Wall push-up');
select pg_temp.check((select m.id > 75 and e.movement_id = m.id from public.movement m join public.exercise e using (id)
  where name = 'Wall push-up'), 'a new movement gets an exercise with its own, unused number');
delete from public.movement where name = 'Wall push-up';
select pg_temp.check((select count(*) = 4 from public.exercise), 'which goes when the movement goes');
select pg_temp.refused('delete from public.movement where id = 1', 'deleting a movement that is used');

-- An older admin or app writes exercise_id only.
insert into public.training_session_item (training_session_id, exercise_id, position) values (50, 75, 3);
select pg_temp.check((select movement_id = 1 from public.training_session_item where position = 3 and training_session_id = 50),
  'an old writer''s row gets its movement');
update public.training_session_item set exercise_id = 2 where training_session_id = 50 and position = 3;
select pg_temp.check((select movement_id = 2 from public.training_session_item where position = 3 and training_session_id = 50),
  'also when it changes the exercise');
delete from public.training_session_item where training_session_id = 50 and position = 3;

-- Saving a session.
create temp table ids as select id, position from public.training_session_item where training_session_id = 50;
create function pg_temp.item(at int, movement int, reps int) returns jsonb language sql as $$
  select jsonb_build_object('id', (select id from ids where position = at), 'movement_id', movement,
    'reps_to_do', reps, 'is_tracked', false, 'kind', 'exercise', 'progression_id', null) $$;
select public.save_session_items(50, jsonb_build_array(
  pg_temp.item(2, 1, 30), pg_temp.item(null, 2, 7), pg_temp.item(0, 1, 11)));
select pg_temp.check(pg_temp.items() = '1/1x30 2/2x7 1/1x11', 'items move, change, come and go');
select pg_temp.check((select array_agg(i.position order by ids.position) = array[2, 0]
  from public.training_session_item i join ids using (id)), 'the kept ones keep their id');
select pg_temp.refused($q$ select public.save_session_items(50, jsonb_build_array(
  pg_temp.item(null, 1, 1), pg_temp.item(null, 999, 1))) $q$, 'an unknown movement');
select pg_temp.refused($q$ select public.save_session_items(1, jsonb_build_array(pg_temp.item(0, 1, 1))) $q$,
  'an item of another session');
select pg_temp.check(pg_temp.items() = '1/1x30 2/2x7 1/1x11', 'and nothing is lost');
select pg_temp.refused('insert into public.training_session_item (training_session_id, exercise_id, position) values (50, 1, 0)',
  'two items in one place');

select public.save_progression('{"id":1,"name":"L","goal":"g","levels":[{"movement_id":2,"standards":[[9]],
  "growth_percent":12,"regress_below_percent":80,"regress_below_set_percent":70}]}') is not null;
SQL
psql_sql <<'SQL'
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', false);
set role authenticated;
select public.save_session_run('{"session_id":50,"session_title":"Old","completed_at":"2026-12-24T10:00Z",
  "sets":[{"position":0,"movement_id":2,"target_reps":9,"actual_reps":9}]}');
do $$ begin
  if (select count(*) from public.session_run_set where movement_id = 2 and actual_reps = 9) <> 1 then
    raise exception 'FAILED: a workout is stored by movement'; end if;
  begin
    perform public.save_session_items(50, '[]');
    raise exception 'FAILED: the app may not call the admin save';
  exception when insufficient_privilege then null; end;
end $$;
SQL
echo "── All good"

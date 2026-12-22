#!/usr/bin/env bash
# ════════════════════════════════════════════════════════════════════════════
# Tests the progression ladder (0055) and the stored workouts (0056) on a
# throwaway Postgres: old rows keep working, bad ladders are refused, only
# activated accounts read ladders and nobody writes them from the app, a
# workout and its sets are stored together exactly once, everyone sees only
# their own, and deleting the account deletes them.
#
# Supabase's auth schema is stubbed, so no project or credentials are needed.
#
# Usage:  bash scripts/db/test_progression.sh      (needs Docker)
# ════════════════════════════════════════════════════════════════════════════
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MIG="${REPO_ROOT}/supabase/migrations"
CONTAINER="pahlevani_progression_test"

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

echo "── Schema: 0001 + seed, then what the ladder builds on"
psql_file "${MIG}/0001_initial_schema.sql"
psql_file "${REPO_ROOT}/supabase/seed.sql"
for m in 0005_movement_info 0013_profiles_and_consent 0014_session_assignment \
         0016_invite_code_signup 0045_activation_gate; do
  psql_file "${MIG}/${m}.sql"
done
psql_sql <<'SQL'
create table public.items_before as select * from public.training_session_item;
SQL

echo "── Migrations 0055 and 0056 (twice: they must be re-runnable)"
for _ in 1 2; do
  psql_file "${MIG}/0055_progression.sql"
  psql_file "${MIG}/0056_session_run.sql"
done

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

-- ── Existing session items ──
select pg_temp.check(
  (select count(*) from public.training_session_item) > 0
  and (select count(*) from public.items_before) =
      (select count(*) from public.training_session_item
       where kind = 'exercise' and progression_id is null),
  'existing items become plain exercises');

-- ── Ladders ──
insert into public.progression (name, goal) values ('First push-up', 'full push-up');
insert into public.progression_level (progression_id, position, exercise_id, standards)
  select p.id, 1, (select min(id) from public.exercise), '[[30,30],[50,50],[50,50,50]]'
  from public.progression p;
select pg_temp.check(
  (select growth_percent = 12 and regress_below_percent = 80 and regress_below_set_percent = 70
   from public.progression_level), 'default rules');

create function pg_temp.level(standards text, growth int default 12) returns text language sql as $$
  select format('insert into public.progression_level (progression_id, position, exercise_id, standards, growth_percent)
    select p.id, 9, (select min(id) from public.exercise), %L::jsonb, %s from public.progression p', standards, growth) $$;
select pg_temp.refused(pg_temp.level('[]'), 'a level without standards');
select pg_temp.refused(pg_temp.level('[[]]'), 'a standard without sets');
select pg_temp.refused(pg_temp.level('[[0,30]]'), 'a set of 0 reps');
select pg_temp.refused(pg_temp.level('[["a"]]'), 'reps that are not numbers');
select pg_temp.refused(pg_temp.level('[[1.5]]'), 'half reps');
select pg_temp.refused(pg_temp.level('{"a":1}'), 'standards that are not a list');
select pg_temp.refused(pg_temp.level('[[30],[30]]'), 'totals that do not rise');
select pg_temp.refused(pg_temp.level('[[30]]', 0), 'no growth');
select pg_temp.refused($q$ insert into public.progression (name, goal) values (' ', 'x') $q$, 'a ladder without a name');

update public.training_session_item set progression_id = (select id from public.progression)
  where ctid = (select min(ctid) from public.training_session_item);
select pg_temp.refused($q$ update public.training_session_item set kind = 'learn'
  where progression_id is not null $q$, 'a Learn item that is also a ladder set');
select pg_temp.refused($q$ update public.training_session_item set kind = 'pause' $q$, 'an unknown kind');
select pg_temp.refused($q$ delete from public.progression $q$, 'deleting a ladder in use');

set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
select pg_temp.check((select count(*) from public.progression_level) = 1
                 and (select count(*) from public.progression) = 1, 'activated account reads ladders');
select pg_temp.refused($q$ insert into public.progression (name, goal) values ('x', 'y') $q$, 'app writes a ladder');
update public.progression set goal = 'hacked';
select pg_temp.as_user('00000000-0000-0000-0000-00000000000c');
select pg_temp.check((select count(*) from public.progression_level) = 0
                 and (select count(*) from public.progression) = 0, 'locked account reads no ladder');
reset role;
select pg_temp.check((select goal from public.progression) = 'full push-up', 'app cannot change a ladder');

-- ── Saving a ladder from admin ──
create function pg_temp.ladder(id bigint, levels jsonb) returns jsonb language sql as $$
  select jsonb_build_object('id', id, 'name', 'Saved', 'goal', 'a goal', 'levels',
    (select jsonb_agg('{"growth_percent":12,"regress_below_percent":80,"regress_below_set_percent":70}'::jsonb || l)
     from jsonb_array_elements(levels) l)) $$;
select set_config('t.saved', public.save_progression(pg_temp.ladder(null,
  '[{"exercise_id":1,"standards":[[5]]},{"exercise_id":2,"standards":[[7,7]]}]'))::text, false);
create temp table level_ids as select id, position from public.progression_level
  where progression_id = current_setting('t.saved')::bigint;
update public.training_session_item set progression_id = current_setting('t.saved')::bigint
  where ctid = (select max(ctid) from public.training_session_item);
select public.save_progression(pg_temp.ladder(current_setting('t.saved')::bigint, (
  select jsonb_agg(jsonb_build_object('id', id, 'exercise_id', 2, 'standards', '[[9,9]]'::jsonb) order by position desc)
         || '[{"exercise_id":1,"standards":[[3]]}]' from level_ids)));
select pg_temp.check((select array_agg(l.position order by i.position) = array[2, 1]
  from public.progression_level l join level_ids i using (id)), 'levels swap and keep their ids');
select pg_temp.check((select count(*) = 3 from public.progression_level
  where progression_id = current_setting('t.saved')::bigint), 'a level is added');
select pg_temp.check((select exercise_id = 2 and reps_to_do = 9 from public.training_session_item
  where progression_id = current_setting('t.saved')::bigint), 'the fallback for old apps follows');
select pg_temp.refused(format($q$ select public.save_progression(pg_temp.ladder(%s,
  '[{"exercise_id":1,"standards":[[4],[3]]}]')) $q$, current_setting('t.saved')), 'saving bad standards');
select pg_temp.check((select count(*) = 3 from public.progression_level
  where progression_id = current_setting('t.saved')::bigint), 'and nothing of it is kept');
select pg_temp.refused($q$ select public.save_progression('{"name":"x","goal":"y","levels":[]}') $q$, 'a ladder without levels');
set role authenticated;
select pg_temp.refused($q$ select public.save_progression('{}') $q$, 'app calls the admin save');
reset role;
update public.training_session_item set progression_id = null
  where progression_id = current_setting('t.saved')::bigint;
delete from public.progression where id = current_setting('t.saved')::bigint;

-- ── Workouts ──
create function pg_temp.run(at text, session int default 1) returns jsonb language sql as $$
  select jsonb_build_object(
    'session_id', session, 'session_title', 'Push', 'completed_at', at,
    'progressions', jsonb_build_array(jsonb_build_object(
       'progression_id', (select id from public.progression),
       'level_id', (select id from public.progression_level), 'went_back_a_level', false)),
    'sets', jsonb_build_array(
       jsonb_build_object('position', 1, 'exercise_id', 1, 'progression_id', (select id from public.progression), 'target_reps', 30, 'actual_reps', 30),
       jsonb_build_object('position', 2, 'exercise_id', 1, 'progression_id', (select id from public.progression), 'target_reps', 30, 'actual_reps', 21))) $$;
select set_config('t.session', (select min(id)::text from public.training_session), false);

set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
select set_config('t.run', public.save_session_run(
  pg_temp.run('2026-12-23T10:00:00.123456Z', current_setting('t.session')::int))::text, false);
select pg_temp.check((select count(*) from public.session_run) = 1
  and (select count(*) from public.session_run_set) = 2
  and (select count(*) from public.session_run_progression) = 1, 'run, sets and ladder stored');
select pg_temp.check(public.save_session_run(
  pg_temp.run('2026-12-23T10:00:00.123456Z', current_setting('t.session')::int))::text = current_setting('t.run'),
  'sending again returns the same run');
select pg_temp.check((select count(*) from public.session_run) = 1
  and (select count(*) from public.session_run_set) = 2, 'and stores nothing twice');

select public.save_session_run(pg_temp.run('2026-12-24T10:00:00Z', 987654));
select pg_temp.check((select session_id is null and session_title = 'Push' from public.session_run
  where completed_at = '2026-12-24T10:00:00Z'), 'a session deleted meanwhile keeps its title');

select pg_temp.refused($q$ select public.save_session_run(jsonb_set(
  pg_temp.run('2026-12-25T10:00:00Z'), '{sets,1,actual_reps}', '-1')) $q$, 'negative reps');
select pg_temp.check(not exists (select 1 from public.session_run
  where completed_at = '2026-12-25T10:00:00Z'), 'a bad set stores nothing at all');
select pg_temp.refused($q$ insert into public.session_run (user_id, session_title, completed_at)
  values ('00000000-0000-0000-0000-00000000000b', 'x', now()) $q$, 'a run for someone else');
select pg_temp.refused($q$ update public.session_run_set set actual_reps = 99 $q$, 'changing a stored set');
select pg_temp.refused($q$ delete from public.session_run $q$, 'deleting a stored run');

select pg_temp.as_user('00000000-0000-0000-0000-00000000000b');
select pg_temp.check((select count(*) from public.session_run) = 0
  and (select count(*) from public.session_run_set) = 0
  and (select count(*) from public.session_run_progression) = 0, 'another account sees none of it');
select pg_temp.refused(format($q$ insert into public.session_run_set
  (run_id, position, exercise_id, target_reps, actual_reps) values (%s, 7, 1, 1, 1) $q$,
  current_setting('t.run')), 'adding a set to someone else''s run');
select public.save_session_run(pg_temp.run('2026-12-23T10:00:00.123456Z'));
select pg_temp.check((select count(*) from public.session_run) = 1, 'two people may finish at the same moment');
reset role;

set role anon;
select pg_temp.as_user(null);
select pg_temp.refused($q$ select public.save_session_run('{}'::jsonb) $q$, 'signed-out save');
select pg_temp.refused($q$ select * from public.session_run $q$, 'signed-out read');
reset role;

select pg_temp.refused($q$ delete from public.progression_level $q$, 'deleting a level people trained at');
delete from public.training_session where id = current_setting('t.session')::int;
select pg_temp.check((select session_id is null from public.session_run
  where id = current_setting('t.run')::bigint), 'deleting a session keeps its runs');
delete from auth.users where id = '00000000-0000-0000-0000-00000000000a';
select pg_temp.check((select count(*) from public.session_run) = 1
  and (select count(*) from public.session_run_set) = 2, 'deleting the account deletes its runs');
SQL
echo "── All good"

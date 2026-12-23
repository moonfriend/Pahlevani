#!/usr/bin/env bash
# ════════════════════════════════════════════════════════════════════════════
# Tests movement families (0059) on a throwaway Postgres.
# Usage:  bash scripts/db/test_movement_family.sh   (needs Docker)
# ════════════════════════════════════════════════════════════════════════════
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MIG="${REPO_ROOT}/supabase/migrations"
CONTAINER="pahlevani_family_test"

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

for m in 0001_initial_schema 0005_movement_info 0013_profiles_and_consent 0014_session_assignment \
         0017_training_session_item_is_tracked 0016_invite_code_signup 0045_activation_gate \
         0055_progression 0056_session_run 0057_movement_instead_of_exercise \
         0059_movement_family 0059_movement_family; do
  psql_file "${MIG}/${m}.sql"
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
  raise notice 'ok  refused: % (%)', what, sqlerrm;
end $$;
create function pg_temp.family() returns text language sql as $$
  select string_agg(m.name || case when m.id = f.main_movement_id then '*' else '' end, ' < ' order by b.position)
  from movement_family f join movement_family_member b on b.family_id = f.id join movement m on m.id = b.movement_id
  where f.name = 'Push-up' $$;
insert into movement (name) values ('Push-up'), ('Squat');
create temp table ids as select name, id from movement;
create function pg_temp.id(n text) returns bigint language sql as $$ select id from ids where name = n $$;

select save_movement_family(jsonb_build_object('name', 'Push-up', 'main', 2, 'members', jsonb_build_array(
  jsonb_build_object('name', 'Wall push-up'), jsonb_build_object('movement_id', pg_temp.id('Push-up')),
  jsonb_build_object('name', 'One-arm push-up'))));
select pg_temp.check(pg_temp.family() = 'Wall push-up < Push-up* < One-arm push-up', 'a family with new movements');
insert into ids select name, id from movement where name like '% push-up';

select save_movement_family(jsonb_build_object('id', (select id from movement_family), 'name', 'Push-up', 'main', 1,
  'members', jsonb_build_array(jsonb_build_object('movement_id', pg_temp.id('Push-up')),
                               jsonb_build_object('movement_id', pg_temp.id('Wall push-up')))));
select pg_temp.check(pg_temp.family() = 'Push-up* < Wall push-up', 'members move and leave');
select pg_temp.check((select count(*) = 1 from movement where name = 'One-arm push-up'), 'one that left still exists');

select pg_temp.refused(format('select save_movement_family(''{"name":"Other","main":1,"members":[{"movement_id":%s}]}'')',
  pg_temp.id('Push-up')), 'a movement in two families');
select pg_temp.refused('select save_movement_family(''{"name":"Other","main":3,"members":[{"name":"Lost"}]}'')', 'a main move that is not in it');
select pg_temp.check((select count(*) = 0 from movement where name = 'Lost'), 'a refused save leaves no movement behind');
select pg_temp.refused(format('delete from movement where id = %s', pg_temp.id('Push-up')), 'deleting the main move');
delete from movement where id = pg_temp.id('Wall push-up');
select pg_temp.check(pg_temp.family() = 'Push-up*', 'another member can be deleted');

set role authenticated;
select pg_temp.check((select count(*) = 0 from public.movement_family), 'not readable without activation');
select pg_temp.refused('select public.save_movement_family(''{}'')', 'saving from the app');
reset role;
delete from movement_family;
select pg_temp.check((select count(*) = 3 from movement), 'deleting a family keeps its movements');
SQL
echo "── All good"

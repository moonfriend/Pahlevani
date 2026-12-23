#!/usr/bin/env bash
# ════════════════════════════════════════════════════════════════════════════
# Tests movement families and equipment (0059) on a throwaway Postgres.
# Usage:  bash scripts/db/test_movement_family_and_equipment.sh   (needs Docker)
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
         0055_progression 0056_session_run 0057_movement_instead_of_exercise; do
  psql_file "${MIG}/${m}.sql"
done

psql_sql <<< "insert into movement (name, title_fa) values
  ('Meel Giri', null), ('Swing', 'میل بازی'), ('Family fun', null), ('Push-up', null), ('Squat', null);"
for _ in 1 2; do psql_file "${MIG}/0059_movement_family_and_equipment.sql"; done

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
create function pg_temp.id(n text) returns bigint language sql as $$ select id from movement where name = n $$;
create function pg_temp.family(n text) returns text language sql as $$
  select string_agg(m.name || case when m.id = f.main_movement_id then '*' else '' end, ' < ' order by b.position)
  from movement_family f join movement_family_member b on b.family_id = f.id join movement m on m.id = b.movement_id
  where f.name = n $$;
create function pg_temp.needs(n text) returns text language sql as $$
  select coalesce(string_agg(q.name, ', ' order by q.name), '-') from movement_equipment me
  join equipment q on q.id = me.equipment_id where me.movement_id = pg_temp.id(n) $$;
create function pg_temp.save(n text, family text, place int default null, main boolean default false,
                             equipment jsonb default '[]') returns bigint language sql as $$
  select save_movement(jsonb_build_object('id', pg_temp.id(n), 'name', n, 'title_fa', '', 'equipment', equipment,
    'family', case when family is null then null else jsonb_build_object('id', null, 'name', family,
      'place', place, 'is_main', main) end)) $$;

select pg_temp.check(pg_temp.needs('Meel Giri') = 'Meel' and pg_temp.needs('Swing') = 'Meel'
  and pg_temp.needs('Family fun') = '-', 'moves named after the meel need one');

select pg_temp.save('Push-up', 'Push-up');
select pg_temp.save('Wall push-up', ' push-UP ', 1);
select pg_temp.save('One-arm push-up', 'Push-up');
select pg_temp.check(pg_temp.family('Push-up') = 'Wall push-up < Push-up* < One-arm push-up',
  'one family, however its name is typed; the first move is the main one');
select pg_temp.save('One-arm push-up', 'Push-up', 2, true);
select pg_temp.check(pg_temp.family('Push-up') = 'Wall push-up < One-arm push-up* < Push-up', 'a version moves and becomes the main one');
select pg_temp.save('Push-up', 'Push-up', 99);
select pg_temp.check(pg_temp.family('Push-up') = 'Wall push-up < One-arm push-up* < Push-up', 'a place beyond the end is the end');

select pg_temp.refused($q$ select pg_temp.save('One-arm push-up', null) $q$, 'the main move leaving the others');
select pg_temp.refused($q$ delete from movement where name = 'One-arm push-up' $q$, 'deleting the main move');
select pg_temp.save('Push-up', 'Other');
select pg_temp.check(pg_temp.family('Push-up') = 'Wall push-up < One-arm push-up*' and pg_temp.family('Other') = 'Push-up*',
  'a move changes family');
select pg_temp.save('Push-up', null);
select pg_temp.check((select count(*) = 1 from movement_family), 'an empty family is gone');
delete from movement where name = 'Wall push-up';
delete from movement where name = 'One-arm push-up';
select pg_temp.check((select count(*) = 0 from movement_family), 'also when its last move is deleted');

select save_movement(jsonb_build_object('id', pg_temp.id('Push-up'), 'name', 'Push-up', 'title_fa', '', 'equipment', '[]'::jsonb,
  'family', jsonb_build_object('name', 'Old name')));
select save_movement(jsonb_build_object('id', pg_temp.id('Push-up'), 'name', 'Push-up', 'title_fa', '', 'equipment', '[]'::jsonb,
  'family', jsonb_build_object('id', (select id from movement_family), 'name', 'New name')));
select pg_temp.check(pg_temp.family('New name') = 'Push-up*', 'a family can be renamed');

select pg_temp.save('Squat', null, equipment => '["meel ", "Sang", "sang"]');
select pg_temp.check(pg_temp.needs('Squat') = 'Meel, Sang' and (select count(*) = 2 from equipment), 'known and new equipment');
select pg_temp.save('Squat', null, equipment => '["Sang"]');
select pg_temp.check(pg_temp.needs('Squat') = 'Sang', 'equipment is taken away');
select pg_temp.refused($q$ select save_movement('{"name":" ","equipment":["Ghost"]}') $q$, 'a movement without a name');
select pg_temp.check((select count(*) = 0 from equipment where name = 'Ghost'), 'and nothing of it is kept');
select pg_temp.check((select count(*) from exercise) = (select count(*) from movement), 'older apps find every new movement');

set role authenticated;
select pg_temp.check((select count(*) = 0 from public.movement_family) and (select count(*) = 0 from public.equipment),
  'not readable without activation');
select pg_temp.refused('select public.save_movement(''{}'')', 'saving from the app');
SQL
echo "── All good"

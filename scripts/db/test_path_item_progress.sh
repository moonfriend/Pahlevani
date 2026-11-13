#!/usr/bin/env bash
# ════════════════════════════════════════════════════════════════════════════
# Tests the Path progress table (migration 0054) on a throwaway Postgres:
# an activated user upserts and reads their own progress, can't touch anyone
# else's, a not-activated or signed-out user gets nothing, bad counts are
# refused, updated_at follows every change, and deleting the account or the
# path item deletes the progress.
#
# Supabase's auth schema, the path tables and is_activated() are stubbed, so
# no Supabase project or credentials are needed.
#
# Usage:  bash scripts/db/test_path_item_progress.sh      (needs Docker)
# ════════════════════════════════════════════════════════════════════════════
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MIG="${REPO_ROOT}/supabase/migrations"
CONTAINER="pahlevani_path_progress_test"
PG_PASS="pahlevani_test"

cleanup() { docker rm -f "${CONTAINER}" >/dev/null 2>&1 || true; }
trap cleanup EXIT
cleanup
docker run -d --name "${CONTAINER}" -e POSTGRES_PASSWORD="${PG_PASS}" postgres:15 >/dev/null
for _ in $(seq 1 30); do
  docker exec "${CONTAINER}" pg_isready -U postgres >/dev/null 2>&1 && break
  sleep 1
done
sleep 1

psql_file() { docker exec -i "${CONTAINER}" psql -U postgres -d postgres -q -v ON_ERROR_STOP=1 < "$1"; }
psql_sql()  { docker exec -i "${CONTAINER}" psql -U postgres -d postgres -q -v ON_ERROR_STOP=1; }

echo "── Supabase stand-ins (roles, auth schema, path tables, is_activated)"
psql_sql <<'SQL'
create role anon nologin;
create role authenticated nologin;
create schema auth;
create table auth.users (id uuid primary key, email text);
create function auth.uid() returns uuid language sql stable as
  $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema auth to anon, authenticated;
grant execute on function auth.uid() to anon, authenticated;
grant usage on schema public to anon, authenticated;
-- Supabase's default: every new public table is fully granted.
alter default privileges in schema public grant all on tables to anon, authenticated;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'ali@example.com'),
  ('00000000-0000-0000-0000-00000000000b', 'sara@example.com'),
  ('00000000-0000-0000-0000-00000000000c', 'not.activated@example.com');

create table public.path_node_item (id bigint primary key);
insert into public.path_node_item (id) values (1), (2), (3);

-- Stand-in for 0045's is_activated(): ali and sara are activated.
create table public.test_activated (user_id uuid primary key);
insert into public.test_activated values
  ('00000000-0000-0000-0000-00000000000a'),
  ('00000000-0000-0000-0000-00000000000b');
create function public.is_activated() returns boolean language sql stable
  security definer set search_path = public as
  $$ select auth.uid() is not null
       and exists (select 1 from public.test_activated where user_id = auth.uid()) $$;
grant execute on function public.is_activated() to anon, authenticated;
SQL

echo "── Migration 0054 (twice: it must be re-runnable)"
psql_file "${MIG}/0054_path_item_progress.sql"
psql_file "${MIG}/0054_path_item_progress.sql"

echo "── Checks"
psql_sql <<'SQL'
create function pg_temp.as_user(uid text) returns void language sql as
  $$ select set_config('request.jwt.claim.sub', coalesce(uid, ''), false) $$;
create function pg_temp.check(ok boolean, what text) returns void language plpgsql as $$
begin
  if not ok then raise exception 'FAILED: %', what; end if;
  raise notice 'ok  %', what;
end $$;
-- Runs sql and expects it to fail.
create function pg_temp.refused(sql text, what text) returns void language plpgsql as $$
begin
  execute sql;
  raise exception 'FAILED (was allowed): %', what;
exception when others then
  if sqlerrm like 'FAILED%' then raise; end if;
  raise notice 'ok  refused: %', what;
end $$;
-- Runs sql and expects it to change no rows (RLS hides them).
create function pg_temp.no_rows(sql text, what text) returns void language plpgsql as $$
declare n int;
begin
  execute sql;
  get diagnostics n = row_count;
  if n <> 0 then raise exception 'FAILED (% rows changed): %', n, what; end if;
  raise notice 'ok  no rows changed: %', what;
end $$;

-- Ali upserts the way PostgREST does: on conflict on the primary key, then
-- every column it sent is set again.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a');
insert into public.path_item_progress (path_node_item_id, done_count)
values (1, 1)
on conflict (user_id, path_node_item_id) do update
  set path_node_item_id = excluded.path_node_item_id, done_count = excluded.done_count;
insert into public.path_item_progress (path_node_item_id, done_count)
values (1, 2)
on conflict (user_id, path_node_item_id) do update
  set path_node_item_id = excluded.path_node_item_id, done_count = excluded.done_count;
select pg_temp.check(
  (select done_count from public.path_item_progress where path_node_item_id = 1) = 2,
  'own upsert, user_id defaults to auth.uid()');
insert into public.path_item_progress (path_node_item_id, done_count) values (2, 1);
select pg_temp.check((select count(*) from public.path_item_progress) = 2, 'own rows readable');

select pg_temp.refused($q$
  insert into public.path_item_progress (user_id, path_node_item_id, done_count)
  values ('00000000-0000-0000-0000-00000000000b', 3, 1) $q$,
  'insert for another user');
select pg_temp.refused($q$
  insert into public.path_item_progress (path_node_item_id, done_count) values (3, -1) $q$,
  'a negative count');
select pg_temp.refused($q$
  insert into public.path_item_progress (path_node_item_id, done_count) values (3, 1001) $q$,
  'a count over 1000');
select pg_temp.refused($q$
  insert into public.path_item_progress (path_node_item_id, done_count) values (99, 1) $q$,
  'an item that does not exist');
select pg_temp.refused($q$
  update public.path_item_progress set user_id = '00000000-0000-0000-0000-00000000000b' $q$,
  'moving a row to another user');
reset role;

-- updated_at follows every change, whatever the client sends.
update public.path_item_progress set updated_at = '2000-01-01' where path_node_item_id = 2;
select pg_temp.check(
  (select updated_at > '2001-01-01' from public.path_item_progress where path_node_item_id = 2),
  'updated_at is set by the database');

-- Sara sees and changes none of Ali's rows.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000b');
select pg_temp.check((select count(*) from public.path_item_progress) = 0, 'another user sees nothing');
select pg_temp.no_rows($q$ update public.path_item_progress set done_count = 0 $q$,
  'another user updating');
select pg_temp.refused($q$ delete from public.path_item_progress $q$, 'deleting rows (no grant)');

-- Not activated: no writes, no reads.
select pg_temp.as_user('00000000-0000-0000-0000-00000000000c');
select pg_temp.refused($q$
  insert into public.path_item_progress (path_node_item_id, done_count) values (1, 1) $q$,
  'a not-activated user writing');
reset role;

-- Signed out: nothing at all.
set role anon;
select pg_temp.as_user(null);
select pg_temp.refused($q$ select * from public.path_item_progress $q$, 'signed-out read');
select pg_temp.refused($q$
  insert into public.path_item_progress (path_node_item_id, done_count) values (1, 1) $q$,
  'signed-out insert');
reset role;

-- Deleting a path item (admin) or the account deletes its progress.
select pg_temp.check((select count(*) from public.path_item_progress) = 2, 'two rows stored');
delete from public.path_node_item where id = 2;
select pg_temp.check((select count(*) from public.path_item_progress) = 1, 'item deletion cascades');
delete from auth.users where id = '00000000-0000-0000-0000-00000000000a';
select pg_temp.check((select count(*) from public.path_item_progress) = 0, 'account deletion cascades');
SQL

echo "── All path_item_progress checks passed"

#!/usr/bin/env bash
# Runs the database security tests against a local, throwaway Postgres that
# imitates Supabase's roles (anon, authenticated, service_role) and auth.uid().
#
#   PGHOST=127.0.0.1 PGPORT=5432 PGUSER=postgres supabase/tests/run.sh
#
# It creates (and drops) a database named buildbrief_rls_test.
set -euo pipefail
cd "$(dirname "$0")/../.."

DB=buildbrief_rls_test
psql -v ON_ERROR_STOP=1 -q -d postgres -c "drop database if exists $DB" -c "create database $DB"

psql -v ON_ERROR_STOP=1 -q -d "$DB" <<'SQL'
-- Just enough of Supabase for the migrations and policies to behave as in production.
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;
create schema auth;
create table auth.users (
  id uuid primary key,
  email text,
  raw_user_meta_data jsonb default '{}'::jsonb
);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claims', true)::json ->> 'sub', '')::uuid
$$;
grant usage on schema auth to anon, authenticated, service_role;
grant usage on schema public to anon, authenticated, service_role;
-- Supabase gives these roles table access by default; RLS policies do the rest.
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
SQL

for migration in supabase/migrations/*.sql; do
  psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$migration" > /dev/null
done

psql -v ON_ERROR_STOP=1 -q -d "$DB" -f supabase/tests/rls_billing_test.sql
psql -q -d postgres -c "drop database if exists $DB"

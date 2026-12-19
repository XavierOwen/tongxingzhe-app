-- Only for a disposable synthetic PostgreSQL 16 database.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/direct_account_fk_counts_0254.sql
\set fixture_0164_definitions_only true
\ir 0164_management_report_frozen_periods.sql
\unset fixture_0164_definitions_only

\ir shared/legacy_publisher_catalog_0275.sql

CREATE TEMP VIEW schema_0275 AS
WITH relations AS (SELECT relation::oid AS id FROM history_relations_0275
  UNION ALL SELECT 'app_data.organization_memberships'::regclass)
SELECT
 (SELECT jsonb_agg(to_jsonb(a) ORDER BY attrelid,attnum) FROM pg_attribute a JOIN relations t ON t.id=a.attrelid) AS columns,
 (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.oid) FROM pg_constraint c JOIN relations t ON t.id=c.conrelid) AS constraints,
 (SELECT jsonb_agg(to_jsonb(tg) ORDER BY tg.oid) FROM pg_trigger tg JOIN relations t ON t.id=tg.tgrelid) AS triggers,
 (SELECT jsonb_agg((to_jsonb(p)-'proargdefaults')||jsonb_build_object('arguments',pg_get_function_arguments(p.oid))
   ORDER BY p.oid) FROM pg_proc p WHERE p.pronamespace='app_private'::regnamespace
   AND (proname LIKE '%management%' OR proname LIKE '%snapshot%' OR proname IN (
     'protect_membership_history_v1','finalize_organization_purge_v1'))) AS routines;
CREATE TEMP TABLE schema_before_0275 AS TABLE schema_0275;

\if :{?check_0226_legacy_publisher}
CREATE TEMP TABLE scope_0275 AS TABLE public.fixture_0275_scope;
CREATE TEMP TABLE releases_0275 AS TABLE public.fixture_0275_releases;
CREATE TEMP TABLE replacements_0275 AS TABLE public.fixture_0275_replacements;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0275_before)
  THEN RAISE EXCEPTION '0275 upgrade changed old report history'; END IF;
END
$upgrade$;
\else
\ir shared/legacy_publisher_seed_0275.sql
\if :{?seed_0226_legacy_publisher}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0275 requires 0226 before upgrade'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0275_scope AS TABLE scope_0275;
CREATE TABLE public.fixture_0275_releases AS TABLE releases_0275;
CREATE TABLE public.fixture_0275_replacements AS TABLE replacements_0275;
CREATE TABLE public.fixture_0275_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

CREATE TEMP TABLE reports_before_expiry_0275 AS
SELECT key,value FROM jsonb_each(pg_temp.fixture_database_state()) WHERE key LIKE 'app_private.management_%';
SELECT app_private.request_account_deletion_v1(actor_id,cycle) FROM scope_0275;
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id=(SELECT cycle FROM scope_0275);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM scope_0275);
SET LOCAL session_replication_role=origin;
SELECT app_private.expire_due_account_workspace_and_memberships_v1(actor_id,cycle) FROM scope_0275;
SET CONSTRAINTS ALL IMMEDIATE;
DO $expiry$
BEGIN
  IF EXISTS (TABLE reports_before_expiry_0275 EXCEPT SELECT key,value FROM jsonb_each(pg_temp.fixture_database_state())
    WHERE key LIKE 'app_private.management_%')
  THEN RAISE EXCEPTION '0275 expiry changed released reports or replacements'; END IF;
END
$expiry$;
CREATE TEMP TABLE facts_before_0275 AS SELECT pg_temp.fixture_database_state() AS state;

\ir shared/legacy_publisher_transition_0275.sql
\ir shared/legacy_publisher_proof_0275.sql
\ir shared/legacy_publisher_read_replay_0275.sql
\ir shared/legacy_publisher_purge_0275.sql
ROLLBACK TO transition_0275;
DO $rollback$
BEGIN
  IF EXISTS (TABLE schema_before_0275 EXCEPT TABLE schema_0275)
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM facts_before_0275)
  THEN RAISE EXCEPTION '0275 failed to restore candidate schema and history'; END IF;
END
$rollback$;
ROLLBACK;

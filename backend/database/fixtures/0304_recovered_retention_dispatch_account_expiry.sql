-- Synthetic PG16 only. The optional seed commits in a disposable 0226 database.
\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/mixed_reuse_observations_0290.sql
\ir shared/partial_dispatch_retry_0300.sql

\if :{?check_0226_recovered_dispatch}
CREATE TEMP TABLE scope_0280 AS TABLE public.fixture_0304_scope;
CREATE TEMP TABLE merges_0280 AS TABLE public.fixture_0304_merges;
CREATE TEMP TABLE dispatch_0280 AS TABLE public.fixture_0304_dispatch;
CREATE TEMP TABLE pending_0280 AS TABLE public.fixture_0304_pending;
CREATE TEMP TABLE targets_0280 AS TABLE public.fixture_0304_targets;
CREATE TEMP TABLE contacts_0280 AS TABLE public.fixture_0304_contacts;
CREATE TEMP TABLE end_manifest_0280 AS TABLE public.fixture_0304_manifests;
CREATE TEMP TABLE dispatch_evidence_0300 AS TABLE public.fixture_0304_evidence;
CREATE TEMP TABLE cycles_0304 AS TABLE public.fixture_0304_cycles;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0304_before)
  THEN RAISE EXCEPTION '0304 upgrade changed recovered cycles or genuine dispatch history'; END IF;
END
$upgrade$;
\else
\ir shared/partial_dispatch_seed_0300.sql
\ir shared/recovered_dispatch_seed_0304.sql
\if :{?seed_0226_recovered_dispatch}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0304 requires an actual 0226 seed database'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0304_scope AS TABLE scope_0280;
CREATE TABLE public.fixture_0304_merges AS TABLE merges_0280;
CREATE TABLE public.fixture_0304_dispatch AS TABLE dispatch_0280;
CREATE TABLE public.fixture_0304_pending AS TABLE pending_0280;
CREATE TABLE public.fixture_0304_targets AS TABLE targets_0280;
CREATE TABLE public.fixture_0304_contacts AS TABLE contacts_0280;
CREATE TABLE public.fixture_0304_manifests AS TABLE end_manifest_0280;
CREATE TABLE public.fixture_0304_evidence AS TABLE dispatch_evidence_0300;
CREATE TABLE public.fixture_0304_cycles AS TABLE cycles_0304;
CREATE TABLE public.fixture_0304_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

SET CONSTRAINTS ALL IMMEDIATE;
CREATE TEMP TABLE facts_before_0304 AS
SELECT pg_temp.fixture_database_state() AS state,pg_temp.row_versions_0290() AS versions;
CREATE TEMP VIEW functions_0304 AS
SELECT p.oid,pg_get_functiondef(p.oid) AS definition,p.proowner,p.proacl
FROM pg_proc p WHERE p.oid IN (
  'app_private.reject_personal_target_merge_history_mutation_v1()'::regprocedure,
  'app_data.reject_promotion_target_audit_mutation()'::regprocedure,
  'app_private.purge_due_personal_workspace_v1(uuid,uuid)'::regprocedure,
  'app_private.expire_due_account_workspace_and_memberships_v1(uuid,uuid)'::regprocedure
);
CREATE TEMP TABLE functions_before_0304 AS TABLE functions_0304;

\ir shared/recovered_dispatch_proof_0304.sql
ROLLBACK;

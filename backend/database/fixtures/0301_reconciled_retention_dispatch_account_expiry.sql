-- Synthetic PG16 only. The optional seed commits in a disposable 0226 database.
\set ON_ERROR_STOP on
\ir shared/database_state.sql
\ir shared/direct_account_fk_counts_0254.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?check_0226_reconciled_dispatch}
CREATE TEMP TABLE scope_0280 AS TABLE public.fixture_0301_scope;
CREATE TEMP TABLE merges_0280 AS TABLE public.fixture_0301_merges;
CREATE TEMP TABLE dispatch_0280 AS TABLE public.fixture_0301_dispatch;
CREATE TEMP TABLE pending_0280 AS TABLE public.fixture_0301_pending;
CREATE TEMP TABLE targets_0280 AS TABLE public.fixture_0301_targets;
CREATE TEMP TABLE contacts_0280 AS TABLE public.fixture_0301_contacts;
CREATE TEMP TABLE end_manifest_0280 AS TABLE public.fixture_0301_manifests;
CREATE TEMP TABLE dispatch_evidence_0300 AS TABLE public.fixture_0301_evidence;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0301_before)
  THEN RAISE EXCEPTION '0301 upgrade changed the original mixed dispatch history'; END IF;
END
$upgrade$;
\else
\ir shared/partial_dispatch_seed_0300.sql
\if :{?seed_0226_reconciled_dispatch}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0301 requires an actual 0226 seed database'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0301_scope AS TABLE scope_0280;
CREATE TABLE public.fixture_0301_merges AS TABLE merges_0280;
CREATE TABLE public.fixture_0301_dispatch AS TABLE dispatch_0280;
CREATE TABLE public.fixture_0301_pending AS TABLE pending_0280;
CREATE TABLE public.fixture_0301_targets AS TABLE targets_0280;
CREATE TABLE public.fixture_0301_contacts AS TABLE contacts_0280;
CREATE TABLE public.fixture_0301_manifests AS TABLE end_manifest_0280;
CREATE TABLE public.fixture_0301_evidence AS TABLE dispatch_evidence_0300;
CREATE TABLE public.fixture_0301_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

\ir shared/mixed_reuse_observations_0290.sql
\ir shared/partial_dispatch_retry_0300.sql
SET CONSTRAINTS ALL IMMEDIATE;
CREATE TEMP TABLE facts_before_0301 AS
SELECT pg_temp.fixture_database_state() AS state,pg_temp.row_versions_0290() AS versions;
CREATE TEMP VIEW functions_0301 AS
SELECT p.oid,p.oid::regprocedure::text AS name,pg_get_functiondef(p.oid) AS definition,p.proowner,p.proacl
FROM pg_proc p WHERE p.oid IN (
  'app_private.reject_personal_target_merge_history_mutation_v1()'::regprocedure,
  'app_data.reject_promotion_target_audit_mutation()'::regprocedure,
  'app_private.purge_due_personal_workspace_v1(uuid,uuid)'::regprocedure,
  'app_private.expire_due_account_workspace_and_memberships_v1(uuid,uuid)'::regprocedure
);
CREATE TEMP TABLE functions_before_0301 AS TABLE functions_0301;

SAVEPOINT candidate_0301;
\ir shared/terminal_merge_sources_0280.sql
-- Reuse the existing guarded deletion sequence. Record its exact strict body.
\set combined_personal_0285 true
\ir shared/terminal_merge_clearance_0280.sql
\unset combined_personal_0285

CREATE TEMP TABLE strict_clearance_0301 AS
SELECT pg_get_functiondef('pg_temp.clear_terminal_merge_0280(uuid,uuid[],uuid[])'::regprocedure) AS definition;
\ir shared/reconciled_dispatch_clearance_0301.sql
\ir shared/reconciled_dispatch_proof_0301.sql
ROLLBACK TO candidate_0301;

DO $rollback$
BEGIN
  IF EXISTS (TABLE functions_before_0301 EXCEPT TABLE functions_0301)
    OR (SELECT state FROM facts_before_0301) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR (SELECT versions FROM facts_before_0301) IS DISTINCT FROM pg_temp.row_versions_0290()
    OR to_regclass('pg_temp.merge_clearance_keys_0280') IS NOT NULL
    OR to_regclass('pg_temp.dispatch_closure_0301') IS NOT NULL
    OR to_regprocedure('pg_temp.clear_terminal_merge_0280(uuid,uuid[],uuid[])') IS NOT NULL
  THEN RAISE EXCEPTION '0301 candidate state, row versions or structure did not roll back'; END IF;
END
$rollback$;
ROLLBACK;

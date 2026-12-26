-- Synthetic PG16 only. The optional seed commits in a disposable 0226 database.
\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?check_0226_partial_dispatch}
CREATE TEMP TABLE scope_0280 AS TABLE public.fixture_0300_scope;
CREATE TEMP TABLE merges_0280 AS TABLE public.fixture_0300_merges;
CREATE TEMP TABLE dispatch_0280 AS TABLE public.fixture_0300_dispatch;
CREATE TEMP TABLE pending_0280 AS TABLE public.fixture_0300_pending;
CREATE TEMP TABLE targets_0280 AS TABLE public.fixture_0300_targets;
CREATE TEMP TABLE contacts_0280 AS TABLE public.fixture_0300_contacts;
CREATE TEMP TABLE end_manifest_0280 AS TABLE public.fixture_0300_manifests;
CREATE TEMP TABLE dispatch_evidence_0300 AS TABLE public.fixture_0300_evidence;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0300_before)
  THEN RAISE EXCEPTION '0300 upgrade changed the original mixed dispatch history'; END IF;
END
$upgrade$;
\else
\ir shared/partial_dispatch_seed_0300.sql
\if :{?seed_0226_partial_dispatch}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0300 requires an actual 0226 seed database'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0300_scope AS TABLE scope_0280;
CREATE TABLE public.fixture_0300_merges AS TABLE merges_0280;
CREATE TABLE public.fixture_0300_dispatch AS TABLE dispatch_0280;
CREATE TABLE public.fixture_0300_pending AS TABLE pending_0280;
CREATE TABLE public.fixture_0300_targets AS TABLE targets_0280;
CREATE TABLE public.fixture_0300_contacts AS TABLE contacts_0280;
CREATE TABLE public.fixture_0300_manifests AS TABLE end_manifest_0280;
CREATE TABLE public.fixture_0300_evidence AS TABLE dispatch_evidence_0300;
CREATE TABLE public.fixture_0300_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

\ir shared/mixed_reuse_observations_0290.sql
\ir shared/partial_dispatch_retry_0300.sql
SET CONSTRAINTS ALL IMMEDIATE;
CREATE TEMP TABLE facts_before_0300 AS
SELECT pg_temp.fixture_database_state() AS state,pg_temp.row_versions_0290() AS versions;
CREATE TEMP VIEW functions_0300 AS
SELECT p.oid,pg_get_functiondef(p.oid) AS definition,p.proowner,p.proacl
FROM pg_proc p WHERE p.oid IN (
  'app_private.reject_personal_target_merge_history_mutation_v1()'::regprocedure,
  'app_data.reject_promotion_target_audit_mutation()'::regprocedure,
  'app_private.purge_due_personal_workspace_v1(uuid,uuid)'::regprocedure,
  'app_private.expire_due_account_workspace_and_memberships_v1(uuid,uuid)'::regprocedure
);
CREATE TEMP TABLE functions_before_0300 AS TABLE functions_0300;

SAVEPOINT candidate_0300;
\ir shared/terminal_merge_sources_0280.sql
-- Load the existing strict candidate while leaving the actual 0227 path intact.
\set combined_personal_0285 true
\ir shared/terminal_merge_clearance_0280.sql
\unset combined_personal_0285

CREATE FUNCTION pg_temp.assert_expiry_refused_0300(expected_candidate text) RETURNS void
LANGUAGE plpgsql AS $assert$
DECLARE
  a record;
  original_state jsonb;
  original_versions jsonb;
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  original_state:=pg_temp.fixture_database_state();
  original_versions:=pg_temp.row_versions_0290();
  BEGIN
    PERFORM pg_temp.clear_terminal_merge_0280(a.app_user_id,ARRAY[a.workspace_id],ARRAY[a.project_id]);
    RAISE EXCEPTION '0300 strict candidate accepted the mixed dispatch history';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>expected_candidate THEN RAISE; END IF;
  END;
  IF original_state IS DISTINCT FROM pg_temp.fixture_database_state()
    OR original_versions IS DISTINCT FROM pg_temp.row_versions_0290()
    OR EXISTS (TABLE merge_clearance_keys_0280)
  THEN RAISE EXCEPTION '0300 strict candidate rejection left changes'; END IF;

  PERFORM app_private.request_account_deletion_v1(a.app_user_id,a.cycle);
  SET LOCAL session_replication_role=replica;
  UPDATE app_private.account_deletion_current
  SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
  WHERE deletion_request_id=a.cycle;
  UPDATE app_private.account_deletion_request_claims
  SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
  WHERE request_id=a.cycle;
  SET LOCAL session_replication_role=origin;
  original_state:=pg_temp.fixture_database_state();
  original_versions:=pg_temp.row_versions_0290();
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0300 actual account expiry accepted the mixed dispatch history';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'personal workspace dependencies remain' THEN RAISE; END IF;
  END;
  IF original_state IS DISTINCT FROM pg_temp.fixture_database_state()
    OR original_versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0300 actual expiry rejection left changes'; END IF;
END
$assert$;

SAVEPOINT initial_expiry_0300;
SELECT pg_temp.assert_expiry_refused_0300('0280 open merge generation requires an expiry policy');
ROLLBACK TO initial_expiry_0300;

SELECT pg_temp.retry_partial_dispatch_0300();
DO $recovered$
BEGIN
  IF EXISTS (
      SELECT FROM merges_0280 m
      LEFT JOIN generation_proofs_0280 g USING(generation_id)
      LEFT JOIN activation_proofs_0280 a USING(generation_id)
      WHERE m.label IN ('due','control') AND (g.valid_source IS NOT TRUE OR a.valid_source IS NOT TRUE))
    OR EXISTS (
      SELECT FROM pending_0280 p LEFT JOIN terminal_pending_0280 t USING(pending_fact_id)
      WHERE p.label IN ('due','control') AND t.valid_source IS NOT TRUE)
    OR EXISTS (
      SELECT FROM targets_0280 x JOIN app_data.promotion_targets t ON t.promotion_target_id=x.target_id
      WHERE x.label IN ('due','control') AND t.status<>'anonymized')
  THEN RAISE EXCEPTION '0300 retry did not leave independently verifiable terminal facts'; END IF;
END
$recovered$;

-- All scoped targets now ended. The old mixed parent remains a valid native
-- receipt, but the strict account-expiry candidate requires every unit to expire.
SELECT pg_temp.assert_expiry_refused_0300('0280 inconsistent dispatch source');

DO $control$
DECLARE
  b record;
  original record;
  receipt record;
  replay jsonb;
  before_state jsonb:=pg_temp.fixture_database_state();
  before_versions jsonb:=pg_temp.row_versions_0290();
BEGIN
  SELECT * INTO STRICT b FROM scope_0280 WHERE label='control';
  SELECT * INTO STRICT original FROM dispatch_evidence_0300 WHERE label='control' AND phase='initial';
  SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO replay
  FROM app_private.dispatch_assigned_personal_target_expiry_v1(b.app_user_id,b.workspace_id,b.project_id,original.request_id) d;
  SELECT * INTO STRICT receipt FROM pg_temp.dispatch_snapshot_0300(b.app_user_id,original.request_id);
  IF replay IS DISTINCT FROM original.result
    OR (receipt.parent_row,receipt.units) IS DISTINCT FROM (original.parent_row,original.units)
    OR before_state IS DISTINCT FROM pg_temp.fixture_database_state()
    OR before_versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0300 independent same-request control changed'; END IF;
END
$control$;

ROLLBACK TO candidate_0300;
DO $rollback$
BEGIN
  IF EXISTS (TABLE functions_before_0300 EXCEPT TABLE functions_0300)
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM facts_before_0300)
    OR pg_temp.row_versions_0290() IS DISTINCT FROM (SELECT versions FROM facts_before_0300)
    OR to_regclass('pg_temp.merge_clearance_keys_0280') IS NOT NULL
  THEN RAISE EXCEPTION '0300 trial failed to restore app data and candidate structure'; END IF;
END
$rollback$;
ROLLBACK;

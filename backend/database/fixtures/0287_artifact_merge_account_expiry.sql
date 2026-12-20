-- Only a disposable PostgreSQL 16 synthetic database may run this fixture.
\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/direct_account_fk_counts_0254.sql

\if :{?check_0226_artifact_merge}
CREATE TEMP TABLE scope_0287 AS TABLE public.fixture_0287_scope;
CREATE TEMP TABLE import_0287 AS TABLE public.fixture_0287_import;
CREATE TEMP TABLE stale_import_0287 AS TABLE public.fixture_0287_stale_import;
CREATE TEMP TABLE abandoned_0287 AS TABLE public.fixture_0287_abandoned;
CREATE TEMP TABLE pair_0287 AS TABLE public.fixture_0287_pair;
CREATE TEMP TABLE exports_0287 AS TABLE public.fixture_0287_exports;
CREATE TEMP TABLE merges_0287 AS TABLE public.fixture_0287_merges;
CREATE TEMP TABLE dispatch_0287 AS TABLE public.fixture_0287_dispatch;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0287_before)
  THEN RAISE EXCEPTION '0287 upgrade changed real personal artifact history'; END IF;
END
$upgrade$;
\else
\ir shared/artifact_merge_seed_0287.sql
\if :{?seed_0226_artifact_merge}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0287 requires 0226 before upgrade'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0287_scope AS TABLE scope_0287;
CREATE TABLE public.fixture_0287_import AS TABLE import_0287;
CREATE TABLE public.fixture_0287_stale_import AS TABLE stale_import_0287;
CREATE TABLE public.fixture_0287_abandoned AS TABLE abandoned_0287;
CREATE TABLE public.fixture_0287_pair AS TABLE pair_0287;
CREATE TABLE public.fixture_0287_exports AS TABLE exports_0287;
CREATE TABLE public.fixture_0287_merges AS TABLE merges_0287;
CREATE TABLE public.fixture_0287_dispatch AS TABLE dispatch_0287;
CREATE TABLE public.fixture_0287_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

CREATE TEMP VIEW schema_0287 AS
SELECT jsonb_agg(to_jsonb(p) ORDER BY p.oid) AS routines FROM pg_proc p WHERE p.oid IN (
  'app_private.reject_personal_target_csv_import_mutation_v1()'::regprocedure,
  'app_private.reject_personal_target_pii_export_mutation_v1()'::regprocedure,
  'app_data.reject_promotion_target_audit_mutation()'::regprocedure,
  'app_private.cleanup_personal_target_pair_preview_receipts_v1()'::regprocedure,
  'app_private.reject_personal_target_merge_history_mutation_v1()'::regprocedure,
  'app_private.personal_target_expiry_dispatch_receipt_valid_v1(uuid,uuid)'::regprocedure,
  'app_private.purge_due_personal_workspace_v1(uuid,uuid)'::regprocedure,
  'app_private.expire_due_account_workspace_and_memberships_v1(uuid,uuid)'::regprocedure);
CREATE TEMP TABLE schema_before_0287 AS TABLE schema_0287;

-- Age the synthetic personal history coherently before testing the due
-- cycle. The other account's real preview remains within its validity window.
SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM scope_0287 WHERE label='due';
CREATE FUNCTION pg_temp.age_artifacts_0287(scope_actor uuid,scope_workspace uuid,elapsed interval)
RETURNS void LANGUAGE plpgsql AS $age$
BEGIN
  UPDATE app_data.promotion_target_assignments SET assigned_at=assigned_at-elapsed WHERE app_user_id=scope_actor;
  UPDATE app_data.promotion_target_access_events SET occurred_at=occurred_at-elapsed WHERE workspace_id=scope_workspace AND action IN ('viewed','created');
  UPDATE app_private.personal_target_csv_import_previews SET previewed_at_utc=previewed_at_utc-elapsed,
    expires_at_utc=expires_at_utc-elapsed WHERE workspace_id=scope_workspace;
  UPDATE app_private.personal_target_csv_import_request_claims SET completed_at_utc=completed_at_utc-elapsed WHERE workspace_id=scope_workspace;
  UPDATE app_private.personal_target_csv_import_audit_events SET occurred_at_utc=occurred_at_utc-elapsed WHERE workspace_id=scope_workspace;
  UPDATE app_private.personal_target_pii_export_events SET authenticated_at_utc=authenticated_at_utc-elapsed,
    prepared_at_utc=prepared_at_utc-elapsed WHERE workspace_id=scope_workspace;
  UPDATE app_private.personal_target_pair_preview_receipts SET previewed_at_utc=previewed_at_utc-elapsed,expires_at_utc=expires_at_utc-elapsed,
    first_retention_due_at_utc=first_retention_due_at_utc-elapsed,second_retention_due_at_utc=second_retention_due_at_utc-elapsed,
    merge_deadline_at_utc=merge_deadline_at_utc-elapsed WHERE workspace_id=scope_workspace;
  UPDATE app_private.personal_target_pair_preview_audit_events SET occurred_at_utc=occurred_at_utc-elapsed WHERE workspace_id=scope_workspace;
  UPDATE app_private.personal_target_merge_generations_v1 SET activated_at_utc=activated_at_utc-elapsed WHERE created_by_app_user_id=scope_actor;
  UPDATE app_private.personal_target_merge_activation_requests_v1 SET activated_at_utc=activated_at_utc-elapsed WHERE actor_app_user_id=scope_actor;
  UPDATE app_private.personal_target_merge_activation_audit_v1 SET occurred_at_utc=occurred_at_utc-elapsed WHERE actor_app_user_id=scope_actor;
END
$age$;
SET LOCAL session_replication_role=replica;
SELECT pg_temp.age_artifacts_0287(app_user_id,workspace_id,interval '721 hours') FROM scope_0287 WHERE label='due';
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id=(SELECT cycle FROM scope_0287 WHERE label='due');
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM scope_0287 WHERE label='due');
SET LOCAL session_replication_role=origin;
SET CONSTRAINTS ALL IMMEDIATE;

\ir shared/personal_artifact_sources_0278.sql
\ir shared/terminal_merge_sources_0280.sql
CREATE TEMP TABLE facts_before_0287 AS SELECT pg_temp.fixture_database_state() AS state;
\ir shared/artifact_merge_baseline_0287.sql
SAVEPOINT candidate_0287;
\set combined_artifact_merge_0287 true
\set combined_personal_0285 true
\ir shared/personal_artifact_clearance_0278.sql
\ir shared/terminal_merge_clearance_0280.sql
\unset combined_artifact_merge_0287
\unset combined_personal_0285
\ir shared/artifact_merge_clearance_0287.sql
\ir shared/artifact_merge_proof_0287.sql
ROLLBACK TO candidate_0287;
DO $rollback$
BEGIN
  IF EXISTS (TABLE schema_before_0287 EXCEPT TABLE schema_0287)
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM facts_before_0287)
  THEN RAISE EXCEPTION '0287 candidate clearance failed to roll back'; END IF;
END
$rollback$;
ROLLBACK;

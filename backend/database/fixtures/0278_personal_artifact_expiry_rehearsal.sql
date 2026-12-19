-- Only a disposable PostgreSQL 16 synthetic database may run this fixture.
\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/direct_account_fk_counts_0254.sql

\if :{?check_0226_personal_artifacts}
CREATE TEMP TABLE scope_0278 AS TABLE public.fixture_0278_scope;
CREATE TEMP TABLE import_0278 AS TABLE public.fixture_0278_import;
CREATE TEMP TABLE stale_import_0278 AS TABLE public.fixture_0278_stale_import;
CREATE TEMP TABLE abandoned_0278 AS TABLE public.fixture_0278_abandoned;
CREATE TEMP TABLE pair_0278 AS TABLE public.fixture_0278_pair;
CREATE TEMP TABLE exports_0278 AS TABLE public.fixture_0278_exports;
CREATE TEMP TABLE ended_0278 AS TABLE public.fixture_0278_ended;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0278_before)
  THEN RAISE EXCEPTION '0278 upgrade changed real personal artifact history'; END IF;
END
$upgrade$;
\else
\ir shared/personal_artifact_seed_0278.sql
\if :{?seed_0226_personal_artifacts}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0278 requires 0226 before upgrade'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0278_scope AS TABLE scope_0278;
CREATE TABLE public.fixture_0278_import AS TABLE import_0278;
CREATE TABLE public.fixture_0278_stale_import AS TABLE stale_import_0278;
CREATE TABLE public.fixture_0278_abandoned AS TABLE abandoned_0278;
CREATE TABLE public.fixture_0278_pair AS TABLE pair_0278;
CREATE TABLE public.fixture_0278_exports AS TABLE exports_0278;
CREATE TABLE public.fixture_0278_ended AS TABLE ended_0278;
CREATE TABLE public.fixture_0278_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

CREATE TEMP VIEW schema_0278 AS
SELECT jsonb_agg(to_jsonb(p) ORDER BY p.oid) AS routines FROM pg_proc p WHERE p.oid IN (
  'app_private.reject_personal_target_csv_import_mutation_v1()'::regprocedure,
  'app_private.reject_personal_target_pii_export_mutation_v1()'::regprocedure,
  'app_data.reject_promotion_target_audit_mutation()'::regprocedure,
  'app_private.cleanup_personal_target_pair_preview_receipts_v1()'::regprocedure,
  'app_private.purge_due_personal_workspace_v1(uuid,uuid)'::regprocedure,
  'app_private.expire_due_account_workspace_and_memberships_v1(uuid,uuid)'::regprocedure);
CREATE TEMP TABLE schema_before_0278 AS TABLE schema_0278;

-- Age the synthetic personal history coherently before testing the due
-- cycle. The other account's real preview remains within its validity window.
SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM scope_0278 WHERE label='due';
CREATE FUNCTION pg_temp.age_artifacts_0278(scope_actor uuid,scope_workspace uuid,elapsed interval)
RETURNS void LANGUAGE plpgsql AS $age$
BEGIN
  UPDATE app_data.promotion_targets SET created_at=created_at-elapsed WHERE workspace_id=scope_workspace;
  UPDATE app_data.promotion_target_assignments SET assigned_at=assigned_at-elapsed,ended_at=ended_at-elapsed WHERE app_user_id=scope_actor;
  UPDATE app_data.promotion_target_access_events SET occurred_at=occurred_at-elapsed WHERE workspace_id=scope_workspace;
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
  UPDATE app_private.personal_target_assignment_end_events_v1 SET ended_at_utc=ended_at_utc-elapsed WHERE workspace_id=scope_workspace;
END
$age$;
SET LOCAL session_replication_role=replica;
SELECT pg_temp.age_artifacts_0278(app_user_id,workspace_id,interval '721 hours') FROM scope_0278 WHERE label='due';
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id=(SELECT cycle FROM scope_0278 WHERE label='due');
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM scope_0278 WHERE label='due');
SET LOCAL session_replication_role=origin;
SET CONSTRAINTS ALL IMMEDIATE;

\ir shared/personal_artifact_sources_0278.sql
CREATE TEMP TABLE facts_before_0278 AS SELECT pg_temp.fixture_database_state() AS state;
\ir shared/personal_artifact_clearance_0278.sql
\ir shared/personal_artifact_proof_0278.sql
ROLLBACK TO candidate_0278;
DO $rollback$
BEGIN
  IF EXISTS (TABLE schema_before_0278 EXCEPT TABLE schema_0278)
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM facts_before_0278)
  THEN RAISE EXCEPTION '0278 candidate clearance failed to roll back'; END IF;
END
$rollback$;
ROLLBACK;

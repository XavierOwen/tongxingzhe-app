-- Only a disposable synthetic PostgreSQL 16 database may run this fixture.
\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/direct_account_fk_counts_0254.sql

\if :{?check_0226_terminal_merge}
CREATE TEMP TABLE scope_0280 AS TABLE public.fixture_0280_scope;
CREATE TEMP TABLE merges_0280 AS TABLE public.fixture_0280_merges;
CREATE TEMP TABLE dispatch_0280 AS TABLE public.fixture_0280_dispatch;
CREATE TEMP TABLE pending_0280 AS TABLE public.fixture_0280_pending;
CREATE TEMP TABLE targets_0280 AS TABLE public.fixture_0280_targets;
CREATE TEMP TABLE contacts_0280 AS TABLE public.fixture_0280_contacts;
CREATE TEMP TABLE end_manifest_0280 AS TABLE public.fixture_0280_manifests;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0280_before)
  THEN RAISE EXCEPTION '0280 upgrade changed real terminal or open merge history'; END IF;
END
$upgrade$;
\else
\ir shared/terminal_merge_seed_0280.sql
\if :{?seed_0226_terminal_merge}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0280 requires populated 0226'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0280_scope AS TABLE scope_0280;
CREATE TABLE public.fixture_0280_merges AS TABLE merges_0280;
CREATE TABLE public.fixture_0280_dispatch AS TABLE dispatch_0280;
CREATE TABLE public.fixture_0280_pending AS TABLE pending_0280;
CREATE TABLE public.fixture_0280_targets AS TABLE targets_0280;
CREATE TABLE public.fixture_0280_contacts AS TABLE contacts_0280;
CREATE TABLE public.fixture_0280_manifests AS TABLE end_manifest_0280;
CREATE TABLE public.fixture_0280_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

-- A's consumed previews are historically expired. Move only synthetic
-- preview/activation times together, preserving their receipt relations.
-- Actual merge expiry and all its operation receipts retain their times.
SET LOCAL session_replication_role=replica;
UPDATE app_data.promotion_target_access_events e SET occurred_at=e.occurred_at-interval '721 hours'
FROM app_private.personal_target_pair_preview_receipts p JOIN scope_0280 s ON s.app_user_id=p.actor_app_user_id
WHERE s.label='due' AND e.actor_app_user_id=p.actor_app_user_id AND e.workspace_id=p.workspace_id
  AND e.promotion_target_id IN (p.first_target_id,p.second_target_id) AND e.action='viewed' AND e.occurred_at=p.previewed_at_utc;
UPDATE app_private.personal_target_pair_preview_audit_events SET occurred_at_utc=occurred_at_utc-interval '721 hours'
WHERE actor_app_user_id=(SELECT app_user_id FROM scope_0280 WHERE label='due');
UPDATE app_private.personal_target_pair_preview_receipts
SET previewed_at_utc=previewed_at_utc-interval '721 hours',expires_at_utc=expires_at_utc-interval '721 hours',
  first_retention_due_at_utc=first_retention_due_at_utc-interval '721 hours',second_retention_due_at_utc=second_retention_due_at_utc-interval '721 hours',
  merge_deadline_at_utc=merge_deadline_at_utc-interval '721 hours'
WHERE actor_app_user_id=(SELECT app_user_id FROM scope_0280 WHERE label='due');
UPDATE app_private.personal_target_merge_generations_v1 SET activated_at_utc=activated_at_utc-interval '721 hours'
WHERE created_by_app_user_id=(SELECT app_user_id FROM scope_0280 WHERE label='due');
UPDATE app_private.personal_target_merge_activation_requests_v1 SET activated_at_utc=activated_at_utc-interval '721 hours'
WHERE actor_app_user_id=(SELECT app_user_id FROM scope_0280 WHERE label='due');
UPDATE app_private.personal_target_merge_activation_audit_v1 SET occurred_at_utc=occurred_at_utc-interval '721 hours'
WHERE actor_app_user_id=(SELECT app_user_id FROM scope_0280 WHERE label='due');
UPDATE app_data.promotion_target_assignments SET assigned_at=assigned_at-interval '721 hours'
WHERE app_user_id=(SELECT app_user_id FROM scope_0280 WHERE label='due');
SET LOCAL session_replication_role=origin;

SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM scope_0280 WHERE label IN ('due','open');
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id IN (SELECT cycle FROM scope_0280 WHERE label IN ('due','open'));
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id IN (SELECT cycle FROM scope_0280 WHERE label IN ('due','open'));
SET LOCAL session_replication_role=origin;
SET CONSTRAINTS ALL IMMEDIATE;

CREATE TEMP VIEW schema_0280 AS
SELECT jsonb_agg((to_jsonb(p)-'proargdefaults')||jsonb_build_object('arguments',pg_get_function_arguments(p.oid))
  ORDER BY p.oid) AS routines FROM pg_proc p WHERE p.oid IN (
  'app_private.reject_personal_target_merge_history_mutation_v1()'::regprocedure,
  'app_data.reject_promotion_target_audit_mutation()'::regprocedure,
  'app_private.purge_due_personal_workspace_v1(uuid,uuid)'::regprocedure,
  'app_private.purge_due_personal_contact_history_v1(uuid,uuid)'::regprocedure,
  'app_private.expire_due_account_workspace_and_memberships_v1(uuid,uuid)'::regprocedure,
  'app_private.personal_target_expiry_dispatch_receipt_valid_v1(uuid,uuid)'::regprocedure,
  'app_private.personal_target_merge_known_source_manifest_v1(uuid)'::regprocedure);
CREATE TEMP TABLE schema_before_0280 AS TABLE schema_0280;
CREATE TEMP TABLE facts_before_0280 AS SELECT pg_temp.fixture_database_state() AS state;

\ir shared/terminal_merge_sources_0280.sql
\ir shared/terminal_merge_clearance_0280.sql
\ir shared/terminal_merge_proof_0280.sql
ROLLBACK TO candidate_0280;
DO $rollback$
BEGIN
  IF EXISTS (TABLE schema_before_0280 EXCEPT TABLE schema_0280)
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM facts_before_0280)
  THEN RAISE EXCEPTION '0280 structural and factual rollback incomplete'; END IF;
END
$rollback$;
ROLLBACK;

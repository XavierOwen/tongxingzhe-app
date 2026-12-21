-- Only a disposable synthetic PG16 database. The optional 0226 seed commits.
\set ON_ERROR_STOP on
\set atomic_account_0288 true
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/direct_account_fk_counts_0254.sql
\ir shared/mixed_reuse_observations_0290.sql
\set fixture_0164_definitions_only true
\ir 0164_management_report_frozen_periods.sql
\unset fixture_0164_definitions_only
\ir shared/joint_report_role_catalog_0276.sql
\ir shared/followup_roles_catalog_0277.sql

\if :{?check_0226_atomic_artifact}
CREATE TEMP TABLE scope_0275 AS TABLE public.fixture_0298_scope;
CREATE TEMP TABLE releases_0275 AS TABLE public.fixture_0298_releases;
CREATE TEMP TABLE replacements_0275 AS TABLE public.fixture_0298_replacements;
CREATE TEMP TABLE week_requests_0276 AS TABLE public.fixture_0298_week;
CREATE TEMP TABLE config_requests_0276 AS TABLE public.fixture_0298_config;
CREATE TEMP TABLE actor_0226 AS TABLE public.fixture_0298_actor;
CREATE TEMP TABLE samples_0277 AS TABLE public.fixture_0298_followup;
CREATE TEMP TABLE personal_controls_0277 AS TABLE public.fixture_0298_personal;
CREATE TEMP TABLE contact_projects_0281 AS TABLE public.fixture_0298_contact_projects;
CREATE TEMP TABLE contacts_seed_0281 AS TABLE public.fixture_0298_contacts;
CREATE TEMP TABLE third_actor_0281 AS TABLE public.fixture_0298_third;
CREATE TEMP TABLE editor_controls_0281 AS TABLE public.fixture_0298_editors;
\ir shared/atomic_account_scope_0288.sql
CREATE TEMP TABLE scope_0298 AS TABLE public.fixture_0298_personal_scope;
CREATE TEMP TABLE imports_0298 AS TABLE public.fixture_0298_imports;
CREATE TEMP TABLE terminal_0298 AS TABLE public.fixture_0298_terminal;
CREATE TEMP TABLE pending_0298 AS TABLE public.fixture_0298_pending;
CREATE TEMP TABLE end_manifest_0298 AS TABLE public.fixture_0298_manifests;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0298_before)
  THEN RAISE EXCEPTION '0298 upgrade changed combined personal artifact and organization history'; END IF;
END
$upgrade$;
\else
\set seed_cross_family_0281 true
\if :{?seed_0226_atomic_artifact}
\set seed_0226_legacy_publisher true
\set seed_0226_joint_report_roles true
\endif
\ir shared/legacy_publisher_seed_0275.sql
\ir shared/joint_report_role_seed_0276.sql
\unset seed_cross_family_0281
\unset seed_0226_legacy_publisher
\unset seed_0226_joint_report_roles

-- Reuse precisely the same A and B and their two organizations for the
-- known follow-up role seed. Neither family creates its own membership.
CREATE TEMP TABLE actor_0226 AS SELECT actor_id AS app_user_id,owner_id AS other_id,org_id,other_org_id AS second_org_id,cycle FROM scope_0275;
CREATE TEMP TABLE projects_0226 AS
SELECT org_id AS organization_workspace_id,project_id FROM scope_0275
UNION ALL SELECT other_org_id,other_project_id FROM scope_0275;
CREATE TEMP TABLE context_0226 AS
SELECT w.workspace_id,p.project_id FROM app_data.workspaces w JOIN app_data.projects p USING(workspace_id)
JOIN actor_0226 a ON a.app_user_id=w.personal_owner_app_user_id WHERE w.workspace_kind='personal' AND p.is_personal_default;
CREATE TEMP TABLE other_context_0226 AS
SELECT w.workspace_id,p.project_id FROM app_data.workspaces w JOIN app_data.projects p USING(workspace_id)
JOIN actor_0226 a ON a.other_id=w.personal_owner_app_user_id WHERE w.workspace_kind='personal' AND p.is_personal_default;
\ir shared/followup_roles_data_0277.sql
-- Keep the synthetic follow-up defaults inside the same historical member
-- intervals even when the fixture ends memberships at transaction time.
SET LOCAL session_replication_role=replica;
UPDATE app_data.promotion_target_stage_aliases SET updated_at=now()-interval '45 minutes'
WHERE project_id IN (SELECT project_id FROM samples_0277);
UPDATE app_data.promotion_target_retention_policies SET updated_at=now()-interval '100 minutes'
WHERE workspace_id IN (SELECT workspace_id FROM samples_0277);
UPDATE app_data.promotion_target_retention_events SET occurred_at=now()-interval '50 minutes',
  review_due_at=now()-interval '50 minutes'+interval '30 days'
WHERE workspace_id IN (SELECT workspace_id FROM samples_0277) AND event_type='renewed';
SET LOCAL session_replication_role=origin;

\ir shared/atomic_account_seed_0288.sql
\ir shared/atomic_artifact_seed_0298.sql

\if :{?seed_0226_atomic_artifact}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0298 requires populated 0226'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0298_scope AS TABLE scope_0275;
CREATE TABLE public.fixture_0298_releases AS TABLE releases_0275;
CREATE TABLE public.fixture_0298_replacements AS TABLE replacements_0275;
CREATE TABLE public.fixture_0298_week AS TABLE week_requests_0276;
CREATE TABLE public.fixture_0298_config AS TABLE config_requests_0276;
CREATE TABLE public.fixture_0298_actor AS TABLE actor_0226;
CREATE TABLE public.fixture_0298_followup AS TABLE samples_0277;
CREATE TABLE public.fixture_0298_personal AS TABLE personal_controls_0277;
CREATE TABLE public.fixture_0298_contact_projects AS TABLE contact_projects_0281;
CREATE TABLE public.fixture_0298_contacts AS TABLE contacts_seed_0281;
CREATE TABLE public.fixture_0298_third AS TABLE third_actor_0281;
CREATE TABLE public.fixture_0298_editors AS TABLE editor_controls_0281;
CREATE TABLE public.fixture_0298_personal_scope AS TABLE scope_0298;
CREATE TABLE public.fixture_0298_imports AS TABLE imports_0298;
CREATE TABLE public.fixture_0298_terminal AS TABLE terminal_0298;
CREATE TABLE public.fixture_0298_pending AS TABLE pending_0298;
CREATE TABLE public.fixture_0298_manifests AS TABLE end_manifest_0298;
CREATE TABLE public.fixture_0298_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

CREATE TEMP VIEW schema_contact_0281 AS
WITH relations AS (SELECT unnest(ARRAY['app_data.contacts'::regclass,'app_data.contact_revisions'::regclass,'app_data.change_feed'::regclass])::oid AS id)
SELECT
  (SELECT jsonb_agg(to_jsonb(a) ORDER BY attrelid,attnum) FROM pg_attribute a JOIN relations r ON r.id=a.attrelid) AS columns,
  (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.oid) FROM pg_constraint c JOIN relations r ON r.id=c.conrelid) AS constraints,
  (SELECT jsonb_agg(to_jsonb(i) ORDER BY i.indexrelid) FROM pg_index i JOIN relations r ON r.id=i.indrelid) AS indexes,
  (SELECT jsonb_agg(to_jsonb(g) ORDER BY g.oid) FROM pg_trigger g JOIN relations r ON r.id=g.tgrelid) AS triggers,
  (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.oid) FROM pg_proc p
    WHERE p.pronamespace='app_private'::regnamespace AND p.proname LIKE 'build_management_%report_v1') AS routines;
CREATE TEMP TABLE schema_contact_before_0281 AS TABLE schema_contact_0281;

CREATE TEMP VIEW calculated_reports_0281 AS
SELECT x.label,x.workspace_id,x.project_id,
  app_private.execute_management_contact_session_report_v1(x.project_id,'contact_sessions_by_channel_two_periods',1,x.reporting_zone,x.cutoff) AS report
FROM contact_projects_0281 x;
CREATE TEMP TABLE calculated_before_0281 AS TABLE calculated_reports_0281;

\ir shared/followup_rows_0277.sql
CREATE TEMP TABLE followup_before_expiry_0281 AS
SELECT r.* FROM followup_rows_0277 r WHERE r.workspace_id IN (SELECT org_id FROM actor_0226 UNION ALL SELECT second_org_id FROM actor_0226);
CREATE TEMP TABLE reports_before_expiry_0281 AS
SELECT key,value FROM jsonb_each(pg_temp.fixture_database_state())
WHERE key LIKE 'app_private.management_%' OR key IN ('app_private.project_reporting_time_zone_versions','app_private.deidentified_location_anomaly_access_events');
\ir shared/atomic_artifact_native_0298.sql
SELECT app_private.request_account_deletion_v1(actor_id,cycle) FROM scope_0275;
SET LOCAL session_replication_role=replica;
SELECT pg_temp.age_personal_0298(app_user_id,workspace_id,interval '721 hours') FROM scope_0298 WHERE label='due';
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id=(SELECT cycle FROM scope_0275);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM scope_0275);
SET LOCAL session_replication_role=origin;
-- The same atomic fixture keeps 0227 unexecuted until both candidates
-- are installed. Personal artifact checks and clocks are added below.
SET CONSTRAINTS ALL IMMEDIATE;
CREATE TEMP TABLE facts_before_0281 AS SELECT pg_temp.fixture_database_state() AS state;
CREATE TEMP TABLE versions_before_0298 AS SELECT pg_temp.row_versions_0290() AS versions;

DO $baseline$
BEGIN
  IF EXISTS (TABLE followup_before_expiry_0281 EXCEPT TABLE followup_rows_0277)
    OR EXISTS (TABLE reports_before_expiry_0281 EXCEPT SELECT key,value FROM jsonb_each(pg_temp.fixture_database_state())
      WHERE key LIKE 'app_private.management_%' OR key IN ('app_private.project_reporting_time_zone_versions','app_private.deidentified_location_anomaly_access_events'))
    OR (SELECT count(*) FROM artifact_rows_0278 r JOIN scope_0298 s ON r.actor_id=s.app_user_id
      WHERE r.valid_source AND s.label='due' AND r.kind IN ('csv_preview','pair_receipt')
        AND (r.document->>'expires_at_utc')::timestamptz<=now())<>2
    OR (SELECT count(*) FROM terminal_0298 t JOIN activation_proofs_0280 a USING(generation_id) WHERE a.valid_source)<>2
  THEN RAISE EXCEPTION '0298 synthetic personal clock affected organization or source proof'; END IF;
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(actor_id,cycle) FROM scope_0275;
    RAISE EXCEPTION '0298 original 0227 ignored terminal personal artifacts';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'personal workspace dependencies remain' THEN RAISE; END IF;
  END;
  IF (SELECT state FROM facts_before_0281) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR (SELECT versions FROM versions_before_0298) IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0298 original refusal changed personal or organization data'; END IF;
END
$baseline$;

CREATE TEMP VIEW schema_0298 AS
SELECT (SELECT jsonb_agg((to_jsonb(p)-'proargdefaults')||jsonb_build_object('arguments',pg_get_function_arguments(p.oid)) ORDER BY p.oid)
        FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('app_data','app_private')) AS routines,
       (SELECT jsonb_agg(to_jsonb(t) ORDER BY t.oid) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid
        JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('app_data','app_private')) AS triggers;
CREATE TEMP TABLE schema_before_0298 AS TABLE schema_0298;

SAVEPOINT candidate_0281;
\ir shared/legacy_publisher_transition_0275.sql
\ir shared/joint_report_role_sources_0276.sql
\set shared_membership_0281 true
\ir shared/followup_roles_transition_0277.sql
\unset shared_membership_0281
\ir shared/author_transition_0232.sql
\ir shared/cross_family_transition_0281.sql
\ir shared/atomic_artifact_preflight_0298.sql
\ir shared/atomic_account_proof_0288.sql
\ir shared/atomic_artifact_success_0298.sql
\ir shared/cross_family_purge_0281.sql
DO $continuing$
DECLARE saved jsonb:=pg_temp.fixture_database_state(); versions jsonb:=pg_temp.row_versions_0290();
BEGIN
  PERFORM pg_temp.replay_personal_0298('control');
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
    OR (SELECT state FROM personal_control_before_0298) IS DISTINCT FROM pg_temp.personal_control_0298()
    OR EXISTS(TABLE completion_before_0298 EXCEPT TABLE completion_0288)
  THEN RAISE EXCEPTION '0298 independent organization finalization changed private history or completion receipts'; END IF;
END
$continuing$;
ROLLBACK TO candidate_0281;
DO $candidate_scope$
BEGIN
  IF to_regprocedure('pg_temp.expire_account_0288(uuid,uuid)') IS NOT NULL
    OR to_regclass('pg_temp.keys_0281') IS NOT NULL
    OR to_regclass('pg_temp.completion_0288') IS NOT NULL
    OR to_regclass('pg_temp.shared_artifact_0287') IS NOT NULL
    OR to_regclass('pg_temp.clearance_keys_0278') IS NOT NULL
    OR to_regclass('pg_temp.merge_clearance_keys_0280') IS NOT NULL
  THEN RAISE EXCEPTION '0298 temporary coordinator, proof or mapping survived candidate rollback'; END IF;
END
$candidate_scope$;
DO $rollback$
BEGIN
  IF EXISTS (TABLE schema_before_0276 EXCEPT TABLE schema_0276)
    OR EXISTS (TABLE schema_before_0277 EXCEPT TABLE schema_0277)
    OR EXISTS (TABLE schema_contact_before_0281 EXCEPT TABLE schema_contact_0281)
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM facts_before_0281)
    OR (SELECT versions FROM versions_before_0298) IS DISTINCT FROM pg_temp.row_versions_0290()
    OR EXISTS(TABLE schema_before_0298 EXCEPT TABLE schema_0298)
  THEN RAISE EXCEPTION '0298 failed to restore all representations and historical facts'; END IF;
END
$rollback$;
ROLLBACK;
\unset atomic_account_0288

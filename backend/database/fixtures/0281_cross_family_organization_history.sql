-- Only a disposable synthetic PG16 database. The optional 0226 seed commits.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/direct_account_fk_counts_0254.sql
\set fixture_0164_definitions_only true
\ir 0164_management_report_frozen_periods.sql
\unset fixture_0164_definitions_only
\ir shared/joint_report_role_catalog_0276.sql
\ir shared/followup_roles_catalog_0277.sql

\if :{?check_0226_cross_family}
CREATE TEMP TABLE scope_0275 AS TABLE public.fixture_0281_scope;
CREATE TEMP TABLE releases_0275 AS TABLE public.fixture_0281_releases;
CREATE TEMP TABLE replacements_0275 AS TABLE public.fixture_0281_replacements;
CREATE TEMP TABLE week_requests_0276 AS TABLE public.fixture_0281_week;
CREATE TEMP TABLE config_requests_0276 AS TABLE public.fixture_0281_config;
CREATE TEMP TABLE actor_0226 AS TABLE public.fixture_0281_actor;
CREATE TEMP TABLE samples_0277 AS TABLE public.fixture_0281_followup;
CREATE TEMP TABLE personal_controls_0277 AS TABLE public.fixture_0281_personal;
CREATE TEMP TABLE contact_projects_0281 AS TABLE public.fixture_0281_contact_projects;
CREATE TEMP TABLE contacts_seed_0281 AS TABLE public.fixture_0281_contacts;
CREATE TEMP TABLE third_actor_0281 AS TABLE public.fixture_0281_third;
CREATE TEMP TABLE editor_controls_0281 AS TABLE public.fixture_0281_editors;
\if :{?atomic_account_0288}
\ir shared/atomic_account_scope_0288.sql
\endif
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0281_before)
  THEN RAISE EXCEPTION '0281 upgrade changed combined old history'; END IF;
END
$upgrade$;
\else
\set seed_cross_family_0281 true
\if :{?seed_0226_cross_family}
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

\if :{?atomic_account_0288}
\ir shared/atomic_account_seed_0288.sql
\endif

\if :{?seed_0226_cross_family}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0281 requires populated 0226'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0281_scope AS TABLE scope_0275;
CREATE TABLE public.fixture_0281_releases AS TABLE releases_0275;
CREATE TABLE public.fixture_0281_replacements AS TABLE replacements_0275;
CREATE TABLE public.fixture_0281_week AS TABLE week_requests_0276;
CREATE TABLE public.fixture_0281_config AS TABLE config_requests_0276;
CREATE TABLE public.fixture_0281_actor AS TABLE actor_0226;
CREATE TABLE public.fixture_0281_followup AS TABLE samples_0277;
CREATE TABLE public.fixture_0281_personal AS TABLE personal_controls_0277;
CREATE TABLE public.fixture_0281_contact_projects AS TABLE contact_projects_0281;
CREATE TABLE public.fixture_0281_contacts AS TABLE contacts_seed_0281;
CREATE TABLE public.fixture_0281_third AS TABLE third_actor_0281;
CREATE TABLE public.fixture_0281_editors AS TABLE editor_controls_0281;
CREATE TABLE public.fixture_0281_before AS SELECT pg_temp.fixture_database_state() AS state;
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
SELECT app_private.request_account_deletion_v1(actor_id,cycle) FROM scope_0275;
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id=(SELECT cycle FROM scope_0275);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM scope_0275);
SET LOCAL session_replication_role=origin;
\if :{?atomic_account_0288}
\else
SELECT app_private.expire_due_account_workspace_and_memberships_v1(actor_id,cycle) FROM scope_0275;
SET CONSTRAINTS ALL IMMEDIATE;
DO $expiry$
BEGIN
  IF EXISTS (TABLE followup_before_expiry_0281 EXCEPT TABLE followup_rows_0277)
    OR EXISTS (TABLE reports_before_expiry_0281 EXCEPT SELECT key,value FROM jsonb_each(pg_temp.fixture_database_state())
      WHERE key LIKE 'app_private.management_%' OR key IN ('app_private.project_reporting_time_zone_versions','app_private.deidentified_location_anomaly_access_events'))
    OR EXISTS (TABLE calculated_before_0281 EXCEPT TABLE calculated_reports_0281)
  THEN RAISE EXCEPTION '0281 real expiry changed organization data'; END IF;
END
$expiry$;
\endif
CREATE TEMP TABLE facts_before_0281 AS SELECT pg_temp.fixture_database_state() AS state;

SAVEPOINT candidate_0281;
\ir shared/legacy_publisher_transition_0275.sql
\ir shared/joint_report_role_sources_0276.sql
\set shared_membership_0281 true
\ir shared/followup_roles_transition_0277.sql
\unset shared_membership_0281
\ir shared/author_transition_0232.sql
\ir shared/cross_family_transition_0281.sql
\if :{?atomic_account_0288}
\ir shared/atomic_account_proof_0288.sql
\else
\ir shared/cross_family_proof_0281.sql
\endif
\ir shared/cross_family_purge_0281.sql
ROLLBACK TO candidate_0281;
\if :{?atomic_account_0288}
DO $candidate_scope$
BEGIN
  IF to_regprocedure('pg_temp.expire_account_0288(uuid,uuid)') IS NOT NULL
    OR to_regclass('pg_temp.keys_0281') IS NOT NULL
    OR to_regclass('pg_temp.completion_0288') IS NOT NULL
  THEN RAISE EXCEPTION '0288 temporary coordinator or mapping survived candidate rollback'; END IF;
END
$candidate_scope$;
\endif
DO $rollback$
BEGIN
  IF EXISTS (TABLE schema_before_0276 EXCEPT TABLE schema_0276)
    OR EXISTS (TABLE schema_before_0277 EXCEPT TABLE schema_0277)
    OR EXISTS (TABLE schema_contact_before_0281 EXCEPT TABLE schema_contact_0281)
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM facts_before_0281)
  THEN RAISE EXCEPTION '0281 failed to restore all representations and historical facts'; END IF;
END
$rollback$;
ROLLBACK;

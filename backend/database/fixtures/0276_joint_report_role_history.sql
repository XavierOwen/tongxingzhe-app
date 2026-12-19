-- Only the optional populated 0226 synthetic seed commits.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/direct_account_fk_counts_0254.sql
\set fixture_0164_definitions_only true
\ir 0164_management_report_frozen_periods.sql
\unset fixture_0164_definitions_only
\ir shared/legacy_publisher_catalog_0275.sql
\ir shared/report_audit_catalog_0274.sql

-- The same candidate row representation covers these additional roles.
-- The old time-zone writer has a project and a requester, but no member key.
INSERT INTO history_relations_0275
SELECT ('app_private.management_'||family||'_week_v2_releases')::regclass,'release_request_id','requested_by_app_user_id','week',family,true,
  'app_private.reject_management_report_history_mutation()'::regprocedure FROM families_0275
UNION ALL SELECT relation,id_column,'requested_by_app_user_id','access',report_family,true,
  'app_private.reject_management_report_history_mutation()'::regprocedure FROM audit_relations_0274
UNION ALL SELECT 'app_private.management_follow_up_consent_opt_in_versions'::regclass,'request_id','requested_by_app_user_id','opt_in',NULL,true,
  'app_private.reject_management_follow_up_consent_opt_in_mutation_v1()'::regprocedure
UNION ALL SELECT 'app_private.project_reporting_time_zone_versions'::regclass,'change_request_id','requested_by_app_user_id','zone',NULL,false,
  'app_private.reject_project_reporting_time_zone_mutation_v1()'::regprocedure;

CREATE TEMP VIEW schema_0276 AS
WITH relations AS (SELECT relation::oid AS id FROM history_relations_0275
  UNION ALL SELECT 'app_data.organization_memberships'::regclass)
SELECT
 (SELECT jsonb_agg(to_jsonb(a) ORDER BY attrelid,attnum) FROM pg_attribute a JOIN relations t ON t.id=a.attrelid) AS columns,
 (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.oid) FROM pg_constraint c JOIN relations t ON t.id=c.conrelid) AS constraints,
 (SELECT jsonb_agg(to_jsonb(tg) ORDER BY tg.oid) FROM pg_trigger tg JOIN relations t ON t.id=tg.tgrelid) AS triggers,
 (SELECT jsonb_agg((to_jsonb(p)-'proargdefaults')||jsonb_build_object('arguments',pg_get_function_arguments(p.oid))
   ORDER BY p.oid) FROM pg_proc p WHERE p.pronamespace='app_private'::regnamespace
   AND (proname LIKE '%management%' OR proname LIKE '%snapshot%' OR proname LIKE '%reporting_time_zone%' OR proname IN (
     'protect_membership_history_v1','finalize_organization_purge_v1'))) AS routines;
CREATE TEMP TABLE schema_before_0276 AS TABLE schema_0276;

\if :{?check_0226_joint_report_roles}
CREATE TEMP TABLE scope_0275 AS TABLE public.fixture_0276_scope;
CREATE TEMP TABLE releases_0275 AS TABLE public.fixture_0276_releases;
CREATE TEMP TABLE replacements_0275 AS TABLE public.fixture_0276_replacements;
CREATE TEMP TABLE week_requests_0276 AS TABLE public.fixture_0276_week;
CREATE TEMP TABLE config_requests_0276 AS TABLE public.fixture_0276_config;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0276_before)
  THEN RAISE EXCEPTION '0276 upgrade changed populated legacy report roles'; END IF;
END
$upgrade$;
\else
\if :{?seed_0226_joint_report_roles}
\set seed_0226_legacy_publisher true
\endif
\ir shared/legacy_publisher_seed_0275.sql
\unset seed_0226_legacy_publisher
\ir shared/joint_report_role_seed_0276.sql
\if :{?seed_0226_joint_report_roles}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0276 requires 0226 before upgrade'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0276_scope AS TABLE scope_0275;
CREATE TABLE public.fixture_0276_releases AS TABLE releases_0275;
CREATE TABLE public.fixture_0276_replacements AS TABLE replacements_0275;
CREATE TABLE public.fixture_0276_week AS TABLE week_requests_0276;
CREATE TABLE public.fixture_0276_config AS TABLE config_requests_0276;
CREATE TABLE public.fixture_0276_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

-- The private time-zone version contract stores a project and requester,
-- even when there is no historical membership to point to. Keep this
-- discriminating synthetic control out of the joint known-member sample.
SAVEPOINT timezone_no_member_0276;
DO $time_zone_source$
DECLARE outsider uuid; project uuid:=gen_random_uuid(); request uuid:=gen_random_uuid(); organization uuid; result jsonb;
BEGIN
  SELECT org_id INTO STRICT organization FROM scope_0275;
  SELECT app_user_id INTO STRICT outsider FROM app_data.bootstrap_personal_context(
    'https://synthetic-0276.example.test',gen_random_uuid()::text);
  INSERT INTO app_data.projects(project_id,workspace_id,display_name) VALUES(project,organization,'0276 time zone source control');
  result:=app_private.configure_project_reporting_time_zone_v1(request,outsider,project,0,'UTC',clock_timestamp());
  IF result->>'requested_by_app_user_id' IS DISTINCT FROM outsider::text
    OR NOT EXISTS (SELECT FROM app_private.project_reporting_time_zone_versions WHERE change_request_id=request AND requested_by_app_user_id=outsider)
    OR EXISTS (SELECT FROM app_data.organization_memberships WHERE organization_workspace_id=organization AND app_user_id=outsider)
  THEN RAISE EXCEPTION '0276 time-zone source control changed'; END IF;
END
$time_zone_source$;
ROLLBACK TO timezone_no_member_0276;

CREATE TEMP TABLE reports_before_expiry_0276 AS
SELECT key,value FROM jsonb_each(pg_temp.fixture_database_state()) WHERE key LIKE 'app_private.management_%'
  OR key IN ('app_private.project_reporting_time_zone_versions','app_private.deidentified_location_anomaly_access_events');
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
  IF EXISTS (TABLE reports_before_expiry_0276 EXCEPT SELECT key,value FROM jsonb_each(pg_temp.fixture_database_state())
    WHERE key LIKE 'app_private.management_%' OR key IN ('app_private.project_reporting_time_zone_versions','app_private.deidentified_location_anomaly_access_events'))
  THEN RAISE EXCEPTION '0276 expiry changed recorded report roles'; END IF;
END
$expiry$;
CREATE TEMP TABLE facts_before_0276 AS SELECT pg_temp.fixture_database_state() AS state;

\ir shared/legacy_publisher_transition_0275.sql
\ir shared/joint_report_role_sources_0276.sql
\ir shared/joint_report_role_proof_0276.sql
\ir shared/joint_report_role_replay_0276.sql
\ir shared/joint_report_role_purge_0276.sql

ROLLBACK TO transition_0275;
DO $rollback$
BEGIN
  IF EXISTS (TABLE schema_before_0276 EXCEPT TABLE schema_0276)
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM facts_before_0276)
  THEN RAISE EXCEPTION '0276 joint report role rollback failed'; END IF;
END
$rollback$;
ROLLBACK;

-- Disposable PG16 only. The optional synthetic pre-upgrade seed commits.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/direct_account_fk_counts_0254.sql
\set fixture_0164_definitions_only true
\ir 0164_management_report_frozen_periods.sql
\unset fixture_0164_definitions_only

CREATE TEMP TABLE audit_relations_0274 AS
SELECT ('app_private.'||relation_name)::regclass AS relation, id_column,
  capability, report_family
FROM (VALUES
  ('management_report_snapshot_access_events','access_event_id','view_anonymous_analytics','channel'),
  ('management_report_snapshot_directory_access_events','access_event_id','view_anonymous_analytics',NULL),
  ('management_current_city_report_snapshot_access_events','access_event_id','view_anonymous_analytics','current_city'),
  ('management_current_city_report_snapshot_directory_access_events','access_event_id','view_anonymous_analytics',NULL),
  ('management_interest_report_snapshot_access_events','access_event_id','view_anonymous_analytics','interest'),
  ('management_interest_report_snapshot_directory_access_events','access_event_id','view_anonymous_analytics',NULL),
  ('management_original_region_report_snapshot_access_events','access_event_id','view_anonymous_analytics','original_region'),
  ('management_original_region_snapshot_directory_access_events','access_event_id','view_anonymous_analytics',NULL),
  ('management_follow_up_consent_report_snapshot_access_events','access_event_id','view_anonymous_analytics','consent'),
  ('management_follow_up_consent_snapshot_directory_access_events','access_event_id','view_anonymous_analytics',NULL),
  ('management_report_snapshot_export_events','export_event_id','export_management_reports','channel'),
  ('deidentified_location_anomaly_access_events','access_event_id','view_deidentified_anomalies',NULL)
) spec(relation_name,id_column,capability,report_family);

CREATE TEMP VIEW schema_0274 AS
WITH relations AS (SELECT relation::oid AS id FROM audit_relations_0274
  UNION ALL SELECT 'app_data.organization_memberships'::regclass)
SELECT
  (SELECT jsonb_agg(to_jsonb(a) ORDER BY attrelid,attnum) FROM pg_attribute a JOIN relations t ON t.id=a.attrelid) AS columns,
  (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.oid) FROM pg_constraint c JOIN relations t ON t.id=c.conrelid) AS constraints,
  (SELECT jsonb_agg(to_jsonb(g) ORDER BY g.oid) FROM pg_trigger g JOIN relations t ON t.id=g.tgrelid) AS triggers,
  -- Recreating a routine reparses its default expression's source location.
  -- Compare its actual argument/default contract alongside the other catalog fields.
  (SELECT jsonb_agg((to_jsonb(p)-'proargdefaults')||jsonb_build_object('arguments',pg_get_function_arguments(p.oid))
    ORDER BY p.oid) FROM pg_proc p WHERE p.oid IN (
      'app_private.resolve_management_report_authorization_v1(uuid,uuid,text)'::regprocedure,
      'app_private.resolve_management_report_recovery_read_authorization_v1(uuid,uuid,text,timestamptz)'::regprocedure,
      'app_private.protect_membership_history_v1()'::regprocedure,
      'app_private.reject_management_report_history_mutation()'::regprocedure,
      'app_private.finalize_organization_purge_v1(uuid,uuid)'::regprocedure)) AS routines;
CREATE TEMP TABLE original_schema_0274 AS TABLE schema_0274;

\if :{?check_0226_report_audit}
CREATE TEMP TABLE scope_0274 AS TABLE public.fixture_0274_scope;
CREATE TEMP TABLE snapshots_0274 AS TABLE public.fixture_0274_snapshots;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0274_before)
  THEN RAISE EXCEPTION '0274 upgrade did not preserve audit history'; END IF;
END
$upgrade$;
\else
\ir shared/report_audit_seed_0274.sql
\if :{?seed_0226_report_audit}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0274 requires 0226 before upgrade'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0274_scope AS TABLE scope_0274;
CREATE TABLE public.fixture_0274_snapshots AS TABLE snapshots_0274;
CREATE TABLE public.fixture_0274_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

CREATE TEMP TABLE reports_before_expiry_0274 AS
SELECT key,value FROM jsonb_each(pg_temp.fixture_database_state())
WHERE key LIKE 'app_private.management_%'
  OR key IN ('app_private.deidentified_location_anomaly_access_events','app_private.project_reporting_time_zone_versions');

SELECT app_private.request_account_deletion_v1(actor_id,cycle) FROM scope_0274;
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id=(SELECT cycle FROM scope_0274);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM scope_0274);
SET LOCAL session_replication_role=origin;
SELECT app_private.expire_due_account_workspace_and_memberships_v1(actor_id,cycle) FROM scope_0274;
SET CONSTRAINTS ALL IMMEDIATE;

DO $expiry$
BEGIN
  IF EXISTS (TABLE reports_before_expiry_0274 EXCEPT
    SELECT key,value FROM jsonb_each(pg_temp.fixture_database_state())
    WHERE key LIKE 'app_private.management_%'
      OR key IN ('app_private.deidentified_location_anomaly_access_events','app_private.project_reporting_time_zone_versions'))
    OR EXISTS (SELECT FROM app_data.organization_memberships m JOIN scope_0274 s ON s.actor_id=m.app_user_id
      WHERE m.inactive_from_utc IS NULL OR m.inactive_from_utc>now())
  THEN RAISE EXCEPTION '0274 expiry changed recorded access history or left active memberships'; END IF;
END
$expiry$;

CREATE TEMP TABLE original_state_0274 AS SELECT pg_temp.fixture_database_state() AS state;
\ir shared/report_audit_transition_0274.sql
\ir shared/report_audit_proof_0274.sql
\ir shared/report_audit_purge_0274.sql
ROLLBACK TO transition_0274;
DO $rollback$
BEGIN
  IF EXISTS (TABLE original_schema_0274 EXCEPT TABLE schema_0274)
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM original_state_0274)
  THEN RAISE EXCEPTION '0274 failed to restore schema and facts'; END IF;
END
$rollback$;
ROLLBACK;

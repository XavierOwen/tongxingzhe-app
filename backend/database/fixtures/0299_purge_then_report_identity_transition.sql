-- Only the optional populated 0226 synthetic seed commits.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/direct_account_fk_counts_0254.sql
\set fixture_0164_definitions_only true
\ir 0164_management_report_frozen_periods.sql
\unset fixture_0164_definitions_only
\ir shared/joint_report_role_catalog_0276.sql


\if :{?check_0226_purge_then_report}
CREATE TEMP TABLE scope_0275 AS TABLE public.fixture_0299_scope;
CREATE TEMP TABLE releases_0275 AS TABLE public.fixture_0299_releases;
CREATE TEMP TABLE replacements_0275 AS TABLE public.fixture_0299_replacements;
CREATE TEMP TABLE week_requests_0276 AS TABLE public.fixture_0299_week;
CREATE TEMP TABLE config_requests_0276 AS TABLE public.fixture_0299_config;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0299_before)
  THEN RAISE EXCEPTION '0299 upgrade changed original report history'; END IF;
END
$upgrade$;
\else
\if :{?seed_0226_purge_then_report}
\set seed_0226_legacy_publisher true
\set seed_0226_joint_report_roles true
\endif
\ir shared/legacy_publisher_seed_0275.sql
\unset seed_0226_legacy_publisher
\ir shared/joint_report_role_seed_0276.sql
\unset seed_0226_joint_report_roles
\if :{?seed_0226_purge_then_report}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0299 requires actual 0226'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0299_scope AS TABLE scope_0275;
CREATE TABLE public.fixture_0299_releases AS TABLE releases_0275;
CREATE TABLE public.fixture_0299_replacements AS TABLE replacements_0275;
CREATE TABLE public.fixture_0299_week AS TABLE week_requests_0276;
CREATE TABLE public.fixture_0299_config AS TABLE config_requests_0276;
CREATE TABLE public.fixture_0299_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

-- The first organization is finalized while the publisher is still active.
CREATE TEMP VIEW report_fixture_0227 AS SELECT org_id AS workspace_id,owner_id AS second_author_id FROM scope_0275;
\ir shared/seed_organization_expiry_0233.sql
DO $first_purge$
DECLARE s record; c record; first_result record; replay record; saved jsonb;
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  SELECT * INTO STRICT c FROM purge_cycle_0233;
  SELECT * INTO STRICT first_result FROM app_private.finalize_organization_purge_v1(s.org_id,c.deletion_request_id);
  saved:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(s.org_id,c.deletion_request_id);
  IF first_result IS DISTINCT FROM replay OR replay.purge_completed_at_utc IS NULL
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=s.org_id)
    OR EXISTS (SELECT FROM app_data.organization_memberships WHERE organization_workspace_id=s.org_id)
  THEN RAISE EXCEPTION '0299 first organization purge or replay differs'; END IF;
END
$first_purge$;
DO $purged_request$
DECLARE s record; q record; saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  SELECT r.*,f.release_function,f.report_id INTO STRICT q FROM releases_0275 r JOIN families_0275 f USING(family)
    WHERE r.project_id=s.project_id AND r.actor_id=s.actor_id AND r.ordinal=1 LIMIT 1;
  BEGIN
    EXECUTE format('SELECT app_private.%I($1,$2,$3,$4,1)',q.release_function)
      USING q.request_id,s.actor_id,q.project_id,q.report_id;
    RAISE EXCEPTION '0299 purged publication replay accepted';
  EXCEPTION WHEN invalid_parameter_value THEN
    IF SQLERRM<>'trusted management report release idempotency conflict' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0299 purged replay wrote rows'; END IF;
END
$purged_request$;
CREATE TEMP TABLE first_completion_0299 AS SELECT to_jsonb(c) AS document
FROM app_private.organization_purge_request_tombstones c JOIN purge_cycle_0233 p
  ON c.request_uuid=p.deletion_request_id WHERE c.claim_family='organization-deletion-request';
CREATE TEMP TABLE surviving_reports_0299 AS
SELECT key,value FROM jsonb_each(pg_temp.fixture_database_state())
WHERE key LIKE 'app_private.management_%' OR key IN (
  'app_private.project_reporting_time_zone_versions','app_private.deidentified_location_anomaly_access_events');
SELECT app_private.request_account_deletion_v1(actor_id,cycle) FROM scope_0275;
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id=(SELECT cycle FROM scope_0275);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM scope_0275);
SET LOCAL session_replication_role=origin;
CREATE TEMP TABLE expiry_result_0299 AS SELECT r.* FROM scope_0275 s,
LATERAL app_private.expire_due_account_workspace_and_memberships_v1(s.actor_id,s.cycle) r;
SET CONSTRAINTS ALL IMMEDIATE;
DO $expiry$
DECLARE s record; saved jsonb:=pg_temp.fixture_database_state(); result record;
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  SELECT * INTO STRICT result FROM app_private.expire_due_account_workspace_and_memberships_v1(s.actor_id,s.cycle);
  IF result.workspace_purged_at_utc IS NULL OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS (TABLE surviving_reports_0299 EXCEPT SELECT key,value FROM jsonb_each(pg_temp.fixture_database_state())
      WHERE key LIKE 'app_private.management_%' OR key IN (
        'app_private.project_reporting_time_zone_versions','app_private.deidentified_location_anomaly_access_events'))
    OR (SELECT count(*) FROM app_data.organization_memberships WHERE app_user_id=s.actor_id)<>1
    OR NOT EXISTS (SELECT FROM app_data.organization_memberships WHERE app_user_id=s.actor_id
      AND organization_workspace_id=s.other_org_id AND inactive_from_utc IS NOT NULL)
  THEN RAISE EXCEPTION '0299 account expiry changed surviving report history'; END IF;
END
$expiry$;
CREATE TEMP VIEW schema_0299 AS SELECT jsonb_agg(to_jsonb(p) ORDER BY p.oid) AS routines
FROM pg_proc p WHERE p.pronamespace IN ('app_private'::regnamespace,'app_data'::regnamespace);
CREATE TEMP TABLE schema_before_0299 AS TABLE schema_0299;
CREATE TEMP TABLE report_schema_before_0299 AS TABLE schema_0276;
CREATE TEMP TABLE facts_before_0299 AS SELECT pg_temp.fixture_database_state() AS state;
SAVEPOINT candidate_0299;
\ir shared/legacy_publisher_transition_0275.sql
\ir shared/joint_report_role_sources_0276.sql
\ir shared/joint_report_role_replay_guards_0276.sql
CREATE TEMP TABLE surviving_history_0299 AS SELECT h.* FROM history_0275 h JOIN scope_0275 s ON h.workspace_id=s.other_org_id;
DO $wrong$
DECLARE s record; saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  BEGIN
    SET LOCAL session_replication_role=replica;
    UPDATE app_private.management_report_snapshot_export_events SET view_capability_grant_id=export_capability_grant_id
    WHERE project_id=s.other_project_id AND requested_by_app_user_id=s.actor_id;
    IF NOT FOUND THEN RAISE EXCEPTION '0299 missing surviving export'; END IF;
    SET LOCAL session_replication_role=origin;
    PERFORM pg_temp.unlink_report_roles_0276(s.actor_id,s.cycle);
    RAISE EXCEPTION '0299 accepted wrong surviving export';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'0276 inconsistent report role source' THEN RAISE; END IF; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0299 wrong source changed rows'; END IF;
END
$wrong$;
CREATE FUNCTION pg_temp.fail_0299() RETURNS trigger LANGUAGE plpgsql AS $fail$
BEGIN RAISE EXCEPTION USING ERRCODE='P0299',MESSAGE='0299 last report role failure'; END
$fail$;
CREATE TRIGGER fail_0299 AFTER UPDATE ON app_private.project_reporting_time_zone_versions
FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_0299();
DO $late$
DECLARE s record; saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  BEGIN
    PERFORM pg_temp.unlink_report_roles_0276(s.actor_id,s.cycle);
    RAISE EXCEPTION '0299 missing last-role fault';
  EXCEPTION WHEN SQLSTATE 'P0299' THEN IF SQLERRM<>'0299 last report role failure' THEN RAISE; END IF; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0299 late fault changed rows'; END IF;
END
$late$;
DROP TRIGGER fail_0299 ON app_private.project_reporting_time_zone_versions;
SELECT pg_temp.unlink_report_roles_0276(actor_id,cycle) FROM scope_0275;
DO $converted$
DECLARE s record; saved jsonb; q record; result jsonb; request uuid;
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  IF EXISTS (SELECT FROM app_data.organization_memberships WHERE organization_workspace_id=s.org_id)
    OR (SELECT count(DISTINCT deleted_author_key) FROM app_data.organization_memberships
      WHERE organization_workspace_id=s.other_org_id AND deleted_author_key IS NOT NULL)<>1
    OR EXISTS (SELECT FROM history_0275 WHERE workspace_id=s.org_id OR actor_id=s.actor_id)
    OR EXISTS (SELECT FROM surviving_history_0299 b LEFT JOIN history_0275 h USING(relation_id,row_id)
      WHERE h.row_id IS NULL)
  THEN RAISE EXCEPTION '0299 conversion recreated purged scope or lost surviving rows'; END IF;
  saved:=pg_temp.fixture_database_state();
  IF pg_temp.unlink_report_roles_0276(s.actor_id,s.cycle)<>0
    OR EXISTS (SELECT * FROM app_private.expire_due_account_workspace_and_memberships_v1(s.actor_id,s.cycle)
      EXCEPT TABLE expiry_result_0299)
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0299 transition or original expiry replay wrote rows'; END IF;
  FOR q IN SELECT * FROM week_requests_0276 WHERE project_id=s.other_project_id LOOP
    BEGIN
      EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||q.family||'_week_v2')
        USING q.request_id,s.actor_id,q.project_id;
      RAISE EXCEPTION '0299 retired publisher replay accepted';
    EXCEPTION WHEN insufficient_privilege THEN IF SQLERRM<>'management report authorization forbidden' THEN RAISE; END IF; END;
    BEGIN
      EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||q.family||'_week_v2')
        USING q.request_id,s.owner_id,q.project_id;
      RAISE EXCEPTION '0299 successor reused retired request';
    EXCEPTION WHEN invalid_parameter_value THEN
      IF SQLERRM NOT LIKE '%calendar v2 release idempotency conflict' THEN RAISE; END IF;
    END;
    request:=gen_random_uuid();
    EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||q.family||'_week_v2')
      INTO STRICT result USING request,s.owner_id,q.project_id;
    IF result->>'result_status' IS DISTINCT FROM 'approved'
      OR result->>'compared_snapshot_id' IS DISTINCT FROM q.receipt->>'released_snapshot_id'
    THEN RAISE EXCEPTION '0299 successor lost surviving report lineage: %',result; END IF;
    saved:=pg_temp.fixture_database_state();
    EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||q.family||'_week_v2')
      INTO STRICT result USING request,s.owner_id,q.project_id;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0299 successor replay wrote rows'; END IF;
  END LOOP;
END
$converted$;
\ir shared/joint_report_role_finalizer_0276.sql
CREATE TEMP TABLE second_cycle_0299 AS SELECT r.* FROM scope_0275 s,
LATERAL app_private.request_organization_deletion_v1(s.owner_id,gen_random_uuid(),s.other_org_id) r;
SET LOCAL session_replication_role=replica;
UPDATE app_private.organization_deletion_current SET effective_at_utc=now()-interval '721 hours',
  purge_after_utc=now()-interval '1 hour' WHERE organization_workspace_id=(SELECT other_org_id FROM scope_0275);
UPDATE app_private.organization_deletion_request_claims r SET effective_at_utc=c.effective_at_utc,purge_after_utc=c.purge_after_utc
FROM app_private.organization_deletion_current c WHERE r.request_id=c.deletion_request_id
  AND c.organization_workspace_id=(SELECT other_org_id FROM scope_0275);
UPDATE app_private.organization_deletion_audit_events e SET occurred_at_utc=c.effective_at_utc
FROM app_private.organization_deletion_current c WHERE e.request_id=c.deletion_request_id
  AND c.organization_workspace_id=(SELECT other_org_id FROM scope_0275);
UPDATE app_data.workspaces w SET deleted_at=c.effective_at_utc FROM app_private.organization_deletion_current c
WHERE w.workspace_id=c.organization_workspace_id AND w.workspace_id=(SELECT other_org_id FROM scope_0275);
SET LOCAL session_replication_role=origin;
DO $last_purge$
DECLARE s record; c record; first_result record; replay record; saved jsonb;
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  SELECT * INTO STRICT c FROM second_cycle_0299;
  SELECT * INTO STRICT first_result FROM app_private.finalize_organization_purge_v1(s.other_org_id,c.deletion_request_id);
  SET CONSTRAINTS ALL IMMEDIATE;
  saved:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(s.other_org_id,c.deletion_request_id);
  IF first_result IS DISTINCT FROM replay OR replay.purge_completed_at_utc IS NULL
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id IN (s.org_id,s.other_org_id))
    OR NOT EXISTS (SELECT FROM first_completion_0299 b JOIN app_private.organization_purge_request_tombstones tomb
      ON b.document=to_jsonb(tomb))
  THEN RAISE EXCEPTION '0299 independent finalization or replay differs'; END IF;
END
$last_purge$;
ROLLBACK TO candidate_0299;
DO $rollback$
BEGIN
  IF EXISTS (TABLE report_schema_before_0299 EXCEPT TABLE schema_0276)
    OR EXISTS (TABLE schema_before_0299 EXCEPT TABLE schema_0299)
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM facts_before_0299)
  THEN RAISE EXCEPTION '0299 candidate structure or rows did not roll back'; END IF;
END
$rollback$;
ROLLBACK;

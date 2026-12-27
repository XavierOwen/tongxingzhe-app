CREATE TEMP VIEW old_cycle_0306 AS
SELECT 'request'::text AS kind,to_jsonb(r) AS document,r.ctid AS row_version,r.xmin::text AS inserted_by
FROM cycles_0304 x JOIN app_private.account_deletion_request_claims r ON r.request_id=x.old_cycle
UNION ALL SELECT 'restore',to_jsonb(r),r.ctid,r.xmin::text
FROM cycles_0304 x JOIN app_private.account_deletion_restore_claims r ON r.request_id=x.restore_request
UNION ALL SELECT 'audit',to_jsonb(r),r.ctid,r.xmin::text
FROM cycles_0304 x JOIN app_private.account_deletion_audit_events r ON r.deletion_request_id=x.old_cycle;
CREATE TEMP TABLE old_cycle_before_0306 AS TABLE old_cycle_0306;

CREATE TEMP VIEW completed_cycles_0306 AS
SELECT 'workspace'::text AS kind,deletion_request_id FROM app_private.personal_workspace_purge_completions_v1
UNION ALL SELECT 'contact',deletion_request_id FROM app_private.account_contact_purge_completions_v1
UNION ALL SELECT 'draft',deletion_request_id FROM app_private.account_draft_purge_completions_v1
UNION ALL SELECT 'planning',deletion_request_id FROM app_private.account_planning_purge_completions_v1
UNION ALL SELECT 'membership',deletion_request_id FROM app_private.account_membership_end_completions_v1
UNION ALL SELECT 'governance',deletion_request_id FROM app_private.account_governance_unlink_completions_v1;

CREATE FUNCTION pg_temp.reject_expiry_0306(requested_cycle uuid,expected_state text,expected_error text)
RETURNS void LANGUAGE plpgsql AS $reject$
DECLARE saved jsonb:=pg_temp.fixture_database_state(); versions jsonb:=pg_temp.row_versions_0290();
BEGIN
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,requested_cycle) FROM actor_0226;
    RAISE EXCEPTION '0306 account expiry unexpectedly accepted a rejected cycle or source';
  EXCEPTION WHEN SQLSTATE '22023' OR SQLSTATE '55000' THEN
    IF (SQLSTATE,SQLERRM) IS DISTINCT FROM (expected_state,expected_error) THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0306 rejected expiry wrote private or organization history'; END IF;
END
$reject$;

DO $scope$
BEGIN
  IF (SELECT count(*) FROM old_cycle_before_0306)<>4
    OR (SELECT count(*) FROM dispatch_evidence_0300 WHERE label='due')<>3
    OR (SELECT count(*) FROM dispatch_evidence_0300 WHERE label='control')<>1
    OR NOT EXISTS (SELECT FROM actor_0226 a CROSS JOIN cycles_0304 x
      JOIN scope_0280 s ON s.label='due' AND s.cycle=x.old_cycle
      JOIN personal_0288 p ON (p.actor_id,p.workspace_id,p.project_id)=(s.app_user_id,s.workspace_id,s.project_id)
      WHERE (a.app_user_id,a.cycle)=(s.app_user_id,x.current_cycle))
    OR EXISTS (SELECT FROM completed_cycles_0306 r CROSS JOIN cycles_0304 x
      WHERE r.deletion_request_id IN (x.old_cycle,x.current_cycle))
  THEN RAISE EXCEPTION '0306 recovered actual private scope is not the original organization author'; END IF;
END
$scope$;
SELECT pg_temp.reject_expiry_0306(old_cycle,'22023','account expiry cycle conflict') FROM cycles_0304;
SELECT pg_temp.reject_expiry_0306(current_cycle,'55000','account expiry not due') FROM cycles_0304;

SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id=(SELECT current_cycle FROM cycles_0304);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT current_cycle FROM cycles_0304);
SET LOCAL session_replication_role=origin;
SET CONSTRAINTS ALL IMMEDIATE;
CREATE TEMP TABLE facts_before_0281 AS SELECT pg_temp.fixture_database_state() AS state;
CREATE TEMP TABLE versions_before_0306 AS SELECT pg_temp.row_versions_0290() AS versions;
SELECT pg_temp.reject_expiry_0306(old_cycle,'22023','account expiry cycle conflict') FROM cycles_0304;
SELECT pg_temp.reject_expiry_0306(current_cycle,'55000','personal workspace dependencies remain') FROM cycles_0304;
DO $unchanged$
BEGIN
  IF EXISTS(TABLE followup_before_expiry_0281 EXCEPT TABLE followup_rows_0277)
    OR EXISTS (TABLE reports_before_expiry_0281 EXCEPT SELECT key,value FROM jsonb_each(pg_temp.fixture_database_state())
      WHERE key LIKE 'app_private.management_%' OR key IN ('app_private.project_reporting_time_zone_versions','app_private.deidentified_location_anomaly_access_events'))
    OR EXISTS(TABLE calculated_before_0281 EXCEPT TABLE calculated_reports_0281)
    OR EXISTS(TABLE old_cycle_before_0306 EXCEPT TABLE old_cycle_0306)
  THEN RAISE EXCEPTION '0306 current review clock or refusal changed original organization/recovery evidence'; END IF;
END
$unchanged$;

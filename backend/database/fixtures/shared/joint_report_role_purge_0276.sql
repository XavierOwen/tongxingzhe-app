CREATE TEMP VIEW completions_0276 AS
SELECT to_jsonb(w) AS workspace,to_jsonb(m) AS membership,to_jsonb(g) AS governance
FROM scope_0275 s JOIN app_private.personal_workspace_purge_completions_v1 w ON w.deletion_request_id=s.cycle
JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id);
CREATE TEMP TABLE completions_before_0276 AS TABLE completions_0276;
DO $retire$
DECLARE s record;
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  IF (SELECT jsonb_object_agg(table_name,reference_count) FROM pg_temp.direct_account_fk_counts_0254(s.actor_id))
    IS DISTINCT FROM '{"external_identities":1}'::jsonb
  THEN RAISE EXCEPTION '0276 remaining account dependencies'; END IF;
  DELETE FROM app_data.external_identities WHERE app_user_id=s.actor_id;
  DELETE FROM app_data.app_users WHERE app_user_id=s.actor_id;
  IF NOT FOUND THEN RAISE EXCEPTION '0276 missing retired actor'; END IF;
END
$retire$;
SELECT pg_temp.check_replays_0275(true);
SELECT pg_temp.check_other_replays_0276(true);

CREATE TEMP VIEW report_fixture_0227 AS SELECT org_id AS workspace_id,owner_id AS second_author_id FROM scope_0275;
\ir seed_organization_expiry_0233.sql
CREATE FUNCTION pg_temp.reject_purge_0276(expected_message text) RETURNS void LANGUAGE plpgsql AS $reject$
DECLARE saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  BEGIN
    PERFORM app_private.finalize_organization_purge_v1(org_id,deletion_request_id)
    FROM scope_0275 CROSS JOIN purge_cycle_0233;
    RAISE EXCEPTION '0276 accepted inconsistent report role history';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM IS DISTINCT FROM expected_message THEN RAISE; END IF; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0276 rejected purge changed state'; END IF;
END
$reject$;
SELECT pg_temp.reject_purge_0276('organization purge report provenance mismatch');

\ir joint_report_role_finalizer_0276.sql

SAVEPOINT wrong_zone_0276;
SET LOCAL session_replication_role=replica;
UPDATE app_private.project_reporting_time_zone_versions z SET deleted_author_key=(
  SELECT DISTINCT deleted_author_key FROM history_0275 h JOIN scope_0275 s ON h.workspace_id=s.other_org_id
  WHERE h.deleted_author_key IS NOT NULL)
FROM scope_0275 s WHERE z.project_id=s.project_id AND z.deleted_author_key IS NOT NULL;
SET LOCAL session_replication_role=origin;
SELECT pg_temp.reject_purge_0276('0276 organization purge time-zone identity mismatch');
ROLLBACK TO wrong_zone_0276;

SAVEPOINT wrong_export_0276;
SET LOCAL session_replication_role=replica;
UPDATE app_private.management_report_snapshot_export_events a SET view_capability_grant_id=export_capability_grant_id
FROM scope_0275 s WHERE a.project_id=s.project_id AND a.deleted_author_key IS NOT NULL;
SET LOCAL session_replication_role=origin;
SELECT pg_temp.reject_purge_0276('organization purge report provenance mismatch');
ROLLBACK TO wrong_export_0276;

SAVEPOINT wrong_opt_in_0276;
SET LOCAL session_replication_role=replica;
UPDATE app_private.management_follow_up_consent_opt_in_versions v SET deleted_author_key=(
  SELECT DISTINCT deleted_author_key FROM history_0275 h JOIN scope_0275 s ON h.workspace_id=s.other_org_id
  WHERE h.deleted_author_key IS NOT NULL)
FROM scope_0275 s WHERE v.project_id=s.project_id AND v.deleted_author_key IS NOT NULL;
SET LOCAL session_replication_role=origin;
SELECT pg_temp.reject_purge_0276('organization purge report provenance mismatch');
ROLLBACK TO wrong_opt_in_0276;

CREATE TEMP VIEW surviving_0276 AS
WITH members AS (SELECT m.* FROM app_data.organization_memberships m JOIN scope_0275 s ON s.other_org_id=m.organization_workspace_id),
 project_members AS (SELECT p.* FROM app_data.project_memberships p JOIN members USING(organization_membership_id))
SELECT jsonb_build_array(
  (SELECT to_jsonb(w) FROM app_data.workspaces w JOIN scope_0275 s ON s.other_org_id=w.workspace_id),
  (SELECT jsonb_agg(m ORDER BY organization_membership_id) FROM members m),
  (SELECT jsonb_agg(p ORDER BY project_membership_id) FROM project_members p),
  (SELECT jsonb_agg(g ORDER BY capability_grant_id) FROM app_data.management_report_capability_grants g JOIN project_members USING(project_membership_id)),
  (SELECT jsonb_agg(o ORDER BY organization_owner_assignment_id) FROM app_data.organization_owner_assignments o JOIN members USING(organization_membership_id)),
  (SELECT jsonb_agg(r.document ORDER BY relation_id,row_id) FROM history_0275 r JOIN scope_0275 s ON s.other_org_id=r.workspace_id),
  (SELECT jsonb_agg(c ORDER BY release_request_id) FROM app_private.management_report_release_request_claims c
    WHERE EXISTS (SELECT FROM history_0275 r JOIN scope_0275 s ON s.other_org_id=r.workspace_id
      WHERE r.row_id=c.release_request_id AND r.kind IN ('attempt','replacement','week')))
) AS history;
CREATE TEMP TABLE surviving_before_0276 AS TABLE surviving_0276;
CREATE TEMP TABLE expected_claims_0276 AS
SELECT h.row_id AS request_id,CASE h.kind
  WHEN 'attempt' THEN (CASE WHEN h.family='consent' THEN 'follow_up_consent_ratio' ELSE h.family END)||'_management_report_snapshot_release'
  WHEN 'replacement' THEN CASE WHEN h.family='channel' THEN 'management-report-snapshot-replacement-request'
    ELSE (CASE WHEN h.family='consent' THEN 'follow_up_consent_ratio' ELSE h.family END)||'_management_report_snapshot_replacement' END
  WHEN 'week' THEN (CASE WHEN h.family='consent' THEN 'follow_up_consent_ratio' ELSE h.family END)||'_management_report_week_v2_release'
  WHEN 'opt_in' THEN 'management-follow-up-consent-opt-in-request'
  WHEN 'zone' THEN 'project-reporting-time-zone-change-request' END AS claim_family
FROM history_0275 h JOIN scope_0275 s ON h.workspace_id=s.org_id WHERE h.kind IN ('attempt','replacement','week','opt_in','zone');
CREATE TEMP TABLE audit_keys_0276 AS
SELECT row_id FROM history_0275 h JOIN scope_0275 s ON h.workspace_id=s.org_id WHERE h.kind='access';

DO $purge$
DECLARE s record; completed record; replay record; saved jsonb; cycle_id uuid:=(SELECT deletion_request_id FROM purge_cycle_0233);
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  SELECT * INTO STRICT completed FROM app_private.finalize_organization_purge_v1(s.org_id,cycle_id);
  SET CONSTRAINTS ALL IMMEDIATE;
  IF completed.deletion_request_id IS DISTINCT FROM cycle_id OR completed.purge_completed_at_utc IS NULL
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=s.org_id)
    OR EXISTS (SELECT FROM history_0275 WHERE workspace_id=s.org_id OR project_id=s.project_id)
    OR EXISTS (SELECT FROM app_private.management_report_snapshots WHERE project_id=s.project_id)
    OR (SELECT count(*) FROM history_0275 WHERE workspace_id=s.other_org_id)<>19
    OR (SELECT count(*) FROM expected_claims_0276)<>50
    OR EXISTS (SELECT FROM expected_claims_0276 e JOIN app_private.management_report_release_request_claims c ON c.release_request_id=e.request_id)
    OR (SELECT count(*) FROM expected_claims_0276 e JOIN app_private.organization_purge_request_tombstones t
      ON (e.claim_family,e.request_id,completed.purge_completed_at_utc)=(t.claim_family,t.request_uuid,t.purge_completed_at_utc))<>50
    OR EXISTS (SELECT FROM app_private.organization_purge_request_tombstones t JOIN audit_keys_0276 a ON t.request_uuid=a.row_id)
    OR EXISTS (TABLE surviving_before_0276 EXCEPT TABLE surviving_0276)
    OR (SELECT count(*) FROM completions_before_0276)<>1 OR EXISTS (TABLE completions_before_0276 EXCEPT TABLE completions_0276)
  THEN RAISE EXCEPTION '0276 independent organization purge damaged retained report roles'; END IF;
  saved:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(s.org_id,cycle_id);
  IF replay IS DISTINCT FROM completed OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0276 joint organization purge replay changed state'; END IF;
END
$purge$;

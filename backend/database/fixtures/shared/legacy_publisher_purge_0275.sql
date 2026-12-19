CREATE TEMP VIEW completions_0275 AS
SELECT to_jsonb(w) AS workspace,to_jsonb(m) AS membership,to_jsonb(g) AS governance
FROM scope_0275 s JOIN app_private.personal_workspace_purge_completions_v1 w ON w.deletion_request_id=s.cycle
JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id);
CREATE TEMP TABLE completions_before_0275 AS TABLE completions_0275;
DO $retirement$
DECLARE s record;
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  IF (SELECT jsonb_object_agg(table_name,reference_count) FROM pg_temp.direct_account_fk_counts_0254(s.actor_id))
    IS DISTINCT FROM '{"external_identities":1}'::jsonb
  THEN RAISE EXCEPTION '0275 unexpected remaining publisher references'; END IF;
  DELETE FROM app_data.external_identities WHERE app_user_id=s.actor_id;
  DELETE FROM app_data.app_users WHERE app_user_id=s.actor_id;
  IF NOT FOUND THEN RAISE EXCEPTION '0275 missing retired publisher'; END IF;
END
$retirement$;
SELECT pg_temp.check_replays_0275(true);

CREATE TEMP VIEW report_fixture_0227 AS SELECT org_id AS workspace_id,owner_id AS second_author_id FROM scope_0275;
\ir seed_organization_expiry_0233.sql
CREATE FUNCTION pg_temp.reject_purge_0275(expected_message text) RETURNS void LANGUAGE plpgsql AS $reject$
DECLARE saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  BEGIN
    PERFORM app_private.finalize_organization_purge_v1(org_id,deletion_request_id) FROM scope_0275 CROSS JOIN purge_cycle_0233;
    RAISE EXCEPTION '0275 accepted inconsistent report source';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM IS DISTINCT FROM expected_message THEN RAISE; END IF; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0275 refused purge left partial state'; END IF;
END
$reject$;
SELECT pg_temp.reject_purge_0275('organization purge report provenance mismatch');

-- Keep every existing 0109 selection and validation. Extend the history
-- match for the ended authorization chain and explicitly prove the two
-- legacy roles which have no membership key against the trusted attempt.
DO $provenance$
DECLARE
  original text:=pg_get_functiondef('app_private.finalize_organization_purge_v1(uuid,uuid)'::regprocedure);
  identity_anchor constant text:=$old$om.app_user_id=coalesce(to_jsonb(t)->>''requested_by_app_user_id'',to_jsonb(t)->>''app_user_id'')::uuid$old$;
  archived_match constant text:=$new$
          OR (om.app_user_id IS NULL AND om.deleted_author_key IS NOT NULL
            AND to_jsonb(t)->>''requested_by_app_user_id'' IS NULL AND to_jsonb(t)->>''app_user_id'' IS NULL
            AND om.deleted_author_key=(to_jsonb(t)->>''deleted_author_key'')::uuid
            AND om.inactive_from_utc<=now()
            AND EXISTS (SELECT 1 FROM app_data.project_memberships pm
              JOIN app_data.management_report_capability_grants g USING(project_membership_id)
              WHERE pm.organization_membership_id=om.organization_membership_id
                AND pm.project_id=t.project_id AND pm.project_membership_id=(to_jsonb(t)->>''project_membership_id'')::uuid
                AND g.capability_grant_id=(to_jsonb(t)->>''capability_grant_id'')::uuid
                AND g.capability_id=''release_management_reports''
                AND pm.inactive_from_utc<=now() AND g.inactive_from_utc<=now()
                AND (to_jsonb(t)->>''authorization_reference_at_utc'')::timestamptz>=greatest(om.active_from_utc,pm.active_from_utc,g.active_from_utc)
                AND (to_jsonb(t)->>''authorization_reference_at_utc'')::timestamptz<least(om.inactive_from_utc,pm.inactive_from_utc,g.inactive_from_utc)))$new$;
  purge_anchor constant text:=$old$  UPDATE app_private.organization_deletion_current SET status='purging'$old$;
  proof_template constant text:=$proof$
  IF EXISTS (
    WITH attempts AS (%1$s)
    SELECT FROM app_private.management_report_snapshots s LEFT JOIN attempts a
      ON a.release_request_id=s.release_request_id OR a.released_snapshot_id=s.snapshot_id
    WHERE s.project_id=ANY(project_ids) AND (s.deleted_author_key IS NOT NULL OR a.deleted_author_key IS NOT NULL)
      AND (a.requested_by_app_user_id IS NULL AND s.created_by_app_user_id IS NULL
        AND a.deleted_author_key=s.deleted_author_key AND s.deleted_author_key IS NOT NULL
        AND a.release_request_id=s.release_request_id AND a.released_snapshot_id=s.snapshot_id AND a.project_id=s.project_id
        AND a.report_id=s.report_id AND a.report_version=s.report_version AND a.release_lineage_id=s.release_lineage_id
        AND a.query_fingerprint=s.query_fingerprint AND a.reporting_time_zone=s.reporting_time_zone AND a.data_cutoff_utc=s.data_cutoff_utc
        AND a.compared_snapshot_id IS NOT DISTINCT FROM s.previous_snapshot_id
        AND a.result_status IN ('approved_baseline','approved') AND a.reason_codes='[]'::jsonb) IS NOT TRUE
  ) OR EXISTS (
    WITH attempts AS (%1$s)
    SELECT FROM attempts a LEFT JOIN app_private.management_report_snapshots s
      ON s.snapshot_id=a.released_snapshot_id AND s.project_id=a.project_id AND s.release_request_id=a.release_request_id
    WHERE a.project_id=ANY(project_ids) AND a.deleted_author_key IS NOT NULL AND a.result_status IN ('approved_baseline','approved')
      AND (s.created_by_app_user_id IS NULL AND s.deleted_author_key=a.deleted_author_key) IS NOT TRUE
  ) OR EXISTS (
    SELECT FROM app_private.management_report_release_attempts d
    LEFT JOIN app_private.management_report_release_v2_attempts a ON a.delegated_release_request_id=d.release_request_id OR a.release_request_id=d.release_request_id
    WHERE d.project_id=ANY(project_ids) AND (d.deleted_author_key IS NOT NULL OR a.deleted_author_key IS NOT NULL)
      AND (d.requested_by_app_user_id IS NULL AND a.requested_by_app_user_id IS NULL AND d.deleted_author_key IS NOT NULL
        AND d.deleted_author_key=a.deleted_author_key AND a.release_request_id=d.release_request_id
        AND a.delegated_release_request_id=d.release_request_id AND a.project_id=d.project_id
        AND a.report_id=d.report_id AND a.report_version=d.report_version AND a.release_lineage_id=d.release_lineage_id
        AND a.query_fingerprint=d.query_fingerprint AND a.reporting_time_zone=d.reporting_time_zone AND a.data_cutoff_utc=d.data_cutoff_utc
        AND a.compared_snapshot_id IS NOT DISTINCT FROM d.compared_snapshot_id
        AND a.released_snapshot_id IS NOT DISTINCT FROM d.released_snapshot_id
        AND a.result_status=d.result_status AND a.reason_codes=d.reason_codes) IS NOT TRUE
  ) OR EXISTS (
    SELECT FROM app_private.management_report_release_v2_attempts a LEFT JOIN app_private.management_report_release_attempts d
      ON d.release_request_id=a.delegated_release_request_id AND d.project_id=a.project_id
    WHERE a.project_id=ANY(project_ids) AND a.deleted_author_key IS NOT NULL AND a.delegated_release_request_id IS NOT NULL
      AND (d.requested_by_app_user_id IS NULL AND d.deleted_author_key=a.deleted_author_key) IS NOT TRUE
  ) THEN RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='0275 organization purge legacy publisher mismatch'; END IF;
$proof$;
  attempt_query text;
BEGIN
  IF length(original)-length(replace(original,identity_anchor,''))<>length(identity_anchor)
    OR length(original)-length(replace(original,purge_anchor,''))<>length(purge_anchor)
  THEN RAISE EXCEPTION '0275 organization finalizer anchors changed'; END IF;
  SELECT string_agg(format('SELECT release_request_id,project_id,released_snapshot_id,compared_snapshot_id,
    requested_by_app_user_id,deleted_author_key,report_id,report_version,release_lineage_id,query_fingerprint,reporting_time_zone,
    data_cutoff_utc,result_status,reason_codes FROM %s',attempt_relation),' UNION ALL ' ORDER BY family)
  INTO STRICT attempt_query FROM families_0275;
  original:=replace(original,identity_anchor,'('||identity_anchor||archived_match||')');
  EXECUTE replace(original,purge_anchor,format(proof_template,attempt_query)||purge_anchor);
END
$provenance$;

SAVEPOINT wrong_snapshot_0275;
SET LOCAL session_replication_role=replica;
UPDATE app_private.management_report_snapshots r SET deleted_author_key=(SELECT owner_id FROM scope_0275)
FROM scope_0275 s WHERE r.project_id=s.project_id AND r.deleted_author_key IS NOT NULL;
SET LOCAL session_replication_role=origin;
SELECT pg_temp.reject_purge_0275('0275 organization purge legacy publisher mismatch');
ROLLBACK TO wrong_snapshot_0275;

SAVEPOINT wrong_delegate_0275;
SET LOCAL session_replication_role=replica;
UPDATE app_private.management_report_release_attempts d SET deleted_author_key=(
  SELECT DISTINCT deleted_author_key FROM history_0275 h JOIN scope_0275 s ON h.workspace_id=s.other_org_id
  WHERE h.deleted_author_key IS NOT NULL)
FROM scope_0275 s WHERE d.project_id=s.project_id AND d.deleted_author_key IS NOT NULL;
SET LOCAL session_replication_role=origin;
SELECT pg_temp.reject_purge_0275('0275 organization purge legacy publisher mismatch');
ROLLBACK TO wrong_delegate_0275;

CREATE TEMP VIEW surviving_0275 AS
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
      WHERE r.row_id=c.release_request_id AND r.kind IN ('attempt','replacement'))),
  (SELECT jsonb_agg(z ORDER BY version_number) FROM app_private.project_reporting_time_zone_versions z JOIN scope_0275 s ON s.other_project_id=z.project_id)
) AS history;
CREATE TEMP TABLE surviving_before_0275 AS TABLE surviving_0275;

CREATE TEMP TABLE expected_claims_0275 AS
SELECT h.row_id AS request_id,
  (CASE WHEN h.family='consent' THEN 'follow_up_consent_ratio' ELSE h.family END)||'_management_report_snapshot_release' AS claim_family
FROM history_0275 h JOIN scope_0275 s ON s.org_id=h.workspace_id WHERE h.kind='attempt'
UNION ALL SELECT h.row_id,CASE WHEN h.family='channel' THEN 'management-report-snapshot-replacement-request'
  ELSE (CASE WHEN h.family='consent' THEN 'follow_up_consent_ratio' ELSE h.family END)||'_management_report_snapshot_replacement' END
FROM history_0275 h JOIN scope_0275 s ON s.org_id=h.workspace_id WHERE h.kind='replacement';

DO $purge$
DECLARE s record; completion record; replay record; saved jsonb; cycle_id uuid:=(SELECT deletion_request_id FROM purge_cycle_0233);
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  SELECT * INTO STRICT completion FROM app_private.finalize_organization_purge_v1(s.org_id,cycle_id);
  SET CONSTRAINTS ALL IMMEDIATE;
  IF completion.deletion_request_id IS DISTINCT FROM cycle_id OR completion.purge_completed_at_utc IS NULL
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=s.org_id)
    OR EXISTS (SELECT FROM history_0275 WHERE workspace_id=s.org_id)
    OR EXISTS (SELECT FROM app_private.management_report_snapshots WHERE project_id=s.project_id)
    OR (SELECT count(*) FROM history_0275 WHERE workspace_id=s.other_org_id)<>13
    OR (SELECT count(*) FROM expected_claims_0275)<>45
    OR EXISTS (SELECT FROM expected_claims_0275 e JOIN app_private.management_report_release_request_claims c ON c.release_request_id=e.request_id)
    OR (SELECT count(*) FROM expected_claims_0275 e JOIN app_private.organization_purge_request_tombstones t
      ON (e.claim_family,e.request_id,completion.purge_completed_at_utc)=(t.claim_family,t.request_uuid,t.purge_completed_at_utc))<>45
    OR EXISTS (TABLE surviving_before_0275 EXCEPT TABLE surviving_0275)
    OR (SELECT count(*) FROM completions_before_0275)<>1 OR EXISTS (TABLE completions_before_0275 EXCEPT TABLE completions_0275)
  THEN RAISE EXCEPTION '0275 independent organization purge changed another history or lost receipts'; END IF;
  saved:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(s.org_id,cycle_id);
  IF replay IS DISTINCT FROM completion OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0275 purge replay changed history'; END IF;
END
$purge$;

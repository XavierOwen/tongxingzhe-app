CREATE TEMP VIEW completion_0274 AS
SELECT to_jsonb(w) AS workspace,to_jsonb(m) AS membership,to_jsonb(g) AS governance
FROM scope_0274 s JOIN app_private.personal_workspace_purge_completions_v1 w ON w.deletion_request_id=s.cycle
JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id);
CREATE TEMP TABLE completion_before_0274 AS TABLE completion_0274;
DO $retire$
DECLARE s record;
BEGIN
  SELECT * INTO STRICT s FROM scope_0274;
  IF (SELECT jsonb_object_agg(table_name,reference_count) FROM pg_temp.direct_account_fk_counts_0254(s.actor_id))
      IS DISTINCT FROM '{"external_identities":1}'::jsonb
  THEN RAISE EXCEPTION '0274 unexpected remaining account reference'; END IF;
  DELETE FROM app_data.external_identities WHERE app_user_id=s.actor_id;
  DELETE FROM app_data.app_users WHERE app_user_id=s.actor_id;
  IF NOT FOUND THEN RAISE EXCEPTION '0274 missing retired synthetic reader'; END IF;
END
$retire$;
SELECT pg_temp.denied_access_0274();

CREATE TEMP VIEW report_fixture_0227 AS SELECT org_id AS workspace_id,owner_id AS second_author_id FROM scope_0274;
\ir seed_organization_expiry_0233.sql
CREATE FUNCTION pg_temp.reject_purge_0274() RETURNS void LANGUAGE plpgsql AS $refusal$
DECLARE saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  BEGIN
    PERFORM app_private.finalize_organization_purge_v1(org_id,deletion_request_id)
    FROM scope_0274 CROSS JOIN purge_cycle_0233;
    RAISE EXCEPTION '0274 accepted inconsistent audit history';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'organization purge report provenance mismatch' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0274 rejected audit purge changed state'; END IF;
END
$refusal$;
SELECT pg_temp.reject_purge_0274();

-- Retain the original account match. For an archived audit and member, also
-- require the same non-null organization key and the original access chain,
-- including whichever view/export grants authorized the event.
DO $provenance$
DECLARE
  original text:=pg_get_functiondef('app_private.finalize_organization_purge_v1(uuid,uuid)'::regprocedure);
  anchor constant text:=$old$om.app_user_id=coalesce(to_jsonb(t)->>''requested_by_app_user_id'',to_jsonb(t)->>''app_user_id'')::uuid$old$;
  deleted constant text:=$new$
          OR (om.app_user_id IS NULL AND om.deleted_author_key IS NOT NULL
            AND to_jsonb(t)->>''requested_by_app_user_id'' IS NULL AND to_jsonb(t)->>''app_user_id'' IS NULL
            AND om.deleted_author_key=(to_jsonb(t)->>''deleted_author_key'')::uuid
            AND om.inactive_from_utc<=now()
            AND EXISTS (SELECT 1 FROM app_data.project_memberships pm
              CROSS JOIN LATERAL (SELECT coalesce((to_jsonb(t)->>''authorization_reference_at_utc'')::timestamptz,
                (to_jsonb(t)->>''requested_at_utc'')::timestamptz) AS reference_at) a
              JOIN app_data.management_report_capability_grants g ON g.capability_grant_id=
                coalesce((to_jsonb(t)->>''capability_grant_id'')::uuid,(to_jsonb(t)->>''export_capability_grant_id'')::uuid)
              WHERE pm.organization_membership_id=om.organization_membership_id AND pm.project_id=t.project_id
                AND pm.project_membership_id=(to_jsonb(t)->>''project_membership_id'')::uuid
                AND g.project_membership_id=pm.project_membership_id
                AND pm.inactive_from_utc<=now() AND g.inactive_from_utc<=now()
                AND a.reference_at>=greatest(om.active_from_utc,pm.active_from_utc,g.active_from_utc)
                AND a.reference_at<least(om.inactive_from_utc,pm.inactive_from_utc,g.inactive_from_utc)
                AND CASE WHEN to_jsonb(t) ? ''export_capability_grant_id'' THEN
                  g.capability_id=''export_management_reports''
                  AND EXISTS (SELECT 1 FROM app_data.management_report_capability_grants vg
                    WHERE vg.capability_grant_id=(to_jsonb(t)->>''view_capability_grant_id'')::uuid
                      AND vg.project_membership_id=pm.project_membership_id AND vg.capability_id=''view_anonymous_analytics''
                      AND vg.inactive_from_utc<=now() AND tstzrange(vg.active_from_utc,vg.inactive_from_utc,''[)'') @> a.reference_at)
                ELSE g.capability_id=to_jsonb(t)->>''capability_id''
                  AND g.capability_id IN (''view_anonymous_analytics'',''view_deidentified_anomalies'') END))$new$;
BEGIN
  IF length(original)-length(replace(original,anchor,''))<>length(anchor)
  THEN RAISE EXCEPTION '0274 finalizer provenance drift'; END IF;
  EXECUTE replace(original,anchor,'('||anchor||deleted||')');
END
$provenance$;

-- Bypass only the synthetic DDL with replica mode long enough to construct
-- a malformed row. Run the original finalizer plus its typed match with
-- normal triggers enabled, and prove the entire rejection is atomic.
SAVEPOINT wrong_key_0274;
SET LOCAL session_replication_role=replica;
UPDATE app_private.management_report_snapshot_export_events t
SET deleted_author_key=(SELECT DISTINCT deleted_author_key FROM audit_0274 a JOIN scope_0274 s
  ON a.project_id=s.other_project_id WHERE a.deleted_author_key IS NOT NULL)
FROM scope_0274 s WHERE t.project_id=s.project_id AND t.deleted_author_key IS NOT NULL;
SET LOCAL session_replication_role=origin;
SELECT pg_temp.reject_purge_0274();
ROLLBACK TO wrong_key_0274;

SAVEPOINT wrong_export_grant_0274;
SET LOCAL session_replication_role=replica;
UPDATE app_private.management_report_snapshot_export_events t
SET view_capability_grant_id=t.export_capability_grant_id
FROM scope_0274 s WHERE t.project_id=s.project_id AND t.deleted_author_key IS NOT NULL;
SET LOCAL session_replication_role=origin;
SELECT pg_temp.reject_purge_0274();
ROLLBACK TO wrong_export_grant_0274;

CREATE TEMP VIEW surviving_0274 AS
WITH members AS (SELECT m.* FROM app_data.organization_memberships m JOIN scope_0274 s ON s.other_org_id=m.organization_workspace_id),
  project_members AS (SELECT p.* FROM app_data.project_memberships p JOIN members USING(organization_membership_id))
SELECT jsonb_build_array(
  (SELECT to_jsonb(w) FROM app_data.workspaces w JOIN scope_0274 s ON s.other_org_id=w.workspace_id),
  (SELECT jsonb_agg(m ORDER BY organization_membership_id) FROM members m),
  (SELECT jsonb_agg(p ORDER BY project_membership_id) FROM project_members p),
  (SELECT jsonb_agg(g ORDER BY capability_grant_id) FROM app_data.management_report_capability_grants g JOIN project_members USING(project_membership_id)),
  (SELECT jsonb_agg(o ORDER BY organization_owner_assignment_id) FROM app_data.organization_owner_assignments o JOIN members USING(organization_membership_id)),
  (SELECT jsonb_agg(r.document ORDER BY relation_id,event_id) FROM audit_0274 r JOIN scope_0274 s ON s.other_project_id=r.project_id),
  (SELECT jsonb_agg(to_jsonb(snap) ORDER BY snapshot_id) FROM app_private.management_report_snapshots snap
    JOIN scope_0274 s ON s.other_project_id=snap.project_id),
  (SELECT jsonb_agg(to_jsonb(r) ORDER BY release_request_id) FROM app_private.management_report_release_attempts r
    JOIN scope_0274 s ON s.other_project_id=r.project_id),
  (SELECT jsonb_agg(to_jsonb(r) ORDER BY release_request_id) FROM app_private.management_report_release_v2_attempts r
    JOIN scope_0274 s ON s.other_project_id=r.project_id),
  (SELECT jsonb_agg(to_jsonb(c) ORDER BY release_request_id) FROM app_private.management_report_release_request_claims c
    JOIN app_private.management_report_release_v2_attempts r USING(release_request_id)
    JOIN scope_0274 s ON s.other_project_id=r.project_id),
  (SELECT jsonb_agg(to_jsonb(z) ORDER BY version_number) FROM app_private.project_reporting_time_zone_versions z
    JOIN scope_0274 s ON s.other_project_id=z.project_id)
) AS history;
CREATE TEMP TABLE surviving_before_0274 AS TABLE surviving_0274;
CREATE TEMP TABLE purge_audit_keys_0274 AS
SELECT relation_id,event_id FROM audit_0274 r JOIN scope_0274 s ON s.org_id=r.organization_workspace_id;
CREATE TEMP TABLE purge_release_claims_0274 AS
SELECT c.release_request_id,c.release_family_id FROM app_private.management_report_release_request_claims c
JOIN snapshots_0274 sn ON c.release_request_id=(sn.receipt->>'release_request_id')::uuid
JOIN scope_0274 s ON s.project_id=sn.project_id;

DO $purge$
DECLARE s record; completed record; replay record; saved jsonb;
  cycle_id uuid:=(SELECT deletion_request_id FROM purge_cycle_0233);
BEGIN
  SELECT * INTO STRICT s FROM scope_0274;
  SELECT * INTO STRICT completed FROM app_private.finalize_organization_purge_v1(s.org_id,cycle_id);
  SET CONSTRAINTS ALL IMMEDIATE;
  IF completed.deletion_request_id IS DISTINCT FROM cycle_id OR completed.purge_completed_at_utc IS NULL
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=s.org_id)
    OR EXISTS (SELECT FROM audit_0274 t WHERE t.organization_workspace_id=s.org_id OR t.project_id=s.project_id)
    OR EXISTS (SELECT FROM app_private.management_report_snapshots WHERE project_id=s.project_id)
    OR (SELECT count(*) FROM purge_audit_keys_0274)<>37
    OR (SELECT count(*) FROM audit_0274 t WHERE t.project_id=s.other_project_id)<>11
    OR EXISTS (SELECT FROM purge_release_claims_0274 c JOIN app_private.management_report_release_request_claims r USING(release_request_id))
    OR (SELECT count(*) FROM purge_release_claims_0274 c JOIN app_private.organization_purge_request_tombstones t
      ON (t.claim_family,t.request_uuid,t.purge_completed_at_utc)=(c.release_family_id,c.release_request_id,completed.purge_completed_at_utc))<>5
    OR EXISTS (SELECT FROM app_private.organization_purge_request_tombstones t JOIN purge_audit_keys_0274 k ON k.event_id=t.request_uuid)
    OR EXISTS (TABLE surviving_before_0274 EXCEPT TABLE surviving_0274)
    OR (SELECT count(*) FROM completion_before_0274)<>1 OR EXISTS (TABLE completion_before_0274 EXCEPT TABLE completion_0274)
  THEN RAISE EXCEPTION '0274 organization purge lost retained history or kept audit identity'; END IF;
  saved:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(s.org_id,cycle_id);
  IF completed IS DISTINCT FROM replay OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0274 organization purge replay changed facts'; END IF;
END
$purge$;

\set ON_ERROR_STOP on
-- Only these synthetic publishers have no other dependencies in this seed.
SAVEPOINT purge_0273;
CREATE TEMP VIEW receipts_0273 AS SELECT w.deletion_request_id,to_jsonb(w) AS workspace,
  to_jsonb(m) AS membership,to_jsonb(g) AS governance
FROM app_private.personal_workspace_purge_completions_v1 w
JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id)
JOIN publishers_0273 a ON a.cycle=w.deletion_request_id;
CREATE TEMP TABLE saved_receipts_0273 AS TABLE receipts_0273;
DO $retire$
DECLARE a record;
BEGIN
  FOR a IN TABLE publishers_0273 LOOP
    IF (SELECT jsonb_object_agg(table_name,reference_count) FROM pg_temp.direct_account_fk_counts_0254(a.app_user_id))
       IS DISTINCT FROM '{"external_identities":1}'::jsonb
    THEN RAISE EXCEPTION '0273 unexpected remaining dependencies'; END IF;
    DELETE FROM app_data.external_identities WHERE app_user_id=a.app_user_id;
    DELETE FROM app_data.app_users WHERE app_user_id=a.app_user_id;
    IF NOT FOUND THEN RAISE EXCEPTION '0273 missing synthetic publisher'; END IF;
  END LOOP;
END
$retire$;

CREATE TEMP VIEW report_fixture_0227 AS SELECT org_id AS workspace_id,owner_id AS second_author_id FROM scope_0273;
\ir seed_organization_expiry_0233.sql
CREATE FUNCTION pg_temp.reject_purge_0273() RETURNS void LANGUAGE plpgsql AS $refusal$
DECLARE saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  BEGIN
    PERFORM app_private.finalize_organization_purge_v1(org_id,deletion_request_id)
    FROM scope_0273 CROSS JOIN purge_cycle_0233;
    RAISE EXCEPTION '0273 accepted inconsistent publication history';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'organization purge report provenance mismatch' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0273 partial purge'; END IF;
END
$refusal$;

-- The original 0109 comparison still refuses even when *both* UUIDs are
-- null. Only add a typed, non-null deleted-author match with the same
-- organization/member/project/grant path. Keep every other check in place.
SELECT pg_temp.reject_purge_0273();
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
              JOIN app_data.management_report_capability_grants g USING(project_membership_id)
              WHERE pm.organization_membership_id=om.organization_membership_id
                AND pm.project_id=t.project_id AND pm.project_membership_id=(to_jsonb(t)->>''project_membership_id'')::uuid
                AND g.capability_grant_id=(to_jsonb(t)->>''capability_grant_id'')::uuid
                AND g.capability_id=''release_management_reports''
                AND pm.inactive_from_utc<=now() AND g.inactive_from_utc<=now()
                AND (to_jsonb(t)->>''data_cutoff_utc'')::timestamptz >= greatest(om.active_from_utc,pm.active_from_utc,g.active_from_utc)
                AND (to_jsonb(t)->>''data_cutoff_utc'')::timestamptz < least(om.inactive_from_utc,pm.inactive_from_utc,g.inactive_from_utc)))$new$;
BEGIN
  IF length(original)-length(replace(original,anchor,''))<>length(anchor)
  THEN RAISE EXCEPTION '0273 finalizer provenance drift'; END IF;
  EXECUTE replace(original,anchor,'('||anchor||deleted||')');
END
$provenance$;

-- Force a mismatched key past the fixture-only FK and history guard just
-- to verify that 0109 itself also rejects it, with normal triggers enabled.
SAVEPOINT wrong_key_0273;
SET LOCAL session_replication_role=replica;
UPDATE app_private.management_interest_week_v2_releases
SET deleted_author_key=(SELECT deleted_author_key FROM releases_0273 WHERE project_id=(SELECT other_project_id FROM scope_0273))
WHERE release_request_id=(SELECT request_id FROM requests_0273 WHERE n=1 AND family='interest');
SET LOCAL session_replication_role=origin;
SELECT pg_temp.reject_purge_0273();
ROLLBACK TO wrong_key_0273;

-- A live publisher with the wrong member must still hit the original checks.
SAVEPOINT wrong_live_member_0273;
SET LOCAL session_replication_role=replica;
UPDATE app_private.management_channel_week_v2_releases SET organization_membership_id=(
  SELECT organization_membership_id FROM releases_0273
  WHERE release_request_id=(SELECT request_id FROM requests_0273 WHERE family='channel' AND n=2))
WHERE release_request_id=(SELECT request_id FROM requests_0273 WHERE family='channel' AND n=3);
SET LOCAL session_replication_role=origin;
SELECT pg_temp.reject_purge_0273();
ROLLBACK TO wrong_live_member_0273;

CREATE TEMP VIEW surviving_0273 AS
WITH members AS (SELECT m.* FROM app_data.organization_memberships m JOIN scope_0273 s ON m.organization_workspace_id=s.other_org_id),
  projects AS (SELECT p.* FROM app_data.project_memberships p JOIN members USING(organization_membership_id))
SELECT jsonb_build_array(
  (SELECT to_jsonb(w) FROM app_data.workspaces w JOIN scope_0273 s ON s.other_org_id=w.workspace_id),
  (SELECT jsonb_agg(m ORDER BY organization_membership_id) FROM members m),
  (SELECT jsonb_agg(p ORDER BY project_membership_id) FROM projects p),
  (SELECT jsonb_agg(g ORDER BY capability_grant_id) FROM app_data.management_report_capability_grants g JOIN projects USING(project_membership_id)),
  (SELECT jsonb_agg(o ORDER BY organization_owner_assignment_id) FROM app_data.organization_owner_assignments o JOIN members USING(organization_membership_id)),
  (SELECT jsonb_agg(jsonb_build_array(r.document,to_jsonb(c)) ORDER BY r.release_request_id)
    FROM releases_0273 r JOIN app_private.management_report_release_request_claims c USING(release_request_id)
    JOIN members USING(organization_membership_id))
) AS history;
CREATE TEMP TABLE surviving_before_0273 AS TABLE surviving_0273;
CREATE TEMP TABLE removed_claims_0273 AS
SELECT c.release_family_id,c.release_request_id FROM app_private.management_report_release_request_claims c
JOIN releases_0273 r USING(release_request_id) JOIN scope_0273 s ON s.org_id=r.organization_workspace_id;
DO $purge$
DECLARE org uuid:=(SELECT org_id FROM scope_0273); cycle uuid:=(SELECT deletion_request_id FROM purge_cycle_0233);
  completed record; replay record; saved jsonb;
BEGIN
  SELECT * INTO STRICT completed FROM app_private.finalize_organization_purge_v1(org,cycle);
  SET CONSTRAINTS ALL IMMEDIATE;
  IF completed.purge_completed_at_utc IS NULL OR completed.deletion_request_id IS DISTINCT FROM cycle
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=org)
    OR EXISTS (SELECT FROM app_data.organization_memberships WHERE organization_workspace_id=org)
    OR EXISTS (SELECT FROM releases_0273 WHERE organization_workspace_id=org)
    OR EXISTS (SELECT FROM removed_claims_0273 JOIN app_private.management_report_release_request_claims USING(release_request_id))
    OR (SELECT count(*) FROM removed_claims_0273)<>12
    OR (SELECT count(*) FROM removed_claims_0273 c JOIN app_private.organization_purge_request_tombstones t
      ON (c.release_family_id,c.release_request_id,completed.purge_completed_at_utc)=(t.claim_family,t.request_uuid,t.purge_completed_at_utc))<>12
    OR EXISTS (SELECT FROM app_private.organization_purge_request_tombstones t
      JOIN requests_0273 r ON r.request_id=t.request_uuid JOIN scope_0273 s ON s.other_project_id=r.project_id)
    OR EXISTS (TABLE surviving_before_0273 EXCEPT TABLE surviving_0273)
    OR (SELECT count(*) FROM saved_receipts_0273)<>2 OR EXISTS (TABLE saved_receipts_0273 EXCEPT TABLE receipts_0273)
  THEN RAISE EXCEPTION '0273 organization purge crossed scope or lost evidence'; END IF;
  saved:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(org,cycle);
  IF replay IS DISTINCT FROM completed OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0273 organization purge replay changed facts'; END IF;
END
$purge$;

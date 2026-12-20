CREATE TEMP VIEW completions_0281 AS
SELECT to_jsonb(w) AS workspace,to_jsonb(m) AS membership,to_jsonb(g) AS governance
FROM scope_0275 s JOIN app_private.personal_workspace_purge_completions_v1 w ON w.deletion_request_id=s.cycle
JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id);
CREATE TEMP TABLE completions_before_0281 AS TABLE completions_0281;
DO $retire$
DECLARE a record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  IF (SELECT jsonb_object_agg(table_name,reference_count) FROM pg_temp.direct_account_fk_counts_0254(a.app_user_id))
    IS DISTINCT FROM '{"external_identities":1}'::jsonb
  THEN RAISE EXCEPTION '0281 unexpected surviving direct account reference'; END IF;
  DELETE FROM app_data.external_identities WHERE app_user_id=a.app_user_id;
  DELETE FROM app_data.app_users WHERE app_user_id=a.app_user_id;
  IF NOT FOUND THEN RAISE EXCEPTION '0281 missing retired account row'; END IF;
END
$retire$;
SELECT pg_temp.check_replays_0275(true);
SELECT pg_temp.check_other_replays_0276(true);

CREATE TEMP VIEW report_fixture_0227 AS SELECT org_id AS workspace_id,owner_id AS second_author_id FROM scope_0275;
\ir seed_organization_expiry_0233.sql
CREATE FUNCTION pg_temp.reject_purge_0281(expected text) RETURNS void LANGUAGE plpgsql AS $reject$
DECLARE saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  BEGIN
    PERFORM app_private.finalize_organization_purge_v1(org_id,deletion_request_id) FROM scope_0275 CROSS JOIN purge_cycle_0233;
    RAISE EXCEPTION '0281 accepted inconsistent organization history';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM IS DISTINCT FROM expected THEN RAISE; END IF; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0281 refused purge changed data'; END IF;
END
$reject$;
SELECT pg_temp.reject_purge_0281('organization purge report provenance mismatch');
\ir joint_report_role_finalizer_0276.sql

-- The existing candidate finalizer still checks its original report
-- provenance. Add the independent same-organization ended key condition
-- across contact editor/author/feed and follow-up roles.
DO $scope$
DECLARE original text:=pg_get_functiondef('app_private.finalize_organization_purge_v1(uuid,uuid)'::regprocedure);
  anchor constant text:='  UPDATE app_private.organization_deletion_current SET status=''purging''';
  branch constant text:=$rule$
  IF EXISTS (SELECT FROM pg_temp.organization_roles_0281 r
    WHERE r.workspace_id=requested_organization_workspace_id AND r.deleted_key IS NOT NULL AND NOT EXISTS (
      SELECT FROM app_data.organization_memberships m
      WHERE m.organization_workspace_id=r.workspace_id AND m.app_user_id IS NULL AND m.deleted_author_key=r.deleted_key
        AND m.inactive_from_utc<=now()))
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0281 organization purge archived role scope mismatch'; END IF;
  -- A first submission has the same author as the contact, including the
  -- archived representation. Later revisions have independent editors.
  IF EXISTS (SELECT FROM app_data.contacts c
    LEFT JOIN app_data.contact_revisions v ON (v.contact_id,v.revision_number)=(c.contact_id,1)
    WHERE c.workspace_id=requested_organization_workspace_id
      AND (c.deleted_author_key IS NOT NULL OR v.deleted_editor_key IS NOT NULL)
      AND (v.revision_kind IS DISTINCT FROM 'submitted'
        OR (c.app_user_id,c.deleted_author_key) IS DISTINCT FROM (v.revised_by_app_user_id,v.deleted_editor_key)))
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0281 organization purge first contact author mismatch'; END IF;
  -- Check both roots. A nullable archived FK does not constrain live feeds,
  -- and aggregate_id has no FK to the contact or its revision.
  IF EXISTS (SELECT FROM app_data.change_feed f
    LEFT JOIN app_data.contacts c ON c.contact_id=f.aggregate_id
    LEFT JOIN app_data.projects p ON p.project_id=f.project_id
    LEFT JOIN app_data.contact_revisions v ON (v.contact_id,v.revision_number)=(f.aggregate_id,f.revision_number)
    LEFT JOIN app_data.contact_revisions first ON (first.contact_id,first.revision_number)=(f.aggregate_id,1)
    WHERE (f.change_type IN ('contact.submitted','contact.revised','contact.voided') OR f.deleted_author_key IS NOT NULL)
      AND (f.workspace_id=requested_organization_workspace_id OR c.workspace_id=requested_organization_workspace_id
      OR p.workspace_id=requested_organization_workspace_id)
      AND (c.contact_id IS NULL OR p.workspace_id IS DISTINCT FROM f.workspace_id
        OR (f.workspace_id,f.project_id) IS DISTINCT FROM (c.workspace_id,c.project_id)
        OR v.contact_id IS NULL OR f.revision_number>c.current_revision
        OR (f.change_type='contact.submitted' AND (f.revision_number<>1 OR first.revision_kind IS DISTINCT FROM 'submitted'
          OR (f.app_user_id,f.deleted_author_key) IS DISTINCT FROM (c.app_user_id,c.deleted_author_key)
          OR (first.revised_by_app_user_id,first.deleted_editor_key) IS DISTINCT FROM (c.app_user_id,c.deleted_author_key)))
        OR (f.deleted_author_key IS NOT NULL AND (f.change_type<>'contact.submitted' OR f.revision_number<>1))))
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0281 organization purge contact feed mismatch'; END IF;
$rule$;
BEGIN
  IF length(original)-length(replace(original,anchor,''))<>length(anchor)
  THEN RAISE EXCEPTION '0281 finalizer anchor drift'; END IF;
  EXECUTE replace(original,anchor,branch||anchor);
END
$scope$;

SAVEPOINT wrong_contact_key_0281;
SET LOCAL session_replication_role=replica;
UPDATE app_data.contacts c SET deleted_author_key=(
  SELECT DISTINCT m.deleted_author_key FROM app_data.organization_memberships m JOIN scope_0275 s ON s.other_org_id=m.organization_workspace_id
  WHERE m.deleted_author_key IS NOT NULL)
FROM scope_0275 s WHERE c.workspace_id=s.org_id AND c.deleted_author_key IS NOT NULL;
SET LOCAL session_replication_role=origin;
SELECT pg_temp.reject_purge_0281('0281 organization purge archived role scope mismatch');
ROLLBACK TO wrong_contact_key_0281;

SAVEPOINT wrong_followup_key_0281;
SET LOCAL session_replication_role=replica;
UPDATE app_data.promotion_target_access_events e SET deleted_access_actor_key=(
  SELECT DISTINCT m.deleted_author_key FROM app_data.organization_memberships m JOIN scope_0275 s ON s.other_org_id=m.organization_workspace_id
  WHERE m.deleted_author_key IS NOT NULL)
FROM scope_0275 s WHERE e.workspace_id=s.org_id AND e.deleted_access_actor_key IS NOT NULL;
SET LOCAL session_replication_role=origin;
SELECT pg_temp.reject_purge_0281('0281 organization purge archived role scope mismatch');
ROLLBACK TO wrong_followup_key_0281;

-- Another ended membership in the same organization satisfies the scope
-- check, but its key cannot be the first revision's author.
SAVEPOINT wrong_first_key_0281;
CREATE TEMP TABLE other_ended_key_0281 AS SELECT gen_random_uuid() AS author_key;
SET LOCAL session_replication_role=replica;
INSERT INTO app_data.organization_memberships
SELECT (jsonb_populate_record(NULL::app_data.organization_memberships,
  to_jsonb(m)||jsonb_build_object('organization_membership_id',gen_random_uuid(),'deleted_author_key',k.author_key))).*
FROM app_data.organization_memberships m JOIN scope_0275 s ON s.org_id=m.organization_workspace_id
CROSS JOIN other_ended_key_0281 k WHERE m.deleted_author_key IS NOT NULL LIMIT 1;
UPDATE app_data.contact_revisions v SET deleted_editor_key=k.author_key
FROM app_data.contacts c JOIN scope_0275 s ON s.org_id=c.workspace_id CROSS JOIN other_ended_key_0281 k
WHERE v.contact_id=c.contact_id AND v.revision_number=1 AND c.deleted_author_key IS NOT NULL;
SET LOCAL session_replication_role=origin;
SELECT pg_temp.reject_purge_0281('0281 organization purge first contact author mismatch');
ROLLBACK TO wrong_first_key_0281;

-- Live feeds have no archived-key FK. Test each direction independently:
-- the requested organization can own either the feed or its contact.
SAVEPOINT foreign_feed_out_0281;
SET LOCAL session_replication_role=replica;
UPDATE app_data.change_feed f SET aggregate_id=(
  SELECT c.contact_id FROM contacts_seed_0281 c JOIN scope_0275 s ON c.workspace_id=s.other_org_id
  WHERE c.author_id=s.owner_id LIMIT 1)
FROM scope_0275 s WHERE f.workspace_id=s.org_id AND f.app_user_id=s.owner_id
  AND f.change_type='contact.submitted';
SET LOCAL session_replication_role=origin;
SELECT pg_temp.reject_purge_0281('0281 organization purge contact feed mismatch');
ROLLBACK TO foreign_feed_out_0281;

SAVEPOINT foreign_feed_in_0281;
SET LOCAL session_replication_role=replica;
UPDATE app_data.change_feed f SET aggregate_id=(
  SELECT c.contact_id FROM contacts_seed_0281 c JOIN scope_0275 s ON c.workspace_id=s.org_id
  WHERE c.author_id=s.owner_id LIMIT 1)
FROM scope_0275 s WHERE f.workspace_id=s.other_org_id AND f.app_user_id=s.owner_id
  AND f.change_type='contact.submitted';
SET LOCAL session_replication_role=origin;
SELECT pg_temp.reject_purge_0281('0281 organization purge contact feed mismatch');
ROLLBACK TO foreign_feed_in_0281;

CREATE TEMP VIEW surviving_0281 AS
WITH member_rows AS (SELECT m.* FROM app_data.organization_memberships m JOIN scope_0275 s ON s.other_org_id=m.organization_workspace_id),
 project_members AS (SELECT p.* FROM app_data.project_memberships p JOIN member_rows USING(organization_membership_id))
SELECT jsonb_build_array(
  (SELECT to_jsonb(w) FROM app_data.workspaces w JOIN scope_0275 s ON s.other_org_id=w.workspace_id),
  (SELECT jsonb_agg(m ORDER BY organization_membership_id) FROM member_rows m),
  (SELECT jsonb_agg(p ORDER BY project_membership_id) FROM project_members p),
  (SELECT jsonb_agg(g ORDER BY capability_grant_id) FROM app_data.management_report_capability_grants g JOIN project_members USING(project_membership_id)),
  (SELECT jsonb_agg(o ORDER BY organization_owner_assignment_id) FROM app_data.organization_owner_assignments o JOIN member_rows USING(organization_membership_id)),
  (SELECT jsonb_agg(h.document ORDER BY relation_id,row_id) FROM history_0275 h JOIN scope_0275 s ON s.other_org_id=h.workspace_id),
  (SELECT jsonb_agg(r ORDER BY relation_id,row_key) FROM followup_rows_0277 r
    WHERE workspace_id IN (SELECT other_org_id FROM scope_0275 UNION ALL SELECT workspace_id FROM personal_controls_0277 c JOIN scope_0275 s ON s.owner_id=c.actor_id)),
  (SELECT jsonb_agg(r ORDER BY relation_id,row_key) FROM contact_roles_0281 r JOIN scope_0275 s ON s.other_org_id=r.workspace_id),
  (SELECT jsonb_agg(p ORDER BY source_id) FROM app_data.contact_location_provenance p JOIN app_data.contacts c USING(contact_id)
    JOIN scope_0275 s ON s.other_org_id=c.workspace_id),
  (SELECT jsonb_agg(c ORDER BY release_request_id) FROM app_private.management_report_release_request_claims c
    WHERE EXISTS (SELECT FROM history_0275 h JOIN scope_0275 s ON s.other_org_id=h.workspace_id
      WHERE c.release_request_id=h.row_id AND h.kind IN ('attempt','replacement','week','opt_in','zone')))
) AS history;
CREATE TEMP TABLE surviving_before_0281 AS TABLE surviving_0281;

CREATE TEMP TABLE expected_claims_0281 AS
SELECT h.row_id AS request_id,CASE h.kind
  WHEN 'attempt' THEN (CASE WHEN h.family='consent' THEN 'follow_up_consent_ratio' ELSE h.family END)||'_management_report_snapshot_release'
  WHEN 'replacement' THEN CASE WHEN h.family='channel' THEN 'management-report-snapshot-replacement-request'
    ELSE (CASE WHEN h.family='consent' THEN 'follow_up_consent_ratio' ELSE h.family END)||'_management_report_snapshot_replacement' END
  WHEN 'week' THEN (CASE WHEN h.family='consent' THEN 'follow_up_consent_ratio' ELSE h.family END)||'_management_report_week_v2_release'
  WHEN 'opt_in' THEN 'management-follow-up-consent-opt-in-request'
  WHEN 'zone' THEN 'project-reporting-time-zone-change-request' END AS claim_family
FROM history_0275 h JOIN scope_0275 s ON s.org_id=h.workspace_id WHERE h.kind IN ('attempt','replacement','week','opt_in','zone');

-- The proposal's contact feed FK is deferred only for the independent
-- finalizer call; force it immediately before any final receipt check.
SET CONSTRAINTS app_data.feed_0281 DEFERRED;
DO $purge$
DECLARE s record; c record; p record; completed record; replay record; saved jsonb; report jsonb; target_result record;
  cycle_id uuid:=(SELECT deletion_request_id FROM purge_cycle_0233);
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  SELECT * INTO STRICT c FROM personal_controls_0277 WHERE actor_id=s.owner_id;
  SELECT * INTO STRICT p FROM contact_projects_0281 WHERE label='other';
  SELECT * INTO STRICT completed FROM app_private.finalize_organization_purge_v1(s.org_id,cycle_id);
  SET CONSTRAINTS ALL IMMEDIATE;
  report:=app_private.execute_management_contact_session_report_v1(p.project_id,'contact_sessions_by_channel_two_periods',1,p.reporting_zone,p.cutoff);
  IF completed.deletion_request_id IS DISTINCT FROM cycle_id OR completed.purge_completed_at_utc IS NULL
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=s.org_id)
    OR EXISTS (SELECT FROM organization_roles_0281 WHERE workspace_id=s.org_id)
    OR EXISTS (TABLE surviving_before_0281 EXCEPT TABLE surviving_0281)
    OR report IS DISTINCT FROM (SELECT r.report FROM calculated_before_0281 r WHERE label='other')
    OR EXISTS (SELECT FROM expected_claims_0281 e JOIN app_private.management_report_release_request_claims q ON q.release_request_id=e.request_id)
    OR (SELECT count(*) FROM expected_claims_0281)<>(SELECT count(*) FROM expected_claims_0281 e
      JOIN app_private.organization_purge_request_tombstones t
      ON (e.claim_family,e.request_id,completed.purge_completed_at_utc)=(t.claim_family,t.request_uuid,t.purge_completed_at_utc))
    OR (SELECT count(*) FROM completions_before_0281)<>1 OR EXISTS(TABLE completions_before_0281 EXCEPT TABLE completions_0281)
  THEN RAISE EXCEPTION '0281 organization purge changed a surviving history or report'; END IF;
  saved:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(s.org_id,cycle_id);
  SELECT * INTO STRICT target_result FROM app_data.create_promotion_target(s.owner_id,c.workspace_id,c.project_id,
    'person','0277 personal B',NULL,NULL,c.request_id);
  IF replay IS DISTINCT FROM completed OR target_result.target->>'target_id' IS DISTINCT FROM c.target_id::text
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0281 organization or personal request replay changed state'; END IF;
END
$purge$;

-- The existing personal purge and original 0281 source checks participate in
-- one statement and transaction. None of their authorization gates is altered.
CREATE FUNCTION pg_temp.expire_account_0288(actor uuid,cycle_id uuid)
RETURNS TABLE(expiry jsonb,transition jsonb) LANGUAGE plpgsql AS $atomic$
DECLARE completed record; converted record;
BEGIN
  SELECT * INTO STRICT completed FROM app_private.expire_due_account_workspace_and_memberships_v1(actor,cycle_id);
  SELECT * INTO STRICT converted FROM pg_temp.unlink_cross_family_0281(actor,cycle_id);
  RETURN QUERY SELECT to_jsonb(completed),to_jsonb(converted);
END
$atomic$;

CREATE TEMP VIEW personal_remaining_0288 AS
SELECT p.*,EXISTS(SELECT FROM app_data.workspaces w WHERE w.workspace_id=p.workspace_id) AS workspace_present,
  EXISTS(SELECT FROM app_data.contacts c WHERE c.contact_id=p.contact_id) AS contact_present,
  (SELECT count(*) FROM app_data.contact_revisions v WHERE v.contact_id=p.contact_id) AS revision_count,
  EXISTS(SELECT FROM app_data.contact_drafts d WHERE d.draft_id=p.draft_id AND d.app_user_id=p.actor_id) AS draft_present,
  EXISTS(SELECT FROM app_data.promotion_targets t WHERE t.promotion_target_id=p.target_id) AS target_present,
  (SELECT count(*) FROM app_data.processed_commands c WHERE c.app_user_id=p.actor_id
    AND c.command_id IN (p.contact_id||'-submit',p.contact_id||'-revise',p.draft_id||'-upsert')) AS receipt_count
FROM personal_0288 p;
DO $seed$
BEGIN
  IF (SELECT count(*) FROM personal_remaining_0288 WHERE workspace_present AND contact_present AND revision_count=2
    AND draft_present AND target_present AND receipt_count=3)<>2
  THEN RAISE EXCEPTION '0288 actual personal business seed incomplete'; END IF;
END
$seed$;

CREATE TEMP VIEW completion_0288 AS
SELECT to_jsonb(w) AS workspace,to_jsonb(c) AS contact,to_jsonb(d) AS draft,to_jsonb(m) AS membership,to_jsonb(g) AS governance,
  ARRAY[w.ctid,c.ctid,d.ctid,m.ctid,g.ctid] AS versions
FROM actor_0226 a JOIN app_private.personal_workspace_purge_completions_v1 w ON w.deletion_request_id=a.cycle
JOIN app_private.account_contact_purge_completions_v1 c USING(deletion_request_id)
JOIN app_private.account_draft_purge_completions_v1 d USING(deletion_request_id)
JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id);

DO $refusals$
DECLARE a record; p record; s record; expected text; issue text; saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  SELECT * INTO STRICT p FROM personal_0288 WHERE actor_id=a.app_user_id;
  SELECT * INTO STRICT s FROM scope_0275;
  FOREACH issue IN ARRAY ARRAY['personal foreign revision editor','late report grant'] LOOP
    BEGIN
      SET LOCAL session_replication_role=replica;
      IF issue='personal foreign revision editor' THEN
        expected:='personal contact scope inconsistent';
        UPDATE app_data.contact_revisions SET revised_by_app_user_id=a.other_id WHERE contact_id=p.contact_id AND revision_number=2;
      ELSE
        expected:='0275 inconsistent legacy report source';
        UPDATE app_private.management_report_release_v2_attempts SET capability_grant_id=(
          SELECT g.capability_grant_id FROM app_data.management_report_capability_grants g
          JOIN app_data.project_memberships pm USING(project_membership_id)
          JOIN app_data.organization_memberships m USING(organization_membership_id)
          WHERE pm.project_id=s.project_id AND m.app_user_id=a.app_user_id AND g.capability_id='view_anonymous_analytics')
        WHERE release_request_id=(SELECT request_id FROM releases_0275 WHERE family='channel' AND project_id=s.project_id AND ordinal=1);
      END IF;
      IF NOT FOUND THEN RAISE EXCEPTION '0288 fault changed no rows'; END IF;
      SET LOCAL session_replication_role=origin;
      PERFORM pg_temp.expire_account_0288(a.app_user_id,a.cycle);
      RAISE EXCEPTION '0288 accepted %',issue;
    EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM IS DISTINCT FROM expected THEN RAISE; END IF;
    END;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR EXISTS(TABLE completion_0288)
      OR EXISTS(TABLE keys_0281) OR EXISTS(TABLE affected_roles_0281)
      OR EXISTS(TABLE changes_0275) OR EXISTS(TABLE changes_0277) OR EXISTS(TABLE keys_0277)
    THEN RAISE EXCEPTION '0288 refused % left personal, membership or organization mutations',issue; END IF;
  END LOOP;
END
$refusals$;

SAVEPOINT late_org_0288;
CREATE FUNCTION pg_temp.fail_final_zone_0288() RETURNS trigger LANGUAGE plpgsql AS $fault$
BEGIN
  IF EXISTS (SELECT FROM personal_remaining_0288 p JOIN actor_0226 a ON a.app_user_id=p.actor_id
    WHERE workspace_present OR contact_present OR revision_count<>0 OR draft_present OR target_present OR receipt_count<>0)
    OR (SELECT count(*) FROM completion_0288)<>1
    OR NOT EXISTS (SELECT FROM contact_roles_0281 r JOIN keys_0281 k USING(workspace_id) WHERE r.deleted_key=k.author_key)
    OR NOT EXISTS (SELECT FROM role_rows_0277 r JOIN keys_0281 k USING(workspace_id) WHERE r.deleted_key=k.author_key)
    OR NOT EXISTS (SELECT FROM app_data.organization_memberships m JOIN keys_0281 k ON k.workspace_id=m.organization_workspace_id
      WHERE m.deleted_author_key=k.author_key)
    OR NOT EXISTS (SELECT FROM history_0275 h JOIN keys_0281 k USING(workspace_id) WHERE h.deleted_author_key=k.author_key AND h.kind='snapshot')
  THEN RAISE EXCEPTION '0288 late fault did not reach personal, membership and all three organization history families'; END IF;
  RAISE EXCEPTION USING ERRCODE='P0288',MESSAGE='0288 simulated final report configuration failure';
END
$fault$;
CREATE TRIGGER fail_final_zone_0288 AFTER UPDATE ON app_private.project_reporting_time_zone_versions
FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_final_zone_0288();
DO $late$
DECLARE saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  BEGIN
    PERFORM pg_temp.expire_account_0288(app_user_id,cycle) FROM actor_0226;
    RAISE EXCEPTION '0288 missed final role fault';
  EXCEPTION WHEN SQLSTATE 'P0288' THEN
    IF SQLERRM<>'0288 simulated final report configuration failure' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR EXISTS(TABLE completion_0288)
    OR EXISTS(TABLE keys_0281) OR EXISTS(TABLE affected_roles_0281)
    OR EXISTS(TABLE changes_0275) OR EXISTS(TABLE changes_0277) OR EXISTS(TABLE keys_0277)
  THEN RAISE EXCEPTION '0288 final organization fault left partial personal, membership or organization data'; END IF;
END
$late$;
ROLLBACK TO late_org_0288;

CREATE TEMP TABLE zone_before_0276 AS
SELECT v.project_id,v.version_number,app_private.project_reporting_time_zone_version_document_v1(v.project_id,v.version_number) AS document
FROM app_private.project_reporting_time_zone_versions v JOIN scope_0275 s ON v.project_id IN (s.project_id,s.other_project_id);
\ir legacy_publisher_replay_controls_0275.sql
\ir joint_report_role_replay_controls_0276.sql
\ir author_report_readers_0232.sql
\ir joint_report_role_replay_guards_0276.sql

-- The common transition changes identity fields only. 0227 also ends the
-- member interval, while the follow-up phase ends open assignments in it.
CREATE TEMP TABLE expected_followup_0288 AS
SELECT r.* FROM followup_before_0281 r WHERE r.workspace_id NOT IN (
  SELECT p.workspace_id FROM personal_0288 p JOIN actor_0226 a ON p.actor_id=a.app_user_id);
UPDATE expected_followup_0288 t SET document=t.document||jsonb_build_object('ended_at',now(),'end_reason','account_expired')
WHERE relation_id='app_data.promotion_target_assignments'::regclass
  AND document->>'app_user_id'=(SELECT app_user_id::text FROM actor_0226) AND document->>'ended_at' IS NULL;
CREATE TEMP TABLE followup_identity_fields_0288 AS
SELECT relation,ARRAY(SELECT field FROM roles_0277 r
  CROSS JOIN LATERAL unnest(ARRAY[r.actor_column,r.key_column]) field WHERE r.relation=s.relation) AS fields
FROM (SELECT DISTINCT relation FROM roles_0277) s;
CREATE TEMP TABLE expected_contacts_0288 AS
SELECT r.* FROM contact_before_0281 r WHERE r.workspace_id NOT IN (
  SELECT p.workspace_id FROM personal_0288 p JOIN actor_0226 a ON p.actor_id=a.app_user_id);

CREATE TEMP VIEW continuing_personal_0288 AS
SELECT jsonb_build_array(to_jsonb(d),d.ctid,
  (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.command_id) FROM app_data.processed_commands c
    WHERE c.app_user_id=p.actor_id AND c.command_id IN (p.contact_id||'-submit',p.contact_id||'-revise',p.draft_id||'-upsert'))
) AS history
FROM personal_0288 p JOIN actor_0226 a ON a.other_id=p.actor_id
JOIN app_data.contact_drafts d ON d.app_user_id=p.actor_id AND d.draft_id=p.draft_id;
CREATE TEMP TABLE continuing_personal_before_0288 AS TABLE continuing_personal_0288;

CREATE TEMP VIEW versions_0288 AS
SELECT jsonb_agg(v ORDER BY v) AS versions FROM (
  SELECT organization_membership_id::text||ctid AS v FROM app_data.organization_memberships
  UNION ALL SELECT relation_id::text||row_key::text||row_version FROM followup_rows_0277
  UNION ALL SELECT relation_id::text||row_id::text||row_version FROM history_0275
  UNION ALL SELECT relation_id::text||row_key::text||row_version FROM contact_roles_0281
) rows;
DO $success$
DECLARE a record; converted record; replay record; saved jsonb; versions jsonb; receipt jsonb;
  original_personal jsonb:=(SELECT to_jsonb(r) FROM personal_remaining_0288 r JOIN actor_0226 b ON b.other_id=r.actor_id);
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  SELECT * INTO STRICT converted FROM pg_temp.expire_account_0288(a.app_user_id,a.cycle);
  SET CONSTRAINTS ALL IMMEDIATE;
  IF converted.expiry->>'deletion_request_id' IS DISTINCT FROM a.cycle::text
    OR converted.expiry->>'workspace_purged_at_utc' IS NULL OR converted.expiry->>'memberships_ended_at_utc' IS NULL
    OR converted.transition IS DISTINCT FROM '{"members_changed":2,"report_rows":74,"followup_rows":33,"followup_roles":37,
      "assignments_ended":2,"contact_authors":30,"contact_editors":31,"contact_feeds":30}'::jsonb
    OR EXISTS (SELECT FROM personal_remaining_0288 p WHERE actor_id=a.app_user_id
      AND (workspace_present OR contact_present OR revision_count<>0 OR draft_present OR target_present OR receipt_count<>0))
    OR original_personal IS DISTINCT FROM (SELECT to_jsonb(r) FROM personal_remaining_0288 r WHERE actor_id=a.other_id)
    OR (SELECT count(*) FROM completion_0288)<>1
    OR EXISTS(TABLE continuing_personal_before_0288 EXCEPT TABLE continuing_personal_0288)
    OR EXISTS(TABLE keys_0281) OR EXISTS(TABLE affected_roles_0281)
    OR EXISTS(TABLE changes_0275) OR EXISTS(TABLE changes_0277) OR EXISTS(TABLE keys_0277)
  THEN RAISE EXCEPTION '0288 joint completed wrong personal or organization extent: %',converted; END IF;
  IF EXISTS (SELECT FROM members_before_0281 b FULL JOIN app_data.organization_memberships m USING(organization_membership_id)
      WHERE CASE WHEN b.app_user_id=a.app_user_id THEN m.app_user_id IS NOT NULL OR m.deleted_author_key IS NULL
        OR (to_jsonb(b)||jsonb_build_object('inactive_from_utc',coalesce(b.inactive_from_utc,now())))-'app_user_id'-'deleted_author_key'
          IS DISTINCT FROM to_jsonb(m)-'app_user_id'-'deleted_author_key'
      ELSE to_jsonb(b) IS DISTINCT FROM to_jsonb(m) END)
    OR EXISTS (SELECT FROM history_before_0275 b FULL JOIN history_0275 h USING(relation_id,row_id)
      WHERE CASE WHEN b.actor_id=a.app_user_id THEN h.actor_id IS NOT NULL OR h.deleted_author_key IS NULL
        OR b.document-'requested_by_app_user_id'-'created_by_app_user_id'-'deleted_author_key'
          IS DISTINCT FROM h.document-'requested_by_app_user_id'-'created_by_app_user_id'-'deleted_author_key'
      ELSE b.document IS DISTINCT FROM h.document END)
    OR EXISTS (SELECT FROM expected_followup_0288 b FULL JOIN followup_rows_0277 f USING(relation_id,row_key)
      JOIN followup_identity_fields_0288 i ON i.relation=coalesce(b.relation_id,f.relation_id)
      WHERE b.document-(i.fields||ARRAY['deleted_organization_workspace_id']) IS DISTINCT FROM
        f.document-(i.fields||ARRAY['deleted_organization_workspace_id']))
    OR EXISTS (SELECT FROM role_rows_0277 f JOIN expected_followup_0288 b USING(relation_id,row_key)
      WHERE CASE WHEN (b.document->>f.actor_column)::uuid=a.app_user_id THEN f.actor_id IS NOT NULL OR f.deleted_key IS NULL
      ELSE f.actor_id IS DISTINCT FROM (b.document->>f.actor_column)::uuid
        OR f.deleted_key IS DISTINCT FROM (b.document->>f.key_column)::uuid END)
    OR EXISTS (SELECT FROM expected_contacts_0288 b FULL JOIN contact_roles_0281 v USING(relation_id,row_key)
      WHERE CASE WHEN b.actor_id=a.app_user_id THEN v.actor_id IS NOT NULL OR v.deleted_key IS NULL
        OR b.document-ARRAY['app_user_id','revised_by_app_user_id','deleted_author_key','deleted_editor_key']
          IS DISTINCT FROM v.document-ARRAY['app_user_id','revised_by_app_user_id','deleted_author_key','deleted_editor_key']
      ELSE b.document IS DISTINCT FROM v.document END)
    OR (SELECT count(DISTINCT deleted_key) FROM organization_roles_0281 WHERE workspace_id IN (a.org_id,a.second_org_id))<>2
    OR EXISTS (SELECT FROM organization_roles_0281 r WHERE r.workspace_id IN (a.org_id,a.second_org_id) AND r.deleted_key IS NOT NULL
      AND NOT EXISTS (SELECT FROM app_data.organization_memberships m WHERE m.organization_workspace_id=r.workspace_id
        AND m.deleted_author_key=r.deleted_key AND m.app_user_id IS NULL AND m.inactive_from_utc IS NOT NULL))
    OR EXISTS (SELECT FROM organization_roles_0281 WHERE workspace_id IN (a.org_id,a.second_org_id) AND deleted_key IS NOT NULL
      GROUP BY workspace_id HAVING count(DISTINCT deleted_key)<>1 OR count(DISTINCT family)<>4)
    OR EXISTS (TABLE calculated_before_0281 EXCEPT TABLE calculated_reports_0281)
    OR EXISTS (TABLE calculated_reports_0281 EXCEPT TABLE calculated_before_0281)
  THEN RAISE EXCEPTION '0288 joint expiry changed surviving organization identities, facts or reports'; END IF;

  saved:=pg_temp.fixture_database_state();
  SELECT v.versions INTO STRICT versions FROM versions_0288 v;
  SELECT to_jsonb(r) INTO STRICT receipt FROM completion_0288 r;
  SELECT * INTO STRICT replay FROM pg_temp.expire_account_0288(a.app_user_id,a.cycle);
  IF replay.expiry IS DISTINCT FROM converted.expiry OR replay.transition IS DISTINCT FROM
      '{"members_changed":0,"report_rows":0,"followup_rows":0,"followup_roles":0,"assignments_ended":0,
        "contact_authors":0,"contact_editors":0,"contact_feeds":0}'::jsonb
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR versions IS DISTINCT FROM (SELECT v.versions FROM versions_0288 v)
    OR receipt IS DISTINCT FROM (SELECT to_jsonb(r) FROM completion_0288 r)
  THEN RAISE EXCEPTION '0288 combined replay resampled keys, rewrote a receipt or changed facts'; END IF;
END
$success$;
SELECT pg_temp.check_replays_0275(true);
SELECT pg_temp.check_other_replays_0276(true);
SAVEPOINT continued_reads_0288;
SELECT pg_temp.check_reads_0275(false);
ROLLBACK TO continued_reads_0288;

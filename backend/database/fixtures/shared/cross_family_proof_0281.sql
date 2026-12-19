-- Capture the configuration owner's original response for the existing
-- real replay probe. The extra contact-only project has no expiring release.
CREATE TEMP TABLE zone_before_0276 AS
SELECT v.project_id,v.version_number,app_private.project_reporting_time_zone_version_document_v1(v.project_id,v.version_number) AS document
FROM app_private.project_reporting_time_zone_versions v JOIN scope_0275 s ON v.project_id IN (s.project_id,s.other_project_id);
\ir legacy_publisher_replay_controls_0275.sql
\ir joint_report_role_replay_controls_0276.sql

DO $preflight$
DECLARE a record; contact record; s record; issue text; expected text; saved jsonb:=(SELECT state FROM before_0281);
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  SELECT * INTO STRICT s FROM scope_0275;
  SELECT * INTO STRICT contact FROM contacts_seed_0281 c WHERE c.author_id=a.app_user_id AND c.project_id=s.project_id
    AND c.period_key='current_period' AND c.ordinal=1;
  FOREACH issue IN ARRAY ARRAY['wrong feed project','wrong feed actor','wrong first editor','editor outside interval',
    'follow-up outside interval','wrong follow-up receipt','wrong report grant','wrong export grant'] LOOP
    BEGIN
      SET LOCAL session_replication_role=replica;
      expected:='0281 inconsistent or unproved contact source';
      CASE issue
        WHEN 'wrong feed project' THEN
          UPDATE app_data.change_feed SET project_id=s.other_project_id WHERE aggregate_id=contact.contact_id;
        WHEN 'wrong feed actor' THEN
          UPDATE app_data.change_feed SET app_user_id=a.other_id WHERE aggregate_id=contact.contact_id;
        WHEN 'wrong first editor' THEN
          UPDATE app_data.contact_revisions SET revised_by_app_user_id=a.app_user_id
          WHERE revision_number=1 AND contact_id=(
            SELECT c.contact_id FROM contacts_seed_0281 c
            WHERE c.author_id=a.other_id AND c.project_id=s.project_id LIMIT 1);
        WHEN 'editor outside interval' THEN
          UPDATE app_data.contact_revisions SET revised_at_utc=(
            SELECT min(active_from_utc)-interval '1 second' FROM app_data.organization_memberships
            WHERE app_user_id=a.app_user_id AND organization_workspace_id=a.org_id)
          WHERE contact_id=(SELECT contact_id FROM editor_controls_0281 WHERE editor_id=a.app_user_id) AND revision_number=2;
        WHEN 'follow-up outside interval' THEN
          expected:='0281 follow-up role outside member interval';
          UPDATE app_data.promotion_target_access_events SET occurred_at=(
            SELECT min(active_from_utc)-interval '1 second' FROM app_data.organization_memberships
            WHERE app_user_id=a.app_user_id AND organization_workspace_id=a.org_id)
          WHERE workspace_id=a.org_id AND actor_app_user_id=a.app_user_id;
          IF NOT FOUND THEN RAISE EXCEPTION '0281 no synthetic access event for period fault'; END IF;
        WHEN 'wrong follow-up receipt' THEN
          expected:='0277 inconsistent follow-up source';
          UPDATE app_data.promotion_target_creation_requests SET actor_app_user_id=a.other_id,request_id='0281-wrong-creation'
          WHERE promotion_target_id=(SELECT person FROM samples_0277 WHERE label='org_a');
        WHEN 'wrong report grant' THEN
          expected:='0275 inconsistent legacy report source';
          UPDATE app_private.management_report_release_v2_attempts SET capability_grant_id=(
            SELECT g.capability_grant_id FROM app_data.management_report_capability_grants g
            JOIN app_data.project_memberships pm USING(project_membership_id)
            JOIN app_data.organization_memberships m USING(organization_membership_id)
            WHERE pm.project_id=s.project_id AND m.app_user_id=a.app_user_id AND g.capability_id='view_anonymous_analytics')
          WHERE release_request_id=(SELECT request_id FROM releases_0275 WHERE family='channel' AND project_id=s.project_id AND ordinal=1);
        WHEN 'wrong export grant' THEN
          expected:='0276 inconsistent report role source';
          UPDATE app_private.management_report_snapshot_export_events SET view_capability_grant_id=export_capability_grant_id
          WHERE project_id=s.project_id AND requested_by_app_user_id=a.app_user_id;
      END CASE;
      SET LOCAL session_replication_role=origin;
      PERFORM pg_temp.unlink_cross_family_0281(a.app_user_id,a.cycle);
      RAISE EXCEPTION '0281 accepted %',issue;
    EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM IS DISTINCT FROM expected THEN RAISE; END IF;
    END;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
      OR EXISTS(TABLE keys_0281) OR EXISTS(TABLE affected_roles_0281)
      OR EXISTS(TABLE changes_0275) OR EXISTS(TABLE changes_0277) OR EXISTS(TABLE keys_0277)
    THEN RAISE EXCEPTION '0281 rejected % left a partial family transition',issue; END IF;
  END LOOP;
END
$preflight$;

SAVEPOINT late_failure_0281;
CREATE FUNCTION pg_temp.fail_final_zone_0281() RETURNS trigger LANGUAGE plpgsql AS $fault$
BEGIN
  IF NOT EXISTS (SELECT FROM contact_roles_0281 r JOIN keys_0281 k USING(workspace_id) WHERE r.deleted_key=k.author_key)
    OR NOT EXISTS (SELECT FROM role_rows_0277 r JOIN keys_0281 k USING(workspace_id) WHERE r.deleted_key=k.author_key)
    OR NOT EXISTS (SELECT FROM app_data.organization_memberships m JOIN keys_0281 k ON k.workspace_id=m.organization_workspace_id
      WHERE m.deleted_author_key=k.author_key)
    OR NOT EXISTS (SELECT FROM history_0275 h JOIN keys_0281 k USING(workspace_id) WHERE h.deleted_author_key=k.author_key AND h.kind='snapshot')
  THEN RAISE EXCEPTION '0281 late fault did not reach all three history families'; END IF;
  RAISE EXCEPTION USING ERRCODE='P0281',MESSAGE='0281 simulated final report configuration failure';
END
$fault$;
CREATE TRIGGER fail_final_zone_0281 AFTER UPDATE ON app_private.project_reporting_time_zone_versions FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_final_zone_0281();
DO $atomic$
BEGIN
  BEGIN
    PERFORM pg_temp.unlink_cross_family_0281(app_user_id,cycle) FROM actor_0226;
    RAISE EXCEPTION '0281 missed final role fault';
  EXCEPTION WHEN SQLSTATE 'P0281' THEN NULL; END;
  IF (SELECT state FROM before_0281) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS(TABLE keys_0281) OR EXISTS(TABLE affected_roles_0281)
    OR EXISTS(TABLE changes_0275) OR EXISTS(TABLE changes_0277) OR EXISTS(TABLE keys_0277)
  THEN RAISE EXCEPTION '0281 final fault left partial data'; END IF;
END
$atomic$;
ROLLBACK TO late_failure_0281;

\ir author_report_readers_0232.sql
\ir joint_report_role_replay_guards_0276.sql
CREATE TEMP TABLE expected_followup_0281 AS TABLE followup_before_0281;
UPDATE expected_followup_0281 t SET document=t.document||jsonb_build_object('ended_at',now(),'end_reason','account_expired')
WHERE relation_id='app_data.promotion_target_assignments'::regclass
  AND document->>'app_user_id'=(SELECT app_user_id::text FROM actor_0226) AND document->>'ended_at' IS NULL;
CREATE TEMP TABLE followup_identity_fields_0281 AS
SELECT relation,ARRAY(SELECT field FROM roles_0277 r
  CROSS JOIN LATERAL unnest(ARRAY[r.actor_column,r.key_column]) field WHERE r.relation=s.relation) AS fields
FROM (SELECT DISTINCT relation FROM roles_0277) s;
CREATE TEMP VIEW versions_0281 AS
SELECT jsonb_agg(v ORDER BY v) AS versions FROM (
  SELECT organization_membership_id::text||ctid AS v FROM app_data.organization_memberships
  UNION ALL SELECT relation_id::text||row_key::text||row_version FROM followup_rows_0277
  UNION ALL SELECT relation_id::text||row_id::text||row_version FROM history_0275
  UNION ALL SELECT relation_id::text||row_key::text||row_version FROM contact_roles_0281
) rows;

DO $success$
DECLARE a record; converted record; replay record; saved jsonb; versions jsonb;
  changed_tables text[]:=ARRAY['app_data.organization_memberships','app_data.contacts','app_data.contact_revisions','app_data.change_feed']
    ||ARRAY(SELECT DISTINCT relation::text FROM roles_0277)||ARRAY(SELECT relation::text FROM history_relations_0275);
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  SELECT * INTO STRICT converted FROM pg_temp.unlink_cross_family_0281(a.app_user_id,a.cycle);
  IF (converted.members_changed,converted.report_rows,converted.followup_rows,converted.followup_roles,converted.assignments_ended,converted.contact_authors,converted.contact_editors,converted.contact_feeds)
    IS DISTINCT FROM (2::bigint,74::bigint,33::bigint,37::bigint,2::bigint,30::bigint,31::bigint,30::bigint)
    OR EXISTS(TABLE keys_0281) OR EXISTS(TABLE affected_roles_0281)
    OR EXISTS(TABLE changes_0275) OR EXISTS(TABLE changes_0277) OR EXISTS(TABLE keys_0277)
  THEN RAISE EXCEPTION '0281 wrong role extent: %',converted; END IF;
  saved:=pg_temp.fixture_database_state();
  IF saved-changed_tables IS DISTINCT FROM (SELECT state FROM before_0281)-changed_tables
    OR EXISTS (SELECT FROM members_before_0281 b FULL JOIN app_data.organization_memberships m USING(organization_membership_id)
      WHERE CASE WHEN b.app_user_id=a.app_user_id THEN m.app_user_id IS NOT NULL OR m.deleted_author_key IS NULL
        OR to_jsonb(b)-'app_user_id'-'deleted_author_key' IS DISTINCT FROM to_jsonb(m)-'app_user_id'-'deleted_author_key'
      ELSE to_jsonb(b) IS DISTINCT FROM to_jsonb(m) END)
    OR EXISTS (SELECT FROM history_before_0275 b FULL JOIN history_0275 h USING(relation_id,row_id)
      WHERE CASE WHEN b.actor_id=a.app_user_id THEN h.actor_id IS NOT NULL OR h.deleted_author_key IS NULL
        OR b.document-'requested_by_app_user_id'-'created_by_app_user_id'-'deleted_author_key'
          IS DISTINCT FROM h.document-'requested_by_app_user_id'-'created_by_app_user_id'-'deleted_author_key'
      ELSE b.document IS DISTINCT FROM h.document END)
    OR EXISTS (SELECT FROM expected_followup_0281 b FULL JOIN followup_rows_0277 f USING(relation_id,row_key)
      JOIN followup_identity_fields_0281 i ON i.relation=coalesce(b.relation_id,f.relation_id)
      WHERE b.document-(i.fields||ARRAY['deleted_organization_workspace_id']) IS DISTINCT FROM
        f.document-(i.fields||ARRAY['deleted_organization_workspace_id']))
    OR EXISTS (SELECT FROM role_rows_0277 f JOIN followup_before_0281 b USING(relation_id,row_key)
      WHERE CASE WHEN (b.document->>f.actor_column)::uuid=a.app_user_id THEN f.actor_id IS NOT NULL OR f.deleted_key IS NULL
        ELSE f.actor_id IS DISTINCT FROM (b.document->>f.actor_column)::uuid
          OR f.deleted_key IS DISTINCT FROM (b.document->>f.key_column)::uuid END)
    OR EXISTS (SELECT FROM contact_before_0281 b FULL JOIN contact_roles_0281 c USING(relation_id,row_key)
      WHERE CASE WHEN b.actor_id=a.app_user_id THEN c.actor_id IS NOT NULL OR c.deleted_key IS NULL
        OR b.document-ARRAY['app_user_id','revised_by_app_user_id','deleted_author_key','deleted_editor_key']
          IS DISTINCT FROM c.document-ARRAY['app_user_id','revised_by_app_user_id','deleted_author_key','deleted_editor_key']
      ELSE b.document IS DISTINCT FROM c.document END)
    OR (SELECT count(DISTINCT deleted_key) FROM organization_roles_0281 WHERE workspace_id IN (a.org_id,a.second_org_id))<>2
    OR EXISTS (SELECT FROM organization_roles_0281 r WHERE r.workspace_id IN (a.org_id,a.second_org_id) AND r.deleted_key IS NOT NULL
      AND NOT EXISTS (SELECT FROM app_data.organization_memberships m WHERE m.organization_workspace_id=r.workspace_id
        AND m.deleted_author_key=r.deleted_key AND m.app_user_id IS NULL AND m.inactive_from_utc IS NOT NULL))
    OR EXISTS (SELECT FROM organization_roles_0281 WHERE workspace_id IN (a.org_id,a.second_org_id) AND deleted_key IS NOT NULL
      GROUP BY workspace_id HAVING count(DISTINCT deleted_key)<>1 OR count(DISTINCT family)<>4)
    OR EXISTS (TABLE calculated_before_0281 EXCEPT TABLE calculated_reports_0281)
    OR EXISTS (TABLE calculated_reports_0281 EXCEPT TABLE calculated_before_0281)
    OR (SELECT count(*) FROM calculated_reports_0281)<>3
    OR EXISTS (SELECT FROM editor_controls_0281 e JOIN app_data.contacts c USING(contact_id)
      JOIN app_data.contact_revisions v ON v.contact_id=c.contact_id AND v.revision_number=2
      WHERE CASE WHEN e.author_id=a.app_user_id THEN c.app_user_id IS NOT NULL OR c.deleted_author_key IS NULL
        OR v.revised_by_app_user_id IS DISTINCT FROM e.editor_id OR v.deleted_editor_key IS NOT NULL
      ELSE c.app_user_id IS DISTINCT FROM e.author_id OR c.deleted_author_key IS NOT NULL
        OR v.revised_by_app_user_id IS NOT NULL OR v.deleted_editor_key IS NULL END)
  THEN RAISE EXCEPTION '0281 changed a report, non-identity fact, author grouping or independent editor'; END IF;

  SELECT v.versions INTO STRICT versions FROM versions_0281 v;
  PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  SELECT * INTO STRICT replay FROM pg_temp.unlink_cross_family_0281(a.app_user_id,a.cycle);
  IF (replay.members_changed,replay.report_rows,replay.followup_rows,replay.followup_roles,replay.assignments_ended,
    replay.contact_authors,replay.contact_editors,replay.contact_feeds)
    IS DISTINCT FROM (0::bigint,0::bigint,0::bigint,0::bigint,0::bigint,0::bigint,0::bigint,0::bigint)
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM (SELECT v.versions FROM versions_0281 v)
  THEN RAISE EXCEPTION '0281 replay resampled identities or updated row versions'; END IF;
END
$success$;

SELECT pg_temp.check_replays_0275(true);
SELECT pg_temp.check_other_replays_0276(true);
SAVEPOINT continuing_report_reads_0281;
SELECT pg_temp.check_reads_0275(false);
ROLLBACK TO continuing_report_reads_0281;

\ir consecutive_authors_0284.sql

-- The same continuing member publishes subsequent calendars while the
-- deleted contact authors participate through the exact organization keys.
CREATE TEMP TABLE successor_week_0281(family text,project_id uuid,request_id uuid,receipt jsonb);
DO $successor$
DECLARE s record; w record; request uuid; result jsonb; replay jsonb; saved jsonb;
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  FOR w IN TABLE week_requests_0276 LOOP
    request:=gen_random_uuid();
    EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||w.family||'_week_v2')
      INTO STRICT result USING request,s.owner_id,w.project_id;
    IF result->>'result_status' IS DISTINCT FROM 'approved'
      OR result->>'compared_snapshot_id' IS DISTINCT FROM w.receipt->>'released_snapshot_id'
    THEN RAISE EXCEPTION '0281 % subsequent calendar lost previous report',w.family; END IF;
    INSERT INTO successor_week_0281 VALUES(w.family,w.project_id,request,result);
    saved:=pg_temp.fixture_database_state();
    EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||w.family||'_week_v2')
      INTO STRICT replay USING request,s.owner_id,w.project_id;
    IF replay IS DISTINCT FROM result OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
    THEN RAISE EXCEPTION '0281 successor replay changed data'; END IF;
  END LOOP;
  IF (SELECT count(*) FROM successor_week_0281)<>6 OR EXISTS(TABLE calculated_before_0281 EXCEPT TABLE calculated_reports_0281)
  THEN RAISE EXCEPTION '0281 incomplete report continuation or altered contribution protection'; END IF;
END
$successor$;

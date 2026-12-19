CREATE TEMP TABLE before_0276 AS SELECT pg_temp.fixture_database_state() AS state;
CREATE TEMP TABLE members_before_0276 AS TABLE app_data.organization_memberships;
CREATE TEMP TABLE history_before_0275 AS TABLE history_0275;
CREATE TEMP VIEW versions_0276 AS
SELECT jsonb_agg(v ORDER BY v) AS versions FROM (
  SELECT organization_membership_id::text||ctid AS v FROM app_data.organization_memberships
  UNION ALL SELECT relation_id::text||row_id::text||row_version FROM history_0275
) rows;

-- Capture actual configuration responses independently of publication rows.
CREATE TEMP VIEW zone_documents_0276 AS
SELECT v.project_id,v.version_number,app_private.project_reporting_time_zone_version_document_v1(v.project_id,v.version_number) AS document
FROM app_private.project_reporting_time_zone_versions v
JOIN scope_0275 s ON v.project_id IN (s.project_id,s.other_project_id);
CREATE TEMP TABLE zone_before_0276 AS TABLE zone_documents_0276;
CREATE TEMP VIEW zone_states_0276 AS
SELECT v.project_id,r.reference_at,app_private.read_project_reporting_time_zone_v1(v.project_id,r.reference_at) AS document
FROM app_private.project_reporting_time_zone_versions v JOIN scope_0275 s ON v.project_id IN (s.project_id,s.other_project_id)
CROSS JOIN LATERAL unnest(ARRAY[v.effective_from_utc-interval '1 microsecond',v.effective_from_utc]) r(reference_at)
WHERE v.version_number=2;
CREATE TEMP TABLE zone_states_before_0276 AS TABLE zone_states_0276;
CREATE TEMP VIEW opt_in_states_0276 AS
SELECT p.project_id,app_private.read_management_follow_up_consent_opt_in_v1(s.owner_id,p.project_id,'follow_up_consent_ratio@1') AS document
FROM scope_0275 s CROSS JOIN LATERAL unnest(ARRAY[s.project_id,s.other_project_id]) p(project_id);
CREATE TEMP TABLE opt_in_before_0276 AS TABLE opt_in_states_0276;

DO $preflight$
DECLARE s record; issue text; saved jsonb:=(SELECT state FROM before_0276);
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  IF (SELECT count(*) FROM history_0275 WHERE actor_id=s.actor_id AND kind IN ('attempt','snapshot','replacement','delegated'))<>45
    OR (SELECT count(*) FROM history_0275 WHERE actor_id=s.actor_id AND kind='week')<>6
    OR (SELECT count(*) FROM history_0275 WHERE actor_id=s.actor_id AND kind='access')<>18
    OR (SELECT count(*) FROM history_0275 WHERE actor_id=s.actor_id AND kind='opt_in')<>3
    OR (SELECT count(*) FROM history_0275 WHERE actor_id=s.actor_id AND kind='zone')<>2
    OR (SELECT sum(reference_count) FROM pg_temp.direct_account_fk_counts_0254(s.actor_id)) IS DISTINCT FROM 77::numeric
    OR EXISTS (SELECT FROM additional_authorization_0276
      WHERE (workspace_id IN (s.org_id,s.other_org_id)
        OR s.actor_id IN (actor_id,member_actor,project_actor,grant_actor,view_actor))
        AND (valid_source IS NOT TRUE OR (s.actor_id IN (actor_id,member_actor,project_actor,grant_actor,view_actor) AND ended IS NOT TRUE)))
    OR EXISTS (SELECT FROM zone_scope_0276 WHERE (workspace_id IN (s.org_id,s.other_org_id) OR actor_id=s.actor_id)
      AND valid_key_scope IS NOT TRUE)
  THEN RAISE EXCEPTION '0276 incomplete initial joint report roles'; END IF;

  FOREACH issue IN ARRAY ARRAY['wrong view grant','wrong consent actor','wrong week organization','personal project zone'] LOOP
    BEGIN
      SET LOCAL session_replication_role=replica;
      IF issue='wrong view grant' THEN
        UPDATE app_private.management_report_snapshot_export_events SET view_capability_grant_id=export_capability_grant_id
        WHERE project_id=s.project_id AND requested_by_app_user_id=s.actor_id;
      ELSIF issue='wrong consent actor' THEN
        UPDATE app_private.management_follow_up_consent_opt_in_versions SET requested_by_app_user_id=s.owner_id
        WHERE project_id=s.project_id AND requested_by_app_user_id=s.actor_id;
      ELSIF issue='wrong week organization' THEN
        UPDATE app_private.management_channel_week_v2_releases SET organization_workspace_id=s.other_org_id
        WHERE project_id=s.project_id AND requested_by_app_user_id=s.actor_id;
      ELSE
        UPDATE app_private.project_reporting_time_zone_versions SET project_id=(
          SELECT p.project_id FROM app_data.projects p JOIN app_data.workspaces w USING(workspace_id)
          WHERE w.personal_owner_app_user_id=s.owner_id AND p.is_personal_default)
        WHERE project_id=s.project_id AND requested_by_app_user_id=s.actor_id;
      END IF;
      SET LOCAL session_replication_role=origin;
      PERFORM pg_temp.unlink_report_roles_0276(s.actor_id,s.cycle);
      RAISE EXCEPTION '0276 accepted invalid %',issue;
    EXCEPTION WHEN SQLSTATE '55000' THEN
      IF SQLERRM<>'0276 inconsistent report role source' THEN RAISE; END IF;
    END;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR EXISTS (TABLE changes_0275)
    THEN RAISE EXCEPTION '0276 rejected % left partial changes',issue; END IF;
  END LOOP;
END
$preflight$;

SAVEPOINT late_failure_0276;
CREATE FUNCTION pg_temp.fail_zone_0276() RETURNS trigger LANGUAGE plpgsql AS $fault$
BEGIN
  IF NOT EXISTS (SELECT FROM scope_0275 s JOIN app_data.organization_memberships m
      ON m.organization_workspace_id=CASE WHEN NEW.project_id=s.project_id THEN s.org_id
        WHEN NEW.project_id=s.other_project_id THEN s.other_org_id END
      WHERE m.deleted_author_key=NEW.deleted_author_key
        AND (SELECT count(DISTINCT h.kind) FROM history_0275 h
          WHERE h.workspace_id=m.organization_workspace_id AND h.deleted_author_key=m.deleted_author_key
            AND h.kind IN ('week','access','snapshot'))=3)
  THEN RAISE EXCEPTION '0276 injected fault did not reach all earlier roles'; END IF;
  RAISE EXCEPTION USING ERRCODE='P0276',MESSAGE='0276 simulated last configuration failure';
END
$fault$;
CREATE TRIGGER late_failure_0276 AFTER UPDATE ON app_private.project_reporting_time_zone_versions
FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_zone_0276();
DO $atomic$
BEGIN
  BEGIN
    PERFORM pg_temp.unlink_report_roles_0276(actor_id,cycle) FROM scope_0275;
    RAISE EXCEPTION '0276 missed final role failure';
  EXCEPTION WHEN SQLSTATE 'P0276' THEN NULL; END;
  IF (SELECT state FROM before_0276) IS DISTINCT FROM pg_temp.fixture_database_state() OR EXISTS (TABLE changes_0275)
  THEN RAISE EXCEPTION '0276 partial changes after configuration fault'; END IF;
END
$atomic$;
ROLLBACK TO late_failure_0276;

-- Reuse the real old release/replacement replay probes before the transition
-- (the additional roles have independent request contracts).
\ir legacy_publisher_replay_controls_0275.sql
\ir joint_report_role_replay_controls_0276.sql
SELECT pg_temp.check_replays_0275(true);
SELECT pg_temp.check_other_replays_0276(true);

DO $success$
DECLARE s record; saved jsonb; observed_versions jsonb;
  changed_tables text[]:=ARRAY['app_data.organization_memberships']||ARRAY(SELECT relation::text FROM history_relations_0275);
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  IF pg_temp.unlink_report_roles_0276(s.actor_id,s.cycle)<>76 OR EXISTS (TABLE changes_0275)
  THEN RAISE EXCEPTION '0276 incomplete joint transition'; END IF;
  saved:=pg_temp.fixture_database_state();
  IF saved-changed_tables IS DISTINCT FROM (SELECT state FROM before_0276)-changed_tables
    OR EXISTS (SELECT FROM members_before_0276 b FULL JOIN app_data.organization_memberships m USING(organization_membership_id)
      WHERE CASE WHEN b.app_user_id=s.actor_id THEN m.app_user_id IS NOT NULL OR m.deleted_author_key IS NULL
        OR to_jsonb(b)-'app_user_id'-'deleted_author_key' IS DISTINCT FROM to_jsonb(m)-'app_user_id'-'deleted_author_key'
      ELSE to_jsonb(b) IS DISTINCT FROM to_jsonb(m) END)
    OR EXISTS (SELECT FROM history_before_0275 b FULL JOIN history_0275 r USING(relation_id,row_id)
      WHERE CASE WHEN b.actor_id=s.actor_id THEN r.actor_id IS NOT NULL OR r.deleted_author_key IS NULL
        OR b.document-'requested_by_app_user_id'-'created_by_app_user_id'-'deleted_author_key'
          IS DISTINCT FROM r.document-'requested_by_app_user_id'-'created_by_app_user_id'-'deleted_author_key'
      ELSE b.document IS DISTINCT FROM r.document END)
    OR (SELECT count(DISTINCT deleted_author_key) FROM history_0275
      WHERE workspace_id IN (s.org_id,s.other_org_id) AND deleted_author_key IS NOT NULL)<>2
    OR EXISTS (SELECT FROM history_0275 WHERE workspace_id IN (s.org_id,s.other_org_id)
      AND deleted_author_key IS NOT NULL GROUP BY workspace_id
      HAVING count(DISTINCT deleted_author_key)<>1 OR count(DISTINCT kind)<>8)
    OR EXISTS (SELECT FROM history_0275 h WHERE h.workspace_id IN (s.org_id,s.other_org_id)
      AND h.deleted_author_key IS NOT NULL AND NOT EXISTS (
      SELECT FROM app_data.organization_memberships m WHERE m.organization_workspace_id=h.workspace_id AND m.deleted_author_key=h.deleted_author_key))
    OR EXISTS (SELECT FROM history_0275 h WHERE h.workspace_id IN (s.org_id,s.other_org_id)
      AND h.deleted_author_key IS NOT NULL AND position(s.actor_id::text IN h.document::text)>0)
    OR EXISTS (SELECT FROM additional_authorization_0276 a
      WHERE (a.workspace_id IN (s.org_id,s.other_org_id) OR a.deleted_author_key IN (
        SELECT m.deleted_author_key FROM app_data.organization_memberships m
        JOIN members_before_0276 b USING(organization_membership_id) WHERE b.app_user_id=s.actor_id))
        AND (a.valid_source IS NOT TRUE OR (a.deleted_author_key IS NOT NULL AND a.ended IS NOT TRUE)))
    OR EXISTS (SELECT FROM zone_scope_0276 z WHERE z.workspace_id IN (s.org_id,s.other_org_id)
      AND z.valid_key_scope IS NOT TRUE)
  THEN RAISE EXCEPTION '0276 changed facts outside one organization identity per role'; END IF;
  SELECT versions INTO STRICT observed_versions FROM versions_0276;
  PERFORM app_private.expire_due_account_workspace_and_memberships_v1(s.actor_id,s.cycle);
  IF pg_temp.unlink_report_roles_0276(s.actor_id,s.cycle)<>0 OR EXISTS (TABLE changes_0275)
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR observed_versions IS DISTINCT FROM (SELECT versions FROM versions_0276)
  THEN RAISE EXCEPTION '0276 joint transition replay changed facts'; END IF;
END
$success$;

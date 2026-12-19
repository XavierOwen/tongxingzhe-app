CREATE TEMP TABLE before_0275 AS SELECT pg_temp.fixture_database_state() AS state;
CREATE TEMP TABLE members_before_0275 AS TABLE app_data.organization_memberships;
CREATE TEMP TABLE history_before_0275 AS TABLE history_0275;
CREATE TEMP VIEW versions_0275 AS
SELECT jsonb_agg(v ORDER BY v) AS versions FROM (
  SELECT organization_membership_id::text||ctid AS v FROM app_data.organization_memberships
  UNION ALL SELECT relation_id::text||row_id::text||row_version FROM history_0275
) rows;

DO $preflight$
DECLARE s record; a record; b record; bad text; saved jsonb:=(SELECT state FROM before_0275);
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  SELECT * INTO STRICT a FROM releases_0275 WHERE family='channel' AND project_id=s.project_id AND ordinal=1;
  SELECT * INTO STRICT b FROM releases_0275 WHERE family='channel' AND project_id=s.project_id AND ordinal=2;

  -- Restored databases also contain independent committed report history.
  -- Exact counts and source completeness here concern the two seeded organizations.
  IF (SELECT count(*) FROM releases_0275)<>28 OR (SELECT count(*) FROM replacements_0275)<>11
    OR (SELECT count(*) FROM history_0275 WHERE workspace_id IN (s.org_id,s.other_org_id))<>75 OR (SELECT count(*) FROM history_0275 WHERE actor_id=s.actor_id)<>45
    OR (SELECT sum(reference_count) FROM pg_temp.direct_account_fk_counts_0254(s.actor_id)) IS DISTINCT FROM 48::numeric
    OR EXISTS (SELECT FROM authorization_0275 WHERE workspace_id IN (s.org_id,s.other_org_id)
      AND (valid_source IS NOT TRUE OR (actor_id=s.actor_id AND ended IS NOT TRUE)))
    OR EXISTS (SELECT FROM snapshots_with_source_0275 WHERE workspace_id IN (s.org_id,s.other_org_id) AND valid_source IS NOT TRUE)
    OR EXISTS (SELECT FROM delegated_with_source_0275 WHERE workspace_id IN (s.org_id,s.other_org_id) AND valid_source IS NOT TRUE)
    OR EXISTS (SELECT FROM replacement_sources_0275 WHERE workspace_id IN (s.org_id,s.other_org_id) AND valid_pair IS NOT TRUE)
  THEN RAISE EXCEPTION '0275 missing or inconsistent initial report chain'; END IF;

  BEGIN
    UPDATE app_private.management_report_snapshots SET created_by_app_user_id=s.owner_id WHERE snapshot_id=a.snapshot_id;
    RAISE EXCEPTION '0275 unauthorized snapshot rewrite';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'management report release history is immutable' THEN RAISE; END IF; END;
  BEGIN
    UPDATE app_private.management_current_city_report_release_attempts SET requested_by_app_user_id=s.owner_id
    WHERE requested_by_app_user_id=s.actor_id AND project_id=s.project_id;
    RAISE EXCEPTION '0275 unauthorized current city rewrite';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'current city report release history is immutable' THEN RAISE; END IF; END;

  FOREACH bad IN ARRAY ARRAY['outgoing snapshot','incoming snapshot','other delegate','missing trusted attempt','wrong grant','other replacement project'] LOOP
    BEGIN
      SET LOCAL session_replication_role=replica;
      IF bad='outgoing snapshot' THEN
        UPDATE app_private.management_report_snapshots SET created_by_app_user_id=s.owner_id WHERE snapshot_id=a.snapshot_id;
      ELSIF bad='incoming snapshot' THEN
        UPDATE app_private.management_report_snapshots SET created_by_app_user_id=s.actor_id WHERE snapshot_id=b.snapshot_id;
      ELSIF bad='other delegate' THEN
        UPDATE app_private.management_report_release_attempts SET requested_by_app_user_id=s.owner_id WHERE release_request_id=a.request_id;
      ELSIF bad='missing trusted attempt' THEN
        DELETE FROM app_private.management_report_release_v2_attempts WHERE release_request_id=a.request_id;
      ELSIF bad='wrong grant' THEN
        UPDATE app_private.management_report_release_v2_attempts SET capability_grant_id=(
          SELECT g.capability_grant_id FROM app_data.management_report_capability_grants g JOIN app_data.project_memberships pm USING(project_membership_id)
          JOIN app_data.organization_memberships m USING(organization_membership_id)
          WHERE pm.project_id=s.project_id AND m.app_user_id=s.actor_id AND g.capability_id='view_anonymous_analytics')
        WHERE release_request_id=a.request_id;
      ELSE
        UPDATE app_private.management_report_snapshot_replacements SET replacement_snapshot_id=(
          SELECT snapshot_id FROM releases_0275 WHERE project_id=s.other_project_id AND family='channel' AND ordinal=1)
        WHERE superseded_snapshot_id=a.snapshot_id;
      END IF;
      SET LOCAL session_replication_role=origin;
      PERFORM pg_temp.unlink_legacy_publisher_0275(s.actor_id,s.cycle);
      RAISE EXCEPTION '0275 accepted invalid %',bad;
    EXCEPTION WHEN SQLSTATE '55000' THEN
      IF SQLERRM<>'0275 inconsistent legacy report source' THEN RAISE; END IF;
    END;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR EXISTS (TABLE changes_0275)
    THEN RAISE EXCEPTION '0275 rejection % left partial history',bad; END IF;
  END LOOP;
END
$preflight$;

SAVEPOINT late_failure_0275;
CREATE FUNCTION pg_temp.fail_snapshot_0275() RETURNS trigger LANGUAGE plpgsql AS $fault$
BEGIN
  IF NOT EXISTS (SELECT FROM history_0275 WHERE kind='replacement' AND deleted_author_key IS NOT NULL
      AND workspace_id IN (SELECT org_id FROM scope_0275 UNION ALL SELECT other_org_id FROM scope_0275))
    OR NOT EXISTS (SELECT FROM history_0275 WHERE kind='attempt' AND deleted_author_key IS NOT NULL
      AND workspace_id IN (SELECT org_id FROM scope_0275 UNION ALL SELECT other_org_id FROM scope_0275))
  THEN RAISE EXCEPTION '0275 late fault did not reach converted rows'; END IF;
  RAISE EXCEPTION USING ERRCODE='P0275',MESSAGE='0275 simulated snapshot failure';
END
$fault$;
CREATE TRIGGER late_failure_0275 AFTER UPDATE ON app_private.management_report_snapshots
FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_snapshot_0275();
DO $atomic$
BEGIN
  BEGIN
    PERFORM pg_temp.unlink_legacy_publisher_0275(actor_id,cycle) FROM scope_0275;
    RAISE EXCEPTION '0275 missed snapshot fault';
  EXCEPTION WHEN SQLSTATE 'P0275' THEN NULL; END;
  IF (SELECT state FROM before_0275) IS DISTINCT FROM pg_temp.fixture_database_state() OR EXISTS (TABLE changes_0275)
  THEN RAISE EXCEPTION '0275 partial history after snapshot fault'; END IF;
END
$atomic$;
ROLLBACK TO late_failure_0275;

-- The replay control must run once under the original, non-null identities.
\ir legacy_publisher_replay_controls_0275.sql
SELECT pg_temp.check_replays_0275(true);
SAVEPOINT before_reads_0275;
SELECT pg_temp.check_reads_0275(false);
ROLLBACK TO before_reads_0275;
DO $success$
DECLARE s record; saved jsonb; observed_versions jsonb;
  changed_tables text[]:=ARRAY['app_data.organization_memberships']||ARRAY(SELECT relation::text FROM history_relations_0275);
BEGIN
  SELECT * INTO STRICT s FROM scope_0275;
  IF pg_temp.unlink_legacy_publisher_0275(s.actor_id,s.cycle)<>47 OR EXISTS (TABLE changes_0275)
  THEN RAISE EXCEPTION '0275 wrong transition extent'; END IF;
  saved:=pg_temp.fixture_database_state();
  IF saved-changed_tables IS DISTINCT FROM (SELECT state FROM before_0275)-changed_tables
    OR EXISTS (SELECT FROM members_before_0275 b FULL JOIN app_data.organization_memberships m USING(organization_membership_id)
      WHERE CASE WHEN b.app_user_id=s.actor_id THEN m.app_user_id IS NOT NULL OR m.deleted_author_key IS NULL
        OR to_jsonb(b)-'app_user_id'-'deleted_author_key' IS DISTINCT FROM to_jsonb(m)-'app_user_id'-'deleted_author_key'
      ELSE to_jsonb(b) IS DISTINCT FROM to_jsonb(m) END)
    OR EXISTS (SELECT FROM history_before_0275 b FULL JOIN history_0275 r USING(relation_id,row_id)
      WHERE CASE WHEN b.actor_id=s.actor_id THEN r.actor_id IS NOT NULL OR r.deleted_author_key IS NULL
        OR b.document-'requested_by_app_user_id'-'created_by_app_user_id'-'deleted_author_key'
          IS DISTINCT FROM r.document-'requested_by_app_user_id'-'created_by_app_user_id'-'deleted_author_key'
      ELSE b.document IS DISTINCT FROM r.document END)
    OR EXISTS (SELECT FROM authorization_0275 WHERE workspace_id IN (s.org_id,s.other_org_id)
      AND (valid_source IS NOT TRUE OR (deleted_author_key IS NOT NULL AND ended IS NOT TRUE)))
    OR EXISTS (SELECT FROM snapshots_with_source_0275 WHERE workspace_id IN (s.org_id,s.other_org_id) AND valid_source IS NOT TRUE)
    OR EXISTS (SELECT FROM delegated_with_source_0275 WHERE workspace_id IN (s.org_id,s.other_org_id) AND valid_source IS NOT TRUE)
    OR EXISTS (SELECT FROM replacement_sources_0275 WHERE workspace_id IN (s.org_id,s.other_org_id) AND valid_pair IS NOT TRUE)
    OR (SELECT count(DISTINCT deleted_author_key) FROM history_0275 WHERE workspace_id IN (s.org_id,s.other_org_id))<>2
    OR EXISTS (SELECT FROM history_0275 WHERE deleted_author_key IS NOT NULL AND workspace_id IN (s.org_id,s.other_org_id) GROUP BY workspace_id HAVING count(DISTINCT deleted_author_key)<>1)
  THEN RAISE EXCEPTION '0275 changed report lineage or attribution outside intended rows'; END IF;
  SELECT versions INTO STRICT observed_versions FROM versions_0275;
  PERFORM app_private.expire_due_account_workspace_and_memberships_v1(s.actor_id,s.cycle);
  IF pg_temp.unlink_legacy_publisher_0275(s.actor_id,s.cycle)<>0 OR EXISTS (TABLE changes_0275)
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR observed_versions IS DISTINCT FROM (SELECT versions FROM versions_0275)
  THEN RAISE EXCEPTION '0275 transition replay changed history'; END IF;
END
$success$;

CREATE TEMP TABLE before_0274 AS SELECT pg_temp.fixture_database_state() AS state;
CREATE TEMP TABLE members_before_0274 AS TABLE app_data.organization_memberships;
CREATE TEMP TABLE audit_before_0274 AS TABLE audit_0274;
CREATE TEMP TABLE readers_0274 AS
SELECT family,reader,
  CASE family WHEN 'consent' THEN 'list_authorized_management_follow_up_consent_snapshots_v1'
    ELSE 'list_authorized_management_'||family||'_report_snapshots_v1' END AS directory
FROM pg_temp.fixture_0164_families()
UNION ALL SELECT 'channel','read_authorized_management_report_snapshot_v1','list_authorized_management_report_snapshots_v1';

CREATE FUNCTION pg_temp.denied_access_0274() RETURNS void LANGUAGE plpgsql AS $denied$
DECLARE s record; r record; call_sql text; saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT s FROM scope_0274;
  FOR r IN SELECT sn.project_id,sn.snapshot_id,f.reader,f.directory
    FROM snapshots_0274 sn JOIN readers_0274 f USING(family)
  LOOP
    FOREACH call_sql IN ARRAY ARRAY[
      format('SELECT app_private.%I($1,$2,$3)',r.reader),
      format('SELECT app_private.%I($1,$2)',r.directory),
      'SELECT app_private.export_authorized_management_report_snapshot_v1($1,$2,$3)',
      'SELECT app_private.list_authorized_deidentified_location_anomalies_v1($1,$2)'
    ] LOOP
      BEGIN
        EXECUTE call_sql USING s.actor_id,r.project_id,r.snapshot_id;
        RAISE EXCEPTION '0274 expired reader was authorized: %',call_sql;
      EXCEPTION WHEN insufficient_privilege THEN
        IF SQLERRM<>'management report authorization forbidden' THEN RAISE; END IF;
      END;
    END LOOP;
  END LOOP;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0274 denied access changed history'; END IF;
END
$denied$;
SELECT pg_temp.denied_access_0274();

DO $preflight$
DECLARE s record; e record; bad text; saved jsonb:=(SELECT state FROM before_0274);
BEGIN
  SELECT * INTO STRICT s FROM scope_0274;
  SELECT * INTO STRICT e FROM access_sources_0274
  WHERE relation_id='app_private.management_report_snapshot_export_events'::regclass
    AND requested_by_app_user_id=s.actor_id AND project_id=s.project_id AND document->>'result_status'='completed';

  IF (SELECT count(*) FROM snapshots_0274)<>6
    OR (SELECT count(*) FROM audit_0274 WHERE requested_by_app_user_id=s.actor_id)<>18
    OR (SELECT count(*) FROM audit_0274 WHERE requested_by_app_user_id=s.owner_id)<>16
    OR (SELECT sum(reference_count) FROM pg_temp.direct_account_fk_counts_0254(s.actor_id)) IS DISTINCT FROM 21::numeric
    OR EXISTS (SELECT FROM access_sources_0274 a JOIN app_private.management_report_snapshots r
      ON r.snapshot_id=(a.document->>'resolved_snapshot_id')::uuid WHERE r.data_cutoff_utc>a.reference_at)
    OR EXISTS (SELECT FROM audit_relations_0274 a WHERE NOT EXISTS (SELECT FROM audit_0274 t
    WHERE t.relation_id=a.relation AND t.project_id=s.project_id AND t.requested_by_app_user_id=s.actor_id))
    OR EXISTS (SELECT FROM access_sources_0274 WHERE valid_source IS NOT TRUE
      OR (requested_by_app_user_id=s.actor_id AND ended IS NOT TRUE))
    OR (SELECT count(*) FROM audit_0274 t JOIN snapshots_0274 sn
      ON sn.snapshot_id=(t.document->>'requested_snapshot_id')::uuid
      WHERE sn.project_id=s.other_project_id AND t.project_id=s.project_id AND t.requested_by_app_user_id=s.actor_id
        AND t.document->>'result_status'='not_found' AND t.document->>'resolved_snapshot_id' IS NULL)<>2
  THEN RAISE EXCEPTION '0274 incomplete or invalid baseline access history'; END IF;
  BEGIN
    UPDATE app_private.management_report_snapshot_export_events SET requested_by_app_user_id=NULL,deleted_author_key=gen_random_uuid()
      WHERE export_event_id=e.event_id;
    RAISE EXCEPTION '0274 unproved export identity update';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'management report release history is immutable' THEN RAISE; END IF;
  END;

  FOREACH bad IN ARRAY ARRAY['outgoing actor','incoming actor','other org','other owner grant','wrong capability','period upper bound','other snapshot'] LOOP
    BEGIN
      SET LOCAL session_replication_role=replica;
      IF bad='incoming actor' THEN
        UPDATE app_private.management_report_snapshot_export_events SET requested_by_app_user_id=s.actor_id
        WHERE project_id=s.project_id AND requested_by_app_user_id=s.owner_id;
      ELSIF bad='period upper bound' THEN
        UPDATE app_private.management_report_snapshot_export_events SET requested_at_utc=(
          SELECT inactive_from_utc FROM app_data.management_report_capability_grants
          WHERE capability_grant_id=(e.document->>'view_capability_grant_id')::uuid)
        WHERE export_event_id=e.event_id;
      ELSIF bad='other snapshot' THEN
        UPDATE app_private.management_report_snapshot_export_events
        SET requested_snapshot_id=(SELECT snapshot_id FROM snapshots_0274 WHERE project_id=s.other_project_id),
          resolved_snapshot_id=(SELECT snapshot_id FROM snapshots_0274 WHERE project_id=s.other_project_id)
        WHERE export_event_id=e.event_id;
      ELSE
        UPDATE app_private.management_report_snapshot_export_events
        SET requested_by_app_user_id=CASE WHEN bad='outgoing actor' THEN s.owner_id ELSE requested_by_app_user_id END,
          organization_workspace_id=CASE WHEN bad='other org' THEN s.other_org_id ELSE organization_workspace_id END,
          view_capability_grant_id=CASE
            WHEN bad='wrong capability' THEN export_capability_grant_id
            WHEN bad='other owner grant' THEN (SELECT g.capability_grant_id
              FROM app_data.management_report_capability_grants g JOIN app_data.project_memberships pm USING(project_membership_id)
              JOIN app_data.organization_memberships m USING(organization_membership_id)
              WHERE pm.project_id=s.project_id AND m.app_user_id=s.owner_id AND g.capability_id='view_anonymous_analytics')
            ELSE view_capability_grant_id END
        WHERE export_event_id=e.event_id;
      END IF;
      SET LOCAL session_replication_role=origin;
      PERFORM pg_temp.unlink_reader_0274(s.actor_id,s.cycle);
      RAISE EXCEPTION '0274 accepted invalid audit %',bad;
    EXCEPTION WHEN SQLSTATE '55000' THEN
      IF SQLERRM<>'0274 inconsistent audit source' THEN RAISE; END IF;
    END;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR EXISTS (TABLE changes_0274)
    THEN RAISE EXCEPTION '0274 % rejected transition changed state',bad; END IF;
  END LOOP;
END
$preflight$;

SAVEPOINT late_failure_0274;
CREATE FUNCTION pg_temp.fail_export_0274() RETURNS trigger LANGUAGE plpgsql AS $fault$
BEGIN
  IF NOT EXISTS (SELECT FROM audit_0274 WHERE relation_id='app_private.management_interest_report_snapshot_access_events'::regclass
    AND deleted_author_key IS NOT NULL)
  THEN RAISE EXCEPTION '0274 failure did not reach changed history'; END IF;
  RAISE EXCEPTION USING ERRCODE='P0274',MESSAGE='0274 simulated export history fault';
END
$fault$;
CREATE TRIGGER late_failure_0274 AFTER UPDATE ON app_private.management_report_snapshot_export_events
FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_export_0274();
DO $fault$
BEGIN
  BEGIN
    PERFORM pg_temp.unlink_reader_0274(actor_id,cycle) FROM scope_0274;
    RAISE EXCEPTION '0274 missed export fault';
  EXCEPTION WHEN SQLSTATE 'P0274' THEN NULL; END;
  IF (SELECT state FROM before_0274) IS DISTINCT FROM pg_temp.fixture_database_state() OR EXISTS (TABLE changes_0274)
  THEN RAISE EXCEPTION '0274 export fault left partial history'; END IF;
END
$fault$;
ROLLBACK TO late_failure_0274;

CREATE TEMP VIEW versions_0274 AS
SELECT jsonb_agg(v ORDER BY v) AS versions FROM (
  SELECT organization_membership_id::text||ctid AS v FROM app_data.organization_memberships
  UNION ALL SELECT event_id::text||row_version FROM audit_0274
) rows;
DO $success$
DECLARE s record; saved jsonb; observed_versions jsonb; expected int;
  changed_tables text[]:=ARRAY['app_data.organization_memberships']||ARRAY(SELECT relation::text FROM audit_relations_0274);
BEGIN
  SELECT * INTO STRICT s FROM scope_0274;
  SELECT count(*)+2 INTO expected FROM audit_before_0274 WHERE requested_by_app_user_id=s.actor_id;
  IF pg_temp.unlink_reader_0274(s.actor_id,s.cycle)<>expected OR EXISTS (TABLE changes_0274)
  THEN RAISE EXCEPTION '0274 incomplete reader transition'; END IF;
  saved:=pg_temp.fixture_database_state();
  IF saved-changed_tables IS DISTINCT FROM (SELECT state FROM before_0274)-changed_tables
    OR EXISTS (SELECT FROM members_before_0274 b FULL JOIN app_data.organization_memberships m USING(organization_membership_id)
      WHERE CASE WHEN b.app_user_id=s.actor_id THEN m.app_user_id IS NOT NULL OR m.deleted_author_key IS NULL
        OR to_jsonb(b)-'app_user_id'-'deleted_author_key' IS DISTINCT FROM to_jsonb(m)-'app_user_id'-'deleted_author_key'
      ELSE to_jsonb(b) IS DISTINCT FROM to_jsonb(m) END)
    OR EXISTS (SELECT FROM audit_before_0274 b FULL JOIN audit_0274 r USING(relation_id,event_id)
      WHERE CASE WHEN b.requested_by_app_user_id=s.actor_id THEN r.requested_by_app_user_id IS NOT NULL OR r.deleted_author_key IS NULL
        OR b.document-'requested_by_app_user_id'-'deleted_author_key' IS DISTINCT FROM r.document-'requested_by_app_user_id'-'deleted_author_key'
      ELSE b.document IS DISTINCT FROM r.document END)
    OR EXISTS (SELECT FROM access_sources_0274 WHERE valid_source IS NOT TRUE OR (deleted_author_key IS NOT NULL AND ended IS NOT TRUE))
    OR (SELECT count(DISTINCT deleted_author_key) FROM audit_0274)<>2
    OR EXISTS (SELECT FROM audit_0274 WHERE deleted_author_key IS NOT NULL GROUP BY organization_workspace_id
      HAVING count(DISTINCT deleted_author_key)<>1)
  THEN RAISE EXCEPTION '0274 audit representation changed history outside identity'; END IF;
  SELECT versions INTO STRICT observed_versions FROM versions_0274;
  PERFORM app_private.expire_due_account_workspace_and_memberships_v1(s.actor_id,s.cycle);
  IF pg_temp.unlink_reader_0274(s.actor_id,s.cycle)<>0 OR EXISTS (TABLE changes_0274)
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR observed_versions IS DISTINCT FROM (SELECT versions FROM versions_0274)
  THEN RAISE EXCEPTION '0274 replay changed facts or row versions'; END IF;
END
$success$;
SELECT pg_temp.denied_access_0274();

-- Successful reads by a continuing member must still append their own
-- audit. Retained deleted identities must never substitute for current roles.
CREATE TEMP TABLE detached_audit_0274 AS TABLE audit_0274;
DO $continuing$
DECLARE s record; sn record; result jsonb; new_count integer; saved jsonb:=pg_temp.fixture_database_state();
  audit_tables text[]:=ARRAY(SELECT relation::text FROM audit_relations_0274);
BEGIN
  SELECT * INTO STRICT s FROM scope_0274;
  FOR sn IN SELECT * FROM snapshots_0274 JOIN readers_0274 USING(family) LOOP
    EXECUTE format('SELECT app_private.%I($1,$2,$3)',sn.reader)
      INTO STRICT result USING s.owner_id,sn.project_id,sn.snapshot_id;
    IF result->>'result_status' IS DISTINCT FROM 'completed' OR result->'protected_report' IS DISTINCT FROM sn.document
    THEN RAISE EXCEPTION '0274 continuing reader lost original report %',sn.family; END IF;
    EXECUTE format('SELECT app_private.%I($1,$2)',sn.directory) INTO STRICT result USING s.owner_id,sn.project_id;
    IF NOT EXISTS (SELECT FROM jsonb_array_elements(result->'snapshots') item
      WHERE item->>'snapshot_id'=sn.snapshot_id::text)
    THEN RAISE EXCEPTION '0274 continuing directory lost original snapshot %',sn.family; END IF;
    IF sn.family='channel' THEN
      result:=app_private.export_authorized_management_report_snapshot_v1(s.owner_id,sn.project_id,sn.snapshot_id);
      IF result->>'result_status' IS DISTINCT FROM 'completed'
        OR result#>'{export_document,report}' IS DISTINCT FROM sn.document
      THEN RAISE EXCEPTION '0274 continuing export lost original snapshot'; END IF;
    END IF;
  END LOOP;
  SELECT count(*) INTO new_count FROM audit_0274 r WHERE NOT EXISTS (
    SELECT FROM detached_audit_0274 b WHERE (b.relation_id,b.event_id)=(r.relation_id,r.event_id));
  IF new_count<>14 OR EXISTS (SELECT FROM audit_0274 r WHERE NOT EXISTS (
      SELECT FROM detached_audit_0274 b WHERE (b.relation_id,b.event_id)=(r.relation_id,r.event_id))
      AND (r.requested_by_app_user_id IS DISTINCT FROM s.owner_id OR r.deleted_author_key IS NOT NULL))
    OR EXISTS (SELECT FROM detached_audit_0274 b LEFT JOIN audit_0274 r USING(relation_id,event_id) WHERE b.document IS DISTINCT FROM r.document)
    OR saved-audit_tables IS DISTINCT FROM pg_temp.fixture_database_state()-audit_tables
  THEN RAISE EXCEPTION '0274 continuing reads did not append only the expected audits'; END IF;
END
$continuing$;

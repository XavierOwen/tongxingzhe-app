\set ON_ERROR_STOP on
-- Successful execution of the original guards is not a license to update a
-- different member, the report body or a request key.
CREATE TEMP TABLE before_0273 AS SELECT pg_temp.fixture_database_state() AS state;
CREATE TEMP TABLE members_before_0273 AS TABLE app_data.organization_memberships;
CREATE TEMP TABLE releases_before_0273 AS TABLE releases_0273;
CREATE TEMP VIEW versions_0273 AS
SELECT jsonb_agg(v ORDER BY v) AS versions FROM (
  SELECT (organization_membership_id::text||ctid) AS v FROM app_data.organization_memberships
  UNION ALL SELECT release_request_id::text||version_id FROM releases_0273
) rows;
DO $preflight$
DECLARE a record; s record; r record; bad text; original jsonb:=(SELECT state FROM before_0273);
BEGIN
  SELECT * INTO STRICT a FROM publishers_0273 WHERE n=1;
  SELECT * INTO STRICT s FROM scope_0273;
  SELECT * INTO STRICT r FROM releases_0273 WHERE requested_by_app_user_id=a.app_user_id
    AND project_id=s.project_id AND family='channel';
  IF (SELECT count(*) FROM releases_0273 JOIN requests_0273 ON request_id=release_request_id)<>13
    OR EXISTS (SELECT FROM sources_0273 WHERE valid_source IS NOT TRUE)
  THEN RAISE EXCEPTION '0273 invalid initial report chain'; END IF;
  BEGIN
    UPDATE app_data.organization_memberships SET app_user_id=NULL,deleted_author_key=gen_random_uuid()
    WHERE organization_membership_id=r.organization_membership_id;
    RAISE EXCEPTION '0273 unproved membership change';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'membership authorization history is append-only' THEN RAISE; END IF; END;
  BEGIN
    UPDATE app_private.management_channel_week_v2_releases SET requested_by_app_user_id=s.owner_id
    WHERE release_request_id=r.release_request_id;
    RAISE EXCEPTION '0273 unproved publication change';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'management report release history is immutable' THEN RAISE; END IF; END;

  -- Corrupt one synthetic source, restore all triggers, then ask the candidate
  -- to handle the entire account. The second case points *at* the wrong actor.
  FOREACH bad IN ARRAY ARRAY['outgoing','incoming','workspace','sibling','grant','upper bound'] LOOP
    BEGIN
      SET LOCAL session_replication_role=replica;
      IF bad='incoming' THEN
        UPDATE app_private.management_channel_week_v2_releases SET requested_by_app_user_id=a.app_user_id
        WHERE project_id=s.project_id AND requested_by_app_user_id=s.owner_id;
      ELSIF bad='upper bound' THEN
        UPDATE app_data.management_report_capability_grants SET inactive_from_utc=r.data_cutoff_utc
        WHERE capability_grant_id=r.capability_grant_id;
      ELSE
        UPDATE app_private.management_channel_week_v2_releases
        SET requested_by_app_user_id=CASE WHEN bad='outgoing' THEN s.owner_id ELSE requested_by_app_user_id END,
          organization_workspace_id=CASE WHEN bad='workspace' THEN s.other_org_id ELSE organization_workspace_id END,
          project_membership_id=CASE WHEN bad='sibling' THEN (SELECT project_membership_id FROM releases_0273
            WHERE project_id=s.sibling_id) ELSE project_membership_id END,
          capability_grant_id=CASE WHEN bad='grant' THEN (SELECT capability_grant_id
            FROM app_data.management_report_capability_grants WHERE project_membership_id=r.project_membership_id
              AND capability_id='view_anonymous_analytics') ELSE capability_grant_id END
        WHERE release_request_id=r.release_request_id;
      END IF;
      SET LOCAL session_replication_role=origin;
      PERFORM pg_temp.unlink_publisher_0273(a.app_user_id,a.cycle);
      RAISE EXCEPTION '0273 accepted invalid %',bad;
    EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'0273 inconsistent publisher' THEN RAISE; END IF; END;
    IF pg_temp.fixture_database_state() IS DISTINCT FROM original OR EXISTS (TABLE changes_0273)
    THEN RAISE EXCEPTION '0273 % rejection changed state',bad; END IF;
  END LOOP;
END
$preflight$;

SAVEPOINT late_failure_0273;
CREATE FUNCTION pg_temp.fail_last_0273() RETURNS trigger LANGUAGE plpgsql AS $failure$
BEGIN
  IF NOT EXISTS (SELECT FROM releases_0273 WHERE family='channel' AND deleted_author_key IS NOT NULL)
  THEN RAISE EXCEPTION '0273 late failure did not reach changed history'; END IF;
  RAISE EXCEPTION USING ERRCODE='P0273',MESSAGE='0273 late failure';
END
$failure$;
CREATE TRIGGER late_failure_0273 AFTER UPDATE ON app_private.management_original_region_week_v2_releases
FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_last_0273();
DO $atomic$
BEGIN
  BEGIN
    PERFORM pg_temp.unlink_publisher_0273(app_user_id,cycle) FROM publishers_0273 WHERE n=1;
    RAISE EXCEPTION '0273 missed late failure';
  EXCEPTION WHEN SQLSTATE 'P0273' THEN NULL; END;
  IF (SELECT state FROM before_0273) IS DISTINCT FROM pg_temp.fixture_database_state() OR EXISTS (TABLE changes_0273)
  THEN RAISE EXCEPTION '0273 partial changes after final publication failure'; END IF;
END
$atomic$;
ROLLBACK TO late_failure_0273;

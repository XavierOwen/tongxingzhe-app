\set ON_ERROR_STOP on
-- Integrated replay after the real 0227 expiry, with two authors still active.
CREATE TEMP VIEW mixed_report_0232 AS
SELECT app_private.build_management_contact_session_report_v1(
  project_id,app_private.canonicalize_management_report_request_v1(jsonb_build_object(
    'report_id','contact_sessions_by_channel_two_periods','report_version',1)),
  'UTC','2030-01-21 00:00:00+00'::timestamptz) AS report
FROM report_fixture_0227;
CREATE TEMP TABLE mixed_before_0232 AS TABLE mixed_report_0232;
-- Same rows and actor before and after the candidate schema change.
\ir organization_author_purge_0233.sql
\ir author_transition_0232.sql
\ir author_report_readers_0232.sql
\ir joint_conflict_author_0235.sql
DO $mixed$
DECLARE a record; saved jsonb;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  PERFORM app_private.lock_due_account_cycle_v1(a.app_user_id,a.cycle);
  IF pg_temp.unlink_author_0232(a.app_user_id)<>20
  THEN RAISE EXCEPTION 'expected 20 organization contacts for expired actor'; END IF;
  saved := pg_temp.fixture_database_state();
  PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  IF pg_temp.unlink_author_0232(a.app_user_id)<>0
    OR (SELECT report FROM mixed_report_0232) IS DISTINCT FROM (SELECT report FROM mixed_before_0232)
    OR pg_temp.fixture_database_state() IS DISTINCT FROM saved
  THEN RAISE EXCEPTION 'mixed active and deleted authors changed report or expiry replay'; END IF;
END
$mixed$;
\ir report_second_author_expiry_0258.sql
\ir organization_author_purge_0233.sql
\ir restore_author_schema_0232.sql

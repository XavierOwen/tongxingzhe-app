-- The original 0288 success has just checked the exact shared organization
-- keys, all role counts, surviving facts, original personal rows and reports.
-- Add the independent imported targets/merge chain and complete replay proof.
CREATE TEMP TABLE completion_before_0298 AS TABLE completion_0288;
DO $success$
DECLARE a record; replay record; saved jsonb:=pg_temp.fixture_database_state(); versions jsonb:=pg_temp.row_versions_0290();
BEGIN
  SELECT * INTO STRICT a FROM scope_0298 WHERE label='due';
  IF EXISTS (SELECT FROM artifact_rows_0278 r WHERE r.actor_id=a.app_user_id OR a.app_user_id=ANY(r.related_actors)
      OR r.workspace_id=a.workspace_id OR a.workspace_id=ANY(r.related_workspaces))
    OR EXISTS (SELECT FROM generation_refs_0280 r WHERE r.actor_id=a.app_user_id OR r.workspace_id=a.workspace_id
      OR generation_id=(SELECT generation_id FROM terminal_0298 WHERE label='due'))
    OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_requests_v1 WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=a.workspace_id)
    OR NOT pg_temp.empty_proofs_0298()
    OR (SELECT count(*) FROM completion_before_0298)<>1
    OR (SELECT state FROM personal_control_before_0298) IS DISTINCT FROM pg_temp.personal_control_0298()
  THEN RAISE EXCEPTION '0298 successful shared expiry did not remove exact newly seeded private scope or changed B'; END IF;
  SELECT * INTO STRICT replay FROM pg_temp.expire_account_0288(a.app_user_id,a.cycle);
  IF replay.expiry->>'deletion_request_id' IS DISTINCT FROM a.cycle::text
    OR replay.transition IS DISTINCT FROM '{"members_changed":0,"report_rows":0,"followup_rows":0,"followup_roles":0,
      "assignments_ended":0,"contact_authors":0,"contact_editors":0,"contact_feeds":0}'::jsonb
    OR EXISTS(TABLE completion_before_0298 EXCEPT TABLE completion_0288)
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0298 combined replay changed any private or organization row version'; END IF;
  PERFORM pg_temp.replay_personal_0298('control');
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
    OR (SELECT state FROM personal_control_before_0298) IS DISTINCT FROM pg_temp.personal_control_0298()
  THEN RAISE EXCEPTION '0298 continuing private CSV and dispatch replay changed data'; END IF;
END
$success$;

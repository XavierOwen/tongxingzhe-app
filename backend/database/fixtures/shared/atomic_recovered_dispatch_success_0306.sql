-- The previous unmodified 0288 proof checks the exact two organization
-- author keys, four role families, private completion and surviving reports.
CREATE TEMP TABLE completion_before_0306 AS TABLE completion_0288;
DO $success$
DECLARE a record; p record; x record; replay record;
  saved jsonb:=pg_temp.fixture_database_state(); versions jsonb:=pg_temp.row_versions_0290();
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  SELECT * INTO STRICT p FROM scope_0280 WHERE label='due';
  SELECT * INTO STRICT x FROM cycles_0304;
  IF a.cycle IS DISTINCT FROM x.current_cycle OR p.cycle IS DISTINCT FROM x.old_cycle
    OR (SELECT count(*) FROM completed_cycles_0306 WHERE deletion_request_id=x.current_cycle)<>6
    OR EXISTS (SELECT FROM completed_cycles_0306 WHERE deletion_request_id=x.old_cycle)
    OR (SELECT count(*) FROM completion_before_0306)<>1
    OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_requests_v1 WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_units_v1 WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM generation_refs_0280 WHERE actor_id=a.app_user_id OR workspace_id=p.workspace_id)
    OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=p.workspace_id)
    OR EXISTS(TABLE old_cycle_before_0306 EXCEPT ALL TABLE old_cycle_0306)
    OR EXISTS(TABLE old_cycle_0306 EXCEPT ALL TABLE old_cycle_before_0306)
    OR (SELECT state FROM personal_control_before_0306) IS DISTINCT FROM pg_temp.personal_control_0306()
    OR NOT pg_temp.empty_proofs_0306()
  THEN RAISE EXCEPTION '0306 current-cycle expiry left dispatch history or changed the recovered cycle or independent owner'; END IF;
  SELECT * INTO STRICT replay FROM pg_temp.expire_account_0288(a.app_user_id,x.current_cycle);
  PERFORM pg_temp.reject_expiry_0306(x.old_cycle,'22023','account expiry cycle conflict');
  PERFORM pg_temp.replay_control_0306();
  IF replay.expiry->>'deletion_request_id' IS DISTINCT FROM x.current_cycle::text
    OR replay.transition IS DISTINCT FROM '{"members_changed":0,"report_rows":0,"followup_rows":0,"followup_roles":0,
      "assignments_ended":0,"contact_authors":0,"contact_editors":0,"contact_feeds":0}'::jsonb
    OR EXISTS(TABLE completion_before_0306 EXCEPT TABLE completion_0288)
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0306 second-cycle joint replay, old-cycle rejection or B replay changed business or lifecycle versions'; END IF;
END
$success$;

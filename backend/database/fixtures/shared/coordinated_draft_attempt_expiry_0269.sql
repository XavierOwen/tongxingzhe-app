-- Exercise the actual coordinator before either child receipt exists.
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id=(SELECT cycle FROM draft_attempt_scope_0267);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM draft_attempt_scope_0267);
SET LOCAL session_replication_role=origin;

DO $coordinator$
DECLARE
  a record;
  completed record;
  replay record;
  original jsonb;
BEGIN
  SELECT * INTO STRICT a FROM draft_attempt_scope_0267;
  IF NOT EXISTS (SELECT FROM app_data.contact_drafts WHERE app_user_id=a.app_user_id
      AND draft_id='0267-draft' AND content->>'sourceAttemptId'='0267-attempt')
    OR NOT EXISTS (SELECT FROM app_data.contact_attempts WHERE app_user_id=a.app_user_id
      AND attempt_id='0267-attempt' AND linked_contact_id IS NULL)
    OR EXISTS (SELECT FROM app_private.account_draft_purge_completions_v1 WHERE deletion_request_id=a.cycle)
    OR EXISTS (SELECT FROM app_private.account_contact_purge_completions_v1 WHERE deletion_request_id=a.cycle)
  THEN RAISE EXCEPTION '0269 coordinated expiry requires a linked draft and unprocessed attempt'; END IF;
  SELECT * INTO STRICT completed FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  SET CONSTRAINTS ALL IMMEDIATE;

  IF NOT EXISTS (
      SELECT FROM app_private.account_draft_purge_completions_v1 d
      JOIN app_private.account_contact_purge_completions_v1 c USING(deletion_request_id)
      JOIN app_private.personal_workspace_purge_completions_v1 w USING(deletion_request_id)
      WHERE deletion_request_id=a.cycle AND w.purged_at_utc=completed.workspace_purged_at_utc
        AND d.purged_at_utc<=c.purged_at_utc AND c.purged_at_utc<=w.purged_at_utc
    ) OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.contact_drafts WHERE app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_data.contact_attempts WHERE app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_data.change_feed WHERE app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_data.processed_commands WHERE app_user_id=a.app_user_id)
  THEN RAISE EXCEPTION '0269 coordinated expiry did not remove both histories in dependency order'; END IF;

  original:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  IF completed IS DISTINCT FROM replay OR original IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0269 clean coordinator replay changed state'; END IF;
END
$coordinator$;

SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id=(SELECT cycle FROM draft_attempt_scope_0267);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM draft_attempt_scope_0267);
SET LOCAL session_replication_role=origin;

DO $draft_dependency$
DECLARE
  a record;
  original jsonb;
  saved_attempt jsonb;
  saved_feed jsonb;
  saved_attempt_receipt jsonb;
  final_state jsonb;
  draft_purged record;
  attempt_purged record;
  draft_replay record;
  attempt_replay record;
BEGIN
  SELECT * INTO STRICT a FROM draft_attempt_scope_0267;
  IF NOT EXISTS (SELECT FROM app_data.contact_drafts WHERE app_user_id=a.app_user_id
      AND draft_id='0267-draft' AND content->>'sourceAttemptId'='0267-attempt')
    OR NOT EXISTS (SELECT FROM app_data.contact_attempts WHERE app_user_id=a.app_user_id AND attempt_id='0267-attempt'
      AND linked_contact_id IS NULL)
  THEN RAISE EXCEPTION '0267 missing genuine draft-to-attempt history'; END IF;
  SELECT to_jsonb(t) INTO STRICT saved_attempt FROM app_data.contact_attempts t WHERE attempt_id='0267-attempt';
  SELECT to_jsonb(f) INTO STRICT saved_feed FROM app_data.change_feed f WHERE app_user_id=a.app_user_id
    AND change_type='contact.attempt.submitted' AND aggregate_id='0267-attempt';
  SELECT to_jsonb(c) INTO STRICT saved_attempt_receipt FROM app_data.processed_commands c
  WHERE app_user_id=a.app_user_id AND command_id='0267-attempt';
  original:=pg_temp.fixture_database_state();

  BEGIN
    PERFORM app_private.purge_due_personal_contact_history_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0267 accepted contact history cleanup before drafts';
  EXCEPTION WHEN object_not_in_prerequisite_state THEN
    IF SQLERRM<>'personal contact dependencies remain' THEN RAISE; END IF;
  END;
  IF original IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0267 declined cleanup changed rows'; END IF;

  SELECT * INTO STRICT draft_purged FROM app_private.purge_due_account_drafts_v1(a.app_user_id,a.cycle);
  IF draft_purged.purged_at_utc IS NULL
    OR EXISTS (SELECT FROM app_data.contact_drafts WHERE app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_data.change_feed WHERE app_user_id=a.app_user_id AND change_type='draft.upserted')
    OR EXISTS (SELECT FROM app_data.processed_commands WHERE app_user_id=a.app_user_id AND command_id='0267-draft')
    OR NOT EXISTS (SELECT FROM app_data.contact_attempts t WHERE to_jsonb(t)=saved_attempt)
    OR NOT EXISTS (SELECT FROM app_data.change_feed f WHERE to_jsonb(f)=saved_feed)
    OR NOT EXISTS (SELECT FROM app_data.processed_commands c WHERE to_jsonb(c)=saved_attempt_receipt)
  THEN RAISE EXCEPTION '0267 clearing the draft changed its source attempt'; END IF;

  SELECT * INTO STRICT attempt_purged FROM app_private.purge_due_personal_contact_history_v1(a.app_user_id,a.cycle);
  IF attempt_purged.purged_at_utc IS NULL
    OR EXISTS (SELECT FROM app_data.contact_attempts WHERE app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_data.change_feed WHERE app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_data.processed_commands WHERE app_user_id=a.app_user_id)
  THEN RAISE EXCEPTION '0267 clearing source attempt after drafts was incomplete'; END IF;
  final_state:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT draft_replay FROM app_private.purge_due_account_drafts_v1(a.app_user_id,a.cycle);
  SELECT * INTO STRICT attempt_replay FROM app_private.purge_due_personal_contact_history_v1(a.app_user_id,a.cycle);
  IF draft_purged IS DISTINCT FROM draft_replay OR attempt_purged IS DISTINCT FROM attempt_replay
    OR final_state IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0267 ordered cleanup replay changed preserved state'; END IF;
END
$draft_dependency$;

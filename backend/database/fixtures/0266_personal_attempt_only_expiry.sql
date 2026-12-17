\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?check_0221_attempt_only}
CREATE TEMP TABLE attempt_scope_0266 AS TABLE public.fixture_0221_attempt_only;
CREATE TEMP TABLE draft_attempt_scope_0267 AS TABLE public.fixture_0221_attempt_draft;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0222_due_personal_contact_history'
  THEN RAISE EXCEPTION '0266 requires an upgraded 0222 database'; END IF;
END
$upgrade$;
\else
CREATE TEMP TABLE attempt_scope_0266 AS
SELECT c.*,subject,gen_random_uuid() AS cycle,NULL::uuid AS cursor
FROM (VALUES ('attempt-owner'),('contact-owner')) AS subjects(subject)
CROSS JOIN LATERAL app_data.bootstrap_personal_context('https://synthetic-0266.example.test',subject) c;

DO $seed$
DECLARE owner record; control record; attempt_result record; contact_result record;
BEGIN
  SELECT * INTO STRICT owner FROM attempt_scope_0266 WHERE subject='attempt-owner';
  SELECT * INTO STRICT control FROM attempt_scope_0266 WHERE subject='contact-owner';
  SELECT * INTO STRICT attempt_result FROM app_data.apply_contact_attempt_submit(
    owner.app_user_id,'0266-shared-command',1,'contact.attempt.submit.v1','device','0266-shared-key',0,
    jsonb_build_object('attemptId','0266-shared-key','workspaceId',owner.workspace_id,'projectId',owner.project_id,
      'occurredAtUtc','2030-01-08T17:00:00Z','occurredTimeZone','UTC','channel','voice_call')
  );
  SELECT * INTO STRICT contact_result FROM app_data.apply_contact_submit_v3(
    control.app_user_id,'0266-shared-command',1,'contact.submit.v1','device','0266-shared-key',0,
    jsonb_build_object('contactId','0266-shared-key','workspaceId',control.workspace_id,'projectId',control.project_id,
      'questionnaireVersionId',control.questionnaire_version_id,'occurredAtUtc','2030-01-08T17:00:00Z',
      'occurredTimeZone','UTC','channel','voice_call','location',jsonb_build_object('kind','not_applicable'),
      'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,'targetLinks','[]'::jsonb)
  );
  IF attempt_result.result_code IS DISTINCT FROM 'accepted' OR contact_result.result_code IS DISTINCT FROM 'accepted'
    OR attempt_result.server_cursor IS NULL OR contact_result.server_cursor IS NULL
    OR attempt_result.server_cursor=contact_result.server_cursor
  THEN RAISE EXCEPTION '0266 two independent normal writes were not accepted'; END IF;
  UPDATE attempt_scope_0266 SET cursor=attempt_result.server_cursor::uuid WHERE app_user_id=owner.app_user_id;
  UPDATE attempt_scope_0266 SET cursor=contact_result.server_cursor::uuid WHERE app_user_id=control.app_user_id;
  PERFORM app_private.request_account_deletion_v1(owner.app_user_id,owner.cycle);
END
$seed$;
\ir shared/seed_draft_attempt_dependency_0267.sql

\if :{?seed_0221_attempt_only}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0221_pending_account_contact_sync'
  THEN RAISE EXCEPTION '0266 requires a populated 0221 database'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0221_attempt_only AS TABLE attempt_scope_0266;
CREATE TABLE public.fixture_0221_attempt_draft AS TABLE draft_attempt_scope_0267;
COMMIT;
\quit
\endif
\endif

SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE app_user_id=(SELECT app_user_id FROM attempt_scope_0266 WHERE subject='attempt-owner');
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM attempt_scope_0266 WHERE subject='attempt-owner');
SET LOCAL session_replication_role=origin;

DO $expiry$
DECLARE
  owner record;
  control record;
  original jsonb;
  after_purge jsonb;
  receipt record;
  replay record;
BEGIN
  SELECT * INTO STRICT owner FROM attempt_scope_0266 WHERE subject='attempt-owner';
  SELECT * INTO STRICT control FROM attempt_scope_0266 WHERE subject='contact-owner';
  IF EXISTS (SELECT FROM app_data.contacts WHERE workspace_id=owner.workspace_id)
    OR NOT EXISTS (SELECT FROM app_data.contact_attempts
      WHERE app_user_id=owner.app_user_id AND attempt_id='0266-shared-key' AND linked_contact_id IS NULL)
    OR NOT EXISTS (SELECT FROM app_data.contacts WHERE app_user_id=control.app_user_id AND contact_id='0266-shared-key')
    OR NOT EXISTS (SELECT FROM app_data.change_feed
      WHERE cursor_token=owner.cursor AND change_type='contact.attempt.submitted' AND aggregate_id='0266-shared-key')
    OR NOT EXISTS (SELECT FROM app_data.change_feed
      WHERE cursor_token=control.cursor AND change_type='contact.submitted' AND aggregate_id='0266-shared-key')
    OR (SELECT count(*) FROM app_data.processed_commands WHERE command_id='0266-shared-command'
      AND server_cursor IN (owner.cursor,control.cursor))<>2
  THEN RAISE EXCEPTION '0266 expected two separately scoped facts with the same key'; END IF;

  original:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT receipt FROM app_private.purge_due_personal_contact_history_v1(owner.app_user_id,owner.cycle);
  after_purge:=pg_temp.fixture_database_state();
  IF receipt.deletion_request_id IS DISTINCT FROM owner.cycle OR receipt.purged_at_utc IS NULL
    OR EXISTS (SELECT FROM app_data.contact_attempts WHERE app_user_id=owner.app_user_id)
    OR EXISTS (SELECT FROM app_data.change_feed WHERE cursor_token=owner.cursor)
    OR EXISTS (SELECT FROM app_data.processed_commands WHERE app_user_id=owner.app_user_id AND command_id='0266-shared-command')
    OR original->'app_data.contacts' IS DISTINCT FROM after_purge->'app_data.contacts'
    OR original->'app_data.contact_revisions' IS DISTINCT FROM after_purge->'app_data.contact_revisions'
    OR after_purge->'app_data.change_feed' IS DISTINCT FROM (
      SELECT coalesce(jsonb_agg(row_data ORDER BY row_data::text),'[]'::jsonb)
      FROM jsonb_array_elements(original->'app_data.change_feed') f(row_data)
      WHERE row_data->>'cursor_token'<>owner.cursor::text
    ) OR after_purge->'app_data.processed_commands' IS DISTINCT FROM (
      SELECT coalesce(jsonb_agg(row_data ORDER BY row_data::text),'[]'::jsonb)
      FROM jsonb_array_elements(original->'app_data.processed_commands') c(row_data)
      WHERE (row_data->>'app_user_id',row_data->>'command_id')
        IS DISTINCT FROM (owner.app_user_id::text,'0266-shared-command')
    )
  THEN RAISE EXCEPTION '0266 purged incorrect scope or lost a different event family'; END IF;

  SELECT * INTO STRICT replay FROM app_private.purge_due_personal_contact_history_v1(owner.app_user_id,owner.cycle);
  IF receipt IS DISTINCT FROM replay OR after_purge IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0266 replay changed completed attempt cleanup'; END IF;
END
$expiry$;
\ir shared/prove_draft_attempt_dependency_0267.sql
ROLLBACK;

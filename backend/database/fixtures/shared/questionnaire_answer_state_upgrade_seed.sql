\set ON_ERROR_STOP on
\ir database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

DO $baseline$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0183_questionnaire_answer_value_required' THEN
    RAISE EXCEPTION 'questionnaire answer state upgrade requires the real 0183 baseline';
  END IF;
END
$baseline$;

CREATE TABLE public.fixture_0183_questionnaire_answer_state_case (
  context jsonb NOT NULL,
  published_draft_id uuid NOT NULL,
  published_version_id uuid NOT NULL,
  publish_request_id text NOT NULL,
  published_document jsonb NOT NULL,
  published_read_document jsonb NOT NULL,
  published_replay_document jsonb NOT NULL,
  published_receipt jsonb NOT NULL,
  valid_submit_contact_id text NOT NULL,
  valid_submit_command_id text NOT NULL,
  valid_submit_payload jsonb NOT NULL,
  valid_submit_result jsonb NOT NULL,
  valid_submit_replay_result jsonb NOT NULL,
  valid_submit_command jsonb NOT NULL,
  v2_draft_id text NOT NULL,
  v2_draft_command_id text NOT NULL,
  v2_draft_payload jsonb NOT NULL,
  v2_draft_result jsonb NOT NULL,
  v2_draft_replay_result jsonb NOT NULL,
  v2_draft_command jsonb NOT NULL,
  v3_draft_id text NOT NULL,
  v3_draft_command_id text NOT NULL,
  v3_draft_payload jsonb NOT NULL,
  v3_draft_result jsonb NOT NULL,
  v3_draft_replay_result jsonb NOT NULL,
  v3_draft_command jsonb NOT NULL
);

DO $legacy_questionnaire$
DECLARE
  context_row record;
  draft_document jsonb;
  published_document jsonb;
  published_read_document jsonb;
  published_replay_document jsonb;
  published_receipt jsonb;
  definition jsonb := jsonb_build_array(jsonb_build_object(
    'question_id', 'consent',
    'position', 1,
    'prompt', 'Consent?',
    'type', 'boolean',
    'required', false,
    'allow_unknown', true,
    'allow_refused', true,
    'allow_not_applicable', true
  ));
  published_draft_id uuid;
  version_id uuid;
  publish_request_value constant text := 'pre-0184-answer-state-publish';
  valid_payload jsonb;
  valid_result jsonb;
  valid_replay_result jsonb;
  valid_command jsonb;
  valid_contact_id constant text := 'pre-0184-valid-false-contact';
  valid_command_id constant text := 'pre-0184-valid-false-submit';
  malformed_submit_payload jsonb;
  malformed_state_before jsonb;
  malformed_state_after jsonb;
  rejected_column text;
  v2_payload jsonb;
  v2_result jsonb;
  v2_replay_result jsonb;
  v2_command jsonb;
  v3_payload jsonb;
  v3_result jsonb;
  v3_replay_result jsonb;
  v3_command jsonb;
BEGIN
  SELECT * INTO STRICT context_row FROM app_data.bootstrap_personal_context(
    'https://synthetic-0183-answer-state-upgrade.example.test', 'owner'
  );

  SELECT created.draft INTO STRICT draft_document
  FROM app_data.create_questionnaire_draft(
    context_row.app_user_id, context_row.workspace_id,
    context_row.project_id, NULL
  ) AS created;
  SELECT updated.draft INTO STRICT draft_document
  FROM app_data.update_questionnaire_draft(
    context_row.app_user_id, context_row.workspace_id,
    context_row.project_id, (draft_document->>'draft_id')::uuid,
    1, definition
  ) AS updated;
  published_draft_id := (draft_document->>'draft_id')::uuid;
  SELECT created.publication INTO STRICT published_document
  FROM app_data.publish_questionnaire_draft(
    context_row.app_user_id, context_row.workspace_id,
    context_row.project_id, published_draft_id, 2,
    publish_request_value, 'Pre-0184 answer state publication'
  ) AS created;
  version_id := (published_document#>>'{summary,questionnaire_version_id}')::uuid;
  SELECT read_row.questionnaire_definition INTO STRICT published_read_document
  FROM app_data.read_published_questionnaire(
    context_row.app_user_id, context_row.workspace_id,
    context_row.project_id, version_id
  ) AS read_row;
  SELECT replay.publication INTO STRICT published_replay_document
  FROM app_data.publish_questionnaire_draft(
    context_row.app_user_id, context_row.workspace_id,
    context_row.project_id, published_draft_id, 2,
    publish_request_value, 'Pre-0184 answer state publication'
  ) AS replay;
  SELECT to_jsonb(request_row) INTO STRICT published_receipt
  FROM app_data.questionnaire_publish_requests AS request_row
  WHERE request_row.app_user_id = context_row.app_user_id
    AND request_row.request_id = publish_request_value;
  IF published_document IS DISTINCT FROM published_replay_document
    OR published_read_document IS DISTINCT FROM published_document->'questionnaire' THEN
    RAISE EXCEPTION '0183 baseline did not preserve publication exact replay';
  END IF;

  valid_payload := jsonb_build_object(
    'contactId', valid_contact_id,
    'workspaceId', context_row.workspace_id,
    'projectId', context_row.project_id,
    'questionnaireVersionId', version_id,
    'occurredAtUtc', '2030-04-01T18:00:00Z',
    'occurredTimeZone', 'UTC',
    'channel', 'voice_call',
    'channelDetail', NULL,
    'location', jsonb_build_object('kind', 'not_applicable'),
    'reachCount', 1,
    'interestLevel', 2,
    'targetLinks', '[]'::jsonb,
    'answers', jsonb_build_array(jsonb_build_object(
      'questionId', 'consent', 'state', 'answered',
      'type', 'boolean', 'value', false
    ))
  );
  SELECT to_jsonb(result_row) INTO STRICT valid_result
  FROM app_data.apply_contact_submit_v3(
    context_row.app_user_id, valid_command_id, 1,
    'contact.submit.v1', '0183-upgrade-device', valid_contact_id, 0,
    valid_payload
  ) AS result_row;
  SELECT to_jsonb(result_row) INTO STRICT valid_replay_result
  FROM app_data.apply_contact_submit_v3(
    context_row.app_user_id, valid_command_id, 1,
    'contact.submit.v1', '0183-upgrade-device', valid_contact_id, 0,
    valid_payload
  ) AS result_row;
  SELECT to_jsonb(command_row) INTO STRICT valid_command
  FROM app_data.processed_commands AS command_row
  WHERE command_row.app_user_id = context_row.app_user_id
    AND command_row.command_id = valid_command_id;
  IF valid_result->>'result_code' IS DISTINCT FROM 'accepted'
    OR valid_replay_result->>'result_code' IS DISTINCT FROM 'duplicate'
    OR valid_replay_result->>'server_cursor' IS DISTINCT FROM valid_result->>'server_cursor'
    OR NOT EXISTS (
      SELECT 1 FROM app_data.contact_answers AS stored_answer
      WHERE stored_answer.contact_id = valid_contact_id
        AND stored_answer.revision_number = 1
        AND stored_answer.question_id = 'consent'
        AND stored_answer.answer_state = 'answered'
        AND stored_answer.boolean_value = false
    ) THEN
    RAISE EXCEPTION '0183 baseline valid false submit did not accept/store/replay: %, %',
      valid_result, valid_replay_result;
  END IF;

  malformed_submit_payload := jsonb_set(
    valid_payload || jsonb_build_object('contactId', 'pre-0184-malformed-submit'),
    '{answers}',
    jsonb_build_array(jsonb_build_object(
      'questionId', 'consent', 'type', 'boolean', 'value', false
    ))
  );
  malformed_state_before := pg_temp.fixture_database_state();
  BEGIN
    PERFORM * FROM app_data.apply_contact_submit_v3(
      context_row.app_user_id, 'pre-0184-malformed-submit', 1,
      'contact.submit.v1', '0183-upgrade-device', 'pre-0184-malformed-submit', 0,
      malformed_submit_payload
    );
  EXCEPTION WHEN not_null_violation THEN
    GET STACKED DIAGNOSTICS rejected_column = COLUMN_NAME;
  END;
  malformed_state_after := pg_temp.fixture_database_state();
  IF rejected_column IS DISTINCT FROM 'answer_state'
    OR malformed_state_after IS DISTINCT FROM malformed_state_before
    OR EXISTS (
      SELECT 1 FROM app_data.processed_commands AS command_row
      WHERE command_row.app_user_id = context_row.app_user_id
        AND command_row.command_id = 'pre-0184-malformed-submit'
    ) THEN
    RAISE EXCEPTION '0183 baseline missing state did not fail on answer_state NOT NULL without writes';
  END IF;

  v2_payload := jsonb_build_object(
    'draftId', 'pre-0184-v2-missing-state-draft',
    'workspaceId', context_row.workspace_id,
    'projectId', context_row.project_id,
    'questionnaireVersionId', version_id,
    'createdAtUtc', '2030-04-01T18:05:00Z',
    'updatedAtUtc', '2030-04-01T18:05:00Z',
    'answers', jsonb_build_array(jsonb_build_object(
      'questionId', 'consent', 'type', 'boolean', 'value', false
    ))
  );
  SELECT to_jsonb(result_row) INTO STRICT v2_result
  FROM app_data.apply_draft_upsert_v2(
    context_row.app_user_id, 'pre-0184-v2-missing-state-draft-command', 1,
    'draft.upsert.v1', '0183-upgrade-device', 'pre-0184-v2-missing-state-draft', 0,
    v2_payload
  ) AS result_row;
  SELECT to_jsonb(result_row) INTO STRICT v2_replay_result
  FROM app_data.apply_draft_upsert_v2(
    context_row.app_user_id, 'pre-0184-v2-missing-state-draft-command', 1,
    'draft.upsert.v1', '0183-upgrade-device', 'pre-0184-v2-missing-state-draft', 0,
    v2_payload
  ) AS result_row;
  SELECT to_jsonb(command_row) INTO STRICT v2_command
  FROM app_data.processed_commands AS command_row
  WHERE command_row.app_user_id = context_row.app_user_id
    AND command_row.command_id = 'pre-0184-v2-missing-state-draft-command';
  IF v2_result->>'result_code' IS DISTINCT FROM 'accepted'
    OR v2_replay_result->>'result_code' IS DISTINCT FROM 'duplicate'
    OR v2_replay_result->>'server_cursor' IS DISTINCT FROM v2_result->>'server_cursor' THEN
    RAISE EXCEPTION '0183 baseline v2 missing-state draft did not accept/replay: %, %',
      v2_result, v2_replay_result;
  END IF;

  v3_payload := v2_payload || jsonb_build_object(
    'draftId', 'pre-0184-v3-null-state-draft',
    'targetLinks', '[]'::jsonb,
    'createdAtUtc', '2030-04-01T18:10:00Z',
    'updatedAtUtc', '2030-04-01T18:10:00Z',
    'answers', jsonb_build_array(jsonb_build_object(
      'questionId', 'consent', 'state', NULL, 'type', 'boolean', 'value', false
    ))
  );
  SELECT to_jsonb(result_row) INTO STRICT v3_result
  FROM app_data.apply_draft_upsert_v3(
    context_row.app_user_id, 'pre-0184-v3-null-state-draft-command', 1,
    'draft.upsert.v1', '0183-upgrade-device', 'pre-0184-v3-null-state-draft', 0,
    v3_payload
  ) AS result_row;
  SELECT to_jsonb(result_row) INTO STRICT v3_replay_result
  FROM app_data.apply_draft_upsert_v3(
    context_row.app_user_id, 'pre-0184-v3-null-state-draft-command', 1,
    'draft.upsert.v1', '0183-upgrade-device', 'pre-0184-v3-null-state-draft', 0,
    v3_payload
  ) AS result_row;
  SELECT to_jsonb(command_row) INTO STRICT v3_command
  FROM app_data.processed_commands AS command_row
  WHERE command_row.app_user_id = context_row.app_user_id
    AND command_row.command_id = 'pre-0184-v3-null-state-draft-command';
  IF v3_result->>'result_code' IS DISTINCT FROM 'accepted'
    OR v3_replay_result->>'result_code' IS DISTINCT FROM 'duplicate'
    OR v3_replay_result->>'server_cursor' IS DISTINCT FROM v3_result->>'server_cursor' THEN
    RAISE EXCEPTION '0183 baseline v3 null-state draft did not accept/replay: %, %',
      v3_result, v3_replay_result;
  END IF;

  INSERT INTO public.fixture_0183_questionnaire_answer_state_case VALUES (
    to_jsonb(context_row), published_draft_id, version_id, publish_request_value,
    published_document, published_read_document, published_replay_document,
    published_receipt, valid_contact_id, valid_command_id, valid_payload,
    valid_result, valid_replay_result, valid_command,
    'pre-0184-v2-missing-state-draft', 'pre-0184-v2-missing-state-draft-command',
    v2_payload, v2_result, v2_replay_result, v2_command,
    'pre-0184-v3-null-state-draft', 'pre-0184-v3-null-state-draft-command',
    v3_payload, v3_result, v3_replay_result, v3_command
  );
END
$legacy_questionnaire$;

CREATE TABLE public.fixture_0183_questionnaire_answer_state_catalog AS
SELECT oid, to_jsonb(procedure_row) AS catalog_row
FROM pg_catalog.pg_proc AS procedure_row
WHERE procedure_row.pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace);

CREATE TABLE public.fixture_0183_questionnaire_answer_state_snapshot AS
SELECT pg_temp.fixture_database_state() AS business_state,
  (SELECT count(*) FROM app_migrations.schema_migrations) AS migration_count;

COMMIT;

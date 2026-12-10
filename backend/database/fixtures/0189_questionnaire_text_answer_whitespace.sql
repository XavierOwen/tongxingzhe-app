\set ON_ERROR_STOP on
\ir shared/database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?seed_0188_text_answer_history}
SET LOCAL fixture.seed_0188_text_answer_history = 'on';
CREATE TABLE public.fixture_0188_text_answer_commands (
  actor uuid NOT NULL,
  writer text NOT NULL,
  command_id text NOT NULL,
  command_type text NOT NULL,
  aggregate_id text NOT NULL,
  base_revision integer NOT NULL,
  payload jsonb NOT NULL,
  replay_result jsonb NOT NULL
);
\endif

DO $fixture$
DECLARE
  seed_history boolean := current_setting('fixture.seed_0188_text_answer_history', true)
    IS NOT DISTINCT FROM 'on';
  owner_context record;
  draft jsonb;
  publication jsonb;
  version_id uuid;
  common_payload jsonb;
  submit_payload jsonb;
  draft_payload jsonb;
  example record;
  command_payload jsonb;
  call_sql text;
  result_document jsonb;
  replay_document jsonb;
  state_before jsonb;
  expected_errors constant text[] := ARRAY['answer_value_invalid:note', 'answer_value_invalid:details'];
  valid_answers constant jsonb := '[{
    "questionId":"note","state":"answered","type":"short_text","value":" Follow up "
  },{
    "questionId":"details","state":"answered","type":"long_text","value":" 正常记录 "
  }]';
  blank_answers constant jsonb := '[{
    "questionId":"note","state":"answered","type":"short_text","value":"\t"
  },{
    "questionId":"details","state":"answered","type":"long_text","value":"\u00a0"
  }]';
  definition constant jsonb := '[{
    "question_id":"note","position":1,"prompt":"Note","maximum_length":11,
    "type":"short_text","required":true,"allow_unknown":false,"allow_refused":false,"allow_not_applicable":false
  },{
    "question_id":"details","position":2,"prompt":"Details","maximum_length":6,
    "type":"long_text","required":true,"allow_unknown":false,"allow_refused":false,"allow_not_applicable":false
  }]';
BEGIN
  IF seed_history AND (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0188_questionnaire_publication_display_text' THEN
    RAISE EXCEPTION 'text answer history fixture requires the applied 0188 baseline';
  END IF;

  SELECT * INTO STRICT owner_context FROM app_data.bootstrap_personal_context(
    CASE WHEN seed_history THEN 'https://synthetic-pre-0189.example.test'
      ELSE 'https://synthetic-0189.example.test' END, 'owner'
  );
  SELECT result.draft INTO STRICT draft FROM app_data.create_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id, NULL
  ) AS result;
  SELECT result.draft INTO STRICT draft FROM app_data.update_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
    (draft->>'draft_id')::uuid, (draft->>'revision')::integer, definition
  ) AS result;
  SELECT result.publication INTO STRICT publication FROM app_data.publish_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
    (draft->>'draft_id')::uuid, (draft->>'revision')::integer, 'text-answer-fixture', 'Text prompts'
  ) AS result;
  version_id := (publication#>>'{summary,questionnaire_version_id}')::uuid;

  IF NOT seed_history AND (
    app_data.questionnaire_answer_errors(version_id, blank_answers, true) IS DISTINCT FROM expected_errors
    OR app_data.questionnaire_answer_errors(version_id, blank_answers, false) IS DISTINCT FROM expected_errors
  ) THEN
    RAISE EXCEPTION '0189 did not reject whitespace-only short and long answers';
  END IF;

  common_payload := jsonb_build_object(
    'workspaceId', owner_context.workspace_id, 'projectId', owner_context.project_id,
    'questionnaireVersionId', version_id
  );
  submit_payload := common_payload || jsonb_build_object(
    'occurredAtUtc', '2030-04-01T18:00:00Z', 'occurredTimeZone', 'UTC',
    'channel', 'voice_call', 'channelDetail', NULL,
    'location', jsonb_build_object('kind', 'not_applicable'),
    'reachCount', 1, 'interestLevel', 2, 'targetLinks', '[]'::jsonb
  );
  draft_payload := common_payload || jsonb_build_object(
    'createdAtUtc', '2030-04-01T18:00:00Z', 'updatedAtUtc', '2030-04-01T18:05:00Z'
  );

  FOR example IN
    SELECT * FROM (VALUES
      (1, 'apply_contact_submit_v3', 'contact.submit.v1', 'contactId', 'text-0189-contact', 0, submit_payload),
      (2, 'apply_contact_revise_v3', 'contact.revise.v1', 'contactId', 'text-0189-contact', 1,
        submit_payload || jsonb_build_object('reason', 'Correct answered text')),
      (3, 'apply_draft_upsert_v2', 'draft.upsert.v1', 'draftId', 'text-0189-draft-v2', 0, draft_payload),
      (4, 'apply_draft_upsert_v3', 'draft.upsert.v1', 'draftId', 'text-0189-draft-v3', 0,
        draft_payload || jsonb_build_object('targetLinks', '[]'::jsonb))
    ) AS examples(step, writer, command_type, id_field, aggregate_id, base_revision, payload)
    ORDER BY step
  LOOP
    IF seed_history THEN
      example.aggregate_id := 'legacy-' || example.aggregate_id;
    END IF;
    command_payload := example.payload || jsonb_build_object(
      example.id_field, example.aggregate_id, 'answers', blank_answers
    );
    call_sql := format('SELECT to_jsonb(result) FROM app_data.%I($1,$2,1,$3,''text-answer-device'',$4,$5,$6) AS result',
      example.writer);
    state_before := pg_temp.fixture_database_state();

    EXECUTE call_sql
      INTO STRICT result_document USING owner_context.app_user_id, example.writer, example.command_type,
        example.aggregate_id, example.base_revision, command_payload;

    IF seed_history THEN
      IF result_document->>'result_code' IS DISTINCT FROM 'accepted' THEN
        RAISE EXCEPTION '0188 did not save legacy text through %: %', example.writer, result_document;
      END IF;
      EXECUTE call_sql
        INTO STRICT replay_document USING owner_context.app_user_id, example.writer, example.command_type,
          example.aggregate_id, example.base_revision, command_payload;
      IF replay_document->>'result_code' IS DISTINCT FROM 'duplicate'
        OR replay_document->>'server_cursor' IS DISTINCT FROM result_document->>'server_cursor' THEN
        RAISE EXCEPTION '0188 did not replay legacy text command through %: %', example.writer, replay_document;
      END IF;
      INSERT INTO public.fixture_0188_text_answer_commands VALUES (
        owner_context.app_user_id, example.writer, example.writer, example.command_type,
        example.aggregate_id, example.base_revision, command_payload, replay_document
      );
      CONTINUE;
    END IF;

    IF result_document->>'result_code' IS DISTINCT FROM 'rejected'
      OR result_document->>'failure_code' IS DISTINCT FROM expected_errors[1]
      OR result_document->>'server_cursor' IS NOT NULL
      OR pg_temp.fixture_database_state() IS DISTINCT FROM state_before THEN
      RAISE EXCEPTION '0189 invalid text was not rejected without writes by %: %', example.writer, result_document;
    END IF;

    EXECUTE call_sql
      INTO STRICT result_document USING owner_context.app_user_id, example.writer, example.command_type,
        example.aggregate_id, example.base_revision, jsonb_set(command_payload, '{answers}', valid_answers);
    IF result_document->>'result_code' IS DISTINCT FROM 'accepted' THEN
      RAISE EXCEPTION '0189 corrected text was not accepted by %: %', example.writer, result_document;
    END IF;
    IF example.id_field = 'contactId' THEN
      IF (SELECT count(*) FROM app_data.contact_answers AS saved
        JOIN jsonb_array_elements(valid_answers) AS expected(answer)
          ON saved.question_id = expected.answer->>'questionId' AND saved.text_value = expected.answer->>'value'
        WHERE saved.contact_id = example.aggregate_id AND saved.revision_number = example.base_revision + 1
      ) <> jsonb_array_length(valid_answers) THEN
        RAISE EXCEPTION '0189 did not preserve nonblank contact answer whitespace through %', example.writer;
      END IF;
    ELSIF NOT EXISTS (
      SELECT 1 FROM app_data.contact_drafts AS saved
      WHERE saved.app_user_id = owner_context.app_user_id AND saved.draft_id = example.aggregate_id
        AND saved.content->'answers' = valid_answers
    ) THEN
      RAISE EXCEPTION '0189 did not preserve nonblank draft answer whitespace through %', example.writer;
    END IF;
  END LOOP;
END
$fixture$;

\if :{?seed_0188_text_answer_history}
CREATE TABLE public.fixture_0188_text_answer_state AS
SELECT pg_temp.fixture_database_state() AS business_state;
COMMIT;
\else
ROLLBACK;
\endif

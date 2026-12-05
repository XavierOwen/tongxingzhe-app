\set ON_ERROR_STOP on
\ir shared/database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

DO $fixture$
DECLARE
  owner_context record;
  draft jsonb;
  publication jsonb;
  draft_id uuid;
  version_id uuid;
  definitions jsonb;
  payload jsonb;
  result record;
  state_before jsonb;
  submitted_answer jsonb;
  errors text[];
  answer_case record;
  stored_count integer;
BEGIN
  SELECT * INTO STRICT owner_context
  FROM app_data.bootstrap_personal_context(
    'https://synthetic-0184-answer-state.example.test', 'owner'
  );

  definitions := jsonb_build_array(jsonb_build_object(
    'question_id', 'consent', 'position', 1,
    'prompt', 'Consent?', 'type', 'boolean', 'required', false,
    'allow_unknown', true, 'allow_refused', true,
    'allow_not_applicable', true
  ));

  SELECT created.draft INTO STRICT draft
  FROM app_data.create_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id,
    owner_context.project_id, NULL
  ) AS created;
  draft_id := (draft->>'draft_id')::uuid;
  SELECT updated.draft INTO STRICT draft
  FROM app_data.update_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id,
    owner_context.project_id, draft_id, 1, definitions
  ) AS updated;
  SELECT created.publication INTO STRICT publication
  FROM app_data.publish_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id,
    owner_context.project_id, draft_id, 2,
    '0184-answer-state-required-publish', 'Answer state required regression'
  ) AS created;
  version_id := (publication#>>'{summary,questionnaire_version_id}')::uuid;

  IF app_data.questionnaire_answer_errors(version_id, '[]'::jsonb, false)
      IS DISTINCT FROM ARRAY[]::text[]
    OR app_data.questionnaire_answer_errors(version_id, '[]'::jsonb, true)
      IS DISTINCT FROM ARRAY[]::text[]
  THEN
    RAISE EXCEPTION '0184 optional question require_complete baseline changed';
  END IF;

  FOR submitted_answer IN
    SELECT item FROM (VALUES
      (jsonb_build_object(
        'questionId', 'consent', 'state', 'answered', 'type', 'boolean', 'value', false
      ) - 'state'),
      (jsonb_build_object(
        'questionId', 'consent', 'state', NULL, 'type', 'boolean', 'value', false
      ))
    ) AS invalid_answers(item)
  LOOP
    IF app_data.questionnaire_answer_errors(version_id, jsonb_build_array(submitted_answer), false)
        IS DISTINCT FROM ARRAY['invalid_answer_state:consent']::text[]
      OR app_data.questionnaire_answer_errors(version_id, jsonb_build_array(submitted_answer), true)
        IS DISTINCT FROM ARRAY['invalid_answer_state:consent']::text[]
    THEN
      RAISE EXCEPTION '0184 validator did not reject missing/null state: %', submitted_answer;
    END IF;

    payload := jsonb_build_object(
      'contactId', '0184-invalid-state-submit-' || CASE WHEN submitted_answer ? 'state' THEN 'null' ELSE 'missing' END,
      'workspaceId', owner_context.workspace_id,
      'projectId', owner_context.project_id,
      'questionnaireVersionId', version_id,
      'occurredAtUtc', '2030-04-01T18:00:00Z',
      'occurredTimeZone', 'UTC', 'channel', 'voice_call',
      'channelDetail', NULL,
      'location', jsonb_build_object('kind', 'not_applicable'),
      'reachCount', 1, 'interestLevel', 2,
      'targetLinks', '[]'::jsonb,
      'answers', jsonb_build_array(submitted_answer)
    );
    state_before := pg_temp.fixture_database_state();
    SELECT * INTO STRICT result FROM app_data.apply_contact_submit_v3(
      owner_context.app_user_id, payload->>'contactId', 1,
      'contact.submit.v1', '0184-device', payload->>'contactId', 0, payload
    );
    IF result.result_code IS DISTINCT FROM 'rejected'
      OR result.failure_code IS DISTINCT FROM 'invalid_answer_state:consent'
      OR result.server_cursor IS NOT NULL
      OR pg_temp.fixture_database_state() IS DISTINCT FROM state_before
    THEN
      RAISE EXCEPTION '0184 invalid state submit wrote rows or returned wrong result: %', to_jsonb(result);
    END IF;

    payload := jsonb_build_object(
      'draftId', '0184-invalid-state-v2-' || CASE WHEN submitted_answer ? 'state' THEN 'null' ELSE 'missing' END,
      'workspaceId', owner_context.workspace_id,
      'projectId', owner_context.project_id,
      'questionnaireVersionId', version_id,
      'createdAtUtc', '2030-04-01T18:00:00Z',
      'updatedAtUtc', '2030-04-01T18:05:00Z',
      'answers', jsonb_build_array(submitted_answer)
    );
    state_before := pg_temp.fixture_database_state();
    SELECT * INTO STRICT result FROM app_data.apply_draft_upsert_v2(
      owner_context.app_user_id, payload->>'draftId', 1,
      'draft.upsert.v1', '0184-device', payload->>'draftId', 0, payload
    );
    IF result.result_code IS DISTINCT FROM 'rejected'
      OR result.failure_code IS DISTINCT FROM 'invalid_answer_state:consent'
      OR result.server_cursor IS NOT NULL
      OR pg_temp.fixture_database_state() IS DISTINCT FROM state_before
    THEN
      RAISE EXCEPTION '0184 invalid state v2 draft wrote rows or returned wrong result: %', to_jsonb(result);
    END IF;

    payload := payload || jsonb_build_object(
      'draftId', replace(payload->>'draftId', '-v2-', '-v3-'),
      'targetLinks', '[]'::jsonb
    );
    state_before := pg_temp.fixture_database_state();
    SELECT * INTO STRICT result FROM app_data.apply_draft_upsert_v3(
      owner_context.app_user_id, payload->>'draftId', 1,
      'draft.upsert.v1', '0184-device', payload->>'draftId', 0, payload
    );
    IF result.result_code IS DISTINCT FROM 'rejected'
      OR result.failure_code IS DISTINCT FROM 'invalid_answer_state:consent'
      OR result.server_cursor IS NOT NULL
      OR pg_temp.fixture_database_state() IS DISTINCT FROM state_before
    THEN
      RAISE EXCEPTION '0184 invalid state v3 draft wrote rows or returned wrong result: %', to_jsonb(result);
    END IF;
  END LOOP;

  errors := app_data.questionnaire_answer_errors(
    version_id,
    jsonb_build_array(jsonb_build_object(
      'questionId', 'consent', 'state', 'bogus', 'type', 'boolean', 'value', false
    )),
    false
  );
  IF errors IS DISTINCT FROM ARRAY['invalid_answer_state:consent']::text[] THEN
    RAISE EXCEPTION '0184 invalid string state error changed: %', errors;
  END IF;

  FOR answer_case IN
    SELECT * FROM (VALUES
      ('answered', to_jsonb(false), '0184-valid-state-answered'),
      ('unknown', 'null'::jsonb, '0184-valid-state-unknown'),
      ('refused', 'null'::jsonb, '0184-valid-state-refused'),
      ('not_applicable', 'null'::jsonb, '0184-valid-state-not-applicable'),
      ('unanswered', 'null'::jsonb, '0184-valid-state-unanswered')
    ) AS cases(answer_state, answer_value, contact_id)
  LOOP
    submitted_answer := jsonb_build_object(
      'questionId', 'consent', 'state', answer_case.answer_state,
      'type', 'boolean', 'value', answer_case.answer_value
    );
    IF app_data.questionnaire_answer_errors(version_id, jsonb_build_array(submitted_answer), true)
        IS DISTINCT FROM ARRAY[]::text[]
      OR app_data.questionnaire_answer_errors(version_id, jsonb_build_array(submitted_answer), false)
        IS DISTINCT FROM ARRAY[]::text[]
    THEN
      RAISE EXCEPTION '0184 valid state rejected by validator: %', submitted_answer;
    END IF;

    payload := jsonb_build_object(
      'contactId', answer_case.contact_id,
      'workspaceId', owner_context.workspace_id,
      'projectId', owner_context.project_id,
      'questionnaireVersionId', version_id,
      'occurredAtUtc', '2030-04-02T18:00:00Z',
      'occurredTimeZone', 'UTC', 'channel', 'voice_call',
      'channelDetail', NULL,
      'location', jsonb_build_object('kind', 'not_applicable'),
      'reachCount', 1, 'interestLevel', 2,
      'targetLinks', '[]'::jsonb,
      'answers', jsonb_build_array(submitted_answer)
    );
    SELECT * INTO STRICT result FROM app_data.apply_contact_submit_v3(
      owner_context.app_user_id, answer_case.contact_id || '-submit', 1,
      'contact.submit.v1', '0184-device', answer_case.contact_id, 0, payload
    );
    SELECT count(*) INTO stored_count
    FROM app_data.contact_answers AS stored_answer
    WHERE stored_answer.contact_id = answer_case.contact_id
      AND stored_answer.revision_number = 1
      AND stored_answer.question_id = 'consent'
      AND stored_answer.answer_state = answer_case.answer_state
      AND stored_answer.answer_type = 'boolean'
      AND (answer_case.answer_state <> 'answered' OR stored_answer.boolean_value = false)
      AND (answer_case.answer_state = 'answered' OR stored_answer.boolean_value IS NULL);
    IF result.result_code IS DISTINCT FROM 'accepted' OR stored_count <> 1 THEN
      RAISE EXCEPTION '0184 valid state was not accepted/stored: %, %', submitted_answer, to_jsonb(result);
    END IF;
  END LOOP;

  payload := jsonb_build_object(
    'contactId', '0184-revision-base-contact',
    'workspaceId', owner_context.workspace_id,
    'projectId', owner_context.project_id,
    'questionnaireVersionId', version_id,
    'occurredAtUtc', '2030-04-03T18:00:00Z',
    'occurredTimeZone', 'UTC', 'channel', 'voice_call',
    'channelDetail', NULL,
    'location', jsonb_build_object('kind', 'not_applicable'),
    'reachCount', 1, 'interestLevel', 2,
    'targetLinks', '[]'::jsonb,
    'answers', jsonb_build_array(jsonb_build_object(
      'questionId', 'consent', 'state', 'answered', 'type', 'boolean', 'value', false
    ))
  );
  SELECT * INTO STRICT result FROM app_data.apply_contact_submit_v3(
    owner_context.app_user_id, '0184-revision-base-submit', 1,
    'contact.submit.v1', '0184-device', '0184-revision-base-contact', 0, payload
  );
  IF result.result_code IS DISTINCT FROM 'accepted' THEN
    RAISE EXCEPTION '0184 revision base submit failed: %', to_jsonb(result);
  END IF;

  payload := payload || jsonb_build_object(
    'answers', jsonb_build_array(jsonb_build_object(
      'questionId', 'consent', 'type', 'boolean', 'value', false
    )),
    'reason', 'invalid missing answer state'
  );
  state_before := pg_temp.fixture_database_state();
  SELECT * INTO STRICT result FROM app_data.apply_contact_revise_v3(
    owner_context.app_user_id, '0184-invalid-state-revise', 1,
    'contact.revise.v1', '0184-device', '0184-revision-base-contact', 1, payload
  );
  IF result.result_code IS DISTINCT FROM 'rejected'
    OR result.failure_code IS DISTINCT FROM 'invalid_answer_state:consent'
    OR result.server_cursor IS NOT NULL
    OR pg_temp.fixture_database_state() IS DISTINCT FROM state_before
  THEN
    RAISE EXCEPTION '0184 invalid state revision wrote rows or returned wrong result: %', to_jsonb(result);
  END IF;
END
$fixture$;

ROLLBACK;

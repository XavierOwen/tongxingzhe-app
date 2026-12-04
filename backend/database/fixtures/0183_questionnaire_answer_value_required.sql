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
  valid_zero_answers jsonb;
  valid_other_answers jsonb;
  payload jsonb;
  result record;
  answer_case record;
  submitted_answer jsonb;
  errors text[];
  state_before jsonb;
  contact_id_value text;
  command_id_value text;
  revise_payload jsonb;
  complete_answers jsonb;
BEGIN
  SELECT * INTO STRICT owner_context
  FROM app_data.bootstrap_personal_context(
    'https://synthetic-0183-answer-value.example.test', 'owner'
  );

  definitions := jsonb_build_array(
    jsonb_build_object(
      'question_id', 'consent', 'position', 1,
      'prompt', 'Consent?', 'type', 'boolean', 'required', true,
      'allow_unknown', false, 'allow_refused', false,
      'allow_not_applicable', false
    ),
    jsonb_build_object(
      'question_id', 'single', 'position', 2,
      'prompt', 'Single choice?', 'type', 'single_choice', 'required', true,
      'allow_unknown', false, 'allow_refused', false,
      'allow_not_applicable', false,
      'options', jsonb_build_array(
        jsonb_build_object('option_id', 'alpha', 'position', 1, 'label', 'Alpha'),
        jsonb_build_object('option_id', 'beta', 'position', 2, 'label', 'Beta')
      )
    ),
    jsonb_build_object(
      'question_id', 'ordinal', 'position', 3,
      'prompt', 'Ordinal choice?', 'type', 'ordinal_choice', 'required', true,
      'allow_unknown', false, 'allow_refused', false,
      'allow_not_applicable', false,
      'options', jsonb_build_array(
        jsonb_build_object('option_id', 'low', 'position', 1, 'label', 'Low'),
        jsonb_build_object('option_id', 'high', 'position', 2, 'label', 'High')
      )
    ),
    jsonb_build_object(
      'question_id', 'multi', 'position', 4,
      'prompt', 'Multi choice?', 'type', 'multi_choice', 'required', true,
      'allow_unknown', false, 'allow_refused', false,
      'allow_not_applicable', false,
      'options', jsonb_build_array(
        jsonb_build_object('option_id', 'red', 'position', 1, 'label', 'Red'),
        jsonb_build_object('option_id', 'blue', 'position', 2, 'label', 'Blue')
      ),
      'minimum_selections', 1, 'maximum_selections', 2
    ),
    jsonb_build_object(
      'question_id', 'count', 'position', 5,
      'prompt', 'Count?', 'type', 'number', 'required', true,
      'allow_unknown', false, 'allow_refused', false,
      'allow_not_applicable', false,
      'number_kind', 'integer', 'minimum', 0, 'maximum', 10
    ),
    jsonb_build_object(
      'question_id', 'visit_date', 'position', 6,
      'prompt', 'Visit date?', 'type', 'date', 'required', true,
      'allow_unknown', false, 'allow_refused', false,
      'allow_not_applicable', false
    ),
    jsonb_build_object(
      'question_id', 'short_note', 'position', 7,
      'prompt', 'Short note?', 'type', 'short_text', 'required', true,
      'allow_unknown', false, 'allow_refused', false,
      'allow_not_applicable', false,
      'maximum_length', 40
    ),
    jsonb_build_object(
      'question_id', 'long_note', 'position', 8,
      'prompt', 'Long note?', 'type', 'long_text', 'required', true,
      'allow_unknown', false, 'allow_refused', false,
      'allow_not_applicable', false,
      'maximum_length', 200
    )
  );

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
    '0183-answer-value-required-publish', 'Answer value required regression'
  ) AS created;
  version_id := (publication#>>'{summary,questionnaire_version_id}')::uuid;

  valid_zero_answers := jsonb_build_array(
    jsonb_build_object('questionId', 'consent', 'state', 'answered', 'type', 'boolean', 'value', false),
    jsonb_build_object('questionId', 'single', 'state', 'answered', 'type', 'single_choice', 'value', 'alpha'),
    jsonb_build_object('questionId', 'ordinal', 'state', 'answered', 'type', 'ordinal_choice', 'value', 'low'),
    jsonb_build_object('questionId', 'multi', 'state', 'answered', 'type', 'multi_choice', 'value', jsonb_build_array('red')),
    jsonb_build_object('questionId', 'count', 'state', 'answered', 'type', 'number', 'value', 0),
    jsonb_build_object('questionId', 'visit_date', 'state', 'answered', 'type', 'date', 'value', '2030-02-01'),
    jsonb_build_object('questionId', 'short_note', 'state', 'answered', 'type', 'short_text', 'value', 'zero edge'),
    jsonb_build_object('questionId', 'long_note', 'state', 'answered', 'type', 'long_text', 'value', 'zero edge long text')
  );
  valid_other_answers := jsonb_build_array(
    jsonb_build_object('questionId', 'consent', 'state', 'answered', 'type', 'boolean', 'value', true),
    jsonb_build_object('questionId', 'single', 'state', 'answered', 'type', 'single_choice', 'value', 'beta'),
    jsonb_build_object('questionId', 'ordinal', 'state', 'answered', 'type', 'ordinal_choice', 'value', 'high'),
    jsonb_build_object('questionId', 'multi', 'state', 'answered', 'type', 'multi_choice', 'value', jsonb_build_array('red', 'blue')),
    jsonb_build_object('questionId', 'count', 'state', 'answered', 'type', 'number', 'value', 7),
    jsonb_build_object('questionId', 'visit_date', 'state', 'answered', 'type', 'date', 'value', '2030-02-02'),
    jsonb_build_object('questionId', 'short_note', 'state', 'answered', 'type', 'short_text', 'value', 'ordinary'),
    jsonb_build_object('questionId', 'long_note', 'state', 'answered', 'type', 'long_text', 'value', 'ordinary long text')
  );

  IF app_data.questionnaire_answer_errors(version_id, '[]'::jsonb, false)
      IS DISTINCT FROM ARRAY[]::text[]
    OR app_data.questionnaire_answer_errors(version_id, '[]'::jsonb, true)
      IS DISTINCT FROM ARRAY[
        'required_answer_missing:consent',
        'required_answer_missing:single',
        'required_answer_missing:ordinal',
        'required_answer_missing:multi',
        'required_answer_missing:count',
        'required_answer_missing:visit_date',
        'required_answer_missing:short_note',
        'required_answer_missing:long_note'
      ]::text[]
  THEN
    RAISE EXCEPTION '0183 require_complete true/false baseline changed';
  END IF;

  FOR answer_case IN
    SELECT * FROM (VALUES
      ('consent', 'boolean', to_jsonb(false)),
      ('single', 'single_choice', to_jsonb('alpha'::text)),
      ('ordinal', 'ordinal_choice', to_jsonb('low'::text)),
      ('multi', 'multi_choice', jsonb_build_array('red')),
      ('count', 'number', '0'::jsonb),
      ('visit_date', 'date', to_jsonb('2030-02-01'::text)),
      ('short_note', 'short_text', to_jsonb('short'::text)),
      ('long_note', 'long_text', to_jsonb('long'::text))
    ) AS cases(question_id, question_type, valid_value)
  LOOP
    FOR submitted_answer IN
      SELECT item FROM (VALUES
        (jsonb_build_object(
          'questionId', answer_case.question_id,
          'state', 'answered', 'type', answer_case.question_type,
          'value', answer_case.valid_value
        ) - 'value'),
        (jsonb_build_object(
          'questionId', answer_case.question_id,
          'state', 'answered', 'type', answer_case.question_type,
          'value', NULL
        ))
      ) AS invalid_answers(item)
    LOOP
      errors := app_data.questionnaire_answer_errors(
        version_id, jsonb_build_array(submitted_answer), false
      );
      IF errors IS DISTINCT FROM ARRAY['answer_value_invalid:' || answer_case.question_id]::text[] THEN
        RAISE EXCEPTION '0183 require_complete=false did not reject missing/null value for %: %',
          answer_case.question_id, errors;
      END IF;
      SELECT jsonb_agg(
          CASE WHEN valid_answer->>'questionId' = answer_case.question_id
            THEN submitted_answer ELSE valid_answer END
          ORDER BY ordinality
        )
        INTO complete_answers
      FROM jsonb_array_elements(valid_zero_answers) WITH ORDINALITY
        AS valid_answers(valid_answer, ordinality);
      errors := app_data.questionnaire_answer_errors(
        version_id, complete_answers, true
      );
      IF errors IS DISTINCT FROM ARRAY['answer_value_invalid:' || answer_case.question_id]::text[] THEN
        RAISE EXCEPTION '0183 require_complete=true did not reject missing/null value for %: %',
          answer_case.question_id, errors;
      END IF;

      contact_id_value := '0183-invalid-' || answer_case.question_id || '-' ||
        CASE WHEN submitted_answer ? 'value' THEN 'null' ELSE 'missing' END;
      command_id_value := contact_id_value || '-submit';
      payload := jsonb_build_object(
        'contactId', contact_id_value,
        'workspaceId', owner_context.workspace_id,
        'projectId', owner_context.project_id,
        'questionnaireVersionId', version_id,
        'occurredAtUtc', '2030-02-01T18:00:00Z',
        'occurredTimeZone', 'UTC', 'channel', 'voice_call',
        'channelDetail', NULL,
        'location', jsonb_build_object('kind', 'not_applicable'),
        'reachCount', 1, 'interestLevel', 2,
        'targetLinks', '[]'::jsonb,
        'answers', jsonb_build_array(submitted_answer)
      );
      state_before := pg_temp.fixture_database_state();
      SELECT * INTO STRICT result FROM app_data.apply_contact_submit_v3(
        owner_context.app_user_id, command_id_value, 1,
        'contact.submit.v1', '0183-device', contact_id_value, 0, payload
      );
      IF result.result_code IS DISTINCT FROM 'rejected'
        OR result.failure_code IS DISTINCT FROM 'answer_value_invalid:' || answer_case.question_id
        OR result.server_cursor IS NOT NULL
        OR pg_temp.fixture_database_state() IS DISTINCT FROM state_before
      THEN
        RAISE EXCEPTION '0183 invalid % submission wrote rows or returned wrong result: %',
          answer_case.question_id, to_jsonb(result);
      END IF;

      payload := jsonb_build_object(
        'draftId', contact_id_value || '-v3-draft',
        'workspaceId', owner_context.workspace_id,
        'projectId', owner_context.project_id,
        'questionnaireVersionId', version_id,
        'createdAtUtc', '2030-02-01T18:00:00Z',
        'updatedAtUtc', '2030-02-01T18:05:00Z',
        'targetLinks', '[]'::jsonb,
        'answers', jsonb_build_array(submitted_answer)
      );
      state_before := pg_temp.fixture_database_state();
      SELECT * INTO STRICT result FROM app_data.apply_draft_upsert_v3(
        owner_context.app_user_id, contact_id_value || '-v3-draft-upsert', 1,
        'draft.upsert.v1', '0183-device', contact_id_value || '-v3-draft', 0, payload
      );
      IF result.result_code IS DISTINCT FROM 'rejected'
        OR result.failure_code IS DISTINCT FROM 'answer_value_invalid:' || answer_case.question_id
        OR result.server_cursor IS NOT NULL
        OR pg_temp.fixture_database_state() IS DISTINCT FROM state_before
      THEN
        RAISE EXCEPTION '0183 invalid % v3 draft wrote rows or returned wrong result: %',
          answer_case.question_id, to_jsonb(result);
      END IF;

      payload := jsonb_build_object(
        'draftId', contact_id_value || '-v2-draft',
        'workspaceId', owner_context.workspace_id,
        'projectId', owner_context.project_id,
        'questionnaireVersionId', version_id,
        'createdAtUtc', '2030-02-01T18:00:00Z',
        'updatedAtUtc', '2030-02-01T18:05:00Z',
        'answers', jsonb_build_array(submitted_answer)
      );
      state_before := pg_temp.fixture_database_state();
      SELECT * INTO STRICT result FROM app_data.apply_draft_upsert_v2(
        owner_context.app_user_id, contact_id_value || '-v2-draft-upsert', 1,
        'draft.upsert.v1', '0183-device', contact_id_value || '-v2-draft', 0, payload
      );
      IF result.result_code IS DISTINCT FROM 'rejected'
        OR result.failure_code IS DISTINCT FROM 'answer_value_invalid:' || answer_case.question_id
        OR result.server_cursor IS NOT NULL
        OR pg_temp.fixture_database_state() IS DISTINCT FROM state_before
      THEN
        RAISE EXCEPTION '0183 invalid % v2 draft wrote rows or returned wrong result: %',
          answer_case.question_id, to_jsonb(result);
      END IF;
    END LOOP;
  END LOOP;

  payload := jsonb_build_object(
    'contactId', '0183-valid-zero-contact',
    'workspaceId', owner_context.workspace_id,
    'projectId', owner_context.project_id,
    'questionnaireVersionId', version_id,
    'occurredAtUtc', '2030-02-01T18:00:00Z',
    'occurredTimeZone', 'UTC', 'channel', 'voice_call',
    'channelDetail', NULL,
    'location', jsonb_build_object('kind', 'not_applicable'),
    'reachCount', 1, 'interestLevel', 2,
    'targetLinks', '[]'::jsonb,
    'answers', valid_zero_answers
  );
  SELECT * INTO STRICT result FROM app_data.apply_contact_submit_v3(
    owner_context.app_user_id, '0183-valid-zero-submit', 1,
    'contact.submit.v1', '0183-device', '0183-valid-zero-contact', 0, payload
  );
  IF result.result_code IS DISTINCT FROM 'accepted'
    OR NOT EXISTS (
      SELECT 1 FROM app_data.contact_answers
      WHERE contact_id = '0183-valid-zero-contact'
        AND revision_number = 1
        AND question_id = 'consent'
        AND answer_type = 'boolean'
        AND boolean_value = false
    )
    OR NOT EXISTS (
      SELECT 1 FROM app_data.contact_answers
      WHERE contact_id = '0183-valid-zero-contact'
        AND revision_number = 1
        AND question_id = 'count'
        AND answer_type = 'number'
        AND number_value = 0
    )
  THEN
    RAISE EXCEPTION '0183 valid false/zero submission was not accepted and stored: %', to_jsonb(result);
  END IF;

  payload := jsonb_build_object(
    'contactId', '0183-valid-other-contact',
    'workspaceId', owner_context.workspace_id,
    'projectId', owner_context.project_id,
    'questionnaireVersionId', version_id,
    'occurredAtUtc', '2030-02-02T18:00:00Z',
    'occurredTimeZone', 'UTC', 'channel', 'voice_call',
    'channelDetail', NULL,
    'location', jsonb_build_object('kind', 'not_applicable'),
    'reachCount', 2, 'interestLevel', 3,
    'targetLinks', '[]'::jsonb,
    'answers', valid_other_answers
  );
  SELECT * INTO STRICT result FROM app_data.apply_contact_submit_v3(
    owner_context.app_user_id, '0183-valid-other-submit', 1,
    'contact.submit.v1', '0183-device', '0183-valid-other-contact', 0, payload
  );
  IF result.result_code IS DISTINCT FROM 'accepted'
    OR (SELECT count(*) FROM app_data.contact_answers
        WHERE contact_id = '0183-valid-other-contact'
          AND revision_number = 1) <> 8
    OR NOT EXISTS (
      SELECT 1 FROM app_data.contact_answers
      WHERE contact_id = '0183-valid-other-contact'
        AND revision_number = 1
        AND question_id = 'consent'
        AND boolean_value = true
    )
    OR NOT EXISTS (
      SELECT 1 FROM app_data.contact_answers
      WHERE contact_id = '0183-valid-other-contact'
        AND revision_number = 1
        AND question_id = 'count'
        AND number_value = 7
    )
    OR NOT EXISTS (
      SELECT 1 FROM app_data.contact_answers
      WHERE contact_id = '0183-valid-other-contact'
        AND revision_number = 1
        AND question_id = 'multi'
        AND multi_choice_values = ARRAY['red', 'blue']::text[]
    )
  THEN
    RAISE EXCEPTION '0183 ordinary valid submission was not accepted and stored: %', to_jsonb(result);
  END IF;

  SELECT * INTO STRICT result FROM app_data.apply_draft_upsert_v3(
    owner_context.app_user_id, '0183-valid-draft', 1,
    'draft.upsert.v1', '0183-device', '0183-valid-draft', 0,
    jsonb_build_object(
      'draftId', '0183-valid-draft',
      'workspaceId', owner_context.workspace_id,
      'projectId', owner_context.project_id,
      'questionnaireVersionId', version_id,
      'createdAtUtc', '2030-02-01T18:00:00Z',
      'updatedAtUtc', '2030-02-01T18:05:00Z',
      'targetLinks', '[]'::jsonb,
      'answers', valid_zero_answers
    )
  );
  IF result.result_code IS DISTINCT FROM 'accepted' THEN
    RAISE EXCEPTION '0183 valid draft was not accepted: %', to_jsonb(result);
  END IF;

  revise_payload := payload || jsonb_build_object(
    'answers', jsonb_build_array(
      jsonb_build_object(
        'questionId', 'consent', 'state', 'answered', 'type', 'boolean'
      )
    ),
    'reason', 'invalid missing answer value'
  );
  state_before := pg_temp.fixture_database_state();
  SELECT * INTO STRICT result FROM app_data.apply_contact_revise_v3(
    owner_context.app_user_id, '0183-invalid-revise', 1,
    'contact.revise.v1', '0183-device', '0183-valid-other-contact', 1,
    revise_payload
  );
  IF result.result_code IS DISTINCT FROM 'rejected'
    OR result.failure_code IS DISTINCT FROM 'answer_value_invalid:consent'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM state_before
  THEN
    RAISE EXCEPTION '0183 invalid revision was not rejected without writes: %', to_jsonb(result);
  END IF;
END
$fixture$;

ROLLBACK;

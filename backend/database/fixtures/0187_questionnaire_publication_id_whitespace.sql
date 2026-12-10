\set ON_ERROR_STOP on
\ir shared/database_state.sql

BEGIN;

DO $fixture$
DECLARE
  owner_context record;
  draft jsonb;
  draft_id uuid;
  example record;
  definition jsonb;
  before_state jsonb;
  rejection text;
  publication jsonb;
  version_id uuid;
  ordinary_definition constant jsonb := '[{
    "question_id":"follow up","position":1,"prompt":"Where?",
    "type":"single_choice","required":true,
    "allow_unknown":false,"allow_refused":false,"allow_not_applicable":false,
    "options":[{"option_id":"on\tsite","position":1,"label":"On site"}]
  }]';
BEGIN
  SELECT * INTO STRICT owner_context
  FROM app_data.bootstrap_personal_context('https://synthetic-0187.example.test', 'owner');
  SELECT result.draft INTO STRICT draft FROM app_data.create_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id, NULL
  ) AS result;
  draft_id := (draft->>'draft_id')::uuid;

  FOR example IN
    SELECT * FROM (VALUES
      ('leading tab in option', '{0,options,0,option_id}'::text[], E'\tremote'),
      ('trailing nonbreaking space in option', '{0,options,0,option_id}', U&'remote\00A0'),
      ('trailing newline in question', '{0,question_id}', E'follow-up\n'),
      ('leading byte order mark in question', '{0,question_id}', U&'\FEFFfollow-up')
    ) AS examples(label, path, id)
  LOOP
    definition := jsonb_set(ordinary_definition, example.path, to_jsonb(example.id));
    SELECT result.draft INTO STRICT draft FROM app_data.update_questionnaire_draft(
      owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
      draft_id, (draft->>'revision')::integer, definition
    ) AS result;
    before_state := pg_temp.fixture_database_state();
    rejection := NULL;
    BEGIN
      PERFORM 1 FROM app_data.publish_questionnaire_draft(
        owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
        draft_id, (draft->>'revision')::integer, '0187-questionnaire-ids', 'Confirm choice IDs'
      );
    EXCEPTION WHEN invalid_parameter_value THEN
      GET STACKED DIAGNOSTICS rejection = MESSAGE_TEXT;
    END;
    IF rejection IS DISTINCT FROM 'invalid definition'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM before_state THEN
      RAISE EXCEPTION '0187 failed to reject % without modifying rows', example.label;
    END IF;
  END LOOP;

  SELECT result.draft INTO STRICT draft FROM app_data.update_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
    draft_id, (draft->>'revision')::integer, ordinary_definition
  ) AS result;
  SELECT result.publication INTO STRICT publication FROM app_data.publish_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
    draft_id, (draft->>'revision')::integer, '0187-questionnaire-ids', 'Confirm choice IDs'
  ) AS result;
  version_id := (publication#>>'{summary,questionnaire_version_id}')::uuid;

  IF version_id IS NULL
    OR publication#>>'{questionnaire,questions,0,options,0,option_id}' IS DISTINCT FROM E'on\tsite'
    OR app_data.questionnaire_answer_errors(version_id, '[{
      "questionId":"follow up","state":"answered","type":"single_choice","value":"on\tsite"
    }]', true) IS DISTINCT FROM ARRAY[]::text[] THEN
    RAISE EXCEPTION '0187 changed an interior whitespace character or rejected the corrected submission';
  END IF;
END
$fixture$;

ROLLBACK;

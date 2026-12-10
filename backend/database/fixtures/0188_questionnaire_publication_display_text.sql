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
    "question_id":"follow up","position":1,"prompt":" Where? ",
    "type":"single_choice","required":true,
    "allow_unknown":false,"allow_refused":false,"allow_not_applicable":false,
    "options":[{"option_id":"on site","position":1,"label":" On site "}]
  }]';
BEGIN
  SELECT * INTO STRICT owner_context
  FROM app_data.bootstrap_personal_context('https://synthetic-0188.example.test', 'owner');
  SELECT result.draft INTO STRICT draft FROM app_data.create_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id, NULL
  ) AS result;
  draft_id := (draft->>'draft_id')::uuid;

  FOR example IN
    SELECT * FROM (VALUES
      ('option label containing only a nonbreaking space', '{0,options,0,label}'::text[], U&'\00A0'),
      ('question prompt containing only a tab and a newline', '{0,prompt}', E'\t\n')
    ) AS examples(label, path, content)
  LOOP
    definition := jsonb_set(ordinary_definition, example.path, to_jsonb(example.content));
    SELECT result.draft INTO STRICT draft FROM app_data.update_questionnaire_draft(
      owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
      draft_id, (draft->>'revision')::integer, definition
    ) AS result;
    before_state := pg_temp.fixture_database_state();
    rejection := NULL;
    BEGIN
      PERFORM 1 FROM app_data.publish_questionnaire_draft(
        owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
        draft_id, (draft->>'revision')::integer, '0188-questionnaire-display-text', 'Confirm display text'
      );
    EXCEPTION WHEN invalid_parameter_value THEN
      GET STACKED DIAGNOSTICS rejection = MESSAGE_TEXT;
    END;
    IF rejection IS DISTINCT FROM 'invalid definition'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM before_state THEN
      RAISE EXCEPTION '0188 failed to reject % without modifying rows', example.label;
    END IF;
  END LOOP;

  SELECT result.draft INTO STRICT draft FROM app_data.update_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
    draft_id, (draft->>'revision')::integer, ordinary_definition
  ) AS result;
  SELECT result.publication INTO STRICT publication FROM app_data.publish_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
    draft_id, (draft->>'revision')::integer, '0188-questionnaire-display-text', 'Confirm display text'
  ) AS result;
  version_id := (publication#>>'{summary,questionnaire_version_id}')::uuid;

  IF version_id IS NULL
    OR publication#>>'{questionnaire,questions,0,prompt}' IS DISTINCT FROM ' Where? '
    OR publication#>>'{questionnaire,questions,0,options,0,label}' IS DISTINCT FROM ' On site '
    OR app_data.questionnaire_answer_errors(version_id, '[{
      "questionId":"follow up","state":"answered","type":"single_choice","value":"on site"
    }]', true) IS DISTINCT FROM ARRAY[]::text[] THEN
    RAISE EXCEPTION '0188 changed valid display text or rejected the corrected publication';
  END IF;
END
$fixture$;

ROLLBACK;

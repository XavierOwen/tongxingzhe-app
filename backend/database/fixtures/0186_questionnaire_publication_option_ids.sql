\set ON_ERROR_STOP on
\ir shared/database_state.sql

BEGIN;

DO $fixture$
DECLARE
  owner_context record;
  draft jsonb;
  draft_id uuid;
  publication jsonb;
  version_id uuid;
  before_state jsonb;
  rejection text;
  definition jsonb := '[{
    "question_id":"follow-up","position":1,"prompt":"Where?",
    "type":"single_choice","required":true,
    "allow_unknown":false,"allow_refused":false,"allow_not_applicable":false,
    "options":[
      {"option_id":" on site ","position":1,"label":"On site"},
      {"option_id":"remote","position":2,"label":"Remote"}
    ]
  }]';
BEGIN
  SELECT * INTO STRICT owner_context
  FROM app_data.bootstrap_personal_context('https://synthetic-0186.example.test', 'owner');
  SELECT d.draft INTO STRICT draft FROM app_data.create_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id, NULL
  ) AS d;
  draft_id := (draft->>'draft_id')::uuid;
  SELECT d.draft INTO STRICT draft FROM app_data.update_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
    draft_id, (draft->>'revision')::integer, definition
  ) AS d;

  before_state := pg_temp.fixture_database_state();
  BEGIN
    PERFORM 1 FROM app_data.publish_questionnaire_draft(
      owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
      draft_id, (draft->>'revision')::integer, '0186-options', 'Confirm choice IDs'
    );
  EXCEPTION WHEN invalid_parameter_value THEN
    GET STACKED DIAGNOSTICS rejection = MESSAGE_TEXT;
  END;
  IF rejection IS DISTINCT FROM 'invalid definition'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM before_state THEN
    RAISE EXCEPTION '0186 space-padded option ID was not rejected without changes';
  END IF;

  definition := jsonb_set(definition, '{0,options,0,option_id}', to_jsonb('on site'::text));
  SELECT d.draft INTO STRICT draft FROM app_data.update_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
    draft_id, (draft->>'revision')::integer, definition
  ) AS d;
  SELECT p.publication INTO STRICT publication FROM app_data.publish_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
    draft_id, (draft->>'revision')::integer, '0186-options', 'Confirm choice IDs'
  ) AS p;
  version_id := (publication#>>'{summary,questionnaire_version_id}')::uuid;
  IF version_id IS NULL
    OR publication#>>'{questionnaire,questions,0,options,0,option_id}' IS DISTINCT FROM 'on site'
    OR app_data.questionnaire_answer_errors(version_id, '[{
      "questionId":"follow-up","state":"answered","type":"single_choice","value":"on site"
    }]', true) IS DISTINCT FROM ARRAY[]::text[] THEN
    RAISE EXCEPTION '0186 corrected option ID did not publish and validate';
  END IF;
END
$fixture$;

ROLLBACK;

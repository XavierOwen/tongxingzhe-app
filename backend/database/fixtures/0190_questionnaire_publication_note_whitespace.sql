\set ON_ERROR_STOP on
\ir shared/database_state.sql

BEGIN;

DO $fixture$
DECLARE
  owner_context record;
  draft jsonb;
  publication jsonb;
  replay jsonb;
  blank_note text;
  before_state jsonb;
  rejection text;
  definition constant jsonb := '[{
    "question_id":"check","position":1,"prompt":"Did this occur?",
    "type":"boolean","required":true,
    "allow_unknown":false,"allow_refused":false,"allow_not_applicable":false
  }]';
BEGIN
  SELECT * INTO STRICT owner_context
  FROM app_data.bootstrap_personal_context('https://synthetic-0190.example.test', 'owner');
  SELECT result.draft INTO STRICT draft FROM app_data.create_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id, NULL
  ) AS result;
  SELECT result.draft INTO STRICT draft FROM app_data.update_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
    (draft->>'draft_id')::uuid, (draft->>'revision')::integer, definition
  ) AS result;

  before_state := pg_temp.fixture_database_state();
  FOREACH blank_note IN ARRAY ARRAY[E'\t\n', U&'\00A0\FEFF', E' \t ']
  LOOP
    rejection := NULL;
    BEGIN
      PERFORM 1 FROM app_data.publish_questionnaire_draft(
        owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
        (draft->>'draft_id')::uuid, (draft->>'revision')::integer, '0190-note', blank_note
      );
    EXCEPTION WHEN invalid_parameter_value THEN
      GET STACKED DIAGNOSTICS rejection = MESSAGE_TEXT;
    END;
    IF rejection IS DISTINCT FROM 'invalid publication'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM before_state THEN
      RAISE EXCEPTION '0190 did not reject a whitespace-only publication note without writes';
    END IF;
  END LOOP;

  SELECT result.publication INTO STRICT publication FROM app_data.publish_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
    (draft->>'draft_id')::uuid, (draft->>'revision')::integer, '0190-note', '  Corrected note  '
  ) AS result;
  IF publication#>>'{summary,publication_note}' IS DISTINCT FROM 'Corrected note' THEN
    RAISE EXCEPTION '0190 corrected note did not publish with existing normalization';
  END IF;

  before_state := pg_temp.fixture_database_state();
  SELECT result.publication INTO STRICT replay FROM app_data.publish_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
    (draft->>'draft_id')::uuid, (draft->>'revision')::integer, '0190-note', '  Corrected note  '
  ) AS result;
  IF replay IS DISTINCT FROM publication OR pg_temp.fixture_database_state() IS DISTINCT FROM before_state THEN
    RAISE EXCEPTION '0190 publication receipt replay changed its result or rows';
  END IF;
END
$fixture$;

ROLLBACK;

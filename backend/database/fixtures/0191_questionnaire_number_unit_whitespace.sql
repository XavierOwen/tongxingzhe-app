\set ON_ERROR_STOP on
\ir shared/database_state.sql

BEGIN;

DO $fixture$
DECLARE
  owner_context record;
  draft jsonb;
  publication jsonb;
  definition jsonb;
  blank_unit text;
  before_state jsonb;
  rejection text;
  units record;
  base_definition constant jsonb := '[{
    "question_id":"weight","position":1,"prompt":"Weight?",
    "type":"number","number_kind":"decimal","minimum":0,"maximum":100,
    "required":true,"allow_unknown":false,"allow_refused":false,"allow_not_applicable":false
  }]';
BEGIN
  SELECT * INTO STRICT owner_context
  FROM app_data.bootstrap_personal_context('https://synthetic-0191.example.test', 'owner');
  SELECT result.draft INTO STRICT draft FROM app_data.create_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id, NULL
  ) AS result;

  FOREACH blank_unit IN ARRAY ARRAY[E'\t', U&'\00A0\FEFF']
  LOOP
    definition := jsonb_set(base_definition, '{0,unit}', to_jsonb(blank_unit));
    SELECT result.draft INTO STRICT draft FROM app_data.update_questionnaire_draft(
      owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
      (draft->>'draft_id')::uuid, (draft->>'revision')::integer, definition
    ) AS result;
    before_state := pg_temp.fixture_database_state();
    rejection := NULL;
    BEGIN
      PERFORM 1 FROM app_data.publish_questionnaire_draft(
        owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
        (draft->>'draft_id')::uuid, (draft->>'revision')::integer, '0191-unit-removed', 'Number units'
      );
    EXCEPTION WHEN invalid_parameter_value THEN
      GET STACKED DIAGNOSTICS rejection = MESSAGE_TEXT;
    END;
    IF rejection IS DISTINCT FROM 'invalid definition'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM before_state THEN
      RAISE EXCEPTION '0191 did not reject a whitespace-only number unit without writes';
    END IF;
  END LOOP;

  FOR units IN
    SELECT * FROM (VALUES ('0191-unit-removed', NULL::text), ('0191-unit-visible', E'\tkg' || U&'\00A0'))
      AS cases(request_id, unit_value)
  LOOP
    IF units.unit_value IS NULL THEN
      definition := base_definition;
    ELSE
      SELECT result.draft INTO STRICT draft FROM app_data.create_questionnaire_draft(
        owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id, NULL
      ) AS result;
      definition := jsonb_set(base_definition, '{0,unit}', to_jsonb(units.unit_value));
    END IF;
    SELECT result.draft INTO STRICT draft FROM app_data.update_questionnaire_draft(
      owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
      (draft->>'draft_id')::uuid, (draft->>'revision')::integer, definition
    ) AS result;
    SELECT result.publication INTO STRICT publication FROM app_data.publish_questionnaire_draft(
      owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
      (draft->>'draft_id')::uuid, (draft->>'revision')::integer, units.request_id, 'Number units'
    ) AS result;
    IF publication#>>'{summary,questionnaire_version_id}' IS NULL
      OR publication#>>'{questionnaire,questions,0,unit}' IS DISTINCT FROM units.unit_value THEN
      RAISE EXCEPTION '0191 changed a valid optional or visible unit';
    END IF;
  END LOOP;
END
$fixture$;

ROLLBACK;

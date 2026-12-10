\set ON_ERROR_STOP on
\ir database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';
SET LOCAL fixture.questionnaire_baseline TO :'questionnaire_baseline';

CREATE TABLE IF NOT EXISTS public.fixture_questionnaire_id_upgrades (
  baseline text PRIMARY KEY,
  app_user_id uuid NOT NULL,
  workspace_id uuid NOT NULL,
  project_id uuid NOT NULL,
  draft_id uuid NOT NULL,
  revision integer NOT NULL,
  version_id uuid NOT NULL,
  request_note text NOT NULL,
  published_questionnaire jsonb NOT NULL,
  publication jsonb NOT NULL,
  receipt jsonb NOT NULL,
  pending_draft jsonb NOT NULL,
  business_state jsonb NOT NULL
);

DO $seed$
DECLARE
  baseline constant text := current_setting('fixture.questionnaire_baseline');
  legacy_option_id text;
  request_note text := 'Existing choice publication';
  legacy_option_label text := 'On site';
  owner_context record;
  draft jsonb;
  published_draft jsonb;
  pending_draft jsonb;
  published jsonb;
  read_document jsonb;
  receipt jsonb;
  version_id uuid;
  definition jsonb := '[{
    "question_id":"follow-up","position":1,"prompt":"Where?",
    "type":"single_choice","required":true,
    "allow_unknown":false,"allow_refused":false,"allow_not_applicable":false,
    "options":[{"option_id":"remote","position":1,"label":"On site"}]
  }]';
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM baseline THEN
    RAISE EXCEPTION 'questionnaire publication upgrade fixture requires the applied % baseline', baseline;
  END IF;
  CASE baseline
    WHEN '0185_questionnaire_publication_expected_revision' THEN legacy_option_id := ' on site ';
    WHEN '0186_questionnaire_publication_option_ids' THEN legacy_option_id := E'\ton site';
    WHEN '0187_questionnaire_publication_id_whitespace' THEN
      legacy_option_id := 'remote';
      legacy_option_label := U&'\00A0';
    WHEN '0189_questionnaire_text_answer_whitespace' THEN
      legacy_option_id := 'remote';
      request_note := E'\t' || U&'\00A0';
    WHEN '0190_questionnaire_publication_note_whitespace' THEN
      definition := '[{
        "question_id":"follow-up","position":1,"prompt":"Weight?",
        "type":"number","number_kind":"decimal","minimum":0,"maximum":100,
        "required":true,"allow_unknown":false,"allow_refused":false,"allow_not_applicable":false
      }]';
      definition := jsonb_set(definition, '{0,unit}', to_jsonb(U&'\00A0'::text));
    ELSE RAISE EXCEPTION 'unexpected questionnaire publication upgrade baseline: %', baseline;
  END CASE;
  IF legacy_option_id IS NOT NULL THEN
    definition := jsonb_set(definition, '{0,options,0,option_id}', to_jsonb(legacy_option_id));
    definition := jsonb_set(definition, '{0,options,0,label}', to_jsonb(legacy_option_label));
  END IF;

  SELECT * INTO STRICT owner_context
  FROM app_data.bootstrap_personal_context('https://synthetic-questionnaire-id-' || split_part(baseline, '_', 1) || '.example.test', 'owner');
  SELECT result.draft INTO STRICT draft FROM app_data.create_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id, NULL
  ) AS result;
  SELECT result.draft INTO STRICT published_draft FROM app_data.update_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
    (draft->>'draft_id')::uuid, (draft->>'revision')::integer, definition
  ) AS result;
  SELECT result.publication INTO STRICT published FROM app_data.publish_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
    (published_draft->>'draft_id')::uuid, (published_draft->>'revision')::integer,
    'historical-option-publication', request_note
  ) AS result;
  version_id := (published#>>'{summary,questionnaire_version_id}')::uuid;

  IF published#>>'{summary,publication_note}' IS DISTINCT FROM request_note THEN
    RAISE EXCEPTION 'questionnaire upgrade seed did not save the legacy publication note';
  END IF;

  IF legacy_option_id IS NULL THEN
    IF NOT EXISTS (
      SELECT 1 FROM app_data.questionnaire_questions AS saved
      WHERE saved.questionnaire_version_id = version_id AND saved.question_id = 'follow-up'
        AND saved.unit = definition#>>'{0,unit}'
    ) THEN
      RAISE EXCEPTION 'questionnaire upgrade seed did not save the legacy number unit';
    END IF;
  ELSIF NOT EXISTS (
    SELECT 1 FROM app_data.questionnaire_options AS saved
    WHERE saved.questionnaire_version_id = version_id AND saved.question_id = 'follow-up'
      AND saved.option_id = legacy_option_id AND saved.label = legacy_option_label
  ) THEN
    RAISE EXCEPTION 'questionnaire publication upgrade seed did not save the legacy option fields';
  END IF;

  SELECT result.questionnaire_definition INTO STRICT read_document
  FROM app_data.read_published_questionnaire(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id, version_id
  ) AS result;
  SELECT to_jsonb(saved) INTO STRICT receipt FROM app_data.questionnaire_publish_requests AS saved
  WHERE saved.app_user_id = owner_context.app_user_id AND saved.request_id = 'historical-option-publication';

  SELECT result.draft INTO STRICT draft FROM app_data.create_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id, NULL
  ) AS result;
  SELECT result.draft INTO STRICT pending_draft FROM app_data.update_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
    (draft->>'draft_id')::uuid, (draft->>'revision')::integer, definition
  ) AS result;

  INSERT INTO public.fixture_questionnaire_id_upgrades VALUES (
    baseline,
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
    (published_draft->>'draft_id')::uuid, (published_draft->>'revision')::integer, version_id,
    request_note, read_document, published, receipt, pending_draft, pg_temp.fixture_database_state()
  );
END
$seed$;

COMMIT;

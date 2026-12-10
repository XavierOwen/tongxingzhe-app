\set ON_ERROR_STOP on
\ir database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

CREATE TABLE public.fixture_0186_questionnaire_option_ids (
  app_user_id uuid NOT NULL,
  workspace_id uuid NOT NULL,
  project_id uuid NOT NULL,
  draft_id uuid NOT NULL,
  revision integer NOT NULL,
  version_id uuid NOT NULL,
  published_questionnaire jsonb NOT NULL,
  publication jsonb NOT NULL,
  receipt jsonb NOT NULL,
  pending_draft jsonb NOT NULL,
  business_state jsonb NOT NULL
);

DO $seed$
DECLARE
  owner_context record;
  draft jsonb;
  published_draft jsonb;
  pending_draft jsonb;
  published jsonb;
  read_document jsonb;
  receipt jsonb;
  version_id uuid;
  definition constant jsonb := '[{
    "question_id":"follow-up","position":1,"prompt":"Where?",
    "type":"single_choice","required":true,
    "allow_unknown":false,"allow_refused":false,"allow_not_applicable":false,
    "options":[{"option_id":" on site ","position":1,"label":"On site"}]
  }]';
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0185_questionnaire_publication_expected_revision' THEN
    RAISE EXCEPTION '0186 option ID upgrade fixture requires the applied 0185 baseline';
  END IF;

  SELECT * INTO STRICT owner_context
  FROM app_data.bootstrap_personal_context('https://synthetic-upgrade-0186.example.test', 'owner');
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
    'pre-0186-option-publication', 'Existing choice publication'
  ) AS result;
  version_id := (published#>>'{summary,questionnaire_version_id}')::uuid;

  IF NOT EXISTS (
    SELECT 1 FROM app_data.questionnaire_options AS saved
    WHERE saved.questionnaire_version_id = version_id AND saved.question_id = 'follow-up'
      AND saved.option_id = ' on site '
  ) THEN
    RAISE EXCEPTION '0185 failed to save the legacy option ID';
  END IF;

  SELECT result.questionnaire_definition INTO STRICT read_document
  FROM app_data.read_published_questionnaire(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id, version_id
  ) AS result;
  SELECT to_jsonb(saved) INTO STRICT receipt FROM app_data.questionnaire_publish_requests AS saved
  WHERE saved.app_user_id = owner_context.app_user_id AND saved.request_id = 'pre-0186-option-publication';

  SELECT result.draft INTO STRICT draft FROM app_data.create_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id, NULL
  ) AS result;
  SELECT result.draft INTO STRICT pending_draft FROM app_data.update_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
    (draft->>'draft_id')::uuid, (draft->>'revision')::integer, definition
  ) AS result;

  INSERT INTO public.fixture_0186_questionnaire_option_ids VALUES (
    owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id,
    (published_draft->>'draft_id')::uuid, (published_draft->>'revision')::integer, version_id,
    read_document, published, receipt, pending_draft, pg_temp.fixture_database_state()
  );
END
$seed$;

COMMIT;

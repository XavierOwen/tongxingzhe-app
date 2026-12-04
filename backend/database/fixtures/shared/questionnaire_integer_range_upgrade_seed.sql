\set ON_ERROR_STOP on
\ir database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

DO $baseline$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0177_personal_action_plan_document_utc' THEN
    RAISE EXCEPTION 'questionnaire integer range upgrade requires the real 0177 baseline';
  END IF;
END
$baseline$;

CREATE TABLE public.fixture_0177_questionnaire_integer_range_case (
  context jsonb NOT NULL,
  request_id text NOT NULL,
  published_draft_id uuid NOT NULL,
  published_version_id uuid NOT NULL,
  published_document jsonb NOT NULL,
  published_read_document jsonb NOT NULL,
  published_replay_document jsonb NOT NULL,
  pending_draft jsonb NOT NULL
);

DO $legacy_questionnaire$
DECLARE
  context_row record;
  draft_document jsonb;
  published_document jsonb;
  published_read_document jsonb;
  published_replay_document jsonb;
  impossible_definition jsonb := jsonb_build_array(jsonb_build_object(
    'question_id', 'integer_count',
    'position', 1,
    'prompt', 'How many?',
    'type', 'number',
    'required', true,
    'allow_unknown', false,
    'allow_refused', false,
    'allow_not_applicable', false,
    'number_kind', 'integer',
    'minimum', 0.2,
    'maximum', 0.8
  ));
  request_value constant text := 'pre-0178-integer-range-publication';
  published_draft_id uuid;
  version_id uuid;
BEGIN
  SELECT * INTO STRICT context_row FROM app_data.bootstrap_personal_context(
    'https://synthetic-0177-questionnaire-range.example.test', 'owner'
  );

  SELECT d.draft INTO STRICT draft_document
  FROM app_data.create_questionnaire_draft(
    context_row.app_user_id, context_row.workspace_id,
    context_row.project_id, NULL
  ) AS d;
  SELECT d.draft INTO STRICT draft_document
  FROM app_data.update_questionnaire_draft(
    context_row.app_user_id, context_row.workspace_id,
    context_row.project_id, (draft_document->>'draft_id')::uuid,
    1, impossible_definition
  ) AS d;
  published_draft_id := (draft_document->>'draft_id')::uuid;
  SELECT p.publication INTO STRICT published_document
  FROM app_data.publish_questionnaire_draft(
    context_row.app_user_id, context_row.workspace_id,
    context_row.project_id, (draft_document->>'draft_id')::uuid,
    2, request_value, 'Existing integer range'
  ) AS p;
  version_id := (published_document#>>'{summary,questionnaire_version_id}')::uuid;
  SELECT q.questionnaire_definition INTO STRICT published_read_document
  FROM app_data.read_published_questionnaire(
    context_row.app_user_id, context_row.workspace_id,
    context_row.project_id, version_id
  ) AS q;
  SELECT p.publication INTO STRICT published_replay_document
  FROM app_data.publish_questionnaire_draft(
    context_row.app_user_id, context_row.workspace_id,
    context_row.project_id, (draft_document->>'draft_id')::uuid,
    2, request_value, 'Existing integer range'
  ) AS p;

  SELECT d.draft INTO STRICT draft_document
  FROM app_data.create_questionnaire_draft(
    context_row.app_user_id, context_row.workspace_id,
    context_row.project_id, NULL
  ) AS d;
  SELECT d.draft INTO STRICT draft_document
  FROM app_data.update_questionnaire_draft(
    context_row.app_user_id, context_row.workspace_id,
    context_row.project_id, (draft_document->>'draft_id')::uuid,
    1, impossible_definition
  ) AS d;

  IF published_document IS DISTINCT FROM published_replay_document
    OR published_read_document IS DISTINCT FROM published_document->'questionnaire'
  THEN
    RAISE EXCEPTION '0177 baseline did not preserve old questionnaire read and exact publication replay';
  END IF;

  INSERT INTO public.fixture_0177_questionnaire_integer_range_case VALUES (
    to_jsonb(context_row), request_value, published_draft_id, version_id,
    published_document, published_read_document, published_replay_document,
    draft_document
  );
END
$legacy_questionnaire$;

CREATE TABLE public.fixture_0177_questionnaire_integer_range_catalog AS
SELECT oid, to_jsonb(procedure) AS catalog_row
FROM pg_catalog.pg_proc AS procedure
WHERE procedure.pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace);

CREATE TABLE public.fixture_0177_questionnaire_integer_range_constraints AS
SELECT oid, to_jsonb(constraint_row) AS catalog_row
FROM pg_catalog.pg_constraint AS constraint_row
WHERE constraint_row.connamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace);

CREATE TABLE public.fixture_0177_questionnaire_integer_range_snapshot AS
SELECT pg_temp.fixture_database_state() AS business_state,
  (SELECT count(*) FROM app_migrations.schema_migrations) AS migration_count;

COMMIT;

\set ON_ERROR_STOP on
\ir database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

DO $baseline$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0180_project_reporting_time_zone_read_precision' THEN
    RAISE EXCEPTION 'questionnaire question ID upgrade requires the real 0180 baseline';
  END IF;
END
$baseline$;

CREATE TABLE public.fixture_0180_questionnaire_question_ids_case (
  context jsonb NOT NULL,
  request_id text NOT NULL,
  published_draft_id uuid NOT NULL,
  published_version_id uuid NOT NULL,
  published_document jsonb NOT NULL,
  published_read_document jsonb NOT NULL,
  published_replay_document jsonb NOT NULL,
  published_receipt jsonb NOT NULL,
  pending_draft jsonb NOT NULL
);

DO $legacy_questionnaire$
DECLARE
  context_row record;
  draft_document jsonb;
  published_document jsonb;
  published_read_document jsonb;
  published_replay_document jsonb;
  published_receipt jsonb;
  pending_draft jsonb;
  spaced_definition jsonb := jsonb_build_array(jsonb_build_object(
    'question_id', ' follow-up ',
    'position', 1,
    'prompt', 'Did this occur?',
    'type', 'boolean',
    'required', true,
    'allow_unknown', false,
    'allow_refused', false,
    'allow_not_applicable', false
  ));
  request_value constant text := 'pre-0181-spaced-question-id';
  published_draft_id uuid;
  version_id uuid;
BEGIN
  SELECT * INTO STRICT context_row FROM app_data.bootstrap_personal_context(
    'https://synthetic-0180-questionnaire-question-id.example.test', 'owner'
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
    1, spaced_definition
  ) AS d;
  published_draft_id := (draft_document->>'draft_id')::uuid;
  SELECT p.publication INTO STRICT published_document
  FROM app_data.publish_questionnaire_draft(
    context_row.app_user_id, context_row.workspace_id,
    context_row.project_id, published_draft_id,
    2, request_value, 'Existing spaced question ID'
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
    context_row.project_id, published_draft_id,
    2, request_value, 'Existing spaced question ID'
  ) AS p;
  SELECT to_jsonb(request_row) INTO STRICT published_receipt
  FROM app_data.questionnaire_publish_requests AS request_row
  WHERE request_row.app_user_id = context_row.app_user_id
    AND request_row.request_id = request_value;

  SELECT d.draft INTO STRICT draft_document
  FROM app_data.create_questionnaire_draft(
    context_row.app_user_id, context_row.workspace_id,
    context_row.project_id, NULL
  ) AS d;
  SELECT d.draft INTO STRICT pending_draft
  FROM app_data.update_questionnaire_draft(
    context_row.app_user_id, context_row.workspace_id,
    context_row.project_id, (draft_document->>'draft_id')::uuid,
    1, spaced_definition
  ) AS d;

  IF published_document IS DISTINCT FROM published_replay_document
    OR published_read_document IS DISTINCT FROM published_document->'questionnaire'
    OR published_read_document#>>'{questions,0,question_id}' IS DISTINCT FROM ' follow-up '
  THEN
    RAISE EXCEPTION '0180 baseline did not preserve the published spaced question ID or exact replay';
  END IF;

  INSERT INTO public.fixture_0180_questionnaire_question_ids_case VALUES (
    to_jsonb(context_row), request_value, published_draft_id, version_id,
    published_document, published_read_document, published_replay_document,
    published_receipt, pending_draft
  );
END
$legacy_questionnaire$;

CREATE TABLE public.fixture_0180_questionnaire_question_ids_catalog AS
SELECT oid, to_jsonb(procedure) AS catalog_row
FROM pg_catalog.pg_proc AS procedure
WHERE procedure.pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace);

CREATE TABLE public.fixture_0180_questionnaire_question_ids_snapshot AS
SELECT pg_temp.fixture_database_state() AS business_state,
  (SELECT count(*) FROM app_migrations.schema_migrations) AS migration_count;

COMMIT;

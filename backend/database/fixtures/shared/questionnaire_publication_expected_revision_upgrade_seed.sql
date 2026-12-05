\set ON_ERROR_STOP on
\ir database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

DO $baseline$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0184_questionnaire_answer_state_required' THEN
    RAISE EXCEPTION 'questionnaire publication expected-revision upgrade requires the real 0184 baseline';
  END IF;
END
$baseline$;

CREATE TABLE public.fixture_0184_questionnaire_expected_revision_case (
  context jsonb NOT NULL,
  request_id text NOT NULL,
  published_draft_id uuid NOT NULL,
  published_revision integer NOT NULL,
  published_version_id uuid NOT NULL,
  published_document jsonb NOT NULL,
  published_receipt jsonb NOT NULL,
  pending_draft jsonb NOT NULL
);

DO $seed_questionnaire$
DECLARE
  context_row record;
  draft_document jsonb;
  published_document jsonb;
  published_receipt jsonb;
  pending_draft jsonb;
  question_definition jsonb := jsonb_build_array(jsonb_build_object(
    'question_id', 'check',
    'position', 1,
    'prompt', 'Did this occur?',
    'type', 'boolean',
    'required', true,
    'allow_unknown', false,
    'allow_refused', false,
    'allow_not_applicable', false
  ));
  request_value constant text := 'pre-0185-valid-publication';
  published_draft_id uuid;
  published_revision integer;
  version_id uuid;
BEGIN
  SELECT * INTO STRICT context_row FROM app_data.bootstrap_personal_context(
    'https://synthetic-0184-questionnaire-publication-revision.example.test', 'owner'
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
    1, question_definition
  ) AS d;
  published_draft_id := (draft_document->>'draft_id')::uuid;
  published_revision := (draft_document->>'revision')::integer;
  SELECT p.publication INTO STRICT published_document
  FROM app_data.publish_questionnaire_draft(
    context_row.app_user_id, context_row.workspace_id,
    context_row.project_id, published_draft_id,
    published_revision, request_value, 'Existing valid publication'
  ) AS p;
  version_id := (published_document#>>'{summary,questionnaire_version_id}')::uuid;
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
    (draft_document->>'revision')::integer, question_definition
  ) AS d;

  IF published_document#>>'{questionnaire,questions,0,question_id}' IS DISTINCT FROM 'check'
  THEN
    RAISE EXCEPTION '0184 baseline did not create a normal publication with a valid revision';
  END IF;

  INSERT INTO public.fixture_0184_questionnaire_expected_revision_case VALUES (
    to_jsonb(context_row), request_value, published_draft_id, published_revision, version_id,
    published_document, published_receipt, pending_draft
  );
END
$seed_questionnaire$;

CREATE TABLE public.fixture_0184_questionnaire_expected_revision_catalog AS
SELECT oid, to_jsonb(procedure) AS catalog_row
FROM pg_catalog.pg_proc AS procedure
WHERE procedure.pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace);

CREATE TABLE public.fixture_0184_questionnaire_expected_revision_snapshot AS
SELECT pg_temp.fixture_database_state() AS business_state,
  (SELECT count(*) FROM app_migrations.schema_migrations) AS migration_count;

COMMIT;

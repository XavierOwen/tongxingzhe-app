\set ON_ERROR_STOP on
\ir database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

DO $assert$
DECLARE
  expected public.fixture_0186_questionnaire_option_ids%ROWTYPE;
  read_document jsonb;
  replay_document jsonb;
  receipt_document jsonb;
  draft_document jsonb;
BEGIN
  SELECT * INTO STRICT expected FROM public.fixture_0186_questionnaire_option_ids;

  IF (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0186_questionnaire_publication_option_ids'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM expected.business_state THEN
    RAISE EXCEPTION '0186 upgrade did not preserve pre-existing business rows';
  END IF;

  SELECT result.questionnaire_definition INTO STRICT read_document
  FROM app_data.read_published_questionnaire(
    expected.app_user_id, expected.workspace_id, expected.project_id, expected.version_id
  ) AS result;
  SELECT result.publication INTO STRICT replay_document FROM app_data.publish_questionnaire_draft(
    expected.app_user_id, expected.workspace_id, expected.project_id, expected.draft_id,
    expected.revision, 'pre-0186-option-publication', 'Existing choice publication'
  ) AS result;
  SELECT to_jsonb(saved) INTO STRICT receipt_document FROM app_data.questionnaire_publish_requests AS saved
  WHERE saved.app_user_id = expected.app_user_id AND saved.request_id = 'pre-0186-option-publication';
  SELECT result.draft INTO STRICT draft_document FROM app_data.read_questionnaire_draft(
    expected.app_user_id, expected.workspace_id, expected.project_id, (expected.pending_draft->>'draft_id')::uuid
  ) AS result;

  IF read_document IS DISTINCT FROM expected.published_questionnaire
    OR replay_document IS DISTINCT FROM expected.publication
    OR receipt_document IS DISTINCT FROM expected.receipt
    OR draft_document IS DISTINCT FROM expected.pending_draft
    OR pg_temp.fixture_database_state() IS DISTINCT FROM expected.business_state THEN
    RAISE EXCEPTION '0186 changed the historical questionnaire, receipt, replay, or pending draft';
  END IF;
END
$assert$;

ROLLBACK;

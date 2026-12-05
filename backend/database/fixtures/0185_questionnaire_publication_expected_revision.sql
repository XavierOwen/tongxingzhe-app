\set ON_ERROR_STOP on
\ir shared/database_state.sql

BEGIN;

DO $fixture$
DECLARE
  owner_context record;
  draft jsonb;
  publication jsonb;
  replay jsonb;
  draft_id uuid;
  version_id uuid;
  before_state jsonb;
  error_message text;
  question constant jsonb := '[{"question_id":"check","position":1,"prompt":"Did this occur?","type":"boolean","required":true,"allow_unknown":false,"allow_refused":false,"allow_not_applicable":false}]';
BEGIN
  SELECT * INTO STRICT owner_context
  FROM app_data.bootstrap_personal_context(
    'https://synthetic-0185.example.test', 'owner'
  );
  SELECT created.draft INTO STRICT draft
  FROM app_data.create_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id,
    owner_context.project_id, NULL
  ) AS created;
  draft_id := (draft->>'draft_id')::uuid;
  SELECT updated.draft INTO STRICT draft
  FROM app_data.update_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id,
    owner_context.project_id, draft_id, 1, question
  ) AS updated;

  before_state := pg_temp.fixture_database_state();

  BEGIN
    PERFORM 1 FROM app_data.publish_questionnaire_draft(
      owner_context.app_user_id, owner_context.workspace_id,
      owner_context.project_id, draft_id, NULL,
      '0185-current-revision', 'Expected revision validation'
    );
  EXCEPTION WHEN invalid_parameter_value THEN
    GET STACKED DIAGNOSTICS error_message = MESSAGE_TEXT;
  END;

  IF error_message IS DISTINCT FROM 'invalid publication'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM before_state
  THEN
    RAISE EXCEPTION '0185 NULL expected revision was not rejected without changes';
  END IF;

  error_message := NULL;
  BEGIN
    PERFORM 1 FROM app_data.publish_questionnaire_draft(
      owner_context.app_user_id, owner_context.workspace_id,
      owner_context.project_id, draft_id, 1,
      '0185-stale-revision', 'Expected revision validation'
    );
  EXCEPTION WHEN serialization_failure THEN
    GET STACKED DIAGNOSTICS error_message = MESSAGE_TEXT;
  END;

  IF error_message IS DISTINCT FROM 'draft changed'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM before_state
  THEN
    RAISE EXCEPTION '0185 stale expected revision was not an unchanged draft conflict';
  END IF;

  SELECT created.publication INTO STRICT publication
  FROM app_data.publish_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id,
    owner_context.project_id, draft_id, 2,
    '0185-current-revision', 'Expected revision validation'
  ) AS created;
  version_id := (publication#>>'{summary,questionnaire_version_id}')::uuid;
  IF NOT EXISTS (SELECT 1 FROM app_data.questionnaire_versions AS version_row
      WHERE version_row.questionnaire_version_id = version_id
        AND version_row.project_id = owner_context.project_id
        AND version_row.is_current AND version_row.status = 'published')
    OR (SELECT draft_row.status FROM app_data.questionnaire_drafts AS draft_row
      WHERE draft_row.questionnaire_draft_id = draft_id) IS DISTINCT FROM 'published'
    OR (SELECT count(*) FROM app_data.questionnaire_publish_requests AS request_row
      WHERE request_row.app_user_id = owner_context.app_user_id
        AND request_row.request_id = '0185-current-revision') <> 1
  THEN
    RAISE EXCEPTION '0185 current expected revision did not publish using the rejected request ID';
  END IF;

  before_state := pg_temp.fixture_database_state();
  SELECT created.publication INTO STRICT replay
  FROM app_data.publish_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id,
    owner_context.project_id, draft_id, NULL,
    '0185-current-revision', 'Expected revision validation'
  ) AS created;
  IF replay IS DISTINCT FROM publication
    OR pg_temp.fixture_database_state() IS DISTINCT FROM before_state
  THEN
    RAISE EXCEPTION '0185 NULL-revision replay changed the published receipt or version';
  END IF;
END
$fixture$;

ROLLBACK;

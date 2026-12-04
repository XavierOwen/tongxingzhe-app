\set ON_ERROR_STOP on

BEGIN;

DO $fixture$
DECLARE
  owner_context record;
  draft jsonb;
  publication jsonb;
  replay jsonb;
  draft_id uuid;
  version_id uuid;
  versions_before jsonb;
  receipts_before jsonb;
  draft_before jsonb;
  error_state text;
  error_message text;
  question constant jsonb := '[{"question_id":"check","position":1,"prompt":"Did this occur?","type":"boolean","required":true,"allow_unknown":false,"allow_refused":false,"allow_not_applicable":false}]';
BEGIN
  SELECT * INTO STRICT owner_context
  FROM app_data.bootstrap_personal_context(
    'https://synthetic-0179.example.test', 'owner'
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

  SELECT coalesce(jsonb_agg(to_jsonb(version_row) ORDER BY version_row.version_number), '[]'::jsonb)
  INTO versions_before
  FROM app_data.questionnaire_versions AS version_row
  WHERE version_row.project_id = owner_context.project_id;
  SELECT coalesce(jsonb_agg(to_jsonb(request_row) ORDER BY request_row.request_id), '[]'::jsonb)
  INTO receipts_before
  FROM app_data.questionnaire_publish_requests AS request_row
  WHERE request_row.app_user_id = owner_context.app_user_id;
  SELECT to_jsonb(draft_row) INTO STRICT draft_before
  FROM app_data.questionnaire_drafts AS draft_row
  WHERE draft_row.questionnaire_draft_id = draft_id;

  BEGIN
    PERFORM 1 FROM app_data.publish_questionnaire_draft(
      owner_context.app_user_id, owner_context.workspace_id,
      owner_context.project_id, draft_id, 2,
      '0179-missing-note', NULL
    );
  EXCEPTION WHEN SQLSTATE '22023' THEN
    GET STACKED DIAGNOSTICS error_state = RETURNED_SQLSTATE,
      error_message = MESSAGE_TEXT;
  END;

  IF error_state IS DISTINCT FROM '22023'
    OR error_message IS DISTINCT FROM 'invalid publication'
    OR (SELECT coalesce(jsonb_agg(to_jsonb(version_row) ORDER BY version_row.version_number), '[]'::jsonb)
      FROM app_data.questionnaire_versions AS version_row
      WHERE version_row.project_id = owner_context.project_id)
      IS DISTINCT FROM versions_before
    OR (SELECT coalesce(jsonb_agg(to_jsonb(request_row) ORDER BY request_row.request_id), '[]'::jsonb)
      FROM app_data.questionnaire_publish_requests AS request_row
      WHERE request_row.app_user_id = owner_context.app_user_id)
      IS DISTINCT FROM receipts_before
    OR (SELECT to_jsonb(draft_row) FROM app_data.questionnaire_drafts AS draft_row
      WHERE draft_row.questionnaire_draft_id = draft_id)
      IS DISTINCT FROM draft_before
  THEN
    RAISE EXCEPTION '0179 NULL note published or changed versions, receipt, or draft';
  END IF;

  SELECT created.publication INTO STRICT publication
  FROM app_data.publish_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id,
    owner_context.project_id, draft_id, 2,
    '0179-missing-note', '  A normal change note  '
  ) AS created;
  version_id := (publication#>>'{summary,questionnaire_version_id}')::uuid;
  IF publication#>>'{summary,publication_note}' IS DISTINCT FROM 'A normal change note'
    OR NOT EXISTS (SELECT 1 FROM app_data.questionnaire_versions AS version_row
      WHERE version_row.questionnaire_version_id = version_id
        AND version_row.is_current AND version_row.status = 'published'
        AND version_row.publication_note = 'A normal change note')
  THEN
    RAISE EXCEPTION '0179 valid note was not trimmed and published as current';
  END IF;

  SELECT created.publication INTO STRICT replay
  FROM app_data.publish_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id,
    owner_context.project_id, draft_id, 2,
    '0179-missing-note', '  A normal change note  '
  ) AS created;
  IF replay IS DISTINCT FROM publication
    OR (SELECT count(*) FROM app_data.questionnaire_publish_requests AS request_row
      WHERE request_row.app_user_id = owner_context.app_user_id
        AND request_row.request_id = '0179-missing-note') <> 1
  THEN
    RAISE EXCEPTION '0179 valid note exact replay changed the publication receipt';
  END IF;
END
$fixture$;

ROLLBACK;

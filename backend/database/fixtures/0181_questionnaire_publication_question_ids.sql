\set ON_ERROR_STOP on

BEGIN;

DO $fixture$
DECLARE
  owner_context record;
  draft jsonb;
  publication jsonb;
  draft_id uuid;
  version_id uuid;
  versions_before jsonb;
  receipts_before jsonb;
  draft_before jsonb;
  error_state text;
  error_message text;
  result record;
  payload jsonb;
  question jsonb;
BEGIN
  SELECT * INTO STRICT owner_context
  FROM app_data.bootstrap_personal_context(
    'https://synthetic-0181.example.test', 'owner'
  );
  SELECT created.draft INTO STRICT draft
  FROM app_data.create_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id,
    owner_context.project_id, NULL
  ) AS created;
  draft_id := (draft->>'draft_id')::uuid;
  question := jsonb_build_array(jsonb_build_object(
    'question_id', ' follow-up ', 'position', 1, 'prompt', 'Follow up?',
    'type', 'boolean', 'required', true,
    'allow_unknown', false, 'allow_refused', false,
    'allow_not_applicable', false
  ));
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
      '0181-question-id', 'Question ID regression'
    );
  EXCEPTION WHEN SQLSTATE '22023' THEN
    GET STACKED DIAGNOSTICS error_state = RETURNED_SQLSTATE,
      error_message = MESSAGE_TEXT;
  END;

  IF error_state IS DISTINCT FROM '22023'
    OR error_message IS DISTINCT FROM 'invalid definition'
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
    RAISE EXCEPTION '0181 edge-spaced question ID published or changed versions, receipt, or draft';
  END IF;

  question := jsonb_set(question, '{0,question_id}', to_jsonb('follow up'::text));
  SELECT updated.draft INTO STRICT draft
  FROM app_data.update_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id,
    owner_context.project_id, draft_id, 2, question
  ) AS updated;
  SELECT created.publication INTO STRICT publication
  FROM app_data.publish_questionnaire_draft(
    owner_context.app_user_id, owner_context.workspace_id,
    owner_context.project_id, draft_id, 3,
    '0181-question-id', 'Question ID regression'
  ) AS created;
  version_id := (publication#>>'{summary,questionnaire_version_id}')::uuid;
  IF publication#>>'{questionnaire,questions,0,question_id}' IS DISTINCT FROM 'follow up'
    OR NOT EXISTS (SELECT 1 FROM app_data.questionnaire_versions AS version_row
      WHERE version_row.questionnaire_version_id = version_id
        AND version_row.is_current AND version_row.status = 'published')
  THEN
    RAISE EXCEPTION '0181 interior-space question ID did not publish as current';
  END IF;

  payload := jsonb_build_object(
    'contactId', '0181-question-id-contact',
    'workspaceId', owner_context.workspace_id,
    'projectId', owner_context.project_id,
    'questionnaireVersionId', version_id,
    'occurredAtUtc', '2030-02-01T18:00:00Z',
    'occurredTimeZone', 'UTC', 'channel', 'voice_call',
    'channelDetail', NULL,
    'location', jsonb_build_object('kind', 'not_applicable'),
    'reachCount', 1, 'interestLevel', 2, 'targetLinks', '[]'::jsonb,
    'answers', jsonb_build_array(jsonb_build_object(
      'questionId', 'follow up', 'state', 'answered',
      'type', 'boolean', 'value', true
    ))
  );
  SELECT * INTO STRICT result FROM app_data.apply_contact_submit_v3(
    owner_context.app_user_id, '0181-question-id-submit', 1,
    'contact.submit.v1', '0181-device',
    '0181-question-id-contact', 0, payload
  );
  IF result.result_code IS DISTINCT FROM 'accepted' THEN
    RAISE EXCEPTION '0181 interior-space question answer was not accepted: %', to_jsonb(result);
  END IF;
END
$fixture$;

ROLLBACK;

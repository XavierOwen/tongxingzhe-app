\set ON_ERROR_STOP on

BEGIN;

DO $fixture$
DECLARE
  owner_context record;
  draft jsonb;
  publication jsonb;
  draft_id uuid;
  published_version_id uuid;
  current_versions_before jsonb;
  publish_receipts_before jsonb;
  draft_before jsonb;
  error_state text;
  error_message text;
  result record;
  payload jsonb;
  control record;
  contact_id text;
  required_number constant jsonb := '{
    "question_id":"count","position":1,"prompt":"How many?","type":"number","required":true,
    "allow_unknown":false,"allow_refused":false,"allow_not_applicable":false
  }';
BEGIN
  SELECT * INTO STRICT owner_context
  FROM app_data.bootstrap_personal_context(
    'https://synthetic-0178.example.test', 'owner'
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
    owner_context.project_id, draft_id, 1,
    jsonb_build_array(required_number || '{"number_kind":"integer","minimum":0.2,"maximum":0.8}'::jsonb)
  ) AS updated;

  SELECT coalesce(jsonb_agg(to_jsonb(version_row) ORDER BY version_row.version_number), '[]'::jsonb)
  INTO current_versions_before
  FROM app_data.questionnaire_versions AS version_row
  WHERE version_row.project_id = owner_context.project_id;
  SELECT coalesce(jsonb_agg(to_jsonb(request_row) ORDER BY request_row.request_id), '[]'::jsonb)
  INTO publish_receipts_before
  FROM app_data.questionnaire_publish_requests AS request_row
  WHERE request_row.app_user_id = owner_context.app_user_id;
  SELECT to_jsonb(draft_row) INTO STRICT draft_before
  FROM app_data.questionnaire_drafts AS draft_row
  WHERE draft_row.questionnaire_draft_id = draft_id;

  BEGIN
    PERFORM 1 FROM app_data.publish_questionnaire_draft(
      owner_context.app_user_id, owner_context.workspace_id,
      owner_context.project_id, draft_id, 2,
      '0178-integer-range-retry', 'Integer range regression'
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
      IS DISTINCT FROM current_versions_before
    OR (SELECT coalesce(jsonb_agg(to_jsonb(request_row) ORDER BY request_row.request_id), '[]'::jsonb)
      FROM app_data.questionnaire_publish_requests AS request_row
      WHERE request_row.app_user_id = owner_context.app_user_id)
      IS DISTINCT FROM publish_receipts_before
    OR (SELECT to_jsonb(draft_row) FROM app_data.questionnaire_drafts AS draft_row
      WHERE draft_row.questionnaire_draft_id = draft_id)
      IS DISTINCT FROM draft_before
  THEN
    RAISE EXCEPTION '0178 published an integer range with no possible answer or changed state';
  END IF;

  FOR control IN SELECT * FROM (VALUES
    ('0178-integer-range-retry','integer',3,-1.2::numeric,-0.8::numeric,-1::numeric),
    ('0178-decimal-range','decimal',2,0.2::numeric,0.8::numeric,0.5::numeric),
    ('0178-without-upper-bound','integer',2,2.5::numeric,NULL::numeric,3::numeric)
  ) AS examples(request_key,number_kind,revision,minimum,maximum,answer) LOOP
    IF control.revision = 2 THEN
      SELECT created.draft INTO STRICT draft
      FROM app_data.create_questionnaire_draft(
        owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id, published_version_id
      ) AS created;
      draft_id := (draft->>'draft_id')::uuid;
    END IF;
    SELECT updated.draft INTO STRICT draft
    FROM app_data.update_questionnaire_draft(
      owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id, draft_id, control.revision - 1,
      jsonb_build_array(required_number || jsonb_strip_nulls(jsonb_build_object(
        'number_kind', control.number_kind, 'minimum', control.minimum, 'maximum', control.maximum)))
    ) AS updated;
    SELECT created.publication INTO STRICT publication
    FROM app_data.publish_questionnaire_draft(
      owner_context.app_user_id, owner_context.workspace_id, owner_context.project_id, draft_id, control.revision,
      control.request_key, 'Integer range regression'
    ) AS created;
    published_version_id := (publication#>>'{summary,questionnaire_version_id}')::uuid;
    IF NOT EXISTS (SELECT 1 FROM app_data.questionnaire_versions AS version_row
      WHERE version_row.questionnaire_version_id = published_version_id
        AND version_row.is_current AND version_row.status = 'published') THEN
      RAISE EXCEPTION '0178 valid % range did not become current', control.number_kind;
    END IF;

    contact_id := control.request_key || '-contact';
    payload := jsonb_build_object(
      'contactId', contact_id, 'workspaceId', owner_context.workspace_id,
      'projectId', owner_context.project_id, 'questionnaireVersionId', published_version_id,
      'occurredAtUtc', '2030-02-01T18:00:00Z', 'occurredTimeZone', 'UTC', 'channel', 'voice_call',
      'channelDetail', NULL, 'location', jsonb_build_object('kind', 'not_applicable'),
      'reachCount', 1, 'interestLevel', 2, 'targetLinks', '[]'::jsonb,
      'answers', jsonb_build_array(jsonb_build_object(
        'questionId', 'count', 'state', 'answered', 'type', 'number', 'value', control.answer))
    );
    SELECT * INTO STRICT result FROM app_data.apply_contact_submit_v3(
      owner_context.app_user_id, control.request_key || '-submit', 1,
      'contact.submit.v1', '0178-device', contact_id, 0, payload
    );
    IF result.result_code IS DISTINCT FROM 'accepted' THEN
      RAISE EXCEPTION '0178 valid % control submission failed: %', control.number_kind, to_jsonb(result);
    END IF;
  END LOOP;
END
$fixture$;

ROLLBACK;

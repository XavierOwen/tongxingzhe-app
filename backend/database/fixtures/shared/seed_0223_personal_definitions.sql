-- Add published questionnaire versions, a working draft, and a compatible metric
-- to the active actor_0221 account and its current personal project.
\set ON_ERROR_STOP on

DO $seed$
DECLARE
  actor record;
  draft_document jsonb;
  publication_document jsonb;
  questionnaire_document jsonb;
  reference_version_id uuid;
  candidate_version_id uuid;
  working_draft_id uuid;
  metric_id uuid := gen_random_uuid();
  event_document jsonb;
  contact_result record;
  payload jsonb;
  questions jsonb := $json$
    [{"question_id":"interest","position":1,"prompt":"目前的兴趣程度",
      "type":"single_choice","required":true,"allow_unknown":true,
      "allow_refused":true,"allow_not_applicable":false,
      "options":[{"option_id":"low","position":1,"label":"较低"},
        {"option_id":"high","position":2,"label":"较高"}]}]
  $json$::jsonb;
BEGIN
  SELECT * INTO STRICT actor FROM actor_0221;

  SELECT draft INTO STRICT draft_document
  FROM app_data.create_questionnaire_draft(
    actor.app_user_id, actor.workspace_id, actor.project_id, actor.questionnaire_version_id
  );
  SELECT draft INTO STRICT draft_document
  FROM app_data.update_questionnaire_draft(
    actor.app_user_id, actor.workspace_id, actor.project_id,
    (draft_document->>'draft_id')::uuid, 1, questions
  );
  SELECT publication INTO STRICT publication_document
  FROM app_data.publish_questionnaire_draft(
    actor.app_user_id, actor.workspace_id, actor.project_id,
    (draft_document->>'draft_id')::uuid, 2,
    actor.subject || '-0223-publish-reference', '0223 reference questionnaire'
  );
  reference_version_id := (publication_document#>>'{summary,questionnaire_version_id}')::uuid;

  SELECT draft INTO STRICT draft_document
  FROM app_data.create_questionnaire_draft(
    actor.app_user_id, actor.workspace_id, actor.project_id, reference_version_id
  );
  SELECT draft INTO STRICT draft_document
  FROM app_data.update_questionnaire_draft(
    actor.app_user_id, actor.workspace_id, actor.project_id,
    (draft_document->>'draft_id')::uuid, 1, questions
  );
  SELECT publication INTO STRICT publication_document
  FROM app_data.publish_questionnaire_draft(
    actor.app_user_id, actor.workspace_id, actor.project_id,
    (draft_document->>'draft_id')::uuid, 2,
    actor.subject || '-0223-publish-candidate', '0223 compatible candidate questionnaire'
  );
  candidate_version_id := (publication_document#>>'{summary,questionnaire_version_id}')::uuid;

  SELECT draft INTO STRICT draft_document
  FROM app_data.create_questionnaire_draft(
    actor.app_user_id, actor.workspace_id, actor.project_id, candidate_version_id
  );
  working_draft_id := (draft_document->>'draft_id')::uuid;
  SELECT draft INTO STRICT draft_document
  FROM app_data.update_questionnaire_draft(
    actor.app_user_id, actor.workspace_id, actor.project_id, working_draft_id, 1,
    jsonb_set(questions, '{0,prompt}', '"兴趣程度（工作草稿）"'::jsonb)
  );

  SELECT questionnaire_definition INTO STRICT questionnaire_document
  FROM app_data.read_published_questionnaire(
    actor.app_user_id, actor.workspace_id, actor.project_id, reference_version_id
  );
  IF jsonb_array_length(questionnaire_document->'questions') <> 1
    OR jsonb_array_length(questionnaire_document#>'{questions,0,options}') <> 2 THEN
    RAISE EXCEPTION '0223 reference publication is missing its option question';
  END IF;
  SELECT questionnaire_definition INTO STRICT questionnaire_document
  FROM app_data.read_published_questionnaire(
    actor.app_user_id, actor.workspace_id, actor.project_id, candidate_version_id
  );
  IF jsonb_array_length(questionnaire_document#>'{questions,0,options}') <> 2
    OR NOT EXISTS (SELECT 1 FROM app_data.questionnaire_drafts
      WHERE questionnaire_draft_id = working_draft_id AND project_id = actor.project_id AND status = 'draft'
        AND jsonb_array_length(definition#>'{questions,0,options}') = 2) THEN
    RAISE EXCEPTION '0223 candidate publication or unpublished working draft is missing';
  END IF;

  payload := jsonb_build_object(
    'workspaceId', actor.workspace_id, 'projectId', actor.project_id,
    'occurredAtUtc', '2030-01-08T18:00:00Z', 'occurredTimeZone', 'UTC',
    'channel', 'voice_call', 'location', jsonb_build_object('kind', 'not_applicable'),
    'reachCount', 1, 'interestLevel', 2,
    'answers', jsonb_build_array(jsonb_build_object(
      'questionId', 'interest', 'state', 'answered', 'type', 'single_choice', 'value', 'low'
    )), 'targetLinks', '[]'::jsonb
  );
  SELECT * INTO STRICT contact_result FROM app_data.apply_contact_submit_v3(
    actor.app_user_id, actor.subject || '-0223-reference-contact', 1, 'contact.submit.v1',
    '0223-device', actor.subject || '-0223-reference-contact', 0,
    payload || jsonb_build_object('contactId', actor.subject || '-0223-reference-contact',
      'questionnaireVersionId', reference_version_id)
  );
  IF contact_result.result_code IS DISTINCT FROM 'accepted' THEN
    RAISE EXCEPTION '0223 reference contact was not accepted: %', contact_result;
  END IF;

  SELECT * INTO STRICT contact_result FROM app_data.apply_contact_submit_v3(
    actor.app_user_id, actor.subject || '-0223-candidate-contact', 1, 'contact.submit.v1',
    '0223-device', actor.subject || '-0223-candidate-contact', 0,
    payload || jsonb_build_object('contactId', actor.subject || '-0223-candidate-contact',
      'questionnaireVersionId', candidate_version_id)
  );
  IF contact_result.result_code IS DISTINCT FROM 'accepted' THEN
    RAISE EXCEPTION '0223 candidate contact was not accepted: %', contact_result;
  END IF;

  SELECT event INTO STRICT event_document
  FROM app_data.record_questionnaire_metric_compatibility(
    actor.app_user_id, actor.workspace_id, actor.project_id, metric_id,
    '0223 interest distribution', 'distribution',
    reference_version_id, 'interest', candidate_version_id, 'interest',
    'compatible', 'Same question type and option ids', '0223-metric-' || metric_id::text
  );
  IF event_document->>'action' IS DISTINCT FROM 'decided'
    OR event_document->>'decision' IS DISTINCT FROM 'compatible'
    OR (SELECT count(*) FROM app_data.questionnaire_metric_members
      WHERE questionnaire_metric_id = metric_id) <> 2 THEN
    RAISE EXCEPTION '0223 compatible metric event or members were not created: %', event_document;
  END IF;
END
$seed$;

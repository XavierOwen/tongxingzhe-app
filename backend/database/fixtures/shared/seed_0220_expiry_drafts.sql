-- Synthetic retained, deleted, cross-owner, and upgraded drafts for 0220.
-- Caller owns the surrounding transaction.
\set ON_ERROR_STOP on

CREATE TEMP TABLE actor_0220 AS
SELECT c.*, gen_random_uuid() AS cycle
FROM app_data.bootstrap_personal_context(
  'https://synthetic-0220.example.test', :'subject_0220'
) AS c;

CREATE TEMP TABLE other_0220 AS
SELECT c.*, gen_random_uuid() AS cycle
FROM app_data.bootstrap_personal_context(
  'https://synthetic-0220.example.test', :'subject_0220' || '-other'
) AS c;

DO $seed$
DECLARE
  actor record;
  other_actor record;
  result record;
  payload jsonb;
  next_version uuid := gen_random_uuid();
BEGIN
  SELECT * INTO STRICT actor FROM actor_0220;
  SELECT * INTO STRICT other_actor FROM other_0220;

  INSERT INTO app_data.questionnaire_versions (
    questionnaire_version_id, project_id, version_number, status, is_current
  ) VALUES (next_version, actor.project_id, 2, 'published', false);

  payload := jsonb_build_object(
    'draftId', 'live', 'workspaceId', actor.workspace_id,
    'projectId', actor.project_id,
    'questionnaireVersionId', actor.questionnaire_version_id,
    'createdAtUtc', '2030-01-08T18:00:00Z',
    'updatedAtUtc', '2030-01-08T18:00:00Z', 'answers', '[]'::jsonb
  );
  SELECT * INTO STRICT result FROM app_data.apply_draft_upsert_v3(
    actor.app_user_id, '0220-live', 1, 'draft.upsert.v1', '0220-device', 'live', 0, payload
  );
  IF result.result_code IS DISTINCT FROM 'accepted' THEN
    RAISE EXCEPTION '0220 live draft was not accepted: %', result;
  END IF;

  payload := payload || '{"draftId":"discard"}'::jsonb;
  SELECT * INTO STRICT result FROM app_data.apply_draft_upsert_v3(
    actor.app_user_id, '0220-discard-create', 1, 'draft.upsert.v1', '0220-device', 'discard', 0, payload
  );
  IF result.result_code IS DISTINCT FROM 'accepted' THEN
    RAISE EXCEPTION '0220 discard draft was not accepted: %', result;
  END IF;
  SELECT * INTO STRICT result FROM app_data.apply_draft_delete(
    actor.app_user_id, '0220-discard-delete', 1, 'draft.delete.v1', '0220-device', 'discard', 1,
    jsonb_build_object('draftId', 'discard', 'workspaceId', actor.workspace_id, 'projectId', actor.project_id)
  );
  IF result.result_code IS DISTINCT FROM 'accepted' THEN
    RAISE EXCEPTION '0220 discard delete was not accepted: %', result;
  END IF;

  payload := jsonb_build_object(
    'draftId', 'live', 'workspaceId', other_actor.workspace_id,
    'projectId', other_actor.project_id,
    'questionnaireVersionId', other_actor.questionnaire_version_id,
    'createdAtUtc', '2030-01-08T18:00:00Z',
    'updatedAtUtc', '2030-01-08T18:00:00Z', 'answers', '[]'::jsonb
  );
  SELECT * INTO STRICT result FROM app_data.apply_draft_upsert_v3(
    other_actor.app_user_id, '0220-other-live', 1, 'draft.upsert.v1', '0220-other-device', 'live', 0, payload
  );
  IF result.result_code IS DISTINCT FROM 'accepted' THEN
    RAISE EXCEPTION '0220 other live draft was not accepted: %', result;
  END IF;

  payload := jsonb_build_object(
    'draftId', 'upgraded', 'workspaceId', actor.workspace_id,
    'projectId', actor.project_id, 'questionnaireVersionId', next_version,
    'upgradedFromDraftId', 'live',
    'createdAtUtc', '2030-01-08T18:15:00Z',
    'updatedAtUtc', '2030-01-08T18:15:00Z', 'answers', '[]'::jsonb
  );
  SELECT * INTO STRICT result FROM app_data.apply_draft_upsert_v3(
    actor.app_user_id, '0220-upgraded', 1, 'draft.upsert.v1', '0220-device', 'upgraded', 0, payload
  );
  IF result.result_code IS DISTINCT FROM 'accepted' THEN
    RAISE EXCEPTION '0220 upgraded draft was not accepted: %', result;
  END IF;
END
$seed$;

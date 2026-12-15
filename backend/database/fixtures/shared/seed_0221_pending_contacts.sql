-- Synthetic pending contact conflict; caller owns the surrounding transaction.
\set ON_ERROR_STOP on

CREATE TEMP TABLE actor_0221 AS
SELECT c.*, gen_random_uuid() AS cycle, :'subject_0221'::text AS subject
FROM app_data.bootstrap_personal_context(
  'https://synthetic-0221.example.test', :'subject_0221'
) AS c;

DO $seed$
DECLARE
  actor record;
  result record;
  conflict_payload jsonb;
  contact_id text;
  attempt_id text;
  payload jsonb;
BEGIN
  SELECT * INTO STRICT actor FROM actor_0221;
  contact_id := actor.subject || '-contact';
  attempt_id := actor.subject || '-attempt';

  SELECT * INTO STRICT result FROM app_data.apply_contact_attempt_submit(
    actor.app_user_id, actor.subject || '-attempt-submit', 1, 'contact.attempt.submit.v1',
    '0221-device', attempt_id, 0,
    jsonb_build_object(
      'attemptId', attempt_id, 'workspaceId', actor.workspace_id, 'projectId', actor.project_id,
      'occurredAtUtc', '2030-01-08T17:00:00Z', 'occurredTimeZone', 'UTC', 'channel', 'voice_call'
    )
  );
  IF result.result_code IS DISTINCT FROM 'accepted' THEN
    RAISE EXCEPTION '0221 attempt was not accepted: %', result;
  END IF;

  payload := jsonb_build_object(
    'contactId', contact_id, 'workspaceId', actor.workspace_id, 'projectId', actor.project_id,
    'questionnaireVersionId', actor.questionnaire_version_id, 'sourceAttemptId', attempt_id,
    'occurredAtUtc', '2030-01-08T18:00:00Z', 'occurredTimeZone', 'UTC', 'channel', 'face_to_face',
    'location', jsonb_build_object('kind', 'pending_resolution', 'latitude', 41.7897,
      'longitude', -87.5997, 'accuracyMeters', 8.5),
    'reachCount', 1, 'interestLevel', 2, 'answers', '[]'::jsonb, 'targetLinks', '[]'::jsonb
  );
  SELECT * INTO STRICT result FROM app_data.apply_contact_submit_v3(
    actor.app_user_id, actor.subject || '-contact-submit', 1, 'contact.submit.v1',
    '0221-device', contact_id, 0, payload
  );
  IF result.result_code IS DISTINCT FROM 'accepted' THEN
    RAISE EXCEPTION '0221 contact was not accepted: %', result;
  END IF;

  SELECT * INTO STRICT result FROM app_data.apply_contact_revise_v3(
    actor.app_user_id, actor.subject || '-contact-revise', 1, 'contact.revise.v1',
    '0221-device-a', contact_id, 1,
    payload || jsonb_build_object('reason', '0221 first edit', 'interestLevel', 4)
  );
  IF result.result_code IS DISTINCT FROM 'accepted' THEN
    RAISE EXCEPTION '0221 first revision was not accepted: %', result;
  END IF;

  SELECT * INTO STRICT result FROM app_data.apply_contact_revise_v3(
    actor.app_user_id, actor.subject || '-contact-stale', 1, 'contact.revise.v1',
    '0221-device-b', contact_id, 1,
    payload || jsonb_build_object('reason', '0221 concurrent edit', 'interestLevel', 0)
  );
  IF result.result_code IS DISTINCT FROM 'conflict'
    OR result.failure_code IS DISTINCT FROM 'contact_revision_conflict' THEN
    RAISE EXCEPTION '0221 stale revision did not conflict: %', result;
  END IF;

  SELECT conflict.conflict_payload INTO STRICT conflict_payload
  FROM app_data.read_contact_revision_conflict(
    actor.app_user_id, actor.workspace_id, actor.project_id, actor.subject || '-contact-stale'
  ) AS conflict;
  IF conflict_payload->>'contactId' IS DISTINCT FROM contact_id
    OR conflict_payload->>'currentRevision' IS DISTINCT FROM '2'
    OR conflict_payload->'conflictingFields' IS DISTINCT FROM '["interestLevel"]'::jsonb
    OR conflict_payload#>>'{currentSnapshot,interestLevel}' IS DISTINCT FROM '4'
    OR conflict_payload#>>'{proposedSnapshot,interestLevel}' IS DISTINCT FROM '0' THEN
    RAISE EXCEPTION '0221 pending conflict was not readable as expected: %', conflict_payload;
  END IF;
END
$seed$;

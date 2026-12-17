CREATE TEMP TABLE draft_attempt_scope_0267 AS
SELECT c.*,gen_random_uuid() AS cycle
FROM app_data.bootstrap_personal_context('https://synthetic-0267.example.test','draft-owner') c;

DO $draft_seed$
DECLARE a record; attempt_result record; draft_result record;
BEGIN
  SELECT * INTO STRICT a FROM draft_attempt_scope_0267;
  SELECT * INTO STRICT attempt_result FROM app_data.apply_contact_attempt_submit(
    a.app_user_id,'0267-attempt',1,'contact.attempt.submit.v1','device','0267-attempt',0,
    jsonb_build_object('attemptId','0267-attempt','workspaceId',a.workspace_id,'projectId',a.project_id,
      'occurredAtUtc','2030-01-08T17:00:00Z','occurredTimeZone','UTC','channel','voice_call')
  );
  SELECT * INTO STRICT draft_result FROM app_data.apply_draft_upsert_v3(
    a.app_user_id,'0267-draft',1,'draft.upsert.v1','device','0267-draft',0,
    jsonb_build_object('draftId','0267-draft','workspaceId',a.workspace_id,'projectId',a.project_id,
      'questionnaireVersionId',a.questionnaire_version_id,'createdAtUtc','2030-01-08T18:00:00Z',
      'updatedAtUtc','2030-01-08T18:00:00Z','sourceAttemptId','0267-attempt','answers','[]'::jsonb)
  );
  IF attempt_result.result_code IS DISTINCT FROM 'accepted' OR draft_result.result_code IS DISTINCT FROM 'accepted'
  THEN RAISE EXCEPTION '0267 expected accepted source attempt and linked draft'; END IF;
  PERFORM app_private.request_account_deletion_v1(a.app_user_id,a.cycle);
END
$draft_seed$;

-- The same two organization authors own actual personal submissions and drafts.
\ir atomic_account_scope_0288.sql
DO $personal$
DECLARE c record; result record; payload jsonb;
BEGIN
  IF (SELECT count(*) FROM personal_0288)<>2 THEN RAISE EXCEPTION '0288 missing independent personal contexts'; END IF;
  FOR c IN TABLE personal_0288 LOOP
    payload:=jsonb_build_object('contactId',c.contact_id,'workspaceId',c.workspace_id,'projectId',c.project_id,
      'questionnaireVersionId',c.questionnaire_version_id,'occurredAtUtc','2024-01-01T00:00:00Z','occurredTimeZone','UTC',
      'channel','video_call','location',jsonb_build_object('kind','not_applicable'),'reachCount',3,'interestLevel',2,
      'answers','[]'::jsonb,'targetLinks','[]'::jsonb);
    SELECT * INTO STRICT result FROM app_data.apply_contact_submit_v3(c.actor_id,c.contact_id||'-submit',1,
      'contact.submit.v1','0288-device',c.contact_id,0,payload);
    IF result.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0288 personal contact rejected: %',result; END IF;
    SELECT * INTO STRICT result FROM app_data.apply_contact_revise_v3(c.actor_id,c.contact_id||'-revise',1,
      'contact.revise.v1','0288-device',c.contact_id,1,payload||jsonb_build_object('interestLevel',3,'reason','0288 actual personal revision'));
    IF result.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0288 personal revision rejected: %',result; END IF;
    SELECT * INTO STRICT result FROM app_data.apply_draft_upsert_v3(c.actor_id,c.draft_id||'-upsert',1,'draft.upsert.v1',
      '0288-device',c.draft_id,0,jsonb_build_object('draftId',c.draft_id,'workspaceId',c.workspace_id,'projectId',c.project_id,
        'questionnaireVersionId',c.questionnaire_version_id,'createdAtUtc','2024-01-01T00:00:00Z','updatedAtUtc','2024-01-01T00:00:00Z',
        'answers','[]'::jsonb));
    IF result.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0288 personal draft rejected: %',result; END IF;
  END LOOP;
END
$personal$;

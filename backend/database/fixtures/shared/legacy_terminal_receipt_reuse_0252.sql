-- 0249 just removed the historical organization contact and retained the
-- legacy command receipt. Reuse the contact id through an ordinary new submit
-- in the same actor's personal workspace to distinguish old and current scope.
DO $reuse$
DECLARE
  c record; receipt jsonb; saved jsonb; result record;
  contact text:='0241-due';
  old_project uuid:=(SELECT project_id FROM history_0241 WHERE tag='due');
  void_body jsonb;
BEGIN
  SELECT * INTO STRICT c FROM context_0252;
  SELECT to_jsonb(p) INTO STRICT receipt FROM app_data.processed_commands p
  WHERE p.app_user_id=c.app_user_id AND p.command_id='0248-terminal';
  IF c.project_id=old_project OR receipt->>'aggregate_id' IS DISTINCT FROM contact
    OR receipt->>'terminal_workspace_id' IS NOT NULL
    OR EXISTS (SELECT FROM app_data.contacts WHERE contact_id=contact)
  THEN RAISE EXCEPTION '0252 legacy receipt or prior purge scope incomplete'; END IF;

  SELECT * INTO STRICT result FROM app_data.apply_contact_submit_v3(
    c.app_user_id,'0252-new-submit',1,'contact.submit.v1','0252-device',contact,0,jsonb_build_object(
      'contactId',contact,'workspaceId',c.workspace_id,'projectId',c.project_id,
      'questionnaireVersionId',c.questionnaire_version_id,'occurredAtUtc','2030-01-08T18:00:00Z',
      'occurredTimeZone','UTC','channel','voice_call','location',jsonb_build_object('kind','not_applicable'),
      'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,'targetLinks','[]'::jsonb));
  IF result.result_code IS DISTINCT FROM 'accepted' OR result.server_cursor IS NULL
  THEN RAISE EXCEPTION '0252 fresh contact reuse not established: %',result; END IF;

  void_body:=jsonb_build_object('contactId',contact,'workspaceId',c.workspace_id,'projectId',c.project_id,
    'reason','synthetic replay from the new project');
  saved:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT result FROM app_data.apply_contact_void_v3(
    c.app_user_id,'0248-terminal',1,'contact.void.v1','0252-device',contact,1,void_body);
  IF (result.result_code,result.failure_code) IS DISTINCT FROM ('conflict','contact_already_voided')
    OR result.server_cursor IS NOT NULL
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR NOT EXISTS (
      SELECT FROM app_data.processed_commands p JOIN app_data.contacts live
        ON live.contact_id=p.aggregate_id AND live.app_user_id=p.app_user_id
      WHERE p.command_id='0248-terminal' AND to_jsonb(p)=receipt
        AND live.project_id=c.project_id AND live.workspace_id=c.workspace_id
        AND live.lifecycle_status='active' AND live.current_revision=1)
  THEN RAISE EXCEPTION '0252 replay rewrote a legacy receipt or the new contact'; END IF;
END
$reuse$;

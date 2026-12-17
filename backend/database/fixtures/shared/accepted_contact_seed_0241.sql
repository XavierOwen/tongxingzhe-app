-- Write through the real personal command functions. Import those coherent
-- synthetic rows using the same pattern as the 0109 finalizer fixture.
CREATE TEMP TABLE authors_0241 AS
SELECT tag,ctx.* FROM (VALUES ('due'),('control')) labels(tag)
CROSS JOIN LATERAL app_data.bootstrap_personal_context('https://synthetic-0241.example',tag) ctx;
CREATE TEMP TABLE organizations_0241 AS
SELECT tag,org.organization_workspace_id AS workspace_id, (SELECT app_user_id FROM authors_0241 WHERE tag='control') AS owner_id
FROM authors_0241 a CROSS JOIN LATERAL app_private.create_organization_v1(
  (SELECT app_user_id FROM authors_0241 WHERE tag='control'),gen_random_uuid(),'0241 '||tag) org;
CREATE TEMP TABLE history_0241 AS
SELECT a.tag,a.app_user_id,a.workspace_id,a.project_id,a.questionnaire_version_id,
  '0241-'||a.tag AS contact_id,jsonb_build_object(
    'contactId','0241-'||a.tag,'workspaceId',a.workspace_id,'projectId',a.project_id,
    'questionnaireVersionId',a.questionnaire_version_id,'occurredAtUtc','2030-01-08T12:00:00-06:00',
    'occurredTimeZone','America/Chicago','channel','voice_call','location',jsonb_build_object('kind','not_applicable'),
    'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,'targetLinks','[]'::jsonb) AS payload
FROM authors_0241 a;
-- Both the linked and the unanswered attempt have their own accepted
-- command, aggregate id and cursor. Use the same command text per account.
CREATE TEMP TABLE attempts_0245 AS
SELECT h.tag,x.kind,'0245-'||h.tag||'-'||x.kind AS attempt_id,
  '0245-attempt-'||x.kind AS command_id,h.app_user_id,r.*
FROM history_0241 h CROSS JOIN (VALUES ('linked'),('unanswered')) x(kind)
CROSS JOIN LATERAL app_data.apply_contact_attempt_submit(
  h.app_user_id,'0245-attempt-'||x.kind,1,'contact.attempt.submit.v1','0245-device',
  '0245-'||h.tag||'-'||x.kind,0,
  jsonb_build_object('attemptId','0245-'||h.tag||'-'||x.kind,'workspaceId',h.workspace_id,
    'projectId',h.project_id,'occurredAtUtc','2030-01-08T11:00:00-06:00',
    'occurredTimeZone','America/Chicago','channel','voice_call')) r;

CREATE TEMP TABLE written_0241 AS
SELECT h.tag,'0241-submit' AS cmd,1 AS revision,r.* FROM history_0241 h
CROSS JOIN LATERAL app_data.apply_contact_submit_v3(
  h.app_user_id,'0241-submit',1,'contact.submit.v1','0241-device',h.contact_id,0,
  h.payload||jsonb_build_object('sourceAttemptId','0245-'||h.tag||'-linked')) r;
INSERT INTO written_0241
SELECT h.tag,'0241-revise',2,r.* FROM history_0241 h
CROSS JOIN LATERAL app_data.apply_contact_revise_v3(
  h.app_user_id,'0241-revise',1,'contact.revise.v1','0241-device',h.contact_id,1,
  h.payload||'{"reachCount":2,"reason":"Synthetic correction"}') r;
INSERT INTO written_0241
SELECT h.tag,'0241-void',3,r.* FROM history_0241 h
CROSS JOIN LATERAL app_data.apply_contact_void_v3(
  h.app_user_id,'0241-void',1,'contact.void.v1','0241-device',h.contact_id,2,
  jsonb_build_object('contactId',h.contact_id,'workspaceId',h.workspace_id,'projectId',h.project_id,'reason','Synthetic void')) r;

DO $writers$
DECLARE h record; replay record; saved jsonb;
BEGIN
  IF (SELECT count(*) FROM written_0241 WHERE result_code='accepted' AND failure_code IS NULL
      AND server_cursor IS NOT NULL)<>6 THEN RAISE EXCEPTION '0241 expected six accepted commands'; END IF;
  SELECT * INTO STRICT h FROM history_0241 WHERE tag='due';
  saved := pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_data.apply_contact_void_v3(
    h.app_user_id,'0241-void',1,'contact.void.v1','0241-device',h.contact_id,2,
    jsonb_build_object('contactId',h.contact_id,'workspaceId',h.workspace_id,'projectId',h.project_id,'reason','Synthetic void'));
  IF replay.result_code IS DISTINCT FROM 'duplicate'
    OR replay.server_cursor IS DISTINCT FROM (SELECT server_cursor FROM written_0241 WHERE tag='due' AND cmd='0241-void')
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0241 command replay changed history'; END IF;
END
$writers$;

-- A different command for the already-voided contact produces a conflict
-- receipt only. The aggregate came from the request, not from a stored event.
CREATE TEMP TABLE terminal_0248 AS
SELECT h.tag,h.app_user_id,h.contact_id,r.*
FROM history_0241 h CROSS JOIN LATERAL app_data.apply_contact_void_v3(
  h.app_user_id,'0248-terminal',1,'contact.void.v1','0241-device',h.contact_id,3,
  jsonb_build_object('contactId',h.contact_id,'workspaceId',h.workspace_id,'projectId',h.project_id,'reason','Synthetic terminal retry')) r;
CREATE TEMP TABLE terminal_receipts_0248 AS
SELECT p.* FROM app_data.processed_commands p JOIN terminal_0248 x USING(app_user_id)
WHERE p.command_id='0248-terminal';
DO $terminals$
BEGIN
  IF (SELECT count(*) FROM terminal_0248 WHERE (result_code,failure_code) =
        ('conflict','contact_already_voided') AND server_cursor IS NULL)<>2
    OR (SELECT count(*) FROM terminal_receipts_0248)<>2
    OR EXISTS (SELECT FROM app_data.contact_audit_events e JOIN terminal_0248 x USING(app_user_id)
      WHERE e.command_id='0248-terminal')
    OR EXISTS (SELECT FROM app_data.contact_revision_conflicts f JOIN terminal_0248 x USING(app_user_id)
      WHERE '0248-terminal' IN (f.command_id,f.resolution_command_id))
  THEN RAISE EXCEPTION '0248 expected terminal receipts without audit, conflict fact or cursor'; END IF;
END
$terminals$;

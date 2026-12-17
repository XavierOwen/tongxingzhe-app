\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';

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

-- Keep original workspace ids inside recorded payloads. The import changes
-- only the scope columns of these particular synthetic rows.
CREATE TEMP TABLE feed_before_import_0241 AS
SELECT cursor_token,change_payload FROM app_data.change_feed WHERE aggregate_id IN (SELECT contact_id FROM history_0241 UNION ALL SELECT attempt_id FROM attempts_0245);
SET CONSTRAINTS ALL IMMEDIATE;
SET LOCAL session_replication_role=replica;
DELETE FROM app_data.user_current_projects WHERE app_user_id IN (SELECT app_user_id FROM authors_0241);
UPDATE app_data.projects p SET workspace_id=o.workspace_id
FROM history_0241 h JOIN organizations_0241 o USING(tag) WHERE p.project_id=h.project_id;
UPDATE app_data.contacts c SET workspace_id=o.workspace_id
FROM history_0241 h JOIN organizations_0241 o USING(tag) WHERE c.contact_id=h.contact_id;
UPDATE app_data.change_feed g SET workspace_id=o.workspace_id
FROM history_0241 h JOIN organizations_0241 o USING(tag)
WHERE g.aggregate_id IN (h.contact_id,'0245-'||h.tag||'-linked','0245-'||h.tag||'-unanswered');
UPDATE app_data.contact_attempts a SET workspace_id=o.workspace_id
FROM attempts_0245 x JOIN organizations_0241 o USING(tag) WHERE a.attempt_id=x.attempt_id;
SET LOCAL session_replication_role=origin;

CREATE TEMP VIEW history_graph_0241 AS
SELECT h.tag,w.cmd,c.contact_id,c.lifecycle_status,c.current_revision,
  to_jsonb(p) AS receipt,to_jsonb(g) AS event,to_jsonb(e) AS audit,to_jsonb(v) AS revision
FROM written_0241 w JOIN history_0241 h USING(tag) JOIN organizations_0241 o USING(tag)
JOIN app_data.processed_commands p ON p.app_user_id=h.app_user_id AND p.command_id=w.cmd
  AND p.aggregate_id=h.contact_id AND p.server_cursor=w.server_cursor::uuid
JOIN app_data.change_feed g ON g.cursor_token=p.server_cursor AND g.app_user_id=h.app_user_id
  AND (g.workspace_id,g.project_id,g.aggregate_id,g.revision_number)=(o.workspace_id,h.project_id,h.contact_id,w.revision)
JOIN app_data.contact_audit_events e ON e.app_user_id=h.app_user_id AND e.command_id=p.command_id
  AND (e.contact_id,e.revision_number,e.event_type)=(h.contact_id,w.revision,g.change_type)
JOIN app_data.contacts c ON c.contact_id=h.contact_id AND c.workspace_id=o.workspace_id AND c.project_id=h.project_id
JOIN app_data.contact_revisions v ON v.contact_id=c.contact_id AND v.revision_number=w.revision
  AND v.revised_by_app_user_id=h.app_user_id;
CREATE TEMP TABLE kept_0241 AS SELECT * FROM history_graph_0241 WHERE tag='control';
DO $scope$
BEGIN
  IF (SELECT count(*) FROM attempts_0245 WHERE result_code='accepted' AND server_cursor IS NOT NULL)<>4
    OR (SELECT count(*) FROM attempts_0245 x JOIN app_data.contact_attempts a USING(attempt_id)
        WHERE x.kind='linked' AND a.linked_contact_id='0241-'||x.tag)<>2
    OR (SELECT count(*) FROM attempts_0245 x JOIN app_data.contact_attempts a USING(attempt_id)
        WHERE x.kind='unanswered' AND a.linked_contact_id IS NULL)<>2
    OR (SELECT count(*) FROM history_graph_0241 WHERE lifecycle_status='voided' AND current_revision=3)<>6
    OR (SELECT count(*) FROM kept_0241)<>3
    OR (SELECT count(*) FROM app_data.contact_revisions WHERE contact_id IN (SELECT contact_id FROM history_0241))<>6
    OR (SELECT count(*) FROM app_data.contact_audit_events WHERE contact_id IN (SELECT contact_id FROM history_0241))<>6
    OR (SELECT count(*) FROM app_data.change_feed WHERE aggregate_id IN (SELECT contact_id FROM history_0241))<>6
    OR (SELECT count(*) FROM app_data.processed_commands p JOIN history_0241 h
        ON p.app_user_id=h.app_user_id AND p.aggregate_id=h.contact_id WHERE p.result_code='accepted')<>6
    OR EXISTS (TABLE feed_before_import_0241 EXCEPT ALL
        SELECT cursor_token,change_payload FROM app_data.change_feed)
  THEN RAISE EXCEPTION '0241 missing authentic graph or payload changed in import'; END IF;
END
$scope$;

-- The account expiry fixture is reused with an organization distinct from
-- the kept control. No application writes enter either imported project.
CREATE TEMP VIEW report_fixture_0227 AS
SELECT workspace_id,owner_id AS second_author_id FROM organizations_0241 WHERE tag='due';
\ir shared/accepted_contact_author_key_0242.sql
SET CONSTRAINTS ALL DEFERRED;
\ir shared/seed_organization_expiry_0233.sql
DO $purge$
DECLARE c record; cleared record; replay record; saved jsonb;
  w uuid := (SELECT workspace_id FROM organizations_0241 WHERE tag='due');
  cycle uuid := (SELECT deletion_request_id FROM purge_cycle_0233);
BEGIN
  SELECT * INTO STRICT c FROM history_0241 WHERE tag='due';
  SELECT * INTO STRICT cleared FROM app_private.finalize_organization_purge_v1(w,cycle);
  SET CONSTRAINTS ALL IMMEDIATE;
  saved := pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(w,cycle);
  IF cleared IS DISTINCT FROM replay OR cleared.purge_completed_at_utc IS NULL
    OR EXISTS (SELECT FROM app_data.contacts WHERE contact_id=c.contact_id)
    OR EXISTS (SELECT FROM app_data.contact_attempts WHERE workspace_id=w OR linked_contact_id=c.contact_id)
    OR EXISTS (SELECT FROM app_data.processed_commands WHERE app_user_id=c.app_user_id
      AND command_id IN (SELECT command_id FROM attempts_0245 WHERE tag='due'))
    OR (SELECT count(*) FROM app_data.processed_commands p JOIN attempts_0245 x
      ON p.app_user_id=x.app_user_id AND p.command_id=x.command_id AND p.server_cursor=x.server_cursor::uuid
      WHERE x.tag='control')<>2
    OR EXISTS (SELECT FROM app_data.contact_revisions WHERE contact_id=c.contact_id)
    OR EXISTS (SELECT FROM app_data.contact_audit_events WHERE contact_id=c.contact_id)
    OR EXISTS (SELECT FROM app_data.change_feed WHERE workspace_id=w)
    OR EXISTS (SELECT FROM app_data.processed_commands WHERE app_user_id=c.app_user_id AND aggregate_id=c.contact_id
      AND command_id<>'0248-terminal')
    OR EXISTS (TABLE terminal_receipts_0248 EXCEPT ALL TABLE app_data.processed_commands)
    OR EXISTS (SELECT FROM app_data.warehouse_outbox WHERE contact_id=c.contact_id)
    OR EXISTS (TABLE kept_0241 EXCEPT ALL TABLE history_graph_0241)
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0241 unexpected finalizer scope or replay'; END IF;
END
$purge$;
ROLLBACK;

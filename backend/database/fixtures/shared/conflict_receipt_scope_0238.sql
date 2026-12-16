-- Run the same synthetic receipts once with original actors and once with
-- replacement keys. The second arm models the rejected, incomplete design.
\set ON_ERROR_STOP on
SAVEPOINT receipt_scope_0238;
SET CONSTRAINTS ALL DEFERRED;
CREATE TEMP TABLE receipts_0238 AS
SELECT a.app_user_id AS actor,f.second_author_id AS other_actor,f.workspace_id,f.project_id,
  '0227-report-1-0-1'::text AS contact,gen_random_uuid() AS cursor_token,gen_random_uuid() AS resolution_cursor
FROM actor_0221 a CROSS JOIN report_fixture_0227 f;

-- A cursor and an audit event each provide an independent path to a receipt.
INSERT INTO app_data.change_feed(cursor_token,app_user_id,workspace_id,project_id,
  aggregate_id,revision_number,change_type)
SELECT cursor_token,actor,workspace_id,project_id,contact,2,'contact.revised' FROM receipts_0238
UNION ALL SELECT resolution_cursor,actor,workspace_id,project_id,contact,3,'contact.revised' FROM receipts_0238;
INSERT INTO app_data.contact_audit_events(app_user_id,command_id,contact_id,event_type,revision_number)
SELECT actor,'0235-resolution',contact,'contact.revised',3 FROM receipts_0238
UNION ALL SELECT actor,'0238-audit',contact,'contact.revised',2 FROM receipts_0238;

-- Resolution is accepted and has an audit and cursor. Two synthetic
-- controls isolate the paths: one has only a matching feed entry, one
-- has only an audit (its cursor does not occur in the feed).
INSERT INTO app_data.processed_commands(app_user_id,command_id,protocol_version,command_type,
  device_id,aggregate_id,result_code,server_cursor,failure_code)
SELECT actor,cmd,1,CASE WHEN cmd='0235-resolution' THEN 'contact.resolve.v1'
  ELSE 'contact.revise.v1' END,'0238',contact,
  CASE WHEN cmd LIKE '0235-%' AND cmd<>'0235-resolution' THEN 'conflict' ELSE 'accepted' END,
  CASE cmd WHEN '0238-cursor' THEN cursor_token WHEN '0235-resolution' THEN resolution_cursor
    WHEN '0238-audit' THEN gen_random_uuid() END,
  CASE WHEN cmd IN ('0235-pending','0235-resolved') THEN 'contact_revision_conflict' END
FROM receipts_0238 CROSS JOIN (VALUES ('0235-pending'),('0235-resolved'),
  ('0235-resolution'),('0238-cursor'),('0238-audit')) commands(cmd);

-- Same command strings, different actor and aggregate. These are not part
-- of the deleted organization. Comparing the exact rows also protects replay.
INSERT INTO app_data.processed_commands(app_user_id,command_id,protocol_version,command_type,
  device_id,aggregate_id,result_code,failure_code)
SELECT r.other_actor,p.command_id,1,p.command_type,'0238-control',a.subject||'-owner-contact',
  'forbidden','project_forbidden'
FROM receipts_0238 r JOIN app_data.processed_commands p ON p.app_user_id=r.actor
CROSS JOIN actor_0221 a WHERE p.device_id='0238';
CREATE TEMP TABLE controls_0238 AS
SELECT * FROM app_data.processed_commands WHERE device_id='0238-control';

\ir seed_organization_expiry_0233.sql
DO $receipts$
DECLARE
  r record; expected text[]; actual text[]; saved jsonb;
  cycle uuid := (SELECT deletion_request_id FROM purge_cycle_0233);
BEGIN
  SELECT * INTO STRICT r FROM receipts_0238;
  IF (SELECT count(*) FROM controls_0238)<>5
    OR (SELECT count(*) FROM app_data.contact_revision_conflicts WHERE contact_id=r.contact)<>2
  THEN RAISE EXCEPTION '0238 insufficient controls'; END IF;
  IF (SELECT app_user_id IS NULL FROM app_data.contacts WHERE contact_id=r.contact) THEN
    -- Negative control only. The actual proposal rejects this case before
    -- unlinking, as the conflict no longer locates the two original conflict receipts.
    expected := ARRAY['0235-pending','0235-resolved'];
  ELSE
    expected := ARRAY[]::text[];
  END IF;
  PERFORM app_private.finalize_organization_purge_v1(r.workspace_id,cycle);
  SET CONSTRAINTS ALL IMMEDIATE;
  SELECT ARRAY(SELECT command_id FROM app_data.processed_commands
    WHERE app_user_id=r.actor AND device_id='0238' ORDER BY command_id COLLATE "C") INTO actual;
  IF actual IS DISTINCT FROM expected
    OR EXISTS (TABLE controls_0238 EXCEPT ALL SELECT * FROM app_data.processed_commands WHERE device_id='0238-control')
    OR EXISTS (SELECT FROM app_data.contact_revision_conflicts WHERE contact_id=r.contact)
    OR EXISTS (SELECT FROM app_data.change_feed WHERE cursor_token IN (r.cursor_token,r.resolution_cursor))
    OR EXISTS (SELECT FROM app_data.contact_audit_events WHERE contact_id=r.contact)
  THEN RAISE EXCEPTION '0238 expected %, got %',expected,actual; END IF;
  saved := pg_temp.fixture_database_state();
  PERFORM app_private.finalize_organization_purge_v1(r.workspace_id,cycle);
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0238 replay changed rows'; END IF;
END
$receipts$;
ROLLBACK TO receipt_scope_0238;

\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';

\ir shared/accepted_contact_seed_0241.sql
\ir shared/import_contact_history_0241.sql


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

-- A separate arm, rolled back before the original 0239 controls. A successful
-- resolution must have a complete chain, not just a matching command number.
\set ON_ERROR_STOP on
SAVEPOINT resolved_history_0240;
ALTER TABLE app_data.contact_revision_conflicts
  ADD UNIQUE (workspace_id,deleted_author_key,resolution_command_id,contact_id);
ALTER TABLE app_data.processed_commands
  DROP CONSTRAINT receipt_shape_0239,
  DROP CONSTRAINT receipt_source_0239,
  ADD COLUMN source_0240 text GENERATED ALWAYS AS
    (CASE WHEN command_type='contact.revise.v1' THEN command_id END) STORED,
  ADD COLUMN resolution_0240 text GENERATED ALWAYS AS
    (CASE WHEN command_type='contact.resolve.v1' THEN command_id END) STORED,
  ADD CHECK ((app_user_id IS NOT NULL AND deleted_author_key IS NULL AND organization_id IS NULL)
    OR (app_user_id IS NULL AND deleted_author_key IS NOT NULL AND organization_id IS NOT NULL
      AND ((command_type='contact.revise.v1' AND result_code='conflict'
         AND failure_code IS NOT DISTINCT FROM 'contact_revision_conflict')
        OR (command_type='contact.resolve.v1' AND result_code='accepted')))),
  ADD CONSTRAINT original_0240 FOREIGN KEY (organization_id,deleted_author_key,source_0240,aggregate_id)
    REFERENCES app_data.contact_revision_conflicts(workspace_id,deleted_author_key,command_id,contact_id) DEFERRABLE,
  ADD CONSTRAINT resolution_0240 FOREIGN KEY (organization_id,deleted_author_key,resolution_0240,aggregate_id)
    REFERENCES app_data.contact_revision_conflicts(workspace_id,deleted_author_key,resolution_command_id,contact_id) DEFERRABLE;
ALTER TABLE app_data.change_feed
  ADD COLUMN deleted_author_key uuid,
  ALTER COLUMN app_user_id DROP NOT NULL,
  ADD CHECK (num_nonnulls(app_user_id,deleted_author_key)=1),
  ADD CONSTRAINT feed_0240 FOREIGN KEY (aggregate_id,workspace_id,project_id,deleted_author_key)
    REFERENCES app_data.contacts(contact_id,workspace_id,project_id,deleted_author_key) DEFERRABLE;
ALTER TABLE app_data.contacts ADD UNIQUE (contact_id,deleted_author_key);
ALTER TABLE app_data.contact_audit_events
  ADD COLUMN deleted_author_key uuid,
  ALTER COLUMN app_user_id DROP NOT NULL,
  ADD CHECK (num_nonnulls(app_user_id,deleted_author_key)=1),
  ADD CONSTRAINT audit_0240 FOREIGN KEY (contact_id,deleted_author_key)
    REFERENCES app_data.contacts(contact_id,deleted_author_key) DEFERRABLE;

CREATE TEMP TABLE sample_0240 AS
SELECT f.*,gen_random_uuid() AS cursor_token
FROM app_data.contact_revision_conflicts f WHERE f.contact_id='0227-report-1-0-1' AND f.status='resolved';
INSERT INTO app_data.change_feed(cursor_token,app_user_id,workspace_id,project_id,aggregate_id,
  revision_number,change_type,change_payload)
SELECT cursor_token,app_user_id,workspace_id,project_id,contact_id,resolution_revision,'contact.revised',
  '{"synthetic":"preserve this event","revision":3}' FROM sample_0240;
INSERT INTO app_data.contact_audit_events(app_user_id,command_id,contact_id,event_type,revision_number)
SELECT app_user_id,resolution_command_id,contact_id,'contact.revised',resolution_revision FROM sample_0240;
INSERT INTO app_data.processed_commands(app_user_id,command_id,protocol_version,command_type,device_id,
  aggregate_id,result_code,server_cursor)
SELECT app_user_id,resolution_command_id,1,'contact.resolve.v1','0240',contact_id,'accepted',cursor_token FROM sample_0240;

CREATE FUNCTION pg_temp.resolve_chain_0240(actor uuid,cycle uuid) RETURNS integer
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
DECLARE
  selected uuid[];
  n integer;
BEGIN
  PERFORM app_private.lock_due_account_cycle_v1(actor,cycle);
  -- Count only complete matches. A missing or ambiguous link aborts the
  -- entire experiment before the original receipts are touched.
  SELECT ARRAY(SELECT f.conflict_id FROM app_data.contact_revision_conflicts f
    JOIN app_data.workspaces w USING(workspace_id)
    WHERE f.app_user_id=actor AND w.workspace_kind='organization' AND f.status='resolved') INTO selected;
  IF EXISTS (
    SELECT f.conflict_id FROM app_data.contact_revision_conflicts f
    LEFT JOIN app_data.processed_commands p ON p.app_user_id=actor AND p.command_id=f.resolution_command_id
      AND p.command_type='contact.resolve.v1' AND p.result_code='accepted' AND p.aggregate_id=f.contact_id
    LEFT JOIN app_data.change_feed g ON g.cursor_token=p.server_cursor AND g.app_user_id=actor
      AND (g.workspace_id,g.project_id,g.aggregate_id,g.revision_number,g.change_type)=
          (f.workspace_id,f.project_id,f.contact_id,f.resolution_revision,'contact.revised')
    LEFT JOIN app_data.contact_audit_events e ON e.app_user_id=actor AND e.command_id=f.resolution_command_id
      AND e.contact_id=f.contact_id AND e.revision_number=f.resolution_revision AND e.event_type='contact.revised'
    WHERE f.conflict_id=ANY(selected)
    GROUP BY f.conflict_id HAVING count(g.cursor_token)<>1 OR count(e.audit_event_id)<>1
  ) OR EXISTS (
    SELECT 1 FROM app_data.contact_revision_conflicts f JOIN app_data.processed_commands p
      ON p.app_user_id=actor AND p.command_id=f.resolution_command_id
    JOIN app_data.processed_commands other ON other.server_cursor=p.server_cursor
      AND other.receipt_key_0239<>p.receipt_key_0239
    WHERE f.conflict_id=ANY(selected)
  ) THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='inconsistent resolution chain'; END IF;
  PERFORM pg_temp.joint_receipts_0239(actor,cycle,selected);
  WITH receipts AS (
    UPDATE app_data.processed_commands p SET app_user_id=NULL,
      organization_id=f.workspace_id,deleted_author_key=f.deleted_author_key
    FROM app_data.contact_revision_conflicts f
    WHERE f.conflict_id=ANY(selected) AND p.app_user_id=actor AND p.command_id=f.resolution_command_id
    RETURNING p.command_id,p.server_cursor,p.deleted_author_key
  ), events AS (
    UPDATE app_data.change_feed g SET app_user_id=NULL,deleted_author_key=r.deleted_author_key
    FROM receipts r WHERE g.cursor_token=r.server_cursor AND g.app_user_id=actor RETURNING g.cursor_token
  ), audits AS (
    UPDATE app_data.contact_audit_events e SET app_user_id=NULL,deleted_author_key=r.deleted_author_key
    FROM receipts r WHERE e.app_user_id=actor AND e.command_id=r.command_id AND e.event_type='contact.revised'
    RETURNING e.audit_event_id
  ) SELECT count(*) INTO n FROM receipts
    WHERE (SELECT count(*) FROM events)=cardinality(selected)
      AND (SELECT count(*) FROM audits)=cardinality(selected);
  IF n<>cardinality(selected) THEN RAISE EXCEPTION '0240 incomplete update'; END IF;
  RETURN n;
END
$$;
-- Another account may reuse the command id, but never the same feed cursor.
INSERT INTO app_data.processed_commands(app_user_id,command_id,protocol_version,command_type,device_id,
  aggregate_id,result_code,failure_code)
SELECT r.second_author_id,s.resolution_command_id,1,'contact.resolve.v1','0240-control',
  a.subject||'-owner-contact','forbidden','project_forbidden'
FROM actor_0221 a CROSS JOIN report_fixture_0227 r CROSS JOIN sample_0240 s;
CREATE TEMP TABLE other_receipt_0240 AS SELECT * FROM app_data.processed_commands WHERE device_id='0240-control';
CREATE TEMP VIEW evidence_0240 AS
SELECT to_jsonb(p)-'app_user_id'-'deleted_author_key'-'organization_id' AS receipt,
  to_jsonb(g)-'app_user_id'-'deleted_author_key' AS event,
  to_jsonb(e)-'app_user_id'-'deleted_author_key' AS audit
FROM sample_0240 s JOIN app_data.processed_commands p ON p.server_cursor=s.cursor_token
JOIN app_data.change_feed g ON g.cursor_token=s.cursor_token
JOIN app_data.contact_audit_events e ON e.command_id=s.resolution_command_id AND e.contact_id=s.contact_id;
CREATE TEMP TABLE before_0240 AS TABLE evidence_0240;
DO $cases$
DECLARE a record; saved jsonb:=pg_temp.fixture_database_state(); replay jsonb; test_case text;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  FOREACH test_case IN ARRAY ARRAY['missing audit','wrong revision','shared cursor','wrong actor','other project'] LOOP
    BEGIN
      IF test_case='missing audit' THEN
        DELETE FROM app_data.contact_audit_events WHERE contact_id='0227-report-1-0-1' AND command_id='0235-resolution';
      ELSIF test_case='wrong revision' THEN
        UPDATE app_data.change_feed SET revision_number=2 WHERE cursor_token=(SELECT cursor_token FROM sample_0240);
      ELSIF test_case='shared cursor' THEN
        UPDATE app_data.processed_commands SET server_cursor=(SELECT cursor_token FROM sample_0240),
          result_code='accepted',failure_code=NULL WHERE device_id='0240-control';
      ELSIF test_case='other project' THEN
        UPDATE app_data.change_feed SET project_id=(SELECT project_id FROM owner_0222)
        WHERE cursor_token=(SELECT cursor_token FROM sample_0240);
      ELSE
        UPDATE app_data.change_feed SET app_user_id=(SELECT second_author_id FROM report_fixture_0227)
        WHERE cursor_token=(SELECT cursor_token FROM sample_0240);
      END IF;
      PERFORM pg_temp.resolve_chain_0240(a.app_user_id,a.cycle);
      RAISE EXCEPTION '0240 accepted %',test_case;
    EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'inconsistent resolution chain' THEN RAISE; END IF; END;
  END LOOP;
  BEGIN
    IF pg_temp.resolve_chain_0240(a.app_user_id,a.cycle)<>1 THEN RAISE EXCEPTION '0240 missing chain'; END IF;
    RAISE EXCEPTION USING ERRCODE='P0240',MESSAGE='late resolution failure';
  EXCEPTION WHEN SQLSTATE 'P0240' THEN NULL; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0240 partial change'; END IF;
  IF pg_temp.resolve_chain_0240(a.app_user_id,a.cycle)<>1 THEN RAISE EXCEPTION '0240 wrong resolution count'; END IF;
  IF (SELECT count(*) FROM before_0240)<>1 OR EXISTS (TABLE before_0240 EXCEPT ALL TABLE evidence_0240)
    OR NOT EXISTS (
      SELECT FROM sample_0240 s JOIN app_data.contact_revision_conflicts f USING(conflict_id)
      JOIN app_data.processed_commands p ON p.server_cursor=s.cursor_token AND p.deleted_author_key=f.deleted_author_key
      JOIN app_data.change_feed g ON g.cursor_token=s.cursor_token AND g.deleted_author_key=f.deleted_author_key
      JOIN app_data.contact_audit_events e ON e.command_id=s.resolution_command_id AND e.deleted_author_key=f.deleted_author_key
      WHERE p.app_user_id IS NULL AND g.app_user_id IS NULL AND e.app_user_id IS NULL AND f.app_user_id IS NULL)
  THEN RAISE EXCEPTION '0240 resolution evidence changed'; END IF;
  replay := pg_temp.fixture_database_state();
  IF pg_temp.resolve_chain_0240(a.app_user_id,a.cycle)<>0 OR replay IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0240 unstable resolution replay'; END IF;
END
$cases$;

SET CONSTRAINTS ALL DEFERRED;
\ir seed_organization_expiry_0233.sql
SET CONSTRAINTS ALL IMMEDIATE;
SET CONSTRAINTS app_data.original_0240,app_data.resolution_0240,app_data.feed_0240,app_data.audit_0240 DEFERRED;
DO $purge$
DECLARE w uuid := (SELECT workspace_id FROM report_fixture_0227);
  cycle uuid := (SELECT deletion_request_id FROM purge_cycle_0233); original record; replay record;
BEGIN
  SELECT * INTO STRICT original FROM app_private.finalize_organization_purge_v1(w,cycle);
  SET CONSTRAINTS ALL IMMEDIATE;
  SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(w,cycle);
  IF original IS DISTINCT FROM replay OR original.purge_completed_at_utc IS NULL
    OR EXISTS (SELECT FROM app_data.processed_commands WHERE organization_id=w OR device_id='0240')
    OR EXISTS (SELECT FROM app_data.change_feed WHERE cursor_token=(SELECT cursor_token FROM sample_0240))
    OR EXISTS (SELECT FROM app_data.contact_audit_events WHERE contact_id='0227-report-1-0-1')
    OR EXISTS (TABLE other_receipt_0240 EXCEPT ALL TABLE app_data.processed_commands)
  THEN RAISE EXCEPTION '0240 incomplete purge or changed unrelated receipt'; END IF;
END
$purge$;
ROLLBACK TO resolved_history_0240;

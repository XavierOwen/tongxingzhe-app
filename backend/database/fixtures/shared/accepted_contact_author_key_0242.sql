\set ON_ERROR_STOP on
SAVEPOINT accepted_history_0242;
SELECT app_private.request_account_deletion_v1(app_user_id,gen_random_uuid())
FROM authors_0241 WHERE tag='due';
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE app_user_id=(SELECT app_user_id FROM authors_0241 WHERE tag='due');
UPDATE app_private.account_deletion_request_claims p SET effective_at_utc=c.effective_at_utc,purge_after_utc=c.purge_after_utc
FROM app_private.account_deletion_current c
WHERE p.request_id=c.deletion_request_id AND c.app_user_id=(SELECT app_user_id FROM authors_0241 WHERE tag='due');
SET LOCAL session_replication_role=origin;

\ir author_transition_0232.sql
ALTER TABLE app_data.contacts ADD UNIQUE (contact_id,workspace_id,project_id,deleted_author_key);
ALTER TABLE app_data.change_feed
  ADD COLUMN deleted_author_key uuid,
  ALTER COLUMN app_user_id DROP NOT NULL,
  ADD CHECK (num_nonnulls(app_user_id,deleted_author_key)=1),
  ADD UNIQUE (cursor_token,workspace_id,aggregate_id,deleted_author_key),
  ADD CONSTRAINT feed_0242 FOREIGN KEY (aggregate_id,workspace_id,project_id,deleted_author_key)
    REFERENCES app_data.contacts(contact_id,workspace_id,project_id,deleted_author_key) DEFERRABLE;
ALTER TABLE app_data.processed_commands
  DROP CONSTRAINT processed_commands_pkey,
  ADD COLUMN receipt_id_0242 uuid DEFAULT gen_random_uuid() PRIMARY KEY,
  ALTER COLUMN app_user_id DROP NOT NULL,
  ADD COLUMN organization_id uuid,
  ADD COLUMN deleted_author_key uuid,
  ADD CHECK (num_nonnulls(app_user_id,deleted_author_key)=1 AND (organization_id IS NULL)=(app_user_id IS NOT NULL)
    AND (app_user_id IS NOT NULL OR result_code='accepted')),
  ADD UNIQUE (app_user_id,command_id),
  ADD UNIQUE (organization_id,deleted_author_key,command_id),
  ADD CONSTRAINT receipt_feed_0242 FOREIGN KEY (server_cursor,organization_id,aggregate_id,deleted_author_key)
    REFERENCES app_data.change_feed(cursor_token,workspace_id,aggregate_id,deleted_author_key) DEFERRABLE;
ALTER TABLE app_data.contact_audit_events
  ADD COLUMN deleted_author_key uuid,
  ALTER COLUMN app_user_id DROP NOT NULL,
  ADD CHECK (num_nonnulls(app_user_id,deleted_author_key)=1);
ALTER TABLE app_data.contact_revisions
  ADD COLUMN deleted_editor_key uuid,
  ALTER COLUMN revised_by_app_user_id DROP NOT NULL,
  ADD CHECK (num_nonnulls(revised_by_app_user_id,deleted_editor_key)=1);

CREATE TEMP VIEW chain_0242 AS
SELECT p.command_id,to_jsonb(p)-ARRAY['app_user_id','organization_id','deleted_author_key'] AS receipt,
  to_jsonb(g)-ARRAY['app_user_id','deleted_author_key'] AS event,
  to_jsonb(e)-ARRAY['app_user_id','deleted_author_key'] AS audit,
  to_jsonb(v)-ARRAY['revised_by_app_user_id','deleted_editor_key'] AS revision
FROM written_0241 w JOIN app_data.change_feed g ON g.cursor_token=w.server_cursor::uuid
JOIN app_data.processed_commands p ON p.server_cursor=g.cursor_token AND p.command_id=w.cmd
JOIN app_data.contact_audit_events e ON (e.contact_id,e.command_id,e.revision_number)=(g.aggregate_id,p.command_id,g.revision_number)
JOIN app_data.contact_revisions v ON (v.contact_id,v.revision_number)=(g.aggregate_id,g.revision_number)
WHERE w.tag='due';
CREATE TEMP TABLE old_chain_0242 AS TABLE chain_0242;
CREATE TEMP TABLE kept_chain_0242 AS SELECT * FROM history_graph_0241 WHERE tag='control';

CREATE FUNCTION pg_temp.transition_0242(actor uuid,cycle uuid) RETURNS integer
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
DECLARE
  contacts text[];
  selected uuid[];
  n integer;
BEGIN
  PERFORM app_private.lock_due_account_cycle_v1(actor,cycle);
  SELECT ARRAY(SELECT c.contact_id FROM app_data.contacts c JOIN app_data.workspaces w USING(workspace_id)
    WHERE c.app_user_id=actor AND w.workspace_kind='organization') INTO contacts;
  IF EXISTS (SELECT FROM app_data.processed_commands WHERE app_user_id=actor
      AND aggregate_id=ANY(contacts) AND result_code<>'accepted')
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='unbound receipt history requires separate handling'; END IF;
  -- Follow every accepted receipt by its stored cursor, verify the command
  -- kind and match the exact audit and revision before changing any actors.
  SELECT ARRAY(
    SELECT p.receipt_id_0242 FROM app_data.processed_commands p
    JOIN app_data.change_feed g ON g.cursor_token=p.server_cursor
    JOIN app_data.contacts c ON (c.contact_id,c.workspace_id,c.project_id)=(g.aggregate_id,g.workspace_id,g.project_id)
    JOIN app_data.contact_audit_events e ON (e.app_user_id,e.command_id,e.contact_id,e.revision_number,e.event_type)
      =(actor,p.command_id,c.contact_id,g.revision_number,g.change_type)
    JOIN app_data.contact_revisions v ON (v.contact_id,v.revision_number,v.revised_by_app_user_id)
      =(c.contact_id,g.revision_number,actor)
    WHERE p.app_user_id=actor AND p.result_code='accepted' AND c.contact_id=ANY(contacts) AND g.app_user_id=actor
      AND p.aggregate_id=c.contact_id
      AND (p.command_type,g.change_type,v.revision_kind) IN (
        ('contact.submit.v1','contact.submitted','submitted'),
        ('contact.revise.v1','contact.revised','corrected'),
        ('contact.void.v1','contact.voided','voided'))
      AND NOT EXISTS (SELECT FROM app_data.processed_commands x WHERE x.server_cursor=p.server_cursor
        AND x.receipt_id_0242<>p.receipt_id_0242)
  ) INTO selected;
  IF cardinality(selected)<>(SELECT count(*) FROM app_data.change_feed WHERE aggregate_id=ANY(contacts))
    OR cardinality(selected)<>(SELECT count(*) FROM app_data.contact_revisions WHERE contact_id=ANY(contacts))
    OR cardinality(selected)<>(SELECT count(*) FROM app_data.contact_audit_events WHERE contact_id=ANY(contacts))
    OR cardinality(selected)<>(SELECT count(*) FROM app_data.processed_commands
      WHERE result_code='accepted' AND app_user_id=actor AND aggregate_id=ANY(contacts))
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='incomplete accepted command history'; END IF;
  PERFORM pg_temp.unlink_author_0232(actor);
  -- Update the feed first because receipts validate their new composite key.
  UPDATE app_data.change_feed g SET app_user_id=NULL,deleted_author_key=c.deleted_author_key
  FROM app_data.processed_commands p JOIN app_data.contacts c ON c.contact_id=p.aggregate_id
  WHERE p.receipt_id_0242=ANY(selected) AND g.cursor_token=p.server_cursor;
  UPDATE app_data.contact_audit_events e SET app_user_id=NULL,deleted_author_key=c.deleted_author_key
  FROM app_data.processed_commands p JOIN app_data.contacts c ON c.contact_id=p.aggregate_id
  WHERE p.receipt_id_0242=ANY(selected) AND e.app_user_id=actor AND e.command_id=p.command_id AND e.contact_id=c.contact_id;
  UPDATE app_data.contact_revisions v SET revised_by_app_user_id=NULL,deleted_editor_key=c.deleted_author_key
  FROM app_data.contacts c
  WHERE c.contact_id=ANY(contacts) AND v.contact_id=c.contact_id AND v.revised_by_app_user_id=actor;
  UPDATE app_data.processed_commands p SET app_user_id=NULL,organization_id=c.workspace_id,deleted_author_key=c.deleted_author_key
  FROM app_data.contacts c WHERE p.receipt_id_0242=ANY(selected) AND c.contact_id=p.aggregate_id;
  GET DIAGNOSTICS n=ROW_COUNT;
  RETURN n;
END
$$;

DO $unbound$
DECLARE a uuid := (SELECT app_user_id FROM authors_0241 WHERE tag='due');
  cycle uuid := (SELECT deletion_request_id FROM app_private.account_deletion_current WHERE app_user_id=a);
  saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  BEGIN
    PERFORM pg_temp.transition_0242(a,cycle);
    RAISE EXCEPTION '0248 unbound terminal receipt was guessed from its aggregate';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'unbound receipt history requires separate handling' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0248 failed call changed history'; END IF;
END
$unbound$;
-- Exercise the previously supported case in this savepoint. Rolling back at
-- the end of this arm restores the authentic unlinked receipt for the control.
DELETE FROM app_data.processed_commands WHERE command_id='0248-terminal'
AND app_user_id=(SELECT app_user_id FROM authors_0241 WHERE tag='due');

CREATE TEMP TABLE outbox_0248 AS
SELECT * FROM app_data.warehouse_outbox WHERE contact_id='0241-due';
DO $proof$
DECLARE a uuid := (SELECT app_user_id FROM authors_0241 WHERE tag='due');
  cycle uuid := (SELECT deletion_request_id FROM app_private.account_deletion_current WHERE app_user_id=a);
  saved jsonb:=pg_temp.fixture_database_state(); after_call jsonb;
BEGIN
  BEGIN
    UPDATE app_data.change_feed SET revision_number=1 WHERE aggregate_id='0241-due' AND change_type='contact.revised';
    PERFORM pg_temp.transition_0242(a,cycle);
    RAISE EXCEPTION '0242 wrong revision accepted';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'incomplete accepted command history' THEN RAISE; END IF; END;
  BEGIN
    IF pg_temp.transition_0242(a,cycle)<>3 THEN RAISE EXCEPTION '0242 missing command chain'; END IF;
    RAISE EXCEPTION USING ERRCODE='P0242',MESSAGE='late history fault';
  EXCEPTION WHEN SQLSTATE 'P0242' THEN NULL; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0242 partial history change'; END IF;
  IF pg_temp.transition_0242(a,cycle)<>3 THEN RAISE EXCEPTION '0242 wrong number of receipts'; END IF;
  IF EXISTS (TABLE old_chain_0242 EXCEPT ALL TABLE chain_0242)
    OR (SELECT count(*) FROM chain_0242)<>3
    OR (SELECT count(*) FROM outbox_0248)<>3
    OR (SELECT count(*) FROM app_data.warehouse_outbox WHERE contact_id='0241-due')<>3
    OR EXISTS (TABLE outbox_0248 EXCEPT ALL TABLE app_data.warehouse_outbox)
    OR NOT EXISTS (
      SELECT FROM app_data.contacts c
      WHERE c.contact_id='0241-due' AND c.app_user_id IS NULL AND c.deleted_author_key IS NOT NULL
      AND (SELECT count(*) FROM app_data.change_feed g WHERE g.aggregate_id=c.contact_id
        AND g.app_user_id IS NULL AND g.deleted_author_key=c.deleted_author_key)=3
      AND (SELECT count(*) FROM app_data.processed_commands p WHERE p.aggregate_id=c.contact_id
        AND p.app_user_id IS NULL AND p.deleted_author_key=c.deleted_author_key)=3
      AND (SELECT count(*) FROM app_data.contact_audit_events e WHERE e.contact_id=c.contact_id
        AND e.app_user_id IS NULL AND e.deleted_author_key=c.deleted_author_key)=3)
    OR EXISTS (TABLE kept_chain_0242 EXCEPT ALL TABLE history_graph_0241)
    OR EXISTS (SELECT FROM app_data.contact_revisions v JOIN app_data.contacts c USING(contact_id)
      WHERE c.contact_id='0241-due' AND (v.revised_by_app_user_id IS NOT NULL
        OR v.deleted_editor_key IS DISTINCT FROM c.deleted_author_key))
  THEN RAISE EXCEPTION '0242 history fields changed'; END IF;
  after_call:=pg_temp.fixture_database_state();
  IF pg_temp.transition_0242(a,cycle)<>0 THEN RAISE EXCEPTION '0242 replay updated receipts'; END IF;
  IF after_call IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0242 unexpected replay changes'; END IF;
END
$proof$;

\ir attempt_author_key_0245.sql
-- Record the control in the new feed row shape after the 0245 column additions.
CREATE TEMP TABLE kept_full_0245 AS SELECT * FROM history_graph_0241 WHERE tag='control';
SET CONSTRAINTS ALL DEFERRED;
\ir seed_organization_expiry_0233.sql
SET CONSTRAINTS ALL IMMEDIATE;
SET CONSTRAINTS app_data.feed_contact_0245,app_data.feed_attempt_0245,app_data.receipt_feed_0242 DEFERRED;
DO $purge$
DECLARE w uuid := (SELECT workspace_id FROM organizations_0241 WHERE tag='due');
  cycle uuid := (SELECT deletion_request_id FROM purge_cycle_0233); first_call record; replay record;
BEGIN
  SELECT * INTO STRICT first_call FROM app_private.finalize_organization_purge_v1(w,cycle);
  SET CONSTRAINTS ALL IMMEDIATE;
  SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(w,cycle);
  IF first_call IS DISTINCT FROM replay OR first_call.purge_completed_at_utc IS NULL
    OR EXISTS (SELECT FROM app_data.processed_commands WHERE organization_id=w)
    OR EXISTS (SELECT FROM app_data.change_feed WHERE workspace_id=w)
    OR EXISTS (SELECT FROM app_data.contact_attempts WHERE workspace_id=w)
    OR EXISTS (TABLE kept_attempts_0245 EXCEPT ALL SELECT * FROM attempt_rows_0245 WHERE tag='control')
    OR EXISTS (SELECT FROM app_data.contact_audit_events WHERE contact_id='0241-due')
    OR EXISTS (SELECT FROM app_data.contact_revisions WHERE contact_id='0241-due')
    OR EXISTS (SELECT FROM app_data.warehouse_outbox WHERE contact_id='0241-due')
    OR EXISTS (TABLE kept_full_0245 EXCEPT ALL TABLE history_graph_0241)
  THEN RAISE EXCEPTION '0242 purge outside history scope'; END IF;
END
$purge$;
ROLLBACK TO accepted_history_0242;

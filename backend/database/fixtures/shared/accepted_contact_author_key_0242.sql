\set ON_ERROR_STOP on
SAVEPOINT accepted_history_0242;
\ir accepted_contact_author_setup_0242.sql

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

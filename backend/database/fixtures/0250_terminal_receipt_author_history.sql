\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/accepted_contact_seed_0241.sql
\ir shared/terminal_receipt_seed_0249.sql
\ir shared/contact_history_graph_0241.sql
\ir shared/accepted_contact_author_setup_0242.sql

-- Keep the original actor foreign key for live receipts. Resolved organization
-- authors use a second foreign key with the same authoritative scope.
ALTER TABLE app_data.processed_commands
  DROP CONSTRAINT receipt_actor_0242,
  ADD CHECK (
    num_nonnulls(app_user_id,deleted_author_key)=1 AND (organization_id IS NULL)=(app_user_id IS NOT NULL)
    AND (app_user_id IS NOT NULL OR result_code='accepted'
      OR (terminal_contact_id IS NOT NULL AND organization_id=terminal_workspace_id))),
  ADD CONSTRAINT deleted_terminal_scope_0250
    FOREIGN KEY (terminal_contact_id,terminal_workspace_id,terminal_project_id,deleted_author_key)
    REFERENCES app_data.contacts(contact_id,workspace_id,project_id,deleted_author_key);

CREATE FUNCTION pg_temp.transition_terminal_0250(actor uuid,cycle uuid)
RETURNS TABLE(accepted_changed integer,terminal_changed integer)
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
DECLARE
  verified uuid[];
BEGIN
  PERFORM app_private.lock_due_account_cycle_v1(actor,cycle);
  SELECT ARRAY(
    SELECT p.receipt_id_0242 FROM app_data.processed_commands p
    JOIN app_data.contacts c ON (c.contact_id,c.workspace_id,c.project_id,c.app_user_id)=
      (p.terminal_contact_id,p.terminal_workspace_id,p.terminal_project_id,p.app_user_id)
    JOIN app_data.workspaces w ON w.workspace_id=c.workspace_id
    JOIN app_data.projects project ON project.project_id=c.project_id AND project.workspace_id=w.workspace_id
    WHERE p.app_user_id=actor AND w.workspace_kind='organization'
      AND p.result_code='conflict' AND p.failure_code='contact_already_voided'
      AND p.command_type='contact.void.v1' AND p.server_cursor IS NULL
  ) INTO verified;

  -- The contact transitions first. Check both foreign keys after its terminal
  -- receipts have moved to the matching organization author key.
  SET CONSTRAINTS app_data.terminal_scope_0249 DEFERRED;
  accepted_changed:=pg_temp.transition_0242(actor,cycle,verified);
  UPDATE app_data.processed_commands p SET app_user_id=NULL,organization_id=c.workspace_id,deleted_author_key=c.deleted_author_key
  FROM app_data.contacts c
  WHERE p.receipt_id_0242=ANY(verified) AND c.contact_id=p.terminal_contact_id;
  GET DIAGNOSTICS terminal_changed=ROW_COUNT;
  IF terminal_changed<>cardinality(verified) THEN RAISE EXCEPTION '0250 incomplete terminal transition'; END IF;
  SET CONSTRAINTS app_data.terminal_scope_0249 IMMEDIATE;
  RETURN NEXT;
END
$$;

CREATE TEMP TABLE terminal_body_0250 AS
SELECT receipt_id_0242,to_jsonb(p)-ARRAY['app_user_id','organization_id','deleted_author_key'] AS body
FROM app_data.processed_commands p WHERE command_id='0249-terminal'
  AND app_user_id=(SELECT app_user_id FROM authors_0241 WHERE tag='due');
CREATE TEMP TABLE kept_receipts_0250 AS
SELECT p.* FROM app_data.processed_commands p WHERE
  app_user_id=(SELECT app_user_id FROM authors_0241 WHERE tag='control');
DO $proof$
DECLARE
  actor uuid:=(SELECT app_user_id FROM authors_0241 WHERE tag='due');
  cycle uuid:=(SELECT deletion_request_id FROM app_private.account_deletion_current WHERE app_user_id=actor);
  saved jsonb:=pg_temp.fixture_database_state(); next_state jsonb; outcome record; failed_constraint text;
BEGIN
  BEGIN
    PERFORM pg_temp.transition_terminal_0250(actor,cycle);
    RAISE EXCEPTION '0250 unbound legacy receipt admitted';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'unbound receipt history requires separate handling' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0250 rejected call changed data'; END IF;

  -- Exclude the unsupported legacy row only for the positive synthetic arm.
  DELETE FROM app_data.processed_commands WHERE app_user_id=actor AND command_id='0248-terminal';
  saved:=pg_temp.fixture_database_state();
  BEGIN
    SELECT * INTO STRICT outcome FROM pg_temp.transition_terminal_0250(actor,cycle);
    IF (outcome.accepted_changed,outcome.terminal_changed) IS DISTINCT FROM (3,1)
    THEN RAISE EXCEPTION '0250 positive setup incomplete'; END IF;
    RAISE EXCEPTION USING ERRCODE='P0250',MESSAGE='synthetic late failure';
  EXCEPTION WHEN SQLSTATE 'P0250' THEN NULL; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0250 partial history after late failure'; END IF;

  SELECT * INTO STRICT outcome FROM pg_temp.transition_terminal_0250(actor,cycle);
  IF (outcome.accepted_changed,outcome.terminal_changed) IS DISTINCT FROM (3,1)
    OR (SELECT count(*) FROM terminal_body_0250)<>1
    OR NOT EXISTS (
      SELECT FROM terminal_body_0250 original JOIN app_data.processed_commands p USING(receipt_id_0242)
      JOIN app_data.contacts c ON (c.contact_id,c.workspace_id,c.project_id,c.deleted_author_key)=
        (p.terminal_contact_id,p.terminal_workspace_id,p.terminal_project_id,p.deleted_author_key)
      WHERE p.app_user_id IS NULL AND p.organization_id=c.workspace_id AND c.deleted_author_key IS NOT NULL
        AND original.body=to_jsonb(p)-ARRAY['app_user_id','organization_id','deleted_author_key'])
    OR EXISTS (TABLE kept_receipts_0250 EXCEPT ALL TABLE app_data.processed_commands)
    OR EXISTS (TABLE old_chain_0242 EXCEPT ALL TABLE chain_0242)
  THEN RAISE EXCEPTION '0250 terminal history or accepted chain changed'; END IF;
  next_state:=pg_temp.fixture_database_state();
  BEGIN
    UPDATE app_data.processed_commands SET deleted_author_key=gen_random_uuid()
    WHERE receipt_id_0242=(SELECT receipt_id_0242 FROM terminal_body_0250);
    RAISE EXCEPTION '0250 different replacement key accepted';
  EXCEPTION WHEN foreign_key_violation THEN
    GET STACKED DIAGNOSTICS failed_constraint=CONSTRAINT_NAME;
    IF failed_constraint<>'deleted_terminal_scope_0250' THEN RAISE; END IF;
  END;
  SELECT * INTO STRICT outcome FROM pg_temp.transition_terminal_0250(actor,cycle);
  IF (outcome.accepted_changed,outcome.terminal_changed) IS DISTINCT FROM (0,0)
    OR next_state IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0250 replay changed data'; END IF;
END
$proof$;

\ir shared/attempt_author_key_0245.sql
CREATE TEMP VIEW report_fixture_0227 AS
SELECT workspace_id,owner_id AS second_author_id FROM organizations_0241 WHERE tag='due';
SET CONSTRAINTS ALL DEFERRED;
\ir shared/seed_organization_expiry_0233.sql
SET CONSTRAINTS ALL IMMEDIATE;
\ir shared/terminal_receipt_purge_scope_0249.sql
SET CONSTRAINTS app_data.feed_contact_0245,app_data.feed_attempt_0245,app_data.receipt_feed_0242 DEFERRED;
DO $purge$
DECLARE
  w uuid:=(SELECT workspace_id FROM report_fixture_0227);
  cycle uuid:=(SELECT deletion_request_id FROM purge_cycle_0233);
  first_call record; replay record; saved jsonb;
BEGIN
  SELECT * INTO STRICT first_call FROM app_private.finalize_organization_purge_v1(w,cycle);
  SET CONSTRAINTS ALL IMMEDIATE;
  saved:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(w,cycle);
  IF first_call IS DISTINCT FROM replay OR replay.purge_completed_at_utc IS NULL
    OR EXISTS (SELECT FROM app_data.contacts WHERE workspace_id=w)
    OR EXISTS (SELECT FROM app_data.processed_commands WHERE organization_id=w OR terminal_workspace_id=w)
    OR EXISTS (TABLE kept_receipts_0250 EXCEPT ALL TABLE app_data.processed_commands)
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0250 terminal cleanup or replay changed outside its scope'; END IF;
END
$purge$;
ROLLBACK;

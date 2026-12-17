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
  ADD CONSTRAINT receipt_actor_0242 CHECK (
    num_nonnulls(app_user_id,deleted_author_key)=1 AND (organization_id IS NULL)=(app_user_id IS NOT NULL)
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

CREATE FUNCTION pg_temp.transition_0242(actor uuid,cycle uuid,verified_terminal_ids uuid[] DEFAULT '{}') RETURNS integer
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
      AND aggregate_id=ANY(contacts) AND result_code<>'accepted'
      AND (receipt_id_0242=ANY(verified_terminal_ids)) IS NOT TRUE)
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

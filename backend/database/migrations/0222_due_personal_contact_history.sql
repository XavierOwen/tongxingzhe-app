-- Ordinary personal history only. A link to an unresolved contribution or
-- any merge receipt must stop the whole operation, never cascade through it.
CREATE TABLE app_private.account_contact_purge_completions_v1 (
  deletion_request_id uuid PRIMARY KEY,
  purged_at_utc timestamptz NOT NULL CHECK (isfinite(purged_at_utc))
);
CREATE TRIGGER account_contact_purge_completion_immutable
BEFORE UPDATE OR DELETE ON app_private.account_contact_purge_completions_v1
FOR EACH ROW EXECUTE FUNCTION app_data.reject_promotion_target_audit_mutation();

CREATE TABLE app_private.account_location_delete_keys_v1 (
  transaction_id xid8 NOT NULL,
  backend_pid integer NOT NULL,
  relation_oid oid NOT NULL,
  row_id uuid NOT NULL,
  PRIMARY KEY (transaction_id,backend_pid,relation_oid,row_id)
);
REVOKE ALL ON app_private.account_location_delete_keys_v1,
  app_private.account_contact_purge_completions_v1 FROM PUBLIC,tongxingzhe_runtime;

-- The anomaly guard is shared with organization report tables. Preserve
-- the 0108 path and accept account keys only on these two precise tables.
DO $guards$
DECLARE
  item record;
  original pg_proc%ROWTYPE;
  modified text;
  anchor constant text := E'\nBEGIN\n';
BEGIN
  FOR item IN SELECT * FROM (VALUES
    ('app_private.reject_contact_location_provenance_mutation_v1()'::regprocedure,
     'app_data.contact_location_provenance','source_id'),
    ('app_private.reject_management_report_history_mutation()'::regprocedure,
     'app_private.deidentified_location_anomaly_ids','anomaly_id')
  ) g(guard,relation_id,pk) LOOP
    SELECT * INTO STRICT original FROM pg_proc WHERE oid=item.guard;
    IF length(original.prosrc)-length(replace(original.prosrc,anchor,'')) <> length(anchor)
    THEN RAISE EXCEPTION '0222 location guard drift: %', item.guard; END IF;
    modified := replace(original.prosrc,anchor,anchor || format($body$  IF TG_OP='DELETE' AND has_schema_privilege(current_user,'app_private','USAGE') THEN
    IF TG_RELID=%L::regclass AND has_table_privilege(current_user,'app_private.account_location_delete_keys_v1','DELETE') THEN
      DELETE FROM app_private.account_location_delete_keys_v1
      WHERE transaction_id=pg_current_xact_id() AND backend_pid=pg_backend_pid()
        AND relation_oid=TG_RELID AND row_id=OLD.%I;
      IF FOUND THEN RETURN OLD; END IF;
    END IF;
  END IF;
$body$,item.relation_id::text,item.pk));
    EXECUTE replace(pg_get_functiondef(original.oid),original.prosrc,modified);
    IF NOT EXISTS (SELECT 1 FROM pg_proc f WHERE f.oid=original.oid AND f.prosrc=modified
      AND to_jsonb(f)-'prosrc'=to_jsonb(original)-'prosrc')
    THEN RAISE EXCEPTION '0222 guard metadata drift: %',item.guard; END IF;
  END LOOP;
END
$guards$;

CREATE FUNCTION app_private.purge_due_personal_contact_history_v1(
  trusted_app_user_id uuid, expected_deletion_request_id uuid
)
RETURNS TABLE (deletion_request_id uuid, purged_at_utc timestamptz)
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog
AS $function$
DECLARE
  deadline timestamptz;
  completed timestamptz;
  workspace_ids uuid[];
  project_ids uuid[];
  contact_ids text[];
  attempt_ids text[];
  cursors uuid[];
  command_ids text[];
  source_ids uuid[];
BEGIN
  deadline := app_private.lock_due_account_cycle_v1(trusted_app_user_id,expected_deletion_request_id);
  SELECT receipt.purged_at_utc INTO completed FROM app_private.account_contact_purge_completions_v1 receipt
  WHERE receipt.deletion_request_id=expected_deletion_request_id;

  workspace_ids := ARRAY(SELECT w.workspace_id FROM app_data.workspaces w
    WHERE w.personal_owner_app_user_id=trusted_app_user_id AND w.workspace_kind='personal'
    ORDER BY w.workspace_id FOR SHARE);
  project_ids := ARRAY(SELECT p.project_id FROM app_data.projects p
    WHERE p.workspace_id=ANY(workspace_ids) ORDER BY p.project_id FOR SHARE);
  contact_ids := ARRAY(SELECT c.contact_id FROM app_data.contacts c
    WHERE c.workspace_id=ANY(workspace_ids) ORDER BY c.contact_id FOR UPDATE);
  attempt_ids := ARRAY(SELECT a.attempt_id FROM app_data.contact_attempts a
    WHERE a.workspace_id=ANY(workspace_ids) ORDER BY a.attempt_id FOR UPDATE);

  IF EXISTS (
    SELECT FROM (
      SELECT app_user_id,workspace_id,project_id FROM app_data.contacts
      UNION ALL SELECT app_user_id,workspace_id,project_id FROM app_data.contact_attempts
      UNION ALL SELECT app_user_id,workspace_id,project_id FROM app_data.contact_revision_conflicts
    ) item
    LEFT JOIN app_data.projects p ON p.project_id=item.project_id
    LEFT JOIN app_data.workspaces w ON w.workspace_id=item.workspace_id
    WHERE (item.workspace_id=ANY(workspace_ids) OR item.project_id=ANY(project_ids)
      OR (item.app_user_id=trusted_app_user_id AND w.workspace_kind='personal'))
      AND (item.app_user_id IS DISTINCT FROM trusted_app_user_id
        OR w.personal_owner_app_user_id IS DISTINCT FROM trusted_app_user_id
        OR p.workspace_id IS DISTINCT FROM item.workspace_id)
  ) OR EXISTS (
    SELECT FROM app_data.contacts c LEFT JOIN app_data.questionnaire_versions v USING (questionnaire_version_id)
    WHERE c.contact_id=ANY(contact_ids) AND c.project_id IS DISTINCT FROM v.project_id
  ) OR EXISTS (
    SELECT FROM app_data.contact_revisions r WHERE r.contact_id=ANY(contact_ids)
      AND r.revised_by_app_user_id IS DISTINCT FROM trusted_app_user_id
  ) OR EXISTS (
    SELECT FROM app_data.contact_attempts a LEFT JOIN app_data.contacts c ON c.contact_id=a.linked_contact_id
    WHERE a.linked_contact_id IS NOT NULL AND (a.attempt_id=ANY(attempt_ids) OR a.linked_contact_id=ANY(contact_ids))
      AND (a.app_user_id,a.workspace_id,a.project_id) IS DISTINCT FROM (c.app_user_id,c.workspace_id,c.project_id)
  ) OR EXISTS (
    SELECT FROM app_data.contact_revision_conflicts f LEFT JOIN app_data.contacts c USING (contact_id)
    WHERE (f.workspace_id=ANY(workspace_ids) OR f.contact_id=ANY(contact_ids))
      AND (f.app_user_id,f.workspace_id,f.project_id) IS DISTINCT FROM (c.app_user_id,c.workspace_id,c.project_id)
  ) OR EXISTS (
    SELECT FROM app_data.contact_audit_events a WHERE a.contact_id=ANY(contact_ids)
      AND a.app_user_id IS DISTINCT FROM trusted_app_user_id
  ) OR EXISTS (
    SELECT FROM app_data.warehouse_outbox o LEFT JOIN app_data.contacts c USING (contact_id)
    WHERE (o.contact_id=ANY(contact_ids) OR o.project_id=ANY(project_ids)) AND o.project_id IS DISTINCT FROM c.project_id
  ) THEN RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='personal contact scope inconsistent'; END IF;

  -- Never let an ON DELETE SET NULL substitute for the documented 0135
  -- source unlink. A private draft may still carry a source attempt ID.
  IF EXISTS (SELECT FROM app_data.contact_drafts WHERE app_user_id=trusted_app_user_id)
    OR EXISTS (SELECT FROM app_data.change_feed WHERE app_user_id=trusted_app_user_id
      AND change_type IN ('draft.upserted','draft.deleted'))
    OR EXISTS (SELECT FROM app_private.personal_history_contribution_previews_v1
      WHERE actor_app_user_id=trusted_app_user_id OR source_contact_id=ANY(contact_ids))
    OR EXISTS (SELECT FROM app_private.personal_history_contribution_confirmations_v1
      WHERE actor_app_user_id=trusted_app_user_id OR source_contact_id=ANY(contact_ids))
    OR EXISTS (SELECT FROM app_private.personal_merge_unassigned_contact_requests_v1 WHERE contact_id=ANY(contact_ids))
    OR EXISTS (SELECT FROM app_private.personal_merge_contact_keys_v1 WHERE contact_id=ANY(contact_ids))
    OR EXISTS (
      SELECT FROM app_data.contact_target_links l JOIN app_data.contacts c USING (contact_id)
      LEFT JOIN app_data.promotion_targets t USING (promotion_target_id)
      WHERE (c.contact_id=ANY(contact_ids) OR t.workspace_id=ANY(workspace_ids))
        AND (l.merge_generation_id IS NOT NULL OR t.workspace_id IS DISTINCT FROM c.workspace_id)
    )
  THEN RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='personal contact dependencies remain'; END IF;

  -- Different event families may use identical text keys. Match the family
  -- and all scope columns before selecting a cursor.
  IF EXISTS (
    SELECT FROM app_data.change_feed f
    LEFT JOIN app_data.contacts c ON f.change_type IN ('contact.submitted','contact.revised','contact.voided')
      AND c.contact_id=f.aggregate_id
    LEFT JOIN app_data.contact_attempts a ON f.change_type='contact.attempt.submitted' AND a.attempt_id=f.aggregate_id
    WHERE f.change_type IN ('contact.submitted','contact.revised','contact.voided','contact.attempt.submitted')
      AND (f.workspace_id=ANY(workspace_ids) OR f.project_id=ANY(project_ids)
        OR c.contact_id=ANY(contact_ids) OR a.attempt_id=ANY(attempt_ids))
      AND (f.app_user_id,f.workspace_id,f.project_id) IS DISTINCT FROM
        (coalesce(c.app_user_id,a.app_user_id),coalesce(c.workspace_id,a.workspace_id),coalesce(c.project_id,a.project_id))
  ) THEN RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='personal contact feed inconsistent'; END IF;
  cursors := ARRAY(SELECT cursor_token FROM app_data.change_feed WHERE workspace_id=ANY(workspace_ids)
    AND change_type IN ('contact.submitted','contact.revised','contact.voided','contact.attempt.submitted'));
  command_ids := ARRAY(
    SELECT cmd.command_id FROM app_data.processed_commands cmd WHERE cmd.server_cursor=ANY(cursors)
    UNION SELECT command_id FROM app_data.contact_audit_events WHERE contact_id=ANY(contact_ids)
    UNION SELECT command_id FROM app_data.contact_revision_conflicts WHERE contact_id=ANY(contact_ids)
    UNION SELECT resolution_command_id FROM app_data.contact_revision_conflicts
      WHERE contact_id=ANY(contact_ids) AND resolution_command_id IS NOT NULL
  );
  IF EXISTS (
    SELECT FROM app_data.processed_commands cmd LEFT JOIN app_data.change_feed f ON f.cursor_token=cmd.server_cursor
    WHERE (cmd.server_cursor=ANY(cursors) OR (cmd.app_user_id=trusted_app_user_id AND cmd.command_id=ANY(command_ids)))
      AND (cmd.app_user_id IS DISTINCT FROM trusted_app_user_id
        OR (cmd.server_cursor IS NOT NULL AND (NOT cmd.server_cursor=ANY(cursors)
          OR cmd.aggregate_id IS DISTINCT FROM f.aggregate_id))
        OR cmd.command_type NOT IN ('contact.submit.v1','contact.revise.v1','contact.void.v1','contact.resolve.v1','contact.attempt.submit.v1')
        OR (cmd.command_type='contact.attempt.submit.v1') IS DISTINCT FROM coalesce(f.change_type='contact.attempt.submitted',false)
        OR (cmd.server_cursor IS NULL AND NOT cmd.aggregate_id=ANY(contact_ids)))
  ) THEN RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='personal contact receipt inconsistent'; END IF;

  IF completed IS NOT NULL THEN
    IF completed < deadline OR completed > clock_timestamp() OR cardinality(contact_ids)>0 OR cardinality(attempt_ids)>0
    THEN RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='personal contact completion inconsistent'; END IF;
    RETURN QUERY SELECT expected_deletion_request_id, completed;
    RETURN;
  END IF;

  source_ids := ARRAY(SELECT source_id FROM app_data.contact_location_provenance WHERE contact_id=ANY(contact_ids));
  INSERT INTO app_private.account_location_delete_keys_v1
  SELECT pg_current_xact_id(),pg_backend_pid(),tableoid,source_id FROM app_data.contact_location_provenance
  WHERE source_id=ANY(source_ids)
  UNION ALL
  SELECT pg_current_xact_id(),pg_backend_pid(),tableoid,anomaly_id FROM app_private.deidentified_location_anomaly_ids
  WHERE source_id=ANY(source_ids);

  DELETE FROM app_data.processed_commands WHERE app_user_id=trusted_app_user_id AND command_id=ANY(command_ids);
  DELETE FROM app_data.change_feed WHERE cursor_token=ANY(cursors);
  DELETE FROM app_data.contact_audit_events WHERE contact_id=ANY(contact_ids);
  DELETE FROM app_data.warehouse_outbox WHERE contact_id=ANY(contact_ids);
  DELETE FROM app_data.contact_revision_conflicts WHERE contact_id=ANY(contact_ids);
  DELETE FROM app_data.contact_attempts WHERE attempt_id=ANY(attempt_ids);
  DELETE FROM app_data.contact_region_assignments WHERE contact_id=ANY(contact_ids);
  DELETE FROM app_data.contact_target_links WHERE contact_id=ANY(contact_ids);
  DELETE FROM app_private.deidentified_location_anomaly_ids WHERE source_id=ANY(source_ids);
  DELETE FROM app_data.contact_location_provenance WHERE source_id=ANY(source_ids);
  DELETE FROM app_data.contact_answers WHERE contact_id=ANY(contact_ids);
  DELETE FROM app_data.contact_revisions WHERE contact_id=ANY(contact_ids);
  DELETE FROM app_data.contacts WHERE contact_id=ANY(contact_ids);

  IF EXISTS (SELECT FROM app_private.account_location_delete_keys_v1
        WHERE transaction_id=pg_current_xact_id() AND backend_pid=pg_backend_pid())
    OR EXISTS (SELECT FROM app_data.processed_commands WHERE app_user_id=trusted_app_user_id AND command_id=ANY(command_ids))
    OR EXISTS (SELECT FROM app_data.change_feed WHERE cursor_token=ANY(cursors))
    OR EXISTS (SELECT FROM app_data.contact_audit_events WHERE contact_id=ANY(contact_ids))
    OR EXISTS (SELECT FROM app_data.warehouse_outbox WHERE contact_id=ANY(contact_ids))
    OR EXISTS (SELECT FROM app_data.contact_attempts WHERE workspace_id=ANY(workspace_ids))
    OR EXISTS (SELECT FROM app_data.contacts WHERE workspace_id=ANY(workspace_ids))
  THEN RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='personal contact purge incomplete'; END IF;

  completed := clock_timestamp();
  INSERT INTO app_private.account_contact_purge_completions_v1 VALUES (expected_deletion_request_id,completed);
  RETURN QUERY SELECT expected_deletion_request_id, completed;
END
$function$;

REVOKE ALL ON FUNCTION app_private.purge_due_personal_contact_history_v1(uuid,uuid) FROM PUBLIC,tongxingzhe_runtime;
DO $owner$
DECLARE trusted_owner text;
BEGIN
  SELECT pg_get_userbyid(proowner) INTO STRICT trusted_owner FROM pg_proc
  WHERE oid='app_private.lock_due_account_cycle_v1(uuid,uuid)'::regprocedure;
  EXECUTE format('ALTER TABLE app_private.account_location_delete_keys_v1 OWNER TO %I',trusted_owner);
  EXECUTE format('ALTER TABLE app_private.account_contact_purge_completions_v1 OWNER TO %I',trusted_owner);
  EXECUTE format('ALTER FUNCTION app_private.purge_due_personal_contact_history_v1(uuid,uuid) OWNER TO %I',trusted_owner);
END
$owner$;

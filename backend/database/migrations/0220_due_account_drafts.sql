-- 0219 serialized planning with the 0133 account row. Use the same lock
-- before any draft replay, including the legacy entry points.
DO $freeze$
DECLARE
  entry regprocedure;
  original pg_proc%ROWTYPE;
  anchor text;
  replacement text;
  modified text;
BEGIN
  FOREACH entry IN ARRAY ARRAY[
    'app_data.apply_draft_upsert(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure,
    'app_data.apply_draft_upsert_v2(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure,
    'app_data.apply_draft_upsert_v3(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure,
    'app_data.apply_draft_delete(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure,
    'app_data.pull_sync_changes(uuid,uuid,uuid,text,integer)'::regprocedure,
    'app_data.pull_contact_changes(uuid,uuid,uuid,text,integer)'::regprocedure
  ] LOOP
    SELECT * INTO STRICT original FROM pg_proc WHERE oid=entry;
    IF original.proname IN ('pull_sync_changes','pull_contact_changes') THEN
      anchor := 'WHERE workspace_row.workspace_id = trusted_workspace_id';
      replacement := anchor || $read$
      AND EXISTS (SELECT 1 FROM app_data.app_users AS actor
                  WHERE actor.app_user_id = trusted_app_user_id AND actor.status = 'active')$read$;
    ELSE
      anchor := E'\nBEGIN\n';
      replacement := anchor || $write$  IF trusted_app_user_id IS NOT NULL THEN
    PERFORM 1 FROM app_data.app_users AS actor
    WHERE actor.app_user_id = trusted_app_user_id AND actor.status = 'active' FOR SHARE;
    IF NOT FOUND THEN
      RETURN QUERY SELECT 'forbidden'::text, NULL::text, 'project_forbidden'::text;
      RETURN;
    END IF;
  END IF;
$write$;
    END IF;
    IF length(original.prosrc)-length(replace(original.prosrc,anchor,'')) <> length(anchor) THEN
      RAISE EXCEPTION '0220 sync entry drift: %',entry;
    END IF;
    modified := replace(original.prosrc,anchor,replacement);
    EXECUTE replace(pg_get_functiondef(entry),original.prosrc,modified);
    IF NOT EXISTS (SELECT 1 FROM pg_proc changed WHERE changed.oid=entry
      AND changed.prosrc=modified AND to_jsonb(changed)-'prosrc'=to_jsonb(original)-'prosrc')
    THEN RAISE EXCEPTION '0220 sync metadata drift: %',entry; END IF;
  END LOOP;
END
$freeze$;

CREATE TABLE app_private.account_draft_purge_completions_v1 (
  deletion_request_id uuid PRIMARY KEY,
  purged_at_utc timestamptz NOT NULL CHECK (isfinite(purged_at_utc))
);
REVOKE ALL ON app_private.account_draft_purge_completions_v1 FROM PUBLIC, tongxingzhe_runtime;
CREATE TRIGGER account_draft_purge_completion_immutable
BEFORE UPDATE OR DELETE ON app_private.account_draft_purge_completions_v1
FOR EACH ROW EXECUTE FUNCTION app_data.reject_promotion_target_audit_mutation();

CREATE FUNCTION app_private.purge_due_account_drafts_v1(
  trusted_app_user_id uuid, expected_deletion_request_id uuid
)
RETURNS TABLE (deletion_request_id uuid, purged_at_utc timestamptz)
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = pg_catalog
AS $function$
DECLARE
  deadline timestamptz;
  completed timestamptz;
BEGIN
  deadline := app_private.lock_due_account_cycle_v1(trusted_app_user_id,expected_deletion_request_id);
  SELECT receipt.purged_at_utc INTO completed FROM app_private.account_draft_purge_completions_v1 receipt
  WHERE receipt.deletion_request_id = expected_deletion_request_id;

  -- A personal draft may be archived, upgraded or soft-deleted. No status
  -- filter is appropriate, but every key must still identify the same owner.
  IF EXISTS (
    SELECT 1 FROM (
      SELECT app_user_id, workspace_id, project_id FROM app_data.contact_drafts
      UNION ALL
      SELECT app_user_id, workspace_id, project_id FROM app_data.change_feed
      WHERE change_type IN ('draft.upserted','draft.deleted')
    ) item
    LEFT JOIN app_data.workspaces w ON w.workspace_id = item.workspace_id
    LEFT JOIN app_data.projects p ON p.project_id = item.project_id
    LEFT JOIN app_data.workspaces pw ON pw.workspace_id = p.workspace_id
    WHERE trusted_app_user_id IN (item.app_user_id,w.personal_owner_app_user_id,pw.personal_owner_app_user_id)
      AND (item.app_user_id IS DISTINCT FROM trusted_app_user_id
        OR w.personal_owner_app_user_id IS DISTINCT FROM trusted_app_user_id
        OR w.workspace_kind IS DISTINCT FROM 'personal'
        OR p.workspace_id IS DISTINCT FROM item.workspace_id)
  ) OR EXISTS (
    SELECT 1 FROM app_data.contact_drafts d
    LEFT JOIN app_data.questionnaire_versions q USING (questionnaire_version_id)
    LEFT JOIN app_data.contact_drafts src
      ON src.app_user_id=d.app_user_id AND src.draft_id=d.upgraded_from_draft_id
    WHERE d.app_user_id=trusted_app_user_id AND (q.project_id IS DISTINCT FROM d.project_id
      OR (d.upgraded_from_draft_id IS NOT NULL AND
        (src.workspace_id IS DISTINCT FROM d.workspace_id OR src.project_id IS DISTINCT FROM d.project_id)))
  ) THEN RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='account draft scope inconsistent'; END IF;

  -- Aggregate IDs are client text. Only an accepted command's cursor proves
  -- the event it owns. A collision must never remove another command family.
  IF EXISTS (
    SELECT 1 FROM app_data.processed_commands cmd
    LEFT JOIN app_data.change_feed f ON f.cursor_token=cmd.server_cursor
    WHERE ((cmd.app_user_id=trusted_app_user_id AND cmd.command_type IN ('draft.upsert.v1','draft.delete.v1')
      AND cmd.result_code='accepted')
      OR (f.app_user_id=trusted_app_user_id AND f.change_type IN ('draft.upserted','draft.deleted')))
      AND (cmd.app_user_id IS DISTINCT FROM f.app_user_id OR cmd.aggregate_id IS DISTINCT FROM f.aggregate_id
        OR cmd.command_type IS DISTINCT FROM CASE f.change_type
          WHEN 'draft.upserted' THEN 'draft.upsert.v1' WHEN 'draft.deleted' THEN 'draft.delete.v1' END)
  ) THEN RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='account draft receipt inconsistent'; END IF;

  IF completed IS NULL THEN
    DELETE FROM app_data.processed_commands cmd USING app_data.change_feed f
    WHERE cmd.app_user_id=trusted_app_user_id AND cmd.server_cursor=f.cursor_token
      AND f.app_user_id=trusted_app_user_id AND f.change_type IN ('draft.upserted','draft.deleted');
    DELETE FROM app_data.change_feed WHERE app_user_id=trusted_app_user_id
      AND change_type IN ('draft.upserted','draft.deleted');
    -- One statement removes sources and their upgrades together.
    DELETE FROM app_data.contact_drafts WHERE app_user_id=trusted_app_user_id;
  END IF;
  IF completed < deadline OR completed > clock_timestamp()
    OR EXISTS (SELECT FROM app_data.contact_drafts WHERE app_user_id=trusted_app_user_id)
    OR EXISTS (SELECT FROM app_data.change_feed WHERE app_user_id=trusted_app_user_id
      AND change_type IN ('draft.upserted','draft.deleted'))
    OR EXISTS (SELECT FROM app_data.processed_commands WHERE app_user_id=trusted_app_user_id
      AND command_type IN ('draft.upsert.v1','draft.delete.v1') AND result_code='accepted')
  THEN RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='account draft purge incomplete'; END IF;
  IF completed IS NULL THEN
    completed := clock_timestamp();
    INSERT INTO app_private.account_draft_purge_completions_v1 VALUES (expected_deletion_request_id,completed);
  END IF;
  RETURN QUERY SELECT expected_deletion_request_id, completed;
END
$function$;

REVOKE ALL ON FUNCTION app_private.purge_due_account_drafts_v1(uuid,uuid) FROM PUBLIC, tongxingzhe_runtime;
DO $owner$
DECLARE trusted_owner text;
BEGIN
  SELECT pg_get_userbyid(proowner) INTO STRICT trusted_owner FROM pg_proc
  WHERE oid='app_private.lock_due_account_cycle_v1(uuid,uuid)'::regprocedure;
  EXECUTE format('ALTER TABLE app_private.account_draft_purge_completions_v1 OWNER TO %I',trusted_owner);
  EXECUTE format('ALTER FUNCTION app_private.purge_due_account_drafts_v1(uuid,uuid) OWNER TO %I',trusted_owner);
END
$owner$;

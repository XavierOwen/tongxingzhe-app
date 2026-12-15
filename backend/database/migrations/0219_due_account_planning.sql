-- Freeze planning at the account status transition. The existing STABLE readers
-- still work in read-only transactions; only writers take the account row lock.
CREATE OR REPLACE FUNCTION app_data.personal_action_plan_context_authorized(
  trusted_app_user_id uuid, trusted_workspace_id uuid, trusted_project_id uuid
)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, app_data
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM app_data.app_users AS actor
    JOIN app_data.workspaces AS workspace ON workspace.personal_owner_app_user_id = actor.app_user_id
    JOIN app_data.projects AS project ON project.workspace_id = workspace.workspace_id
    WHERE actor.app_user_id = trusted_app_user_id AND actor.status = 'active'
      AND workspace.workspace_id = trusted_workspace_id AND workspace.deleted_at IS NULL
      AND project.project_id = trusted_project_id AND project.status = 'active'
  );
$function$;

DO $writers$
DECLARE
  signature text;
  original pg_proc%ROWTYPE;
  anchor constant text := 'IF NOT app_data.personal_action_plan_context_authorized(';
  replacement constant text := $new$PERFORM 1 FROM app_data.app_users AS actor
  WHERE actor.app_user_id = trusted_app_user_id AND actor.status = 'active' FOR SHARE;
  IF NOT FOUND OR NOT app_data.personal_action_plan_context_authorized($new$;
  revised text;
BEGIN
  FOREACH signature IN ARRAY ARRAY[
    'app_data.save_personal_action_plan(uuid,uuid,uuid,integer,integer,text,integer,text,timestamptz)',
    'app_data.save_personal_action_reminder(uuid,uuid,uuid,integer,integer,text,timestamptz)'
  ] LOOP
    SELECT * INTO STRICT original FROM pg_proc WHERE oid = signature::regprocedure;
    IF length(original.prosrc) - length(replace(original.prosrc, anchor, '')) <> length(anchor) THEN
      RAISE EXCEPTION '0219 planning writer context drift: %', signature;
    END IF;
    revised := replace(original.prosrc, anchor, replacement);
    EXECUTE replace(pg_get_functiondef(original.oid), original.prosrc, revised);
    IF NOT EXISTS (SELECT 1 FROM pg_proc changed WHERE changed.oid = original.oid
      AND changed.prosrc = revised AND to_jsonb(changed) - 'prosrc' = to_jsonb(original) - 'prosrc')
    THEN RAISE EXCEPTION '0219 planning writer metadata drift: %', signature; END IF;
  END LOOP;
END
$writers$;

-- Only the current request and its original, matching deadline can authorize
-- an irreversible step. Status transitions in 0133 lock this same actor first.
CREATE FUNCTION app_private.lock_due_account_cycle_v1(
  trusted_app_user_id uuid, expected_deletion_request_id uuid
)
RETURNS timestamptz LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = pg_catalog
AS $function$
DECLARE
  actor_status text;
  cycle app_private.account_deletion_current%ROWTYPE;
BEGIN
  IF current_setting('transaction_isolation') <> 'read committed' THEN
    RAISE EXCEPTION USING ERRCODE = '0A000', MESSAGE = 'account expiry requires read committed';
  END IF;
  IF expected_deletion_request_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'invalid account expiry request';
  END IF;
  SELECT actor.status INTO actor_status FROM app_data.app_users AS actor
  WHERE actor.app_user_id = trusted_app_user_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE = '42501', MESSAGE = 'account expiry forbidden';
  END IF;
  SELECT c.* INTO cycle FROM app_private.account_deletion_current AS c
  WHERE c.app_user_id = trusted_app_user_id;
  IF FOUND AND cycle.deletion_request_id <> expected_deletion_request_id THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'account expiry cycle conflict';
  END IF;
  IF NOT FOUND OR actor_status <> 'deletion_pending' OR cycle.status <> 'deletion_pending'
    OR cycle.restored_at_utc IS NOT NULL
    OR cycle.purge_after_utc <> cycle.effective_at_utc + interval '720 hours'
    OR NOT EXISTS (
      SELECT 1 FROM app_private.account_deletion_request_claims AS claim
      WHERE claim.request_id = expected_deletion_request_id
        AND claim.deletion_request_id = cycle.deletion_request_id
        AND claim.actor_app_user_id = trusted_app_user_id
        AND claim.effective_at_utc = cycle.effective_at_utc
        AND claim.purge_after_utc = cycle.purge_after_utc
    )
  THEN RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'account expiry unavailable'; END IF;
  IF clock_timestamp() < cycle.purge_after_utc THEN
    RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'account expiry not due';
  END IF;
  RETURN cycle.purge_after_utc;
END
$function$;

CREATE TABLE app_private.account_planning_purge_completions_v1 (
  deletion_request_id uuid PRIMARY KEY,
  purged_at_utc timestamptz NOT NULL CHECK (isfinite(purged_at_utc))
);
CREATE TRIGGER account_planning_purge_completion_immutable
BEFORE UPDATE OR DELETE ON app_private.account_planning_purge_completions_v1
FOR EACH ROW EXECUTE FUNCTION app_data.reject_promotion_target_audit_mutation();

-- A version guard consumes one exact key. Never use organization purge
-- authorizations for personal data, or disable append-only triggers.
CREATE TABLE app_private.account_planning_delete_keys_v1 (
  transaction_id xid8 NOT NULL,
  backend_pid integer NOT NULL,
  version_table oid NOT NULL,
  parent_id uuid NOT NULL,
  revision_number integer NOT NULL,
  PRIMARY KEY (transaction_id, backend_pid, version_table, parent_id, revision_number)
);
REVOKE ALL ON app_private.account_planning_purge_completions_v1,
  app_private.account_planning_delete_keys_v1 FROM PUBLIC, tongxingzhe_runtime;

CREATE OR REPLACE FUNCTION app_data.reject_personal_action_plan_version_mutation()
RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog, app_data
AS $function$
BEGIN
  IF TG_OP = 'DELETE' AND has_schema_privilege(current_user, 'app_private', 'USAGE') THEN
    DELETE FROM app_private.account_planning_delete_keys_v1
    WHERE transaction_id = pg_current_xact_id() AND backend_pid = pg_backend_pid()
      AND version_table = TG_RELID AND parent_id = OLD.plan_id AND revision_number = OLD.revision_number;
    IF FOUND THEN RETURN OLD; END IF;
  END IF;
  RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'personal action plan versions are append-only';
END
$function$;

CREATE OR REPLACE FUNCTION app_data.reject_personal_action_reminder_version_mutation()
RETURNS trigger LANGUAGE plpgsql SET search_path = pg_catalog, app_data
AS $function$
BEGIN
  IF TG_OP = 'DELETE' AND has_schema_privilege(current_user, 'app_private', 'USAGE') THEN
    DELETE FROM app_private.account_planning_delete_keys_v1
    WHERE transaction_id = pg_current_xact_id() AND backend_pid = pg_backend_pid()
      AND version_table = TG_RELID AND parent_id = OLD.reminder_id AND revision_number = OLD.revision_number;
    IF FOUND THEN RETURN OLD; END IF;
  END IF;
  RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'personal action reminder versions are append-only';
END
$function$;

CREATE FUNCTION app_private.purge_due_account_planning_v1(
  trusted_app_user_id uuid, expected_deletion_request_id uuid
)
RETURNS TABLE (deletion_request_id uuid, purged_at_utc timestamptz)
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = pg_catalog
AS $function$
DECLARE
  deadline timestamptz;
  completed timestamptz;
  plan_ids uuid[];
  reminder_ids uuid[];
BEGIN
  deadline := app_private.lock_due_account_cycle_v1(trusted_app_user_id, expected_deletion_request_id);
  SELECT receipt.purged_at_utc INTO completed FROM app_private.account_planning_purge_completions_v1 receipt
  WHERE receipt.deletion_request_id = expected_deletion_request_id;

  -- Look through all three independently constrained keys. Inconsistent rows
  -- must not be silently skipped or attributed to another account.
  IF EXISTS (
    SELECT 1 FROM (
      SELECT app_user_id, workspace_id, project_id FROM app_data.personal_action_plans
      UNION ALL
      SELECT app_user_id, workspace_id, project_id FROM app_data.personal_action_reminders
    ) item
    LEFT JOIN app_data.workspaces w ON w.workspace_id = item.workspace_id
    LEFT JOIN app_data.projects p ON p.project_id = item.project_id
    LEFT JOIN app_data.workspaces pw ON pw.workspace_id = p.workspace_id
    WHERE trusted_app_user_id IN (item.app_user_id, w.personal_owner_app_user_id, pw.personal_owner_app_user_id)
      AND (item.app_user_id IS DISTINCT FROM trusted_app_user_id
        OR w.personal_owner_app_user_id IS DISTINCT FROM trusted_app_user_id
        OR w.workspace_kind IS DISTINCT FROM 'personal'
        OR p.workspace_id IS DISTINCT FROM item.workspace_id)
  ) THEN RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'account planning scope inconsistent'; END IF;

  plan_ids := ARRAY(SELECT plan_id FROM app_data.personal_action_plans
    WHERE app_user_id = trusted_app_user_id ORDER BY plan_id FOR UPDATE);
  reminder_ids := ARRAY(SELECT reminder_id FROM app_data.personal_action_reminders
    WHERE app_user_id = trusted_app_user_id ORDER BY reminder_id FOR UPDATE);
  IF completed IS NOT NULL THEN
    IF completed < deadline OR completed > clock_timestamp()
      OR cardinality(plan_ids) <> 0 OR cardinality(reminder_ids) <> 0
    THEN RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'account planning completion inconsistent'; END IF;
    RETURN QUERY SELECT expected_deletion_request_id, completed;
    RETURN;
  END IF;

  INSERT INTO app_private.account_planning_delete_keys_v1
  SELECT pg_current_xact_id(), pg_backend_pid(), tableoid, plan_id, revision_number
  FROM app_data.personal_action_plan_versions WHERE plan_id = ANY(plan_ids)
  UNION ALL
  SELECT pg_current_xact_id(), pg_backend_pid(), tableoid, reminder_id, revision_number
  FROM app_data.personal_action_reminder_versions WHERE reminder_id = ANY(reminder_ids);

  DELETE FROM app_data.personal_action_plan_versions WHERE plan_id = ANY(plan_ids);
  DELETE FROM app_data.personal_action_reminder_versions WHERE reminder_id = ANY(reminder_ids);
  DELETE FROM app_data.personal_action_plans WHERE plan_id = ANY(plan_ids);
  DELETE FROM app_data.personal_action_reminders WHERE reminder_id = ANY(reminder_ids);
  IF EXISTS (SELECT 1 FROM app_private.account_planning_delete_keys_v1
    WHERE transaction_id = pg_current_xact_id() AND backend_pid = pg_backend_pid())
    OR EXISTS (SELECT 1 FROM app_data.personal_action_plans WHERE app_user_id = trusted_app_user_id)
    OR EXISTS (SELECT 1 FROM app_data.personal_action_reminders WHERE app_user_id = trusted_app_user_id)
  THEN RAISE EXCEPTION USING ERRCODE = '55000', MESSAGE = 'account planning purge incomplete'; END IF;

  completed := clock_timestamp();
  INSERT INTO app_private.account_planning_purge_completions_v1 VALUES (expected_deletion_request_id, completed);
  RETURN QUERY SELECT expected_deletion_request_id, completed;
END
$function$;

REVOKE ALL ON FUNCTION app_private.lock_due_account_cycle_v1(uuid,uuid),
  app_private.purge_due_account_planning_v1(uuid,uuid) FROM PUBLIC, tongxingzhe_runtime;

DO $owner$
DECLARE trusted_owner text;
BEGIN
  SELECT pg_get_userbyid(proowner) INTO STRICT trusted_owner FROM pg_proc
  WHERE oid = 'app_private.validate_organization_membership_v1()'::regprocedure;
  EXECUTE format('ALTER TABLE app_private.account_planning_purge_completions_v1 OWNER TO %I', trusted_owner);
  EXECUTE format('ALTER TABLE app_private.account_planning_delete_keys_v1 OWNER TO %I', trusted_owner);
  EXECUTE format('ALTER FUNCTION app_private.lock_due_account_cycle_v1(uuid,uuid) OWNER TO %I', trusted_owner);
  EXECUTE format('ALTER FUNCTION app_private.purge_due_account_planning_v1(uuid,uuid) OWNER TO %I', trusted_owner);
END
$owner$;

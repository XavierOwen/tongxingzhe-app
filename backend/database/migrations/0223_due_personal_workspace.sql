-- Personal context creation must not resume after a deletion transition
-- using an earlier snapshot. The same applies to management writers.
DO $entries$
DECLARE
  entry regprocedure;
  original pg_proc%ROWTYPE;
  anchor text;
  replacement text;
  modified text;
BEGIN
  FOREACH entry IN ARRAY ARRAY[
    'app_data.bootstrap_personal_context(text,text)'::regprocedure,
    'app_data.list_personal_project_contexts(text,text)'::regprocedure,
    'app_data.read_published_questionnaire(uuid,uuid,uuid,uuid)'::regprocedure,
    'app_data.create_questionnaire_draft(uuid,uuid,uuid,uuid)'::regprocedure,
    'app_data.update_questionnaire_draft(uuid,uuid,uuid,uuid,integer,jsonb)'::regprocedure,
    'app_data.publish_questionnaire_draft(uuid,uuid,uuid,uuid,integer,text,text)'::regprocedure,
    'app_data.record_questionnaire_metric_compatibility(uuid,uuid,uuid,uuid,text,text,uuid,text,uuid,text,text,text,text)'::regprocedure,
    'app_data.revoke_questionnaire_metric_compatibility(uuid,uuid,uuid,uuid,text,text)'::regprocedure
  ] LOOP
    SELECT * INTO STRICT original FROM pg_proc WHERE oid=entry;
    CASE original.proname
      WHEN 'bootstrap_personal_context' THEN
        anchor := 'IF NOT EXISTS (
    SELECT 1
    FROM app_data.app_users AS user_row
    WHERE user_row.app_user_id = resolved_app_user_id';
        replacement := $context$IF current_setting('transaction_read_only')='off' THEN
    PERFORM 1 FROM app_data.app_users AS actor
    WHERE actor.app_user_id=resolved_app_user_id AND actor.status='active' FOR KEY SHARE;
    IF NOT FOUND THEN
      RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='mapped app user is not active';
    END IF;
  END IF;
  $context$ || anchor;
      WHEN 'list_personal_project_contexts' THEN
        anchor := 'AND identity_row.subject = trusted_subject;';
        replacement := anchor || $context$
  IF resolved_app_user_id IS NOT NULL AND current_setting('transaction_read_only')='off' THEN
    PERFORM 1 FROM app_data.app_users AS actor
    WHERE actor.app_user_id=resolved_app_user_id AND actor.status='active' FOR KEY SHARE;
    IF NOT FOUND THEN resolved_app_user_id := NULL; END IF;
  END IF;$context$;
      WHEN 'read_published_questionnaire' THEN
        anchor := 'AND workspace_row.personal_owner_app_user_id = trusted_app_user_id';
        replacement := anchor || $read$
    AND EXISTS (SELECT FROM app_data.app_users actor
      WHERE actor.app_user_id=trusted_app_user_id AND actor.status='active')$read$;
      ELSE
        anchor := 'IF NOT app_data.questionnaire_management_authorized(';
        replacement := $write$PERFORM 1 FROM app_data.app_users actor
  WHERE actor.app_user_id=trusted_app_user_id AND actor.status='active' FOR KEY SHARE;
  IF NOT FOUND OR NOT app_data.questionnaire_management_authorized($write$;
    END CASE;
    IF length(original.prosrc)-length(replace(original.prosrc,anchor,'')) <> length(anchor)
    THEN RAISE EXCEPTION '0223 personal context drift: %',entry; END IF;
    modified := replace(original.prosrc,anchor,replacement);
    EXECUTE replace(pg_get_functiondef(entry),original.prosrc,modified);
    IF NOT EXISTS (SELECT 1 FROM pg_proc f WHERE f.oid=entry
      AND f.prosrc=modified AND to_jsonb(f)-'prosrc'=to_jsonb(original)-'prosrc')
    THEN RAISE EXCEPTION '0223 entry metadata drift: %',entry; END IF;
  END LOOP;
END
$entries$;

CREATE TABLE app_private.personal_workspace_purge_completions_v1 (
  deletion_request_id uuid PRIMARY KEY,
  purged_at_utc timestamptz NOT NULL CHECK (isfinite(purged_at_utc))
);
CREATE TRIGGER personal_workspace_purge_completion_immutable
BEFORE UPDATE OR DELETE ON app_private.personal_workspace_purge_completions_v1
FOR EACH ROW EXECUTE FUNCTION app_data.reject_promotion_target_audit_mutation();

CREATE TABLE app_private.personal_definition_delete_keys_v1 (
  transaction_id xid8 NOT NULL,
  backend_pid integer NOT NULL,
  relation_oid oid NOT NULL,
  row_key jsonb NOT NULL,
  PRIMARY KEY (transaction_id,backend_pid,relation_oid,row_key)
);
REVOKE ALL ON app_private.personal_definition_delete_keys_v1,
  app_private.personal_workspace_purge_completions_v1 FROM PUBLIC,tongxingzhe_runtime;

-- Consume the full primary key once. Keep the existing organization purge
-- branch and every INSERT/UPDATE check in both immutable history guards.
DO $guards$
DECLARE
  item record;
  original pg_proc%ROWTYPE;
  modified text;
  anchor constant text := E'\nBEGIN\n';
BEGIN
  FOR item IN SELECT * FROM (VALUES
    ('app_data.enforce_questionnaire_definition_immutability()'::regprocedure,
      $definition$CASE TG_RELID
        WHEN 'app_data.questionnaire_versions'::regclass THEN jsonb_build_array(to_jsonb(OLD)->'questionnaire_version_id')
        WHEN 'app_data.questionnaire_questions'::regclass THEN jsonb_build_array(to_jsonb(OLD)->'questionnaire_version_id',to_jsonb(OLD)->'question_id')
        WHEN 'app_data.questionnaire_options'::regclass THEN jsonb_build_array(to_jsonb(OLD)->'questionnaire_version_id',to_jsonb(OLD)->'question_id',to_jsonb(OLD)->'option_id')
      END$definition$),
    ('app_data.reject_questionnaire_metric_audit_mutation()'::regprocedure,
      $metric$CASE TG_RELID
        WHEN 'app_data.questionnaire_metrics'::regclass THEN jsonb_build_array(to_jsonb(OLD)->'questionnaire_metric_id')
        WHEN 'app_data.questionnaire_metric_compatibility_events'::regclass THEN jsonb_build_array(to_jsonb(OLD)->'event_id')
      END$metric$)
  ) paths(guard,expression) LOOP
    SELECT * INTO STRICT original FROM pg_proc WHERE oid=item.guard;
    IF length(original.prosrc)-length(replace(original.prosrc,anchor,'')) <> length(anchor)
    THEN RAISE EXCEPTION '0223 guard drift: %',item.guard; END IF;
    modified := replace(original.prosrc,anchor,anchor || format($body$  IF TG_OP='DELETE' AND has_schema_privilege(current_user,'app_private','USAGE') THEN
    IF has_table_privilege(current_user,'app_private.personal_definition_delete_keys_v1','DELETE') THEN
      DELETE FROM app_private.personal_definition_delete_keys_v1
      WHERE transaction_id=pg_current_xact_id() AND backend_pid=pg_backend_pid()
        AND relation_oid=TG_RELID AND row_key=%s;
      IF FOUND THEN RETURN OLD; END IF;
    END IF;
  END IF;
$body$,item.expression));
    EXECUTE replace(pg_get_functiondef(original.oid),original.prosrc,modified);
    IF NOT EXISTS (SELECT 1 FROM pg_proc f WHERE f.oid=original.oid
      AND f.prosrc=modified AND to_jsonb(f)-'prosrc'=to_jsonb(original)-'prosrc')
    THEN RAISE EXCEPTION '0223 guard metadata drift: %',item.guard; END IF;
  END LOOP;
END
$guards$;

CREATE FUNCTION app_private.purge_due_personal_workspace_v1(
  trusted_app_user_id uuid, expected_deletion_request_id uuid
)
RETURNS TABLE (deletion_request_id uuid,purged_at_utc timestamptz)
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog
AS $function$
DECLARE
  deadline timestamptz;
  completed timestamptz;
  workspace_ids uuid[];
  project_ids uuid[];
  version_ids uuid[];
  metric_ids uuid[];
BEGIN
  -- 0135 collects confirmation request locks before locking the user.
  -- Acquiring the user first here would reverse that order.
  PERFORM app_private.unlink_due_account_history_contributions_v1(trusted_app_user_id,expected_deletion_request_id);
  deadline := app_private.lock_due_account_cycle_v1(trusted_app_user_id,expected_deletion_request_id);
  SELECT receipt.purged_at_utc INTO completed FROM app_private.personal_workspace_purge_completions_v1 receipt
  WHERE receipt.deletion_request_id=expected_deletion_request_id;

  workspace_ids := ARRAY(SELECT w.workspace_id FROM app_data.workspaces w
    WHERE w.personal_owner_app_user_id=trusted_app_user_id AND w.workspace_kind='personal'
    ORDER BY w.workspace_id FOR UPDATE);
  project_ids := ARRAY(SELECT p.project_id FROM app_data.projects p
    WHERE p.workspace_id=ANY(workspace_ids) ORDER BY p.project_id FOR UPDATE);
  version_ids := ARRAY(SELECT v.questionnaire_version_id FROM app_data.questionnaire_versions v
    WHERE v.project_id=ANY(project_ids) ORDER BY v.questionnaire_version_id FOR UPDATE);
  metric_ids := ARRAY(SELECT m.questionnaire_metric_id FROM app_data.questionnaire_metrics m
    WHERE m.project_id=ANY(project_ids) ORDER BY m.questionnaire_metric_id FOR UPDATE);

  IF completed IS NOT NULL AND (completed<deadline OR completed>clock_timestamp()
    OR cardinality(workspace_ids)<>0)
  THEN RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='personal workspace completion inconsistent'; END IF;
  -- A zero-row export or an abandoned import can still reference the
  -- workspace even when no target exists. These records have no root FK.
  IF EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=ANY(workspace_ids))
    OR EXISTS (SELECT FROM app_private.personal_target_pii_export_events WHERE workspace_id=ANY(workspace_ids))
    OR EXISTS (SELECT FROM app_private.personal_target_csv_import_audit_events WHERE workspace_id=ANY(workspace_ids))
    OR EXISTS (SELECT FROM app_private.personal_target_csv_import_previews
      WHERE workspace_id=ANY(workspace_ids) OR project_id=ANY(project_ids))
    OR EXISTS (SELECT FROM app_private.personal_target_csv_import_request_claims
      WHERE workspace_id=ANY(workspace_ids) OR project_id=ANY(project_ids))
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_receipts WHERE workspace_id=ANY(workspace_ids))
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_audit_events WHERE workspace_id=ANY(workspace_ids))
    OR EXISTS (SELECT FROM app_private.personal_target_assignment_end_events_v1
      WHERE workspace_id=ANY(workspace_ids) OR project_id=ANY(project_ids))
    OR EXISTS (SELECT FROM app_private.personal_target_merge_generations_v1 WHERE workspace_id=ANY(workspace_ids))
    OR EXISTS (SELECT FROM app_private.personal_target_merge_activation_requests_v1 WHERE workspace_id=ANY(workspace_ids))
    OR EXISTS (SELECT FROM app_private.personal_target_merge_activation_audit_v1 WHERE workspace_id=ANY(workspace_ids))
    OR EXISTS (SELECT FROM app_private.personal_target_merge_end_events_v1
      WHERE workspace_id=ANY(workspace_ids) OR project_id=ANY(project_ids))
    OR EXISTS (SELECT FROM app_private.organization_project_membership_assignment_request_claims WHERE project_id=ANY(project_ids))
    OR EXISTS (SELECT FROM app_private.organization_project_membership_assignment_audit_events WHERE project_id=ANY(project_ids))
    OR EXISTS (SELECT FROM app_data.user_current_projects c WHERE
      (c.app_user_id=trusted_app_user_id) IS DISTINCT FROM (c.project_id=ANY(project_ids)))
  THEN RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='personal workspace dependencies remain'; END IF;

  IF EXISTS (SELECT FROM app_data.questionnaire_versions v WHERE v.project_id=ANY(project_ids)
      AND (v.status<>'published' OR (v.published_by_app_user_id IS NOT NULL AND v.published_by_app_user_id<>trusted_app_user_id)))
    OR EXISTS (
      SELECT FROM app_data.questionnaire_drafts d
      LEFT JOIN app_data.questionnaire_versions src ON src.questionnaire_version_id=d.source_questionnaire_version_id
      LEFT JOIN app_data.questionnaire_versions published ON published.questionnaire_version_id=d.published_questionnaire_version_id
      WHERE d.project_id=ANY(project_ids) AND (d.created_by_app_user_id<>trusted_app_user_id
        OR d.updated_by_app_user_id<>trusted_app_user_id OR src.project_id<>d.project_id OR published.project_id<>d.project_id)
    ) OR EXISTS (
      SELECT FROM app_data.questionnaire_publish_requests r
      JOIN app_data.questionnaire_drafts d USING(questionnaire_draft_id)
      JOIN app_data.questionnaire_versions v ON v.questionnaire_version_id=r.questionnaire_version_id
      WHERE (d.project_id=ANY(project_ids) OR v.project_id=ANY(project_ids))
        AND (r.app_user_id<>trusted_app_user_id OR d.project_id<>v.project_id
          OR d.published_questionnaire_version_id IS DISTINCT FROM v.questionnaire_version_id)
    ) OR EXISTS (SELECT FROM app_data.questionnaire_metrics m WHERE m.project_id=ANY(project_ids)
      AND m.created_by_app_user_id<>trusted_app_user_id)
    OR EXISTS (
      SELECT FROM app_data.questionnaire_metric_compatibility_events e
      JOIN app_data.questionnaire_metrics m USING(questionnaire_metric_id)
      LEFT JOIN app_data.questionnaire_versions ref ON ref.questionnaire_version_id=e.reference_questionnaire_version_id
      LEFT JOIN app_data.questionnaire_versions candidate ON candidate.questionnaire_version_id=e.candidate_questionnaire_version_id
      LEFT JOIN app_data.questionnaire_metric_compatibility_events target ON target.event_id=e.target_event_id
      WHERE e.project_id=ANY(project_ids) AND (e.actor_app_user_id<>trusted_app_user_id OR m.project_id<>e.project_id
        OR ref.project_id<>e.project_id OR candidate.project_id<>e.project_id
        OR target.project_id<>e.project_id OR target.questionnaire_metric_id<>e.questionnaire_metric_id)
    ) OR EXISTS (
      SELECT FROM app_data.questionnaire_metric_members link
      JOIN app_data.questionnaire_metrics m USING(questionnaire_metric_id)
      JOIN app_data.questionnaire_versions v USING(questionnaire_version_id)
      JOIN app_data.questionnaire_metric_compatibility_events e ON e.event_id=link.source_event_id
      WHERE m.project_id=ANY(project_ids) AND (v.project_id<>m.project_id OR e.project_id<>m.project_id
        OR e.questionnaire_metric_id<>m.questionnaire_metric_id
        OR (link.membership_role='origin' AND (link.questionnaire_version_id,link.question_id)
          IS DISTINCT FROM (e.reference_questionnaire_version_id,e.reference_question_id))
        OR (link.membership_role='compatible' AND (link.questionnaire_version_id,link.question_id)
          IS DISTINCT FROM (e.candidate_questionnaire_version_id,e.candidate_question_id)))
    )
  THEN RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='personal questionnaire scope inconsistent'; END IF;

  PERFORM app_private.purge_due_account_planning_v1(trusted_app_user_id,expected_deletion_request_id);
  PERFORM app_private.purge_due_account_drafts_v1(trusted_app_user_id,expected_deletion_request_id);
  PERFORM app_private.purge_due_personal_contact_history_v1(trusted_app_user_id,expected_deletion_request_id);
  IF completed IS NOT NULL THEN
    RETURN QUERY SELECT expected_deletion_request_id, completed;
    RETURN;
  END IF;

  INSERT INTO app_private.personal_definition_delete_keys_v1
  SELECT pg_current_xact_id(),pg_backend_pid(),tableoid,jsonb_build_array(questionnaire_version_id)
  FROM app_data.questionnaire_versions WHERE questionnaire_version_id=ANY(version_ids)
  UNION ALL SELECT pg_current_xact_id(),pg_backend_pid(),tableoid,jsonb_build_array(questionnaire_version_id,question_id)
  FROM app_data.questionnaire_questions WHERE questionnaire_version_id=ANY(version_ids)
  UNION ALL SELECT pg_current_xact_id(),pg_backend_pid(),tableoid,jsonb_build_array(questionnaire_version_id,question_id,option_id)
  FROM app_data.questionnaire_options WHERE questionnaire_version_id=ANY(version_ids)
  UNION ALL SELECT pg_current_xact_id(),pg_backend_pid(),tableoid,jsonb_build_array(questionnaire_metric_id)
  FROM app_data.questionnaire_metrics WHERE questionnaire_metric_id=ANY(metric_ids)
  UNION ALL SELECT pg_current_xact_id(),pg_backend_pid(),tableoid,jsonb_build_array(event_id)
  FROM app_data.questionnaire_metric_compatibility_events WHERE project_id=ANY(project_ids);

  DELETE FROM app_data.questionnaire_metric_members WHERE questionnaire_metric_id=ANY(metric_ids);
  DELETE FROM app_data.questionnaire_metric_compatibility_events WHERE project_id=ANY(project_ids);
  DELETE FROM app_data.questionnaire_metrics WHERE questionnaire_metric_id=ANY(metric_ids);
  DELETE FROM app_data.questionnaire_publish_requests WHERE questionnaire_version_id=ANY(version_ids);
  DELETE FROM app_data.questionnaire_drafts WHERE project_id=ANY(project_ids);
  DELETE FROM app_data.questionnaire_options WHERE questionnaire_version_id=ANY(version_ids);
  DELETE FROM app_data.questionnaire_questions WHERE questionnaire_version_id=ANY(version_ids);
  DELETE FROM app_data.questionnaire_versions WHERE questionnaire_version_id=ANY(version_ids);
  DELETE FROM app_data.user_current_projects WHERE app_user_id=trusted_app_user_id;
  DELETE FROM app_data.projects WHERE project_id=ANY(project_ids);
  DELETE FROM app_data.workspaces WHERE workspace_id=ANY(workspace_ids);
  IF EXISTS (SELECT FROM app_private.personal_definition_delete_keys_v1
       WHERE transaction_id=pg_current_xact_id() AND backend_pid=pg_backend_pid())
    OR EXISTS (SELECT FROM app_data.workspaces WHERE personal_owner_app_user_id=trusted_app_user_id)
  THEN RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='personal workspace purge incomplete'; END IF;

  completed := clock_timestamp();
  INSERT INTO app_private.personal_workspace_purge_completions_v1 VALUES (expected_deletion_request_id,completed);
  RETURN QUERY SELECT expected_deletion_request_id,completed;
END
$function$;

REVOKE ALL ON FUNCTION app_private.purge_due_personal_workspace_v1(uuid,uuid) FROM PUBLIC,tongxingzhe_runtime;
DO $owner$
DECLARE trusted_owner text;
BEGIN
  SELECT pg_get_userbyid(proowner) INTO STRICT trusted_owner FROM pg_proc
  WHERE oid='app_private.lock_due_account_cycle_v1(uuid,uuid)'::regprocedure;
  EXECUTE format('ALTER TABLE app_private.personal_workspace_purge_completions_v1 OWNER TO %I',trusted_owner);
  EXECUTE format('ALTER TABLE app_private.personal_definition_delete_keys_v1 OWNER TO %I',trusted_owner);
  EXECUTE format('ALTER FUNCTION app_private.purge_due_personal_workspace_v1(uuid,uuid) OWNER TO %I',trusted_owner);
END
$owner$;

CREATE FUNCTION app_private.due_organization_followup_scope_v1(
  trusted_app_user_id uuid, expected_deletion_request_id uuid
)
RETURNS TABLE(organization_workspace_id uuid, reference_kind text, reference_count bigint)
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = pg_catalog
AS $function$
BEGIN
  PERFORM app_private.lock_due_account_cycle_v1(trusted_app_user_id, expected_deletion_request_id);

  -- Count role occurrences, not distinct objects. In particular an assigner
  -- can be the assignee and a relationship can have many revisions.
  RETURN QUERY
    WITH target_roles AS (
      SELECT t.promotion_target_id, 'target_creator'::text AS kind
      FROM app_data.promotion_targets t
      WHERE t.created_by_app_user_id = trusted_app_user_id
      UNION ALL
      SELECT a.promotion_target_id,
        CASE WHEN a.ended_at IS NULL THEN 'open_assignee' ELSE 'ended_assignee' END
      FROM app_data.promotion_target_assignments a
      WHERE a.app_user_id = trusted_app_user_id
      UNION ALL
      SELECT a.promotion_target_id, 'assigned_by'
      FROM app_data.promotion_target_assignments a
      WHERE a.assigned_by_app_user_id = trusted_app_user_id
      UNION ALL
      SELECT c.promotion_target_id, 'creation_request'
      FROM app_data.promotion_target_creation_requests c
      WHERE c.actor_app_user_id = trusted_app_user_id
      UNION ALL
      SELECT r.promotion_target_id, 'relationship_establisher'
      FROM app_data.promotion_target_project_relationships r
      WHERE r.established_by_app_user_id = trusted_app_user_id
      UNION ALL
      SELECT r.promotion_target_id, 'relationship_updater'
      FROM app_data.promotion_target_project_relationships r
      WHERE r.updated_by_app_user_id = trusted_app_user_id
      UNION ALL
      SELECT v.promotion_target_id, 'relationship_revision'
      FROM app_data.promotion_target_relationship_revisions v
      WHERE v.changed_by_app_user_id = trusted_app_user_id
    ), facts AS (
      SELECT t.workspace_id, r.kind
      FROM target_roles r JOIN app_data.promotion_targets t USING (promotion_target_id)
      UNION ALL
      SELECT e.workspace_id, 'access_event'
      FROM app_data.promotion_target_access_events e
      WHERE e.actor_app_user_id = trusted_app_user_id
    )
    SELECT f.workspace_id, f.kind, count(*)
    FROM facts f JOIN app_data.workspaces w USING (workspace_id)
    WHERE w.workspace_kind = 'organization'
    GROUP BY f.workspace_id, f.kind
    ORDER BY f.workspace_id, f.kind;
END
$function$;

REVOKE ALL ON FUNCTION app_private.due_organization_followup_scope_v1(uuid,uuid)
  FROM PUBLIC, tongxingzhe_runtime;
DO $owner$
DECLARE trusted_owner text;
BEGIN
  SELECT pg_get_userbyid(proowner) INTO STRICT trusted_owner FROM pg_proc
    WHERE oid = 'app_private.lock_due_account_cycle_v1(uuid,uuid)'::regprocedure;
  EXECUTE format('ALTER FUNCTION app_private.due_organization_followup_scope_v1(uuid,uuid) OWNER TO %I', trusted_owner);
END
$owner$;

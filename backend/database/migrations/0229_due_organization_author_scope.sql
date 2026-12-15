-- One statement snapshot for both roles. Membership may already have ended.
CREATE FUNCTION app_private.due_organization_author_scope_v1(
  trusted_app_user_id uuid, expected_deletion_request_id uuid
)
RETURNS TABLE(organization_workspace_id uuid, authored_contacts bigint, edited_revisions bigint)
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path = pg_catalog
AS $function$
BEGIN
  PERFORM app_private.lock_due_account_cycle_v1(trusted_app_user_id, expected_deletion_request_id);

  -- A join to the full revision history would multiply the author count and
  -- filtering that join by author would miss edits on someone else's contact.
  RETURN QUERY
    WITH facts AS (
      SELECT c.workspace_id, true AS authored
      FROM app_data.contacts AS c
      WHERE c.app_user_id = trusted_app_user_id
      UNION ALL
      SELECT c.workspace_id, false
      FROM app_data.contact_revisions AS r
      JOIN app_data.contacts AS c ON c.contact_id = r.contact_id
      WHERE r.revised_by_app_user_id = trusted_app_user_id
    )
    SELECT f.workspace_id, count(*) FILTER (WHERE f.authored),
           count(*) FILTER (WHERE NOT f.authored)
    FROM facts AS f
    JOIN app_data.workspaces AS w ON w.workspace_id = f.workspace_id
    WHERE w.workspace_kind = 'organization'
    GROUP BY f.workspace_id
    ORDER BY f.workspace_id;
END
$function$;

REVOKE ALL ON FUNCTION app_private.due_organization_author_scope_v1(uuid,uuid)
  FROM PUBLIC, tongxingzhe_runtime;
DO $owner$
DECLARE trusted_owner text;
BEGIN
  SELECT pg_get_userbyid(proowner) INTO STRICT trusted_owner FROM pg_proc
    WHERE oid = 'app_private.lock_due_account_cycle_v1(uuid,uuid)'::regprocedure;
  EXECUTE format('ALTER FUNCTION app_private.due_organization_author_scope_v1(uuid,uuid) OWNER TO %I', trusted_owner);
END
$owner$;

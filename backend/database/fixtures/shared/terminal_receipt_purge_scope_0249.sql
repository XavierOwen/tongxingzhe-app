DO $candidate_finalizer$
DECLARE
  original text := pg_get_functiondef('app_private.finalize_organization_purge_v1(uuid,uuid)'::regprocedure);
  anchor constant text := 'EXISTS (SELECT 1 FROM app_data.contact_revision_conflicts c WHERE c.app_user_id=t.app_user_id AND (c.command_id=t.command_id OR c.resolution_command_id=t.command_id) AND c.workspace_id=$1 AND c.project_id=ANY($2))';
  extra constant text := ' OR (t.terminal_workspace_id=$1 AND t.terminal_project_id=ANY($2) AND t.terminal_contact_id=ANY($3))';
BEGIN
  IF length(original)-length(replace(original,anchor,''))<>length(anchor)
  THEN RAISE EXCEPTION '0249 finalizer scope changed'; END IF;
  EXECUTE replace(original,anchor,anchor||extra);
END
$candidate_finalizer$;

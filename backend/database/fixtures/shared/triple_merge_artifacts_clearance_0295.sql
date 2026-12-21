-- Compose the existing exact candidates. Keep every original validator and
-- delete order. Their separate local installation hooks are consolidated
-- into a single artifact -> combined generations -> native expiry path.
\set combined_artifact_merge_0287 1
\set combined_personal_0285 1
\ir personal_artifact_clearance_0278.sql
\ir terminal_merge_clearance_0280.sql
\ir confirmed_split_clearance_0283.sql
\ir combined_personal_clearance_0285.sql
\ir artifact_merge_clearance_0287.sql
\unset combined_artifact_merge_0287
\unset combined_personal_0285

DO $compose$
DECLARE original pg_proc%ROWTYPE; revised text;
  terminal_call constant text:='PERFORM pg_temp.clear_terminal_merge_0280(actor,workspaces,projects);';
  combined_call constant text:='PERFORM pg_temp.clear_combined_personal_0285(actor,workspaces,projects);';
  combined_hook constant text:='  PERFORM pg_temp.clear_combined_personal_0285(trusted_app_user_id,workspace_ids,project_ids);'||E'\n';
  artifact_hook constant text:='  PERFORM pg_temp.clear_artifact_merge_0287(trusted_app_user_id,workspace_ids,project_ids,deadline);'||E'\n';
BEGIN
  SELECT * INTO STRICT original FROM pg_proc WHERE oid='pg_temp.clear_artifact_merge_0287(uuid,uuid[],uuid[],timestamptz)'::regprocedure;
  IF length(original.prosrc)-length(replace(original.prosrc,terminal_call,''))<>length(terminal_call)
  THEN RAISE EXCEPTION '0295 artifact coordinator call changed'; END IF;
  revised:=replace(original.prosrc,terminal_call,combined_call);
  EXECUTE replace(pg_get_functiondef(original.oid),original.prosrc,revised);
  IF NOT EXISTS (SELECT FROM pg_proc p WHERE p.oid=original.oid AND p.prosrc=revised
    AND to_jsonb(p)-'prosrc'=to_jsonb(original)-'prosrc')
  THEN RAISE EXCEPTION '0295 artifact coordinator metadata changed'; END IF;

  SELECT * INTO STRICT original FROM pg_proc WHERE oid='app_private.purge_due_personal_workspace_v1(uuid,uuid)'::regprocedure;
  IF length(original.prosrc)-length(replace(original.prosrc,combined_hook,''))<>length(combined_hook)
    OR length(original.prosrc)-length(replace(original.prosrc,artifact_hook,''))<>length(artifact_hook)
  THEN RAISE EXCEPTION '0295 existing combined/artifact hook drift'; END IF;
  revised:=replace(original.prosrc,combined_hook,'');
  EXECUTE replace(pg_get_functiondef(original.oid),original.prosrc,revised);
  IF NOT EXISTS (SELECT FROM pg_proc p WHERE p.oid=original.oid AND p.prosrc=revised
    AND to_jsonb(p)-'prosrc'=to_jsonb(original)-'prosrc')
  THEN RAISE EXCEPTION '0295 final hook metadata changed'; END IF;
END
$compose$;

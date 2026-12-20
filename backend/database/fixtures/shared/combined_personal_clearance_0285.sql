-- The whole personal root must be accounted for before either candidate can
-- remove private artifacts. Classify only by original end-operation identity;
-- each candidate still validates every appropriate fact and receipt source.
CREATE FUNCTION pg_temp.clear_combined_personal_0285(actor uuid,workspaces uuid[],projects uuid[]) RETURNS void
LANGUAGE plpgsql AS $candidate$
DECLARE targets uuid[]; generations uuid[]; terminal uuid[]; confirmed uuid[]; remaining uuid[];
BEGIN
  targets:=ARRAY(SELECT promotion_target_id FROM app_data.promotion_targets WHERE workspace_id=ANY(workspaces));
  generations:=ARRAY(SELECT DISTINCT r.generation_id FROM generation_refs_0280 r
    WHERE r.generation_id IS NOT NULL AND (r.actor_id=actor OR r.workspace_id=ANY(workspaces)
      OR r.project_id=ANY(projects) OR r.target_id=ANY(targets)) ORDER BY r.generation_id);
  terminal:=ARRAY(SELECT generation_id FROM app_private.personal_target_merge_end_events_v1
    WHERE generation_id=ANY(generations) AND operation='personal_target_known_source_merge_expire' ORDER BY generation_id);
  confirmed:=ARRAY(SELECT generation_id FROM app_private.personal_target_merge_end_events_v1
    WHERE generation_id=ANY(generations) AND operation='personal_target_known_source_merge_end' ORDER BY generation_id);
  IF cardinality(generations)<>cardinality(terminal)+cardinality(confirmed)
    OR EXISTS (SELECT FROM generation_refs_0280 r WHERE r.generation_id=ANY(generations)
      AND ((r.actor_id IS NOT NULL AND r.actor_id<>actor) OR (r.workspace_id IS NOT NULL AND NOT r.workspace_id=ANY(workspaces))
        OR (r.project_id IS NOT NULL AND NOT r.project_id=ANY(projects)) OR (r.target_id IS NOT NULL AND NOT r.target_id=ANY(targets))))
    OR EXISTS (SELECT FROM app_private.personal_target_merge_generation_members_v1 m
        WHERE m.generation_id=ANY(generations)
        GROUP BY m.promotion_target_id HAVING count(DISTINCT m.generation_id)>1)
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_audit_events e
      WHERE (e.actor_app_user_id=actor OR e.workspace_id=ANY(workspaces))
        AND (e.actor_app_user_id<>actor OR NOT e.workspace_id=ANY(workspaces)))
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0285 incomplete, overlapping or foreign combined roots'; END IF;

  -- Keep the single-family candidates fully scoped when no mixture exists.
  IF cardinality(confirmed)=0 THEN
    PERFORM pg_temp.clear_terminal_merge_0280(actor,workspaces,projects);
    RETURN;
  END IF;
  PERFORM pg_temp.clear_confirmed_split_0283(actor,workspaces,projects,terminal);
  IF cardinality(terminal)=0 THEN RETURN; END IF;

  -- No terminal generation may disappear as a side effect of the first
  -- clearance; its complete scope must still reach the terminal validator.
  remaining:=ARRAY(SELECT DISTINCT r.generation_id FROM generation_refs_0280 r
    WHERE r.generation_id IS NOT NULL AND (r.actor_id=actor OR r.workspace_id=ANY(workspaces)
      OR r.project_id=ANY(projects) OR r.target_id=ANY(targets)) ORDER BY r.generation_id);
  IF remaining IS DISTINCT FROM terminal
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0285 split clearance altered deferred terminal scope'; END IF;
  PERFORM pg_temp.clear_terminal_merge_0280(actor,workspaces,projects);
END
$candidate$;

-- Install one local hook after the actual account/workspace/merge fences.
DO $hook$
DECLARE original pg_proc%ROWTYPE; revised text;
  anchor constant text:=$anchor$  IF EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=ANY(workspace_ids)
      AND created_by_app_user_id<>trusted_app_user_id)$anchor$;
BEGIN
  SELECT * INTO STRICT original FROM pg_proc WHERE oid='app_private.purge_due_personal_workspace_v1(uuid,uuid)'::regprocedure;
  IF length(original.prosrc)-length(replace(original.prosrc,anchor,''))<>length(anchor)
  THEN RAISE EXCEPTION '0285 workspace hook changed'; END IF;
  revised:=replace(original.prosrc,anchor,'  PERFORM pg_temp.clear_combined_personal_0285(trusted_app_user_id,workspace_ids,project_ids);'||E'\n'||anchor);
  EXECUTE replace(pg_get_functiondef(original.oid),original.prosrc,revised);
  IF NOT EXISTS (SELECT FROM pg_proc p WHERE p.oid=original.oid AND p.prosrc=revised
    AND to_jsonb(p)-'prosrc'=to_jsonb(original)-'prosrc')
  THEN RAISE EXCEPTION '0285 workspace metadata changed'; END IF;
END
$hook$;

CREATE TEMP TABLE shared_artifact_0287 AS SELECT * FROM artifact_rows_0278 WITH NO DATA;
CREATE FUNCTION pg_temp.clear_artifact_merge_0287(actor uuid,workspaces uuid[],projects uuid[],deadline timestamptz)
RETURNS void LANGUAGE plpgsql AS $clear$
BEGIN
  PERFORM pg_temp.validate_artifacts_0278(actor,workspaces,projects,deadline);
  -- The pair audit stores no preview ID or target ID. Match its original
  -- shared dimensions as a multiset, allowing older audits whose expired
  -- receipt has already been removed. Existing 0280 validates activations.
  IF EXISTS (
    SELECT FROM (
      SELECT r.actor_app_user_id,r.workspace_id,r.previewed_at_utc,
        r.phone_match::int+r.email_match::int AS signals,count(*) AS receipt_count
      FROM app_private.personal_target_pair_preview_receipts r
      WHERE r.actor_app_user_id=actor AND r.workspace_id=ANY(workspaces)
      GROUP BY r.actor_app_user_id,r.workspace_id,r.previewed_at_utc,signals
    ) p WHERE p.receipt_count>(
      SELECT count(*) FROM app_private.personal_target_pair_preview_audit_events e
      WHERE e.actor_app_user_id=p.actor_app_user_id AND e.workspace_id=p.workspace_id
        AND e.occurred_at_utc=p.previewed_at_utc AND e.match_signal_count=p.signals))
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0287 inconsistent pair audit evidence'; END IF;
  INSERT INTO shared_artifact_0287 SELECT * FROM artifact_rows_0278 WHERE actor_id=actor AND workspace_id=ANY(workspaces);
  PERFORM pg_temp.clear_terminal_merge_0280(actor,workspaces,projects);
  -- 0280 consumed the complete pair receipt/audit scope; all other
  -- artifacts retain their original rows and versions before 0278 runs.
  IF EXISTS (
    (SELECT * FROM shared_artifact_0287 WHERE kind NOT IN ('pair_receipt','pair_audit')
      EXCEPT ALL SELECT * FROM artifact_rows_0278 WHERE actor_id=actor AND workspace_id=ANY(workspaces))
    UNION ALL
    (SELECT * FROM artifact_rows_0278 WHERE actor_id=actor AND workspace_id=ANY(workspaces)
      EXCEPT ALL SELECT * FROM shared_artifact_0287 WHERE kind NOT IN ('pair_receipt','pair_audit')))
  THEN RAISE EXCEPTION '0287 shared pair removed incompletely or wrong artifact changed'; END IF;
  PERFORM pg_temp.clear_artifacts_0278(actor,workspaces,projects,deadline);
  DELETE FROM shared_artifact_0287;
END
$clear$;

DO $hook$
DECLARE original pg_proc%ROWTYPE; revised text;
  anchor constant text:=$anchor$  IF EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=ANY(workspace_ids)
      AND created_by_app_user_id<>trusted_app_user_id)$anchor$;
BEGIN
  SELECT * INTO STRICT original FROM pg_proc WHERE oid='app_private.purge_due_personal_workspace_v1(uuid,uuid)'::regprocedure;
  IF length(original.prosrc)-length(replace(original.prosrc,anchor,''))<>length(anchor)
  THEN RAISE EXCEPTION '0287 workspace hook drift'; END IF;
  revised:=replace(original.prosrc,anchor,
    '  PERFORM pg_temp.clear_artifact_merge_0287(trusted_app_user_id,workspace_ids,project_ids,deadline);'||E'\n'||anchor);
  EXECUTE replace(pg_get_functiondef(original.oid),original.prosrc,revised);
  IF NOT EXISTS (SELECT FROM pg_proc p WHERE p.oid=original.oid AND p.prosrc=revised
    AND to_jsonb(p)-'prosrc'=to_jsonb(original)-'prosrc')
  THEN RAISE EXCEPTION '0287 workspace metadata drift'; END IF;
END
$hook$;

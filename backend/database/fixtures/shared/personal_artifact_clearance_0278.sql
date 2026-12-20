\if :{?combined_artifact_merge_0287}
\else
-- Establish the current boundary before changing the lab's routines.
CREATE TEMP TABLE artifact_before_0278 AS TABLE artifact_rows_0278;
DO $baseline$
DECLARE a record; b record; saved jsonb:=(SELECT state FROM facts_before_0278);
BEGIN
  SELECT * INTO STRICT a FROM scope_0278 WHERE label='due';
  SELECT * INTO STRICT b FROM scope_0278 WHERE label='control';
  IF (SELECT count(*) FROM artifact_rows_0278 WHERE actor_id=a.app_user_id)<>14
    OR (SELECT count(*) FROM artifact_rows_0278 WHERE actor_id=b.app_user_id)<>14
    OR EXISTS (SELECT FROM artifact_rows_0278 WHERE actor_id IN (a.app_user_id,b.app_user_id) AND valid_source IS NOT TRUE)
    OR (SELECT count(*) FROM app_private.personal_target_csv_import_request_claims c
      JOIN stale_import_0278 i USING(preview_id,request_id)
      JOIN app_private.personal_target_csv_import_previews v USING(preview_id)
      WHERE c.rows_fingerprint<>v.rows_fingerprint AND c.outcome='stale_preview' AND c.created_count=0)<>2
  THEN RAISE EXCEPTION '0278 actual seed is incomplete or misattributed'; END IF;
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0278 existing expiry ignored private artifact dependencies';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'personal workspace dependencies remain' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0278 existing expiry changed data on refusal'; END IF;
END
$baseline$;

-- The existing 0113 cleanup removes expired pair receipts globally. It
-- neither removes pair audit events nor prepares the other dependencies.
SAVEPOINT cleanup_only_0278;
DO $cleanup$
DECLARE a record; b record; saved jsonb; removed integer;
BEGIN
  SELECT * INTO STRICT a FROM scope_0278 WHERE label='due';
  SELECT * INTO STRICT b FROM scope_0278 WHERE label='control';
  removed:=app_private.cleanup_personal_target_pair_preview_receipts_v1();
  IF removed<1
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_receipts WHERE actor_app_user_id=a.app_user_id)
    OR NOT EXISTS (SELECT FROM app_private.personal_target_pair_preview_receipts WHERE actor_app_user_id=b.app_user_id)
    OR (SELECT count(*) FROM app_private.personal_target_pair_preview_audit_events WHERE actor_app_user_id IN (a.app_user_id,b.app_user_id))<>2
  THEN RAISE EXCEPTION '0278 pair cleanup did not preserve the audit and live receipt'; END IF;
  saved:=pg_temp.fixture_database_state();
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0278 cleanup alone allowed expiry';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'personal workspace dependencies remain' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0278 cleanup-only refusal changed rows'; END IF;
END
$cleanup$;
ROLLBACK TO cleanup_only_0278;

SAVEPOINT candidate_0278;
\endif
CREATE TEMP TABLE clearance_keys_0278(relation_id oid,row_key jsonb,document jsonb NOT NULL,
  PRIMARY KEY(relation_id,row_key)) ON COMMIT DROP;

-- Temporarily admit an exact, single-use DELETE proof only for the six
-- immutable artifact relations. All original UPDATE and other DELETE
-- branches remain in effect, including the actual 0224 target purge.
DO $guards$
DECLARE routine regprocedure; original pg_proc%ROWTYPE; revised text; anchor constant text:=E'\nBEGIN\n';
  branch constant text:=$branch$
  IF TG_OP='DELETE' AND TG_RELID IN (
    'app_private.personal_target_csv_import_previews'::regclass,
    'app_private.personal_target_csv_import_request_claims'::regclass,
    'app_private.personal_target_csv_import_audit_events'::regclass,
    'app_private.personal_target_pii_export_events'::regclass,
    'app_private.personal_target_pair_preview_audit_events'::regclass,
    'app_private.personal_target_assignment_end_events_v1'::regclass
  ) THEN
    DELETE FROM pg_temp.clearance_keys_0278 k
    WHERE k.relation_id=TG_RELID AND k.document=to_jsonb(OLD);
    IF FOUND THEN RETURN OLD; END IF;
  END IF;
$branch$;
BEGIN
  FOREACH routine IN ARRAY ARRAY[
    'app_private.reject_personal_target_csv_import_mutation_v1()'::regprocedure,
    'app_private.reject_personal_target_pii_export_mutation_v1()'::regprocedure,
    'app_data.reject_promotion_target_audit_mutation()'::regprocedure
  ] LOOP
    SELECT * INTO STRICT original FROM pg_proc WHERE oid=routine;
    IF length(original.prosrc)-length(replace(original.prosrc,anchor,''))<>length(anchor)
    THEN RAISE EXCEPTION '0278 immutable guard drift: %',routine; END IF;
    revised:=replace(original.prosrc,anchor,anchor||branch);
    EXECUTE replace(pg_get_functiondef(original.oid),original.prosrc,revised);
    IF NOT EXISTS (SELECT FROM pg_proc p WHERE p.oid=routine
      AND p.prosrc=revised AND to_jsonb(p)-'prosrc'=to_jsonb(original)-'prosrc')
    THEN RAISE EXCEPTION '0278 guard metadata drift: %',routine; END IF;
  END LOOP;
END
$guards$;

CREATE FUNCTION pg_temp.validate_artifacts_0278(actor uuid,workspaces uuid[],projects uuid[],deadline timestamptz)
RETURNS void LANGUAGE plpgsql AS $clear$
BEGIN
  -- Both ends of the source must agree. A damaged row attached through
  -- another workspace, project, preview, claim, target or assignment must
  -- fail the entire preflight, even when its own actor is different.
  IF EXISTS (SELECT FROM artifact_rows_0278 r
    WHERE (r.actor_id=actor OR actor=ANY(r.related_actors) OR r.workspace_id=ANY(workspaces)
      OR r.related_workspaces&&workspaces OR r.project_id=ANY(projects))
    AND (r.actor_id IS DISTINCT FROM actor OR NOT r.workspace_id=ANY(workspaces)
      OR (r.project_id IS NOT NULL AND NOT r.project_id=ANY(projects)) OR r.valid_source IS NOT TRUE
      OR (r.kind IN ('csv_preview','pair_receipt') AND (r.document->>'expires_at_utc')::timestamptz>deadline)))
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0278 inconsistent or unexpired personal artifact'; END IF;

END
$clear$;

CREATE FUNCTION pg_temp.clear_artifacts_0278(actor uuid,workspaces uuid[],projects uuid[],deadline timestamptz)
RETURNS void LANGUAGE plpgsql AS $clear$
DECLARE artifact regclass; expected integer; actual integer;
BEGIN
  PERFORM pg_temp.validate_artifacts_0278(actor,workspaces,projects,deadline);

  INSERT INTO clearance_keys_0278
  SELECT relation_id,row_key,document FROM artifact_rows_0278
  WHERE actor_id=actor AND workspace_id=ANY(workspaces);

  -- 0113 permits DELETE of expired pair previews. A global background
  -- batch can also touch other expired receipts; this candidate uses only
  -- the due account's already checked rows.
  DELETE FROM app_private.personal_target_pair_preview_receipts t
  USING clearance_keys_0278 k WHERE k.relation_id=t.tableoid AND to_jsonb(t)=k.document;
  GET DIAGNOSTICS actual=ROW_COUNT;
  DELETE FROM clearance_keys_0278 WHERE relation_id='app_private.personal_target_pair_preview_receipts'::regclass;
  GET DIAGNOSTICS expected=ROW_COUNT;
  IF actual<>expected THEN RAISE EXCEPTION '0278 incomplete pair receipt clearance'; END IF;

  FOREACH artifact IN ARRAY ARRAY[
    'app_private.personal_target_csv_import_audit_events'::regclass,
    'app_private.personal_target_csv_import_request_claims'::regclass,
    'app_private.personal_target_csv_import_previews'::regclass,
    'app_private.personal_target_pair_preview_audit_events'::regclass,
    'app_private.personal_target_assignment_end_events_v1'::regclass,
    'app_private.personal_target_pii_export_events'::regclass
  ] LOOP
    SELECT count(*) INTO expected FROM clearance_keys_0278 WHERE relation_id=artifact;
    EXECUTE format('DELETE FROM %s t USING pg_temp.clearance_keys_0278 k WHERE k.relation_id=t.tableoid AND k.document=to_jsonb(t)',artifact);
    GET DIAGNOSTICS actual=ROW_COUNT;
    IF actual<>expected THEN RAISE EXCEPTION '0278 incomplete clearance of %',artifact; END IF;
  END LOOP;
  IF EXISTS (TABLE clearance_keys_0278) OR EXISTS (SELECT FROM artifact_rows_0278 r
    WHERE r.actor_id=actor OR actor=ANY(r.related_actors) OR r.workspace_id=ANY(workspaces)
      OR r.related_workspaces&&workspaces OR r.project_id=ANY(projects))
  THEN RAISE EXCEPTION '0278 residual personal artifact or clearance proof'; END IF;
END
$clear$;

\if :{?combined_artifact_merge_0287}
\else
-- Insert the lab-only candidate at the existing due-cycle, workspace,
-- project and merge-fence lock boundary. 0227 keeps its real request and
-- organization lock order and actual purge/completion checks.
DO $hook$
DECLARE original pg_proc%ROWTYPE; revised text;
  anchor constant text:=$anchor$  IF EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=ANY(workspace_ids)
      AND created_by_app_user_id<>trusted_app_user_id)$anchor$;
BEGIN
  SELECT * INTO STRICT original FROM pg_proc WHERE oid='app_private.purge_due_personal_workspace_v1(uuid,uuid)'::regprocedure;
  IF length(original.prosrc)-length(replace(original.prosrc,anchor,''))<>length(anchor)
  THEN RAISE EXCEPTION '0278 workspace hook drift'; END IF;
  revised:=replace(original.prosrc,anchor,
    '  PERFORM pg_temp.clear_artifacts_0278(trusted_app_user_id,workspace_ids,project_ids,deadline);'||E'\n'||anchor);
  EXECUTE replace(pg_get_functiondef(original.oid),original.prosrc,revised);
  IF NOT EXISTS (SELECT FROM pg_proc p WHERE p.oid=original.oid
    AND p.prosrc=revised AND to_jsonb(p)-'prosrc'=to_jsonb(original)-'prosrc')
  THEN RAISE EXCEPTION '0278 workspace metadata drift'; END IF;
END
$hook$;
\endif

-- Faults are injected into synthetic rows only, then each subtransaction
-- must restore all business data. The candidate is called with triggers on.
DO $preflight$
DECLARE a record; b record; issue text; saved jsonb:=(SELECT state FROM facts_before_0278);
BEGIN
  SELECT * INTO STRICT a FROM scope_0278 WHERE label='due';
  SELECT * INTO STRICT b FROM scope_0278 WHERE label='control';
  FOREACH issue IN ARRAY ARRAY['preview project','claim workspace','claim target','confirm audit',
    'foreign export actor','pair assignment','assignment end actor','unexpired preview'] LOOP
    BEGIN
      SET LOCAL session_replication_role=replica;
      CASE issue
        WHEN 'preview project' THEN
          UPDATE app_private.personal_target_csv_import_previews SET project_id=b.project_id
          WHERE preview_id=(SELECT preview_id FROM abandoned_0278 WHERE label='due');
        WHEN 'claim workspace' THEN
          UPDATE app_private.personal_target_csv_import_request_claims SET workspace_id=b.workspace_id
          WHERE preview_id=(SELECT preview_id FROM import_0278 WHERE label='due');
        WHEN 'claim target' THEN
          UPDATE app_private.personal_target_csv_import_request_claims SET created_targets=jsonb_set(created_targets,'{0,target_id}',
            (SELECT created_targets->0->'target_id' FROM import_0278 WHERE label='control'))
          WHERE preview_id=(SELECT preview_id FROM import_0278 WHERE label='due');
        WHEN 'confirm audit' THEN
          UPDATE app_private.personal_target_csv_import_audit_events SET request_id=gen_random_uuid()
          WHERE preview_id=(SELECT preview_id FROM import_0278 WHERE label='due') AND phase='confirm';
        WHEN 'foreign export actor' THEN
          UPDATE app_private.personal_target_pii_export_events SET actor_app_user_id=a.app_user_id
          WHERE export_event_id=(SELECT event_id FROM exports_0278 WHERE label='control');
        WHEN 'pair assignment' THEN
          UPDATE app_private.personal_target_pair_preview_receipts SET first_assignment_id=(SELECT assignment_id FROM ended_0278 WHERE label='control')
          WHERE preview_id=(SELECT preview_id FROM pair_0278 WHERE label='due');
        WHEN 'assignment end actor' THEN
          UPDATE app_private.personal_target_assignment_end_events_v1 SET actor_app_user_id=b.app_user_id
          WHERE assignment_id=(SELECT assignment_id FROM ended_0278 WHERE label='due');
        WHEN 'unexpired preview' THEN
          UPDATE app_private.personal_target_csv_import_previews SET previewed_at_utc=now(),expires_at_utc=now()+interval '15 minutes'
          WHERE preview_id=(SELECT preview_id FROM abandoned_0278 WHERE label='due');
          UPDATE app_private.personal_target_csv_import_audit_events SET occurred_at_utc=now()
          WHERE preview_id=(SELECT preview_id FROM abandoned_0278 WHERE label='due');
      END CASE;
      SET LOCAL session_replication_role=origin;
      PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
      RAISE EXCEPTION '0278 accepted %',issue;
    EXCEPTION WHEN SQLSTATE '55000' THEN
      IF SQLERRM<>'0278 inconsistent or unexpired personal artifact' THEN RAISE; END IF;
    END;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR EXISTS(TABLE clearance_keys_0278)
    THEN RAISE EXCEPTION '0278 refusal of % left partial state',issue; END IF;
  END LOOP;
  BEGIN
    UPDATE app_private.personal_target_csv_import_previews SET row_count=0 WHERE actor_app_user_id=b.app_user_id;
    RAISE EXCEPTION '0278 candidate allowed an ordinary update';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'personal target CSV import records are immutable' THEN RAISE; END IF;
  END;
  BEGIN
    DELETE FROM app_private.personal_target_pii_export_events WHERE actor_app_user_id=b.app_user_id;
    RAISE EXCEPTION '0278 candidate allowed a DELETE without a proof';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'personal target PII export events are immutable' THEN RAISE; END IF;
  END;
  BEGIN
    DELETE FROM app_private.personal_target_assignment_end_events_v1 WHERE actor_app_user_id=a.app_user_id;
    RAISE EXCEPTION '0278 candidate allowed a due actor DELETE without a proof';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'promotion target audit is append-only' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR EXISTS(TABLE clearance_keys_0278)
  THEN RAISE EXCEPTION '0278 unapproved immutability operations changed state'; END IF;
END
$preflight$;

-- Test an independent expired pair which the global 0113 batch would
-- otherwise select. Account clearance must remain scoped to the due owner.
SAVEPOINT independent_pair_0278;
SET LOCAL session_replication_role=replica;
SELECT pg_temp.age_artifacts_0278(app_user_id,workspace_id,interval '1 hour') FROM scope_0278 WHERE label='control';
SET LOCAL session_replication_role=origin;
DO $independent$
DECLARE a record; b record; saved jsonb; removed integer;
BEGIN
  SELECT * INTO STRICT a FROM scope_0278 WHERE label='due';
  SELECT * INTO STRICT b FROM scope_0278 WHERE label='control';
  SELECT document INTO STRICT saved FROM artifact_rows_0278 WHERE kind='pair_receipt'
    AND actor_id=b.app_user_id AND (document->>'expires_at_utc')::timestamptz<now() AND valid_source IS TRUE;
  PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  IF NOT EXISTS (SELECT FROM artifact_rows_0278 WHERE kind='pair_receipt' AND actor_id=b.app_user_id AND document=saved)
    OR EXISTS (SELECT FROM artifact_rows_0278 WHERE actor_id=a.app_user_id)
    OR EXISTS(TABLE clearance_keys_0278)
  THEN RAISE EXCEPTION '0278 due account clearance changed the unrelated expired receipt'; END IF;
  removed:=app_private.cleanup_personal_target_pair_preview_receipts_v1();
  IF removed<1
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_receipts WHERE actor_app_user_id=b.app_user_id)
  THEN RAISE EXCEPTION '0278 independent expired receipt was not eligible for the global cleanup'; END IF;
END
$independent$;
ROLLBACK TO independent_pair_0278;

-- Fail the real workspace DELETE after the candidate cleared the artifacts,
-- and after 0224 removed the targets. All earlier changes must roll back.
SAVEPOINT late_failure_0278;
CREATE FUNCTION pg_temp.fail_workspace_0278() RETURNS trigger LANGUAGE plpgsql AS $fault$
BEGIN
  IF OLD.workspace_id=(SELECT workspace_id FROM scope_0278 WHERE label='due') THEN
    IF EXISTS (SELECT FROM artifact_rows_0278 r JOIN scope_0278 s ON s.app_user_id=r.actor_id WHERE s.label='due')
      OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=OLD.workspace_id)
      OR EXISTS(TABLE clearance_keys_0278)
    THEN RAISE EXCEPTION '0278 late fault reached the workspace too early'; END IF;
    RAISE EXCEPTION USING ERRCODE='P0278',MESSAGE='0278 simulated final workspace failure';
  END IF;
  RETURN OLD;
END
$fault$;
CREATE TRIGGER fail_workspace_0278 BEFORE DELETE ON app_data.workspaces FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_workspace_0278();
DO $atomic$
BEGIN
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,cycle) FROM scope_0278 WHERE label='due';
    RAISE EXCEPTION '0278 missed the late workspace fault';
  EXCEPTION WHEN SQLSTATE 'P0278' THEN NULL; END;
  IF (SELECT state FROM facts_before_0278) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS(TABLE clearance_keys_0278)
  THEN RAISE EXCEPTION '0278 partial artifact or business clearance after fault'; END IF;
END
$atomic$;
ROLLBACK TO late_failure_0278;

CREATE TEMP VIEW control_state_0278 AS
WITH control AS (SELECT * FROM scope_0278 WHERE label='control'),
targets AS (SELECT t.* FROM app_data.promotion_targets t JOIN control c USING(workspace_id)),
documents(kind,document) AS (
  SELECT 'account',to_jsonb(t) FROM app_data.app_users t JOIN control c USING(app_user_id)
  UNION ALL SELECT 'identity',to_jsonb(t) FROM app_data.external_identities t JOIN control c USING(app_user_id)
  UNION ALL SELECT 'workspace',to_jsonb(t) FROM app_data.workspaces t JOIN control c USING(workspace_id)
  UNION ALL SELECT 'project',to_jsonb(t) FROM app_data.projects t JOIN control c USING(workspace_id)
  UNION ALL SELECT 'current_project',to_jsonb(t) FROM app_data.user_current_projects t JOIN control c USING(app_user_id)
  UNION ALL SELECT 'target',to_jsonb(t) FROM targets t
  UNION ALL SELECT 'assignment',to_jsonb(t) FROM app_data.promotion_target_assignments t JOIN targets USING(promotion_target_id)
  UNION ALL SELECT 'access',to_jsonb(t) FROM app_data.promotion_target_access_events t JOIN control c USING(workspace_id)
  UNION ALL SELECT 'artifact',to_jsonb(r) FROM artifact_rows_0278 r JOIN control c ON c.app_user_id=r.actor_id
)
SELECT jsonb_agg(to_jsonb(d) ORDER BY kind,document::text) AS state FROM documents d;

CREATE TEMP VIEW completion_0278 AS
SELECT to_jsonb(w) AS workspace,to_jsonb(m) AS membership,to_jsonb(g) AS governance,
  ARRAY[w.ctid,m.ctid,g.ctid] AS versions
FROM scope_0278 s JOIN app_private.personal_workspace_purge_completions_v1 w ON w.deletion_request_id=s.cycle
JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id)
WHERE s.label='due';

DO $success$
DECLARE a record; b record; request record; outcome record; completed record; replay record; saved jsonb;
  independent jsonb:=(SELECT state FROM control_state_0278); receipt jsonb; control_end timestamptz;
BEGIN
  SELECT * INTO STRICT a FROM scope_0278 WHERE label='due';
  SELECT * INTO STRICT b FROM scope_0278 WHERE label='control';
  SELECT * INTO STRICT request FROM import_0278 WHERE label='due';
  BEGIN
    PERFORM app_data.confirm_personal_target_csv_import_v1(
      'https://synthetic-0278.example.test',a.subject,a.project_id,request.preview_id,
      request.request_id,request.requested_rows,request.actions);
    RAISE EXCEPTION '0278 expired owner replay remained available';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  IF (SELECT state FROM facts_before_0278) IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0278 denied original replay changed rows'; END IF;

  SELECT * INTO STRICT completed FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  IF completed.deletion_request_id IS DISTINCT FROM a.cycle OR completed.workspace_purged_at_utc IS NULL
    OR completed.memberships_ended_at_utc IS NULL OR EXISTS(TABLE clearance_keys_0278)
    OR EXISTS (SELECT FROM artifact_rows_0278 WHERE actor_id=a.app_user_id OR a.app_user_id=ANY(related_actors)
      OR workspace_id=a.workspace_id OR a.workspace_id=ANY(related_workspaces))
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.projects WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.promotion_target_assignments WHERE app_user_id=a.app_user_id)
    OR EXISTS (SELECT * FROM artifact_before_0278 WHERE actor_id IS DISTINCT FROM a.app_user_id
      EXCEPT TABLE artifact_rows_0278)
    OR EXISTS (TABLE artifact_rows_0278 EXCEPT SELECT * FROM artifact_before_0278 WHERE actor_id IS DISTINCT FROM a.app_user_id)
    OR independent IS DISTINCT FROM (SELECT state FROM control_state_0278)
  THEN RAISE EXCEPTION '0278 wrong cleared scope, completion or independent history'; END IF;

  saved:=pg_temp.fixture_database_state();
  SELECT to_jsonb(c) INTO STRICT receipt FROM completion_0278 c;
  SELECT * INTO STRICT replay FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  IF completed IS DISTINCT FROM replay OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR receipt IS DISTINCT FROM (SELECT to_jsonb(c) FROM completion_0278 c) OR EXISTS(TABLE clearance_keys_0278)
  THEN RAISE EXCEPTION '0278 expiry replay changed data or completion rows'; END IF;

  -- The same request identifiers belong to two distinct actors. Both the
  -- continuing successful result and the stale result must still replay.
  SELECT * INTO STRICT request FROM import_0278 WHERE label='control';
  SELECT * INTO STRICT outcome FROM app_data.confirm_personal_target_csv_import_v1(
    'https://synthetic-0278.example.test',b.subject,b.project_id,request.preview_id,
    request.request_id,request.requested_rows,request.actions);
  IF outcome.outcome IS DISTINCT FROM 'confirmed' OR outcome.created_targets IS DISTINCT FROM request.created_targets
    OR outcome.created_count<>2 THEN RAISE EXCEPTION '0278 changed the independent confirmed receipt'; END IF;
  SELECT * INTO STRICT request FROM stale_import_0278 WHERE label='control';
  SELECT * INTO STRICT outcome FROM app_data.confirm_personal_target_csv_import_v1(
    'https://synthetic-0278.example.test',b.subject,b.project_id,request.preview_id,
    request.request_id,request.requested_rows,request.actions);
  IF outcome.outcome IS DISTINCT FROM 'stale_preview' OR outcome.created_targets IS DISTINCT FROM '[]'::jsonb
    OR outcome.created_count<>0 THEN RAISE EXCEPTION '0278 changed the independent stale receipt'; END IF;
  SELECT ended_at INTO STRICT control_end FROM ended_0278 WHERE label='control';
  IF app_data.end_personal_target_assignment_v1(b.app_user_id,b.workspace_id,b.project_id,
      (SELECT assignment_id FROM ended_0278 WHERE label='control')) IS DISTINCT FROM control_end
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state() OR independent IS DISTINCT FROM (SELECT state FROM control_state_0278)
  THEN RAISE EXCEPTION '0278 independent private replays changed facts'; END IF;

  IF (SELECT jsonb_object_agg(table_name,reference_count) FROM pg_temp.direct_account_fk_counts_0254(a.app_user_id))
     IS DISTINCT FROM '{"external_identities":1}'::jsonb
  THEN RAISE EXCEPTION '0278 unexpected direct account foreign keys remain'; END IF;
  DELETE FROM app_data.external_identities WHERE app_user_id=a.app_user_id;
  DELETE FROM app_data.app_users WHERE app_user_id=a.app_user_id;
  IF NOT FOUND OR receipt IS DISTINCT FROM (SELECT to_jsonb(c) FROM completion_0278 c)
    OR independent IS DISTINCT FROM (SELECT state FROM control_state_0278)
  THEN RAISE EXCEPTION '0278 account row or independent completion state changed incorrectly'; END IF;
END
$success$;

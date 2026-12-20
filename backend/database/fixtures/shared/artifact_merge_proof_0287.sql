CREATE TEMP TABLE artifact_before_0287 AS TABLE artifact_rows_0278;
CREATE FUNCTION pg_temp.independent_artifacts_0287() RETURNS jsonb LANGUAGE sql AS $state$
WITH ids(id) AS (
  SELECT app_user_id::text FROM scope_0287 WHERE label='control'
  UNION SELECT workspace_id::text FROM scope_0287 WHERE label='control'
  UNION SELECT project_id::text FROM scope_0287 WHERE label='control'
  UNION SELECT generation_id::text FROM merges_0287 WHERE label='control'
  UNION SELECT first_target::text FROM merges_0287 WHERE label='control'
  UNION SELECT second_target::text FROM merges_0287 WHERE label='control'
  UNION SELECT preview_id::text FROM pair_0287 WHERE label='control'
  UNION SELECT preview_id::text FROM import_0287 WHERE label='control'
  UNION SELECT preview_id::text FROM stale_import_0287 WHERE label='control'
  UNION SELECT preview_id::text FROM abandoned_0287 WHERE label='control'
)
SELECT jsonb_object_agg(table_name,coalesce((
  SELECT jsonb_agg(document ORDER BY document::text) FROM jsonb_array_elements(contents) document
  WHERE EXISTS(SELECT FROM ids WHERE position(to_jsonb(ids.id)::text IN document::text)>0)
),'[]'::jsonb))
FROM jsonb_each(pg_temp.fixture_database_state()) AS inventory(table_name,contents)
$state$;

DO $reject$
DECLARE a record; b record; issue text; expected text; saved jsonb:=(SELECT state FROM facts_before_0287); corrupt jsonb;
BEGIN
  SELECT * INTO STRICT a FROM scope_0287 WHERE label='due';
  SELECT * INTO STRICT b FROM scope_0287 WHERE label='control';
  FOREACH issue IN ARRAY ARRAY['actor','project','target','unexpired','pair audit'] LOOP
    BEGIN
      SET LOCAL session_replication_role=replica;
      expected:='0278 inconsistent or unexpired personal artifact';
      CASE issue
        WHEN 'actor' THEN
          UPDATE app_private.personal_target_pair_preview_audit_events SET actor_app_user_id=b.app_user_id
          WHERE workspace_id=a.workspace_id;
        WHEN 'pair audit' THEN
          expected:='0287 inconsistent pair audit evidence';
          UPDATE app_private.personal_target_pair_preview_audit_events SET occurred_at_utc=occurred_at_utc+interval '1 second'
          WHERE workspace_id=a.workspace_id;
        WHEN 'project' THEN
          UPDATE app_private.personal_target_csv_import_previews SET project_id=b.project_id
          WHERE preview_id=(SELECT preview_id FROM abandoned_0287 WHERE label='due');
        WHEN 'target' THEN
          UPDATE app_private.personal_target_csv_import_request_claims SET created_targets=jsonb_set(created_targets,
            '{0,target_id}',to_jsonb((SELECT first_target FROM merges_0287 WHERE label='control')))
          WHERE preview_id=(SELECT preview_id FROM import_0287 WHERE label='due');
        WHEN 'unexpired' THEN
          UPDATE app_private.personal_target_csv_import_previews
          SET previewed_at_utc=now(),expires_at_utc=now()+interval '15 minutes'
          WHERE preview_id=(SELECT preview_id FROM abandoned_0287 WHERE label='due');
          UPDATE app_private.personal_target_csv_import_audit_events SET occurred_at_utc=now()
          WHERE preview_id=(SELECT preview_id FROM abandoned_0287 WHERE label='due') AND phase='preview';
      END CASE;
      IF NOT FOUND THEN RAISE EXCEPTION '0287 missing corrupted sample: %',issue; END IF;
      SET LOCAL session_replication_role=origin;
      corrupt:=pg_temp.fixture_database_state();
      BEGIN
        PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
        RAISE EXCEPTION '0287 accepted invalid joint source: %',issue;
      EXCEPTION WHEN SQLSTATE '55000' THEN
        IF SQLERRM<>expected THEN RAISE; END IF;
      END;
      IF corrupt IS DISTINCT FROM pg_temp.fixture_database_state() THEN
        RAISE EXCEPTION '0287 rejection changed rows: %',issue;
      END IF;
      RAISE EXCEPTION USING ERRCODE='P0287',MESSAGE='restore synthetic source';
    EXCEPTION WHEN SQLSTATE 'P0287' THEN NULL; END;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
      OR EXISTS(TABLE shared_artifact_0287) OR EXISTS(TABLE clearance_keys_0278) OR EXISTS(TABLE merge_clearance_keys_0280)
    THEN RAISE EXCEPTION '0287 rollback of invalid source incomplete: %',issue; END IF;
  END LOOP;
END
$reject$;

SAVEPOINT late_failure_0287;
CREATE FUNCTION pg_temp.fail_workspace_0287() RETURNS trigger LANGUAGE plpgsql AS $fault$
BEGIN
  IF OLD.workspace_id=(SELECT workspace_id FROM scope_0287 WHERE label='due') THEN
    IF EXISTS (SELECT FROM app_private.personal_target_merge_generations_v1 WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_requests_v1 WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM artifact_rows_0278 WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=OLD.workspace_id)
      OR EXISTS(TABLE shared_artifact_0287) OR EXISTS(TABLE clearance_keys_0278) OR EXISTS(TABLE merge_clearance_keys_0280)
      OR NOT EXISTS (SELECT FROM app_private.account_contact_purge_completions_v1 r
        JOIN scope_0287 s ON s.cycle=r.deletion_request_id WHERE s.label='due')
    THEN RAISE EXCEPTION '0287 final fault did not reach all source clearances'; END IF;
    RAISE EXCEPTION USING ERRCODE='P0287',MESSAGE='0287 simulated final workspace failure';
  END IF;
  RETURN OLD;
END
$fault$;
CREATE TRIGGER fail_workspace_0287 BEFORE DELETE ON app_data.workspaces FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_workspace_0287();
DO $atomic$
BEGIN
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,cycle) FROM scope_0287 WHERE label='due';
    RAISE EXCEPTION '0287 missed final workspace fault';
  EXCEPTION WHEN SQLSTATE 'P0287' THEN NULL; END;
  IF (SELECT state FROM facts_before_0287) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS(TABLE shared_artifact_0287) OR EXISTS(TABLE clearance_keys_0278) OR EXISTS(TABLE merge_clearance_keys_0280)
  THEN RAISE EXCEPTION '0287 late failure left partial state'; END IF;
END
$atomic$;
ROLLBACK TO late_failure_0287;

CREATE TEMP VIEW completion_0287 AS
SELECT to_jsonb(w) AS workspace,to_jsonb(c) AS contact,to_jsonb(m) AS membership,to_jsonb(g) AS governance,
  ARRAY[w.ctid,c.ctid,m.ctid,g.ctid] AS versions
FROM scope_0287 s JOIN app_private.personal_workspace_purge_completions_v1 w ON w.deletion_request_id=s.cycle
JOIN app_private.account_contact_purge_completions_v1 c USING(deletion_request_id)
JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id)
WHERE s.label='due';

DO $success$
DECLARE a record; b record; request record; outcome record; completed record; replay record; saved jsonb; receipt jsonb;
  independent jsonb:=pg_temp.independent_artifacts_0287(); generation uuid; m record; d record; result jsonb;
BEGIN
  SELECT * INTO STRICT a FROM scope_0287 WHERE label='due';
  SELECT * INTO STRICT b FROM scope_0287 WHERE label='control';
  SELECT * INTO STRICT completed FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  IF completed.deletion_request_id IS DISTINCT FROM a.cycle OR completed.workspace_purged_at_utc IS NULL
    OR completed.memberships_ended_at_utc IS NULL
    OR EXISTS(TABLE shared_artifact_0287) OR EXISTS(TABLE clearance_keys_0278) OR EXISTS(TABLE merge_clearance_keys_0280)
    OR EXISTS(SELECT FROM artifact_rows_0278 WHERE actor_id=a.app_user_id OR a.app_user_id=ANY(related_actors)
      OR workspace_id=a.workspace_id OR a.workspace_id=ANY(related_workspaces))
    OR EXISTS(SELECT FROM app_data.workspaces WHERE workspace_id=a.workspace_id)
    OR EXISTS(SELECT FROM app_data.promotion_targets WHERE workspace_id=a.workspace_id)
    OR EXISTS(SELECT FROM generation_refs_0280 WHERE actor_id=a.app_user_id OR workspace_id=a.workspace_id
      OR generation_id=(SELECT generation_id FROM merges_0287 WHERE label='due'))
    OR EXISTS(SELECT FROM app_private.personal_target_expiry_dispatch_requests_v1 WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS(SELECT * FROM artifact_before_0287 WHERE actor_id IS DISTINCT FROM a.app_user_id EXCEPT ALL TABLE artifact_rows_0278)
    OR EXISTS(TABLE artifact_rows_0278 EXCEPT ALL SELECT * FROM artifact_before_0287 WHERE actor_id IS DISTINCT FROM a.app_user_id)
    OR independent IS DISTINCT FROM pg_temp.independent_artifacts_0287()
  THEN RAISE EXCEPTION '0287 wrong combined closure extent or unrelated state'; END IF;

  SELECT to_jsonb(r) INTO STRICT receipt FROM completion_0287 r;
  saved:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  IF completed IS DISTINCT FROM replay OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR receipt IS DISTINCT FROM (SELECT to_jsonb(r) FROM completion_0287 r)
  THEN RAISE EXCEPTION '0287 expiry replay changed facts or receipt versions'; END IF;

  SELECT * INTO STRICT request FROM import_0287 WHERE label='control';
  SELECT * INTO STRICT outcome FROM app_data.confirm_personal_target_csv_import_v1(
    'https://synthetic-0287.example.test',b.subject,b.project_id,request.preview_id,
    request.request_id,request.requested_rows,request.actions);
  IF outcome.outcome IS DISTINCT FROM 'confirmed' OR outcome.created_targets IS DISTINCT FROM request.created_targets
    OR outcome.created_count<>2 THEN RAISE EXCEPTION '0287 changed the independent confirmed receipt'; END IF;
  SELECT * INTO STRICT request FROM stale_import_0287 WHERE label='control';
  SELECT * INTO STRICT outcome FROM app_data.confirm_personal_target_csv_import_v1(
    'https://synthetic-0287.example.test',b.subject,b.project_id,request.preview_id,
    request.request_id,request.requested_rows,request.actions);
  IF outcome.outcome IS DISTINCT FROM 'stale_preview' OR outcome.created_targets IS DISTINCT FROM '[]'::jsonb
    OR outcome.created_count<>0 THEN RAISE EXCEPTION '0287 changed the independent stale receipt'; END IF;
  SELECT * INTO STRICT m FROM merges_0287 WHERE label='control';
  generation:=app_private.activate_personal_target_merge_generation_v2(b.app_user_id,b.project_id,
    m.request_id,(SELECT preview_id FROM pair_0287 WHERE label='control'),m.first_target,m.first_target,m.second_target,m.first_target);
  IF generation IS DISTINCT FROM m.generation_id THEN RAISE EXCEPTION '0287 independent activation replay changed'; END IF;
  SELECT * INTO STRICT d FROM dispatch_0287 WHERE label='control';
  SELECT jsonb_agg(to_jsonb(x) ORDER BY x.unit_kind,x.unit_id) INTO STRICT result
  FROM app_private.dispatch_assigned_personal_target_expiry_v1(b.app_user_id,b.workspace_id,b.project_id,d.request_id) x;
  IF result IS DISTINCT FROM d.result OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR independent IS DISTINCT FROM pg_temp.independent_artifacts_0287()
  THEN RAISE EXCEPTION '0287 independent same-request replays changed data'; END IF;

  IF (SELECT jsonb_object_agg(table_name,reference_count) FROM pg_temp.direct_account_fk_counts_0254(a.app_user_id))
    IS DISTINCT FROM '{"external_identities":1}'::jsonb
  THEN RAISE EXCEPTION '0287 residual direct account foreign keys'; END IF;
  DELETE FROM app_data.external_identities WHERE app_user_id=a.app_user_id;
  DELETE FROM app_data.app_users WHERE app_user_id=a.app_user_id;
  IF NOT FOUND OR receipt IS DISTINCT FROM (SELECT to_jsonb(r) FROM completion_0287 r)
    OR independent IS DISTINCT FROM pg_temp.independent_artifacts_0287()
  THEN RAISE EXCEPTION '0287 account row deletion changed retained receipts or independent data'; END IF;
END
$success$;

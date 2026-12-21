CREATE TEMP VIEW identifiers_0295 AS
SELECT label,app_user_id::text AS id FROM scope_0295
UNION SELECT label,workspace_id::text FROM scope_0295
UNION SELECT label,project_id::text FROM scope_0295
UNION SELECT label,questionnaire_version_id::text FROM scope_0295
UNION SELECT label,cycle::text FROM scope_0295
UNION SELECT label,preview_id::text FROM csv_0295
UNION SELECT label,first_target::text FROM direct_0295
UNION SELECT label,second_target::text FROM direct_0295
UNION SELECT label,generation_id::text FROM direct_0295
UNION SELECT label,preview_id::text FROM direct_0295
UNION SELECT label,pending_fact_id::text FROM direct_0295
UNION SELECT label,first_target::text FROM merge_0283
UNION SELECT label,second_target::text FROM merge_0283
UNION SELECT label,generation_id::text FROM merge_0283
UNION SELECT label,preview_id::text FROM merge_0283
UNION SELECT label,contact_id FROM contacts_0283
UNION SELECT label,pending_fact_id::text FROM pending_0283
UNION SELECT label,first_target::text FROM terminal_0295
UNION SELECT label,second_target::text FROM terminal_0295
UNION SELECT label,generation_id::text FROM terminal_0295
UNION SELECT label,preview_id::text FROM terminal_0295
UNION SELECT label,pending_fact_id::text FROM terminal_pending_0295
UNION SELECT label,contact_id FROM contacts_0295;

CREATE FUNCTION pg_temp.independent_state_0295() RETURNS jsonb LANGUAGE sql AS $state$
SELECT jsonb_object_agg(table_name,coalesce((
  SELECT jsonb_agg(document ORDER BY document::text) FROM jsonb_array_elements(contents) document
  WHERE EXISTS(SELECT FROM identifiers_0295 i WHERE i.label<>'due' AND position(to_jsonb(i.id)::text IN document::text)>0)
    OR ((table_name LIKE 'app_private.personal_merge_%' OR table_name LIKE 'app_private.personal_target_%'
      OR table_name LIKE 'app_data.personal_merge_%' OR table_name LIKE 'app_data.promotion_target_%'
      OR table_name IN ('app_data.contacts','app_data.contact_revisions','app_data.contact_target_links'))
      AND NOT EXISTS(SELECT FROM identifiers_0295 i WHERE i.label='due' AND position(to_jsonb(i.id)::text IN document::text)>0))
),'[]'::jsonb))
FROM jsonb_each(pg_temp.fixture_database_state()) AS inventory(table_name,contents)
$state$;

CREATE FUNCTION pg_temp.empty_clearance_0295() RETURNS boolean LANGUAGE sql AS $empty$
SELECT NOT (EXISTS(TABLE clearance_0283) OR EXISTS(TABLE links_0283) OR EXISTS(TABLE groups_0283)
  OR EXISTS(TABLE merge_clearance_keys_0280) OR EXISTS(TABLE bound_links_0280)
  OR EXISTS(TABLE project_groups_0280) OR EXISTS(TABLE institution_groups_0280)
  OR EXISTS(TABLE shared_artifact_0287) OR EXISTS(TABLE clearance_keys_0278))
$empty$;

DO $preflight$
DECLARE a record; b record; c record; issue text; expected text; saved jsonb:=(SELECT state FROM facts_before_0295);
  versions jsonb:=(SELECT f.versions FROM facts_before_0295 f); corrupted jsonb; corrupted_versions jsonb;
BEGIN
  SELECT * INTO STRICT a FROM scope_0295 WHERE label='due';
  SELECT * INTO STRICT b FROM scope_0295 WHERE label='control';
  SELECT * INTO STRICT c FROM scope_0295 WHERE label='open';

  -- Original one-family candidates remain strict even if the terminal or
  -- confirmation history alone is valid. No new operation is admitted.
  BEGIN
    PERFORM pg_temp.clear_terminal_merge_0280(a.app_user_id,ARRAY[a.workspace_id],ARRAY[a.project_id]);
    RAISE EXCEPTION '0295 terminal-only candidate accepted all three roots';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'0280 inconsistent terminal merge source' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM pg_temp.clear_confirmed_split_0283(a.app_user_id,ARRAY[a.workspace_id],ARRAY[a.project_id]);
    RAISE EXCEPTION '0295 split-only candidate accepted the terminal root';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'0283 unverified confirmed split' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(c.app_user_id,c.cycle);
    RAISE EXCEPTION '0295 accepted unsupported open generation';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'0285 incomplete, overlapping or foreign combined roots' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
    OR NOT pg_temp.empty_clearance_0295()
  THEN RAISE EXCEPTION '0295 old or open refusal changed data'; END IF;

  FOREACH issue IN ARRAY ARRAY['foreign imported target','pair audit mismatch','missing direct child','missing mixed entry','wrong dispatch child'] LOOP
    BEGIN
      SET LOCAL session_replication_role=replica;
      CASE issue
        WHEN 'foreign imported target' THEN
          expected:='0278 inconsistent or unexpired personal artifact';
          UPDATE app_private.personal_target_csv_import_request_claims
          SET created_targets=jsonb_set(created_targets,'{0,target_id}',to_jsonb((SELECT first_target FROM direct_0295 WHERE label='control')))
          WHERE actor_app_user_id=a.app_user_id AND request_id=(SELECT request_id FROM csv_0295 WHERE label='due');
        WHEN 'pair audit mismatch' THEN
          expected:='0287 inconsistent pair audit evidence';
          UPDATE app_private.personal_target_pair_preview_audit_events e SET occurred_at_utc=e.occurred_at_utc+interval '1 second'
          FROM app_private.personal_target_pair_preview_receipts p
          WHERE p.preview_id=(SELECT preview_id FROM direct_0295 WHERE label='due') AND e.actor_app_user_id=p.actor_app_user_id
            AND e.workspace_id=p.workspace_id AND e.occurred_at_utc=p.previewed_at_utc;
        WHEN 'missing direct child' THEN
          expected:='0283 unverified confirmed split';
          DELETE FROM app_private.personal_merge_contact_current_choices_v1
          WHERE actor_app_user_id=a.app_user_id AND request_id=(SELECT split_request_id FROM direct_0295 WHERE label='due');
        WHEN 'missing mixed entry' THEN
          expected:='0283 unverified confirmed split';
          DELETE FROM app_private.personal_merge_mixed_project_entry_origins_v1
          WHERE actor_app_user_id=a.app_user_id AND request_id=(SELECT mixed_request_id FROM merge_0283 WHERE label='due');
        WHEN 'wrong dispatch child' THEN
          -- Original terminal proof runs only after both confirmed contracts.
          expected:='0280 inconsistent dispatch source';
          UPDATE app_private.personal_target_expiry_dispatch_units_v1 SET child_request_id=gen_random_uuid()
          WHERE actor_app_user_id=a.app_user_id AND generation_id=(SELECT generation_id FROM terminal_0295 WHERE label='due');
      END CASE;
      IF NOT FOUND THEN RAISE EXCEPTION '0295 fault did not alter genuine source: %',issue; END IF;
      SET LOCAL session_replication_role=origin;
      corrupted:=pg_temp.fixture_database_state();
      corrupted_versions:=pg_temp.row_versions_0290();
      BEGIN
        PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
        RAISE EXCEPTION '0295 accepted invalid source: %',issue;
      EXCEPTION WHEN SQLSTATE '55000' THEN
        IF SQLERRM IS DISTINCT FROM expected THEN RAISE; END IF;
      END;
      IF corrupted IS DISTINCT FROM pg_temp.fixture_database_state()
        OR corrupted_versions IS DISTINCT FROM pg_temp.row_versions_0290() OR NOT pg_temp.empty_clearance_0295()
      THEN RAISE EXCEPTION '0295 rejected source left partial rows: %',issue; END IF;
      RAISE EXCEPTION USING ERRCODE='P2951',MESSAGE='restore synthetic source';
    EXCEPTION WHEN SQLSTATE 'P2951' THEN NULL; END;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
      OR NOT pg_temp.empty_clearance_0295()
    THEN RAISE EXCEPTION '0295 fault rollback changed original or independent rows: %',issue; END IF;
  END LOOP;

  BEGIN
    DELETE FROM app_private.personal_target_csv_import_request_claims WHERE actor_app_user_id=a.app_user_id;
    RAISE EXCEPTION '0295 unproved CSV deletion accepted';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'personal target CSV import records are immutable' THEN RAISE; END IF;
  END;
  BEGIN
    DELETE FROM app_private.personal_merge_mixed_project_entry_origins_v1 WHERE actor_app_user_id=a.app_user_id;
    RAISE EXCEPTION '0295 unproved confirmed history deletion accepted';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'personal target merge generation history is append-only' THEN RAISE; END IF;
  END;
  BEGIN
    DELETE FROM app_private.personal_target_expiry_dispatch_units_v1 WHERE actor_app_user_id=a.app_user_id;
    RAISE EXCEPTION '0295 unproved dispatch deletion accepted';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'promotion target audit is append-only' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
    OR NOT pg_temp.empty_clearance_0295()
  THEN RAISE EXCEPTION '0295 new local proof altered original immutable restrictions'; END IF;
END
$preflight$;

SAVEPOINT late_failure_0295;
CREATE FUNCTION pg_temp.fail_workspace_0295() RETURNS trigger LANGUAGE plpgsql AS $fault$
BEGIN
  IF OLD.workspace_id=(SELECT workspace_id FROM scope_0295 WHERE label='due') THEN
    IF EXISTS (SELECT FROM generation_refs_0280 WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM artifact_rows_0278 WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_requests_v1 WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_data.contacts WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=OLD.workspace_id)
      OR NOT pg_temp.empty_clearance_0295()
      OR NOT EXISTS (SELECT FROM app_private.account_contact_purge_completions_v1 r JOIN scope_0295 s ON s.cycle=r.deletion_request_id WHERE s.label='due')
    THEN RAISE EXCEPTION '0295 final failure did not follow all source and native contact clearances'; END IF;
    RAISE EXCEPTION USING ERRCODE='P0295',MESSAGE='0295 simulated last workspace deletion failure';
  END IF;
  RETURN OLD;
END
$fault$;
CREATE TRIGGER fail_workspace_0295 BEFORE DELETE ON app_data.workspaces FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_workspace_0295();
DO $atomic$
BEGIN
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,cycle) FROM scope_0295 WHERE label='due';
    RAISE EXCEPTION '0295 missed last workspace failure';
  EXCEPTION WHEN SQLSTATE 'P0295' THEN NULL; END;
  IF (SELECT state FROM facts_before_0295) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR (SELECT versions FROM facts_before_0295) IS DISTINCT FROM pg_temp.row_versions_0290()
    OR NOT pg_temp.empty_clearance_0295()
  THEN RAISE EXCEPTION '0295 last workspace failure did not restore all three contract histories and artifacts'; END IF;
END
$atomic$;
ROLLBACK TO late_failure_0295;

CREATE TEMP VIEW completion_0295 AS
SELECT to_jsonb(w) AS workspace,to_jsonb(c) AS contact,to_jsonb(m) AS membership,to_jsonb(g) AS governance,
  ARRAY[w.ctid,c.ctid,m.ctid,g.ctid] AS versions
FROM scope_0295 s JOIN app_private.personal_workspace_purge_completions_v1 w ON w.deletion_request_id=s.cycle
JOIN app_private.account_contact_purge_completions_v1 c USING(deletion_request_id)
JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id)
WHERE s.label='due';

DO $success$
DECLARE a record; completed record; replay record; saved jsonb; versions jsonb; receipt jsonb;
  independent jsonb:=pg_temp.independent_state_0295();
BEGIN
  SELECT * INTO STRICT a FROM scope_0295 WHERE label='due';
  SELECT * INTO STRICT completed FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  SET CONSTRAINTS ALL IMMEDIATE;
  IF completed.deletion_request_id IS DISTINCT FROM a.cycle OR completed.workspace_purged_at_utc IS NULL
    OR completed.memberships_ended_at_utc IS NULL OR NOT pg_temp.empty_clearance_0295()
    OR EXISTS (SELECT FROM artifact_rows_0278 r WHERE r.actor_id=a.app_user_id OR a.app_user_id=ANY(r.related_actors)
      OR r.workspace_id=a.workspace_id OR a.workspace_id=ANY(r.related_workspaces))
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.contacts WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM generation_refs_0280 WHERE actor_id=a.app_user_id OR workspace_id=a.workspace_id OR generation_id IN (
      SELECT generation_id FROM direct_0295 WHERE label='due' UNION ALL SELECT generation_id FROM merge_0283 WHERE label='due'
      UNION ALL SELECT generation_id FROM terminal_0295 WHERE label='due'))
    OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_requests_v1 WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM child_roots_0283 WHERE actor_id=a.app_user_id)
    OR EXISTS (SELECT * FROM artifact_before_0295 WHERE actor_id IS DISTINCT FROM a.app_user_id EXCEPT ALL TABLE artifact_rows_0278)
    OR EXISTS (TABLE artifact_rows_0278 EXCEPT ALL SELECT * FROM artifact_before_0295 WHERE actor_id IS DISTINCT FROM a.app_user_id)
    OR independent IS DISTINCT FROM pg_temp.independent_state_0295()
  THEN RAISE EXCEPTION '0295 combined closure extent or independent history differs'; END IF;

  SELECT to_jsonb(r) INTO STRICT receipt FROM completion_0295 r;
  saved:=pg_temp.fixture_database_state();
  versions:=pg_temp.row_versions_0290();
  SELECT * INTO STRICT replay FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  IF completed IS DISTINCT FROM replay OR receipt IS DISTINCT FROM (SELECT to_jsonb(r) FROM completion_0295 r)
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0295 expiry replay changed data or completion versions'; END IF;
  PERFORM pg_temp.replay_0295('control');
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
    OR independent IS DISTINCT FROM pg_temp.independent_state_0295()
  THEN RAISE EXCEPTION '0295 independent same-request replays changed data'; END IF;

  IF (SELECT jsonb_object_agg(table_name,reference_count) FROM pg_temp.direct_account_fk_counts_0254(a.app_user_id))
    IS DISTINCT FROM '{"external_identities":1}'::jsonb
  THEN RAISE EXCEPTION '0295 unexpected direct account references remain'; END IF;
  DELETE FROM app_data.external_identities WHERE app_user_id=a.app_user_id;
  DELETE FROM app_data.app_users WHERE app_user_id=a.app_user_id;
  IF NOT FOUND OR receipt IS DISTINCT FROM (SELECT to_jsonb(r) FROM completion_0295 r)
    OR independent IS DISTINCT FROM pg_temp.independent_state_0295()
  THEN RAISE EXCEPTION '0295 synthetic account removal changed retained or independent history'; END IF;
END
$success$;

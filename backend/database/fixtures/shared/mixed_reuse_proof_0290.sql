CREATE TEMP VIEW identifiers_0290 AS
SELECT label,app_user_id::text AS id FROM scope_0283
UNION SELECT label,workspace_id::text FROM scope_0283
UNION SELECT label,project_id::text FROM scope_0283
UNION SELECT label,cycle::text FROM scope_0283
UNION SELECT label,questionnaire_version_id::text FROM scope_0283
UNION SELECT label,first_target::text FROM merge_0283
UNION SELECT label,second_target::text FROM merge_0283
UNION SELECT label,generation_id::text FROM merge_0283
UNION SELECT label,preview_id::text FROM merge_0283
UNION SELECT label,third_target::text FROM later_0290
UNION SELECT label,generation_id::text FROM later_0290
UNION SELECT label,preview_id::text FROM later_0290
UNION SELECT label,contact_id FROM contacts_0283
UNION SELECT label,contact_id FROM later_0290
UNION SELECT label,pending_fact_id::text FROM pending_0283;

CREATE FUNCTION pg_temp.independent_state_0290() RETURNS jsonb LANGUAGE sql AS $state$
SELECT jsonb_object_agg(table_name,coalesce((
  SELECT jsonb_agg(document ORDER BY document::text) FROM jsonb_array_elements(contents) document
  WHERE EXISTS(SELECT FROM identifiers_0290 i WHERE i.label<>'due' AND position(to_jsonb(i.id)::text IN document::text)>0)
    OR ((table_name LIKE 'app_private.personal_merge_%' OR table_name LIKE 'app_private.personal_target_%'
      OR table_name LIKE 'app_data.personal_merge_%' OR table_name LIKE 'app_data.promotion_target_%'
      OR table_name IN ('app_data.contacts','app_data.contact_revisions','app_data.contact_target_links'))
      AND NOT EXISTS(SELECT FROM identifiers_0290 i WHERE i.label='due' AND position(to_jsonb(i.id)::text IN document::text)>0))
),'[]'::jsonb))
FROM jsonb_each(pg_temp.fixture_database_state()) AS inventory(table_name,contents)
$state$;

DO $refusal$
DECLARE a record; c record; original uuid; later uuid; saved jsonb:=(SELECT state FROM facts_before_0290);
BEGIN
  SELECT * INTO STRICT a FROM scope_0283 WHERE label='due';
  SELECT * INTO STRICT c FROM scope_0283 WHERE label='stale';
  SELECT generation_id INTO STRICT original FROM merge_0283 WHERE label='due';
  SELECT generation_id INTO STRICT later FROM later_0290 WHERE label='due';
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(c.app_user_id,c.cycle);
    RAISE EXCEPTION '0290 stale native confirmation was treated as a valid current proof';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'0283 unverified confirmed split' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS(TABLE clearance_0283) OR EXISTS(TABLE links_0283) OR EXISTS(TABLE groups_0283)
  THEN RAISE EXCEPTION '0290 stale writer refusal changed either legitimate generation'; END IF;

  -- A fabricated assignment to the other legitimate generation of the same
  -- target is still a wrong historical source; target membership alone
  -- cannot justify it.
  BEGIN
    SET LOCAL session_replication_role=replica;
    UPDATE app_data.contact_target_links SET merge_generation_id=original
    WHERE merge_generation_id=later AND contact_id=(SELECT contact_id FROM later_0290 WHERE label='due');
    IF NOT FOUND THEN RAISE EXCEPTION '0290 missing actual second-generation link'; END IF;
    SET LOCAL session_replication_role=origin;
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0290 accepted wrong shared-target historical generation';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'0283 unverified confirmed split' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS(TABLE clearance_0283) OR EXISTS(TABLE links_0283) OR EXISTS(TABLE groups_0283)
  THEN RAISE EXCEPTION '0290 wrong generation refusal left partial changes'; END IF;

  -- The direct check must not accept an incomplete mixed contract.
  BEGIN
    SET LOCAL session_replication_role=replica;
    DELETE FROM app_private.personal_merge_mixed_project_entry_origins_v1
    WHERE (actor_app_user_id,request_id)=(a.app_user_id,(SELECT mixed_request_id FROM merge_0283 WHERE label='due'));
    IF NOT FOUND THEN RAISE EXCEPTION '0290 missing actual mixed entry origin'; END IF;
    SET LOCAL session_replication_role=origin;
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0290 incomplete mixed proof accepted as direct split';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'0283 unverified confirmed split' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS(TABLE clearance_0283) OR EXISTS(TABLE links_0283) OR EXISTS(TABLE groups_0283)
  THEN RAISE EXCEPTION '0290 mixed origin refusal left partial changes'; END IF;
END
$refusal$;

SAVEPOINT late_failure_0290;
CREATE FUNCTION pg_temp.fail_workspace_0290() RETURNS trigger LANGUAGE plpgsql AS $fault$
BEGIN
  IF OLD.workspace_id=(SELECT workspace_id FROM scope_0283 WHERE label='due') THEN
    IF EXISTS (SELECT FROM app_private.personal_target_merge_generations_v1 WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_private.personal_target_merge_generation_members_v1 WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_private.personal_merge_contact_resolution_requests_v1 WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_private.personal_merge_mixed_project_entry_requests_v1 WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_private.personal_merge_mixed_resolution_requests_v1 r JOIN scope_0283 s ON r.actor_app_user_id=s.app_user_id WHERE s.workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_data.contacts WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=OLD.workspace_id)
      OR EXISTS(TABLE clearance_0283) OR EXISTS(TABLE links_0283) OR EXISTS(TABLE groups_0283)
      OR NOT EXISTS (SELECT FROM app_private.account_contact_purge_completions_v1 r JOIN scope_0283 s ON s.cycle=r.deletion_request_id WHERE s.label='due')
    THEN RAISE EXCEPTION '0290 final fault did not follow both generation clearances and shared target clearance'; END IF;
    RAISE EXCEPTION USING ERRCODE='P0290',MESSAGE='0290 simulated final workspace failure';
  END IF;
  RETURN OLD;
END
$fault$;
CREATE TRIGGER fail_workspace_0290 BEFORE DELETE ON app_data.workspaces FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_workspace_0290();
DO $atomic$
BEGIN
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,cycle) FROM scope_0283 WHERE label='due';
    RAISE EXCEPTION '0290 missed final failure';
  EXCEPTION WHEN SQLSTATE 'P0290' THEN NULL; END;
  IF (SELECT state FROM facts_before_0290) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS(TABLE clearance_0283) OR EXISTS(TABLE links_0283) OR EXISTS(TABLE groups_0283)
  THEN RAISE EXCEPTION '0290 final failure did not restore both generations'; END IF;
END
$atomic$;
ROLLBACK TO late_failure_0290;

CREATE TEMP VIEW completion_0290 AS
SELECT to_jsonb(w) AS workspace,to_jsonb(c) AS contact,to_jsonb(m) AS membership,to_jsonb(g) AS governance,
  ARRAY[w.ctid,c.ctid,m.ctid,g.ctid] AS versions
FROM scope_0283 s JOIN app_private.personal_workspace_purge_completions_v1 w ON w.deletion_request_id=s.cycle
JOIN app_private.account_contact_purge_completions_v1 c USING(deletion_request_id)
JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id)
WHERE s.label='due';

DO $success$
DECLARE a record; b record; m record; completed record; replay record; saved jsonb; versions jsonb; receipt jsonb;
  independent jsonb:=pg_temp.independent_state_0290();
BEGIN
  SELECT * INTO STRICT a FROM scope_0283 WHERE label='due';
  SELECT * INTO STRICT b FROM scope_0283 WHERE label='control';
  SELECT * INTO STRICT completed FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  SET CONSTRAINTS ALL IMMEDIATE;
  IF completed.deletion_request_id IS DISTINCT FROM a.cycle OR completed.workspace_purged_at_utc IS NULL
    OR completed.memberships_ended_at_utc IS NULL
    OR EXISTS(TABLE clearance_0283) OR EXISTS(TABLE links_0283) OR EXISTS(TABLE groups_0283)
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.contacts WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM generation_refs_0280 r WHERE r.actor_id=a.app_user_id OR r.workspace_id=a.workspace_id
      OR r.generation_id IN (SELECT generation_id FROM merge_0283 WHERE label='due' UNION ALL SELECT generation_id FROM later_0290 WHERE label='due'))
    OR EXISTS (SELECT FROM child_roots_0283 WHERE actor_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_private.personal_merge_contact_keys_v1 k JOIN contacts_0283 c USING(contact_id) WHERE c.label='due')
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_receipts WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_audit_events WHERE actor_app_user_id=a.app_user_id)
    OR independent IS DISTINCT FROM pg_temp.independent_state_0290()
  THEN RAISE EXCEPTION '0290 valid reused target closure or independent history differs'; END IF;

  SELECT to_jsonb(r) INTO STRICT receipt FROM completion_0290 r;
  saved:=pg_temp.fixture_database_state();
  versions:=pg_temp.row_versions_0290();
  SELECT * INTO STRICT replay FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  IF replay IS DISTINCT FROM completed OR receipt IS DISTINCT FROM (SELECT to_jsonb(r) FROM completion_0290 r)
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0290 expiry replay changed completion or row versions'; END IF;
  FOR m IN SELECT generation_id,preview_id,activation_request_id,first_target,second_target FROM merge_0283 WHERE label='control'
    UNION ALL SELECT generation_id,preview_id,activation_request_id,shared_target,third_target FROM later_0290 WHERE label='control' LOOP
    IF app_private.activate_personal_target_merge_generation_v2(b.app_user_id,b.project_id,m.activation_request_id,
      m.preview_id,m.first_target,m.first_target,m.second_target,m.first_target) IS DISTINCT FROM m.generation_id
    THEN RAISE EXCEPTION '0290 independent activation replay changed'; END IF;
  END LOOP;
  IF EXISTS(SELECT * FROM pg_temp.replay_0290('control') EXCEPT
    (SELECT 1,confirmed_at FROM merge_0283 WHERE label='control'
      UNION ALL SELECT 2,ended_at FROM later_0290 WHERE label='control'))
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0290 independent same-request confirmation replay changed data'; END IF;

  IF (SELECT jsonb_object_agg(table_name,reference_count) FROM pg_temp.direct_account_fk_counts_0254(a.app_user_id))
    IS DISTINCT FROM '{"external_identities":1}'::jsonb
  THEN RAISE EXCEPTION '0290 additional account references remain'; END IF;
  DELETE FROM app_data.external_identities WHERE app_user_id=a.app_user_id;
  DELETE FROM app_data.app_users WHERE app_user_id=a.app_user_id;
  IF NOT FOUND OR receipt IS DISTINCT FROM (SELECT to_jsonb(r) FROM completion_0290 r)
    OR independent IS DISTINCT FROM pg_temp.independent_state_0290()
  THEN RAISE EXCEPTION '0290 synthetic account removal lost normal or stale independent history'; END IF;
END
$success$;

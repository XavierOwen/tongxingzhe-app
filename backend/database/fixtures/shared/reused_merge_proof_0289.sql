CREATE TEMP VIEW identifiers_0289 AS
SELECT label,app_user_id::text AS id FROM scope_0289
UNION SELECT label,workspace_id::text FROM scope_0289
UNION SELECT label,project_id::text FROM scope_0289
UNION SELECT label,cycle::text FROM scope_0289
UNION SELECT label,questionnaire_version_id::text FROM scope_0289
UNION SELECT label,first_target::text FROM merges_0289
UNION SELECT label,second_target::text FROM merges_0289
UNION SELECT label,generation_id::text FROM merges_0289
UNION SELECT label,preview_id::text FROM merges_0289
UNION SELECT label,contact_id FROM contacts_0289
UNION SELECT m.label,x->>'pending_fact_id' FROM merges_0289 m CROSS JOIN LATERAL jsonb_array_elements(m.assignments) x;

CREATE FUNCTION pg_temp.independent_state_0289() RETURNS jsonb LANGUAGE sql AS $state$
SELECT jsonb_object_agg(table_name,coalesce((
  SELECT jsonb_agg(document ORDER BY document::text) FROM jsonb_array_elements(contents) document
  WHERE EXISTS(SELECT FROM identifiers_0289 i WHERE i.label<>'due' AND position(to_jsonb(i.id)::text IN document::text)>0)
    OR ((table_name LIKE 'app_private.personal_merge_%' OR table_name LIKE 'app_private.personal_target_%'
      OR table_name LIKE 'app_data.personal_merge_%' OR table_name LIKE 'app_data.promotion_target_%'
      OR table_name IN ('app_data.contacts','app_data.contact_revisions','app_data.contact_target_links'))
      AND NOT EXISTS(SELECT FROM identifiers_0289 i WHERE i.label='due' AND position(to_jsonb(i.id)::text IN document::text)>0))
),'[]'::jsonb))
FROM jsonb_each(pg_temp.fixture_database_state()) AS inventory(table_name,contents)
$state$;

CREATE FUNCTION pg_temp.row_versions_0289() RETURNS jsonb LANGUAGE plpgsql AS $versions$
DECLARE statements text; result jsonb;
BEGIN
  SELECT string_agg(format(
    'SELECT %L::text AS relation_name,coalesce(jsonb_agg(jsonb_build_array(t.ctid::text,t.xmin::text) ORDER BY t.ctid),''[]''::jsonb) AS versions FROM %I.%I t',
    schemaname||'.'||tablename,schemaname,tablename),' UNION ALL ' ORDER BY schemaname,tablename)
  INTO statements FROM pg_catalog.pg_tables WHERE schemaname IN ('app_data','app_private');
  EXECUTE 'SELECT jsonb_object_agg(relation_name,versions) FROM ('||statements||') snapshot' INTO result;
  RETURN result;
END
$versions$;

DO $refusal$
DECLARE a record; c record; original uuid; later uuid; saved jsonb:=(SELECT state FROM facts_before_0289);
BEGIN
  SELECT * INTO STRICT a FROM scope_0289 WHERE label='due';
  SELECT * INTO STRICT c FROM scope_0289 WHERE label='stale';
  SELECT generation_id INTO STRICT original FROM merges_0289 WHERE label='due' AND epoch=1;
  SELECT generation_id INTO STRICT later FROM merges_0289 WHERE label='due' AND epoch=2;
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(c.app_user_id,c.cycle);
    RAISE EXCEPTION '0289 stale native confirmation was treated as a valid current proof';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'0283 unverified confirmed split' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS(TABLE clearance_0283) OR EXISTS(TABLE links_0283) OR EXISTS(TABLE groups_0283)
  THEN RAISE EXCEPTION '0289 stale writer refusal changed either legitimate generation'; END IF;

  -- A fabricated assignment to the other legitimate generation of the same
  -- target is still a wrong historical source; target membership alone
  -- cannot justify it.
  BEGIN
    SET LOCAL session_replication_role=replica;
    UPDATE app_data.contact_target_links SET merge_generation_id=original
    WHERE merge_generation_id=later AND contact_id=(SELECT contact_id FROM contacts_0289 WHERE label='due' AND kind='second-known');
    IF NOT FOUND THEN RAISE EXCEPTION '0289 missing actual second-generation link'; END IF;
    SET LOCAL session_replication_role=origin;
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0289 accepted wrong shared-target historical generation';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'0283 unverified confirmed split' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS(TABLE clearance_0283) OR EXISTS(TABLE links_0283) OR EXISTS(TABLE groups_0283)
  THEN RAISE EXCEPTION '0289 wrong generation refusal left partial changes'; END IF;
END
$refusal$;

SAVEPOINT late_failure_0289;
CREATE FUNCTION pg_temp.fail_workspace_0289() RETURNS trigger LANGUAGE plpgsql AS $fault$
BEGIN
  IF OLD.workspace_id=(SELECT workspace_id FROM scope_0289 WHERE label='due') THEN
    IF EXISTS (SELECT FROM app_private.personal_target_merge_generations_v1 WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_private.personal_target_merge_generation_members_v1 WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_private.personal_merge_contact_resolution_requests_v1 WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_data.contacts WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=OLD.workspace_id)
      OR EXISTS(TABLE clearance_0283) OR EXISTS(TABLE links_0283) OR EXISTS(TABLE groups_0283)
      OR NOT EXISTS (SELECT FROM app_private.account_contact_purge_completions_v1 r JOIN scope_0289 s ON s.cycle=r.deletion_request_id WHERE s.label='due')
    THEN RAISE EXCEPTION '0289 final fault did not follow both generation clearances and shared target clearance'; END IF;
    RAISE EXCEPTION USING ERRCODE='P0289',MESSAGE='0289 simulated final workspace failure';
  END IF;
  RETURN OLD;
END
$fault$;
CREATE TRIGGER fail_workspace_0289 BEFORE DELETE ON app_data.workspaces FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_workspace_0289();
DO $atomic$
BEGIN
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,cycle) FROM scope_0289 WHERE label='due';
    RAISE EXCEPTION '0289 missed final failure';
  EXCEPTION WHEN SQLSTATE 'P0289' THEN NULL; END;
  IF (SELECT state FROM facts_before_0289) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS(TABLE clearance_0283) OR EXISTS(TABLE links_0283) OR EXISTS(TABLE groups_0283)
  THEN RAISE EXCEPTION '0289 final failure did not restore both generations'; END IF;
END
$atomic$;
ROLLBACK TO late_failure_0289;

CREATE TEMP VIEW completion_0289 AS
SELECT to_jsonb(w) AS workspace,to_jsonb(c) AS contact,to_jsonb(m) AS membership,to_jsonb(g) AS governance,
  ARRAY[w.ctid,c.ctid,m.ctid,g.ctid] AS versions
FROM scope_0289 s JOIN app_private.personal_workspace_purge_completions_v1 w ON w.deletion_request_id=s.cycle
JOIN app_private.account_contact_purge_completions_v1 c USING(deletion_request_id)
JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id)
WHERE s.label='due';

DO $success$
DECLARE a record; b record; m record; completed record; replay record; saved jsonb; versions jsonb; receipt jsonb;
  independent jsonb:=pg_temp.independent_state_0289();
BEGIN
  SELECT * INTO STRICT a FROM scope_0289 WHERE label='due';
  SELECT * INTO STRICT b FROM scope_0289 WHERE label='control';
  SELECT * INTO STRICT completed FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  SET CONSTRAINTS ALL IMMEDIATE;
  IF completed.deletion_request_id IS DISTINCT FROM a.cycle OR completed.workspace_purged_at_utc IS NULL
    OR completed.memberships_ended_at_utc IS NULL
    OR EXISTS(TABLE clearance_0283) OR EXISTS(TABLE links_0283) OR EXISTS(TABLE groups_0283)
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.contacts WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM generation_refs_0280 r WHERE r.actor_id=a.app_user_id OR r.workspace_id=a.workspace_id
      OR r.generation_id IN (SELECT generation_id FROM merges_0289 WHERE label='due'))
    OR EXISTS (SELECT FROM child_roots_0283 WHERE actor_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_private.personal_merge_contact_keys_v1 k JOIN contacts_0289 c USING(contact_id) WHERE c.label='due')
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_receipts WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_audit_events WHERE actor_app_user_id=a.app_user_id)
    OR independent IS DISTINCT FROM pg_temp.independent_state_0289()
  THEN RAISE EXCEPTION '0289 valid reused target closure or independent history differs'; END IF;

  SELECT to_jsonb(r) INTO STRICT receipt FROM completion_0289 r;
  saved:=pg_temp.fixture_database_state();
  versions:=pg_temp.row_versions_0289();
  SELECT * INTO STRICT replay FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  IF replay IS DISTINCT FROM completed OR receipt IS DISTINCT FROM (SELECT to_jsonb(r) FROM completion_0289 r)
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0289()
  THEN RAISE EXCEPTION '0289 expiry replay changed completion or row versions'; END IF;
  FOR m IN SELECT * FROM merges_0289 WHERE label='control' LOOP
    IF app_private.activate_personal_target_merge_generation_v2(b.app_user_id,b.project_id,m.activation_request_id,
      m.preview_id,m.first_target,m.first_target,m.second_target,m.first_target) IS DISTINCT FROM m.generation_id
    THEN RAISE EXCEPTION '0289 independent activation replay changed'; END IF;
  END LOOP;
  IF EXISTS(SELECT * FROM pg_temp.replay_0289('control') EXCEPT SELECT epoch,ended_at FROM merges_0289 WHERE label='control')
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0289()
  THEN RAISE EXCEPTION '0289 independent same-request confirmation replay changed data'; END IF;

  IF (SELECT jsonb_object_agg(table_name,reference_count) FROM pg_temp.direct_account_fk_counts_0254(a.app_user_id))
    IS DISTINCT FROM '{"external_identities":1}'::jsonb
  THEN RAISE EXCEPTION '0289 additional account references remain'; END IF;
  DELETE FROM app_data.external_identities WHERE app_user_id=a.app_user_id;
  DELETE FROM app_data.app_users WHERE app_user_id=a.app_user_id;
  IF NOT FOUND OR receipt IS DISTINCT FROM (SELECT to_jsonb(r) FROM completion_0289 r)
    OR independent IS DISTINCT FROM pg_temp.independent_state_0289()
  THEN RAISE EXCEPTION '0289 synthetic account removal lost normal or stale independent history'; END IF;
END
$success$;

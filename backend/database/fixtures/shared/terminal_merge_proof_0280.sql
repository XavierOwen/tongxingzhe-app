-- The control comparison intentionally uses only the known independent
-- actors' unique fixture identities; the shared request UUIDs are excluded.
-- The entire database state is also compared before each rejected call.
CREATE FUNCTION pg_temp.independent_state_0280() RETURNS jsonb LANGUAGE sql AS $state$
WITH identifiers(id) AS (
  SELECT app_user_id::text FROM scope_0280 WHERE label<>'due'
  UNION SELECT workspace_id::text FROM scope_0280 WHERE label<>'due'
  UNION SELECT project_id::text FROM scope_0280 WHERE label<>'due'
  UNION SELECT questionnaire_version_id::text FROM scope_0280 WHERE label<>'due'
  UNION SELECT target_id::text FROM targets_0280 WHERE label<>'due'
  UNION SELECT contact_id FROM contacts_0280 WHERE label<>'due'
  UNION SELECT generation_id::text FROM merges_0280 WHERE label<>'due'
  UNION SELECT preview_id::text FROM merges_0280 WHERE label<>'due'
  UNION SELECT pending_fact_id::text FROM pending_0280 WHERE label<>'due'
)
SELECT jsonb_object_agg(table_name,coalesce((
  SELECT jsonb_agg(document ORDER BY document::text) FROM jsonb_array_elements(contents) document
  WHERE EXISTS(SELECT FROM identifiers i WHERE position(to_jsonb(i.id)::text IN document::text)>0)
),'[]'::jsonb))
FROM jsonb_each(pg_temp.fixture_database_state()) AS inventory(table_name,contents)
$state$;

-- Also compare committed history outside the current sample in populated
-- restore databases. Only private merge/dispatch tables and their business
-- facts are needed here; lifecycle receipts are tested independently.
CREATE FUNCTION pg_temp.other_merge_history_0280() RETURNS jsonb LANGUAGE sql AS $state$
WITH identifiers(id) AS (
  SELECT app_user_id::text FROM scope_0280 WHERE label='due'
  UNION SELECT workspace_id::text FROM scope_0280 WHERE label='due'
  UNION SELECT project_id::text FROM scope_0280 WHERE label='due'
  UNION SELECT target_id::text FROM targets_0280 WHERE label='due'
  UNION SELECT contact_id FROM contacts_0280 WHERE label='due'
  UNION SELECT generation_id::text FROM merges_0280 WHERE label='due'
  UNION SELECT preview_id::text FROM merges_0280 WHERE label='due'
  UNION SELECT pending_fact_id::text FROM pending_0280 WHERE label='due'
)
SELECT jsonb_object_agg(table_name,coalesce((
  SELECT jsonb_agg(document ORDER BY document::text) FROM jsonb_array_elements(contents) document
  WHERE NOT EXISTS(SELECT FROM identifiers i WHERE position(to_jsonb(i.id)::text IN document::text)>0)
),'[]'::jsonb))
FROM jsonb_each(pg_temp.fixture_database_state()) AS inventory(table_name,contents)
WHERE table_name LIKE 'app_private.personal_target_%'
  OR table_name LIKE 'app_private.personal_merge_%' OR table_name LIKE 'app_data.personal_merge_%'
  OR table_name LIKE 'app_data.promotion_target_%' OR table_name='app_data.contact_target_links'
$state$;

DO $preflight$
DECLARE a record; b record; c record; m record; issue text; expected text; saved jsonb:=(SELECT state FROM facts_before_0280);
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  SELECT * INTO STRICT b FROM scope_0280 WHERE label='control';
  SELECT * INTO STRICT c FROM scope_0280 WHERE label='open';
  SELECT * INTO STRICT m FROM merges_0280 WHERE label='due' AND kind='person';

  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(c.app_user_id,c.cycle);
    RAISE EXCEPTION '0280 candidate accepted active unresolved merge';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'0280 open merge generation requires an expiry policy' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0280 active merge rejection changed state'; END IF;

  FOREACH issue IN ARRAY ARRAY['foreign member','wrong activation source','missing activation audit','bad contact purge','pending payload restored',
    'wrong dispatch child','wrong same generation link','bound projection updater','unconsumed preview','wrong institution binding','missing end'] LOOP
    BEGIN
      SET LOCAL session_replication_role=replica;
      expected:='0280 inconsistent terminal merge source';
      CASE issue
        WHEN 'foreign member' THEN
          UPDATE app_private.personal_target_merge_generation_members_v1 SET promotion_target_id=(
            SELECT first_target FROM merges_0280 WHERE label='control' AND kind='person')
          WHERE generation_id=m.generation_id AND promotion_target_id=m.first_target;
        WHEN 'wrong activation source' THEN
          UPDATE app_private.personal_target_merge_activation_requests_v1 SET phone_source_target_id=(
            SELECT first_target FROM merges_0280 WHERE label='control' AND kind='person') WHERE generation_id=m.generation_id;
        WHEN 'missing activation audit' THEN
          DELETE FROM app_private.personal_target_merge_activation_audit_v1 WHERE actor_app_user_id=a.app_user_id AND request_id=m.activation_request_id;
        WHEN 'bad contact purge' THEN
          UPDATE app_private.personal_merge_unassigned_contact_purges_v1 SET purged_at_utc=purged_at_utc+interval '1 microsecond'
          WHERE pending_fact_id=(SELECT pending_fact_id FROM pending_0280 WHERE label='due' AND kind='person' AND source_type='contact');
        WHEN 'pending payload restored' THEN
          INSERT INTO app_data.personal_merge_unassigned_project_relationship_facts_v1(pending_fact_id,new_stage,new_lifecycle_status,reason_code)
          SELECT pending_fact_id,1,'active','progress_update' FROM pending_0280 WHERE label='due' AND kind='person' AND source_type='project';
        WHEN 'wrong dispatch child' THEN
          expected:='0280 inconsistent dispatch source';
          UPDATE app_private.personal_target_expiry_dispatch_units_v1 SET child_request_id=gen_random_uuid()
          WHERE actor_app_user_id=a.app_user_id AND generation_id=m.generation_id;
        WHEN 'wrong same generation link' THEN
          expected:='0280 inconsistent bound personal facts';
          UPDATE app_data.contact_target_links SET promotion_target_id=m.second_target
          WHERE merge_generation_id=m.generation_id AND promotion_target_id=m.first_target;
          IF NOT FOUND THEN RAISE EXCEPTION '0280 missing original bound link'; END IF;
        WHEN 'bound projection updater' THEN
          expected:='0280 inconsistent bound personal facts';
          UPDATE app_data.promotion_target_project_relationships SET updated_by_app_user_id=b.app_user_id WHERE merge_generation_id=m.generation_id;
        WHEN 'unconsumed preview' THEN
          expected:='0280 inconsistent or unconsumed pair or activation source';
          UPDATE app_private.personal_target_pair_preview_receipts SET preview_id=gen_random_uuid() WHERE preview_id=m.preview_id;
        WHEN 'wrong institution binding' THEN
          UPDATE app_data.promotion_target_institution_relation_revisions SET person_merge_generation_id=(
            SELECT generation_id FROM merges_0280 WHERE label='due' AND kind='institution')
          WHERE person_merge_generation_id=m.generation_id;
        WHEN 'missing end' THEN
          DELETE FROM app_private.personal_target_merge_end_events_v1 WHERE generation_id=m.generation_id;
      END CASE;
      SET LOCAL session_replication_role=origin;
      PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
      RAISE EXCEPTION '0280 accepted %',issue;
    EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM IS DISTINCT FROM expected THEN RAISE; END IF;
    END;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR EXISTS(TABLE merge_clearance_keys_0280)
      OR EXISTS(TABLE bound_links_0280) OR EXISTS(TABLE project_groups_0280) OR EXISTS(TABLE institution_groups_0280)
    THEN RAISE EXCEPTION '0280 refused % left partial state',issue; END IF;
  END LOOP;

  BEGIN
    DELETE FROM app_private.personal_target_merge_activation_requests_v1 WHERE generation_id=m.generation_id;
    RAISE EXCEPTION '0280 allowed unproved merge history DELETE';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'personal target merge generation history is append-only' THEN RAISE; END IF;
  END;
  BEGIN
    DELETE FROM app_private.personal_target_expiry_dispatch_units_v1 WHERE actor_app_user_id=a.app_user_id;
    RAISE EXCEPTION '0280 allowed unproved dispatch DELETE';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'promotion target audit is append-only' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0280 unapproved mutations changed rows'; END IF;
END
$preflight$;

-- Real 0113 cleanup is compatible. Its global batch can also process
-- unrelated expired previews; only the subsequent account operation is
-- scoped. Keep that comparison inside a separate savepoint.
SAVEPOINT cleaned_preview_0280;
DO $cleaned$
DECLARE a record; removed integer; independent jsonb; outside_history jsonb;
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  removed:=app_private.cleanup_personal_target_pair_preview_receipts_v1();
  IF removed<2 OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_receipts WHERE actor_app_user_id=a.app_user_id)
    OR (SELECT count(*) FROM app_private.personal_target_merge_activation_requests_v1 WHERE actor_app_user_id=a.app_user_id)<>2
    OR (SELECT count(*) FROM app_private.personal_target_pair_preview_audit_events WHERE actor_app_user_id=a.app_user_id)<>2
  THEN RAISE EXCEPTION '0280 real global cleanup lost activation history or missed expired previews'; END IF;
  independent:=pg_temp.independent_state_0280();
  outside_history:=pg_temp.other_merge_history_0280();
  PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  IF independent IS DISTINCT FROM pg_temp.independent_state_0280()
    OR outside_history IS DISTINCT FROM pg_temp.other_merge_history_0280()
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_private.personal_target_merge_generations_v1 WHERE created_by_app_user_id=a.app_user_id)
    OR EXISTS(TABLE merge_clearance_keys_0280)
  THEN RAISE EXCEPTION '0280 old cleaned-preview terminal scope changed unrelated history'; END IF;
END
$cleaned$;
ROLLBACK TO cleaned_preview_0280;

SAVEPOINT late_failure_0280;
CREATE FUNCTION pg_temp.fail_workspace_0280() RETURNS trigger LANGUAGE plpgsql AS $fault$
BEGIN
  IF OLD.workspace_id=(SELECT workspace_id FROM scope_0280 WHERE label='due') THEN
    IF EXISTS (SELECT FROM app_private.personal_target_merge_generations_v1 WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_requests_v1 WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_data.contacts WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=OLD.workspace_id)
      OR EXISTS(TABLE merge_clearance_keys_0280)
      OR NOT EXISTS (SELECT FROM app_private.account_contact_purge_completions_v1 r JOIN scope_0280 s ON s.cycle=r.deletion_request_id WHERE s.label='due')
    THEN RAISE EXCEPTION '0280 final fault did not reach merge, contact and target clearance'; END IF;
    RAISE EXCEPTION USING ERRCODE='P0280',MESSAGE='0280 simulated last workspace failure';
  END IF;
  RETURN OLD;
END
$fault$;
CREATE TRIGGER fail_workspace_0280 BEFORE DELETE ON app_data.workspaces FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_workspace_0280();
DO $atomic$
BEGIN
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,cycle) FROM scope_0280 WHERE label='due';
    RAISE EXCEPTION '0280 missed final workspace fault';
  EXCEPTION WHEN SQLSTATE 'P0280' THEN NULL; END;
  IF (SELECT state FROM facts_before_0280) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS(TABLE merge_clearance_keys_0280) OR EXISTS(TABLE bound_links_0280)
    OR EXISTS(TABLE project_groups_0280) OR EXISTS(TABLE institution_groups_0280)
  THEN RAISE EXCEPTION '0280 late failure left partial closure'; END IF;
END
$atomic$;
ROLLBACK TO late_failure_0280;

CREATE TEMP VIEW completion_0280 AS
SELECT to_jsonb(w) AS workspace,to_jsonb(c) AS contact,to_jsonb(m) AS membership,to_jsonb(g) AS governance,
  ARRAY[w.ctid,c.ctid,m.ctid,g.ctid] AS versions
FROM scope_0280 s JOIN app_private.personal_workspace_purge_completions_v1 w ON w.deletion_request_id=s.cycle
JOIN app_private.account_contact_purge_completions_v1 c USING(deletion_request_id)
JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id)
WHERE s.label='due';

DO $success$
DECLARE a record; b record; c record; m record; d record; completed record; replay record; saved jsonb; receipt jsonb;
  independent jsonb:=pg_temp.independent_state_0280(); outside_history jsonb:=pg_temp.other_merge_history_0280();
  result jsonb; generation uuid;
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  SELECT * INTO STRICT b FROM scope_0280 WHERE label='control';
  SELECT * INTO STRICT c FROM scope_0280 WHERE label='open';
  SELECT * INTO STRICT completed FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  IF completed.deletion_request_id IS DISTINCT FROM a.cycle OR completed.workspace_purged_at_utc IS NULL
    OR completed.memberships_ended_at_utc IS NULL OR EXISTS(TABLE merge_clearance_keys_0280)
    OR EXISTS(TABLE bound_links_0280) OR EXISTS(TABLE project_groups_0280) OR EXISTS(TABLE institution_groups_0280)
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.contacts WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_requests_v1 WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM generation_refs_0280 r WHERE r.generation_id IS NOT NULL AND (r.actor_id=a.app_user_id OR r.workspace_id=a.workspace_id
      OR r.generation_id IN (SELECT generation_id FROM merges_0280 WHERE label='due')))
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_audit_events WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_receipts WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_private.personal_target_merge_activation_audit_v1 WHERE actor_app_user_id=a.app_user_id)
    OR independent IS DISTINCT FROM pg_temp.independent_state_0280()
    OR outside_history IS DISTINCT FROM pg_temp.other_merge_history_0280()
  THEN RAISE EXCEPTION '0280 wrong closure extent or unrelated history'; END IF;

  SELECT to_jsonb(r) INTO STRICT receipt FROM completion_0280 r;
  saved:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  IF completed IS DISTINCT FROM replay OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR receipt IS DISTINCT FROM (SELECT to_jsonb(r) FROM completion_0280 r)
    OR EXISTS(TABLE merge_clearance_keys_0280)
  THEN RAISE EXCEPTION '0280 account replay changed state or receipt rows'; END IF;

  FOR m IN SELECT * FROM merges_0280 WHERE label='control' LOOP
    generation:=app_private.activate_personal_target_merge_generation_v2(b.app_user_id,b.project_id,
      m.activation_request_id,m.preview_id,m.retained_id,m.display_source,m.phone_source,m.email_source);
    IF generation IS DISTINCT FROM m.generation_id THEN RAISE EXCEPTION '0280 other account activation replay changed'; END IF;
  END LOOP;
  SELECT * INTO STRICT d FROM dispatch_0280 WHERE label='control';
  SELECT jsonb_agg(to_jsonb(x) ORDER BY x.unit_kind,x.unit_id) INTO STRICT result
  FROM app_private.dispatch_assigned_personal_target_expiry_v1(b.app_user_id,b.workspace_id,b.project_id,d.request_id) x;
  IF result IS DISTINCT FROM d.results OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR independent IS DISTINCT FROM pg_temp.independent_state_0280()
    OR (SELECT count(*) FROM app_data.personal_merge_unassigned_contact_facts_v1 f JOIN pending_0280 p USING(pending_fact_id) WHERE p.label='open')<>1
    OR (SELECT count(*) FROM app_data.personal_merge_unassigned_project_relationship_facts_v1 f JOIN pending_0280 p USING(pending_fact_id) WHERE p.label='open')<>1
  THEN RAISE EXCEPTION '0280 continuing dispatch replay or unresolved control changed'; END IF;
  BEGIN
    PERFORM app_private.expire_known_source_personal_target_merge_generation_v1(c.app_user_id,c.workspace_id,c.project_id,
      gen_random_uuid(),(SELECT generation_id FROM merges_0280 WHERE label='open'));
    RAISE EXCEPTION '0280 deletion-pending account could run the existing active-account retention writer';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0280 denied active merge retention changed rows'; END IF;

  IF (SELECT jsonb_object_agg(table_name,reference_count) FROM pg_temp.direct_account_fk_counts_0254(a.app_user_id))
    IS DISTINCT FROM '{"external_identities":1}'::jsonb
  THEN RAISE EXCEPTION '0280 residual direct account FK after terminal closure'; END IF;
  DELETE FROM app_data.external_identities WHERE app_user_id=a.app_user_id;
  DELETE FROM app_data.app_users WHERE app_user_id=a.app_user_id;
  IF NOT FOUND OR receipt IS DISTINCT FROM (SELECT to_jsonb(r) FROM completion_0280 r)
    OR independent IS DISTINCT FROM pg_temp.independent_state_0280()
  THEN RAISE EXCEPTION '0280 account row deletion changed retained completions or other accounts'; END IF;
END
$success$;

DO $preflight$
DECLARE a record; b record; m record; issue text; expected text; saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT a FROM scope_0286 WHERE label='due';
  SELECT * INTO STRICT b FROM scope_0286 WHERE label='control';
  SELECT * INTO STRICT m FROM merge_0286 WHERE label='due' AND kind='known';
  FOREACH issue IN ARRAY ARRAY['wrong end fingerprint','wrong end actor','incoming generation reference',
    'missing direct contact application','wrong direct project fingerprint','wrong known link values','missing activation audit'] LOOP
    BEGIN
      SET LOCAL session_replication_role=replica;
      expected:='0283 unverified confirmed split';
      CASE issue
        WHEN 'wrong end fingerprint' THEN
          UPDATE app_private.personal_target_merge_end_events_v1 SET fact_fingerprint=repeat('a',64)
          WHERE generation_id=m.generation_id;
        WHEN 'wrong end actor' THEN
          UPDATE app_private.personal_target_merge_end_events_v1 SET actor_app_user_id=b.app_user_id,request_id=gen_random_uuid()
          WHERE generation_id=m.generation_id;
        WHEN 'incoming generation reference' THEN
          UPDATE app_data.contact_target_links SET merge_generation_id=m.generation_id
          WHERE contact_id=(SELECT contact_id FROM contacts_0286 WHERE label='control' AND kind='known-known');
        WHEN 'missing direct contact application' THEN
          DELETE FROM app_private.personal_merge_contact_history_applications_v1
          WHERE actor_app_user_id=a.app_user_id AND request_id=(SELECT split_request_id FROM merge_0286 WHERE label='due' AND kind='contact');
        WHEN 'wrong direct project fingerprint' THEN
          UPDATE app_private.personal_merge_project_relationship_resolution_requests_v1 SET post_known_fact_fingerprint=repeat('b',64)
          WHERE actor_app_user_id=a.app_user_id AND request_id=(SELECT split_request_id FROM merge_0286 WHERE label='due' AND kind='project');
        WHEN 'wrong known link values' THEN
          expected:='0283 inconsistent bound split facts';
          UPDATE app_data.contact_target_links SET response_level=4
          WHERE contact_id=(SELECT contact_id FROM contacts_0286 WHERE label='due' AND kind='known-known') AND merge_generation_id=m.generation_id;
        WHEN 'missing activation audit' THEN
          expected:='0283 inconsistent activation or preview source';
          DELETE FROM app_private.personal_target_merge_activation_audit_v1 WHERE actor_app_user_id=a.app_user_id AND request_id=m.activation_request_id;
      END CASE;
      IF NOT FOUND THEN RAISE EXCEPTION '0286 source fault did not change a row: %',issue; END IF;
      SET LOCAL session_replication_role=origin;
      PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
      RAISE EXCEPTION '0286 candidate accepted %',issue;
    EXCEPTION WHEN SQLSTATE '55000' THEN
      IF SQLERRM IS DISTINCT FROM expected THEN RAISE; END IF;
    END;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR EXISTS(TABLE clearance_0283)
      OR EXISTS(TABLE links_0283) OR EXISTS(TABLE groups_0283)
    THEN RAISE EXCEPTION '0286 source refusal left partial history: %',issue; END IF;
  END LOOP;
  BEGIN
    DELETE FROM app_private.personal_target_merge_end_events_v1 WHERE generation_id=m.generation_id;
    RAISE EXCEPTION '0286 direct unproved end deletion was allowed';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'personal target merge generation history is append-only' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0286 direct delete refusal changed history'; END IF;
END
$preflight$;

CREATE FUNCTION pg_temp.surviving_split_0286(target_label text,include_matches boolean) RETURNS jsonb LANGUAGE sql AS $state$
WITH identifiers(id) AS (
  SELECT app_user_id::text FROM scope_0286 WHERE label=target_label
  UNION SELECT workspace_id::text FROM scope_0286 WHERE label=target_label
  UNION SELECT project_id::text FROM scope_0286 WHERE label=target_label
  UNION SELECT questionnaire_version_id::text FROM scope_0286 WHERE label=target_label
  UNION SELECT first_target::text FROM merge_0286 WHERE label=target_label
  UNION SELECT second_target::text FROM merge_0286 WHERE label=target_label
  UNION SELECT generation_id::text FROM merge_0286 WHERE label=target_label
  UNION SELECT preview_id::text FROM merge_0286 WHERE label=target_label
  UNION SELECT contact_id FROM contacts_0286 WHERE label=target_label
  UNION SELECT pending_fact_id::text FROM pending_0286 WHERE label=target_label
)
SELECT jsonb_object_agg(table_name,coalesce((
  SELECT jsonb_agg(document ORDER BY document::text) FROM jsonb_array_elements(contents) document
  WHERE include_matches=EXISTS(SELECT FROM identifiers i WHERE position(to_jsonb(i.id)::text IN document::text)>0)
),'[]'::jsonb))
FROM jsonb_each(pg_temp.fixture_database_state()) AS inventory(table_name,contents)
WHERE include_matches OR table_name LIKE 'app_private.personal_merge_%' OR table_name LIKE 'app_private.personal_target_%'
  OR table_name LIKE 'app_data.promotion_target_%' OR table_name LIKE 'app_data.personal_merge_%'
  OR table_name IN ('app_data.contact_target_links','app_data.contacts','app_data.contact_revisions')
$state$;

SAVEPOINT late_failure_0286;
CREATE FUNCTION pg_temp.fail_workspace_0286() RETURNS trigger LANGUAGE plpgsql AS $fault$
BEGIN
  IF OLD.workspace_id=(SELECT workspace_id FROM scope_0286 WHERE label='due') THEN
    IF EXISTS (SELECT FROM app_private.personal_merge_contact_resolution_requests_v1 WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_private.personal_merge_project_relationship_resolution_requests_v1 WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_private.personal_target_merge_generations_v1 WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_data.contacts WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=OLD.workspace_id)
      OR EXISTS(TABLE clearance_0283)
      OR NOT EXISTS (SELECT FROM app_private.account_contact_purge_completions_v1 r JOIN scope_0286 s ON s.cycle=r.deletion_request_id WHERE s.label='due')
    THEN RAISE EXCEPTION '0286 final fault did not reach split, contact and target clearance'; END IF;
    RAISE EXCEPTION USING ERRCODE='P0286',MESSAGE='0286 simulated final workspace failure';
  END IF;
  RETURN OLD;
END
$fault$;
CREATE TRIGGER fail_workspace_0286 BEFORE DELETE ON app_data.workspaces FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_workspace_0286();
DO $atomic$
BEGIN
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,cycle) FROM scope_0286 WHERE label='due';
    RAISE EXCEPTION '0286 final workspace fault did not run';
  EXCEPTION WHEN SQLSTATE 'P0286' THEN
    IF SQLERRM<>'0286 simulated final workspace failure' THEN RAISE; END IF;
  END;
  IF (SELECT state FROM facts_before_0286) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS(TABLE clearance_0283) OR EXISTS(TABLE links_0283) OR EXISTS(TABLE groups_0283)
  THEN RAISE EXCEPTION '0286 final workspace fault left partial state'; END IF;
END
$atomic$;
ROLLBACK TO late_failure_0286;

CREATE TEMP VIEW completion_0286 AS
SELECT to_jsonb(w) AS workspace,to_jsonb(c) AS contact,to_jsonb(m) AS membership,to_jsonb(g) AS governance,
  ARRAY[w.ctid,c.ctid,m.ctid,g.ctid] AS versions
FROM scope_0286 s JOIN app_private.personal_workspace_purge_completions_v1 w ON w.deletion_request_id=s.cycle
JOIN app_private.account_contact_purge_completions_v1 c USING(deletion_request_id)
JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id)
WHERE s.label='due';

DO $success$
DECLARE a record; b record; n record; completed record; replay record; receipt jsonb; saved jsonb;
  independent jsonb:=pg_temp.surviving_split_0286('control',true); outside_history jsonb:=pg_temp.surviving_split_0286('due',false);
BEGIN
  SELECT * INTO STRICT a FROM scope_0286 WHERE label='due';
  SELECT * INTO STRICT b FROM scope_0286 WHERE label='control';
  SELECT * INTO STRICT completed FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  SET CONSTRAINTS ALL IMMEDIATE;
  IF completed.deletion_request_id IS DISTINCT FROM a.cycle OR completed.workspace_purged_at_utc IS NULL
    OR completed.memberships_ended_at_utc IS NULL OR EXISTS(TABLE clearance_0283) OR EXISTS(TABLE links_0283) OR EXISTS(TABLE groups_0283)
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.contacts WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM generation_refs_0280 WHERE generation_id IN (SELECT generation_id FROM merge_0286 WHERE label='due')
      OR actor_id=a.app_user_id OR workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM child_roots_0283 WHERE actor_id=a.app_user_id OR generation_id IN (SELECT generation_id FROM merge_0286 WHERE label='due'))
    OR EXISTS (SELECT FROM app_private.personal_merge_contact_keys_v1 k JOIN contacts_0286 c USING(contact_id) WHERE c.label='due')
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_receipts WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_audit_events WHERE actor_app_user_id=a.app_user_id)
    OR independent IS DISTINCT FROM pg_temp.surviving_split_0286('control',true)
    OR outside_history IS DISTINCT FROM pg_temp.surviving_split_0286('due',false)
  THEN RAISE EXCEPTION '0286 direct split account clearance changed independent history or left artifacts'; END IF;
  saved:=pg_temp.fixture_database_state();
  SELECT to_jsonb(c) INTO STRICT receipt FROM completion_0286 c;
  SELECT * INTO STRICT replay FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  IF replay IS DISTINCT FROM completed OR receipt IS DISTINCT FROM (SELECT to_jsonb(c) FROM completion_0286 c)
    OR EXISTS (SELECT * FROM pg_temp.replay_0286('control') EXCEPT SELECT kind,ended_at FROM merge_0286 WHERE label='control')
  THEN RAISE EXCEPTION '0286 account or independent direct split replay changed result'; END IF;
  FOR n IN SELECT * FROM merge_0286 WHERE label='control' LOOP
    IF app_private.activate_personal_target_merge_generation_v2(b.app_user_id,b.project_id,n.activation_request_id,n.preview_id,
      n.first_target,n.first_target,n.second_target,n.first_target) IS DISTINCT FROM n.generation_id
    THEN RAISE EXCEPTION '0286 independent activation replay mismatch'; END IF;
  END LOOP;
  IF (SELECT count(*) FROM confirmed_generations_0283 g JOIN merge_0286 m USING(generation_id) WHERE m.label='control' AND g.valid_source)<>3
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0286 replay changed state or surviving source proof'; END IF;
  IF (SELECT jsonb_object_agg(table_name,reference_count) FROM pg_temp.direct_account_fk_counts_0254(a.app_user_id))
      IS DISTINCT FROM '{"external_identities":1}'::jsonb
  THEN RAISE EXCEPTION '0286 additional account references remain'; END IF;
  DELETE FROM app_data.external_identities WHERE app_user_id=a.app_user_id;
  DELETE FROM app_data.app_users WHERE app_user_id=a.app_user_id;
  IF NOT FOUND OR receipt IS DISTINCT FROM (SELECT to_jsonb(c) FROM completion_0286 c)
    OR independent IS DISTINCT FROM pg_temp.surviving_split_0286('control',true)
  THEN RAISE EXCEPTION '0286 synthetic account row removal lost history evidence'; END IF;
END
$success$;

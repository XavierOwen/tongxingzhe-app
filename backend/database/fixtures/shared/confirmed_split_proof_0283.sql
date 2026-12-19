-- Successful ordinary post-split work can invalidate a live proof while
-- the actual immutable mixed request still supports its exact replay.
-- Keep each later edit in a subtransaction.
DO $later$
DECLARE a record; m record; old record; response record; issue text; saved jsonb; modified jsonb;
BEGIN
  SELECT * INTO STRICT a FROM scope_0283 WHERE label='due';
  SELECT * INTO STRICT m FROM merge_0283 WHERE label='due';
  saved:=pg_temp.fixture_database_state();
  FOREACH issue IN ARRAY ARRAY['contact void','project edit'] LOOP
    BEGIN
      IF issue='contact void' THEN
        SELECT c.* INTO STRICT old FROM app_data.contacts c JOIN contacts_0283 f USING(contact_id)
        WHERE f.label='due' AND f.kind='unknown';
        SELECT * INTO STRICT response FROM app_data.apply_contact_void_v3(a.app_user_id,old.contact_id||'-later-void',1,
          'contact.void.v1','0283-device',old.contact_id,old.current_revision,
          jsonb_build_object('contactId',old.contact_id,'workspaceId',a.workspace_id,'projectId',a.project_id,'reason','0283 later ordinary void'));
        IF response.result_code<>'accepted' THEN RAISE EXCEPTION '0283 ordinary void failed: %',response; END IF;
      ELSE
        SELECT * INTO STRICT old FROM app_data.promotion_target_project_relationships WHERE promotion_target_id=m.second_target AND project_id=a.project_id;
        SELECT * INTO STRICT response FROM app_data.update_promotion_target_relationship(a.app_user_id,a.workspace_id,a.project_id,m.second_target,
          old.current_revision,3,'active','0283 later ordinary note','correction',NULL,'0283-later-project-edit',NULL);
        IF response.result->>'status' IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0283 ordinary edit failed: %',response; END IF;
      END IF;
      IF app_private.personal_merge_mixed_project_entry_resolution_proof_v1(a.app_user_id,m.mixed_request_id) IS NOT FALSE
      THEN RAISE EXCEPTION '0283 later % unexpectedly retained live proof',issue; END IF;
      modified:=pg_temp.fixture_database_state();
      IF pg_temp.replay_split_0283('due') IS DISTINCT FROM m.confirmed_at OR modified IS DISTINCT FROM pg_temp.fixture_database_state()
      THEN RAISE EXCEPTION '0283 later % changed exact terminal replay',issue; END IF;
      PERFORM pg_temp.request_due_0283();
      modified:=pg_temp.fixture_database_state();
      BEGIN
        PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
        RAISE EXCEPTION '0283 candidate accepted unverifiable later %',issue;
      EXCEPTION WHEN SQLSTATE '55000' THEN
        IF SQLERRM<>'0283 unverified confirmed split' THEN RAISE; END IF;
      END;
      IF modified IS DISTINCT FROM pg_temp.fixture_database_state() OR EXISTS(TABLE clearance_0283)
      THEN RAISE EXCEPTION '0283 later % refusal changed history',issue; END IF;
      RAISE EXCEPTION USING ERRCODE='P0283',MESSAGE='0283 rollback later operation';
    EXCEPTION WHEN SQLSTATE 'P0283' THEN
      IF SQLERRM<>'0283 rollback later operation' THEN RAISE; END IF;
    END;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
    THEN RAISE EXCEPTION '0283 later % rollback changed original split',issue; END IF;
  END LOOP;
END
$later$;

SELECT pg_temp.request_due_0283();
CREATE TEMP TABLE due_before_0283 AS SELECT pg_temp.fixture_database_state() AS state;

DO $preflight$
DECLARE a record; b record; m record; n record; issue text; expected text; saved jsonb:=(SELECT state FROM due_before_0283);
BEGIN
  SELECT * INTO STRICT a FROM scope_0283 WHERE label='due';
  SELECT * INTO STRICT b FROM scope_0283 WHERE label='control';
  SELECT * INTO STRICT m FROM merge_0283 WHERE label='due';
  SELECT * INTO STRICT n FROM merge_0283 WHERE label='control';
  FOREACH issue IN ARRAY ARRAY['missing entry origin','wrong project fingerprint','incoming foreign choice','pending payload restored',
    'wrong known link values','broken project head','missing activation audit','wrong preview'] LOOP
    BEGIN
      SET LOCAL session_replication_role=replica;
      expected:='0283 unverified confirmed split';
      CASE issue
        WHEN 'missing entry origin' THEN
          DELETE FROM app_private.personal_merge_mixed_project_entry_origins_v1 WHERE actor_app_user_id=a.app_user_id AND request_id=m.mixed_request_id;
        WHEN 'wrong project fingerprint' THEN
          UPDATE app_private.personal_merge_mixed_project_entry_requests_v1 SET internal_known_fact_fingerprint=repeat('a',64)
          WHERE actor_app_user_id=a.app_user_id AND request_id=m.mixed_request_id;
        WHEN 'incoming foreign choice' THEN
          expected:='0283 inconsistent split receipt scope';
          UPDATE app_private.personal_merge_contact_current_choices_v1 SET source_target_id=m.first_target
          WHERE actor_app_user_id=b.app_user_id AND request_id=n.mixed_request_id;
        WHEN 'pending payload restored' THEN
          expected:='0283 inconsistent split receipt scope';
          INSERT INTO app_data.personal_merge_unassigned_project_relationship_facts_v1(pending_fact_id,new_stage,new_lifecycle_status,follow_up_note,reason_code)
          SELECT pending_fact_id,2,'paused','0283 unknown project','progress_update' FROM pending_0283 WHERE label='due' AND kind='project';
        WHEN 'wrong known link values' THEN
          expected:='0283 inconsistent bound split facts';
          UPDATE app_data.contact_target_links SET response_level=4
          WHERE contact_id=(SELECT contact_id FROM contacts_0283 WHERE label='due' AND kind='known') AND merge_generation_id=m.generation_id;
        WHEN 'broken project head' THEN
          expected:='0283 inconsistent bound split facts';
          UPDATE app_data.promotion_target_project_relationships SET current_follow_up_note='0283 wrong projection'
          WHERE promotion_target_id=m.first_target AND project_id=a.project_id;
        WHEN 'missing activation audit' THEN
          expected:='0283 inconsistent activation or preview source';
          DELETE FROM app_private.personal_target_merge_activation_audit_v1 WHERE actor_app_user_id=a.app_user_id AND request_id=m.activation_request_id;
        WHEN 'wrong preview' THEN
          expected:='0283 inconsistent activation or preview source';
          UPDATE app_private.personal_target_pair_preview_receipts SET preview_id=gen_random_uuid() WHERE preview_id=m.preview_id;
      END CASE;
      IF NOT FOUND THEN RAISE EXCEPTION '0283 source fault did not change a row: %',issue; END IF;
      SET LOCAL session_replication_role=origin;
      PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
      RAISE EXCEPTION '0283 candidate accepted %',issue;
    EXCEPTION WHEN SQLSTATE '55000' THEN
      IF SQLERRM IS DISTINCT FROM expected THEN RAISE; END IF;
    END;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR EXISTS(TABLE clearance_0283)
      OR EXISTS(TABLE links_0283) OR EXISTS(TABLE groups_0283)
    THEN RAISE EXCEPTION '0283 source refusal left partial history: %',issue; END IF;
  END LOOP;
  BEGIN
    DELETE FROM app_private.personal_merge_mixed_project_entry_origins_v1 WHERE actor_app_user_id=a.app_user_id AND request_id=m.mixed_request_id;
    RAISE EXCEPTION '0283 direct unproved origin deletion was allowed';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'personal target merge generation history is append-only' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0283 direct delete refusal changed history'; END IF;
END
$preflight$;

-- Preserve the unrelated control even though request UUIDs are identical.
-- The independent snapshot also covers previous committed merge histories
-- in a populated restored database.
CREATE FUNCTION pg_temp.surviving_split_0283(target_label text,include_matches boolean) RETURNS jsonb LANGUAGE sql AS $state$
WITH identifiers(id) AS (
  SELECT app_user_id::text FROM scope_0283 WHERE label=target_label
  UNION SELECT workspace_id::text FROM scope_0283 WHERE label=target_label
  UNION SELECT project_id::text FROM scope_0283 WHERE label=target_label
  UNION SELECT questionnaire_version_id::text FROM scope_0283 WHERE label=target_label
  UNION SELECT first_target::text FROM merge_0283 WHERE label=target_label
  UNION SELECT second_target::text FROM merge_0283 WHERE label=target_label
  UNION SELECT generation_id::text FROM merge_0283 WHERE label=target_label
  UNION SELECT preview_id::text FROM merge_0283 WHERE label=target_label
  UNION SELECT contact_id FROM contacts_0283 WHERE label=target_label
  UNION SELECT pending_fact_id::text FROM pending_0283 WHERE label=target_label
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

SAVEPOINT late_failure_0283;
CREATE FUNCTION pg_temp.fail_workspace_0283() RETURNS trigger LANGUAGE plpgsql AS $fault$
BEGIN
  IF OLD.workspace_id=(SELECT workspace_id FROM scope_0283 WHERE label='due') THEN
    IF EXISTS (SELECT FROM app_private.personal_merge_mixed_project_entry_requests_v1 WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_private.personal_target_merge_generations_v1 WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_data.contacts WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=OLD.workspace_id)
      OR EXISTS(TABLE clearance_0283)
      OR NOT EXISTS (SELECT FROM app_private.account_contact_purge_completions_v1 r JOIN scope_0283 s ON s.cycle=r.deletion_request_id WHERE s.label='due')
    THEN RAISE EXCEPTION '0283 final fault did not reach split, contact and target clearance'; END IF;
    RAISE EXCEPTION USING ERRCODE='P0283',MESSAGE='0283 simulated final workspace failure';
  END IF;
  RETURN OLD;
END
$fault$;
CREATE TRIGGER fail_workspace_0283 BEFORE DELETE ON app_data.workspaces FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_workspace_0283();
DO $atomic$
BEGIN
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,cycle) FROM scope_0283 WHERE label='due';
    RAISE EXCEPTION '0283 final workspace fault did not run';
  EXCEPTION WHEN SQLSTATE 'P0283' THEN
    IF SQLERRM<>'0283 simulated final workspace failure' THEN RAISE; END IF;
  END;
  IF (SELECT state FROM due_before_0283) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS(TABLE clearance_0283) OR EXISTS(TABLE links_0283) OR EXISTS(TABLE groups_0283)
  THEN RAISE EXCEPTION '0283 final workspace fault left partial state'; END IF;
END
$atomic$;
ROLLBACK TO late_failure_0283;

CREATE TEMP VIEW completion_0283 AS
SELECT to_jsonb(w) AS workspace,to_jsonb(c) AS contact,to_jsonb(m) AS membership,to_jsonb(g) AS governance,
  ARRAY[w.ctid,c.ctid,m.ctid,g.ctid] AS versions
FROM scope_0283 s JOIN app_private.personal_workspace_purge_completions_v1 w ON w.deletion_request_id=s.cycle
JOIN app_private.account_contact_purge_completions_v1 c USING(deletion_request_id)
JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id)
WHERE s.label='due';

DO $success$
DECLARE a record; b record; m record; n record; completed record; replay record; receipt jsonb; saved jsonb;
  independent jsonb:=pg_temp.surviving_split_0283('control',true); outside_history jsonb:=pg_temp.surviving_split_0283('due',false);
BEGIN
  SELECT * INTO STRICT a FROM scope_0283 WHERE label='due';
  SELECT * INTO STRICT b FROM scope_0283 WHERE label='control';
  SELECT * INTO STRICT m FROM merge_0283 WHERE label='due';
  SELECT * INTO STRICT n FROM merge_0283 WHERE label='control';
  SELECT * INTO STRICT completed FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  SET CONSTRAINTS ALL IMMEDIATE;
  IF completed.deletion_request_id IS DISTINCT FROM a.cycle OR completed.workspace_purged_at_utc IS NULL
    OR completed.memberships_ended_at_utc IS NULL OR EXISTS(TABLE clearance_0283) OR EXISTS(TABLE links_0283) OR EXISTS(TABLE groups_0283)
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.contacts WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM generation_refs_0280 WHERE generation_id=m.generation_id OR actor_id=a.app_user_id OR workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM child_roots_0283 WHERE actor_id=a.app_user_id OR generation_id=m.generation_id)
    OR EXISTS (SELECT FROM app_private.personal_merge_contact_keys_v1 k JOIN contacts_0283 c USING(contact_id) WHERE c.label='due')
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_receipts WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_audit_events WHERE actor_app_user_id=a.app_user_id)
    OR independent IS DISTINCT FROM pg_temp.surviving_split_0283('control',true)
    OR outside_history IS DISTINCT FROM pg_temp.surviving_split_0283('due',false)
  THEN RAISE EXCEPTION '0283 split account clearance changed independent history or left artifacts'; END IF;
  saved:=pg_temp.fixture_database_state();
  SELECT to_jsonb(c) INTO STRICT receipt FROM completion_0283 c;
  SELECT * INTO STRICT replay FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  IF replay IS DISTINCT FROM completed OR receipt IS DISTINCT FROM (SELECT to_jsonb(c) FROM completion_0283 c)
    OR app_private.activate_personal_target_merge_generation_v2(b.app_user_id,b.project_id,n.activation_request_id,n.preview_id,
      n.first_target,n.first_target,n.second_target,n.first_target) IS DISTINCT FROM n.generation_id
    OR pg_temp.replay_split_0283('control') IS DISTINCT FROM n.confirmed_at
    OR app_private.personal_merge_mixed_project_entry_resolution_proof_v1(b.app_user_id,n.mixed_request_id) IS NOT TRUE
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0283 account or independent mixed replay changed state'; END IF;
  IF (SELECT jsonb_object_agg(table_name,reference_count) FROM pg_temp.direct_account_fk_counts_0254(a.app_user_id))
      IS DISTINCT FROM '{"external_identities":1}'::jsonb
  THEN RAISE EXCEPTION '0283 additional account references remain'; END IF;
  DELETE FROM app_data.external_identities WHERE app_user_id=a.app_user_id;
  DELETE FROM app_data.app_users WHERE app_user_id=a.app_user_id;
  IF NOT FOUND OR receipt IS DISTINCT FROM (SELECT to_jsonb(c) FROM completion_0283 c)
    OR independent IS DISTINCT FROM pg_temp.surviving_split_0283('control',true)
  THEN RAISE EXCEPTION '0283 synthetic account row removal lost history evidence'; END IF;
END
$success$;

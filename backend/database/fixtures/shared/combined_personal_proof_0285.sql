-- Record unique root identifiers, never the deliberately shared request IDs.
CREATE TEMP VIEW identifiers_0285 AS
SELECT label,app_user_id::text AS id FROM scope_0280
UNION SELECT label,workspace_id::text FROM scope_0280
UNION SELECT label,project_id::text FROM scope_0280
UNION SELECT label,cycle::text FROM scope_0280
UNION SELECT label,questionnaire_version_id::text FROM scope_0280
UNION SELECT label,target_id::text FROM targets_0280
UNION SELECT label,contact_id FROM contacts_0280
UNION SELECT label,generation_id::text FROM merges_0280
UNION SELECT label,preview_id::text FROM merges_0280
UNION SELECT label,pending_fact_id::text FROM pending_0280
UNION SELECT label,first_target::text FROM merge_0283
UNION SELECT label,second_target::text FROM merge_0283
UNION SELECT label,generation_id::text FROM merge_0283
UNION SELECT label,preview_id::text FROM merge_0283
UNION SELECT label,contact_id FROM contacts_0283
UNION SELECT label,pending_fact_id::text FROM pending_0283;

CREATE FUNCTION pg_temp.independent_state_0285() RETURNS jsonb LANGUAGE sql AS $state$
SELECT jsonb_object_agg(table_name,coalesce((
  SELECT jsonb_agg(document ORDER BY document::text) FROM jsonb_array_elements(contents) document
  WHERE EXISTS(SELECT FROM identifiers_0285 i WHERE i.label<>'due' AND position(to_jsonb(i.id)::text IN document::text)>0)
    OR ((table_name LIKE 'app_private.personal_merge_%' OR table_name LIKE 'app_private.personal_target_%'
      OR table_name LIKE 'app_data.personal_merge_%' OR table_name LIKE 'app_data.promotion_target_%'
      OR table_name IN ('app_data.contacts','app_data.contact_revisions','app_data.contact_target_links'))
      AND NOT EXISTS(SELECT FROM identifiers_0285 i WHERE i.label='due' AND position(to_jsonb(i.id)::text IN document::text)>0))
),'[]'::jsonb))
FROM jsonb_each(pg_temp.fixture_database_state()) AS inventory(table_name,contents)
$state$;

-- Detect value-preserving UPDATE or replacement during successful replay too.
CREATE FUNCTION pg_temp.row_versions_0285() RETURNS jsonb LANGUAGE plpgsql AS $versions$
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

CREATE FUNCTION pg_temp.empty_clearance_0285() RETURNS boolean LANGUAGE sql AS $empty$
SELECT NOT (EXISTS(TABLE clearance_0283) OR EXISTS(TABLE links_0283) OR EXISTS(TABLE groups_0283)
  OR EXISTS(TABLE merge_clearance_keys_0280) OR EXISTS(TABLE bound_links_0280)
  OR EXISTS(TABLE project_groups_0280) OR EXISTS(TABLE institution_groups_0280))
$empty$;

DO $preflight$
DECLARE a record; b record; c record; m record; n record; issue text; expected text; saved jsonb:=(SELECT state FROM facts_before_0285);
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  SELECT * INTO STRICT b FROM scope_0280 WHERE label='control';
  SELECT * INTO STRICT c FROM scope_0280 WHERE label='open';
  SELECT * INTO STRICT m FROM merges_0280 WHERE label='due' AND kind='person';
  SELECT * INTO STRICT n FROM merge_0283 WHERE label='due';
  -- Each old candidate still strictly rejects the jointly rooted history.
  BEGIN
    PERFORM pg_temp.clear_terminal_merge_0280(a.app_user_id,ARRAY[a.workspace_id],ARRAY[a.project_id]);
    RAISE EXCEPTION '0285 terminal-only candidate accepted both histories';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'0280 inconsistent terminal merge source' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM pg_temp.clear_confirmed_split_0283(a.app_user_id,ARRAY[a.workspace_id],ARRAY[a.project_id]);
    RAISE EXCEPTION '0285 split-only candidate accepted both histories';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'0283 unverified confirmed split' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(c.app_user_id,c.cycle);
    RAISE EXCEPTION '0285 accepted unsupported open generation';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'0285 incomplete, overlapping or foreign combined roots' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR NOT pg_temp.empty_clearance_0285()
  THEN RAISE EXCEPTION '0285 single family or open refusal left partial writes'; END IF;

  FOREACH issue IN ARRAY ARRAY['foreign shared audit','foreign generation reference','broken confirmed proof','wrong terminal dispatch'] LOOP
    BEGIN
      SET LOCAL session_replication_role=replica;
      CASE issue
        WHEN 'foreign shared audit' THEN
          expected:='0285 incomplete, overlapping or foreign combined roots';
          UPDATE app_private.personal_target_pair_preview_audit_events SET actor_app_user_id=b.app_user_id
          WHERE audit_event_id=(SELECT audit_event_id FROM app_private.personal_target_pair_preview_audit_events
            WHERE actor_app_user_id=a.app_user_id LIMIT 1);
        WHEN 'foreign generation reference' THEN
          expected:='0285 incomplete, overlapping or foreign combined roots';
          UPDATE app_private.personal_target_merge_activation_requests_v1 SET phone_source_target_id=(
            SELECT first_target FROM merges_0280 WHERE label='control' AND kind='person') WHERE generation_id=m.generation_id;
        WHEN 'broken confirmed proof' THEN
          expected:='0283 unverified confirmed split';
          DELETE FROM app_private.personal_merge_mixed_project_entry_origins_v1 WHERE actor_app_user_id=a.app_user_id
            AND request_id=n.mixed_request_id;
        WHEN 'wrong terminal dispatch' THEN
          -- The original 0280 dispatch validation runs after split clearance.
          expected:='0280 inconsistent dispatch source';
          UPDATE app_private.personal_target_expiry_dispatch_units_v1 SET child_request_id=gen_random_uuid()
          WHERE actor_app_user_id=a.app_user_id AND generation_id=m.generation_id;
      END CASE;
      IF NOT FOUND THEN RAISE EXCEPTION '0285 fault did not alter an actual source: %',issue; END IF;
      SET LOCAL session_replication_role=origin;
      PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
      RAISE EXCEPTION '0285 accepted %',issue;
    EXCEPTION WHEN SQLSTATE '55000' THEN
      IF SQLERRM IS DISTINCT FROM expected THEN RAISE; END IF;
    END;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR NOT pg_temp.empty_clearance_0285()
    THEN RAISE EXCEPTION '0285 % did not restore both histories',issue; END IF;
  END LOOP;
  BEGIN
    DELETE FROM app_private.personal_merge_mixed_project_entry_origins_v1 WHERE actor_app_user_id=a.app_user_id AND request_id=n.mixed_request_id;
    RAISE EXCEPTION '0285 accepted unproved split history deletion';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'personal target merge generation history is append-only' THEN RAISE; END IF;
  END;
  BEGIN
    DELETE FROM app_private.personal_target_expiry_dispatch_units_v1 WHERE actor_app_user_id=a.app_user_id;
    RAISE EXCEPTION '0285 accepted unproved terminal dispatch deletion';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'promotion target audit is append-only' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR NOT pg_temp.empty_clearance_0285()
  THEN RAISE EXCEPTION '0285 combined guards changed unproved history'; END IF;
END
$preflight$;

-- Model only the terminal pair previews as old, with their original access,
-- assignment, activation and audit times advanced together. Unlike 0280,
-- a valid confirmed preview must survive the real global 0113 cleanup.
SAVEPOINT old_terminal_preview_0285;
SET LOCAL session_replication_role=replica;
UPDATE app_data.promotion_target_access_events e SET occurred_at=e.occurred_at-interval '721 hours'
FROM app_private.personal_target_pair_preview_receipts p JOIN merges_0280 m USING(preview_id)
WHERE m.label='due' AND e.actor_app_user_id=p.actor_app_user_id AND e.workspace_id=p.workspace_id
  AND e.promotion_target_id IN (p.first_target_id,p.second_target_id) AND e.action='viewed' AND e.occurred_at=p.previewed_at_utc;
UPDATE app_private.personal_target_pair_preview_audit_events e SET occurred_at_utc=e.occurred_at_utc-interval '721 hours'
FROM app_private.personal_target_pair_preview_receipts p JOIN merges_0280 m USING(preview_id)
WHERE m.label='due' AND e.actor_app_user_id=p.actor_app_user_id AND e.workspace_id=p.workspace_id
  AND e.occurred_at_utc=p.previewed_at_utc;
UPDATE app_private.personal_target_pair_preview_receipts p
SET previewed_at_utc=previewed_at_utc-interval '721 hours',expires_at_utc=expires_at_utc-interval '721 hours',
  first_retention_due_at_utc=first_retention_due_at_utc-interval '721 hours',second_retention_due_at_utc=second_retention_due_at_utc-interval '721 hours',
  merge_deadline_at_utc=merge_deadline_at_utc-interval '721 hours'
FROM merges_0280 m WHERE m.label='due' AND m.preview_id=p.preview_id;
UPDATE app_private.personal_target_merge_generations_v1 g SET activated_at_utc=activated_at_utc-interval '721 hours'
FROM merges_0280 m WHERE m.label='due' AND m.generation_id=g.generation_id;
UPDATE app_private.personal_target_merge_activation_requests_v1 a SET activated_at_utc=activated_at_utc-interval '721 hours'
FROM merges_0280 m WHERE m.label='due' AND m.generation_id=a.generation_id;
UPDATE app_private.personal_target_merge_activation_audit_v1 e SET occurred_at_utc=occurred_at_utc-interval '721 hours'
FROM app_private.personal_target_merge_activation_requests_v1 a JOIN merges_0280 m USING(generation_id)
WHERE m.label='due' AND (e.actor_app_user_id,e.request_id)=(a.actor_app_user_id,a.request_id);
UPDATE app_data.promotion_target_assignments a SET assigned_at=assigned_at-interval '721 hours'
FROM targets_0280 t WHERE t.label='due' AND a.promotion_target_id=t.target_id;
SET LOCAL session_replication_role=origin;
DO $old_preview$
DECLARE a record; independent jsonb; removed integer;
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  removed:=app_private.cleanup_personal_target_pair_preview_receipts_v1();
  IF removed<2 OR (SELECT count(*) FROM app_private.personal_target_pair_preview_receipts WHERE actor_app_user_id=a.app_user_id)<>1
    OR NOT EXISTS (SELECT FROM app_private.personal_target_pair_preview_receipts p JOIN merge_0283 m USING(preview_id) WHERE m.label='due')
    OR (SELECT count(*) FROM app_private.personal_target_pair_preview_audit_events WHERE actor_app_user_id=a.app_user_id)<>3
  THEN RAISE EXCEPTION '0285 real preview cleanup did not preserve the mixed confirmed preview and shared audits'; END IF;
  independent:=pg_temp.independent_state_0285();
  PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  IF independent IS DISTINCT FROM pg_temp.independent_state_0285() OR NOT pg_temp.empty_clearance_0285()
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_audit_events WHERE actor_app_user_id=a.app_user_id)
  THEN RAISE EXCEPTION '0285 historical preview cleanup did not allow complete combined clearance'; END IF;
END
$old_preview$;
ROLLBACK TO old_terminal_preview_0285;

SAVEPOINT late_failure_0285;
CREATE FUNCTION pg_temp.fail_workspace_0285() RETURNS trigger LANGUAGE plpgsql AS $fault$
BEGIN
  IF OLD.workspace_id=(SELECT workspace_id FROM scope_0280 WHERE label='due') THEN
    IF EXISTS (SELECT FROM app_private.personal_target_merge_generations_v1 WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_requests_v1 WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_private.personal_merge_mixed_project_entry_requests_v1 WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_audit_events WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_data.contacts WHERE workspace_id=OLD.workspace_id)
      OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=OLD.workspace_id)
      OR NOT pg_temp.empty_clearance_0285()
      OR NOT EXISTS (SELECT FROM app_private.account_contact_purge_completions_v1 r JOIN scope_0280 s ON s.cycle=r.deletion_request_id WHERE s.label='due')
    THEN RAISE EXCEPTION '0285 final fault did not reach both merge and personal fact clearances'; END IF;
    RAISE EXCEPTION USING ERRCODE='P0285',MESSAGE='0285 simulated final workspace failure';
  END IF;
  RETURN OLD;
END
$fault$;
CREATE TRIGGER fail_workspace_0285 BEFORE DELETE ON app_data.workspaces FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_workspace_0285();
DO $atomic$
BEGIN
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,cycle) FROM scope_0280 WHERE label='due';
    RAISE EXCEPTION '0285 final workspace fault did not execute';
  EXCEPTION WHEN SQLSTATE 'P0285' THEN NULL; END;
  IF (SELECT state FROM facts_before_0285) IS DISTINCT FROM pg_temp.fixture_database_state() OR NOT pg_temp.empty_clearance_0285()
  THEN RAISE EXCEPTION '0285 final failure left partial history'; END IF;
END
$atomic$;
ROLLBACK TO late_failure_0285;

CREATE TEMP VIEW completion_0285 AS
SELECT to_jsonb(w) AS workspace,to_jsonb(c) AS contact,to_jsonb(m) AS membership,to_jsonb(g) AS governance,
  ARRAY[w.ctid,c.ctid,m.ctid,g.ctid] AS versions
FROM scope_0280 s JOIN app_private.personal_workspace_purge_completions_v1 w ON w.deletion_request_id=s.cycle
JOIN app_private.account_contact_purge_completions_v1 c USING(deletion_request_id)
JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id)
WHERE s.label='due';

DO $success$
DECLARE a record; b record; m record; d record; completed record; replay record;
  independent jsonb:=pg_temp.independent_state_0285(); saved jsonb; versions jsonb; receipt jsonb; result jsonb;
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  SELECT * INTO STRICT b FROM scope_0280 WHERE label='control';
  SELECT * INTO STRICT completed FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  SET CONSTRAINTS ALL IMMEDIATE;
  IF completed.deletion_request_id IS DISTINCT FROM a.cycle OR completed.workspace_purged_at_utc IS NULL
    OR completed.memberships_ended_at_utc IS NULL OR NOT pg_temp.empty_clearance_0285()
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.contacts WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM generation_refs_0280 r WHERE r.actor_id=a.app_user_id OR r.workspace_id=a.workspace_id
      OR r.generation_id IN (SELECT generation_id FROM merges_0280 WHERE label='due' UNION SELECT generation_id FROM merge_0283 WHERE label='due'))
    OR EXISTS (SELECT FROM child_roots_0283 WHERE actor_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_private.personal_merge_contact_keys_v1 k JOIN contacts_0283 c USING(contact_id) WHERE c.label='due')
    OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_requests_v1 WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_receipts WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_audit_events WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_private.personal_target_merge_activation_audit_v1 WHERE actor_app_user_id=a.app_user_id)
    OR independent IS DISTINCT FROM pg_temp.independent_state_0285()
  THEN RAISE EXCEPTION '0285 combined clearance scope or independent history differs'; END IF;

  SELECT to_jsonb(r) INTO STRICT receipt FROM completion_0285 r;
  saved:=pg_temp.fixture_database_state();
  versions:=pg_temp.row_versions_0285();
  SELECT * INTO STRICT replay FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  IF completed IS DISTINCT FROM replay OR receipt IS DISTINCT FROM (SELECT to_jsonb(r) FROM completion_0285 r)
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0285()
  THEN RAISE EXCEPTION '0285 account replay wrote data or changed original completion'; END IF;

  FOR m IN SELECT * FROM merges_0280 WHERE label='control' LOOP
    IF app_private.activate_personal_target_merge_generation_v2(b.app_user_id,b.project_id,
      m.activation_request_id,m.preview_id,m.retained_id,m.display_source,m.phone_source,m.email_source) IS DISTINCT FROM m.generation_id
    THEN RAISE EXCEPTION '0285 independent terminal activation replay differs'; END IF;
  END LOOP;
  SELECT * INTO STRICT d FROM dispatch_0280 WHERE label='control';
  SELECT jsonb_agg(to_jsonb(x) ORDER BY x.unit_kind,x.unit_id) INTO result
  FROM app_private.dispatch_assigned_personal_target_expiry_v1(b.app_user_id,b.workspace_id,b.project_id,d.request_id) x;
  SELECT * INTO STRICT m FROM merge_0283 WHERE label='control';
  IF result IS DISTINCT FROM d.results
    OR app_private.activate_personal_target_merge_generation_v2(b.app_user_id,b.project_id,m.activation_request_id,
      m.preview_id,m.first_target,m.first_target,m.second_target,m.first_target) IS DISTINCT FROM m.generation_id
    OR app_private.confirm_personal_merge_mixed_resolutions_v2(b.app_user_id,b.workspace_id,b.project_id,m.mixed_request_id,
      m.generation_id,m.known_fingerprint,m.contact_fingerprint,m.project_fingerprint,m.resolution_fingerprint,
      m.contact_assignments,m.contact_choices,m.project_assignments,m.project_choices,m.explicit_entry_ack) IS DISTINCT FROM m.confirmed_at
    OR app_private.personal_merge_mixed_project_entry_resolution_proof_v1(b.app_user_id,m.mixed_request_id) IS NOT TRUE
    OR (SELECT count(*) FROM app_data.personal_merge_unassigned_contact_facts_v1 f JOIN pending_0280 p USING(pending_fact_id) WHERE p.label='open')<>1
    OR (SELECT count(*) FROM app_data.personal_merge_unassigned_project_relationship_facts_v1 f JOIN pending_0280 p USING(pending_fact_id) WHERE p.label='open')<>1
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0285()
  THEN RAISE EXCEPTION '0285 independent exact replay or open control changed'; END IF;

  IF (SELECT jsonb_object_agg(table_name,reference_count) FROM pg_temp.direct_account_fk_counts_0254(a.app_user_id))
    IS DISTINCT FROM '{"external_identities":1}'::jsonb
  THEN RAISE EXCEPTION '0285 additional direct account references remain'; END IF;
  DELETE FROM app_data.external_identities WHERE app_user_id=a.app_user_id;
  DELETE FROM app_data.app_users WHERE app_user_id=a.app_user_id;
  IF NOT FOUND OR receipt IS DISTINCT FROM (SELECT to_jsonb(r) FROM completion_0285 r)
    OR independent IS DISTINCT FROM pg_temp.independent_state_0285()
  THEN RAISE EXCEPTION '0285 synthetic account row removal changed retained completion or other history'; END IF;
END
$success$;

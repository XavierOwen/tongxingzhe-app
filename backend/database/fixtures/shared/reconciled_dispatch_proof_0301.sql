CREATE FUNCTION pg_temp.mark_due_0301(requested_label text) RETURNS void LANGUAGE plpgsql AS $due$
DECLARE s record;
BEGIN
  SELECT * INTO STRICT s FROM scope_0280 WHERE label=requested_label;
  PERFORM app_private.request_account_deletion_v1(s.app_user_id,s.cycle);
  SET LOCAL session_replication_role=replica;
  UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
  WHERE deletion_request_id=s.cycle;
  UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
  WHERE request_id=s.cycle;
  SET LOCAL session_replication_role=origin;
END
$due$;

CREATE FUNCTION pg_temp.empty_clearance_0301() RETURNS boolean LANGUAGE sql AS $empty$
SELECT NOT (EXISTS(TABLE merge_clearance_keys_0280) OR EXISTS(TABLE bound_links_0280)
  OR EXISTS(TABLE project_groups_0280) OR EXISTS(TABLE institution_groups_0280))
$empty$;

CREATE FUNCTION pg_temp.reject_expiry_0301(expected text) RETURNS void LANGUAGE plpgsql AS $refuse$
DECLARE saved jsonb:=pg_temp.fixture_database_state(); versions jsonb:=pg_temp.row_versions_0290();
BEGIN
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,cycle) FROM scope_0280 WHERE label='due';
    RAISE EXCEPTION '0301 expiry accepted an unreconciled dispatch';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM IS DISTINCT FROM expected THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
    OR NOT pg_temp.empty_clearance_0301()
  THEN RAISE EXCEPTION '0301 rejected expiry changed facts, versions or authorization rows'; END IF;
END
$refuse$;

SAVEPOINT open_0301;
SELECT pg_temp.mark_due_0301('due');
SELECT pg_temp.reject_expiry_0301('0280 open merge generation requires an expiry policy');
ROLLBACK TO open_0301;

-- A real new request completes only the failed generation. The formerly
-- skipped ordinary root still has no later terminal receipt.
SAVEPOINT unresolved_0301;
DO $generation_only$
DECLARE a record; retry uuid:=gen_random_uuid(); result jsonb;
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO result
  FROM app_private.dispatch_assigned_personal_target_expiry_v1(a.app_user_id,a.workspace_id,a.project_id,retry) d;
  IF jsonb_array_length(result) IS DISTINCT FROM 1
    OR NOT result @> jsonb_build_array(jsonb_build_object('unit_kind','generation','outcome','expired',
      'unit_id',(SELECT generation_id FROM merges_0280 WHERE label='due' AND kind='institution')))
    OR app_private.personal_target_expiry_dispatch_receipt_valid_v1(a.app_user_id,retry) IS NOT TRUE
    OR EXISTS (SELECT FROM app_private.personal_target_merge_active_members_v1 WHERE workspace_id=a.workspace_id)
  THEN RAISE EXCEPTION '0301 expected actual generation-only retry'; END IF;
END
$generation_only$;
SAVEPOINT unresolved_due_0301;
SELECT pg_temp.mark_due_0301('due');
SELECT pg_temp.reject_expiry_0301('0280 inconsistent dispatch source');
ROLLBACK TO unresolved_due_0301;

-- Another ordinary target with an actual later success in the same account,
-- workspace and project cannot substitute for the original skipped root.
DO $wrong_root$
DECLARE a record; alternative uuid; retry uuid:=gen_random_uuid(); result jsonb;
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  SELECT (target->>'target_id')::uuid INTO STRICT alternative FROM app_data.create_promotion_target(
    a.app_user_id,a.workspace_id,a.project_id,'person','0301 independent ordinary target',NULL,NULL,'0301-other-root');
  UPDATE app_data.promotion_targets SET created_at=clock_timestamp()-interval '14 months' WHERE promotion_target_id=alternative;
  SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO result
  FROM app_private.dispatch_assigned_personal_target_expiry_v1(a.app_user_id,a.workspace_id,a.project_id,retry) d;
  IF jsonb_array_length(result) IS DISTINCT FROM 1 OR NOT result @> jsonb_build_array(
      jsonb_build_object('unit_kind','target','unit_id',alternative,'outcome','expired'))
    OR app_private.personal_target_expiry_dispatch_receipt_valid_v1(a.app_user_id,retry) IS NOT TRUE
    OR EXISTS (SELECT FROM dispatch_closure_0301 WHERE actor_app_user_id=a.app_user_id AND outcome='skipped' AND valid_source)
  THEN RAISE EXCEPTION '0301 unrelated success did not preserve unresolved identity'; END IF;
END
$wrong_root$;
SELECT pg_temp.mark_due_0301('due');
SELECT pg_temp.reject_expiry_0301('0280 inconsistent dispatch source');
ROLLBACK TO unresolved_0301;

SELECT pg_temp.retry_partial_dispatch_0300();
DO $verify$
DECLARE a record;
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  IF (SELECT count(*) FROM dispatch_closure_0301 p WHERE p.actor_app_user_id=a.app_user_id AND p.valid_source)<>5
    OR (SELECT count(*) FROM dispatch_closure_0301 p JOIN dispatch_evidence_0300 e ON e.request_id=p.ending_request_id AND e.label='due'
      WHERE p.actor_app_user_id=a.app_user_id AND p.valid_source AND
        ((p.outcome='failed' AND e.phase='generation-retry') OR (p.outcome='skipped' AND e.phase='target-retry')))<>2
  THEN RAISE EXCEPTION '0301 later actual terminal operations did not close both original non-success units'; END IF;
END
$verify$;

-- In the same fully terminal state, both default implementations still
-- reject. Restore the original routines only within this savepoint.
SAVEPOINT strict_0301;
DO $restore_strict$
DECLARE original text;
BEGIN
  SELECT definition INTO STRICT original FROM strict_clearance_0301;
  EXECUTE original;
  SELECT definition INTO STRICT original FROM functions_before_0301 WHERE name='app_private.purge_due_personal_workspace_v1(uuid,uuid)';
  EXECUTE original;
  BEGIN
    PERFORM pg_temp.clear_terminal_merge_0280(app_user_id,ARRAY[workspace_id],ARRAY[project_id]) FROM scope_0280 WHERE label='due';
    RAISE EXCEPTION '0301 default 0280 accepted original mixed parent';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'0280 inconsistent dispatch source' THEN RAISE; END IF;
  END;
END
$restore_strict$;
SELECT pg_temp.mark_due_0301('due');
SELECT pg_temp.reject_expiry_0301('personal workspace dependencies remain');
ROLLBACK TO strict_0301;

DO $corruptions$
DECLARE a record; issue text; another_project uuid; original uuid; target_retry uuid;
  saved jsonb:=pg_temp.fixture_database_state(); versions jsonb:=pg_temp.row_versions_0290();
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  SELECT request_id INTO STRICT original FROM dispatch_evidence_0300 WHERE label='due' AND phase='initial';
  SELECT request_id INTO STRICT target_retry FROM dispatch_evidence_0300 WHERE label='due' AND phase='target-retry';
  FOREACH issue IN ARRAY ARRAY['wrong project','success predates original completion','broken original successful child'] LOOP
    BEGIN
      IF issue='wrong project' THEN
        SELECT project_id INTO STRICT another_project FROM app_data.create_personal_project_context(
          'https://synthetic-0280.example.test',a.subject,'0301 unrelated project');
        PERFORM app_data.select_personal_project_context('https://synthetic-0280.example.test',a.subject,a.project_id);
      END IF;
      SET LOCAL session_replication_role=replica;
      CASE issue
        WHEN 'wrong project' THEN
          UPDATE app_private.personal_target_expiry_dispatch_requests_v1 SET project_id=another_project
          WHERE (actor_app_user_id,request_id)=(a.app_user_id,target_retry);
        WHEN 'success predates original completion' THEN
          UPDATE app_private.personal_target_expiry_dispatch_requests_v1 p SET completed_at_utc=q.selected_at_utc
          FROM app_private.personal_target_expiry_dispatch_requests_v1 q
          WHERE (p.actor_app_user_id,p.request_id,q.actor_app_user_id,q.request_id)=(a.app_user_id,original,a.app_user_id,target_retry);
        WHEN 'broken original successful child' THEN
          UPDATE app_private.personal_target_expiry_dispatch_units_v1 SET child_request_id=gen_random_uuid()
          WHERE (actor_app_user_id,request_id,outcome)=(a.app_user_id,original,'expired');
      END CASE;
      IF NOT FOUND THEN RAISE EXCEPTION '0301 missed actual source for %',issue; END IF;
      SET LOCAL session_replication_role=origin;
      IF app_private.personal_target_expiry_dispatch_receipt_valid_v1(a.app_user_id,original)
          IS DISTINCT FROM (issue<>'broken original successful child')
        OR app_private.personal_target_expiry_dispatch_receipt_valid_v1(a.app_user_id,target_retry) IS NOT TRUE
      THEN RAISE EXCEPTION '0301 fault changed more native receipt validity than expected: %',issue; END IF;
      PERFORM pg_temp.mark_due_0301('due');
      PERFORM pg_temp.reject_expiry_0301('0280 inconsistent dispatch source');
      RAISE EXCEPTION USING ERRCODE='P0311',MESSAGE='restore synthetic source';
    EXCEPTION WHEN SQLSTATE 'P0311' THEN NULL; END;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
      OR NOT pg_temp.empty_clearance_0301()
    THEN RAISE EXCEPTION '0301 full restoration after fault differs: %',issue; END IF;
  END LOOP;
END
$corruptions$;

SELECT pg_temp.mark_due_0301('due');
CREATE TEMP TABLE ready_0301 AS
SELECT pg_temp.fixture_database_state() AS state,pg_temp.row_versions_0290() AS versions;
SAVEPOINT late_failure_0301;
CREATE FUNCTION pg_temp.fail_workspace_0301() RETURNS trigger LANGUAGE plpgsql AS $fault$
DECLARE a record;
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  IF OLD.workspace_id=a.workspace_id THEN
    IF EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_requests_v1 WHERE actor_app_user_id=a.app_user_id)
      OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_units_v1 WHERE actor_app_user_id=a.app_user_id)
      OR EXISTS (SELECT FROM generation_refs_0280 WHERE actor_id=a.app_user_id OR workspace_id=a.workspace_id)
      OR EXISTS (SELECT FROM app_data.contacts WHERE workspace_id=a.workspace_id)
      OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=a.workspace_id)
      OR NOT pg_temp.empty_clearance_0301()
      OR NOT EXISTS (SELECT FROM app_private.account_contact_purge_completions_v1 WHERE deletion_request_id=a.cycle)
    THEN RAISE EXCEPTION '0301 last workspace fault did not follow all original dispatch and contact clearances'; END IF;
    RAISE EXCEPTION USING ERRCODE='P0301',MESSAGE='0301 simulated final workspace deletion failure';
  END IF;
  RETURN OLD;
END
$fault$;
CREATE TRIGGER fail_workspace_0301 BEFORE DELETE ON app_data.workspaces FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_workspace_0301();
DO $rollback$
BEGIN
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,cycle) FROM scope_0280 WHERE label='due';
    RAISE EXCEPTION '0301 missing last failure';
  EXCEPTION WHEN SQLSTATE 'P0301' THEN NULL; END;
  IF (SELECT state FROM ready_0301) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR (SELECT versions FROM ready_0301) IS DISTINCT FROM pg_temp.row_versions_0290()
    OR NOT pg_temp.empty_clearance_0301()
  THEN RAISE EXCEPTION '0301 last workspace failure left incomplete rollback'; END IF;
END
$rollback$;
ROLLBACK TO late_failure_0301;

CREATE TEMP TABLE independent_ids_0301 AS
SELECT app_user_id::text AS id FROM scope_0280 WHERE label<>'due'
UNION SELECT workspace_id::text FROM scope_0280 WHERE label<>'due'
UNION SELECT project_id::text FROM scope_0280 WHERE label<>'due'
UNION SELECT target_id::text FROM targets_0280 WHERE label<>'due'
UNION SELECT contact_id FROM contacts_0280 WHERE label<>'due'
UNION SELECT generation_id::text FROM merges_0280 WHERE label<>'due'
UNION SELECT preview_id::text FROM merges_0280 WHERE label<>'due'
UNION SELECT pending_fact_id::text FROM pending_0280 WHERE label<>'due';

CREATE FUNCTION pg_temp.independent_0301() RETURNS jsonb LANGUAGE sql AS $state$
SELECT jsonb_object_agg(relation_name,coalesce((
  SELECT jsonb_agg(doc ORDER BY doc::text) FROM jsonb_array_elements(contents) doc
  WHERE EXISTS (SELECT FROM independent_ids_0301 i WHERE position(to_jsonb(i.id)::text IN doc::text)>0)
),'[]'::jsonb))
FROM jsonb_each(pg_temp.fixture_database_state()) t(relation_name,contents)
$state$;

CREATE TEMP VIEW completion_0301 AS
SELECT to_jsonb(w) AS workspace,to_jsonb(c) AS contact,to_jsonb(m) AS membership,to_jsonb(g) AS governance,
  ARRAY[w.ctid,c.ctid,m.ctid,g.ctid] AS versions
FROM scope_0280 s JOIN app_private.personal_workspace_purge_completions_v1 w ON w.deletion_request_id=s.cycle
JOIN app_private.account_contact_purge_completions_v1 c USING(deletion_request_id)
JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id)
WHERE s.label='due';

DO $success$
DECLARE a record; b record; saved jsonb; versions jsonb; independent jsonb:=pg_temp.independent_0301();
  completed record; replay record; proof record; original record; result jsonb; receipt jsonb;
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  SELECT * INTO STRICT b FROM scope_0280 WHERE label='control';
  SELECT * INTO STRICT completed FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  SET CONSTRAINTS ALL IMMEDIATE;
  IF completed.deletion_request_id IS DISTINCT FROM a.cycle OR completed.workspace_purged_at_utc IS NULL
    OR completed.memberships_ended_at_utc IS NULL OR NOT pg_temp.empty_clearance_0301()
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_requests_v1 WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_units_v1 WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM generation_refs_0280 WHERE actor_id=a.app_user_id OR workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_receipts WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_audit_events WHERE actor_app_user_id=a.app_user_id)
    OR (SELECT count(*) FROM completion_0301)<>1 OR independent IS DISTINCT FROM pg_temp.independent_0301()
  THEN RAISE EXCEPTION '0301 complete retry history clearance changed independent data or left source rows'; END IF;

  saved:=pg_temp.fixture_database_state();
  versions:=pg_temp.row_versions_0290();
  SELECT to_jsonb(r) INTO STRICT receipt FROM completion_0301 r;
  SELECT * INTO STRICT replay FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  SELECT * INTO STRICT original FROM dispatch_evidence_0300 WHERE label='control' AND phase='initial';
  SELECT * INTO STRICT proof FROM pg_temp.dispatch_snapshot_0300(b.app_user_id,original.request_id);
  SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO result
  FROM app_private.dispatch_assigned_personal_target_expiry_v1(b.app_user_id,b.workspace_id,b.project_id,original.request_id) d;
  IF replay IS DISTINCT FROM completed OR receipt IS DISTINCT FROM (SELECT to_jsonb(r) FROM completion_0301 r)
    OR (proof.parent_row,proof.units) IS DISTINCT FROM (original.parent_row,original.units) OR result IS DISTINCT FROM original.result
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0301 account expiry or independent same-number dispatch replay wrote data'; END IF;

  IF (SELECT jsonb_object_agg(table_name,reference_count) FROM pg_temp.direct_account_fk_counts_0254(a.app_user_id))
    IS DISTINCT FROM '{"external_identities":1}'::jsonb
  THEN RAISE EXCEPTION '0301 residual direct account references'; END IF;
  DELETE FROM app_data.external_identities WHERE app_user_id=a.app_user_id;
  DELETE FROM app_data.app_users WHERE app_user_id=a.app_user_id;
  IF NOT FOUND OR receipt IS DISTINCT FROM (SELECT to_jsonb(r) FROM completion_0301 r)
    OR independent IS DISTINCT FROM pg_temp.independent_0301()
  THEN RAISE EXCEPTION '0301 synthetic account removal changed receipts or independent facts'; END IF;
END
$success$;

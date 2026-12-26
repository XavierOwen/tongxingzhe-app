CREATE FUNCTION pg_temp.replay_dispatch_0303(requested_label text) RETURNS void LANGUAGE plpgsql AS $replay$
DECLARE a record; original record; actual record; result jsonb;
  saved jsonb:=pg_temp.fixture_database_state(); versions jsonb:=pg_temp.row_versions_0290();
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label=requested_label;
  FOR original IN SELECT * FROM dispatch_evidence_0300 WHERE label=requested_label ORDER BY phase LOOP
    SELECT * INTO STRICT actual FROM pg_temp.dispatch_snapshot_0300(a.app_user_id,original.request_id);
    SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO result
    FROM app_private.dispatch_assigned_personal_target_expiry_v1(a.app_user_id,a.workspace_id,a.project_id,original.request_id) d;
    IF (actual.parent_row,actual.units) IS DISTINCT FROM (original.parent_row,original.units)
      OR result IS DISTINCT FROM original.result
      OR app_private.personal_target_expiry_dispatch_receipt_valid_v1(a.app_user_id,original.request_id) IS NOT TRUE
    THEN RAISE EXCEPTION '0303 actual %/% parent, children or replay changed',requested_label,original.phase; END IF;
  END LOOP;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0303 exact dispatch replay wrote rows'; END IF;
END
$replay$;

DO $native$
DECLARE a record; x record; first_parent record; later_parent record; original_child record; replay timestamptz;
  saved jsonb:=pg_temp.fixture_database_state(); versions jsonb:=pg_temp.row_versions_0290();
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  SELECT * INTO STRICT x FROM split_after_failure_0303;
  SELECT p.* INTO STRICT first_parent FROM app_private.personal_target_expiry_dispatch_requests_v1 p
  JOIN dispatch_evidence_0300 d USING(request_id)
  WHERE p.actor_app_user_id=a.app_user_id AND (d.label,d.phase)=('due','initial');
  SELECT * INTO STRICT later_parent FROM app_private.personal_target_expiry_dispatch_requests_v1
  WHERE (actor_app_user_id,request_id)=(a.app_user_id,x.dispatch_request_id);
  SELECT * INTO STRICT original_child FROM app_private.personal_target_expiry_dispatch_units_v1
  WHERE (actor_app_user_id,request_id,generation_id)=(a.app_user_id,first_parent.request_id,x.generation_id);
  IF original_child.outcome<>'failed' OR original_child.failure_code<>'integrity_failure' OR original_child.failure_sqlstate<>'55000'
    OR original_child.processed_at_utc IS NOT NULL
    OR (first_parent.workspace_id,first_parent.project_id) IS DISTINCT FROM (later_parent.workspace_id,later_parent.project_id)
    OR x.confirmed_at<=first_parent.completed_at_utc OR later_parent.selected_at_utc<=x.confirmed_at
    OR (SELECT to_jsonb(e) FROM app_private.personal_target_merge_end_events_v1 e WHERE e.generation_id=x.generation_id)
      IS DISTINCT FROM x.ending_row
    OR (SELECT to_jsonb(r) FROM app_private.personal_merge_mixed_resolution_requests_v1 r
      WHERE (r.actor_app_user_id,r.request_id)=(a.app_user_id,x.split_request_id)) IS DISTINCT FROM x.confirmation_row
    OR (x.ending_row->>'operation',x.ending_row->>'reason',x.ending_row->>'request_id')
      IS DISTINCT FROM ('personal_target_known_source_merge_end','known_source_split',x.split_request_id::text)
    OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_units_v1 u
      WHERE (u.actor_app_user_id,u.generation_id,u.outcome)=(a.app_user_id,x.generation_id,'expired'))
    OR (SELECT count(*) FROM app_private.personal_target_expiry_dispatch_units_v1 u
      JOIN app_data.promotion_target_retention_events e ON (e.promotion_target_id,e.actor_app_user_id,e.occurred_at)
        =(u.promotion_target_id,u.actor_app_user_id,u.processed_at_utc)
      WHERE (u.actor_app_user_id,u.request_id,u.outcome)=(a.app_user_id,x.dispatch_request_id,'expired')
        AND u.generation_id IS NULL AND u.promotion_target_id IN (x.first_target,x.second_target,x.skipped_target)
        AND e.workspace_id=a.workspace_id AND e.event_type='anonymized' AND e.reason='retention_expired'
        AND e.mutation_id='owner-expiry-v1:'||u.child_request_id::text)<>3
    OR EXISTS (SELECT FROM app_data.promotion_target_retention_events e
      WHERE e.promotion_target_id IN (x.first_target,x.second_target) AND starts_with(e.mutation_id,'merge-expired:'))
    OR EXISTS (SELECT FROM app_private.personal_target_merge_active_members_v1 WHERE workspace_id=a.workspace_id)
    OR (SELECT count(*) FROM app_data.promotion_targets WHERE workspace_id=a.workspace_id AND status='anonymized')<>5
    OR (SELECT count(*) FROM app_data.contact_target_links l WHERE l.contact_id=x.contact_id
      AND l.merge_generation_id=x.generation_id AND l.promotion_target_id IN (x.first_target,x.second_target))<>2
    OR EXISTS (SELECT FROM pending_0280 p JOIN app_private.personal_merge_unassigned_contact_purges_v1 q USING(pending_fact_id)
      WHERE p.generation_id=x.generation_id)
    OR EXISTS (SELECT FROM pending_0280 p JOIN app_private.personal_merge_unassigned_project_relationship_purges_v1 q USING(pending_fact_id)
      WHERE p.generation_id=x.generation_id)
    OR NOT EXISTS (SELECT FROM pending_0280 p JOIN app_private.personal_merge_contact_history_applications_v1 r USING(pending_fact_id)
      WHERE p.generation_id=x.generation_id AND r.request_id=x.split_request_id AND r.source_target_id=x.second_target)
    OR NOT EXISTS (SELECT FROM pending_0280 p JOIN app_private.personal_merge_project_relationship_history_applications_v1 r USING(pending_fact_id)
      WHERE p.generation_id=x.generation_id AND r.request_id=x.split_request_id AND r.source_target_id=x.second_target)
    OR app_private.personal_merge_mixed_resolution_proof_v1(a.app_user_id,x.split_request_id) IS NOT FALSE
  THEN RAISE EXCEPTION '0303 failed generation, original split or later ordinary expiry evidence differs'; END IF;
  replay:=app_private.confirm_personal_merge_mixed_resolutions_v1(a.app_user_id,a.workspace_id,a.project_id,x.split_request_id,x.generation_id,
    x.known_fingerprint,x.contact_fingerprint,x.project_fingerprint,x.resolution_fingerprint,
    x.contact_assignments,x.contact_choices,x.project_assignments,x.project_choices);
  IF replay IS DISTINCT FROM x.confirmed_at OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0303 exact original mixed split replay wrote rows or changed its result'; END IF;
  PERFORM pg_temp.replay_dispatch_0303('due');
  PERFORM pg_temp.replay_dispatch_0303('control');
END
$native$;

SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM scope_0280 WHERE label='due';
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id=(SELECT cycle FROM scope_0280 WHERE label='due');
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM scope_0280 WHERE label='due');
SET LOCAL session_replication_role=origin;
SET CONSTRAINTS ALL IMMEDIATE;
CREATE TEMP TABLE facts_before_0303 AS
SELECT pg_temp.fixture_database_state() AS state,pg_temp.row_versions_0290() AS versions;

CREATE FUNCTION pg_temp.reject_expiry_0303(expected text) RETURNS void LANGUAGE plpgsql AS $reject$
BEGIN
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,cycle) FROM scope_0280 WHERE label='due';
    RAISE EXCEPTION '0303 account expiry accepted the generation that ended by split';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM IS DISTINCT FROM expected THEN RAISE; END IF;
  END;
  IF (SELECT state FROM facts_before_0303) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR (SELECT versions FROM facts_before_0303) IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0303 rejected account expiry changed facts or row versions'; END IF;
END
$reject$;
SELECT pg_temp.reject_expiry_0303('personal workspace dependencies remain');

CREATE TEMP VIEW functions_0303 AS
SELECT p.oid,pg_get_functiondef(p.oid) AS definition,p.proowner,p.proacl
FROM pg_proc p WHERE p.oid IN (
  'app_private.reject_personal_target_merge_history_mutation_v1()'::regprocedure,
  'app_data.reject_promotion_target_audit_mutation()'::regprocedure,
  'app_private.purge_due_personal_workspace_v1(uuid,uuid)'::regprocedure,
  'app_private.expire_due_account_workspace_and_memberships_v1(uuid,uuid)'::regprocedure
);
CREATE TEMP TABLE functions_before_0303 AS TABLE functions_0303;

SAVEPOINT candidate_0303;
\set combined_personal_0285 true
\ir terminal_merge_clearance_0280.sql
\unset combined_personal_0285
DO $strict$
BEGIN
  BEGIN
    PERFORM pg_temp.clear_terminal_merge_0280(app_user_id,ARRAY[workspace_id],ARRAY[project_id]) FROM scope_0280 WHERE label='due';
    RAISE EXCEPTION '0303 default 0280 accepted a split generation as a retention generation';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'0280 inconsistent terminal merge source' THEN RAISE; END IF;
  END;
  IF (SELECT state FROM facts_before_0303) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR (SELECT versions FROM facts_before_0303) IS DISTINCT FROM pg_temp.row_versions_0290()
    OR EXISTS(TABLE merge_clearance_keys_0280)
  THEN RAISE EXCEPTION '0303 default 0280 refusal left changes'; END IF;
END
$strict$;

\ir reconciled_dispatch_clearance_0301.sql
DO $closure$
DECLARE actor uuid:=(SELECT app_user_id FROM scope_0280 WHERE label='due'); x record;
BEGIN
  SELECT * INTO STRICT x FROM split_after_failure_0303;
  IF (SELECT count(*) FROM dispatch_closure_0301 WHERE actor_app_user_id=actor AND valid_source)<>5
    OR NOT EXISTS (SELECT FROM dispatch_closure_0301 p WHERE p.actor_app_user_id=actor AND p.outcome='failed'
      AND p.generation_id=x.generation_id AND p.valid_source IS NOT TRUE AND p.ending_request_id IS NULL)
    OR (SELECT count(*) FROM dispatch_closure_0301 p WHERE (p.actor_app_user_id,p.request_id,p.outcome)
      =(actor,x.dispatch_request_id,'expired') AND p.promotion_target_id IN (x.first_target,x.second_target) AND p.valid_source)<>2
    OR NOT EXISTS (SELECT FROM dispatch_closure_0301 p WHERE p.actor_app_user_id=actor AND p.outcome='skipped'
      AND p.promotion_target_id=x.skipped_target AND p.ending_request_id=x.dispatch_request_id AND p.valid_source)
  THEN RAISE EXCEPTION '0303 same-kind proof did not distinguish the old failure from its members and the ordinary skip'; END IF;
END
$closure$;

CREATE FUNCTION pg_temp.unexpected_workspace_0303() RETURNS trigger LANGUAGE plpgsql AS $fault$
BEGIN
  IF OLD.workspace_id=(SELECT workspace_id FROM scope_0280 WHERE label='due') THEN
    RAISE EXCEPTION USING ERRCODE='P0303',MESSAGE='0303 unsupported split history reached the final workspace delete';
  END IF;
  RETURN OLD;
END
$fault$;
CREATE TRIGGER unexpected_workspace_0303 BEFORE DELETE ON app_data.workspaces
FOR EACH ROW EXECUTE FUNCTION pg_temp.unexpected_workspace_0303();
SELECT pg_temp.reject_expiry_0303('0280 inconsistent terminal merge source');
SELECT pg_temp.replay_dispatch_0303('control');
DO $local_keys$
BEGIN
  IF EXISTS(TABLE merge_clearance_keys_0280) OR EXISTS(TABLE bound_links_0280)
    OR EXISTS(TABLE project_groups_0280) OR EXISTS(TABLE institution_groups_0280)
    OR (SELECT state FROM facts_before_0303) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR (SELECT versions FROM facts_before_0303) IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0303 candidate refusal and independent replay left data or proof rows'; END IF;
END
$local_keys$;

ROLLBACK TO candidate_0303;
DO $rollback$
BEGIN
  IF EXISTS(TABLE functions_before_0303 EXCEPT TABLE functions_0303)
    OR (SELECT state FROM facts_before_0303) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR (SELECT versions FROM facts_before_0303) IS DISTINCT FROM pg_temp.row_versions_0290()
    OR to_regclass('pg_temp.merge_clearance_keys_0280') IS NOT NULL OR to_regclass('pg_temp.dispatch_closure_0301') IS NOT NULL
    OR to_regprocedure('pg_temp.unexpected_workspace_0303()') IS NOT NULL
  THEN RAISE EXCEPTION '0303 candidate structure, factual state or versions did not roll back'; END IF;
END
$rollback$;

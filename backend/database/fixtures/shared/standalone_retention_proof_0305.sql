CREATE FUNCTION pg_temp.replay_dispatch_0305(requested_label text) RETURNS void LANGUAGE plpgsql AS $replay$
DECLARE a record; original record; actual record; result jsonb;
  saved jsonb:=pg_temp.fixture_database_state(); versions jsonb:=pg_temp.row_versions_0290();
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label=requested_label;
  SELECT * INTO STRICT original FROM dispatch_evidence_0300 WHERE label=requested_label AND phase='initial';
  SELECT * INTO STRICT actual FROM pg_temp.dispatch_snapshot_0300(a.app_user_id,original.request_id);
  SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO result
  FROM app_private.dispatch_assigned_personal_target_expiry_v1(a.app_user_id,a.workspace_id,a.project_id,original.request_id) d;
  IF (actual.parent_row,actual.units) IS DISTINCT FROM (original.parent_row,original.units)
    OR result IS DISTINCT FROM original.result
    OR app_private.personal_target_expiry_dispatch_receipt_valid_v1(a.app_user_id,original.request_id) IS NOT TRUE
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0305 independent % original dispatch replay, proof or versions changed',requested_label; END IF;
END
$replay$;

DO $native$
DECLARE a record; x record; old_parent record; ending record; event record; replay jsonb;
  saved jsonb:=pg_temp.fixture_database_state(); versions jsonb:=pg_temp.row_versions_0290();
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  SELECT * INTO STRICT x FROM standalone_0305;
  SELECT r.* INTO STRICT old_parent FROM app_private.personal_target_expiry_dispatch_requests_v1 r
  JOIN dispatch_evidence_0300 d USING(request_id)
  WHERE r.actor_app_user_id=a.app_user_id AND d.label='due' AND d.phase='initial';
  SELECT e.*,jsonb_build_array(to_jsonb(e),e.ctid,e.xmin::text) AS snapshot INTO STRICT ending
  FROM app_private.personal_target_merge_end_events_v1 e WHERE e.generation_id=x.generation_id;
  SELECT e.*,jsonb_build_array(to_jsonb(e),e.ctid,e.xmin::text) AS snapshot INTO STRICT event
  FROM app_data.promotion_target_retention_events e
  WHERE (e.actor_app_user_id,e.promotion_target_id,e.mutation_id)=(a.app_user_id,x.ordinary_target,x.ordinary_mutation_id);

  IF (ending.actor_app_user_id,ending.workspace_id,ending.project_id,ending.request_id)
      IS DISTINCT FROM (a.app_user_id,old_parent.workspace_id,old_parent.project_id,x.generation_request_id)
    OR ending.snapshot IS DISTINCT FROM x.generation_receipt OR event.snapshot IS DISTINCT FROM x.ordinary_receipt
    OR ending.ended_at_utc<=old_parent.completed_at_utc OR event.occurred_at<=old_parent.completed_at_utc
    OR event.workspace_id<>old_parent.workspace_id OR event.event_type<>'anonymized' OR event.reason<>'retention_expired'
    OR (event.snapshot->0) ? 'project_id'
    OR (SELECT count(*) FROM app_private.personal_target_expiry_dispatch_requests_v1 WHERE actor_app_user_id=a.app_user_id)<>1
    OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_units_v1 u WHERE u.actor_app_user_id=a.app_user_id
      AND (u.child_request_id=x.generation_request_id OR (u.outcome='expired' AND
        (u.generation_id=x.generation_id OR u.promotion_target_id=x.ordinary_target))))
    OR (SELECT count(*) FROM merges_0280 m JOIN generation_proofs_0280 g USING(generation_id)
      JOIN activation_proofs_0280 v USING(generation_id)
      WHERE m.label IN ('due','control') AND g.valid_source AND v.valid_source)<>4
    OR (SELECT count(*) FROM pending_0280 p JOIN terminal_pending_0280 t USING(pending_fact_id)
      WHERE p.label IN ('due','control') AND t.valid_source)<>8
    OR EXISTS (SELECT FROM app_private.personal_target_merge_active_members_v1 WHERE workspace_id=a.workspace_id)
    OR (SELECT count(*) FROM app_data.promotion_targets WHERE workspace_id=a.workspace_id AND status='anonymized')<>5
    OR (SELECT count(*) FROM app_data.promotion_target_retention_events e WHERE e.promotion_target_id IN (x.first_target,x.second_target)
      AND (e.actor_app_user_id,e.workspace_id,e.event_type,e.reason,e.occurred_at)
        =(a.app_user_id,a.workspace_id,'anonymized','retention_expired',x.ended_at)
      AND e.mutation_id='merge-expired:'||x.generation_request_id::text||':'||e.promotion_target_id::text)<>2
  THEN RAISE EXCEPTION '0305 independent endings do not match the original same roots and native evidence'; END IF;

  IF app_private.expire_known_source_personal_target_merge_generation_v1(a.app_user_id,a.workspace_id,a.project_id,
    x.generation_request_id,x.generation_id) IS DISTINCT FROM x.ended_at
  THEN RAISE EXCEPTION '0305 standalone generation replay returned a different ending'; END IF;
  SELECT r.result INTO STRICT replay FROM app_data.apply_promotion_target_retention_action(a.app_user_id,a.workspace_id,a.project_id,
    x.ordinary_target,'anonymize','retention_expired',x.ordinary_mutation_id) r;
  IF replay IS DISTINCT FROM (x.ordinary_result||'{"duplicate":true}'::jsonb)
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0305 standalone replay did not retain receipt and row versions'; END IF;
  PERFORM pg_temp.replay_dispatch_0305('due');
  PERFORM pg_temp.replay_dispatch_0305('control');
END
$native$;

-- The earlier generation's receipt binds the project. The ordinary
-- retention event does not: its exact replay is also allowed in a second
-- actual project in the same personal workspace.
SAVEPOINT alternate_project_0305;
DO $project_boundary$
DECLARE a record; x record; alternate uuid; saved jsonb; versions jsonb; replay jsonb;
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  SELECT * INTO STRICT x FROM standalone_0305;
  SELECT project_id INTO STRICT alternate FROM app_data.create_personal_project_context(
    'https://synthetic-0280.example.test',a.subject,'0305 second personal project');
  IF alternate=a.project_id OR NOT EXISTS (SELECT FROM app_data.user_current_projects c
    JOIN app_data.projects p USING(project_id)
    WHERE (c.app_user_id,c.project_id,p.workspace_id)=(a.app_user_id,alternate,a.workspace_id))
  THEN RAISE EXCEPTION '0305 actual second personal project was not selected'; END IF;
  saved:=pg_temp.fixture_database_state();
  versions:=pg_temp.row_versions_0290();
  SELECT r.result INTO STRICT replay FROM app_data.apply_promotion_target_retention_action(a.app_user_id,a.workspace_id,alternate,
    x.ordinary_target,'anonymize','retention_expired',x.ordinary_mutation_id) r;
  IF replay IS DISTINCT FROM (x.ordinary_result||'{"duplicate":true}'::jsonb)
  THEN RAISE EXCEPTION '0305 second-project ordinary replay unexpectedly required original project'; END IF;
  BEGIN
    PERFORM app_private.expire_known_source_personal_target_merge_generation_v1(a.app_user_id,a.workspace_id,alternate,
      x.generation_request_id,x.generation_id);
    RAISE EXCEPTION '0305 generation-ending replay ignored its original project';
  EXCEPTION WHEN unique_violation THEN
    IF SQLERRM<>'known-source personal target merge expiry request was reused' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0305 second-project replay or refusal wrote evidence'; END IF;
END
$project_boundary$;
ROLLBACK TO alternate_project_0305;

SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM scope_0280 WHERE label='due';
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id=(SELECT cycle FROM scope_0280 WHERE label='due');
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM scope_0280 WHERE label='due');
SET LOCAL session_replication_role=origin;
SET CONSTRAINTS ALL IMMEDIATE;
CREATE TEMP TABLE facts_before_0305 AS
SELECT pg_temp.fixture_database_state() AS state,pg_temp.row_versions_0290() AS versions;

CREATE FUNCTION pg_temp.reject_expiry_0305(expected text) RETURNS void LANGUAGE plpgsql AS $reject$
BEGIN
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,cycle) FROM scope_0280 WHERE label='due';
    RAISE EXCEPTION '0305 account expiry unexpectedly used independent endings as dispatch closure';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM IS DISTINCT FROM expected THEN RAISE; END IF;
  END;
  IF (SELECT state FROM facts_before_0305) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR (SELECT versions FROM facts_before_0305) IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0305 rejected expiry changed data or row versions'; END IF;
END
$reject$;
SELECT pg_temp.reject_expiry_0305('personal workspace dependencies remain');

CREATE TEMP VIEW functions_0305 AS
SELECT p.oid,pg_get_functiondef(p.oid) AS definition,p.proowner,p.proacl
FROM pg_proc p WHERE p.oid IN (
  'app_private.reject_personal_target_merge_history_mutation_v1()'::regprocedure,
  'app_data.reject_promotion_target_audit_mutation()'::regprocedure,
  'app_private.purge_due_personal_workspace_v1(uuid,uuid)'::regprocedure,
  'app_private.expire_due_account_workspace_and_memberships_v1(uuid,uuid)'::regprocedure
);
CREATE TEMP TABLE functions_before_0305 AS TABLE functions_0305;

SAVEPOINT candidate_0305;
\set combined_personal_0285 true
\ir terminal_merge_clearance_0280.sql
\unset combined_personal_0285
DO $strict$
BEGIN
  BEGIN
    PERFORM pg_temp.clear_terminal_merge_0280(app_user_id,ARRAY[workspace_id],ARRAY[project_id]) FROM scope_0280 WHERE label='due';
    RAISE EXCEPTION '0305 default 0280 accepted original non-success units';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'0280 inconsistent dispatch source' THEN RAISE; END IF;
  END;
  IF (SELECT state FROM facts_before_0305) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR (SELECT versions FROM facts_before_0305) IS DISTINCT FROM pg_temp.row_versions_0290()
    OR EXISTS(TABLE merge_clearance_keys_0280)
  THEN RAISE EXCEPTION '0305 default 0280 refusal left changes'; END IF;
END
$strict$;

\ir reconciled_dispatch_clearance_0301.sql
DO $closure$
DECLARE actor uuid:=(SELECT app_user_id FROM scope_0280 WHERE label='due'); x record;
BEGIN
  SELECT * INTO STRICT x FROM standalone_0305;
  IF (SELECT count(*) FROM dispatch_closure_0301 WHERE actor_app_user_id=actor AND valid_source)<>1
    OR NOT EXISTS (SELECT FROM dispatch_closure_0301 p WHERE p.actor_app_user_id=actor AND p.outcome='failed'
      AND p.generation_id=x.generation_id AND p.valid_source IS NOT TRUE AND p.ending_request_id IS NULL)
    OR NOT EXISTS (SELECT FROM dispatch_closure_0301 p WHERE p.actor_app_user_id=actor AND p.outcome='skipped'
      AND p.promotion_target_id=x.ordinary_target AND p.valid_source IS NOT TRUE AND p.ending_request_id IS NULL)
  THEN RAISE EXCEPTION '0305 original candidate treated a standalone ending as a later dispatch unit'; END IF;
END
$closure$;
SELECT pg_temp.reject_expiry_0305('0280 inconsistent dispatch source');
SELECT pg_temp.replay_dispatch_0305('control');
DO $local_keys$
BEGIN
  IF EXISTS(TABLE merge_clearance_keys_0280) OR EXISTS(TABLE bound_links_0280)
    OR EXISTS(TABLE project_groups_0280) OR EXISTS(TABLE institution_groups_0280)
    OR (SELECT state FROM facts_before_0305) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR (SELECT versions FROM facts_before_0305) IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0305 candidate refusal or control replay left data or proof rows'; END IF;
END
$local_keys$;

ROLLBACK TO candidate_0305;
DO $rollback$
BEGIN
  IF EXISTS(TABLE functions_before_0305 EXCEPT TABLE functions_0305)
    OR (SELECT state FROM facts_before_0305) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR (SELECT versions FROM facts_before_0305) IS DISTINCT FROM pg_temp.row_versions_0290()
    OR to_regclass('pg_temp.merge_clearance_keys_0280') IS NOT NULL OR to_regclass('pg_temp.dispatch_closure_0301') IS NOT NULL
    OR to_regprocedure('pg_temp.clear_terminal_merge_0280(uuid,uuid[],uuid[])') IS NOT NULL
  THEN RAISE EXCEPTION '0305 candidate structure, history or versions did not roll back'; END IF;
END
$rollback$;

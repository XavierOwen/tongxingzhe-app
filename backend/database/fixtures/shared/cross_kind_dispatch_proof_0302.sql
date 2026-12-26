CREATE FUNCTION pg_temp.replay_cross_kind_0302(requested_label text) RETURNS void LANGUAGE plpgsql AS $replay$
DECLARE a record; proof record; original record; result jsonb;
  saved jsonb:=pg_temp.fixture_database_state(); versions jsonb:=pg_temp.row_versions_0290();
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label=requested_label;
  FOR original IN SELECT * FROM dispatch_evidence_0300 WHERE label=requested_label ORDER BY phase LOOP
    SELECT * INTO STRICT proof FROM pg_temp.dispatch_snapshot_0300(a.app_user_id,original.request_id);
    SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO result
    FROM app_private.dispatch_assigned_personal_target_expiry_v1(a.app_user_id,a.workspace_id,a.project_id,original.request_id) d;
    IF (proof.parent_row,proof.units) IS DISTINCT FROM (original.parent_row,original.units)
      OR result IS DISTINCT FROM original.result
      OR app_private.personal_target_expiry_dispatch_receipt_valid_v1(a.app_user_id,original.request_id) IS NOT TRUE
    THEN RAISE EXCEPTION '0302 original %/% dispatch replay, proof or row versions changed',requested_label,original.phase; END IF;
  END LOOP;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0302 exact dispatch replays wrote data'; END IF;
END
$replay$;

DO $native$
DECLARE a record; x record; old_parent record; new_parent record; retained record;
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  SELECT * INTO STRICT x FROM cross_kind_0302;
  SELECT p.* INTO STRICT old_parent FROM app_private.personal_target_expiry_dispatch_requests_v1 p
  JOIN dispatch_evidence_0300 d USING(request_id)
  WHERE p.actor_app_user_id=a.app_user_id AND d.label='due' AND d.phase='initial';
  SELECT * INTO STRICT new_parent FROM app_private.personal_target_expiry_dispatch_requests_v1
  WHERE (actor_app_user_id,request_id)=(a.app_user_id,x.dispatch_request_id);
  SELECT * INTO STRICT retained FROM app_private.personal_target_expiry_dispatch_units_v1
  WHERE (actor_app_user_id,request_id,generation_id)=(a.app_user_id,x.dispatch_request_id,x.generation_id);
  IF (SELECT count(*) FROM dispatch_evidence_0300 WHERE label='due')<>3
    OR (SELECT count(*) FROM dispatch_evidence_0300 WHERE label='control')<>1
    OR (SELECT count(*) FROM merges_0280 m JOIN generation_proofs_0280 g USING(generation_id)
      JOIN activation_proofs_0280 v USING(generation_id)
      WHERE m.label IN ('due','control') AND g.valid_source AND v.valid_source)<>5
    OR (SELECT count(*) FROM pending_0280 p JOIN terminal_pending_0280 t USING(pending_fact_id)
      WHERE p.label IN ('due','control') AND t.valid_source)<>8
    OR EXISTS (SELECT FROM app_private.personal_target_merge_active_members_v1 WHERE workspace_id=a.workspace_id)
    OR (SELECT count(*) FROM app_data.promotion_targets WHERE workspace_id=a.workspace_id AND status='anonymized')<>6
    OR (old_parent.workspace_id,old_parent.project_id) IS DISTINCT FROM (new_parent.workspace_id,new_parent.project_id)
    OR new_parent.selected_at_utc<=old_parent.completed_at_utc
    OR retained.outcome<>'expired' OR retained.processed_at_utc>=x.former_target_due_at
    OR NOT EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_units_v1 u WHERE (u.actor_app_user_id,u.request_id,
      u.promotion_target_id,u.outcome,u.failure_code)=(a.app_user_id,old_parent.request_id,x.skipped_target,'skipped','not_due'))
    OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_units_v1 u
      WHERE (u.actor_app_user_id,u.promotion_target_id,u.outcome)=(a.app_user_id,x.skipped_target,'expired'))
    OR (SELECT count(*) FROM app_private.personal_target_merge_generation_members_v1 m
      WHERE m.generation_id=x.generation_id AND m.promotion_target_id IN (x.skipped_target,x.partner_target))<>2
    OR (SELECT count(*) FROM app_data.promotion_target_retention_events e
      WHERE e.promotion_target_id IN (x.skipped_target,x.partner_target)
        AND (e.actor_app_user_id,e.workspace_id,e.event_type,e.reason,e.occurred_at)
          =(a.app_user_id,a.workspace_id,'anonymized','retention_expired',retained.processed_at_utc)
        AND e.mutation_id='merge-expired:'||retained.child_request_id::text||':'||e.promotion_target_id::text)<>2
    OR EXISTS (SELECT FROM app_data.promotion_target_retention_events e
      WHERE e.promotion_target_id=x.skipped_target AND starts_with(e.mutation_id,'owner-expiry-v1:'))
    OR NOT EXISTS (SELECT FROM app_data.contact_target_links l WHERE (l.contact_id,l.promotion_target_id,l.merge_generation_id)
      =(x.contact_id,x.skipped_target,x.generation_id))
  THEN RAISE EXCEPTION '0302 cross-kind terminal evidence disagrees with original ordinary skip'; END IF;
  PERFORM pg_temp.replay_cross_kind_0302('due');
  PERFORM pg_temp.replay_cross_kind_0302('control');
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
CREATE TEMP TABLE facts_before_0302 AS
SELECT pg_temp.fixture_database_state() AS state,pg_temp.row_versions_0290() AS versions;

CREATE FUNCTION pg_temp.reject_cross_kind_0302(expected text) RETURNS void LANGUAGE plpgsql AS $reject$
BEGIN
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,cycle) FROM scope_0280 WHERE label='due';
    RAISE EXCEPTION '0302 expiry unexpectedly treated a different dispatch kind as closure';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM IS DISTINCT FROM expected THEN RAISE; END IF;
  END;
  IF (SELECT state FROM facts_before_0302) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR (SELECT versions FROM facts_before_0302) IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0302 rejected account expiry changed facts or row versions'; END IF;
END
$reject$;

SELECT pg_temp.reject_cross_kind_0302('personal workspace dependencies remain');
CREATE TEMP VIEW functions_0302 AS
SELECT p.oid,pg_get_functiondef(p.oid) AS definition,p.proowner,p.proacl
FROM pg_proc p WHERE p.oid IN (
  'app_private.reject_personal_target_merge_history_mutation_v1()'::regprocedure,
  'app_data.reject_promotion_target_audit_mutation()'::regprocedure,
  'app_private.purge_due_personal_workspace_v1(uuid,uuid)'::regprocedure,
  'app_private.expire_due_account_workspace_and_memberships_v1(uuid,uuid)'::regprocedure
);
CREATE TEMP TABLE functions_before_0302 AS TABLE functions_0302;

SAVEPOINT candidate_0302;
\set combined_personal_0285 true
\ir terminal_merge_clearance_0280.sql
\unset combined_personal_0285
DO $strict$
BEGIN
  BEGIN
    PERFORM pg_temp.clear_terminal_merge_0280(app_user_id,ARRAY[workspace_id],ARRAY[project_id]) FROM scope_0280 WHERE label='due';
    RAISE EXCEPTION '0302 default 0280 accepted the original mixed dispatch';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'0280 inconsistent dispatch source' THEN RAISE; END IF;
  END;
  IF (SELECT state FROM facts_before_0302) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR (SELECT versions FROM facts_before_0302) IS DISTINCT FROM pg_temp.row_versions_0290()
    OR EXISTS(TABLE merge_clearance_keys_0280)
  THEN RAISE EXCEPTION '0302 strict source refusal left changes'; END IF;
END
$strict$;

-- Use the original 0301 same-kind proof unchanged. The new generation's
-- successful receipt and the genuine retry of the old failure are valid.
\ir reconciled_dispatch_clearance_0301.sql
DO $closure$
DECLARE actor uuid:=(SELECT app_user_id FROM scope_0280 WHERE label='due'); source_row record;
BEGIN
  SELECT * INTO STRICT source_row FROM cross_kind_0302;
  IF (SELECT count(*) FROM dispatch_closure_0301 WHERE actor_app_user_id=actor AND valid_source)<>4
    OR NOT EXISTS (SELECT FROM dispatch_closure_0301 p JOIN dispatch_evidence_0300 d ON d.request_id=p.ending_request_id
      WHERE p.actor_app_user_id=actor AND p.outcome='failed' AND p.valid_source AND d.label='due' AND d.phase='generation-retry')
    OR NOT EXISTS (SELECT FROM dispatch_closure_0301 p WHERE p.actor_app_user_id=actor AND p.request_id=source_row.dispatch_request_id
      AND p.generation_id=source_row.generation_id AND p.outcome='expired' AND p.valid_source)
    OR NOT EXISTS (SELECT FROM dispatch_closure_0301 p WHERE p.actor_app_user_id=actor
      AND p.promotion_target_id=source_row.skipped_target AND p.outcome='skipped' AND p.valid_source IS NOT TRUE
      AND p.ending_request_id IS NULL)
  THEN RAISE EXCEPTION '0302 same-kind matcher incorrectly resolved or rejected a unit'; END IF;
END
$closure$;

-- A lawful refusal does not reach the last workspace delete. If the
-- experimental hook ever attempts it, this different error fails the test.
CREATE FUNCTION pg_temp.unexpected_workspace_0302() RETURNS trigger LANGUAGE plpgsql AS $fault$
BEGIN
  IF OLD.workspace_id=(SELECT workspace_id FROM scope_0280 WHERE label='due') THEN
    RAISE EXCEPTION USING ERRCODE='P0302',MESSAGE='0302 unreconciled ordinary root reached the last workspace delete';
  END IF;
  RETURN OLD;
END
$fault$;
CREATE TRIGGER unexpected_workspace_0302 BEFORE DELETE ON app_data.workspaces
FOR EACH ROW EXECUTE FUNCTION pg_temp.unexpected_workspace_0302();
SELECT pg_temp.reject_cross_kind_0302('0280 inconsistent dispatch source');
SELECT pg_temp.replay_cross_kind_0302('control');
DO $local_keys$
BEGIN
  IF EXISTS(TABLE merge_clearance_keys_0280) OR EXISTS(TABLE bound_links_0280)
    OR EXISTS(TABLE project_groups_0280) OR EXISTS(TABLE institution_groups_0280)
    OR (SELECT state FROM facts_before_0302) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR (SELECT versions FROM facts_before_0302) IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0302 0301 refusal or independent replay left data or proof rows'; END IF;
END
$local_keys$;

ROLLBACK TO candidate_0302;
DO $rollback$
BEGIN
  IF EXISTS(TABLE functions_before_0302 EXCEPT TABLE functions_0302)
    OR (SELECT state FROM facts_before_0302) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR (SELECT versions FROM facts_before_0302) IS DISTINCT FROM pg_temp.row_versions_0290()
    OR to_regclass('pg_temp.merge_clearance_keys_0280') IS NOT NULL OR to_regclass('pg_temp.dispatch_closure_0301') IS NOT NULL
    OR to_regprocedure('pg_temp.unexpected_workspace_0302()') IS NOT NULL
  THEN RAISE EXCEPTION '0302 candidate structure, contents or row versions did not roll back'; END IF;
END
$rollback$;

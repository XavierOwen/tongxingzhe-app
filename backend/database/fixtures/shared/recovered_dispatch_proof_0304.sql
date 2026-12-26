CREATE TEMP VIEW old_lifecycle_0304 AS
SELECT 'request'::text AS kind,jsonb_build_array(to_jsonb(r),r.ctid,r.xmin::text) AS row
FROM cycles_0304 x JOIN app_private.account_deletion_request_claims r ON r.request_id=x.old_cycle
UNION ALL
SELECT 'restore',jsonb_build_array(to_jsonb(r),r.ctid,r.xmin::text)
FROM cycles_0304 x JOIN app_private.account_deletion_restore_claims r ON r.request_id=x.restore_request
UNION ALL
SELECT 'audit',jsonb_build_array(to_jsonb(r),r.ctid,r.xmin::text)
FROM cycles_0304 x JOIN app_private.account_deletion_audit_events r ON r.deletion_request_id=x.old_cycle;
CREATE TEMP TABLE old_lifecycle_before_0304 AS TABLE old_lifecycle_0304;

CREATE TEMP VIEW completions_0304 AS
SELECT 'workspace'::text AS family,w.deletion_request_id,jsonb_build_array(to_jsonb(w),w.ctid,w.xmin::text) AS row
FROM app_private.personal_workspace_purge_completions_v1 w
UNION ALL SELECT 'contact',c.deletion_request_id,jsonb_build_array(to_jsonb(c),c.ctid,c.xmin::text) FROM app_private.account_contact_purge_completions_v1 c
UNION ALL SELECT 'draft',d.deletion_request_id,jsonb_build_array(to_jsonb(d),d.ctid,d.xmin::text) FROM app_private.account_draft_purge_completions_v1 d
UNION ALL SELECT 'planning',p.deletion_request_id,jsonb_build_array(to_jsonb(p),p.ctid,p.xmin::text) FROM app_private.account_planning_purge_completions_v1 p
UNION ALL SELECT 'membership',m.deletion_request_id,jsonb_build_array(to_jsonb(m),m.ctid,m.xmin::text) FROM app_private.account_membership_end_completions_v1 m
UNION ALL SELECT 'governance',g.deletion_request_id,jsonb_build_array(to_jsonb(g),g.ctid,g.xmin::text) FROM app_private.account_governance_unlink_completions_v1 g;

CREATE FUNCTION pg_temp.reject_cycle_0304(requested_cycle uuid,expected_state text,expected_message text) RETURNS void
LANGUAGE plpgsql AS $reject$
DECLARE saved jsonb:=pg_temp.fixture_database_state(); versions jsonb:=pg_temp.row_versions_0290();
BEGIN
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,requested_cycle) FROM scope_0280 WHERE label='due';
    RAISE EXCEPTION '0304 account expiration accepted a forbidden cycle or source';
  EXCEPTION WHEN SQLSTATE '22023' OR SQLSTATE '55000' THEN
    IF (SQLSTATE,SQLERRM) IS DISTINCT FROM (expected_state,expected_message) THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0304 rejected expiration changed data or row versions'; END IF;
END
$reject$;

DO $cycles$
DECLARE a record; x record;
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  SELECT * INTO STRICT x FROM cycles_0304;
  IF (SELECT count(*) FROM old_lifecycle_before_0304)<>4
    OR NOT EXISTS (SELECT FROM app_private.account_deletion_request_claims r
      JOIN app_private.account_deletion_restore_claims s USING(deletion_request_id)
      JOIN app_private.account_deletion_current c ON c.app_user_id=r.actor_app_user_id
      WHERE (r.request_id,s.request_id,c.deletion_request_id,c.status)=(x.old_cycle,x.restore_request,x.current_cycle,'deletion_pending')
        AND r.actor_app_user_id=a.app_user_id AND s.actor_app_user_id=a.app_user_id AND c.restored_at_utc IS NULL
        AND (r.effective_at_utc,r.purge_after_utc,s.restored_at_utc,c.effective_at_utc,c.purge_after_utc)
          =((x.old_request_receipt->>'effective_at_utc')::timestamptz,(x.old_request_receipt->>'purge_after_utc')::timestamptz,
            (x.restore_receipt->>'restored_at_utc')::timestamptz,(x.current_request_receipt->>'effective_at_utc')::timestamptz,
            (x.current_request_receipt->>'purge_after_utc')::timestamptz))
    OR (SELECT count(*) FROM dispatch_evidence_0300 WHERE label='due')<>3
    OR EXISTS (SELECT FROM completions_0304 WHERE deletion_request_id IN (x.old_cycle,x.current_cycle))
  THEN RAISE EXCEPTION '0304 original restored and current pending cycle evidence differs'; END IF;
END
$cycles$;
SELECT pg_temp.reject_cycle_0304(old_cycle,'22023','account expiry cycle conflict') FROM cycles_0304;
SELECT pg_temp.reject_cycle_0304(current_cycle,'55000','account expiry not due') FROM cycles_0304;

SAVEPOINT candidate_0304;
-- Advance only the second synthetic cycle. Its original first request and
-- restore claims and their versioned audit events stay exactly as written.
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id=(SELECT current_cycle FROM cycles_0304);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT current_cycle FROM cycles_0304);
SET LOCAL session_replication_role=origin;
SET CONSTRAINTS ALL IMMEDIATE;
SELECT pg_temp.reject_cycle_0304(old_cycle,'22023','account expiry cycle conflict') FROM cycles_0304;
SELECT pg_temp.reject_cycle_0304(current_cycle,'55000','personal workspace dependencies remain') FROM cycles_0304;
\ir terminal_merge_sources_0280.sql
\set combined_personal_0285 true
\ir terminal_merge_clearance_0280.sql
\unset combined_personal_0285
\ir reconciled_dispatch_clearance_0301.sql

SELECT pg_temp.reject_cycle_0304(old_cycle,'22023','account expiry cycle conflict') FROM cycles_0304;
CREATE TEMP TABLE independent_ids_0304 AS
SELECT app_user_id::text AS id FROM scope_0280 WHERE label<>'due'
UNION SELECT workspace_id::text FROM scope_0280 WHERE label<>'due'
UNION SELECT project_id::text FROM scope_0280 WHERE label<>'due'
UNION SELECT target_id::text FROM targets_0280 WHERE label<>'due'
UNION SELECT contact_id FROM contacts_0280 WHERE label<>'due'
UNION SELECT generation_id::text FROM merges_0280 WHERE label<>'due'
UNION SELECT preview_id::text FROM merges_0280 WHERE label<>'due'
UNION SELECT pending_fact_id::text FROM pending_0280 WHERE label<>'due';

CREATE FUNCTION pg_temp.independent_0304() RETURNS jsonb LANGUAGE sql AS $state$
SELECT jsonb_object_agg(relation_name,coalesce((
  SELECT jsonb_agg(doc ORDER BY doc::text) FROM jsonb_array_elements(contents) doc
  WHERE EXISTS (SELECT FROM independent_ids_0304 i WHERE position(to_jsonb(i.id)::text IN doc::text)>0)
),'[]'::jsonb))
FROM jsonb_each(pg_temp.fixture_database_state()) t(relation_name,contents)
$state$;

DO $success$
DECLARE a record; b record; x record; completed record; replay record; original record; proof record;
  independent jsonb:=pg_temp.independent_0304(); receipts jsonb; result jsonb; saved jsonb; versions jsonb;
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  SELECT * INTO STRICT b FROM scope_0280 WHERE label='control';
  SELECT * INTO STRICT x FROM cycles_0304;
  IF (SELECT count(*) FROM dispatch_closure_0301 WHERE actor_app_user_id=a.app_user_id AND valid_source)<>5
    OR EXISTS(TABLE old_lifecycle_before_0304 EXCEPT TABLE old_lifecycle_0304)
  THEN RAISE EXCEPTION '0304 original two cycles and three dispatches do not prove the intended scope'; END IF;
  SELECT * INTO STRICT completed FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,x.current_cycle);
  SET CONSTRAINTS ALL IMMEDIATE;
  IF completed.deletion_request_id IS DISTINCT FROM x.current_cycle OR completed.workspace_purged_at_utc IS NULL
    OR completed.memberships_ended_at_utc IS NULL
    OR (SELECT count(*) FROM completions_0304 WHERE deletion_request_id=x.current_cycle)<>6
    OR EXISTS (SELECT FROM completions_0304 WHERE deletion_request_id=x.old_cycle)
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_requests_v1 WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_units_v1 WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM generation_refs_0280 WHERE actor_id=a.app_user_id OR workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_receipts WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS(TABLE merge_clearance_keys_0280) OR EXISTS(TABLE bound_links_0280)
    OR EXISTS(TABLE project_groups_0280) OR EXISTS(TABLE institution_groups_0280)
    OR EXISTS(TABLE old_lifecycle_before_0304 EXCEPT ALL TABLE old_lifecycle_0304)
    OR EXISTS(TABLE old_lifecycle_0304 EXCEPT ALL TABLE old_lifecycle_before_0304)
    OR independent IS DISTINCT FROM pg_temp.independent_0304()
  THEN RAISE EXCEPTION '0304 current cycle failed exact expiry or affected the old restored cycle and independent roots'; END IF;

  saved:=pg_temp.fixture_database_state();
  versions:=pg_temp.row_versions_0290();
  SELECT jsonb_agg(to_jsonb(c) ORDER BY family) INTO receipts FROM completions_0304 c WHERE c.deletion_request_id=x.current_cycle;
  SELECT * INTO STRICT replay FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,x.current_cycle);
  PERFORM pg_temp.reject_cycle_0304(x.old_cycle,'22023','account expiry cycle conflict');
  SELECT * INTO STRICT original FROM dispatch_evidence_0300 WHERE label='control' AND phase='initial';
  SELECT * INTO STRICT proof FROM pg_temp.dispatch_snapshot_0300(b.app_user_id,original.request_id);
  SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO result
  FROM app_private.dispatch_assigned_personal_target_expiry_v1(b.app_user_id,b.workspace_id,b.project_id,original.request_id) d;
  IF replay IS DISTINCT FROM completed OR receipts IS DISTINCT FROM (
      SELECT jsonb_agg(to_jsonb(c) ORDER BY family) FROM completions_0304 c WHERE c.deletion_request_id=x.current_cycle)
    OR (proof.parent_row,proof.units) IS DISTINCT FROM (original.parent_row,original.units) OR result IS DISTINCT FROM original.result
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0304 current-cycle replay or independent dispatch replay wrote rows'; END IF;
END
$success$;

ROLLBACK TO candidate_0304;
DO $rollback$
BEGIN
  IF EXISTS(TABLE functions_before_0304 EXCEPT TABLE functions_0304)
    OR (SELECT state FROM facts_before_0304) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR (SELECT versions FROM facts_before_0304) IS DISTINCT FROM pg_temp.row_versions_0290()
    OR to_regclass('pg_temp.merge_clearance_keys_0280') IS NOT NULL OR to_regclass('pg_temp.dispatch_closure_0301') IS NOT NULL
    OR to_regprocedure('pg_temp.clear_terminal_merge_0280(uuid,uuid[],uuid[])') IS NOT NULL
  THEN RAISE EXCEPTION '0304 candidate history, versions or structure did not roll back'; END IF;
END
$rollback$;

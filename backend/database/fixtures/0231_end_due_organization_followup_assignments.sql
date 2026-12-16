\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;

\set subject_0231 'rollback-0231-followup-expiry'
\set subject_0222 :subject_0231
\ir shared/seed_0222_contact_history.sql
\ir shared/seed_0230_due_organization_followup_scope.sql
DO $request$
DECLARE a record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  PERFORM app_private.request_account_deletion_v1(a.app_user_id,a.cycle);
END
$request$;

DO $expiry$
DECLARE
  a record;
  effective_at timestamptz := transaction_timestamp();
  open_ids uuid[];
  ended_ids uuid[];
  old_ended jsonb;
  other_open jsonb;
  result_count integer;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  SET CONSTRAINTS ALL DEFERRED;
  SET LOCAL session_replication_role=replica;
  UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
    WHERE app_user_id=a.app_user_id;
  UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
    WHERE request_id=a.cycle;
  SET LOCAL session_replication_role=origin;
  SELECT array_agg(x.assignment_id ORDER BY x.assignment_id) INTO open_ids
  FROM app_data.promotion_target_assignments x JOIN app_data.promotion_targets t USING(promotion_target_id)
  JOIN app_data.workspaces w USING(workspace_id)
  WHERE x.app_user_id=a.app_user_id AND x.ended_at IS NULL AND w.workspace_kind='organization';
  SELECT jsonb_agg(to_jsonb(x) ORDER BY x.assignment_id) INTO old_ended
  FROM app_data.promotion_target_assignments x WHERE x.app_user_id=a.app_user_id AND x.ended_at IS NOT NULL;
  SELECT array_agg(x.assignment_id ORDER BY x.assignment_id) INTO ended_ids
  FROM app_data.promotion_target_assignments x WHERE x.app_user_id=a.app_user_id AND x.ended_at IS NOT NULL;
  SELECT jsonb_agg(to_jsonb(x) ORDER BY x.assignment_id) INTO other_open
  FROM app_data.promotion_target_assignments x WHERE x.app_user_id<>a.app_user_id AND x.ended_at IS NULL;
  IF cardinality(open_ids) IS DISTINCT FROM 1 THEN RAISE EXCEPTION '0231 expected one open due organization assignment'; END IF;

  -- A later failure must roll back the assignment update completely.
  BEGIN
    UPDATE app_data.promotion_target_assignments SET ended_at=effective_at,end_reason='account_expired'
      WHERE assignment_id=ANY(open_ids) AND ended_at IS NULL;
    RAISE EXCEPTION USING ERRCODE='P0231',MESSAGE='synthetic failure after assignment end';
  EXCEPTION WHEN SQLSTATE 'P0231' THEN NULL; END;
  IF EXISTS (SELECT FROM app_data.promotion_target_assignments WHERE assignment_id=ANY(open_ids) AND ended_at IS NOT NULL)
  THEN RAISE EXCEPTION '0231 failed assignment end did not roll back'; END IF;

  UPDATE app_data.promotion_target_assignments SET ended_at=effective_at,end_reason='account_expired'
    WHERE assignment_id=ANY(open_ids) AND ended_at IS NULL;
  GET DIAGNOSTICS result_count=ROW_COUNT;
  IF result_count<>cardinality(open_ids) THEN RAISE EXCEPTION '0231 due assignment count differs'; END IF;
  -- Replaying the same scoped update is a no-op; already-ended records and
  -- other members' open assignments remain byte-for-byte unchanged.
  UPDATE app_data.promotion_target_assignments SET ended_at=effective_at,end_reason='account_expired'
    WHERE assignment_id=ANY(open_ids) AND ended_at IS NULL;
  GET DIAGNOSTICS result_count=ROW_COUNT;
  IF result_count<>0
    OR (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.assignment_id) FROM app_data.promotion_target_assignments x
        WHERE x.assignment_id=ANY(ended_ids)) IS DISTINCT FROM old_ended
    OR (SELECT jsonb_agg(to_jsonb(x) ORDER BY x.assignment_id) FROM app_data.promotion_target_assignments x
        WHERE x.app_user_id<>a.app_user_id AND x.ended_at IS NULL) IS DISTINCT FROM other_open
  THEN RAISE EXCEPTION '0231 replay/history/other-member scope changed'; END IF;
END
$expiry$;

ROLLBACK;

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

CREATE FUNCTION pg_temp.end_assignments_0231(actor uuid,cycle uuid) RETURNS bigint
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
DECLARE affected bigint;
BEGIN
  PERFORM app_private.lock_due_account_cycle_v1(actor,cycle);
  UPDATE app_data.promotion_target_assignments x
  SET ended_at=transaction_timestamp(),end_reason='account_expired'
  FROM app_data.promotion_targets t JOIN app_data.workspaces w USING(workspace_id)
  WHERE t.promotion_target_id=x.promotion_target_id AND w.workspace_kind='organization'
    AND x.app_user_id=actor AND x.ended_at IS NULL;
  GET DIAGNOSTICS affected=ROW_COUNT;
  RETURN affected;
END
$$;

DO $early$
DECLARE a record; saved jsonb := pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  BEGIN
    PERFORM pg_temp.end_assignments_0231(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0231 accepted early expiry';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'account expiry not due' THEN RAISE; END IF; END;
  BEGIN
    PERFORM pg_temp.end_assignments_0231(a.app_user_id,gen_random_uuid());
    RAISE EXCEPTION '0231 accepted stale cycle';
  EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'account expiry cycle conflict' THEN RAISE; END IF; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0231 early changes'; END IF;
END
$early$;

  SET LOCAL session_replication_role=replica;
  UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
    WHERE app_user_id=(SELECT app_user_id FROM actor_0221);
  UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
    WHERE request_id=(SELECT cycle FROM actor_0221);
  SET LOCAL session_replication_role=origin;

-- Compute the expected result independently from the known synthetic targets.
CREATE TEMP TABLE expected_0231 AS TABLE app_data.promotion_target_assignments;
UPDATE expected_0231 SET ended_at=transaction_timestamp(),end_reason='account_expired'
WHERE promotion_target_id=(SELECT t1 FROM followup_0230_targets);

DO $expiry$
DECLARE a record; saved jsonb := pg_temp.fixture_database_state(); changed jsonb;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  BEGIN
    IF pg_temp.end_assignments_0231(a.app_user_id,a.cycle)<>1 THEN RAISE EXCEPTION '0231 wrong scope'; END IF;
    RAISE EXCEPTION USING ERRCODE='P0231',MESSAGE='synthetic failure after assignment end';
  EXCEPTION WHEN SQLSTATE 'P0231' THEN NULL; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0231 partial changes'; END IF;
  IF pg_temp.end_assignments_0231(a.app_user_id,a.cycle)<>1 THEN RAISE EXCEPTION '0231 missing assignment'; END IF;
  changed := pg_temp.fixture_database_state();
  IF EXISTS (TABLE expected_0231 EXCEPT ALL TABLE app_data.promotion_target_assignments)
    OR EXISTS (TABLE app_data.promotion_target_assignments EXCEPT ALL TABLE expected_0231)
    OR saved-'app_data.promotion_target_assignments' IS DISTINCT FROM changed-'app_data.promotion_target_assignments'
  THEN RAISE EXCEPTION '0231 unexpected history or assignment changes'; END IF;
  IF pg_temp.end_assignments_0231(a.app_user_id,a.cycle)<>0 OR changed IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0231 replay changed rows'; END IF;
END
$expiry$;
ROLLBACK;

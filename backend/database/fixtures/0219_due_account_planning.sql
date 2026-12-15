\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';

-- Keep the four families separate so an edit to a non-current version is visible.
CREATE FUNCTION pg_temp.planning_0219() RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_array(
    (SELECT jsonb_agg(p ORDER BY plan_id) FROM app_data.personal_action_plans p),
    (SELECT jsonb_agg(v ORDER BY plan_id,revision_number) FROM app_data.personal_action_plan_versions v),
    (SELECT jsonb_agg(r ORDER BY reminder_id) FROM app_data.personal_action_reminders r),
    (SELECT jsonb_agg(v ORDER BY reminder_id,revision_number) FROM app_data.personal_action_reminder_versions v)
  )
$$;

\if :{?check_0218_planning}
CREATE TEMP TABLE actor_0219 AS SELECT * FROM public.fixture_0218_planning;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) <> '0219_due_account_planning'
    OR pg_temp.planning_0219() IS DISTINCT FROM (SELECT saved FROM actor_0219)
  THEN RAISE EXCEPTION '0219 changed existing plan or reminder data'; END IF;
END
$upgrade$;
\else
\if :{?seed_0218_planning}
\set subject_0219 'upgrade-planner'
\else
\set subject_0219 'planner'
\endif
CREATE TEMP TABLE actor_0219 AS
SELECT c.*,gen_random_uuid() AS cycle FROM app_data.bootstrap_personal_context(
  'https://synthetic-0219.example.test',:'subject_0219') c;
SELECT app_data.save_personal_action_plan(app_user_id,workspace_id,project_id,0,3,'UTC',1,'p1',now())
FROM actor_0219;
SELECT app_data.save_personal_action_reminder(app_user_id,workspace_id,project_id,0,480,'r1',now())
FROM actor_0219;

\if :{?seed_0218_planning}
DO $baseline$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) <> '0218_legacy_sync_id_projection'
  THEN RAISE EXCEPTION '0219 wrong baseline'; END IF;
END
$baseline$;
SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM actor_0219;
\endif
-- Before 0219 both writers accepted a new revision during recovery.
SELECT app_data.save_personal_action_plan(app_user_id,workspace_id,project_id,1,4,'UTC',1,'p2',now())
FROM actor_0219;
SELECT app_data.save_personal_action_reminder(app_user_id,workspace_id,project_id,1,600,'r2',now())
FROM actor_0219;
\if :{?seed_0218_planning}
CREATE TABLE public.fixture_0218_planning AS SELECT a.*,pg_temp.planning_0219() AS saved FROM actor_0219 a;
COMMIT;
\quit
\else
SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM actor_0219;
\endif
\endif

CREATE TEMP TABLE other_0219 AS SELECT * FROM app_data.bootstrap_personal_context(
  'https://synthetic-0219.example.test','other');
SELECT app_data.save_personal_action_plan(app_user_id,workspace_id,project_id,0,5,'UTC',1,'p1',now())
FROM other_0219;
SELECT app_data.save_personal_action_reminder(app_user_id,workspace_id,project_id,0,900,'r1',now())
FROM other_0219;

DO $pending$
DECLARE a record; before_state jsonb := pg_temp.planning_0219(); old_cycle uuid;
BEGIN
  SELECT * INTO STRICT a FROM actor_0219;
  IF has_function_privilege('tongxingzhe_runtime','app_private.purge_due_account_planning_v1(uuid,uuid)','EXECUTE')
    OR has_function_privilege('tongxingzhe_runtime','app_private.lock_due_account_cycle_v1(uuid,uuid)','EXECUTE')
    OR has_table_privilege('tongxingzhe_runtime','app_private.account_planning_delete_keys_v1','SELECT,INSERT,UPDATE,DELETE')
    OR has_table_privilege('tongxingzhe_runtime','app_private.account_planning_purge_completions_v1','SELECT,INSERT,UPDATE,DELETE')
  THEN RAISE EXCEPTION '0219 runtime access'; END IF;
  BEGIN
    PERFORM app_data.read_personal_action_plan(a.app_user_id,a.workspace_id,a.project_id,now());
    RAISE EXCEPTION '0219 pending plan visible';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN
    PERFORM app_data.read_personal_action_reminder(a.app_user_id,a.workspace_id,a.project_id);
    RAISE EXCEPTION '0219 pending reminder visible';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN
    PERFORM app_data.save_personal_action_plan(a.app_user_id,a.workspace_id,a.project_id,2,8,'UTC',2,'p3',now());
    RAISE EXCEPTION '0219 pending plan accepted';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN
    PERFORM app_data.save_personal_action_reminder(a.app_user_id,a.workspace_id,a.project_id,2,720,'r3',now());
    RAISE EXCEPTION '0219 pending reminder accepted';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN
    PERFORM app_private.purge_due_account_planning_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0219 premature purge';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM <> 'account expiry not due' THEN RAISE; END IF; END;
  PERFORM app_private.restore_account_v1(a.app_user_id,gen_random_uuid(),a.cycle);
  IF (app_data.save_personal_action_plan(a.app_user_id,a.workspace_id,a.project_id,1,4,'UTC',1,'p2',now())->>'duplicate') IS DISTINCT FROM 'true'
    OR (app_data.save_personal_action_reminder(a.app_user_id,a.workspace_id,a.project_id,1,600,'r2',now())->>'duplicate') IS DISTINCT FROM 'true'
    OR pg_temp.planning_0219() IS DISTINCT FROM before_state
  THEN RAISE EXCEPTION '0219 restored replay or data changed'; END IF;
  BEGIN
    PERFORM app_private.purge_due_account_planning_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0219 restored purge';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM <> 'account expiry unavailable' THEN RAISE; END IF; END;
  old_cycle := a.cycle;
  UPDATE actor_0219 SET cycle=gen_random_uuid() RETURNING cycle INTO a.cycle;
  PERFORM app_private.request_account_deletion_v1(a.app_user_id,a.cycle);
  BEGIN
    PERFORM app_private.purge_due_account_planning_v1(a.app_user_id,old_cycle);
    RAISE EXCEPTION '0219 old cycle';
  EXCEPTION WHEN invalid_parameter_value THEN IF SQLERRM <> 'account expiry cycle conflict' THEN RAISE; END IF; END;
END
$pending$;

-- Age only the two synthetic clock records, then restore all protections.
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE app_user_id=(SELECT app_user_id FROM actor_0219);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM actor_0219);
SET LOCAL session_replication_role=origin;

CREATE FUNCTION pg_temp.fail_completion_0219() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN RAISE EXCEPTION USING ERRCODE='P0219', MESSAGE='synthetic receipt fault'; END $$;
CREATE TRIGGER fail_completion_0219 BEFORE INSERT ON app_private.account_planning_purge_completions_v1
FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_completion_0219();

DO $fault$
DECLARE a record; before_state jsonb := pg_temp.planning_0219();
BEGIN
  SELECT * INTO STRICT a FROM actor_0219;
  BEGIN
    UPDATE app_data.personal_action_reminders SET project_id=(SELECT project_id FROM other_0219)
    WHERE app_user_id=a.app_user_id;
    PERFORM app_private.purge_due_account_planning_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0219 cross-scope data';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM <> 'account planning scope inconsistent' THEN RAISE; END IF; END;
  BEGIN
    DELETE FROM app_data.personal_action_plan_versions WHERE plan_id IN
      (SELECT plan_id FROM app_data.personal_action_plans WHERE app_user_id=a.app_user_id);
    RAISE EXCEPTION '0219 direct version deletion';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM <> 'personal action plan versions are append-only' THEN RAISE; END IF; END;
  BEGIN
    PERFORM app_private.purge_due_account_planning_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0219 fault not raised';
  EXCEPTION WHEN SQLSTATE 'P0219' THEN NULL; END;
  IF pg_temp.planning_0219() IS DISTINCT FROM before_state
    OR EXISTS (SELECT FROM app_private.account_planning_purge_completions_v1 WHERE deletion_request_id=a.cycle)
    OR EXISTS (SELECT FROM app_private.account_planning_delete_keys_v1)
  THEN RAISE EXCEPTION '0219 partial cleanup'; END IF;
END
$fault$;
DROP TRIGGER fail_completion_0219 ON app_private.account_planning_purge_completions_v1;

DO $purge$
DECLARE a record; first_result record; retry record; remaining jsonb;
BEGIN
  SELECT * INTO STRICT a FROM actor_0219;
  SELECT * INTO STRICT first_result FROM app_private.purge_due_account_planning_v1(a.app_user_id,a.cycle);
  remaining := pg_temp.planning_0219();
  SELECT * INTO STRICT retry FROM app_private.purge_due_account_planning_v1(a.app_user_id,a.cycle);
  IF first_result IS DISTINCT FROM retry OR retry.deletion_request_id IS DISTINCT FROM a.cycle
    OR remaining IS DISTINCT FROM pg_temp.planning_0219()
    OR EXISTS (SELECT FROM app_data.personal_action_plans WHERE app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_data.personal_action_reminders WHERE app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_private.account_planning_delete_keys_v1)
    OR NOT EXISTS (SELECT FROM app_data.personal_action_plans p JOIN other_0219 USING (app_user_id)
      JOIN app_data.personal_action_plan_versions USING (plan_id) WHERE weekly_contact_target=5)
    OR NOT EXISTS (SELECT FROM app_data.personal_action_reminders r JOIN other_0219 USING (app_user_id)
      JOIN app_data.personal_action_reminder_versions USING (reminder_id) WHERE local_minute_of_day=900)
    OR NOT EXISTS (SELECT FROM app_data.app_users WHERE app_user_id=a.app_user_id AND status='deletion_pending')
  THEN RAISE EXCEPTION '0219 incorrect scope, cleanup or replay'; END IF;
END
$purge$;
ROLLBACK;

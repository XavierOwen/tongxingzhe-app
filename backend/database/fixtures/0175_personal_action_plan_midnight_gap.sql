\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';

DO $ordinary_midnight_gap$
DECLARE
  c record;
  initial jsonb;
  scheduled jsonb;
  document jsonb;
  read_has_cycle boolean;
  save_error_state text;
  reference_before_gap timestamptz := timestamptz '1919-03-31 04:29:59Z';
  reference_in_gap_week timestamptz := timestamptz '1919-03-31 04:45Z';
  gap_boundary timestamptz := timestamptz '1919-03-31 05:00Z';
BEGIN
  SELECT * INTO STRICT c FROM app_data.bootstrap_personal_context('https://synthetic-0175.example.test','toronto-midnight-gap');
  PERFORM app_data.list_personal_project_contexts('https://synthetic-0175.example.test','toronto-midnight-gap');
  initial := app_data.save_personal_action_plan(c.app_user_id,c.workspace_id,c.project_id,0,3,'America/Toronto',1,'create',reference_before_gap);
  IF initial IS NULL
    OR (initial#>>'{progress,cycle_start_utc}')::timestamptz IS DISTINCT FROM timestamptz '1919-03-24 05:00Z'
    OR (initial#>>'{progress,cycle_until_utc}')::timestamptz IS DISTINCT FROM gap_boundary THEN
    RAISE EXCEPTION '0175 pre-gap plan did not retain its adjacent weekly boundaries: %',initial;
  END IF;

  document := app_data.read_personal_action_plan(c.app_user_id,c.workspace_id,c.project_id,reference_in_gap_week);
  read_has_cycle := document IS NOT NULL
    AND (document#>>'{progress,cycle_start_utc}')::timestamptz IS NOT DISTINCT FROM timestamptz '1919-03-24 05:00Z'
    AND (document#>>'{progress,cycle_until_utc}')::timestamptz IS NOT DISTINCT FROM gap_boundary;

  BEGIN
    scheduled := app_data.save_personal_action_plan(c.app_user_id,c.workspace_id,c.project_id,1,4,'America/Toronto',1,'change',reference_in_gap_week);
  EXCEPTION WHEN not_null_violation THEN
    save_error_state := SQLSTATE;
  END;
  IF NOT coalesce(read_has_cycle,false) OR save_error_state IS NOT NULL OR scheduled IS NULL
    OR (scheduled#>>'{pending,effective_from_utc}')::timestamptz IS DISTINCT FROM gap_boundary
    OR scheduled#>>'{current,weekly_contact_target}' IS DISTINCT FROM '3' THEN
    RAISE EXCEPTION '0175 midnight-gap cycle/read or ordinary goal-change scheduling failed: read=%, save SQLSTATE=%, scheduled=%',document,save_error_state,scheduled;
  END IF;

  document := app_data.read_personal_action_plan(c.app_user_id,c.workspace_id,c.project_id,gap_boundary);
  IF document IS NULL
    OR (document#>>'{progress,cycle_start_utc}')::timestamptz IS DISTINCT FROM gap_boundary
    OR (document#>>'{progress,cycle_until_utc}')::timestamptz IS DISTINCT FROM timestamptz '1919-04-07 04:00Z'
    OR document#>>'{current,weekly_contact_target}' IS DISTINCT FROM '4' THEN
    RAISE EXCEPTION '0175 adjusted midnight did not begin the scheduled goal: %',document;
  END IF;

  SELECT * INTO STRICT c FROM app_data.bootstrap_personal_context('https://synthetic-0175.example.test','toronto-new-plan');
  document := app_data.save_personal_action_plan(c.app_user_id,c.workspace_id,c.project_id,0,3,'America/Toronto',1,'create',reference_in_gap_week);
  IF document IS NULL
    OR (document#>>'{current,effective_from_utc}')::timestamptz IS DISTINCT FROM timestamptz '1919-03-24 05:00Z'
    OR (document#>>'{progress,cycle_until_utc}')::timestamptz IS DISTINCT FROM gap_boundary THEN
    RAISE EXCEPTION '0175 first save did not retain the open cycle: %',document;
  END IF;
END
$ordinary_midnight_gap$;
ROLLBACK;
SELECT 'personal action plan midnight gap first save, read, scheduling, and boundary activation: passed' AS result;

\set ON_ERROR_STOP on
\ir database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

DO $baseline$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0176_project_reporting_time_zone_midnight_gap' THEN
    RAISE EXCEPTION 'personal plan document UTC upgrade requires the real 0176 baseline';
  END IF;
END
$baseline$;

CREATE TABLE public.fixture_0176_personal_plan_document_utc_case (
  context jsonb NOT NULL,
  request_id text NOT NULL,
  requested_at_utc timestamptz NOT NULL,
  read_at_utc timestamptz NOT NULL,
  created_document jsonb NOT NULL,
  utc_read_document jsonb NOT NULL,
  utc_replay_document jsonb NOT NULL,
  kathmandu_read_document jsonb NOT NULL,
  kathmandu_replay_document jsonb NOT NULL,
  caller_timezone_after_read text NOT NULL,
  caller_timezone_after_replay text NOT NULL
);
CREATE TABLE public.fixture_0176_personal_reminder_document_utc_case (
  context jsonb NOT NULL,
  request_id text NOT NULL,
  requested_at_utc timestamptz NOT NULL,
  utc_create_document jsonb NOT NULL,
  utc_read_document jsonb NOT NULL,
  utc_replay_document jsonb NOT NULL,
  kathmandu_read_document jsonb NOT NULL,
  kathmandu_replay_document jsonb NOT NULL,
  caller_timezone_after_read text NOT NULL,
  caller_timezone_after_replay text NOT NULL
);

DO $old_timezone_output$
DECLARE
  c record;
  request_value constant text := 'pre-0177-utc-plan';
  requested_at constant timestamptz := '1919-03-24 09:00:00.123456Z';
  read_at constant timestamptz := '2026-12-04 12:00:00.123456Z';
  created jsonb;
  utc_read jsonb;
  utc_replay jsonb;
  kathmandu_read jsonb;
  kathmandu_replay jsonb;
  timezone_after_read text;
  timezone_after_replay text;
BEGIN
  SELECT * INTO STRICT c FROM app_data.bootstrap_personal_context(
    'https://synthetic-0176-plan-document-utc.example.test', 'existing-plan'
  );
  created := app_data.save_personal_action_plan(
    c.app_user_id, c.workspace_id, c.project_id, 0, 3, 'UTC', 1,
    request_value, requested_at
  );
  utc_read := app_data.read_personal_action_plan(
    c.app_user_id, c.workspace_id, c.project_id, read_at
  );
  utc_replay := app_data.save_personal_action_plan(
    c.app_user_id, c.workspace_id, c.project_id, 0, 3, 'UTC', 1,
    request_value, requested_at
  );

  PERFORM set_config('TimeZone', 'Asia/Kathmandu', true);
  kathmandu_read := app_data.read_personal_action_plan(
    c.app_user_id, c.workspace_id, c.project_id, read_at
  );
  timezone_after_read := current_setting('TimeZone');
  kathmandu_replay := app_data.save_personal_action_plan(
    c.app_user_id, c.workspace_id, c.project_id, 0, 3, 'UTC', 1,
    request_value, requested_at
  );
  timezone_after_replay := current_setting('TimeZone');

  IF created->>'plan_id' IS NULL
    OR utc_read->>'plan_id' IS DISTINCT FROM created->>'plan_id'
    OR utc_replay IS DISTINCT FROM (created || jsonb_build_object('duplicate', true, 'accepted_revision', 1))
    OR timezone_after_read IS DISTINCT FROM 'Asia/Kathmandu'
    OR timezone_after_replay IS DISTINCT FROM 'Asia/Kathmandu'
    OR kathmandu_read#>>'{current,effective_from_utc}' NOT LIKE '%+05:41:16'
    OR kathmandu_replay#>>'{current,effective_from_utc}' NOT LIKE '%+05:41:16'
    OR kathmandu_read IS NOT DISTINCT FROM utc_read
    OR kathmandu_replay IS NOT DISTINCT FROM utc_replay THEN
    RAISE EXCEPTION '0176 Kathmandu timestamp serialization did not reproduce for plan read/replay: %, %, %, %',
      utc_read, utc_replay, kathmandu_read, kathmandu_replay;
  END IF;

  INSERT INTO public.fixture_0176_personal_plan_document_utc_case VALUES (
    to_jsonb(c), request_value, requested_at, read_at,
    created, utc_read, utc_replay, kathmandu_read, kathmandu_replay,
    timezone_after_read, timezone_after_replay
  );

  PERFORM set_config('TimeZone', 'UTC', true);
  created := app_data.save_personal_action_reminder(
    c.app_user_id, c.workspace_id, c.project_id, 0, 600,
    'pre-0177-utc-reminder', requested_at
  );
  utc_read := app_data.read_personal_action_reminder(
    c.app_user_id, c.workspace_id, c.project_id
  );
  utc_replay := app_data.save_personal_action_reminder(
    c.app_user_id, c.workspace_id, c.project_id, 0, 600,
    'pre-0177-utc-reminder', requested_at
  );
  PERFORM set_config('TimeZone', 'Asia/Kathmandu', true);
  kathmandu_read := app_data.read_personal_action_reminder(
    c.app_user_id, c.workspace_id, c.project_id
  );
  timezone_after_read := current_setting('TimeZone');
  kathmandu_replay := app_data.save_personal_action_reminder(
    c.app_user_id, c.workspace_id, c.project_id, 0, 600,
    'pre-0177-utc-reminder', requested_at
  );
  timezone_after_replay := current_setting('TimeZone');
  IF created->>'updated_at_utc' NOT LIKE '%+00:00'
    OR utc_read IS DISTINCT FROM (created - 'duplicate' - 'accepted_revision')
    OR utc_replay IS DISTINCT FROM (created || jsonb_build_object('duplicate', true, 'accepted_revision', 1))
    OR kathmandu_read->>'updated_at_utc' NOT LIKE '%+05:41:16'
    OR kathmandu_replay->>'updated_at_utc' NOT LIKE '%+05:41:16'
    OR kathmandu_read IS NOT DISTINCT FROM utc_read
    OR kathmandu_replay IS NOT DISTINCT FROM utc_replay
    OR timezone_after_read IS DISTINCT FROM 'Asia/Kathmandu'
    OR timezone_after_replay IS DISTINCT FROM 'Asia/Kathmandu' THEN
    RAISE EXCEPTION '0176 Kathmandu reminder serialization did not reproduce for read/replay: %, %, %, %',
      utc_read, utc_replay, kathmandu_read, kathmandu_replay;
  END IF;
  INSERT INTO public.fixture_0176_personal_reminder_document_utc_case VALUES (
    to_jsonb(c), 'pre-0177-utc-reminder', requested_at,
    created, utc_read, utc_replay, kathmandu_read, kathmandu_replay,
    timezone_after_read, timezone_after_replay
  );
  PERFORM set_config('TimeZone', 'UTC', true);
END
$old_timezone_output$;

CREATE TABLE public.fixture_0176_personal_plan_document_utc_catalog AS
SELECT oid, to_jsonb(procedure) AS catalog_row
FROM pg_proc procedure
WHERE pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace);
CREATE TABLE public.fixture_0176_personal_plan_document_utc_snapshot AS
SELECT pg_temp.fixture_database_state() AS business_state,
  (SELECT count(*) FROM app_migrations.schema_migrations) AS migration_count;
COMMIT;

\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';

DO $document_timezone_invariance$
DECLARE
  c record;
  created jsonb;
  scheduled jsonb;
  utc_document jsonb;
  kathmandu_document jsonb;
  replayed jsonb;
  reference_at timestamptz := timestamptz '2026-12-04 12:00:00.654321Z';
  requested_at timestamptz := timestamptz '2026-12-04 12:00:00.123456Z';
  caller_zone text;
BEGIN
  SELECT * INTO STRICT c FROM app_data.bootstrap_personal_context(
    'https://synthetic-0177.example.test','plan-document-zone-format');
  created := app_data.save_personal_action_plan(
    c.app_user_id,c.workspace_id,c.project_id,0,3,'UTC',1,'create-plan',timestamptz '1919-03-24 00:00:00.123456Z');
  IF created IS NULL OR created#>>'{current,weekly_contact_target}' IS DISTINCT FROM '3' THEN
    RAISE EXCEPTION '0177 ordinary historical UTC plan creation failed: %',created;
  END IF;

  scheduled := app_data.save_personal_action_plan(
    c.app_user_id,c.workspace_id,c.project_id,1,4,'UTC',1,'schedule-plan',requested_at);
  IF scheduled IS NULL OR scheduled#>>'{pending,weekly_contact_target}' IS DISTINCT FROM '4'
    OR (scheduled#>>'{pending,effective_from_utc}')::timestamptz IS DISTINCT FROM timestamptz '2026-12-07 00:00Z' THEN
    RAISE EXCEPTION '0177 ordinary next-week change did not remain pending: %',scheduled;
  END IF;

  utc_document := app_data.read_personal_action_plan(c.app_user_id,c.workspace_id,c.project_id,reference_at);
  IF utc_document#>>'{current,effective_from_utc}' IS DISTINCT FROM '1919-03-24T00:00:00+00:00'
    OR utc_document#>>'{pending,effective_from_utc}' IS DISTINCT FROM '2026-12-07T00:00:00+00:00'
    OR (utc_document#>>'{progress,as_of_utc}')::timestamptz IS DISTINCT FROM reference_at THEN
    RAISE EXCEPTION '0177 UTC baseline document lost exact historical or pending timestamps: %',utc_document;
  END IF;

  SET LOCAL TIME ZONE 'Asia/Kathmandu';
  caller_zone := current_setting('TimeZone');
  kathmandu_document := app_data.read_personal_action_plan(c.app_user_id,c.workspace_id,c.project_id,reference_at);
  IF current_setting('TimeZone') IS DISTINCT FROM caller_zone THEN
    RAISE EXCEPTION '0177 read changed caller TimeZone: before %, after %',caller_zone,current_setting('TimeZone');
  END IF;
  replayed := app_data.save_personal_action_plan(
    c.app_user_id,c.workspace_id,c.project_id,1,4,'UTC',1,'schedule-plan',requested_at);
  IF current_setting('TimeZone') IS DISTINCT FROM caller_zone THEN
    RAISE EXCEPTION '0177 exact replay changed caller TimeZone: before %, after %',caller_zone,current_setting('TimeZone');
  END IF;

  IF kathmandu_document IS DISTINCT FROM utc_document THEN
    RAISE EXCEPTION '0177 complete read document depends on caller TimeZone: UTC=%, Kathmandu=%',utc_document,kathmandu_document;
  END IF;
  IF replayed IS DISTINCT FROM (scheduled||jsonb_build_object('duplicate',true,'accepted_revision',2)) THEN
    RAISE EXCEPTION '0177 exact replay changed its full document or timestamp fields: expected=%, actual=%',
      (scheduled||jsonb_build_object('duplicate',true,'accepted_revision',2)),replayed;
  END IF;
  PERFORM set_config('TimeZone','UTC',true);
END
$document_timezone_invariance$;

DO $reminder_document_timezone_invariance$
DECLARE
  c record;
  saved jsonb;
  utc_document jsonb;
  kathmandu_document jsonb;
  replayed jsonb;
  caller_zone text;
  requested_at timestamptz := timestamptz '1919-03-24 09:00:00.123456Z';
BEGIN
  SELECT * INTO STRICT c FROM app_data.bootstrap_personal_context(
    'https://synthetic-0177.example.test','reminder-document-zone-format');
  saved := app_data.save_personal_action_reminder(
    c.app_user_id,c.workspace_id,c.project_id,0,540,'create-reminder',requested_at);
  IF saved IS NULL OR saved->>'local_minute_of_day' IS DISTINCT FROM '540'
    OR saved->>'updated_at_utc' IS DISTINCT FROM '1919-03-24T09:00:00.123456+00:00' THEN
    RAISE EXCEPTION '0177 UTC reminder save lost its local minute or exact timestamp: %',saved;
  END IF;
  utc_document := app_data.read_personal_action_reminder(c.app_user_id,c.workspace_id,c.project_id);
  IF utc_document IS DISTINCT FROM (saved - 'duplicate' - 'accepted_revision') THEN
    RAISE EXCEPTION '0177 UTC reminder read differs from its saved document: saved=%, read=%',saved,utc_document;
  END IF;

  SET LOCAL TIME ZONE 'Asia/Kathmandu';
  caller_zone := current_setting('TimeZone');
  kathmandu_document := app_data.read_personal_action_reminder(c.app_user_id,c.workspace_id,c.project_id);
  IF current_setting('TimeZone') IS DISTINCT FROM caller_zone THEN
    RAISE EXCEPTION '0177 reminder read changed caller TimeZone: before %, after %',caller_zone,current_setting('TimeZone');
  END IF;
  replayed := app_data.save_personal_action_reminder(
    c.app_user_id,c.workspace_id,c.project_id,0,540,'create-reminder',requested_at);
  IF current_setting('TimeZone') IS DISTINCT FROM caller_zone THEN
    RAISE EXCEPTION '0177 reminder exact replay changed caller TimeZone: before %, after %',caller_zone,current_setting('TimeZone');
  END IF;

  IF kathmandu_document IS DISTINCT FROM utc_document THEN
    RAISE EXCEPTION '0177 reminder read depends on caller TimeZone or changed local minute: UTC=%, Kathmandu=%',
      utc_document,kathmandu_document;
  END IF;
  IF replayed IS DISTINCT FROM (saved||jsonb_build_object('duplicate',true,'accepted_revision',1)) THEN
    RAISE EXCEPTION '0177 reminder exact replay changed its full document or local minute: expected=%, actual=%',
      (saved||jsonb_build_object('duplicate',true,'accepted_revision',1)),replayed;
  END IF;
END
$reminder_document_timezone_invariance$;

ROLLBACK;
SELECT 'personal action plan and reminder document UTC timestamps and exact replay: passed' AS result;

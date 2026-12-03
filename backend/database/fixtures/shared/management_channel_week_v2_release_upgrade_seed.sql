\set ON_ERROR_STOP on
\set fixture_0164_definitions_only true
\ir ../0164_management_report_frozen_periods.sql
\unset fixture_0164_definitions_only

BEGIN;
SET LOCAL TIME ZONE 'UTC';
DO $baseline$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0169_management_consent_week_v2' THEN
    RAISE EXCEPTION 'channel week release upgrade requires the real 0169 baseline';
  END IF;
END
$baseline$;

CREATE TABLE public.fixture_0169_channel_week_release_case (
  context jsonb NOT NULL,
  request_id uuid NOT NULL,
  snapshot_id uuid NOT NULL,
  receipt jsonb NOT NULL,
  report jsonb NOT NULL,
  calculation_cutoff timestamptz NOT NULL,
  calculation_document jsonb NOT NULL
);

DO $normal_v1_baseline$
DECLARE
  c jsonb;
  periods jsonb;
  request_value uuid := gen_random_uuid();
  cutoff_value timestamptz;
  calculation_document jsonb;
  receipt jsonb;
  released_snapshot_id_value uuid;
  report jsonb;
BEGIN
  c := pg_temp.fixture_0164_seed('0169-channel-week-release-upgrade');
  INSERT INTO app_data.app_users(app_user_id) VALUES
    ('a6690000-0000-4000-8000-000000000002'::uuid),
    ('a6690000-0000-4000-8000-000000000003'::uuid);
  cutoff_value := clock_timestamp();
  periods := app_private.resolve_management_report_periods_v1(c->>'zone', cutoff_value);

  INSERT INTO app_data.contacts (
    contact_id, app_user_id, workspace_id, project_id, questionnaire_version_id,
    occurred_at_utc, occurred_time_zone, first_submitted_at_utc, channel,
    location_kind, reach_count, interest_level
  )
  SELECT '0169-channel-release-' || period_row.period_key || '-' || series::text,
    CASE WHEN series<=4 THEN (c->>'actor')::uuid
      WHEN series<=8 THEN 'a6690000-0000-4000-8000-000000000002'::uuid
      ELSE 'a6690000-0000-4000-8000-000000000003'::uuid END,
    (c->>'workspace')::uuid, (c->>'project')::uuid,
    version.questionnaire_version_id,
    ((period_row.period->>'start_utc')::timestamptz + interval '1 day'),
    c->>'zone', cutoff_value - interval '1 day', 'voice_call', 'not_applicable', 1, 2
  FROM (VALUES ('previous'::text,periods->'previous_period'), ('current'::text,periods->'current_period')) AS period_row(period_key,period)
  CROSS JOIN generate_series(1, 12) AS series
  CROSS JOIN LATERAL (
    SELECT questionnaire_version_id FROM app_data.questionnaire_versions
    WHERE project_id=(c->>'project')::uuid AND is_current
  ) version;

  calculation_document := app_private.execute_management_contact_session_report_v1(
    (c->>'project')::uuid, 'contact_sessions_by_channel_two_periods', 1,
    c->>'zone', cutoff_value
  );
  IF calculation_document->'periods'->>'period_boundary_id' IS DISTINCT FROM 'iso_week_monday_v1'
    OR calculation_document->>'report_version' IS DISTINCT FROM '1'
    OR NOT EXISTS (SELECT 1 FROM jsonb_array_elements(calculation_document->'cells') AS cell
      WHERE cell->>'category_key'='voice_call' AND cell->>'privacy_status'='displayed'
        AND cell->>'value_count'='12') THEN
    RAISE EXCEPTION '0169 baseline did not produce the ordinary v1 channel week report: %', calculation_document;
  END IF;

  receipt := app_private.release_management_report_snapshot_v2(
    request_value, (c->>'actor')::uuid, (c->>'project')::uuid,
    'contact_sessions_by_channel_two_periods', 1
  );
  IF receipt->>'result_status' IS DISTINCT FROM 'approved_baseline'
    OR receipt->>'released_snapshot_id' IS NULL THEN
    RAISE EXCEPTION '0169 normal trusted v1 channel release was not approved_baseline: %', receipt;
  END IF;
  released_snapshot_id_value := (receipt->>'released_snapshot_id')::uuid;
  SELECT protected_report INTO STRICT report
  FROM app_private.management_report_snapshots AS snapshot_row
  WHERE snapshot_row.snapshot_id = released_snapshot_id_value;
  IF report->'periods'->>'period_boundary_id' IS DISTINCT FROM 'iso_week_monday_v1'
    OR NOT EXISTS (SELECT 1 FROM jsonb_array_elements(report->'cells') AS cell
      WHERE cell->>'category_key'='voice_call' AND cell->>'privacy_status'='displayed'
        AND cell->>'value_count'='12') THEN
    RAISE EXCEPTION '0169 trusted v1 snapshot did not retain the legacy channel calendar: %', report;
  END IF;

  INSERT INTO public.fixture_0169_channel_week_release_case
  VALUES(c, request_value, released_snapshot_id_value, receipt, report, cutoff_value, calculation_document);
  IF app_private.read_authorized_management_report_snapshot_v1(
       (c->>'actor')::uuid,(c->>'project')::uuid,released_snapshot_id_value
     )->'protected_report' IS DISTINCT FROM report
    OR app_private.release_management_report_snapshot_v2(
       request_value,(c->>'actor')::uuid,(c->>'project')::uuid,
       'contact_sessions_by_channel_two_periods',1
     ) IS DISTINCT FROM receipt THEN
    RAISE EXCEPTION '0169 normal trusted v1 detail or exact release replay failed before upgrade';
  END IF;
END
$normal_v1_baseline$;

CREATE TABLE public.fixture_0169_channel_week_release_catalog AS
SELECT oid, to_jsonb(procedure) AS catalog_row
FROM pg_proc procedure
WHERE pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace);
CREATE TABLE public.fixture_0169_channel_week_release_snapshot AS
SELECT pg_temp.fixture_database_state() AS business_state,
  (SELECT count(*) FROM app_migrations.schema_migrations) AS migration_count;
COMMIT;

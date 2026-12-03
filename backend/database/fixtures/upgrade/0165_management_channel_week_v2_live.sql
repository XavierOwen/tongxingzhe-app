\set ON_ERROR_STOP on
\set fixture_0164_definitions_only true
\ir ../0164_management_report_frozen_periods.sql
\unset fixture_0164_definitions_only

BEGIN;
SET LOCAL TIME ZONE 'UTC';
DO $baseline$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0165_management_consent_project_uuid' THEN
    RAISE EXCEPTION 'channel week upgrade requires the real 0165 baseline';
  END IF;
END
$baseline$;

CREATE TABLE public.fixture_0165_channel_week_case (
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
  release_request uuid := gen_random_uuid();
  receipt jsonb;
  released_snapshot_id_value uuid;
  report jsonb;
  cutoff timestamptz := clock_timestamp();
  calculation_document jsonb;
BEGIN
  c := pg_temp.fixture_0164_seed('0165-channel-week-upgrade');
  INSERT INTO app_data.app_users(app_user_id) VALUES
    ('a6650000-0000-4000-8000-000000000002'::uuid),
    ('a6650000-0000-4000-8000-000000000003'::uuid);
  periods := app_private.resolve_management_report_periods_v1(c->>'zone', cutoff);

  INSERT INTO app_data.contacts (
    contact_id, app_user_id, workspace_id, project_id, questionnaire_version_id,
    occurred_at_utc, occurred_time_zone, first_submitted_at_utc, channel,
    location_kind, reach_count, interest_level
  )
  SELECT '0165-channel-week-' || period_row.period_key || '-' || series::text,
    CASE WHEN series<=4 THEN (c->>'actor')::uuid
      WHEN series<=8 THEN 'a6650000-0000-4000-8000-000000000002'::uuid
      ELSE 'a6650000-0000-4000-8000-000000000003'::uuid END,
    (c->>'workspace')::uuid, (c->>'project')::uuid,
    version.questionnaire_version_id,
    ((period_row.period->>'start_utc')::timestamptz + interval '1 day'),
    c->>'zone', cutoff - interval '1 day', 'voice_call', 'not_applicable', 1, 2
  FROM (VALUES ('previous'::text,periods->'previous_period'), ('current'::text,periods->'current_period')) AS period_row(period_key,period)
  CROSS JOIN generate_series(1, 12) AS series
  CROSS JOIN LATERAL (
    SELECT questionnaire_version_id FROM app_data.questionnaire_versions
    WHERE project_id=(c->>'project')::uuid AND is_current
  ) version;

  calculation_document := app_private.execute_management_contact_session_report_v1(
    (c->>'project')::uuid, 'contact_sessions_by_channel_two_periods', 1,
    c->>'zone', cutoff
  );
  IF calculation_document->'periods'->>'period_boundary_id' IS DISTINCT FROM 'iso_week_monday_v1'
    OR calculation_document->>'report_version' IS DISTINCT FROM '1' THEN
    RAISE EXCEPTION '0165 baseline did not produce the ordinary v1 weekly report: %', calculation_document;
  END IF;

  receipt := app_private.release_management_report_snapshot_v2(
    release_request, (c->>'actor')::uuid, (c->>'project')::uuid,
    'contact_sessions_by_channel_two_periods', 1
  );
  IF receipt->>'result_status' IS DISTINCT FROM 'approved_baseline'
    OR receipt->>'released_snapshot_id' IS NULL THEN
    RAISE EXCEPTION '0165 normal trusted channel release was not approved_baseline: %', receipt;
  END IF;
  released_snapshot_id_value := (receipt->>'released_snapshot_id')::uuid;
  SELECT protected_report INTO STRICT report
  FROM app_private.management_report_snapshots WHERE management_report_snapshots.snapshot_id = released_snapshot_id_value;
  IF report->'periods'->>'period_boundary_id' IS DISTINCT FROM 'iso_week_monday_v1'
    OR NOT EXISTS (SELECT 1 FROM jsonb_array_elements(report->'cells') AS cell
      WHERE cell->>'category_key' = 'voice_call' AND cell->>'privacy_status' = 'displayed'
        AND cell->>'value_count' = '12') THEN
    RAISE EXCEPTION '0165 trusted snapshot did not retain the legacy calendar: %', report;
  END IF;

  INSERT INTO public.fixture_0165_channel_week_case
  VALUES(c, release_request, released_snapshot_id_value, receipt, report, cutoff, calculation_document);
  IF app_private.read_authorized_management_report_snapshot_v1(
       (c->>'actor')::uuid,(c->>'project')::uuid,released_snapshot_id_value
     )->'protected_report' IS DISTINCT FROM report
    OR app_private.release_management_report_snapshot_v2(
       release_request,(c->>'actor')::uuid,(c->>'project')::uuid,
       'contact_sessions_by_channel_two_periods',1
     ) IS DISTINCT FROM receipt THEN
    RAISE EXCEPTION '0165 normal v1 detail or exact release replay failed before upgrade';
  END IF;
END
$normal_v1_baseline$;

CREATE TABLE public.fixture_0165_channel_week_catalog AS
SELECT oid, to_jsonb(procedure) AS catalog_row
FROM pg_proc procedure
WHERE pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace);
CREATE TABLE public.fixture_0165_channel_week_snapshot AS
SELECT pg_temp.fixture_database_state() AS business_state,
  (SELECT count(*) FROM app_migrations.schema_migrations) AS migration_count;
COMMIT;

CREATE FUNCTION public.fixture_0165_channel_week_assert_upgrade()
RETURNS void LANGUAGE plpgsql AS $function$
DECLARE
  saved public.fixture_0165_channel_week_snapshot%ROWTYPE;
  item public.fixture_0165_channel_week_case%ROWTYPE;
  before_read jsonb;
  after_read jsonb;
  access_key text := 'app_private.management_report_snapshot_access_events';
BEGIN
  SELECT * INTO STRICT saved FROM public.fixture_0165_channel_week_snapshot;
  IF (SELECT count(*) FROM app_migrations.schema_migrations) <> saved.migration_count + 1
    OR (SELECT count(*) FROM pg_proc WHERE pronamespace IN ('app_data'::regnamespace,'app_private'::regnamespace))
      <> (SELECT count(*) FROM public.fixture_0165_channel_week_catalog) + 3
    OR EXISTS (
      SELECT 1 FROM public.fixture_0165_channel_week_catalog old
      LEFT JOIN pg_proc live ON live.oid=old.oid
      WHERE CASE WHEN old.oid='app_private.execute_management_contact_session_report_v1(uuid,text,integer,text,timestamptz)'::regprocedure
        THEN old.catalog_row-'prosrc' IS DISTINCT FROM to_jsonb(live)-'prosrc'
          OR old.catalog_row->>'prosrc' IS NOT DISTINCT FROM live.prosrc
        ELSE old.catalog_row IS DISTINCT FROM to_jsonb(live) END
    ) THEN
    RAISE EXCEPTION '0165 to 0166 changed old rows or catalog beyond the shared channel executor source';
  END IF;

  IF (SELECT count(*) FROM app_private.management_report_definitions) <>
      jsonb_array_length(saved.business_state->'app_private.management_report_definitions') + 1
    OR NOT (saved.business_state->'app_private.management_report_definitions') @>
      (SELECT coalesce(jsonb_agg(to_jsonb(definition)), '[]'::jsonb)
       FROM app_private.management_report_definitions definition
       WHERE NOT (definition.report_id='contact_sessions_by_channel_two_periods' AND definition.report_version=2))
    OR NOT EXISTS (
      SELECT 1 FROM app_private.management_report_definitions
      WHERE report_id='contact_sessions_by_channel_two_periods' AND report_version=2
        AND query_fingerprint='management-report:contact_sessions_by_channel_two_periods:v2'
        AND period_boundary_id='iso_week_monday_v2'
    )
    OR (pg_temp.fixture_database_state()-'app_private.management_report_definitions')
      IS DISTINCT FROM (saved.business_state-'app_private.management_report_definitions') THEN
    RAISE EXCEPTION '0165 to 0166 changed old definition or business rows beyond the one v2 definition';
  END IF;

  SELECT * INTO STRICT item FROM public.fixture_0165_channel_week_case;
  before_read := pg_temp.fixture_database_state();
  IF app_private.execute_management_contact_session_report_v1(
       (item.context->>'project')::uuid, 'contact_sessions_by_channel_two_periods', 1,
       item.context->>'zone', item.calculation_cutoff
     ) IS DISTINCT FROM item.calculation_document THEN
    RAISE EXCEPTION '0165 ordinary v1 calculation changed after 0166';
  END IF;
  IF app_private.read_authorized_management_report_snapshot_v1(
       (item.context->>'actor')::uuid,(item.context->>'project')::uuid,item.snapshot_id
     )->'protected_report' IS DISTINCT FROM item.report
    OR app_private.release_management_report_snapshot_v2(
       item.request_id,(item.context->>'actor')::uuid,(item.context->>'project')::uuid,
       'contact_sessions_by_channel_two_periods',1
     ) IS DISTINCT FROM item.receipt THEN
    RAISE EXCEPTION '0165 trusted v1 detail or exact release replay changed after 0166';
  END IF;
  after_read := pg_temp.fixture_database_state();
  IF (before_read-ARRAY[access_key]) IS DISTINCT FROM (after_read-ARRAY[access_key])
    OR jsonb_array_length(after_read->access_key) <> jsonb_array_length(before_read->access_key)+1 THEN
    RAISE EXCEPTION '0165 frozen v1 read/replay changed rows beyond its single normal detail-read audit event';
  END IF;
END
$function$;

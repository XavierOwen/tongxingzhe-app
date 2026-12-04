\set ON_ERROR_STOP on
\set fixture_0164_definitions_only true
\ir ../0164_management_report_frozen_periods.sql
\unset fixture_0164_definitions_only

BEGIN;
SET LOCAL TIME ZONE 'UTC';
DO $baseline$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0173_management_current_city_week_v2_release' THEN
    RAISE EXCEPTION 'consent week release upgrade requires the real 0173 baseline';
  END IF;
END
$baseline$;

CREATE TABLE public.fixture_0173_consent_week_release_case (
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
  request_value uuid := gen_random_uuid();
  cutoff_value timestamptz;
  calculation_document jsonb;
  receipt jsonb;
  released_snapshot_id_value uuid;
  report jsonb;
BEGIN
  c := pg_temp.fixture_0164_seed('0173-consent-week-release-upgrade');
  cutoff_value := clock_timestamp();
  calculation_document := app_private.execute_management_follow_up_consent_ratio_report_v1(
    (c->>'actor')::uuid, (c->>'project')::uuid, c->>'zone', cutoff_value
  );
  IF calculation_document->>'report_version' IS DISTINCT FROM '1'
    OR calculation_document->'periods'->>'period_boundary_id' IS DISTINCT FROM 'iso_week_monday_v1' THEN
    RAISE EXCEPTION '0173 baseline did not produce an ordinary v1 enabled-consent report: %', calculation_document;
  END IF;

  receipt := app_private.release_management_follow_up_consent_ratio_report_snapshot_v1(
    request_value, (c->>'actor')::uuid, (c->>'project')::uuid,
    'contact_target_follow_up_consent_ratio_two_periods', 1
  );
  IF receipt->>'result_status' IS DISTINCT FROM 'approved_baseline'
    OR receipt->>'released_snapshot_id' IS NULL THEN
    RAISE EXCEPTION '0173 normal trusted v1 enabled-consent release was not approved_baseline: %', receipt;
  END IF;
  released_snapshot_id_value := (receipt->>'released_snapshot_id')::uuid;
  SELECT protected_report INTO STRICT report
  FROM app_private.management_report_snapshots AS snapshot_row
  WHERE snapshot_row.snapshot_id=released_snapshot_id_value;
  IF report->>'report_version' IS DISTINCT FROM '1'
    OR report->'periods'->>'period_boundary_id' IS DISTINCT FROM 'iso_week_monday_v1' THEN
    RAISE EXCEPTION '0173 trusted v1 enabled-consent snapshot did not retain its legacy calendar: %', report;
  END IF;

  INSERT INTO public.fixture_0173_consent_week_release_case
  VALUES(c, request_value, released_snapshot_id_value, receipt, report, cutoff_value, calculation_document);
  PERFORM pg_temp.fixture_0164_read_replay(c, jsonb_build_array(jsonb_build_object(
    'family','consent','request',request_value,'snapshot',released_snapshot_id_value,
    'receipt',receipt,'report',report
  )));
END
$normal_v1_baseline$;

CREATE TABLE public.fixture_0173_consent_week_release_catalog AS
SELECT oid, to_jsonb(procedure) AS catalog_row
FROM pg_proc procedure
WHERE pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace);
CREATE TABLE public.fixture_0173_consent_week_release_snapshot AS
SELECT pg_temp.fixture_database_state() AS business_state,
  (SELECT count(*) FROM app_migrations.schema_migrations) AS migration_count;
COMMIT;

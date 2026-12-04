\set ON_ERROR_STOP on
\set fixture_0164_definitions_only true
\ir ../0164_management_report_frozen_periods.sql
\unset fixture_0164_definitions_only

BEGIN;
SET LOCAL TIME ZONE 'UTC';

DO $baseline$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0181_questionnaire_publication_question_ids' THEN
    RAISE EXCEPTION 'report cutoff upgrade requires the real 0181 baseline';
  END IF;
END
$baseline$;

CREATE TABLE public.fixture_0181_management_report_week_v2_cutoff_case (
  context jsonb NOT NULL,
  request_id uuid NOT NULL,
  snapshot_id uuid NOT NULL,
  receipt jsonb NOT NULL,
  report jsonb NOT NULL,
  archive_row jsonb NOT NULL,
  cutoff_455 timestamptz NOT NULL,
  cutoff_456 timestamptz NOT NULL,
  before_455 jsonb NOT NULL,
  before_456 jsonb NOT NULL
);

DO $seed$
DECLARE
  c jsonb;
  request_value uuid := gen_random_uuid();
  receipt_value jsonb;
  snapshot_value uuid;
  report_value jsonb;
  archive_value jsonb;
  cutoff_base timestamptz;
  cutoff_455_value timestamptz;
  cutoff_456_value timestamptz;
  before_455_value jsonb;
  before_456_value jsonb;
BEGIN
  c := pg_temp.fixture_0164_seed('0181-report-week-v2-cutoff-upgrade');

  -- Both normal reports use the same seeded, authorized project and differ only by one microsecond.
  cutoff_base := date_trunc('second', clock_timestamp()) + interval '1 hour';
  cutoff_455_value := cutoff_base + interval '455 microseconds';
  cutoff_456_value := cutoff_base + interval '456 microseconds';
  before_455_value := app_private.execute_management_contact_session_report_v2(
    (c->>'project')::uuid, cutoff_455_value
  );
  before_456_value := app_private.execute_management_contact_session_report_v2(
    (c->>'project')::uuid, cutoff_456_value
  );
  IF before_455_value->'periods'->>'data_cutoff_utc' IS DISTINCT FROM before_456_value->'periods'->>'data_cutoff_utc'
    OR before_455_value->'periods'->>'data_cutoff_utc' IS DISTINCT FROM to_char(cutoff_455_value AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')
    OR before_456_value->'periods'->>'data_cutoff_utc' IS DISTINCT FROM to_char(cutoff_456_value AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')
  THEN
    RAISE EXCEPTION '0181 expected the two pre-fix v2 cutoffs to share their millisecond metadata: %, %, %, %',
      cutoff_455_value, cutoff_456_value, before_455_value, before_456_value;
  END IF;

  receipt_value := app_private.release_management_channel_week_v2(
    request_value, (c->>'actor')::uuid, (c->>'project')::uuid
  );
  IF receipt_value->>'result_status' IS DISTINCT FROM 'approved_baseline'
    OR receipt_value->>'released_snapshot_id' IS NULL THEN
    RAISE EXCEPTION '0181 seeded normal channel v2 release was not approved_baseline: %', receipt_value;
  END IF;
  snapshot_value := (receipt_value->>'released_snapshot_id')::uuid;
  SELECT release_row.protected_report, to_jsonb(release_row)
  INTO STRICT report_value, archive_value
  FROM app_private.management_channel_week_v2_releases AS release_row
  WHERE release_row.release_request_id = request_value
    AND release_row.snapshot_id = snapshot_value
    AND release_row.result_document = receipt_value;

  INSERT INTO public.fixture_0181_management_report_week_v2_cutoff_case
  VALUES (c, request_value, snapshot_value, receipt_value, report_value, archive_value,
    cutoff_455_value, cutoff_456_value, before_455_value, before_456_value);
END
$seed$;

CREATE TABLE public.fixture_0181_management_report_week_v2_cutoff_catalog AS
SELECT oid, to_jsonb(procedure) AS catalog_row
FROM pg_catalog.pg_proc AS procedure
WHERE procedure.pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace);

CREATE TABLE public.fixture_0181_management_report_week_v2_cutoff_snapshot AS
SELECT pg_temp.fixture_database_state() AS business_state,
  (SELECT count(*) FROM app_migrations.schema_migrations) AS migration_count;

COMMIT;

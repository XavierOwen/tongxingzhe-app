\set ON_ERROR_STOP on
\set fixture_0164_definitions_only true
\ir 0164_management_report_frozen_periods.sql
\unset fixture_0164_definitions_only

BEGIN;
SET LOCAL TIME ZONE 'UTC';

DO $cutoff_precision$
DECLARE
  context jsonb := pg_temp.fixture_0164_seed('management-week-v2-cutoff-precision');
  millisecond timestamptz := date_trunc('milliseconds', clock_timestamp()) + interval '1 second';
  earlier_cutoff timestamptz := millisecond + interval '455 microseconds';
  later_cutoff timestamptz := millisecond + interval '456 microseconds';
  aligned_report jsonb;
  earlier_report jsonb;
  later_report jsonb;
  aligned_legacy_periods jsonb;
  earlier_legacy_periods jsonb;
  later_legacy_periods jsonb;
  pair_assessment jsonb;
BEGIN
  earlier_report := app_private.execute_management_contact_session_report_v2(
    (context->>'project')::uuid, earlier_cutoff
  );
  later_report := app_private.execute_management_contact_session_report_v2(
    (context->>'project')::uuid, later_cutoff
  );

  IF earlier_report#>>'{periods,data_cutoff_utc}' IS DISTINCT FROM
      to_char(earlier_cutoff AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
    OR later_report#>>'{periods,data_cutoff_utc}' IS DISTINCT FROM
      to_char(later_cutoff AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
    OR earlier_report#>>'{periods,data_cutoff_utc}' = later_report#>>'{periods,data_cutoff_utc}'
    OR ((earlier_report->'periods') - 'data_cutoff_utc') IS DISTINCT FROM
      ((later_report->'periods') - 'data_cutoff_utc')
    OR earlier_report->'cells' IS DISTINCT FROM later_report->'cells'
  THEN
    RAISE EXCEPTION 'v2 report did not retain the distinct microsecond cutoffs with stable periods and cells';
  END IF;

  pair_assessment := app_private.assess_management_channel_week_v2_pair_release(
    earlier_report, later_report
  );
  IF pair_assessment->>'result_status' IS DISTINCT FROM 'approved'
    OR pair_assessment->'reason_codes' IS DISTINCT FROM '[]'::jsonb
    OR pair_assessment->'earlier_data_cutoff_utc' IS DISTINCT FROM
      earlier_report#>'{periods,data_cutoff_utc}'
    OR pair_assessment->'later_data_cutoff_utc' IS DISTINCT FROM
      later_report#>'{periods,data_cutoff_utc}'
  THEN
    RAISE EXCEPTION 'v2 pair assessor did not approve increasing microsecond cutoffs: %', pair_assessment;
  END IF;

  aligned_report := app_private.execute_management_contact_session_report_v2(
    (context->>'project')::uuid, millisecond
  );
  IF aligned_report#>>'{periods,data_cutoff_utc}' IS DISTINCT FROM
      to_char(millisecond AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')
  THEN
    RAISE EXCEPTION 'millisecond-aligned v2 cutoff changed its instant';
  END IF;

  aligned_legacy_periods := app_private.resolve_management_report_periods_v1(
    context->>'zone', millisecond
  );
  earlier_legacy_periods := app_private.resolve_management_report_periods_v1(
    context->>'zone', earlier_cutoff
  );
  later_legacy_periods := app_private.resolve_management_report_periods_v1(
    context->>'zone', later_cutoff
  );
  IF earlier_legacy_periods->>'data_cutoff_utc' IS DISTINCT FROM
      later_legacy_periods->>'data_cutoff_utc'
    OR earlier_legacy_periods->>'data_cutoff_utc' IS DISTINCT FROM
      to_char(earlier_cutoff AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')
    OR aligned_legacy_periods->>'data_cutoff_utc' IS DISTINCT FROM
      to_char(millisecond AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')
  THEN
    RAISE EXCEPTION 'legacy v1 resolver no longer demonstrates its millisecond precision';
  END IF;
END
$cutoff_precision$;

ROLLBACK;
SELECT 'management week v2 cutoff microsecond precision passed' AS result;

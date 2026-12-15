\set ON_ERROR_STOP on

\if :{?legacy_report_week}
\else
\set legacy_report_week false
\endif

BEGIN;

INSERT INTO app_data.app_users (app_user_id)
VALUES
  ('a6600000-0000-4000-8000-000000000001'::uuid),
  ('a6600000-0000-4000-8000-000000000002'::uuid),
  ('a6600000-0000-4000-8000-000000000003'::uuid);

INSERT INTO app_data.workspaces (
  workspace_id, workspace_kind, display_name
) VALUES (
  'a6200000-0000-4000-8000-000000000001'::uuid,
  'organization',
  'Synthetic Vostok report workspace'
);

INSERT INTO app_data.projects (
  project_id, workspace_id, display_name
) VALUES (
  'a6300000-0000-4000-8000-000000000001'::uuid,
  'a6200000-0000-4000-8000-000000000001'::uuid,
  'Synthetic Vostok report project'
);

INSERT INTO app_data.questionnaire_versions (
  questionnaire_version_id, project_id, version_number, status, is_current
) VALUES (
  'a6400000-0000-4000-8000-000000000001'::uuid,
  'a6300000-0000-4000-8000-000000000001'::uuid,
  1,
  'published',
  true
);

SELECT app_private.configure_project_reporting_time_zone_v1(
  'a6600000-0000-4000-8000-000000000099'::uuid,
  'a6600000-0000-4000-8000-000000000001'::uuid,
  'a6300000-0000-4000-8000-000000000001'::uuid,
  0,
  'Antarctica/Vostok',
  '2023-01-01 00:00:00+00'::timestamptz
);

-- Twelve accepted contacts in each true ISO week, split evenly across three contributors.
INSERT INTO app_data.contacts (
  contact_id,
  app_user_id,
  workspace_id,
  project_id,
  questionnaire_version_id,
  occurred_at_utc,
  occurred_time_zone,
  first_submitted_at_utc,
  channel,
  location_kind,
  reach_count,
  interest_level
)
SELECT
  'vostok-' || period_row.period_key || '-' || series_row::text,
  CASE
    WHEN series_row <= 4
      THEN 'a6600000-0000-4000-8000-000000000001'::uuid
    WHEN series_row <= 8
      THEN 'a6600000-0000-4000-8000-000000000002'::uuid
    ELSE 'a6600000-0000-4000-8000-000000000003'::uuid
  END,
  'a6200000-0000-4000-8000-000000000001'::uuid,
  'a6300000-0000-4000-8000-000000000001'::uuid,
  'a6400000-0000-4000-8000-000000000001'::uuid,
  CASE period_row.period_key
    WHEN 'previous' THEN '2023-12-05 12:00:00+00'::timestamptz
    ELSE '2023-12-12 12:00:00+00'::timestamptz
  END,
  'Antarctica/Vostok',
  CASE period_row.period_key
    WHEN 'previous' THEN '2023-12-05 13:00:00+00'::timestamptz
    ELSE '2023-12-12 13:00:00+00'::timestamptz
  END,
  'voice_call',
  'not_applicable',
  1,
  2
FROM (VALUES ('previous'::text), ('current'::text)) AS period_row(period_key)
CROSS JOIN generate_series(1, 12) AS series_row;

-- The first Monday midnight is the inclusive start of the new week.
INSERT INTO app_data.contacts (
  contact_id,
  app_user_id,
  workspace_id,
  project_id,
  questionnaire_version_id,
  occurred_at_utc,
  occurred_time_zone,
  first_submitted_at_utc,
  channel,
  location_kind,
  reach_count,
  interest_level
) VALUES (
  'vostok-second-midnight-week-contact',
  'a6600000-0000-4000-8000-000000000001'::uuid,
  'a6200000-0000-4000-8000-000000000001'::uuid,
  'a6300000-0000-4000-8000-000000000001'::uuid,
  'a6400000-0000-4000-8000-000000000001'::uuid,
  '2023-12-17 17:00:00+00'::timestamptz,
  'Antarctica/Vostok',
  '2023-12-17 17:01:00+00'::timestamptz,
  'voice_call',
  'not_applicable',
  1,
  2
);

\if :legacy_report_week
CREATE FUNCTION pg_temp.vostok_report(cutoff_utc timestamptz)
RETURNS jsonb
LANGUAGE sql
AS $function$
  SELECT app_private.execute_management_contact_session_report_v1(
    'a6300000-0000-4000-8000-000000000001'::uuid,
    'contact_sessions_by_channel_two_periods',
    1,
    'Antarctica/Vostok',
    cutoff_utc
  )
$function$;
\else
CREATE FUNCTION pg_temp.vostok_report(cutoff_utc timestamptz)
RETURNS jsonb
LANGUAGE sql
AS $function$
  SELECT app_private.execute_management_contact_session_report_v2(
    'a6300000-0000-4000-8000-000000000001'::uuid,
    cutoff_utc
  )
$function$;
\endif

DO $fixture$
DECLARE
  cutoff_utc timestamptz;
  report_document jsonb;
  failures text[] := ARRAY[]::text[];
  expected_case record;
  actual_count integer;
  displayed_expected_cells integer;
BEGIN
  FOR expected_case IN
    SELECT * FROM (VALUES
      ('first-fold'::text, '2023-12-17 17:30:00+00'::timestamptz),
      ('second-fold'::text, '2023-12-17 19:30:00+00'::timestamptz)
    ) AS cutoff_case(case_name, cutoff_utc)
  LOOP
    cutoff_utc := expected_case.cutoff_utc;
    report_document := NULL;
    BEGIN
      report_document := pg_temp.vostok_report(cutoff_utc);
    EXCEPTION WHEN OTHERS THEN
      failures := array_append(failures,
        expected_case.case_name || ' cutoff was rejected: ' || SQLERRM);
    END;

    IF report_document IS NULL THEN
      failures := array_append(failures, expected_case.case_name || ' report was missing');
    ELSE
      IF report_document->'periods'->'previous_period'->>'start_utc'
          IS DISTINCT FROM '2023-12-03T17:00:00.000Z'
        OR report_document->'periods'->'previous_period'->>'until_utc'
          IS DISTINCT FROM '2023-12-10T17:00:00.000Z'
        OR report_document->'periods'->'current_period'->>'start_utc'
          IS DISTINCT FROM '2023-12-10T17:00:00.000Z'
        OR report_document->'periods'->'current_period'->>'until_utc'
          IS DISTINCT FROM '2023-12-17T17:00:00.000Z'
      THEN
        failures := array_append(failures,
          expected_case.case_name || ' period boundaries were incorrect: '
            || coalesce(report_document->'periods'::text, 'null'));
      END IF;

      SELECT (cell->>'value_count')::integer INTO actual_count
      FROM jsonb_array_elements(report_document->'cells') AS item(cell)
      WHERE cell->>'period_key' = 'current'
        AND cell->>'category_key' = 'voice_call'
        AND cell->>'privacy_status' = 'displayed';
      IF actual_count IS DISTINCT FROM 12 THEN
        failures := array_append(failures,
          expected_case.case_name || ' current voice_call expected 12, got '
            || coalesce(actual_count::text, 'missing or suppressed'));
      END IF;
      SELECT count(*) INTO displayed_expected_cells
      FROM jsonb_array_elements(report_document->'cells') AS item(cell)
      WHERE cell->>'period_key' IN ('previous', 'current')
        AND cell->>'category_key' = 'voice_call'
        AND cell->>'privacy_status' = 'displayed'
        AND cell->>'value_count' = '12';
      IF displayed_expected_cells <> 2 THEN
        failures := array_append(failures,
          expected_case.case_name || ' each completed week must display exactly 12 voice calls');
      END IF;
    END IF;
  END LOOP;

  IF cardinality(failures) > 0 THEN
    RAISE EXCEPTION 'Vostok management report regression: %',
      array_to_string(failures, '; ');
  END IF;
END
$fixture$;

\if :legacy_report_week
\else
DO $legacy_contract$
DECLARE
  candidate jsonb := pg_temp.vostok_report('2023-12-17 19:30:00+00');
BEGIN
  IF candidate->>'report_version' IS DISTINCT FROM '2'
    OR candidate->>'query_fingerprint' IS DISTINCT FROM 'management-report:contact_sessions_by_channel_two_periods:v2'
    OR candidate->>'reporting_time_zone_version_number' IS DISTINCT FROM '1'
    OR candidate #>> '{periods,reporting_time_zone}' IS DISTINCT FROM 'Antarctica/Vostok'
    OR candidate #>> '{periods,period_boundary_id}' IS DISTINCT FROM 'iso_week_monday_v2' THEN
    RAISE EXCEPTION 'version 2 channel report definition or time-zone lineage is incorrect';
  END IF;
  BEGIN
    PERFORM app_private.canonicalize_management_report_request_v1(jsonb_build_object(
      'report_id', candidate->'report_id', 'report_version', candidate->'report_version'
    ));
    RAISE EXCEPTION 'legacy channel canonicalizer must reject report version 2';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;
  BEGIN
    PERFORM app_private.validate_management_report_document_v1(
      candidate - 'reporting_time_zone_version_number'
    );
    RAISE EXCEPTION 'legacy channel validator must reject a version 2 report document';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;
END
$legacy_contract$;

DO $configured_transition$
DECLARE
  configuration jsonb;
  effective_at timestamptz;
  before_boundary jsonb;
  at_boundary jsonb;
BEGIN
  configuration := app_private.configure_project_reporting_time_zone_v1(
    'a6600000-0000-4000-8000-000000000098'::uuid,
    'a6600000-0000-4000-8000-000000000001'::uuid,
    'a6300000-0000-4000-8000-000000000001'::uuid,
    1,
    'UTC',
    '2023-12-10 19:30:00+00'::timestamptz
  );
  effective_at := (configuration->>'effective_from_utc')::timestamptz;
  -- Existing timezone revision changes still use the stored v1 boundary.
  IF effective_at IS DISTINCT FROM '2023-12-17 19:00:00+00'::timestamptz THEN
    RAISE EXCEPTION 'old Vostok version chose the wrong effective boundary: %', configuration;
  END IF;

  before_boundary := app_private.execute_management_contact_session_report_v2(
    'a6300000-0000-4000-8000-000000000001'::uuid,
    effective_at - interval '1 microsecond'
  );
  at_boundary := app_private.execute_management_contact_session_report_v2(
    'a6300000-0000-4000-8000-000000000001'::uuid,
    effective_at
  );
  IF before_boundary->>'reporting_time_zone_version_number' IS DISTINCT FROM '1'
    OR before_boundary->'periods'->>'reporting_time_zone' IS DISTINCT FROM 'Antarctica/Vostok'
    OR before_boundary #>> '{periods,current_period,until_utc}' IS DISTINCT FROM '2023-12-17T17:00:00.000Z'
    OR at_boundary->>'reporting_time_zone_version_number' IS DISTINCT FROM '2'
    OR at_boundary->'periods'->>'reporting_time_zone' IS DISTINCT FROM 'UTC'
  THEN
    RAISE EXCEPTION 'configured old/pending transition was not exact at effective_at: before=%, at=%',
      before_boundary, at_boundary;
  END IF;
END
$configured_transition$;

DO $calendar_controls$
DECLARE
  session_zone text;
  item record;
  periods jsonb;
  actual_previous_start timestamptz;
  actual_current_start timestamptz;
  actual_current_until timestamptz;
BEGIN
  FOREACH session_zone IN ARRAY ARRAY['UTC', 'America/Chicago', 'Pacific/Auckland'] LOOP
    PERFORM set_config('TimeZone', session_zone, true);
    FOR item IN SELECT * FROM (VALUES
      ('Chicago DST week'::text, 'America/Chicago'::text,
        '2030-03-11 06:00:00+00'::timestamptz,
        '2030-02-25 06:00:00+00'::timestamptz,
        '2030-03-04 06:00:00+00'::timestamptz,
        '2030-03-11 05:00:00+00'::timestamptz),
      ('Apia skipped date'::text, 'Pacific/Apia'::text,
        '2012-01-01 12:00:00+00'::timestamptz,
        '2011-12-19 10:00:00+00'::timestamptz,
        '2011-12-26 10:00:00+00'::timestamptz,
        '2012-01-01 10:00:00+00'::timestamptz)
    ) AS cases(case_name, reporting_time_zone, cutoff_utc,
      previous_start_utc, current_start_utc, current_until_utc) LOOP
      periods := app_private.resolve_management_report_periods_v2(
        item.reporting_time_zone, item.cutoff_utc
      );
      actual_previous_start := (periods->'previous_period'->>'start_utc')::timestamptz;
      actual_current_start := (periods->'current_period'->>'start_utc')::timestamptz;
      actual_current_until := (periods->'current_period'->>'until_utc')::timestamptz;
      IF periods->>'period_boundary_id' <> 'iso_week_monday_v2'
        OR actual_previous_start IS DISTINCT FROM item.previous_start_utc
        OR actual_current_start IS DISTINCT FROM item.current_start_utc
        OR actual_current_until IS DISTINCT FROM item.current_until_utc
      THEN
        RAISE EXCEPTION 'v2 boundary depends on session time zone % or mishandles %: %',
          session_zone, item.case_name, periods;
      END IF;
    END LOOP;
  END LOOP;
  PERFORM set_config('TimeZone', 'UTC', true);
END
$calendar_controls$;
\endif

\if :legacy_report_week
\else
\set author_project a6300000-0000-4000-8000-000000000001
CREATE TEMP VIEW author_report AS SELECT pg_temp.vostok_report('2023-12-17 19:30Z'::timestamptz) AS report;
\ir shared/organization_report_author_equivalence.sql
\endif

ROLLBACK;

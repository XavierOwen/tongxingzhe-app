\set ON_ERROR_STOP on

\if :{?legacy_interest_week}
\else
\set legacy_interest_week false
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
  'Synthetic Vostok interest workspace'
);

INSERT INTO app_data.projects (
  project_id, workspace_id, display_name
) VALUES (
  'a6300000-0000-4000-8000-000000000001'::uuid,
  'a6200000-0000-4000-8000-000000000001'::uuid,
  'Synthetic Vostok interest project'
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

-- Every period and level has 12 accepted contacts, split 4/4/4 across contributors.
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
  'vostok-interest-' || period_row.period_key || '-' || level_row::text
    || '-' || series_row::text,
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
  END + (series_row * interval '1 second'),
  'Antarctica/Vostok',
  CASE period_row.period_key
    WHEN 'previous' THEN '2023-12-05 12:01:00+00'::timestamptz
    ELSE '2023-12-12 12:01:00+00'::timestamptz
  END + (series_row * interval '1 second'),
  'voice_call',
  'not_applicable',
  1,
  level_row
FROM (VALUES ('previous'::text), ('current'::text)) AS period_row(period_key)
CROSS JOIN generate_series(0, 4) AS level_row
CROSS JOIN generate_series(1, 12) AS series_row;

-- This contact belongs to the new ISO week at the first local Monday midnight.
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
  'vostok-interest-second-midnight-level-two',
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

\if :legacy_interest_week
CREATE FUNCTION pg_temp.vostok_interest_report(cutoff_utc timestamptz)
RETURNS jsonb
LANGUAGE sql
AS $function$
  SELECT app_private.execute_management_interest_distribution_report_v1(
    'a6300000-0000-4000-8000-000000000001'::uuid,
    'Antarctica/Vostok',
    cutoff_utc
  )
$function$;
\else
CREATE FUNCTION pg_temp.vostok_interest_report(cutoff_utc timestamptz)
RETURNS jsonb
LANGUAGE sql
AS $function$
  SELECT app_private.execute_management_interest_distribution_report_v2(
    'a6300000-0000-4000-8000-000000000001'::uuid,
    cutoff_utc
  )
$function$;
\endif

DO $calendar$
DECLARE
  candidate jsonb;
  cutoff timestamptz;
  expected_cells jsonb;
  actual_level_two text;
  failures text[] := ARRAY[]::text[];
BEGIN
  SELECT jsonb_agg(jsonb_build_object(
    'period_key', periods.period_key, 'interest_level', levels.level,
    'cell_order', periods.first_cell + levels.level,
    'value_count', 12, 'privacy_status', 'displayed'
  ) ORDER BY periods.first_cell, levels.level) INTO expected_cells
  FROM (VALUES ('previous', 0), ('current', 5)) AS periods(period_key, first_cell)
  CROSS JOIN generate_series(0,4) AS levels(level);

  FOREACH cutoff IN ARRAY ARRAY['2023-12-17 17:30Z'::timestamptz, '2023-12-17 19:30Z'::timestamptz] LOOP
    candidate := NULL;
    BEGIN
      candidate := pg_temp.vostok_interest_report(cutoff);
    EXCEPTION WHEN invalid_parameter_value THEN
      failures := array_append(failures, cutoff || ' rejected: ' || SQLERRM);
      CONTINUE;
    END;
    IF candidate #>> '{periods,previous_period,start_utc}' IS DISTINCT FROM '2023-12-03T17:00:00.000Z'
      OR candidate #>> '{periods,previous_period,until_utc}' IS DISTINCT FROM '2023-12-10T17:00:00.000Z'
      OR candidate #>> '{periods,current_period,start_utc}' IS DISTINCT FROM '2023-12-10T17:00:00.000Z'
      OR candidate #>> '{periods,current_period,until_utc}' IS DISTINCT FROM '2023-12-17T17:00:00.000Z'
    THEN
      failures := array_append(failures, cutoff || ' incorrect completed periods: ' || coalesce((candidate->'periods')::text, 'missing'));
    END IF;
    IF candidate->'cells' IS DISTINCT FROM expected_cells THEN
      SELECT cell->>'value_count' INTO actual_level_two FROM jsonb_array_elements(candidate->'cells') AS item(cell)
      WHERE cell->>'period_key' = 'current' AND cell->>'interest_level' = '2';
      failures := array_append(failures, cutoff || ' expected all 10 displayed cells of 12; current interest level 2 is '
        || coalesce(actual_level_two, 'missing or suppressed'));
    END IF;
  END LOOP;

  IF cardinality(failures) > 0 THEN
    RAISE EXCEPTION 'Vostok interest report regression: %', array_to_string(failures, '; ');
  END IF;
END
$calendar$;

\if :legacy_interest_week
\else
DO $definition$
DECLARE
  candidate jsonb := pg_temp.vostok_interest_report('2023-12-17 19:30Z');
BEGIN
  IF candidate->>'report_version' IS DISTINCT FROM '2'
    OR candidate->>'query_fingerprint' IS DISTINCT FROM 'management-report:contact_sessions_by_interest_level_two_periods:v2'
    OR candidate #>> '{periods,period_boundary_id}' IS DISTINCT FROM 'iso_week_monday_v2'
    OR candidate #>> '{periods,reporting_time_zone}' IS DISTINCT FROM 'Antarctica/Vostok'
    OR candidate->>'reporting_time_zone_version_number' IS DISTINCT FROM '1'
  THEN
    RAISE EXCEPTION 'version 2 interest report definition or time-zone lineage is incorrect';
  END IF;
  BEGIN
    PERFORM app_private.validate_management_interest_report_document_v1(candidate - 'reporting_time_zone_version_number');
    RAISE EXCEPTION 'the v1 interest validator must reject a v2 computation';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;
END
$definition$;
\endif

\if :legacy_interest_week
\else
\set author_project a6300000-0000-4000-8000-000000000001
CREATE TEMP VIEW author_report AS SELECT pg_temp.vostok_interest_report('2023-12-17 19:30Z'::timestamptz) AS report;
\ir shared/organization_report_author_equivalence.sql
\endif

ROLLBACK;

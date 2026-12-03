\set ON_ERROR_STOP on
\if :{?legacy_current_city_week}
\else
\set legacy_current_city_week false
\endif

BEGIN;
INSERT INTO app_data.app_users(app_user_id) VALUES ('a6800000-0000-4000-8000-000000000001');
INSERT INTO app_data.workspaces(workspace_id, workspace_kind, display_name)
VALUES ('a6810000-0000-4000-8000-000000000001', 'organization', 'Synthetic Vostok current-city workspace');
INSERT INTO app_data.projects(project_id, workspace_id, display_name)
VALUES ('a6820000-0000-4000-8000-000000000001', 'a6810000-0000-4000-8000-000000000001', 'Synthetic Vostok current-city project');
SELECT app_private.configure_project_reporting_time_zone_v1(
  'a6840000-0000-4000-8000-000000000001', 'a6800000-0000-4000-8000-000000000001',
  'a6820000-0000-4000-8000-000000000001', 0, 'Antarctica/Vostok', '2023-01-01 00:00Z'
);

\if :legacy_current_city_week
CREATE FUNCTION pg_temp.vostok_current_city_report(cutoff timestamptz) RETURNS jsonb LANGUAGE sql AS $function$
  SELECT app_private.execute_management_current_city_contact_session_report_v1(
    'a6820000-0000-4000-8000-000000000001', 'Antarctica/Vostok', cutoff
  )
$function$;
\else
CREATE FUNCTION pg_temp.vostok_current_city_report(cutoff timestamptz) RETURNS jsonb LANGUAGE sql AS $function$
  SELECT app_private.execute_management_current_city_contact_session_report_v2(
    'a6820000-0000-4000-8000-000000000001', cutoff
  )
$function$;
\endif

DO $calendar$
DECLARE
  cutoff timestamptz;
  candidate jsonb;
  failures text[] := ARRAY[]::text[];
BEGIN
  FOREACH cutoff IN ARRAY ARRAY['2023-12-17 17:30Z'::timestamptz, '2023-12-17 19:30Z'::timestamptz] LOOP
    BEGIN
      candidate := pg_temp.vostok_current_city_report(cutoff);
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
    -- A current tree published after this historical cutoff is not reportable.
    IF candidate->>'result_status' IS DISTINCT FROM 'unavailable'
      OR candidate->>'reason_code' IS DISTINCT FROM 'selection_history_unavailable'
      OR candidate ? 'cells'
    THEN
      failures := array_append(failures, cutoff || ' historical target availability changed');
    END IF;
  END LOOP;
  IF cardinality(failures) > 0 THEN
    RAISE EXCEPTION 'Vostok current-city report regression: %', array_to_string(failures, '; ');
  END IF;
END
$calendar$;

\if :legacy_current_city_week
\else
DO $definition$
DECLARE candidate jsonb := pg_temp.vostok_current_city_report('2023-12-17 19:30Z');
BEGIN
  IF candidate->>'report_version' IS DISTINCT FROM '2'
    OR candidate->>'query_fingerprint' IS DISTINCT FROM 'management-report:contact_sessions_by_current_city_two_periods:v2'
    OR candidate #>> '{periods,period_boundary_id}' IS DISTINCT FROM 'iso_week_monday_v2'
    OR candidate #>> '{periods,reporting_time_zone}' IS DISTINCT FROM 'Antarctica/Vostok'
    OR candidate->>'reporting_time_zone_version_number' IS DISTINCT FROM '1'
  THEN
    RAISE EXCEPTION 'version 2 current-city definition or time-zone lineage is incorrect';
  END IF;
END
$definition$;
\endif

ROLLBACK;

\set ON_ERROR_STOP on

\if :{?legacy_original_week}
\else
\set legacy_original_week false
\endif

BEGIN;
SET LOCAL TIME ZONE 'UTC';

INSERT INTO app_data.app_users (app_user_id, status) VALUES
  ('a6800000-0000-4000-8000-000000000001'::uuid, 'active'),
  ('a6800000-0000-4000-8000-000000000002'::uuid, 'active'),
  ('a6800000-0000-4000-8000-000000000003'::uuid, 'active');

INSERT INTO app_data.workspaces (workspace_id, workspace_kind, display_name)
VALUES ('a6810000-0000-4000-8000-000000000001'::uuid, 'organization', 'Synthetic Vostok original-region workspace');
INSERT INTO app_data.projects (project_id, workspace_id, display_name)
VALUES ('a6820000-0000-4000-8000-000000000001'::uuid,
  'a6810000-0000-4000-8000-000000000001'::uuid, 'Synthetic Vostok original-region project');
INSERT INTO app_data.questionnaire_versions (
  questionnaire_version_id, project_id, version_number, status, is_current
) VALUES (
  'a6830000-0000-4000-8000-000000000001'::uuid,
  'a6820000-0000-4000-8000-000000000001'::uuid, 1, 'published', true
);

SELECT app_private.configure_project_reporting_time_zone_v1(
  'a6800000-0000-4000-8000-000000000099'::uuid,
  'a6800000-0000-4000-8000-000000000001'::uuid,
  'a6820000-0000-4000-8000-000000000001'::uuid,
  0, 'Antarctica/Vostok', '2023-01-01 00:00:00+00'::timestamptz
);

-- Publish a real synthetic original source tree through the normal tree writer.
INSERT INTO app_data.canonical_region_tree_releases (tree_version, lifecycle_state, is_current)
VALUES ('fixture-168-vostok-original-v1', 'draft', false);
INSERT INTO app_data.canonical_region_versions (
  region_id, tree_version, parent_region_id, canonical_name, kind
) VALUES
  ('fixture-168-vostok-country', 'fixture-168-vostok-original-v1', NULL, 'Synthetic Country', 'country'),
  ('fixture-168-vostok-city', 'fixture-168-vostok-original-v1', 'fixture-168-vostok-country', 'Synthetic City', 'city'),
  ('fixture-168-vostok-venue', 'fixture-168-vostok-original-v1', 'fixture-168-vostok-city', 'Synthetic Venue', 'venue');
INSERT INTO app_data.canonical_region_boundaries (boundary_id, region_id, tree_version, boundary)
VALUES ('fixture-168-vostok-boundary', 'fixture-168-vostok-venue', 'fixture-168-vostok-original-v1',
  polygon '((-88.00,41.60),(-87.90,41.60),(-87.90,41.70),(-88.00,41.70))');
SELECT app_private.publish_canonical_region_tree_v1('fixture-168-vostok-original-v1', false);

CREATE TEMP TABLE fixture_168_vostok_source_fingerprint AS
SELECT content_fingerprint
FROM app_data.canonical_region_tree_releases
WHERE tree_version = 'fixture-168-vostok-original-v1';

-- Two true ISO weeks, each with ten accepted sessions split across three contributors.
INSERT INTO app_data.contacts (
  contact_id, app_user_id, workspace_id, project_id, questionnaire_version_id,
  occurred_at_utc, occurred_time_zone, first_submitted_at_utc, channel,
  location_kind, place_name, smallest_region_id, region_tree_version,
  reach_count, interest_level
)
SELECT
  'fixture-168-vostok-' || period_row.period_key || '-' || series_row::text,
  CASE WHEN series_row <= 4 THEN 'a6800000-0000-4000-8000-000000000001'::uuid
    WHEN series_row <= 7 THEN 'a6800000-0000-4000-8000-000000000002'::uuid
    ELSE 'a6800000-0000-4000-8000-000000000003'::uuid END,
  'a6810000-0000-4000-8000-000000000001'::uuid,
  'a6820000-0000-4000-8000-000000000001'::uuid,
  'a6830000-0000-4000-8000-000000000001'::uuid,
  CASE period_row.period_key WHEN 'previous' THEN '2023-12-05 12:00:00+00'::timestamptz
    ELSE '2023-12-12 12:00:00+00'::timestamptz END,
  'Antarctica/Vostok', '2023-12-15 12:00:00+00'::timestamptz,
  'face_to_face', 'resolved', 'Synthetic source venue',
  'fixture-168-vostok-venue', 'fixture-168-vostok-original-v1', 1, 2
FROM (VALUES ('previous'::text), ('current'::text)) AS period_row(period_key)
CROSS JOIN generate_series(1, 10) AS series_row;

-- This valid accepted source lies exactly at the first local Monday midnight.
-- v2 excludes it from the completed week; the old v1 second-fold range includes it.
INSERT INTO app_data.contacts (
  contact_id, app_user_id, workspace_id, project_id, questionnaire_version_id,
  occurred_at_utc, occurred_time_zone, first_submitted_at_utc, channel,
  location_kind, place_name, smallest_region_id, region_tree_version,
  reach_count, interest_level
) VALUES (
  'fixture-168-vostok-first-midnight',
  'a6800000-0000-4000-8000-000000000001'::uuid,
  'a6810000-0000-4000-8000-000000000001'::uuid,
  'a6820000-0000-4000-8000-000000000001'::uuid,
  'a6830000-0000-4000-8000-000000000001'::uuid,
  '2023-12-17 17:00:00+00'::timestamptz,
  'Antarctica/Vostok', '2023-12-17 17:01:00+00'::timestamptz,
  'face_to_face', 'resolved', 'Synthetic source venue',
  'fixture-168-vostok-venue', 'fixture-168-vostok-original-v1', 1, 2
);

INSERT INTO app_data.contact_revisions (
  contact_id, revision_number, revision_kind, revised_by_app_user_id, snapshot
)
SELECT
  'fixture-168-vostok-' || period_row.period_key || '-' || series_row::text,
  1, 'submitted',
  CASE WHEN series_row <= 4 THEN 'a6800000-0000-4000-8000-000000000001'::uuid
    WHEN series_row <= 7 THEN 'a6800000-0000-4000-8000-000000000002'::uuid
    ELSE 'a6800000-0000-4000-8000-000000000003'::uuid END,
  jsonb_build_object('contactId', 'fixture-168-vostok-' || period_row.period_key || '-' || series_row::text,
    'location', jsonb_build_object('kind','resolved','placeName','Synthetic source venue',
      'smallestRegionId','fixture-168-vostok-venue','regionTreeVersion','fixture-168-vostok-original-v1'))
FROM (VALUES ('previous'::text), ('current'::text)) AS period_row(period_key)
CROSS JOIN generate_series(1, 10) AS series_row;

INSERT INTO app_data.contact_revisions (
  contact_id, revision_number, revision_kind, revised_by_app_user_id, snapshot
) VALUES (
  'fixture-168-vostok-first-midnight', 1, 'submitted',
  'a6800000-0000-4000-8000-000000000001'::uuid,
  jsonb_build_object('contactId','fixture-168-vostok-first-midnight',
    'location',jsonb_build_object('kind','resolved','placeName','Synthetic source venue',
      'smallestRegionId','fixture-168-vostok-venue','regionTreeVersion','fixture-168-vostok-original-v1'))
);

INSERT INTO app_data.change_feed (
  app_user_id, workspace_id, project_id, aggregate_id, revision_number, change_type
) VALUES (
  'a6800000-0000-4000-8000-000000000001'::uuid,
  'a6810000-0000-4000-8000-000000000001'::uuid,
  'a6820000-0000-4000-8000-000000000001'::uuid,
  'fixture-168-vostok-original-source', 1, 'contact.submitted'
);

\if :legacy_original_week
CREATE FUNCTION pg_temp.vostok_original_report(cutoff_utc timestamptz)
RETURNS jsonb LANGUAGE sql AS $function$
  SELECT app_private.execute_management_original_region_contact_session_report_v1(
    'a6820000-0000-4000-8000-000000000001'::uuid, 'Antarctica/Vostok', cutoff_utc
  )
$function$;
\else
CREATE FUNCTION pg_temp.vostok_original_report(cutoff_utc timestamptz)
RETURNS jsonb LANGUAGE sql AS $function$
  SELECT app_private.execute_management_original_region_contact_session_report_v2(
    'a6820000-0000-4000-8000-000000000001'::uuid, cutoff_utc
  )
$function$;
\endif

DO $calendar$
DECLARE
  candidate jsonb;
  cutoff timestamptz;
  source_fingerprint text;
  actual_count text;
  expected_cells integer;
  failures text[] := ARRAY[]::text[];
BEGIN
  SELECT content_fingerprint INTO STRICT source_fingerprint FROM fixture_168_vostok_source_fingerprint;
  FOREACH cutoff IN ARRAY ARRAY['2023-12-17 17:30Z'::timestamptz, '2023-12-17 19:30Z'::timestamptz] LOOP
    BEGIN
      candidate := pg_temp.vostok_original_report(cutoff);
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
    IF candidate #>> '{source_tree_context,result_status}' IS DISTINCT FROM 'selected'
      OR candidate #>> '{source_tree_context,source_tree_version}' IS DISTINCT FROM 'fixture-168-vostok-original-v1'
      OR candidate #>> '{source_tree_context,source_content_fingerprint}' IS DISTINCT FROM source_fingerprint
    THEN
      failures := array_append(failures, cutoff || ' original source lineage changed');
    END IF;
    SELECT count(*) FILTER (WHERE cell->>'value_count' = '10'),
      max(cell->>'value_count') FILTER (WHERE cell->>'period_key' = 'current')
      INTO expected_cells, actual_count
    FROM jsonb_array_elements(candidate->'cells') AS item(cell)
    WHERE cell->>'city_id' = 'fixture-168-vostok-city' AND cell->>'privacy_status' = 'displayed';
    IF expected_cells <> 2 THEN
      failures := array_append(failures, cutoff || ' expected each completed week to show 10; current week is '
        || coalesce(actual_count, 'missing or suppressed'));
    END IF;
  END LOOP;
  IF cardinality(failures) > 0 THEN
    RAISE EXCEPTION 'Vostok original-region report regression: %', array_to_string(failures, '; ');
  END IF;
END
$calendar$;

\if :legacy_original_week
\else
DO $definition$
DECLARE candidate jsonb := pg_temp.vostok_original_report('2023-12-17 19:30Z');
BEGIN
  IF candidate->>'report_version' IS DISTINCT FROM '2'
    OR candidate->>'query_fingerprint' IS DISTINCT FROM 'management-report:contact_sessions_by_original_region_two_periods:v2'
    OR candidate #>> '{periods,period_boundary_id}' IS DISTINCT FROM 'iso_week_monday_v2'
    OR candidate #>> '{periods,reporting_time_zone}' IS DISTINCT FROM 'Antarctica/Vostok'
    OR candidate->>'reporting_time_zone_version_number' IS DISTINCT FROM '1'
  THEN
    RAISE EXCEPTION 'version 2 original-region definition or time-zone lineage is incorrect';
  END IF;
END
$definition$;
\endif

\if :legacy_original_week
\else
\set author_project a6820000-0000-4000-8000-000000000001
CREATE TEMP VIEW author_report AS SELECT pg_temp.vostok_original_report('2023-12-17 19:30Z'::timestamptz) AS report;
\ir shared/organization_report_author_equivalence.sql
\endif

ROLLBACK;

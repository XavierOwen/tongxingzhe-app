\set ON_ERROR_STOP on
\set fixture_0164_definitions_only true
\ir ../0164_management_report_frozen_periods.sql
\unset fixture_0164_definitions_only

BEGIN;
SET LOCAL TIME ZONE 'UTC';
DO $baseline$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0171_management_interest_week_v2_release' THEN
    RAISE EXCEPTION 'original-region week release upgrade requires the real 0171 baseline';
  END IF;
END
$baseline$;

CREATE TABLE public.fixture_0171_original_region_week_release_case (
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
  cutoff_value timestamptz;
  project_value uuid;
  workspace_value uuid;
  actor_id uuid;
  questionnaire_id uuid;
  contributor_ids uuid[];
  tree_id text;
  venue_id text;
  displayed_week_count integer;
  request_value uuid := gen_random_uuid();
  calculation_document jsonb;
  receipt jsonb;
  released_snapshot_id_value uuid;
  report jsonb;
BEGIN
  c := pg_temp.fixture_0164_seed('0171-original-region-week-release-upgrade');
  project_value := (c->>'project')::uuid;
  workspace_value := (c->>'workspace')::uuid;
  actor_id := (c->>'actor')::uuid;
  contributor_ids := ARRAY[actor_id, gen_random_uuid(), gen_random_uuid()];
  INSERT INTO app_data.app_users(app_user_id) SELECT unnest(contributor_ids[2:3]);
  SELECT questionnaire_version_id INTO STRICT questionnaire_id
  FROM app_data.questionnaire_versions WHERE project_id=project_value AND is_current;
  SELECT version.tree_version, version.region_id INTO STRICT tree_id, venue_id
  FROM app_data.canonical_region_tree_releases AS tree
  JOIN app_data.canonical_region_versions AS version USING(tree_version)
  WHERE tree.is_current AND version.kind='venue';
  cutoff_value := clock_timestamp();
  periods := app_private.resolve_management_report_periods_v1(c->>'zone', cutoff_value);

  INSERT INTO app_data.contacts (
    contact_id, app_user_id, workspace_id, project_id, questionnaire_version_id,
    occurred_at_utc, occurred_time_zone, first_submitted_at_utc, channel, location_kind,
    place_name, smallest_region_id, region_tree_version, reach_count, interest_level
  )
  SELECT '0171-original-region-week-' || week.period_key || '-' || n::text,
    contributor_ids[1 + ((n - 1) / 4)], workspace_value, project_value, questionnaire_id,
    (week.period->>'start_utc')::timestamptz + interval '1 hour', c->>'zone',
    (week.period->>'start_utc')::timestamptz + interval '2 hours', 'face_to_face', 'resolved',
    'Synthetic week venue', venue_id, tree_id, 1, 2
  FROM (VALUES ('previous'::text,periods->'previous_period'), ('current',periods->'current_period')) AS week(period_key,period)
  CROSS JOIN generate_series(1,12) AS n;

  INSERT INTO app_data.contact_revisions (contact_id, revision_number, revision_kind, revised_by_app_user_id, snapshot)
  SELECT contact.contact_id, 1, 'submitted', contact.app_user_id, jsonb_build_object(
    'contactId', contact.contact_id, 'location', jsonb_build_object(
      'kind', 'resolved', 'placeName', 'Synthetic week venue',
      'smallestRegionId', venue_id, 'regionTreeVersion', tree_id
    )
  )
  FROM app_data.contacts AS contact WHERE contact.project_id=project_value;

  calculation_document := app_private.execute_management_original_region_contact_session_report_v1(
    project_value, c->>'zone', cutoff_value
  );
  SELECT count(*) INTO displayed_week_count
  FROM jsonb_array_elements(calculation_document->'cells') AS cell
  WHERE cell->>'value_count'='12' AND cell->>'privacy_status'='displayed';
  IF displayed_week_count <> 2
    OR calculation_document->>'report_version' IS DISTINCT FROM '1'
    OR calculation_document #>> '{periods,period_boundary_id}' IS DISTINCT FROM 'iso_week_monday_v1' THEN
    RAISE EXCEPTION '0171 baseline did not produce both ordinary v1 original-region weeks with displayed 12: %', calculation_document;
  END IF;

  receipt := app_private.release_management_original_region_report_snapshot_v1(
    request_value, actor_id, project_value,
    'contact_sessions_by_original_region_two_periods', 1
  );
  IF receipt->>'result_status' IS DISTINCT FROM 'approved_baseline'
    OR receipt->>'released_snapshot_id' IS NULL THEN
    RAISE EXCEPTION '0171 normal trusted v1 original-region release was not approved_baseline: %', receipt;
  END IF;
  released_snapshot_id_value := (receipt->>'released_snapshot_id')::uuid;
  SELECT protected_report INTO STRICT report
  FROM app_private.management_report_snapshots AS snapshot_row
  WHERE snapshot_row.snapshot_id=released_snapshot_id_value;
  IF report->>'report_version' IS DISTINCT FROM '1'
    OR report #>> '{periods,period_boundary_id}' IS DISTINCT FROM 'iso_week_monday_v1'
    OR NOT EXISTS (SELECT 1 FROM jsonb_array_elements(report->'cells') AS cell
      WHERE cell->>'value_count'='12' AND cell->>'privacy_status'='displayed') THEN
    RAISE EXCEPTION '0171 trusted v1 original-region snapshot did not retain its legacy publication: %', report;
  END IF;

  INSERT INTO public.fixture_0171_original_region_week_release_case
  VALUES(c, request_value, released_snapshot_id_value, receipt, report, cutoff_value, calculation_document);
  PERFORM pg_temp.fixture_0164_read_replay(c, jsonb_build_array(jsonb_build_object(
    'family','original_region','request',request_value,'snapshot',released_snapshot_id_value,
    'receipt',receipt,'report',report
  )));
END
$normal_v1_baseline$;

CREATE TABLE public.fixture_0171_original_region_week_release_catalog AS
SELECT oid, to_jsonb(procedure) AS catalog_row
FROM pg_proc procedure
WHERE pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace);
CREATE TABLE public.fixture_0171_original_region_week_release_snapshot AS
SELECT pg_temp.fixture_database_state() AS business_state,
  (SELECT count(*) FROM app_migrations.schema_migrations) AS migration_count;
COMMIT;

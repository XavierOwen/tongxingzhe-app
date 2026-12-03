\set ON_ERROR_STOP on
\set fixture_0164_definitions_only true
\ir ../0164_management_report_frozen_periods.sql
\unset fixture_0164_definitions_only

BEGIN;
SET LOCAL TIME ZONE 'UTC';
DO $baseline$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0167_management_interest_week_v2' THEN
    RAISE EXCEPTION 'region calendar upgrade requires the real 0167 baseline';
  END IF;
END
$baseline$;

CREATE TABLE public.fixture_0167_region_week_cases (
  context jsonb NOT NULL,
  reports jsonb NOT NULL,
  calculation_cutoff timestamptz NOT NULL,
  old_calculations jsonb NOT NULL
);

DO $normal_v1_baselines$
DECLARE
  context_document jsonb;
  periods jsonb;
  cutoff timestamptz;
  project_value uuid;
  workspace_value uuid;
  actor_id uuid;
  questionnaire_id uuid;
  contributor_ids uuid[];
  tree_id text;
  venue_id text;
  total integer;
  family record;
  request_id_value uuid;
  snapshot_id_value uuid;
  receipt jsonb;
  report jsonb;
  old_calculations jsonb := '{}'::jsonb;
  reports jsonb := '[]'::jsonb;
BEGIN
  context_document := pg_temp.fixture_0164_seed('0167-region-weeks-upgrade');
  project_value := (context_document->>'project')::uuid;
  workspace_value := (context_document->>'workspace')::uuid;
  actor_id := (context_document->>'actor')::uuid;
  contributor_ids := ARRAY[actor_id, gen_random_uuid(), gen_random_uuid()];
  INSERT INTO app_data.app_users(app_user_id) SELECT unnest(contributor_ids[2:3]);
  SELECT questionnaire_version_id INTO STRICT questionnaire_id
  FROM app_data.questionnaire_versions WHERE project_id = project_value AND is_current;
  SELECT version.tree_version, version.region_id INTO STRICT tree_id, venue_id
  FROM app_data.canonical_region_tree_releases AS tree
  JOIN app_data.canonical_region_versions AS version USING (tree_version)
  WHERE tree.is_current AND version.kind = 'venue';
  cutoff := clock_timestamp();
  periods := app_private.resolve_management_report_periods_v1(context_document->>'zone', cutoff);

  INSERT INTO app_data.contacts (
    contact_id, app_user_id, workspace_id, project_id, questionnaire_version_id,
    occurred_at_utc, occurred_time_zone, first_submitted_at_utc, channel, location_kind,
    place_name, smallest_region_id, region_tree_version, reach_count, interest_level
  )
  SELECT '0167-region-week-' || week.period_key || '-' || n::text,
    contributor_ids[1 + ((n - 1) / 4)], workspace_value, project_value, questionnaire_id,
    (week.period->>'start_utc')::timestamptz + interval '1 hour', context_document->>'zone',
    (week.period->>'start_utc')::timestamptz + interval '2 hours', 'face_to_face', 'resolved',
    'Synthetic week venue', venue_id, tree_id, 1, 2
  FROM (VALUES ('previous'::text, periods->'previous_period'), ('current', periods->'current_period')) AS week(period_key, period)
  CROSS JOIN generate_series(1,12) AS n;

  INSERT INTO app_data.contact_revisions (contact_id, revision_number, revision_kind, revised_by_app_user_id, snapshot)
  SELECT contact.contact_id, 1, 'submitted', contact.app_user_id, jsonb_build_object(
    'contactId', contact.contact_id, 'location', jsonb_build_object(
      'kind', 'resolved', 'placeName', 'Synthetic week venue',
      'smallestRegionId', venue_id, 'regionTreeVersion', tree_id
    )
  ) FROM app_data.contacts AS contact WHERE contact.project_id = project_value;

  FOR family IN SELECT * FROM pg_temp.fixture_0164_families()
    WHERE fixture_0164_families.family IN ('current_city','original_region') LOOP
    EXECUTE format('SELECT app_private.%I($1,$2,$3)', family.producer)
      INTO report USING project_value, context_document->>'zone', cutoff;
    SELECT count(*) INTO total FROM jsonb_array_elements(report->'cells') AS item(cell)
    WHERE cell->>'value_count' = '12' AND cell->>'privacy_status' = 'displayed';
    IF total <> 2 OR report #>> '{periods,period_boundary_id}' IS DISTINCT FROM 'iso_week_monday_v1' THEN
      RAISE EXCEPTION '0167 expected both old % computed weeks to display 12: %', family.family, report;
    END IF;
    old_calculations := old_calculations || jsonb_build_object(family.family, report);

    request_id_value := gen_random_uuid();
    EXECUTE format('SELECT app_private.%I($1,$2,$3,$4,1)', family.releaser)
      INTO receipt USING request_id_value, actor_id, project_value, family.report_id;
    IF receipt->>'result_status' IS DISTINCT FROM 'approved_baseline' OR receipt->>'released_snapshot_id' IS NULL THEN
      RAISE EXCEPTION '0167 normal % snapshot was not an approved baseline: %', family.family, receipt;
    END IF;
    snapshot_id_value := (receipt->>'released_snapshot_id')::uuid;
    SELECT protected_report INTO STRICT report FROM app_private.management_report_snapshots
    WHERE snapshot_id = snapshot_id_value;
    reports := reports || jsonb_build_array(jsonb_build_object(
      'family', family.family, 'request', request_id_value, 'snapshot', snapshot_id_value,
      'receipt', receipt, 'report', report
    ));
  END LOOP;
  PERFORM pg_temp.fixture_0164_read_replay(context_document, reports);
  INSERT INTO public.fixture_0167_region_week_cases VALUES (context_document, reports, cutoff, old_calculations);
END
$normal_v1_baselines$;

CREATE TABLE public.fixture_0167_region_week_catalog AS
SELECT oid, to_jsonb(procedure) AS catalog_row FROM pg_proc procedure
WHERE pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace);
CREATE TABLE public.fixture_0167_region_week_snapshot AS
SELECT pg_temp.fixture_database_state() AS business_state,
  (SELECT count(*) FROM app_migrations.schema_migrations) AS migration_count;
COMMIT;

CREATE FUNCTION public.fixture_0167_region_week_assert_upgrade() RETURNS void LANGUAGE plpgsql AS $function$
DECLARE
  saved public.fixture_0167_region_week_snapshot%ROWTYPE;
  item public.fixture_0167_region_week_cases%ROWTYPE;
  family record;
  report jsonb;
  version_two_report jsonb;
  version_fields text[] := ARRAY['report_version','query_fingerprint','reporting_time_zone_version_number'];
  actual_state jsonb := pg_temp.fixture_database_state();
  definition_key text := 'app_private.management_report_definitions';
  new_report_ids text[] := ARRAY[
    'contact_sessions_by_current_city_two_periods', 'contact_sessions_by_original_region_two_periods'];
BEGIN
  SELECT * INTO STRICT saved FROM public.fixture_0167_region_week_snapshot;
  IF (SELECT count(*) FROM app_migrations.schema_migrations) <> saved.migration_count + 1
    OR (SELECT count(*) FROM pg_proc WHERE pronamespace IN ('app_data'::regnamespace,'app_private'::regnamespace))
      <> (SELECT count(*) FROM public.fixture_0167_region_week_catalog) + 4
    OR EXISTS (
      SELECT 1 FROM public.fixture_0167_region_week_catalog old
      LEFT JOIN pg_proc live ON live.oid = old.oid
      WHERE CASE
        WHEN old.oid IN (
          'app_private.execute_management_current_city_contact_session_report_v1(uuid,text,timestamptz)'::regprocedure,
          'app_private.execute_management_original_region_contact_session_report_v1(uuid,text,timestamptz)'::regprocedure
        ) THEN old.catalog_row - 'prosrc' IS DISTINCT FROM to_jsonb(live) - 'prosrc'
          OR old.catalog_row->>'prosrc' IS NOT DISTINCT FROM live.prosrc
        WHEN old.oid = 'app_private.read_management_report_calendar_context_v2(uuid,timestamptz)'::regprocedure
          THEN old.catalog_row - 'proacl' IS DISTINCT FROM to_jsonb(live) - 'proacl'
        ELSE old.catalog_row IS DISTINCT FROM to_jsonb(live)
      END
    )
  THEN
    RAISE EXCEPTION '0168 changed old function metadata or unrelated bodies';
  END IF;
  IF actual_state - definition_key IS DISTINCT FROM saved.business_state - definition_key
    OR jsonb_array_length(actual_state->definition_key) <> jsonb_array_length(saved.business_state->definition_key) + 2
    OR (SELECT jsonb_agg(value ORDER BY value::text) FROM jsonb_array_elements(actual_state->definition_key)
      WHERE NOT (value->>'report_id' = ANY(new_report_ids) AND value->>'report_version' = '2'))
      IS DISTINCT FROM saved.business_state->definition_key
  THEN
    RAISE EXCEPTION '0168 changed old business facts beyond the two versioned definitions';
  END IF;

  SELECT * INTO STRICT item FROM public.fixture_0167_region_week_cases;
  FOR family IN SELECT * FROM pg_temp.fixture_0164_families()
    WHERE fixture_0164_families.family IN ('current_city','original_region') LOOP
    EXECUTE format('SELECT app_private.%I($1,$2,$3)', family.producer) INTO report
    USING (item.context->>'project')::uuid, item.context->>'zone', item.calculation_cutoff;
    IF report IS DISTINCT FROM item.old_calculations->family.family THEN
      RAISE EXCEPTION '0168 changed the exact v1 % calculation', family.family;
    END IF;
    EXECUTE format('SELECT app_private.%I($1,$2)', replace(family.producer, '_v1', '_v2'))
      INTO version_two_report USING (item.context->>'project')::uuid, item.calculation_cutoff;
    IF version_two_report->>'report_version' IS DISTINCT FROM '2'
      OR version_two_report->>'reporting_time_zone_version_number' IS DISTINCT FROM '1'
      OR version_two_report->>'query_fingerprint' IS DISTINCT FROM 'management-report:' || family.report_id || ':v2'
      OR version_two_report #>> '{periods,period_boundary_id}' IS DISTINCT FROM 'iso_week_monday_v2'
      OR ((version_two_report - version_fields) #- '{periods,period_boundary_id}')
        IS DISTINCT FROM ((report - version_fields) #- '{periods,period_boundary_id}')
    THEN
      RAISE EXCEPTION '0168 v2 % changed the normal source, grid or dates beyond version metadata', family.family;
    END IF;
  END LOOP;
  PERFORM pg_temp.fixture_0164_read_replay(item.context, item.reports);
END
$function$;

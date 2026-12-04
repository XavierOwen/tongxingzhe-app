\set ON_ERROR_STOP on
\ir database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

DO $baseline$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0179_questionnaire_publication_note_required' THEN
    RAISE EXCEPTION 'reporting time zone precision upgrade requires the real 0179 baseline';
  END IF;
END
$baseline$;

CREATE TABLE public.fixture_0179_reporting_zone_read_precision_case (
  context jsonb NOT NULL,
  project_id uuid NOT NULL,
  change_request_id uuid NOT NULL,
  requested_at_utc timestamptz NOT NULL,
  old_receipt jsonb NOT NULL,
  old_replay jsonb NOT NULL,
  stored_version jsonb NOT NULL,
  old_state_before jsonb NOT NULL,
  old_state_at jsonb NOT NULL
);

DO $legacy_configuration$
DECLARE
  identity_row record;
  organization_row record;
  project_value uuid := gen_random_uuid();
  request_value uuid := gen_random_uuid();
  requested_at constant timestamptz := '2026-02-04 12:00:00.123456Z';
  old_receipt jsonb;
  old_replay jsonb;
  stored_version jsonb;
  old_state_before jsonb;
  old_state_at jsonb;
BEGIN
  SELECT * INTO STRICT identity_row FROM app_data.bootstrap_personal_context(
    'https://synthetic-0179-report-zone-precision.example.test', 'actor'
  );
  SELECT * INTO STRICT organization_row FROM app_data.create_organization_for_identity_v1(
    'https://synthetic-0179-report-zone-precision.example.test', 'actor',
    gen_random_uuid(), 'Synthetic reporting time zone precision'
  );
  INSERT INTO app_data.projects(project_id, workspace_id, display_name)
  VALUES (project_value, organization_row.organization_workspace_id,
    'Synthetic reporting time zone precision');

  old_receipt := app_private.configure_project_reporting_time_zone_v1(
    request_value, identity_row.app_user_id, project_value, 0,
    'UTC', requested_at
  );
  old_replay := app_private.configure_project_reporting_time_zone_v1(
    request_value, identity_row.app_user_id, project_value, 0,
    'UTC', requested_at
  );
  SELECT to_jsonb(version_row) INTO STRICT stored_version
  FROM app_private.project_reporting_time_zone_versions AS version_row
  WHERE version_row.project_id = project_value AND version_row.version_number = 1;
  old_state_before := app_private.read_project_reporting_time_zone_v1(
    project_value, requested_at - interval '1 microsecond'
  );
  old_state_at := app_private.read_project_reporting_time_zone_v1(
    project_value, requested_at
  );

  IF old_receipt->>'effective_from_utc' IS DISTINCT FROM '2026-02-04T12:00:00.123Z'
    OR old_receipt->>'requested_at_utc' IS DISTINCT FROM '2026-02-04T12:00:00.123Z'
    OR old_replay IS DISTINCT FROM old_receipt
    OR (stored_version->>'effective_from_utc')::timestamptz IS DISTINCT FROM requested_at
    OR (stored_version->>'requested_at_utc')::timestamptz IS DISTINCT FROM requested_at
    OR old_state_before->>'reference_at_utc' IS DISTINCT FROM '2026-02-04T12:00:00.123Z'
    OR old_state_before->'current' IS DISTINCT FROM 'null'::jsonb
    OR old_state_before#>>'{pending,effective_from_utc}' IS DISTINCT FROM '2026-02-04T12:00:00.123Z'
    OR old_state_at->>'reference_at_utc' IS DISTINCT FROM '2026-02-04T12:00:00.123Z'
    OR old_state_at#>>'{current,effective_from_utc}' IS DISTINCT FROM '2026-02-04T12:00:00.123Z'
    OR old_state_at->'pending' IS DISTINCT FROM 'null'::jsonb THEN
    RAISE EXCEPTION '0179 baseline did not reproduce rounded reporting-zone read metadata: %, %, %, %',
      old_receipt, stored_version, old_state_before, old_state_at;
  END IF;

  INSERT INTO public.fixture_0179_reporting_zone_read_precision_case VALUES (
    to_jsonb(identity_row) || jsonb_build_object(
      'organization_workspace_id', organization_row.organization_workspace_id
    ), project_value, request_value, requested_at, old_receipt, old_replay,
    stored_version, old_state_before, old_state_at
  );
END
$legacy_configuration$;

CREATE TABLE public.fixture_0179_reporting_zone_read_precision_catalog AS
SELECT oid, to_jsonb(procedure) AS catalog_row
FROM pg_catalog.pg_proc AS procedure
WHERE procedure.pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace);

CREATE TABLE public.fixture_0179_reporting_zone_read_precision_snapshot AS
SELECT pg_temp.fixture_database_state() AS business_state,
  (SELECT count(*) FROM app_migrations.schema_migrations) AS migration_count;

COMMIT;

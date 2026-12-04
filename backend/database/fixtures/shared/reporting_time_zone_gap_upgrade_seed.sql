\set ON_ERROR_STOP on
\ir database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

DO $baseline$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0175_personal_action_plan_midnight_gap' THEN
    RAISE EXCEPTION 'reporting time zone gap upgrade requires the real 0175 baseline';
  END IF;
END
$baseline$;

CREATE TABLE public.fixture_0175_reporting_zone_gap_upgrade_case (
  context jsonb NOT NULL,
  old_project_id uuid NOT NULL,
  old_change_request_id uuid NOT NULL,
  old_receipt jsonb NOT NULL,
  old_replay jsonb NOT NULL,
  old_state_at_gap jsonb NOT NULL,
  old_state_at_approved_boundary jsonb NOT NULL
);

DO $legacy_configuration$
DECLARE
  identity_row record;
  organization_row record;
  project_value uuid := gen_random_uuid();
  change_request_value uuid := gen_random_uuid();
  old_receipt jsonb;
  old_replay jsonb;
  gap_state jsonb;
  approved_boundary_state jsonb;
BEGIN
  SELECT * INTO STRICT identity_row FROM app_data.bootstrap_personal_context(
    'https://synthetic-0175-report-zone-gap.example.test', 'actor'
  );
  SELECT * INTO STRICT organization_row FROM app_data.create_organization_for_identity_v1(
    'https://synthetic-0175-report-zone-gap.example.test', 'actor', gen_random_uuid(),
    'Synthetic reporting time zone gap upgrade'
  );
  INSERT INTO app_data.projects(project_id, workspace_id, display_name)
  VALUES (project_value, organization_row.organization_workspace_id, 'Old gap scheduling project');

  PERFORM app_private.configure_project_reporting_time_zone_v1(
    gen_random_uuid(), identity_row.app_user_id, project_value, 0,
    'America/Toronto', '1919-03-01 12:00:00Z'
  );
  old_receipt := app_private.configure_project_reporting_time_zone_v1(
    change_request_value, identity_row.app_user_id, project_value, 1,
    'UTC', '1919-03-31 04:45:00Z'
  );
  old_replay := app_private.configure_project_reporting_time_zone_v1(
    change_request_value, identity_row.app_user_id, project_value, 1,
    'UTC', '1919-03-31 04:45:00Z'
  );
  gap_state := app_private.read_project_reporting_time_zone_v1(
    project_value, '1919-03-31 05:00:00Z'
  );
  approved_boundary_state := app_private.read_project_reporting_time_zone_v1(
    project_value, '1919-04-07 04:00:00Z'
  );

  IF old_receipt->>'effective_from_utc' IS DISTINCT FROM '1919-04-07T04:00:00.000Z'
    OR old_replay IS DISTINCT FROM old_receipt
    OR gap_state#>>'{current,reporting_time_zone}' IS DISTINCT FROM 'America/Toronto'
    OR gap_state#>>'{pending,reporting_time_zone}' IS DISTINCT FROM 'UTC'
    OR gap_state#>>'{pending,effective_from_utc}' IS DISTINCT FROM old_receipt->>'effective_from_utc'
    OR approved_boundary_state#>>'{current,reporting_time_zone}' IS DISTINCT FROM 'UTC'
    OR approved_boundary_state->'pending' IS DISTINCT FROM 'null'::jsonb THEN
    RAISE EXCEPTION '0175 old Toronto gap behavior or exact replay differs: %, %, %, %',
      old_receipt, old_replay, gap_state, approved_boundary_state;
  END IF;

  INSERT INTO public.fixture_0175_reporting_zone_gap_upgrade_case
  VALUES (to_jsonb(identity_row) || jsonb_build_object(
      'organization_workspace_id', organization_row.organization_workspace_id
    ), project_value, change_request_value,
    old_receipt, old_replay, gap_state, approved_boundary_state);
END
$legacy_configuration$;

CREATE TABLE public.fixture_0175_reporting_zone_gap_upgrade_catalog AS
SELECT oid, to_jsonb(procedure) AS catalog_row
FROM pg_proc procedure
WHERE pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace);
CREATE TABLE public.fixture_0175_reporting_zone_gap_upgrade_snapshot AS
SELECT pg_temp.fixture_database_state() AS business_state,
  (SELECT count(*) FROM app_migrations.schema_migrations) AS migration_count;
COMMIT;

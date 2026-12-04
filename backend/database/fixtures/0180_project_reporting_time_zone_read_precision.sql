\set ON_ERROR_STOP on

BEGIN;
SET LOCAL TIME ZONE 'UTC';

DO $precision$
DECLARE
  identity_row record;
  organization_row record;
  project_id uuid := gen_random_uuid();
  first_request_id uuid := gen_random_uuid();
  second_request_id uuid := gen_random_uuid();
  first_at constant timestamptz := '2026-02-04 12:00:00.123456Z';
  second_at constant timestamptz := '2026-02-04 13:00:00.654321Z';
  first_receipt jsonb;
  first_replay jsonb;
  second_receipt jsonb;
  second_replay jsonb;
  millisecond_state jsonb;
  before_state jsonb;
  boundary_state jsonb;
BEGIN
  SELECT * INTO STRICT identity_row
  FROM app_data.bootstrap_personal_context(
    'https://synthetic-0180.example.test', 'actor'
  );
  SELECT * INTO STRICT organization_row
  FROM app_data.create_organization_for_identity_v1(
    'https://synthetic-0180.example.test', 'actor', gen_random_uuid(),
    'Synthetic reporting precision'
  );
  INSERT INTO app_data.projects (project_id, workspace_id, display_name)
  VALUES (project_id, organization_row.organization_workspace_id,
    'Synthetic reporting precision');

  first_receipt := app_private.configure_project_reporting_time_zone_v1(
    first_request_id, identity_row.app_user_id, project_id, 0, 'UTC', first_at
  );
  first_replay := app_private.configure_project_reporting_time_zone_v1(
    first_request_id, identity_row.app_user_id, project_id, 0, 'UTC', first_at
  );
  IF first_receipt IS DISTINCT FROM first_replay
    OR first_receipt->>'requested_at_utc' IS DISTINCT FROM '2026-02-04T12:00:00.123Z'
    OR first_receipt->>'effective_from_utc' IS DISTINCT FROM '2026-02-04T12:00:00.123Z'
  THEN
    RAISE EXCEPTION '0180 changed the first writer receipt or exact replay';
  END IF;

  second_receipt := app_private.configure_project_reporting_time_zone_v1(
    second_request_id, identity_row.app_user_id, project_id, 1,
    'America/Chicago', second_at
  );
  second_replay := app_private.configure_project_reporting_time_zone_v1(
    second_request_id, identity_row.app_user_id, project_id, 1,
    'America/Chicago', second_at
  );
  IF second_receipt IS DISTINCT FROM second_replay
    OR second_receipt->>'requested_at_utc' IS DISTINCT FROM '2026-02-04T13:00:00.654Z'
  THEN
    RAISE EXCEPTION '0180 changed the second writer receipt or exact replay';
  END IF;

  millisecond_state := app_private.read_project_reporting_time_zone_v1(
    project_id, '2026-02-04 12:00:00.123000Z'
  );
  before_state := app_private.read_project_reporting_time_zone_v1(
    project_id, first_at - interval '1 microsecond'
  );
  boundary_state := app_private.read_project_reporting_time_zone_v1(
    project_id, first_at
  );
  IF millisecond_state->>'reference_at_utc'
      IS DISTINCT FROM '2026-02-04T12:00:00.123Z'
    OR millisecond_state#>>'{pending,effective_from_utc}'
      IS DISTINCT FROM '2026-02-04T12:00:00.123456Z'
    OR before_state->>'reference_at_utc'
      IS DISTINCT FROM '2026-02-04T12:00:00.123455Z'
    OR before_state->'current' IS DISTINCT FROM 'null'::jsonb
    OR before_state#>>'{pending,effective_from_utc}'
      IS DISTINCT FROM '2026-02-04T12:00:00.123456Z'
    OR boundary_state->>'reference_at_utc'
      IS DISTINCT FROM '2026-02-04T12:00:00.123456Z'
    OR boundary_state#>>'{current,effective_from_utc}'
      IS DISTINCT FROM '2026-02-04T12:00:00.123456Z'
    OR boundary_state#>>'{current,requested_at_utc}'
      IS DISTINCT FROM '2026-02-04T12:00:00.123456Z'
    OR boundary_state#>>'{pending,requested_at_utc}'
      IS DISTINCT FROM '2026-02-04T13:00:00.654321Z'
    OR boundary_state#>>'{pending,effective_from_utc}'
      IS DISTINCT FROM '2026-02-09T00:00:00.000Z'
  THEN
    RAISE EXCEPTION '0180 read state lost microsecond precision or selected the wrong version: %, %, %',
      millisecond_state, before_state, boundary_state;
  END IF;
END
$precision$;

ROLLBACK;

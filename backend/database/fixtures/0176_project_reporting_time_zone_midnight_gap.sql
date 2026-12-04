\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';

DO $midnight_gap$
DECLARE
  identity record;
  organization record;
  sample record;
  project_value uuid;
  initial jsonb;
  scheduled jsonb;
  before_boundary jsonb;
  at_boundary jsonb;
  initial_at constant timestamptz := '1900-01-01 00:00Z';
BEGIN
  SELECT * INTO STRICT identity FROM app_data.bootstrap_personal_context(
    'https://synthetic-0176.example.test','report-zone-midnight-gap');
  SELECT * INTO STRICT organization FROM app_data.create_organization_for_identity_v1(
    'https://synthetic-0176.example.test','report-zone-midnight-gap',gen_random_uuid(),'Synthetic report-zone gap organization');

  FOR sample IN SELECT * FROM (VALUES
    ('toronto-before-jump','America/Toronto',timestamptz '1919-03-31 04:29:59Z',timestamptz '1919-03-31 05:00Z'),
    ('toronto-after-jump','America/Toronto',timestamptz '1919-03-31 04:45Z',timestamptz '1919-03-31 05:00Z'),
    ('toronto-at-adjusted-midnight','America/Toronto',timestamptz '1919-03-31 05:00Z',timestamptz '1919-04-07 04:00Z'),
    ('vostok-before-fold','Antarctica/Vostok',timestamptz '2023-12-10 19:30Z',timestamptz '2023-12-17 19:00Z'),
    ('vostok-first-midnight','Antarctica/Vostok',timestamptz '2023-12-17 17:30Z',timestamptz '2023-12-24 19:00Z')
  ) AS cases(label,old_zone,requested_at,expected_boundary) LOOP
    project_value := gen_random_uuid();
    INSERT INTO app_data.projects(project_id,workspace_id,display_name)
      VALUES(project_value,organization.organization_workspace_id,'Synthetic ' || sample.label);
    initial := app_private.configure_project_reporting_time_zone_v1(
      gen_random_uuid(),identity.app_user_id,project_value,0,sample.old_zone,initial_at);
    scheduled := app_private.configure_project_reporting_time_zone_v1(
      gen_random_uuid(),identity.app_user_id,project_value,1,'UTC',sample.requested_at);
    IF (initial->>'effective_from_utc')::timestamptz IS DISTINCT FROM initial_at
      OR (scheduled->>'effective_from_utc')::timestamptz IS DISTINCT FROM sample.expected_boundary THEN
      RAISE EXCEPTION '0176 % scheduled the wrong boundary: expected %, got %',
        sample.label,sample.expected_boundary,scheduled->>'effective_from_utc';
    END IF;

    before_boundary := app_private.read_project_reporting_time_zone_v1(
      project_value,sample.expected_boundary - interval '1 microsecond');
    at_boundary := app_private.read_project_reporting_time_zone_v1(project_value,sample.expected_boundary);
    IF before_boundary#>>'{current,reporting_time_zone}' IS DISTINCT FROM sample.old_zone
      OR (before_boundary#>>'{current,effective_from_utc}')::timestamptz IS DISTINCT FROM initial_at
      OR before_boundary#>>'{pending,reporting_time_zone}' IS DISTINCT FROM 'UTC'
      OR (before_boundary#>>'{pending,effective_from_utc}')::timestamptz IS DISTINCT FROM sample.expected_boundary
      OR at_boundary#>>'{current,reporting_time_zone}' IS DISTINCT FROM 'UTC'
      OR (at_boundary#>>'{current,effective_from_utc}')::timestamptz IS DISTINCT FROM sample.expected_boundary
      OR at_boundary->'pending' IS DISTINCT FROM 'null'::jsonb THEN
      RAISE EXCEPTION '0176 % did not switch its reporting time zone exactly at %: before=%, at=%',
        sample.label,sample.expected_boundary,before_boundary,at_boundary;
    END IF;
  END LOOP;
END
$midnight_gap$;

ROLLBACK;
SELECT 'project reporting time-zone midnight-gap boundary and Vostok fold controls: passed' AS result;

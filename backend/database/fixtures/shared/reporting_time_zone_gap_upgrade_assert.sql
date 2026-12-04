\set ON_ERROR_STOP on
\ir database_state.sql

CREATE FUNCTION pg_temp.fixture_0175_reporting_zone_gap_assert_catalog() RETURNS void
LANGUAGE plpgsql AS $function$
DECLARE original jsonb; live jsonb;
BEGIN
  IF (SELECT count(*) FROM pg_proc WHERE pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace))
      <> (SELECT count(*) FROM public.fixture_0175_reporting_zone_gap_upgrade_catalog)
    OR EXISTS (
      SELECT 1 FROM public.fixture_0175_reporting_zone_gap_upgrade_catalog old
      LEFT JOIN pg_proc current ON current.oid = old.oid
      WHERE CASE WHEN old.oid = 'app_private.project_reporting_time_zone_change_boundary_v1(timestamptz,text)'::regprocedure
        THEN old.catalog_row - 'prosrc' IS DISTINCT FROM to_jsonb(current) - 'prosrc'
        ELSE old.catalog_row IS DISTINCT FROM to_jsonb(current) END
    ) THEN
    RAISE EXCEPTION '0176 changed the schema catalog beyond the existing reporting-zone boundary body';
  END IF;
  SELECT catalog_row INTO STRICT original FROM public.fixture_0175_reporting_zone_gap_upgrade_catalog
  WHERE oid = 'app_private.project_reporting_time_zone_change_boundary_v1(timestamptz,text)'::regprocedure;
  SELECT to_jsonb(procedure) INTO STRICT live FROM pg_proc procedure
  WHERE oid = 'app_private.project_reporting_time_zone_change_boundary_v1(timestamptz,text)'::regprocedure;
  IF original->>'prosrc' = live->>'prosrc' THEN
    RAISE EXCEPTION '0176 did not update the existing reporting-zone boundary implementation';
  END IF;
END
$function$;

CREATE FUNCTION pg_temp.fixture_0175_reporting_zone_gap_assert_ordinary_state() RETURNS void
LANGUAGE plpgsql AS $function$
DECLARE saved record;
BEGIN
  SELECT * INTO STRICT saved FROM public.fixture_0175_reporting_zone_gap_upgrade_snapshot;
  IF (SELECT count(*) FROM app_migrations.schema_migrations) <> saved.migration_count + 1
    OR pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0176 changed existing app_data/app_private rows unexpectedly';
  END IF;
  PERFORM pg_temp.fixture_0175_reporting_zone_gap_assert_catalog();
END
$function$;

CREATE OR REPLACE FUNCTION public.fixture_0175_reporting_zone_gap_assert_upgrade() RETURNS void
LANGUAGE plpgsql SET timezone = 'UTC' AS $function$
DECLARE item record; receipt jsonb; replay jsonb; state_at_gap jsonb; state_at_boundary jsonb;
  new_project uuid; changed jsonb;
BEGIN
  PERFORM pg_temp.fixture_0175_reporting_zone_gap_assert_ordinary_state();
  SELECT * INTO STRICT item FROM public.fixture_0175_reporting_zone_gap_upgrade_case;

  receipt := app_private.configure_project_reporting_time_zone_v1(
    item.old_change_request_id, (item.context->>'app_user_id')::uuid,
    item.old_project_id, 1, 'UTC', '1919-03-31 04:45:00Z'
  );
  replay := app_private.configure_project_reporting_time_zone_v1(
    item.old_change_request_id, (item.context->>'app_user_id')::uuid,
    item.old_project_id, 1, 'UTC', '1919-03-31 04:45:00Z'
  );
  state_at_gap := app_private.read_project_reporting_time_zone_v1(
    item.old_project_id, '1919-03-31 05:00:00Z'
  );
  state_at_boundary := app_private.read_project_reporting_time_zone_v1(
    item.old_project_id, '1919-04-07 04:00:00Z'
  );
  IF receipt IS DISTINCT FROM item.old_receipt
    OR replay IS DISTINCT FROM item.old_replay
    OR receipt->>'effective_from_utc' IS DISTINCT FROM '1919-04-07T04:00:00.000Z'
    OR state_at_gap IS DISTINCT FROM item.old_state_at_gap
    OR state_at_boundary IS DISTINCT FROM item.old_state_at_approved_boundary
    OR state_at_gap#>>'{current,reporting_time_zone}' IS DISTINCT FROM 'America/Toronto'
    OR state_at_gap#>>'{pending,reporting_time_zone}' IS DISTINCT FROM 'UTC'
    OR state_at_gap#>>'{pending,effective_from_utc}' IS DISTINCT FROM item.old_receipt->>'effective_from_utc'
    OR state_at_boundary#>>'{current,reporting_time_zone}' IS DISTINCT FROM 'UTC'
    OR state_at_boundary->'pending' IS DISTINCT FROM 'null'::jsonb THEN
    RAISE EXCEPTION '0176 rewrote an already-approved zone schedule or its read/replay: %, %, %, %',
      receipt, replay, state_at_gap, state_at_boundary;
  END IF;

  new_project := gen_random_uuid();
  INSERT INTO app_data.projects(project_id, workspace_id, display_name)
  VALUES (new_project, (item.context->>'organization_workspace_id')::uuid, 'New adjusted-gap project');
  PERFORM app_private.configure_project_reporting_time_zone_v1(
    gen_random_uuid(), (item.context->>'app_user_id')::uuid, new_project, 0,
    'America/Toronto', '1919-03-01 12:00:00Z'
  );
  changed := app_private.configure_project_reporting_time_zone_v1(
    gen_random_uuid(), (item.context->>'app_user_id')::uuid, new_project, 1,
    'UTC', '1919-03-31 04:45:00Z'
  );
  state_at_gap := app_private.read_project_reporting_time_zone_v1(
    new_project, '1919-03-31 04:59:59Z'
  );
  state_at_boundary := app_private.read_project_reporting_time_zone_v1(
    new_project, '1919-03-31 05:00:00Z'
  );
  IF changed->>'effective_from_utc' IS DISTINCT FROM '1919-03-31T05:00:00.000Z'
    OR state_at_gap#>>'{current,reporting_time_zone}' IS DISTINCT FROM 'America/Toronto'
    OR state_at_gap#>>'{pending,effective_from_utc}' IS DISTINCT FROM changed->>'effective_from_utc'
    OR state_at_boundary#>>'{current,reporting_time_zone}' IS DISTINCT FROM 'UTC'
    OR state_at_boundary->'pending' IS DISTINCT FROM 'null'::jsonb THEN
    RAISE EXCEPTION '0176 new zone change did not wait for the adjusted Toronto boundary: %, %, %',
      changed, state_at_gap, state_at_boundary;
  END IF;
END
$function$;

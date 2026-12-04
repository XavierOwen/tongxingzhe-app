\set ON_ERROR_STOP on
\ir database_state.sql

CREATE FUNCTION pg_temp.fixture_0179_reporting_zone_read_precision_assert_catalog() RETURNS void
LANGUAGE plpgsql AS $function$
DECLARE target_oid oid := 'app_private.read_project_reporting_time_zone_v1(uuid,timestamptz)'::regprocedure;
BEGIN
  IF (SELECT count(*) FROM pg_proc
      WHERE pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace))
      <> (SELECT count(*) FROM public.fixture_0179_reporting_zone_read_precision_catalog)
    OR EXISTS (
      SELECT 1
      FROM public.fixture_0179_reporting_zone_read_precision_catalog AS old
      LEFT JOIN pg_proc AS current ON current.oid = old.oid
      WHERE CASE WHEN old.oid = target_oid
        THEN old.catalog_row - 'prosrc' IS DISTINCT FROM to_jsonb(current) - 'prosrc'
        ELSE old.catalog_row IS DISTINCT FROM to_jsonb(current)
      END
    ) THEN
    RAISE EXCEPTION '0180 changed the function catalog beyond the reporting time zone reader';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_proc AS procedure
    WHERE procedure.oid = target_oid
      AND procedure.prosrc LIKE '%HH24:MI:SS.US%'
  ) THEN
    RAISE EXCEPTION '0180 did not retain microsecond precision in the reporting time zone reader';
  END IF;
END
$function$;

CREATE OR REPLACE FUNCTION public.fixture_0179_reporting_zone_read_precision_assert_upgrade() RETURNS void
LANGUAGE plpgsql SET timezone = 'UTC' AS $function$
DECLARE
  saved public.fixture_0179_reporting_zone_read_precision_snapshot%ROWTYPE;
  item public.fixture_0179_reporting_zone_read_precision_case%ROWTYPE;
  before_state jsonb;
  at_state jsonb;
  expected_before jsonb;
  expected_at jsonb;
  receipt jsonb;
  replay jsonb;
  stored_version jsonb;
  precise_timestamp text := '2026-02-04T12:00:00.123456Z';
BEGIN
  SELECT * INTO STRICT saved FROM public.fixture_0179_reporting_zone_read_precision_snapshot;
  SELECT * INTO STRICT item FROM public.fixture_0179_reporting_zone_read_precision_case;

  IF (SELECT count(*) FROM app_migrations.schema_migrations) <> saved.migration_count + 1
    OR pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0180 changed existing app_data/app_private rows';
  END IF;
  PERFORM pg_temp.fixture_0179_reporting_zone_read_precision_assert_catalog();

  SELECT to_jsonb(version_row) INTO STRICT stored_version
  FROM app_private.project_reporting_time_zone_versions AS version_row
  WHERE version_row.project_id = item.project_id AND version_row.version_number = 1;
  IF stored_version IS DISTINCT FROM item.stored_version
    OR (stored_version->>'effective_from_utc')::timestamptz IS DISTINCT FROM item.requested_at_utc
    OR (stored_version->>'requested_at_utc')::timestamptz IS DISTINCT FROM item.requested_at_utc THEN
    RAISE EXCEPTION '0180 changed the stored microsecond reporting-zone version';
  END IF;

  receipt := app_private.configure_project_reporting_time_zone_v1(
    item.change_request_id, (item.context->>'app_user_id')::uuid,
    item.project_id, 0, 'UTC', item.requested_at_utc
  );
  replay := app_private.configure_project_reporting_time_zone_v1(
    item.change_request_id, (item.context->>'app_user_id')::uuid,
    item.project_id, 0, 'UTC', item.requested_at_utc
  );
  IF receipt IS DISTINCT FROM item.old_receipt
    OR replay IS DISTINCT FROM item.old_replay
    OR receipt->>'effective_from_utc' IS DISTINCT FROM '2026-02-04T12:00:00.123Z'
    OR receipt->>'requested_at_utc' IS DISTINCT FROM '2026-02-04T12:00:00.123Z' THEN
    RAISE EXCEPTION '0180 changed the legacy reporting-zone receipt or exact replay: %, %',
      receipt, replay;
  END IF;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0180 changed reporting-zone rows during the legacy exact replay';
  END IF;

  before_state := app_private.read_project_reporting_time_zone_v1(
    item.project_id, item.requested_at_utc - interval '1 microsecond'
  );
  at_state := app_private.read_project_reporting_time_zone_v1(
    item.project_id, item.requested_at_utc
  );

  expected_before := jsonb_set(item.old_state_before, '{reference_at_utc}',
    to_jsonb('2026-02-04T12:00:00.123455Z'::text));
  expected_before := jsonb_set(expected_before, '{pending,effective_from_utc}',
    to_jsonb(precise_timestamp));
  expected_before := jsonb_set(expected_before, '{pending,requested_at_utc}',
    to_jsonb(precise_timestamp));
  expected_at := jsonb_set(item.old_state_at, '{reference_at_utc}',
    to_jsonb(precise_timestamp));
  expected_at := jsonb_set(expected_at, '{current,effective_from_utc}',
    to_jsonb(precise_timestamp));
  expected_at := jsonb_set(expected_at, '{current,requested_at_utc}',
    to_jsonb(precise_timestamp));

  IF before_state IS DISTINCT FROM expected_before
    OR at_state IS DISTINCT FROM expected_at
    OR before_state->'current' IS DISTINCT FROM 'null'::jsonb
    OR before_state#>>'{pending,reporting_time_zone}' IS DISTINCT FROM 'UTC'
    OR before_state#>>'{pending,effective_from_utc}' IS DISTINCT FROM precise_timestamp
    OR before_state#>>'{pending,requested_at_utc}' IS DISTINCT FROM precise_timestamp
    OR at_state#>>'{current,reporting_time_zone}' IS DISTINCT FROM 'UTC'
    OR at_state#>>'{current,effective_from_utc}' IS DISTINCT FROM precise_timestamp
    OR at_state#>>'{current,requested_at_utc}' IS DISTINCT FROM precise_timestamp
    OR at_state->'pending' IS DISTINCT FROM 'null'::jsonb THEN
    RAISE EXCEPTION '0180 reporting-zone reads did not preserve the exact microsecond boundary: %, %',
      before_state, at_state;
  END IF;
END
$function$;

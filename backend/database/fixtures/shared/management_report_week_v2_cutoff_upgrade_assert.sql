\set ON_ERROR_STOP on
\ir database_state.sql

CREATE OR REPLACE FUNCTION public.fixture_0181_management_report_week_v2_cutoff_assert_upgrade()
RETURNS void LANGUAGE plpgsql SET timezone = 'UTC' AS $function$
DECLARE
  saved public.fixture_0181_management_report_week_v2_cutoff_snapshot%ROWTYPE;
  item public.fixture_0181_management_report_week_v2_cutoff_case%ROWTYPE;
  before_state jsonb;
  after_state jsonb;
  replayed jsonb;
  report_455 jsonb;
  report_456 jsonb;
  expected_455 text;
  expected_456 text;
  periods_455 jsonb;
  periods_456 jsonb;
  target_oid oid := 'app_private.resolve_management_report_periods_v2(text,timestamptz)'::regprocedure;
BEGIN
  SELECT * INTO STRICT saved FROM public.fixture_0181_management_report_week_v2_cutoff_snapshot;
  SELECT * INTO STRICT item FROM public.fixture_0181_management_report_week_v2_cutoff_case;

  IF (SELECT count(*) FROM app_migrations.schema_migrations) <> saved.migration_count + 1
    OR pg_temp.fixture_database_state() IS DISTINCT FROM saved.business_state THEN
    RAISE EXCEPTION '0182 changed existing app_data/app_private rows or did not add exactly one migration';
  END IF;

  IF (SELECT count(*) FROM pg_proc
      WHERE pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace))
      <> (SELECT count(*) FROM public.fixture_0181_management_report_week_v2_cutoff_catalog)
    OR EXISTS (
      SELECT 1
      FROM public.fixture_0181_management_report_week_v2_cutoff_catalog AS old
      LEFT JOIN pg_proc AS current ON current.oid = old.oid
      WHERE CASE WHEN old.oid = target_oid
        THEN old.catalog_row - 'prosrc' IS DISTINCT FROM to_jsonb(current) - 'prosrc'
          OR old.catalog_row->>'prosrc' IS NOT DISTINCT FROM current.prosrc
        ELSE old.catalog_row IS DISTINCT FROM to_jsonb(current)
      END
    )
    OR has_function_privilege('public', target_oid, 'EXECUTE')
    OR has_function_privilege('tongxingzhe_runtime', target_oid, 'EXECUTE')
    OR EXISTS (
      SELECT 1 FROM pg_proc procedure
      CROSS JOIN LATERAL aclexplode(coalesce(procedure.proacl,acldefault('f',procedure.proowner))) privilege
      WHERE procedure.oid = target_oid AND privilege.grantee <> procedure.proowner
    ) THEN
    RAISE EXCEPTION '0182 changed function identity/metadata, added helpers, or broadened resolver access';
  END IF;

  SELECT app_private.execute_management_contact_session_report_v2(
    (item.context->>'project')::uuid, item.cutoff_455
  ), app_private.execute_management_contact_session_report_v2(
    (item.context->>'project')::uuid, item.cutoff_456
  ) INTO report_455, report_456;
  expected_455 := regexp_replace(to_char(item.cutoff_455 AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'), '000Z$', 'Z');
  expected_456 := regexp_replace(to_char(item.cutoff_456 AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'), '000Z$', 'Z');
  periods_455 := report_455->'periods';
  periods_456 := report_456->'periods';
  IF report_455->>'report_id' IS DISTINCT FROM 'contact_sessions_by_channel_two_periods'
    OR report_455->>'report_version' IS DISTINCT FROM '2'
    OR periods_455->>'data_cutoff_utc' IS DISTINCT FROM expected_455
    OR periods_456->>'data_cutoff_utc' IS DISTINCT FROM expected_456
    OR expected_455 IS NOT DISTINCT FROM expected_456
    OR report_455 IS DISTINCT FROM jsonb_set(item.before_455, '{periods,data_cutoff_utc}', to_jsonb(expected_455))
    OR report_456 IS DISTINCT FROM jsonb_set(item.before_456, '{periods,data_cutoff_utc}', to_jsonb(expected_456)) THEN
    RAISE EXCEPTION '0182 did not preserve exact v2 cutoff metadata without changing periods or cells: %, %', report_455, report_456;
  END IF;

  IF (SELECT to_jsonb(release_row) FROM app_private.management_channel_week_v2_releases AS release_row
      WHERE release_row.release_request_id = item.request_id) IS DISTINCT FROM item.archive_row
    OR (SELECT release_row.protected_report FROM app_private.management_channel_week_v2_releases AS release_row
        WHERE release_row.release_request_id = item.request_id) IS DISTINCT FROM item.report THEN
    RAISE EXCEPTION '0182 changed the persisted v2 archive row or protected report';
  END IF;
  before_state := pg_temp.fixture_database_state();
  replayed := app_private.release_management_channel_week_v2(
    item.request_id, (item.context->>'actor')::uuid, (item.context->>'project')::uuid
  );
  after_state := pg_temp.fixture_database_state();
  IF replayed IS DISTINCT FROM item.receipt
    OR before_state IS DISTINCT FROM after_state
    OR (SELECT count(*) FROM app_private.management_channel_week_v2_releases
        WHERE project_id = (item.context->>'project')::uuid) <> 1 THEN
    RAISE EXCEPTION '0182 changed exact archived v2 receipt replay or its release history';
  END IF;
END
$function$;

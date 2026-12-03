\set ON_ERROR_STOP on

DO $check$
DECLARE
  family record;
  builder regprocedure;
  calculator regprocedure;
  context_reader regprocedure := 'app_private.read_management_report_calendar_context_v2(uuid,timestamptz)'::regprocedure;
  private_function regprocedure;
  report_id_value text;
BEGIN
  FOR family IN SELECT * FROM (VALUES
    ('current_city', 'tongxingzhe_management_region_report_reader',
      'tongxingzhe_management_current_city_snapshot_release_writer', 'v'),
    ('original_region', 'tongxingzhe_management_original_region_report_reader',
      'tongxingzhe_management_original_region_snapshot_release_writer', 's')
  ) AS reports(family_id, reader_role, release_role, volatility) LOOP
    report_id_value := 'contact_sessions_by_' || family.family_id || '_two_periods';
    IF NOT EXISTS (
      SELECT 1 FROM app_private.management_report_definitions AS newer
      JOIN app_private.management_report_definitions AS older USING (report_id)
      WHERE newer.report_id = report_id_value AND newer.report_version = 2 AND older.report_version = 1
        AND newer.query_fingerprint = 'management-report:' || report_id_value || ':v2'
        AND newer.period_boundary_id = 'iso_week_monday_v2'
        AND to_jsonb(newer) - ARRAY['report_version', 'query_fingerprint', 'period_boundary_id']
          = to_jsonb(older) - ARRAY['report_version', 'query_fingerprint', 'period_boundary_id']
    ) THEN
      RAISE EXCEPTION 'region calculator v2 definition is missing or changed: %', family.family_id;
    END IF;

    builder := to_regprocedure(format('app_private.build_management_%s_contact_session_report_v1(uuid,jsonb,text,timestamptz,jsonb)', family.family_id));
    calculator := to_regprocedure(format('app_private.execute_management_%s_contact_session_report_v2(uuid,timestamptz)', family.family_id));
    FOREACH private_function IN ARRAY ARRAY[context_reader, builder, calculator] LOOP
      IF private_function IS NULL
        OR has_function_privilege('public', private_function, 'EXECUTE')
        OR has_function_privilege('tongxingzhe_runtime', private_function, 'EXECUTE')
        OR has_function_privilege(family.release_role, private_function, 'EXECUTE')
      THEN
        RAISE EXCEPTION 'region calculator v2 function missing or reachable from existing release: %', private_function;
      END IF;
    END LOOP;
    IF NOT EXISTS (
       SELECT 1 FROM pg_proc WHERE oid = builder AND proowner = family.reader_role::regrole
         AND NOT prosecdef AND provolatile = family.volatility
    ) OR NOT EXISTS (
       SELECT 1 FROM pg_proc WHERE oid = calculator AND proowner = family.reader_role::regrole
         AND prosecdef AND provolatile = family.volatility
    ) OR NOT has_function_privilege(family.reader_role, context_reader, 'EXECUTE') THEN
      RAISE EXCEPTION 'region calculator v2 owner or calendar bridge drifted: %', family.family_id;
    END IF;
  END LOOP;
END
$check$;

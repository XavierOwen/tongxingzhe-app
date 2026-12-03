\set ON_ERROR_STOP on

DO $check$
DECLARE
  resolver regprocedure := to_regprocedure(
    'app_private.resolve_management_report_periods_v2(text,timestamptz)'
  );
  executor regprocedure := to_regprocedure(
    'app_private.execute_management_contact_session_report_v2(uuid,timestamptz)'
  );
  core regprocedure := to_regprocedure(
    'app_private.build_management_contact_session_report_v1(uuid,jsonb,text,timestamptz)'
  );
  legacy_calculator regprocedure := to_regprocedure(
    'app_private.execute_management_contact_session_report_v1(uuid,text,integer,text,timestamptz)'
  );
  function_row pg_catalog.pg_proc%ROWTYPE;
  legacy_owner oid;
  definition_count integer;
BEGIN
  IF resolver IS NULL OR executor IS NULL OR core IS NULL
    OR legacy_calculator IS NULL
  THEN
    RAISE EXCEPTION 'management channel week v2 function is missing';
  END IF;

  SELECT proowner INTO STRICT legacy_owner
  FROM pg_catalog.pg_proc WHERE oid = legacy_calculator;

  FOR function_row IN
    SELECT p.* FROM pg_catalog.pg_proc AS p
    WHERE p.oid IN (resolver, executor, core)
  LOOP
    IF function_row.proowner <> legacy_owner
      OR function_row.provolatile <> 's'
      OR function_row.prosecdef
      OR pg_catalog.has_function_privilege('public', function_row.oid, 'EXECUTE')
      OR pg_catalog.has_function_privilege('tongxingzhe_runtime', function_row.oid, 'EXECUTE')
      OR EXISTS (
        SELECT 1
        FROM pg_catalog.aclexplode(coalesce(
          function_row.proacl,
          pg_catalog.acldefault('f', function_row.proowner)
        )) AS acl
        WHERE acl.grantee <> function_row.proowner
      )
    THEN
      RAISE EXCEPTION 'management channel week v2 function owner, stability, security or ACL drifted: %',
        function_row.oid::regprocedure;
    END IF;
  END LOOP;

  SELECT count(*) INTO definition_count
  FROM app_private.management_report_definitions
  WHERE report_id = 'contact_sessions_by_channel_two_periods'
    AND report_version = 2
    AND metric_id = 'contact_sessions'
    AND dimension_key = 'channel'
    AND period_grain = 'week'
    AND comparison_period_count = 2
    AND period_boundary_id = 'iso_week_monday_v2'
    AND metric_version = 1
    AND privacy_policy = 'management_contact_session_privacy_v1'
    AND required_capability = 'view_anonymous_analytics'
    AND query_fingerprint =
      'management-report:contact_sessions_by_channel_two_periods:v2';
  IF definition_count <> 1 THEN
    RAISE EXCEPTION 'management channel week v2 definition drifted';
  END IF;

END
$check$;

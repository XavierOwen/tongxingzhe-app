-- Preserve each region source and privacy grid while selecting the new calendar.
INSERT INTO app_private.management_report_definitions (
  report_id, report_version, metric_id, metric_version, dimension_key,
  period_grain, comparison_period_count, privacy_policy, required_capability,
  query_fingerprint, period_boundary_id
)
SELECT report_id, 2, metric_id, metric_version, dimension_key,
  period_grain, comparison_period_count, privacy_policy, required_capability,
  'management-report:' || report_id || ':v2', 'iso_week_monday_v2'
FROM app_private.management_report_definitions
WHERE report_version = 1 AND report_id IN (
  'contact_sessions_by_current_city_two_periods',
  'contact_sessions_by_original_region_two_periods'
);

GRANT EXECUTE ON FUNCTION app_private.read_management_report_calendar_context_v2(uuid,timestamptz)
TO tongxingzhe_management_region_report_reader, tongxingzhe_management_original_region_report_reader;

DO $migration$
DECLARE
  family record;
  legacy pg_catalog.pg_proc%ROWTYPE;
  signature regprocedure;
  executor_name text;
  builder_name text;
  canonicalization text;
  declaration_anchor text := E'  canonical_request jsonb;\n';
  period_anchor text := $anchor$  report_periods = app_private.resolve_management_report_periods_v1(
    requested_reporting_time_zone,
    requested_data_cutoff_utc
  );$anchor$;
  region_body text;
  legacy_body text;
  anchor_text text;
BEGIN
  FOR family IN SELECT * FROM (VALUES
    ('current_city', 'current', 'tongxingzhe_management_region_report_reader', 'v', 'VOLATILE'),
    ('original_region', 'original', 'tongxingzhe_management_original_region_report_reader', 's', 'STABLE')
  ) AS reports(family_id, view_mode, reader_role, volatility_code, volatility) LOOP
    executor_name := 'execute_management_' || family.family_id || '_contact_session_report_';
    builder_name := 'build_management_' || family.family_id || '_contact_session_report_v1';
    signature := ('app_private.' || executor_name || 'v1(uuid,text,timestamptz)')::regprocedure;
    SELECT * INTO STRICT legacy FROM pg_catalog.pg_proc WHERE oid = signature;
    IF legacy.proowner <> family.reader_role::regrole OR NOT legacy.prosecdef
      OR legacy.provolatile <> family.volatility_code THEN
      RAISE EXCEPTION '0168 unexpected region calculator identity: %', signature;
    END IF;

    canonicalization := format($canonical$  canonical_request =
    app_private.canonicalize_management_%s_report_request_v1(
      jsonb_build_object(
        'report_id', %L,
        'report_version', 1
      )
    );

$canonical$, family.family_id, 'contact_sessions_by_' || family.family_id || '_two_periods');
    FOREACH anchor_text IN ARRAY ARRAY[declaration_anchor, canonicalization, period_anchor] LOOP
      IF length(legacy.prosrc) - length(replace(legacy.prosrc, anchor_text, '')) <> length(anchor_text) THEN
        RAISE EXCEPTION '0168 cannot identify original region calculation source: %', signature;
      END IF;
    END LOOP;
    region_body := replace(replace(legacy.prosrc, declaration_anchor, ''), canonicalization, '');
    region_body := replace(region_body, period_anchor, $period$  report_periods := coalesce(resolved_periods,
    app_private.resolve_management_report_periods_v1(
      requested_reporting_time_zone, requested_data_cutoff_utc
    )
  );$period$);

    -- Move the existing source and grid computation as one body, under its original reader.
    EXECUTE format($ddl$
      CREATE FUNCTION app_private.%I(
        requested_project_id uuid,
        canonical_request jsonb,
        requested_reporting_time_zone text,
        requested_data_cutoff_utc timestamptz,
        resolved_periods jsonb
      ) RETURNS jsonb LANGUAGE plpgsql %s
      SET search_path = pg_catalog, app_data, app_private
      AS %L
    $ddl$, builder_name, family.volatility, region_body);
    EXECUTE format('REVOKE ALL ON FUNCTION app_private.%I(uuid,jsonb,text,timestamptz,jsonb) FROM PUBLIC, tongxingzhe_runtime', builder_name);

    legacy_body := format($body$
DECLARE
  canonical_request jsonb;
BEGIN
%s  RETURN app_private.%I(
    requested_project_id, canonical_request, requested_reporting_time_zone,
    requested_data_cutoff_utc, NULL
  );
END
$body$, canonicalization, builder_name);
    EXECUTE replace(pg_catalog.pg_get_functiondef(legacy.oid), legacy.prosrc, legacy_body);
    IF NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_proc AS changed WHERE changed.oid = legacy.oid
        AND to_jsonb(changed) - 'prosrc' = to_jsonb(legacy) - 'prosrc'
        AND changed.prosrc = legacy_body
    ) THEN
      RAISE EXCEPTION '0168 changed a legacy region calculator contract: %', signature;
    END IF;

    EXECUTE format($ddl$
      CREATE FUNCTION app_private.%I(
        requested_project_id uuid,
        requested_data_cutoff_utc timestamptz
      ) RETURNS jsonb LANGUAGE plpgsql %s SECURITY DEFINER
      SET search_path = pg_catalog
      AS %L
    $ddl$, executor_name || 'v2', family.volatility, format($body$
DECLARE
  calendar_context jsonb;
  canonical_request jsonb;
BEGIN
  calendar_context := app_private.read_management_report_calendar_context_v2(
    requested_project_id, requested_data_cutoff_utc
  );
  SELECT jsonb_build_object(
    'report_id', definition.report_id,
    'report_version', definition.report_version,
    'metric_id', definition.metric_id,
    'metric_version', definition.metric_version,
    'dimension', definition.dimension_key,
    'view_mode', %L,
    'region_granularity', 'city',
    'query_fingerprint', definition.query_fingerprint,
    'period_boundary_id', definition.period_boundary_id,
    'privacy_policy', definition.privacy_policy
  ) INTO STRICT canonical_request
  FROM app_private.management_report_definitions AS definition
  WHERE definition.report_id = %L AND definition.report_version = 2;

  RETURN app_private.%I(
    requested_project_id, canonical_request,
    calendar_context #>> '{periods,reporting_time_zone}', requested_data_cutoff_utc,
    calendar_context->'periods'
  ) || jsonb_build_object('reporting_time_zone_version_number', calendar_context->'reporting_time_zone_version_number');
END
$body$, family.view_mode, 'contact_sessions_by_' || family.family_id || '_two_periods', builder_name));
    EXECUTE format('REVOKE ALL ON FUNCTION app_private.%I(uuid,timestamptz) FROM PUBLIC, tongxingzhe_runtime', executor_name || 'v2');
    EXECUTE format('GRANT EXECUTE ON FUNCTION app_private.%I(uuid,timestamptz) TO CURRENT_USER', executor_name || 'v2');
    EXECUTE format('GRANT %I TO CURRENT_USER', family.reader_role);
    EXECUTE format('ALTER FUNCTION app_private.%I(uuid,jsonb,text,timestamptz,jsonb) OWNER TO %I', builder_name, family.reader_role);
    EXECUTE format('ALTER FUNCTION app_private.%I(uuid,timestamptz) OWNER TO %I', executor_name || 'v2', family.reader_role);
    EXECUTE format('REVOKE %I FROM CURRENT_USER', family.reader_role);
  END LOOP;
END
$migration$;

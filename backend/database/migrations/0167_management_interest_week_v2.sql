-- Preserve the interest grid while selecting the versioned private calendar.
INSERT INTO app_private.management_report_definitions (
  report_id, report_version, metric_id, metric_version, dimension_key,
  period_grain, comparison_period_count, privacy_policy, required_capability,
  query_fingerprint, period_boundary_id
)
SELECT report_id, 2, metric_id, metric_version, dimension_key,
  period_grain, comparison_period_count, privacy_policy, required_capability,
  'management-report:contact_sessions_by_interest_level_two_periods:v2', 'iso_week_monday_v2'
FROM app_private.management_report_definitions
WHERE report_id = 'contact_sessions_by_interest_level_two_periods' AND report_version = 1;

-- The reader gets the selected configuration and periods, not table access.
CREATE FUNCTION app_private.read_management_report_calendar_context_v2(
  requested_project_id uuid,
  requested_data_cutoff_utc timestamptz
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
  time_zone_version jsonb;
BEGIN
  time_zone_version := app_private.read_project_reporting_time_zone_v1(
    requested_project_id, requested_data_cutoff_utc
  )->'current';
  IF time_zone_version->>'configuration_contract_id' IS DISTINCT FROM 'project_reporting_time_zone_configuration_v1'
    OR time_zone_version->>'period_boundary_id' IS DISTINCT FROM 'iso_week_monday_v1'
  THEN
    RAISE EXCEPTION USING
      ERRCODE = '55000', MESSAGE = 'project reporting time zone is not configured at cutoff';
  END IF;

  RETURN jsonb_build_object(
    'reporting_time_zone_version_number', time_zone_version->'version_number',
    'periods', app_private.resolve_management_report_periods_v2(
      time_zone_version->>'reporting_time_zone', requested_data_cutoff_utc
    )
  );
END
$function$;

REVOKE ALL ON FUNCTION app_private.read_management_report_calendar_context_v2(uuid,timestamptz)
FROM PUBLIC, tongxingzhe_runtime;
GRANT EXECUTE ON FUNCTION app_private.read_management_report_calendar_context_v2(uuid,timestamptz)
TO tongxingzhe_management_interest_report_reader;

CREATE FUNCTION app_private.build_management_interest_distribution_report_v1(
  requested_project_id uuid,
  canonical_request jsonb,
  requested_reporting_time_zone text,
  requested_data_cutoff_utc timestamptz,
  resolved_periods jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = pg_catalog, app_data, app_private
AS $function$
DECLARE
  report_periods jsonb;
  contribution_document jsonb;
  protected_cells jsonb;
BEGIN
  IF requested_project_id IS NULL OR NOT EXISTS (
    SELECT 1
    FROM app_data.projects AS project_row
    JOIN app_data.workspaces AS workspace_row
      ON workspace_row.workspace_id = project_row.workspace_id
    WHERE project_row.project_id = requested_project_id
      AND project_row.status = 'active'
      AND workspace_row.deleted_at IS NULL
      AND workspace_row.workspace_kind = 'organization'
  ) THEN
    RAISE EXCEPTION USING
      ERRCODE = '22023',
      MESSAGE = 'invalid management interest distribution project';
  END IF;

  report_periods := coalesce(resolved_periods,
    app_private.resolve_management_report_periods_v1(
      requested_reporting_time_zone, requested_data_cutoff_utc
    )
  );
  IF canonical_request->>'period_boundary_id'
    <> report_periods->>'period_boundary_id'
  THEN
    RAISE EXCEPTION USING
      ERRCODE = '22023',
      MESSAGE = 'management interest distribution period definition mismatch';
  END IF;

  WITH bounded_contacts AS (
    SELECT
      CASE
        WHEN contact_row.occurred_at_utc <
          (report_periods->'current_period'->>'start_utc')::timestamptz
          THEN 'previous'
        ELSE 'current'
      END AS period_key,
      contact_row.interest_level,
      contact_row.app_user_id::text AS contributor_key
    FROM app_data.contacts AS contact_row
    WHERE contact_row.project_id = requested_project_id
      AND contact_row.lifecycle_status = 'active'
      AND contact_row.first_submitted_at_utc <= requested_data_cutoff_utc
      AND contact_row.occurred_at_utc >=
        (report_periods->'previous_period'->>'start_utc')::timestamptz
      AND contact_row.occurred_at_utc <
        (report_periods->'current_period'->>'until_utc')::timestamptz
  ),
  contributions AS (
    SELECT
      bounded_contacts.period_key,
      bounded_contacts.interest_level,
      bounded_contacts.contributor_key,
      count(*)::bigint AS unit_count
    FROM bounded_contacts
    GROUP BY
      bounded_contacts.period_key,
      bounded_contacts.interest_level,
      bounded_contacts.contributor_key
  )
  SELECT coalesce(
    jsonb_agg(
      jsonb_build_object(
        'period_key', contributions.period_key,
        'interest_level', contributions.interest_level,
        'contributor_key', contributions.contributor_key,
        'unit_count', contributions.unit_count
      ) ORDER BY
        contributions.period_key,
        contributions.interest_level,
        contributions.contributor_key
    ),
    '[]'::jsonb
  ) INTO contribution_document
  FROM contributions;

  SELECT coalesce(
    jsonb_agg(
      jsonb_build_object(
        'period_key', protected.period_key,
        'interest_level', protected.interest_level,
        'cell_order', protected.cell_order,
        'value_count', protected.value_count,
        'privacy_status', protected.privacy_status
      ) ORDER BY protected.cell_order
    ),
    '[]'::jsonb
  )
  INTO protected_cells
  FROM app_private.protect_management_interest_distribution_grid_v1(
    contribution_document
  ) AS protected;

  RETURN jsonb_build_object(
    'report_id', canonical_request->'report_id',
    'report_version', canonical_request->'report_version',
    'metric_id', canonical_request->'metric_id',
    'metric_version', canonical_request->'metric_version',
    'statistical_unit', canonical_request->'statistical_unit',
    'dimension', canonical_request->'dimension',
    'query_fingerprint', canonical_request->'query_fingerprint',
    'privacy_policy', canonical_request->'privacy_policy',
    'source_scope', 'backend_accepted_active_contacts_current_revision',
    'project_id', requested_project_id,
    'periods', report_periods,
    'cells', protected_cells
  );
END
$function$;

REVOKE ALL ON FUNCTION app_private.build_management_interest_distribution_report_v1(
  uuid,jsonb,text,timestamptz,jsonb
) FROM PUBLIC, tongxingzhe_runtime;
GRANT tongxingzhe_management_interest_report_reader TO CURRENT_USER;
ALTER FUNCTION app_private.build_management_interest_distribution_report_v1(
  uuid,jsonb,text,timestamptz,jsonb
) OWNER TO tongxingzhe_management_interest_report_reader;
REVOKE tongxingzhe_management_interest_report_reader FROM CURRENT_USER;

CREATE OR REPLACE FUNCTION
  app_private.execute_management_interest_distribution_report_v1(
    requested_project_id uuid,
    requested_reporting_time_zone text,
    requested_data_cutoff_utc timestamp with time zone
  )
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, app_data, app_private
AS $function$
DECLARE
  canonical_request jsonb;
BEGIN
  canonical_request =
    app_private.canonicalize_management_interest_distribution_report_request_v1(
      jsonb_build_object(
        'report_id', 'contact_sessions_by_interest_level_two_periods',
        'report_version', 1
      )
    );

  RETURN app_private.build_management_interest_distribution_report_v1(
    requested_project_id, canonical_request, requested_reporting_time_zone,
    requested_data_cutoff_utc, NULL
  );
END
$function$;

CREATE FUNCTION app_private.execute_management_interest_distribution_report_v2(
  requested_project_id uuid,
  requested_data_cutoff_utc timestamptz
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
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
    'statistical_unit', 'contact_session',
    'dimension', definition.dimension_key,
    'query_fingerprint', definition.query_fingerprint,
    'period_boundary_id', definition.period_boundary_id,
    'privacy_policy', definition.privacy_policy
  ) INTO STRICT canonical_request
  FROM app_private.management_report_definitions AS definition
  WHERE definition.report_id = 'contact_sessions_by_interest_level_two_periods' AND definition.report_version = 2;

  RETURN app_private.build_management_interest_distribution_report_v1(
    requested_project_id, canonical_request,
    calendar_context #>> '{periods,reporting_time_zone}', requested_data_cutoff_utc,
    calendar_context->'periods'
  ) || jsonb_build_object('reporting_time_zone_version_number', calendar_context->'reporting_time_zone_version_number');
END
$function$;

REVOKE ALL ON FUNCTION app_private.execute_management_interest_distribution_report_v2(uuid,timestamptz)
FROM PUBLIC, tongxingzhe_runtime;
GRANT EXECUTE ON FUNCTION app_private.execute_management_interest_distribution_report_v2(uuid,timestamptz)
TO CURRENT_USER;
GRANT tongxingzhe_management_interest_report_reader TO CURRENT_USER;
ALTER FUNCTION app_private.execute_management_interest_distribution_report_v2(uuid,timestamptz)
OWNER TO tongxingzhe_management_interest_report_reader;
REVOKE tongxingzhe_management_interest_report_reader FROM CURRENT_USER;

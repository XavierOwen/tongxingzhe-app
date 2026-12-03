-- Version the calendar for private channel report calculation. Stored v1
-- reporting time zone versions still determine which IANA zone is in force.
INSERT INTO app_private.management_report_definitions (
  report_id, report_version, metric_id, metric_version, dimension_key,
  period_grain, comparison_period_count, privacy_policy, required_capability,
  query_fingerprint, period_boundary_id
)
SELECT report_id, 2, metric_id, metric_version, dimension_key,
  period_grain, comparison_period_count, privacy_policy, required_capability,
  'management-report:contact_sessions_by_channel_two_periods:v2', 'iso_week_monday_v2'
FROM app_private.management_report_definitions
WHERE report_id = 'contact_sessions_by_channel_two_periods' AND report_version = 1;

CREATE FUNCTION app_private.resolve_management_report_periods_v2(
  requested_reporting_time_zone text,
  requested_data_cutoff_utc timestamptz
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = pg_catalog
AS $function$
DECLARE
  nominal_monday date;
  completed_until_monday date;
  previous_start_utc timestamptz;
  current_start_utc timestamptz;
  current_until_utc timestamptz;
BEGIN
  IF requested_data_cutoff_utc IS NULL OR NOT isfinite(requested_data_cutoff_utc)
    OR app_private.management_report_time_zone_valid_v1(requested_reporting_time_zone) IS NOT TRUE
  THEN
    RAISE EXCEPTION USING
      ERRCODE = '22023', MESSAGE = 'invalid management report period context';
  END IF;

  nominal_monday := date_trunc('week', requested_data_cutoff_utc AT TIME ZONE requested_reporting_time_zone)::date;
  -- The cutoff can be back in Sunday after Monday first began, or still before a gap-adjusted boundary.
  SELECT monday, boundary_utc INTO completed_until_monday, current_until_utc
  FROM (VALUES (nominal_monday - 7), (nominal_monday), (nominal_monday + 7)) AS dates(monday)
  CROSS JOIN LATERAL (
    SELECT app_private.personal_action_plan_local_midnight_v1(monday, requested_reporting_time_zone) AS boundary_utc
  ) AS boundaries
  WHERE boundary_utc <= requested_data_cutoff_utc
  ORDER BY boundary_utc DESC
  LIMIT 1;

  -- Keep the nominal Monday when a gap maps the boundary to a later civil date.
  previous_start_utc := app_private.personal_action_plan_local_midnight_v1(completed_until_monday - 14, requested_reporting_time_zone);
  current_start_utc := app_private.personal_action_plan_local_midnight_v1(completed_until_monday - 7, requested_reporting_time_zone);
  IF completed_until_monday IS NULL OR previous_start_utc >= current_start_utc
    OR current_start_utc >= current_until_utc
  THEN
    RAISE EXCEPTION USING
      ERRCODE = '22023', MESSAGE = 'invalid management report period context';
  END IF;

  RETURN jsonb_build_object(
    'period_boundary_id', 'iso_week_monday_v2',
    'reporting_time_zone', requested_reporting_time_zone,
    'data_cutoff_utc', to_char(requested_data_cutoff_utc AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
    'previous_period', jsonb_build_object(
      'start_utc', to_char(previous_start_utc AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
      'until_utc', to_char(current_start_utc AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')
    ),
    'current_period', jsonb_build_object(
      'start_utc', to_char(current_start_utc AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
      'until_utc', to_char(current_until_utc AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')
    )
  );
END
$function$;

CREATE FUNCTION app_private.build_management_contact_session_report_v1(
  requested_project_id uuid,
  canonical_request jsonb,
  requested_reporting_time_zone text,
  requested_data_cutoff_utc timestamptz
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = pg_catalog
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
      MESSAGE = 'invalid management report project';
  END IF;

  IF canonical_request->>'period_boundary_id' = 'iso_week_monday_v2' THEN
    report_periods := app_private.resolve_management_report_periods_v2(
      requested_reporting_time_zone, requested_data_cutoff_utc
    );
  ELSE
    report_periods := app_private.resolve_management_report_periods_v1(
      requested_reporting_time_zone, requested_data_cutoff_utc
    );
  END IF;
  IF canonical_request->>'period_boundary_id'
    <> report_periods->>'period_boundary_id'
  THEN
    RAISE EXCEPTION USING
      ERRCODE = '22023',
      MESSAGE = 'management report period definition mismatch';
  END IF;

  WITH bounded_contacts AS (
    SELECT
      CASE
        WHEN contact_row.occurred_at_utc <
          (report_periods->'current_period'->>'start_utc')::timestamptz
          THEN 'previous'
        ELSE 'current'
      END AS period_key,
      contact_row.channel,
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
      bounded_contacts.channel,
      bounded_contacts.contributor_key,
      count(*)::bigint AS unit_count
    FROM bounded_contacts
    GROUP BY
      bounded_contacts.period_key,
      bounded_contacts.channel,
      bounded_contacts.contributor_key
  )
  SELECT coalesce(
    jsonb_agg(
      jsonb_build_object(
        'period_key', contributions.period_key,
        'channel', contributions.channel,
        'contributor_key', contributions.contributor_key,
        'unit_count', contributions.unit_count
      ) ORDER BY
        contributions.period_key,
        contributions.channel,
        contributions.contributor_key
    ),
    '[]'::jsonb
  ) INTO contribution_document
  FROM contributions;

  SELECT jsonb_agg(
    jsonb_build_object(
      'period_key', protected.period_key,
      'category_key', protected.category_key,
      'cell_order', protected.cell_order,
      'value_count', protected.value_count,
      'privacy_status', protected.privacy_status
    ) ORDER BY protected.cell_order
  ) INTO protected_cells
  FROM app_private.protect_management_contact_session_grid_v1(
    contribution_document
  ) AS protected;

  RETURN jsonb_build_object(
    'report_id', canonical_request->'report_id',
    'report_version', canonical_request->'report_version',
    'metric_id', canonical_request->'metric_id',
    'metric_version', canonical_request->'metric_version',
    'dimension', canonical_request->'dimension',
    'query_fingerprint', canonical_request->'query_fingerprint',
    'privacy_policy', canonical_request->'privacy_policy',
    'source_scope', 'backend_accepted_contacts',
    'project_id', requested_project_id,
    'periods', report_periods,
    'cells', protected_cells
  );
END
$function$;

CREATE OR REPLACE FUNCTION
  app_private.execute_management_contact_session_report_v1(
    requested_project_id uuid,
    requested_report_id text,
    requested_report_version integer,
    requested_reporting_time_zone text,
    requested_data_cutoff_utc timestamp with time zone
  )
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = pg_catalog
AS $function$
BEGIN
  RETURN app_private.build_management_contact_session_report_v1(
    requested_project_id,
    app_private.canonicalize_management_report_request_v1(jsonb_build_object(
      'report_id', requested_report_id,
      'report_version', requested_report_version
    )),
    requested_reporting_time_zone,
    requested_data_cutoff_utc
  );
END
$function$;

CREATE FUNCTION app_private.execute_management_contact_session_report_v2(
  requested_project_id uuid,
  requested_data_cutoff_utc timestamptz
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = pg_catalog
AS $function$
DECLARE
  time_zone_version jsonb;
  canonical_request jsonb;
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

  SELECT jsonb_build_object(
    'report_id', definition.report_id,
    'report_version', definition.report_version,
    'metric_id', definition.metric_id,
    'metric_version', definition.metric_version,
    'dimension', definition.dimension_key,
    'query_fingerprint', definition.query_fingerprint,
    'period_boundary_id', definition.period_boundary_id,
    'privacy_policy', definition.privacy_policy
  ) INTO STRICT canonical_request
  FROM app_private.management_report_definitions AS definition
  WHERE definition.report_id = 'contact_sessions_by_channel_two_periods' AND definition.report_version = 2;

  RETURN app_private.build_management_contact_session_report_v1(
    requested_project_id, canonical_request,
    time_zone_version->>'reporting_time_zone', requested_data_cutoff_utc
  ) || jsonb_build_object('reporting_time_zone_version_number', time_zone_version->'version_number');
END
$function$;

REVOKE ALL ON FUNCTION
  app_private.resolve_management_report_periods_v2(text,timestamptz),
  app_private.build_management_contact_session_report_v1(uuid,jsonb,text,timestamptz),
  app_private.execute_management_contact_session_report_v2(uuid,timestamptz)
FROM PUBLIC, tongxingzhe_runtime;

DO $owner$
DECLARE
  channel_owner name;
BEGIN
  SELECT pg_get_userbyid(proowner) INTO STRICT channel_owner FROM pg_proc
  WHERE oid = 'app_private.execute_management_contact_session_report_v1(uuid,text,integer,text,timestamptz)'::regprocedure;

  EXECUTE format('ALTER FUNCTION app_private.resolve_management_report_periods_v2(text,timestamptz) OWNER TO %I', channel_owner);
  EXECUTE format('ALTER FUNCTION app_private.build_management_contact_session_report_v1(uuid,jsonb,text,timestamptz) OWNER TO %I', channel_owner);
  EXECUTE format('ALTER FUNCTION app_private.execute_management_contact_session_report_v2(uuid,timestamptz) OWNER TO %I', channel_owner);
END
$owner$;

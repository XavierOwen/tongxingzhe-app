-- The enabled candidate uses a versioned calendar after the existing opt-in and authorization checks.
INSERT INTO app_private.management_report_definitions (
  report_id, report_version, metric_id, metric_version, dimension_key,
  period_grain, comparison_period_count, privacy_policy, required_capability,
  query_fingerprint, period_boundary_id
)
SELECT report_id, 2, metric_id, metric_version, dimension_key,
  period_grain, comparison_period_count, privacy_policy, required_capability,
  'management-report:contact_target_follow_up_consent_ratio_two_periods:v2', 'iso_week_monday_v2'
FROM app_private.management_report_definitions
WHERE report_id = 'contact_target_follow_up_consent_ratio_two_periods' AND report_version = 1;

GRANT EXECUTE ON FUNCTION app_private.read_management_report_calendar_context_v2(uuid,timestamptz)
TO tongxingzhe_management_follow_up_consent_ratio_reader;

CREATE FUNCTION app_private.build_management_follow_up_consent_ratio_report_v1(
  trusted_app_user_id uuid,
  requested_project_id uuid,
  requested_reporting_time_zone text,
  requested_data_cutoff_utc timestamptz,
  requested_report_version integer
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SET search_path = pg_catalog, app_data, app_private
AS $function$
DECLARE
  canonical_request jsonb;
  opt_in_state jsonb;
  authorization_evidence jsonb;
  report_periods jsonb;
  calendar_context jsonb;
  contribution_document jsonb;
  protected_periods jsonb;
BEGIN
  IF trusted_app_user_id IS NULL
    OR requested_project_id IS NULL
    OR requested_report_version IS NULL OR requested_report_version NOT IN (1, 2)
    OR (requested_report_version = 1 AND (
      requested_reporting_time_zone IS NULL OR length(btrim(requested_reporting_time_zone)) = 0
    ))
    OR requested_data_cutoff_utc IS NULL
    OR NOT isfinite(requested_data_cutoff_utc)
  THEN
    RAISE EXCEPTION USING
      ERRCODE = '22023',
      MESSAGE = 'invalid management follow-up consent ratio request';
  END IF;

  -- The private helper invokes 0073's
  -- app_private.read_management_follow_up_consent_opt_in_v1.  That seam
  -- performs authorization, membership/capability locking, opt-in
  -- project locking, and reauthorization before returning this state.  The
  -- transaction-level locks remain held through the candidate read below.
  opt_in_state :=
    app_private.read_management_follow_up_consent_opt_in_for_candidate_v1(
      trusted_app_user_id,
      requested_project_id,
      'follow_up_consent_ratio@1'
    );

  IF opt_in_state->>'status' <> 'enabled' THEN
    RETURN jsonb_build_object(
      'contract_id', 'management_follow_up_consent_ratio_candidate_v1',
      'metric_id', 'follow_up_consent_ratio@1',
      'project_id', requested_project_id,
      'status', 'not_enabled'
    );
  END IF;

  -- Re-resolve the release capability after the 0073 state read.  This is
  -- deliberately explicit in this seam so a future change to the 0073 read
  -- function cannot turn the candidate into a view-only or stale-authority
  -- path.
  authorization_evidence :=
    app_private.resolve_management_report_authorization_v1(
      trusted_app_user_id,
      requested_project_id,
      'release_management_reports'
    );

  IF requested_report_version = 1 THEN
    canonical_request :=
      app_private.canonicalize_management_follow_up_consent_ratio_request_v1(
        jsonb_build_object(
          'report_id', 'contact_target_follow_up_consent_ratio_two_periods',
          'report_version', 1
        )
      );

    report_periods := app_private.resolve_management_report_periods_v1(
      btrim(requested_reporting_time_zone),
      requested_data_cutoff_utc
    );
  ELSE
    calendar_context := app_private.read_management_report_calendar_context_v2(
      requested_project_id, requested_data_cutoff_utc
    );
    report_periods := calendar_context->'periods';
    SELECT jsonb_build_object(
      'report_id', definition.report_id,
      'report_version', definition.report_version,
      'metric_id', definition.metric_id,
      'metric_version', definition.metric_version,
      'statistical_unit', 'contact_target_link',
      'dimension', definition.dimension_key,
      'period_grain', definition.period_grain,
      'comparison_period_count', definition.comparison_period_count,
      'period_boundary_id', definition.period_boundary_id,
      'privacy_policy', definition.privacy_policy,
      'query_fingerprint', definition.query_fingerprint
    ) INTO STRICT canonical_request
    FROM app_private.management_report_definitions AS definition
    WHERE definition.report_id = 'contact_target_follow_up_consent_ratio_two_periods'
      AND definition.report_version = 2;
  END IF;
  IF canonical_request->>'period_boundary_id'
    <> report_periods->>'period_boundary_id'
  THEN
    RAISE EXCEPTION USING
      ERRCODE = '22023',
      MESSAGE = 'management follow-up consent ratio period definition mismatch';
  END IF;

  -- The authorization evidence is intentionally used only to establish the
  -- trusted project scope.  No provenance IDs or user identity are returned.
  WITH bounded_links AS (
    SELECT
      CASE
        WHEN contact_row.occurred_at_utc <
          (report_periods->'current_period'->>'start_utc')::timestamptz
          THEN 'previous'
        ELSE 'current'
      END AS period_key,
      CASE link_row.follow_up_consent
        WHEN 'unknown' THEN 'unanswered'
        ELSE link_row.follow_up_consent
      END AS consent_state,
      contact_row.app_user_id::text AS contributor_key
    FROM app_data.contacts AS contact_row
    JOIN app_data.contact_target_links AS link_row
      ON link_row.contact_id = contact_row.contact_id
     AND link_row.revision_number = contact_row.current_revision
    WHERE contact_row.workspace_id =
        (authorization_evidence->>'organization_workspace_id')::uuid
      AND contact_row.project_id = requested_project_id
      AND contact_row.lifecycle_status = 'active'
      AND contact_row.first_submitted_at_utc <= requested_data_cutoff_utc
      AND contact_row.occurred_at_utc >=
        (report_periods->'previous_period'->>'start_utc')::timestamptz
      AND contact_row.occurred_at_utc <
        (report_periods->'current_period'->>'until_utc')::timestamptz
  ),
  contributions AS (
    SELECT
      bounded_links.period_key,
      bounded_links.consent_state,
      bounded_links.contributor_key,
      count(*)::bigint AS unit_count
    FROM bounded_links
    GROUP BY
      bounded_links.period_key,
      bounded_links.consent_state,
      bounded_links.contributor_key
  )
  SELECT coalesce(
    jsonb_agg(
      jsonb_build_object(
        'period_key', contributions.period_key,
        'consent_state', contributions.consent_state,
        'contributor_key', contributions.contributor_key,
        'unit_count', contributions.unit_count
      ) ORDER BY
        contributions.period_key,
        contributions.consent_state,
        contributions.contributor_key
    ),
    '[]'::jsonb
  )
  INTO contribution_document
  FROM contributions;

  protected_periods :=
    app_private.protect_management_follow_up_consent_ratio_periods_v1(
      contribution_document
    );

  RETURN jsonb_build_object(
    'contract_id', 'management_follow_up_consent_ratio_candidate_v1',
    'report_id', canonical_request->'report_id',
    'report_version', canonical_request->'report_version',
    'metric_id', canonical_request->'metric_id',
    'metric_version', canonical_request->'metric_version',
    'statistical_unit', canonical_request->'statistical_unit',
    'dimension', canonical_request->'dimension',
    'period_grain', canonical_request->'period_grain',
    'comparison_period_count', canonical_request->'comparison_period_count',
    'period_boundary_id', canonical_request->'period_boundary_id',
    'privacy_policy', canonical_request->'privacy_policy',
    'query_fingerprint', canonical_request->'query_fingerprint',
    'source_scope',
      'backend_accepted_active_contact_target_links_current_revision',
    'project_id', requested_project_id,
    'status', 'completed',
    'periods', report_periods,
    'period_results', protected_periods
  ) || CASE WHEN requested_report_version = 2 THEN
    jsonb_build_object('reporting_time_zone_version_number', calendar_context->'reporting_time_zone_version_number')
  ELSE '{}'::jsonb END;
END
$function$;

CREATE OR REPLACE FUNCTION app_private.execute_management_follow_up_consent_ratio_report_v1(
  trusted_app_user_id uuid,
  requested_project_id uuid,
  requested_reporting_time_zone text,
  requested_data_cutoff_utc timestamp with time zone
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, app_data, app_private
AS $function$
BEGIN
  RETURN app_private.build_management_follow_up_consent_ratio_report_v1(
    trusted_app_user_id, requested_project_id, requested_reporting_time_zone,
    requested_data_cutoff_utc, 1
  );
END
$function$;

CREATE FUNCTION app_private.execute_management_follow_up_consent_ratio_report_v2(
  trusted_app_user_id uuid,
  requested_project_id uuid,
  requested_data_cutoff_utc timestamptz
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, app_data, app_private
AS $function$
BEGIN
  RETURN app_private.build_management_follow_up_consent_ratio_report_v1(
    trusted_app_user_id, requested_project_id, NULL, requested_data_cutoff_utc, 2
  );
END
$function$;

REVOKE ALL ON FUNCTION
  app_private.build_management_follow_up_consent_ratio_report_v1(uuid,uuid,text,timestamptz,integer),
  app_private.execute_management_follow_up_consent_ratio_report_v2(uuid,uuid,timestamptz)
FROM PUBLIC, tongxingzhe_runtime;
GRANT EXECUTE ON FUNCTION app_private.execute_management_follow_up_consent_ratio_report_v2(uuid,uuid,timestamptz)
TO CURRENT_USER;
GRANT tongxingzhe_management_follow_up_consent_ratio_reader TO CURRENT_USER;
ALTER FUNCTION app_private.build_management_follow_up_consent_ratio_report_v1(uuid,uuid,text,timestamptz,integer)
OWNER TO tongxingzhe_management_follow_up_consent_ratio_reader;
ALTER FUNCTION app_private.execute_management_follow_up_consent_ratio_report_v2(uuid,uuid,timestamptz)
OWNER TO tongxingzhe_management_follow_up_consent_ratio_reader;
REVOKE tongxingzhe_management_follow_up_consent_ratio_reader FROM CURRENT_USER;

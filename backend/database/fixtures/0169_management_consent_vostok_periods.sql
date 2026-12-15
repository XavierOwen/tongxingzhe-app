\set ON_ERROR_STOP on

\if :{?legacy_consent_week}
\else
\set legacy_consent_week false
\endif

BEGIN;
SET LOCAL TIME ZONE 'UTC';

INSERT INTO app_data.app_users (app_user_id, status)
VALUES
  ('6c901000-0000-4000-8000-000000000001'::uuid, 'active'),
  ('6c901000-0000-4000-8000-000000000002'::uuid, 'active'),
  ('6c901000-0000-4000-8000-000000000003'::uuid, 'active'),
  ('6c901000-0000-4000-8000-000000000004'::uuid, 'active');

INSERT INTO app_data.workspaces (workspace_id, workspace_kind, display_name)
VALUES (
  '6c902000-0000-4000-8000-000000000001'::uuid,
  'organization',
  'Synthetic Vostok consent organization'
);

INSERT INTO app_data.projects (project_id, workspace_id, display_name)
VALUES (
  '6c903000-0000-4000-8000-000000000001'::uuid,
  '6c902000-0000-4000-8000-000000000001'::uuid,
  'Synthetic Vostok consent project'
);

INSERT INTO app_data.questionnaire_versions (
  questionnaire_version_id, project_id, version_number, status, is_current
) VALUES (
  '6c904000-0000-4000-8000-000000000001'::uuid,
  '6c903000-0000-4000-8000-000000000001'::uuid,
  1,
  'published',
  true
);

INSERT INTO app_data.organization_memberships (
  organization_membership_id, organization_workspace_id, app_user_id, active_from_utc
) VALUES (
  '6c905000-0000-4000-8000-000000000001'::uuid,
  '6c902000-0000-4000-8000-000000000001'::uuid,
  '6c901000-0000-4000-8000-000000000001'::uuid,
  '2023-01-01 00:00:00+00'::timestamptz
);

INSERT INTO app_data.organization_owner_assignments (
  organization_owner_assignment_id, organization_membership_id, active_from_utc
) VALUES (
  '6c906000-0000-4000-8000-000000000001'::uuid,
  '6c905000-0000-4000-8000-000000000001'::uuid,
  transaction_timestamp()
);

INSERT INTO app_data.project_memberships (
  project_membership_id, organization_membership_id, project_id, active_from_utc
) VALUES (
  '6c907000-0000-4000-8000-000000000001'::uuid,
  '6c905000-0000-4000-8000-000000000001'::uuid,
  '6c903000-0000-4000-8000-000000000001'::uuid,
  '2023-01-01 00:00:00+00'::timestamptz
);

INSERT INTO app_data.management_report_capability_grants (
  capability_grant_id, project_membership_id, capability_id, active_from_utc
) VALUES (
  '6c908000-0000-4000-8000-000000000001'::uuid,
  '6c907000-0000-4000-8000-000000000001'::uuid,
  'release_management_reports',
  '2023-01-01 00:00:00+00'::timestamptz
);

SELECT app_private.configure_project_reporting_time_zone_v1(
  '6c909000-0000-4000-8000-000000000001'::uuid,
  '6c901000-0000-4000-8000-000000000001'::uuid,
  '6c903000-0000-4000-8000-000000000001'::uuid,
  0,
  'Antarctica/Vostok',
  '2023-01-01 00:00:00+00'::timestamptz
);

SET LOCAL ROLE tongxingzhe_management_follow_up_consent_config_writer;
SELECT app_private.configure_management_follow_up_consent_opt_in_v1(
  '6c901000-0000-4000-8000-000000000001'::uuid,
  '6c903000-0000-4000-8000-000000000001'::uuid,
  'follow_up_consent_ratio@1',
  '6c90a000-0000-4000-8000-000000000001'::uuid,
  0,
  true
);
RESET ROLE;

CREATE TEMP TABLE fixture_0169_consent_rows (
  contact_id text PRIMARY KEY,
  app_user_id uuid NOT NULL,
  occurred_at_utc timestamptz NOT NULL,
  first_submitted_at_utc timestamptz NOT NULL,
  promotion_target_id uuid NOT NULL UNIQUE,
  follow_up_consent text NOT NULL
) ON COMMIT DROP;

INSERT INTO app_data.promotion_targets (
  promotion_target_id, workspace_id, target_type, display_name, phone, email,
  created_by_app_user_id
)
SELECT target_id,
       '6c902000-0000-4000-8000-000000000001'::uuid,
       'person',
       'Synthetic Vostok consent target ' || target_number,
       NULL,
       NULL,
       '6c901000-0000-4000-8000-000000000001'::uuid
FROM (
  SELECT target_number,
         format('6c90b000-0000-4000-8000-%s', lpad(target_number::text, 12, '0'))::uuid AS target_id
  FROM generate_series(1, 41) AS target_number
) AS targets;

INSERT INTO fixture_0169_consent_rows (
  contact_id, app_user_id, occurred_at_utc, first_submitted_at_utc,
  promotion_target_id, follow_up_consent
)
SELECT format('vostok-%s-%s-%s', period_row.period_key, consent_row.consent_state, series_row),
       CASE (series_row - 1) % 3
         WHEN 0 THEN '6c901000-0000-4000-8000-000000000002'::uuid
         WHEN 1 THEN '6c901000-0000-4000-8000-000000000003'::uuid
         ELSE '6c901000-0000-4000-8000-000000000004'::uuid
       END,
       CASE period_row.period_key
         WHEN 'previous' THEN '2023-12-05 12:00:00+00'::timestamptz
         ELSE '2023-12-12 12:00:00+00'::timestamptz
       END,
       '2023-12-01 12:00:00+00'::timestamptz,
       format('6c90b000-0000-4000-8000-%s', lpad((
         CASE period_row.period_key WHEN 'previous' THEN 0 ELSE 20 END
         + CASE consent_row.consent_state WHEN 'yes' THEN 0 ELSE 10 END
         + series_row
       )::text, 12, '0'))::uuid,
       consent_row.consent_state
FROM (VALUES ('previous'::text), ('current'::text)) AS period_row(period_key)
CROSS JOIN (VALUES ('yes'::text), ('no'::text)) AS consent_row(consent_state)
CROSS JOIN generate_series(1, 10) AS series_row;

INSERT INTO fixture_0169_consent_rows (
  contact_id, app_user_id, occurred_at_utc, first_submitted_at_utc,
  promotion_target_id, follow_up_consent
) VALUES (
  'vostok-second-midnight-new-week-yes',
  '6c901000-0000-4000-8000-000000000002'::uuid,
  '2023-12-17 17:00:00+00'::timestamptz,
  '2023-12-17 17:01:00+00'::timestamptz,
  '6c90b000-0000-4000-8000-000000000041'::uuid,
  'yes'
);

INSERT INTO app_data.contacts (
  contact_id, app_user_id, workspace_id, project_id, questionnaire_version_id,
  occurred_at_utc, occurred_time_zone, first_submitted_at_utc, channel,
  location_kind, reach_count, interest_level, current_revision, lifecycle_status
)
SELECT contact_id,
       app_user_id,
       '6c902000-0000-4000-8000-000000000001'::uuid,
       '6c903000-0000-4000-8000-000000000001'::uuid,
       '6c904000-0000-4000-8000-000000000001'::uuid,
       occurred_at_utc,
       'Antarctica/Vostok',
       first_submitted_at_utc,
       'video_call',
       'not_applicable',
       1,
       2,
       1,
       'active'
FROM fixture_0169_consent_rows;

INSERT INTO app_data.contact_revisions (
  contact_id, revision_number, revised_by_app_user_id, revision_kind, reason, snapshot
)
SELECT contact_id, 1, app_user_id, 'submitted', NULL, '{}'::jsonb
FROM fixture_0169_consent_rows;

INSERT INTO app_data.contact_target_links (
  contact_id, revision_number, promotion_target_id, response_level,
  follow_up_consent, institution_representative_confirmed, confirmed_project_entry
)
SELECT contact_id, 1, promotion_target_id, NULL, follow_up_consent, false, true
FROM fixture_0169_consent_rows;

\if :legacy_consent_week
CREATE FUNCTION pg_temp.vostok_consent_report(cutoff_utc timestamptz)
RETURNS jsonb
LANGUAGE sql
AS $function$
  SELECT app_private.execute_management_follow_up_consent_ratio_report_v1(
    '6c901000-0000-4000-8000-000000000001'::uuid,
    '6c903000-0000-4000-8000-000000000001'::uuid,
    'Antarctica/Vostok',
    cutoff_utc
  )
$function$;
\else
CREATE FUNCTION pg_temp.vostok_consent_report(cutoff_utc timestamptz)
RETURNS jsonb
LANGUAGE sql
AS $function$
  SELECT app_private.execute_management_follow_up_consent_ratio_report_v2(
    '6c901000-0000-4000-8000-000000000001'::uuid,
    '6c903000-0000-4000-8000-000000000001'::uuid,
    cutoff_utc
  )
$function$;
\endif

SET LOCAL ROLE tongxingzhe_management_follow_up_consent_ratio_reader;
DO $fixture$
DECLARE
  expected_case record;
  result_row record;
  candidate jsonb;
  call_succeeded boolean;
  failures text[] := ARRAY[]::text[];
  observed_counts text;
BEGIN
  FOR expected_case IN SELECT * FROM (VALUES
    ('first-fold'::text, '2023-12-17 17:30:00+00'::timestamptz),
    ('second-fold'::text, '2023-12-17 19:30:00+00'::timestamptz)
  ) AS cases(case_name, cutoff_utc) LOOP
    candidate := NULL;
    call_succeeded := false;
    BEGIN
      candidate := pg_temp.vostok_consent_report(expected_case.cutoff_utc);
      call_succeeded := true;
    EXCEPTION WHEN OTHERS THEN
      failures := array_append(failures,
        expected_case.case_name || ' cutoff was rejected: ' || SQLERRM);
    END;

    IF call_succeeded AND candidate IS NULL THEN
      failures := array_append(failures,
        expected_case.case_name || ' cutoff returned no candidate');
    ELSIF call_succeeded THEN
      IF candidate #>> '{periods,previous_period,start_utc}' IS DISTINCT FROM '2023-12-03T17:00:00.000Z'
        OR candidate #>> '{periods,previous_period,until_utc}' IS DISTINCT FROM '2023-12-10T17:00:00.000Z'
        OR candidate #>> '{periods,current_period,start_utc}' IS DISTINCT FROM '2023-12-10T17:00:00.000Z'
        OR candidate #>> '{periods,current_period,until_utc}' IS DISTINCT FROM '2023-12-17T17:00:00.000Z'
      THEN
        failures := array_append(failures,
          expected_case.case_name || ' periods were incorrect: ' || coalesce((candidate->'periods')::text, 'missing'));
      END IF;

      IF candidate->>'status' IS DISTINCT FROM 'completed'
        OR candidate #>> '{period_results,0,period_key}' IS DISTINCT FROM 'previous'
        OR candidate #>> '{period_results,1,period_key}' IS DISTINCT FROM 'current'
        OR jsonb_array_length(candidate->'period_results') IS DISTINCT FROM 2
      THEN
        failures := array_append(failures,
          expected_case.case_name || ' report did not include both completed periods');
        CONTINUE;
      END IF;

      FOR result_row IN SELECT result
        FROM jsonb_array_elements(candidate->'period_results') AS item(result)
      LOOP
        observed_counts := coalesce(result_row.result->'ratio'->>'yes_count', 'missing') || '/'
          || coalesce(result_row.result->'ratio'->>'no_count', 'missing') || ' ('
          || coalesce(result_row.result->'ratio'->>'denominator', 'missing') || ')';
        IF result_row.result->'ratio'->>'yes_count' IS DISTINCT FROM '10'
          OR result_row.result->'ratio'->>'no_count' IS DISTINCT FROM '10'
          OR result_row.result->'ratio'->>'denominator' IS DISTINCT FROM '20'
        THEN
          failures := array_append(failures,
            expected_case.case_name || ' ' || coalesce(result_row.result->>'period_key', 'unknown')
              || ' consent counts expected 10/10 (20), got ' || observed_counts);
        END IF;
      END LOOP;
    END IF;
  END LOOP;

  IF cardinality(failures) > 0 THEN
    RAISE EXCEPTION 'Vostok consent report regression: %', array_to_string(failures, '; ');
  END IF;
END
$fixture$;

\if :legacy_consent_week
\else
DO $versioned_definition$
DECLARE
  candidate jsonb := pg_temp.vostok_consent_report('2023-12-17 19:30:00+00');
BEGIN
  IF candidate->>'report_version' IS DISTINCT FROM '2'
    OR candidate->>'query_fingerprint' IS DISTINCT FROM
      'management-report:contact_target_follow_up_consent_ratio_two_periods:v2'
    OR candidate->>'reporting_time_zone_version_number' IS DISTINCT FROM '1'
    OR candidate #>> '{periods,period_boundary_id}' IS DISTINCT FROM 'iso_week_monday_v2'
    OR candidate #>> '{periods,reporting_time_zone}' IS DISTINCT FROM 'Antarctica/Vostok'
  THEN
    RAISE EXCEPTION 'version 2 consent report definition or time-zone lineage is incorrect: %', candidate;
  END IF;
END
$versioned_definition$;
\endif

RESET ROLE;
\if :legacy_consent_week
\else
\set author_project 6c903000-0000-4000-8000-000000000001
CREATE TEMP VIEW author_report AS SELECT pg_temp.vostok_consent_report('2023-12-17 19:30Z'::timestamptz) AS report;
\ir shared/organization_report_author_equivalence.sql
\endif

ROLLBACK;

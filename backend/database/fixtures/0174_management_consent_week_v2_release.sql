-- Synthetic rollback fixture for the consent calendar v2 release.
-- Use the standard 0164 organization seed and opt-in workflow, then preserve
-- the pre-existing v1 trusted release while exercising an independent v2 log.
\set ON_ERROR_STOP on
\set fixture_0164_definitions_only true
\ir 0164_management_report_frozen_periods.sql
\unset fixture_0164_definitions_only

BEGIN;
SET LOCAL TIME ZONE 'UTC';

CREATE TEMP TABLE fixture_0174_context AS
SELECT pg_temp.fixture_0164_seed('consent-week-v2-release') AS context;
GRANT SELECT ON fixture_0174_context
  TO tongxingzhe_management_follow_up_consent_config_writer;

INSERT INTO app_data.app_users (app_user_id, status)
VALUES
  ('a1740000-0000-4000-8000-000000000002'::uuid, 'active'),
  ('a1740000-0000-4000-8000-000000000003'::uuid, 'active');

-- The standard seed enables opt-in at version 1. Disable it using the ordinary
-- writer procedure so the first trusted v2 attempt exercises the real gate.
SET LOCAL ROLE tongxingzhe_management_follow_up_consent_config_writer;
SELECT app_private.configure_management_follow_up_consent_opt_in_v1(
  (context->>'actor')::uuid,
  (context->>'project')::uuid,
  'follow_up_consent_ratio@1',
  gen_random_uuid(),
  1,
  false
)
FROM fixture_0174_context;
RESET ROLE;

DO $not_enabled$
DECLARE
  context jsonb;
  actor_id uuid;
  v_project_id uuid;
  request_id uuid := 'a1741000-0000-4000-8000-000000000001'::uuid;
  receipt jsonb;
  replay jsonb;
BEGIN
  SELECT fixture.context INTO STRICT context FROM fixture_0174_context AS fixture;
  actor_id := (context->>'actor')::uuid;
  v_project_id := (context->>'project')::uuid;
  receipt := app_private.release_management_consent_week_v2(
    request_id, actor_id, v_project_id
  );
  IF receipt->>'result_status' IS DISTINCT FROM 'blocked'
    OR receipt->'reason_codes' IS DISTINCT FROM jsonb_build_array('release_opt_in_not_enabled')
    OR receipt->>'released_snapshot_id' IS NOT NULL
    OR receipt->>'compared_snapshot_id' IS NOT NULL
    OR receipt ? 'protected_report'
    OR receipt ? 'period_results'
    OR NOT EXISTS (
      SELECT 1
      FROM app_private.management_consent_week_v2_releases AS release_row
      WHERE release_row.release_request_id = request_id
        AND release_row.project_id = v_project_id
        AND release_row.snapshot_id IS NULL
        AND release_row.prior_snapshot_id IS NULL
        AND release_row.protected_report IS NULL
        AND release_row.result_status = 'blocked'
        AND release_row.result_document = receipt
    )
    OR EXISTS (
      SELECT 1 FROM app_private.management_consent_week_v2_releases AS release_row
      WHERE release_row.project_id = v_project_id AND release_row.snapshot_id IS NOT NULL
    )
    OR EXISTS (
      SELECT 1 FROM app_private.management_report_snapshots AS snapshot_row
      WHERE snapshot_row.project_id = v_project_id
        AND snapshot_row.release_lineage_id =
          'management-follow-up-consent-ratio-report:contact_target_follow_up_consent_ratio_two_periods'
    )
  THEN
    RAISE EXCEPTION 'consent v2 opt-in gate did not fail closed: %', receipt;
  END IF;
END
$not_enabled$;

CREATE TEMP TABLE fixture_0174_source_rows (
  contact_id text PRIMARY KEY,
  app_user_id uuid NOT NULL,
  occurred_at_utc timestamptz NOT NULL,
  promotion_target_id uuid NOT NULL UNIQUE,
  follow_up_consent text NOT NULL
) ON COMMIT DROP;

CREATE TEMP TABLE fixture_0174_periods AS
SELECT app_private.resolve_management_report_periods_v2(
  context->>'zone', clock_timestamp()
) AS periods
FROM fixture_0174_context;

INSERT INTO app_data.promotion_targets (
  promotion_target_id, workspace_id, target_type, display_name,
  phone, email, created_by_app_user_id
)
SELECT format('a1748000-0000-4000-8000-%s', lpad(n::text, 12, '0'))::uuid,
       (context->>'workspace')::uuid,
       'person', 'Synthetic 0174 target ' || n, NULL, NULL,
       (context->>'actor')::uuid
FROM fixture_0174_context AS seed
CROSS JOIN generate_series(1, 40) AS n;

INSERT INTO fixture_0174_source_rows (
  contact_id, app_user_id, occurred_at_utc, promotion_target_id, follow_up_consent
)
SELECT format('fixture-0174-%s-%s-%s', period_row.period_key, state.consent_state, n),
       CASE (n - 1) % 3
         WHEN 0 THEN (context->>'actor')::uuid
         WHEN 1 THEN 'a1740000-0000-4000-8000-000000000002'::uuid
         ELSE 'a1740000-0000-4000-8000-000000000003'::uuid
       END,
       (period_row.period->>'start_utc')::timestamptz + interval '1 day'
         + (state.sort_order * 20 + n) * interval '1 minute',
       format('a1748000-0000-4000-8000-%s',
         lpad(((period_row.period_order * 20 + state.sort_order * 10 + n)::integer)::text, 12, '0'))::uuid,
       state.consent_state
FROM fixture_0174_context AS seed
CROSS JOIN fixture_0174_periods AS calendar
CROSS JOIN LATERAL (VALUES
  ('previous'::text, 0, calendar.periods->'previous_period'),
  ('current'::text, 1, calendar.periods->'current_period')
) AS period_row(period_key, period_order, period)
CROSS JOIN (VALUES ('yes'::text, 0), ('no'::text, 1)) AS state(consent_state, sort_order)
CROSS JOIN generate_series(1, 10) AS n;

INSERT INTO app_data.contacts (
  contact_id, app_user_id, workspace_id, project_id, questionnaire_version_id,
  occurred_at_utc, occurred_time_zone, first_submitted_at_utc, channel,
  location_kind, reach_count, interest_level, current_revision, lifecycle_status
)
SELECT source.contact_id, source.app_user_id,
       (context->>'workspace')::uuid, (context->>'project')::uuid,
       questionnaire.questionnaire_version_id,
       source.occurred_at_utc, context->>'zone', source.occurred_at_utc,
       'video_call', 'not_applicable', 1, 2, 1, 'active'
FROM fixture_0174_source_rows AS source
CROSS JOIN fixture_0174_context AS seed
CROSS JOIN LATERAL (
  SELECT questionnaire_version_id
  FROM app_data.questionnaire_versions
  WHERE project_id = (seed.context->>'project')::uuid AND is_current
) AS questionnaire;

INSERT INTO app_data.contact_revisions (
  contact_id, revision_number, revised_by_app_user_id, revision_kind, reason, snapshot
)
SELECT contact_id, 1, app_user_id, 'submitted', NULL, '{}'::jsonb
FROM fixture_0174_source_rows;

INSERT INTO app_data.contact_target_links (
  contact_id, revision_number, promotion_target_id, response_level,
  follow_up_consent, institution_representative_confirmed, confirmed_project_entry
)
SELECT source.contact_id, 1, source.promotion_target_id, NULL,
       source.follow_up_consent, false, true
FROM fixture_0174_source_rows AS source;

INSERT INTO app_data.change_feed (
  app_user_id, workspace_id, project_id, aggregate_id, revision_number, change_type
)
SELECT (context->>'actor')::uuid,
       (context->>'workspace')::uuid,
       (context->>'project')::uuid,
       'fixture-0174-consent-source', 1, 'contact.submitted'
FROM fixture_0174_context AS seed;

SET LOCAL ROLE tongxingzhe_management_follow_up_consent_config_writer;
SELECT app_private.configure_management_follow_up_consent_opt_in_v1(
  (context->>'actor')::uuid,
  (context->>'project')::uuid,
  'follow_up_consent_ratio@1',
  gen_random_uuid(),
  2,
  true
)
FROM fixture_0174_context;
RESET ROLE;

DO $release_v2$
DECLARE
  context jsonb;
  actor_id uuid;
  v_project_id uuid;
  blocked_request_id uuid := 'a1741000-0000-4000-8000-000000000001'::uuid;
  v1_request_id uuid := 'a1741000-0000-4000-8000-000000000002'::uuid;
  v2_request_id uuid := 'a1741000-0000-4000-8000-000000000003'::uuid;
  v2_next_request_id uuid := 'a1741000-0000-4000-8000-000000000004'::uuid;
  blocked_receipt jsonb;
  blocked_replay jsonb;
  v1_receipt jsonb;
  v1_replay jsonb;
  v1_detail jsonb;
  v1_snapshot_id uuid;
  v1_report jsonb;
  v2_baseline jsonb;
  v2_baseline_replay jsonb;
  v2_next jsonb;
  v2_next_replay jsonb;
  v2_snapshot_id uuid;
  v2_next_snapshot_id uuid;
  change_sequence_value bigint;
  snapshot_count bigint;
BEGIN
  SELECT fixture.context INTO STRICT context FROM fixture_0174_context AS fixture;
  actor_id := (context->>'actor')::uuid;
  v_project_id := (context->>'project')::uuid;

  -- Enabling consent must not rewrite or retry the exact blocked request.
  blocked_receipt := app_private.release_management_consent_week_v2(
    blocked_request_id, actor_id, v_project_id
  );
  blocked_replay := app_private.release_management_consent_week_v2(
    blocked_request_id, actor_id, v_project_id
  );
  IF blocked_replay IS DISTINCT FROM blocked_receipt
    OR blocked_receipt->>'result_status' IS DISTINCT FROM 'blocked'
    OR blocked_receipt->'reason_codes' IS DISTINCT FROM jsonb_build_array('release_opt_in_not_enabled')
    OR blocked_receipt->>'released_snapshot_id' IS NOT NULL
  THEN
    RAISE EXCEPTION 'consent v2 blocked-request replay changed after opt-in was enabled: %', blocked_replay;
  END IF;

  v1_receipt := app_private.release_management_follow_up_consent_ratio_report_snapshot_v1(
    v1_request_id, actor_id, v_project_id,
    'contact_target_follow_up_consent_ratio_two_periods', 1
  );
  IF v1_receipt->>'result_status' IS DISTINCT FROM 'approved_baseline'
    OR v1_receipt->>'released_snapshot_id' IS NULL
    OR v1_receipt ? 'protected_report'
    OR v1_receipt ? 'period_results'
  THEN
    RAISE EXCEPTION 'legacy trusted consent v1 publication was not approved: %', v1_receipt;
  END IF;
  v1_snapshot_id := (v1_receipt->>'released_snapshot_id')::uuid;
  SELECT protected_report INTO STRICT v1_report
  FROM app_private.management_report_snapshots AS snapshot_row
  WHERE snapshot_row.snapshot_id = v1_snapshot_id
    AND snapshot_row.project_id = v_project_id
    AND snapshot_row.report_version = 1;
  v1_detail := app_private.read_authorized_management_follow_up_consent_report_snapshot_v1(
    actor_id, v_project_id, v1_snapshot_id
  );
  IF v1_detail->>'result_status' IS DISTINCT FROM 'completed'
    OR v1_detail->'protected_report' IS DISTINCT FROM v1_report
  THEN
    RAISE EXCEPTION 'legacy consent v1 detail differs from its protected snapshot';
  END IF;

  SELECT max(change_sequence) INTO STRICT change_sequence_value
  FROM app_data.change_feed WHERE project_id = v_project_id;
  SELECT count(*) INTO snapshot_count
  FROM app_private.management_report_snapshots
  WHERE project_id = v_project_id;
  v2_baseline := app_private.release_management_consent_week_v2(
    v2_request_id, actor_id, v_project_id
  );
  IF v2_baseline->>'result_status' IS DISTINCT FROM 'approved_baseline'
    OR v2_baseline->>'report_version' IS DISTINCT FROM '2'
    OR v2_baseline->>'released_snapshot_id' IS NULL
    OR v2_baseline->>'compared_snapshot_id' IS NOT NULL
    OR v2_baseline->'source_change_sequence' IS DISTINCT FROM to_jsonb(change_sequence_value)
    OR v2_baseline->>'shared_period_count' IS DISTINCT FROM '0'
    OR v2_baseline->>'assessed_cell_count' IS DISTINCT FROM '0'
    OR v2_baseline ? 'protected_report'
    OR v2_baseline ? 'period_results'
  THEN
    RAISE EXCEPTION 'consent v2 baseline receipt is invalid: %', v2_baseline;
  END IF;
  v2_snapshot_id := (v2_baseline->>'released_snapshot_id')::uuid;
  IF NOT EXISTS (
    SELECT 1 FROM app_private.management_consent_week_v2_releases AS release_row
    WHERE release_row.release_request_id = v2_request_id
      AND release_row.project_id = v_project_id
      AND release_row.snapshot_id = v2_snapshot_id
      AND release_row.prior_snapshot_id IS NULL
      AND release_row.result_status = 'approved_baseline'
      AND release_row.result_document = v2_baseline
      AND release_row.source_change_sequence = change_sequence_value
      AND release_row.protected_report->>'report_version' = '2'
      AND release_row.protected_report #>> '{periods,period_boundary_id}' = 'iso_week_monday_v2'
      AND jsonb_array_length(release_row.protected_report->'period_results') = 2
      AND NOT EXISTS (
        SELECT 1
        FROM jsonb_array_elements(release_row.protected_report->'period_results') AS period_row(result)
        WHERE period_row.result #>> '{ratio,yes_count}' IS DISTINCT FROM '10'
          OR period_row.result #>> '{ratio,no_count}' IS DISTINCT FROM '10'
          OR period_row.result #>> '{ratio,denominator}' IS DISTINCT FROM '20'
      )
  ) THEN
    RAISE EXCEPTION 'consent v2 baseline did not persist a private week report';
  END IF;
  v2_baseline_replay := app_private.release_management_consent_week_v2(
    v2_request_id, actor_id, v_project_id
  );
  IF v2_baseline_replay IS DISTINCT FROM v2_baseline
    OR (SELECT count(*) FROM app_private.management_report_snapshots
        WHERE project_id = v_project_id) <> snapshot_count
  THEN
    RAISE EXCEPTION 'consent v2 baseline replay changed receipt or legacy snapshot history';
  END IF;

  PERFORM pg_sleep(0.01);
  v2_next := app_private.release_management_consent_week_v2(
    v2_next_request_id, actor_id, v_project_id
  );
  IF v2_next->>'result_status' IS DISTINCT FROM 'approved'
    OR v2_next->>'report_version' IS DISTINCT FROM '2'
    OR v2_next->>'compared_snapshot_id' IS DISTINCT FROM v2_snapshot_id::text
    OR v2_next->>'released_snapshot_id' IS NULL
    OR v2_next->'source_change_sequence' IS DISTINCT FROM v2_baseline->'source_change_sequence'
    OR v2_next->>'shared_period_count' IS DISTINCT FROM '2'
    OR v2_next->>'assessed_cell_count' IS DISTINCT FROM '8'
    OR v2_next ? 'protected_report'
    OR v2_next ? 'period_results'
  THEN
    RAISE EXCEPTION 'unchanged consent v2 report did not receive approval: %', v2_next;
  END IF;
  v2_next_snapshot_id := (v2_next->>'released_snapshot_id')::uuid;
  IF NOT EXISTS (
    SELECT 1
    FROM app_private.management_consent_week_v2_releases AS later
    JOIN app_private.management_consent_week_v2_releases AS earlier
      ON earlier.release_request_id = v2_request_id
    WHERE later.release_request_id = v2_next_request_id
      AND later.snapshot_id = v2_next_snapshot_id
      AND later.prior_snapshot_id = v2_snapshot_id
      AND later.result_status = 'approved'
      AND later.result_document = v2_next
      AND later.protected_report->'period_results' = earlier.protected_report->'period_results'
      AND later.protected_report #>> '{periods,period_boundary_id}' =
        earlier.protected_report #>> '{periods,period_boundary_id}'
      AND later.protected_report #>> '{periods,previous_period,start_utc}' =
        earlier.protected_report #>> '{periods,previous_period,start_utc}'
      AND later.protected_report #>> '{periods,previous_period,until_utc}' =
        earlier.protected_report #>> '{periods,previous_period,until_utc}'
      AND later.protected_report #>> '{periods,current_period,start_utc}' =
        earlier.protected_report #>> '{periods,current_period,start_utc}'
      AND later.protected_report #>> '{periods,current_period,until_utc}' =
        earlier.protected_report #>> '{periods,current_period,until_utc}'
  ) THEN
    RAISE EXCEPTION 'unchanged consent v2 successor changed its source period grid';
  END IF;
  v2_next_replay := app_private.release_management_consent_week_v2(
    v2_next_request_id, actor_id, v_project_id
  );
  IF v2_next_replay IS DISTINCT FROM v2_next THEN
    RAISE EXCEPTION 'consent v2 successor replay changed its receipt';
  END IF;

  v1_replay := app_private.release_management_follow_up_consent_ratio_report_snapshot_v1(
    v1_request_id, actor_id, v_project_id,
    'contact_target_follow_up_consent_ratio_two_periods', 1
  );
  v1_detail := app_private.read_authorized_management_follow_up_consent_report_snapshot_v1(
    actor_id, v_project_id, v1_snapshot_id
  );
  IF v1_replay IS DISTINCT FROM v1_receipt
    OR v1_detail->>'result_status' IS DISTINCT FROM 'completed'
    OR v1_detail->'protected_report' IS DISTINCT FROM v1_report
    OR NOT EXISTS (
      SELECT 1 FROM app_private.management_report_snapshots AS snapshot_row
      WHERE snapshot_row.snapshot_id = v1_snapshot_id
        AND snapshot_row.project_id = v_project_id
        AND snapshot_row.report_version = 1
        AND snapshot_row.protected_report = v1_report
    )
    OR NOT EXISTS (
      SELECT 1 FROM app_private.management_follow_up_consent_report_release_attempts AS attempt
      WHERE attempt.release_request_id = v1_request_id
        AND attempt.released_snapshot_id = v1_snapshot_id
        AND attempt.result_document = v1_receipt
    )
  THEN
    RAISE EXCEPTION 'legacy consent v1 snapshot, detail, or receipt changed after v2 release';
  END IF;
END
$release_v2$;

SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;

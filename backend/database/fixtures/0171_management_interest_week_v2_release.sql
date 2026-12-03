\set ON_ERROR_STOP on
\set fixture_0164_definitions_only true
\ir 0164_management_report_frozen_periods.sql
\unset fixture_0164_definitions_only

BEGIN;
SET LOCAL TIME ZONE 'UTC';

DO $release_v2$
DECLARE
  context jsonb;
  v_actor_id uuid;
  v_project_id uuid;
  v1_request_id uuid := gen_random_uuid();
  v1_baseline jsonb;
  v1_replay jsonb;
  v1_snapshot_id uuid;
  v2_request_id uuid := gen_random_uuid();
  v2_next_request_id uuid := gen_random_uuid();
  v2_blocked_request_id uuid := gen_random_uuid();
  v2_baseline jsonb;
  v2_replay jsonb;
  v2_next jsonb;
  v2_watermark_blocked jsonb;
  v2_blocked jsonb;
  v2_blocked_replay jsonb;
  v2_snapshot_id uuid;
  v2_next_snapshot_id uuid;
  v2_release_count bigint;
  initial_source_sequence bigint;
  changed_period_contact_at_utc timestamptz;
BEGIN
  context := pg_temp.fixture_0164_seed('interest-week-v2-release');
  v_actor_id := (context->>'actor')::uuid;
  v_project_id := (context->>'project')::uuid;

  INSERT INTO app_data.change_feed (
    app_user_id, workspace_id, project_id, aggregate_id, revision_number, change_type
  ) VALUES (
    v_actor_id,
    (context->>'workspace')::uuid,
    v_project_id,
    'interest-week-v2-initial-source',
    1,
    'contact.submitted'
  ) RETURNING change_sequence INTO initial_source_sequence;

  v1_baseline := app_private.release_management_interest_report_snapshot_v1(
    v1_request_id,
    v_actor_id,
    v_project_id,
    'contact_sessions_by_interest_level_two_periods',
    1
  );
  IF v1_baseline->>'result_status' IS DISTINCT FROM 'approved_baseline'
    OR v1_baseline->>'report_version' IS DISTINCT FROM '1'
    OR v1_baseline->>'released_snapshot_id' IS NULL
  THEN
    RAISE EXCEPTION 'legacy interest snapshot was not approved first: %', v1_baseline;
  END IF;
  v1_snapshot_id := (v1_baseline->>'released_snapshot_id')::uuid;
  IF NOT EXISTS (
    SELECT 1
    FROM app_private.management_report_snapshots AS snapshot_row
    WHERE snapshot_row.snapshot_id = v1_snapshot_id
      AND snapshot_row.project_id = v_project_id
      AND snapshot_row.report_version = 1
      AND snapshot_row.protected_report->>'report_version' = '1'
  ) THEN
    RAISE EXCEPTION 'legacy v1 interest snapshot is missing before v2 release';
  END IF;

  v2_baseline := app_private.release_management_interest_week_v2(
    v2_request_id, v_actor_id, v_project_id
  );
  IF v2_baseline->>'result_status' IS DISTINCT FROM 'approved_baseline'
    OR v2_baseline->>'report_version' IS DISTINCT FROM '2'
    OR v2_baseline->>'compared_snapshot_id' IS NOT NULL
    OR v2_baseline->>'released_snapshot_id' IS NULL
    OR v2_baseline->'source_change_sequence' IS DISTINCT FROM to_jsonb(initial_source_sequence)
    OR v2_baseline->>'shared_period_count' IS NULL
    OR v2_baseline->>'assessed_cell_count' IS NULL
  THEN
    RAISE EXCEPTION 'interest v2 did not create an independent baseline: %', v2_baseline;
  END IF;
  v2_snapshot_id := (v2_baseline->>'released_snapshot_id')::uuid;

  IF v2_snapshot_id = v1_snapshot_id
    OR NOT EXISTS (
      SELECT 1
      FROM app_private.management_interest_week_v2_releases AS release_row
      WHERE release_row.release_request_id = v2_request_id
        AND release_row.project_id = v_project_id
        AND release_row.requested_by_app_user_id = v_actor_id
        AND release_row.protected_report->>'report_version' = '2'
        AND release_row.snapshot_id = v2_snapshot_id
        AND release_row.prior_snapshot_id IS NULL
        AND release_row.result_status = 'approved_baseline'
        AND release_row.result_document = v2_baseline
        AND release_row.source_change_sequence = initial_source_sequence
    )
  THEN
    RAISE EXCEPTION 'interest v2 baseline did not persist its independent report and watermark';
  END IF;

  SELECT count(*) INTO v2_release_count
  FROM app_private.management_interest_week_v2_releases
  WHERE project_id = v_project_id;
  v2_replay := app_private.release_management_interest_week_v2(
    v2_request_id, v_actor_id, v_project_id
  );
  IF v2_replay IS DISTINCT FROM v2_baseline
    OR (SELECT count(*) FROM app_private.management_interest_week_v2_releases
        WHERE project_id = v_project_id) <> v2_release_count
  THEN
    RAISE EXCEPTION 'interest v2 exact replay changed its receipt or release history';
  END IF;

  v2_next := app_private.release_management_interest_week_v2(
    v2_next_request_id, v_actor_id, v_project_id
  );
  IF v2_next->>'result_status' IS DISTINCT FROM 'approved'
    OR v2_next->>'report_version' IS DISTINCT FROM '2'
    OR v2_next->>'compared_snapshot_id' IS DISTINCT FROM v2_snapshot_id::text
    OR v2_next->>'released_snapshot_id' IS NULL
    OR v2_next->>'shared_period_count' IS DISTINCT FROM '2'
    OR v2_next->>'assessed_cell_count' IS DISTINCT FROM '10'
  THEN
    RAISE EXCEPTION 'unchanged interest v2 report did not receive the two-week approval: %', v2_next;
  END IF;
  v2_next_snapshot_id := (v2_next->>'released_snapshot_id')::uuid;

  -- A synthetic loss of the source watermark must preserve the approved head.
  DELETE FROM app_data.change_feed WHERE change_sequence = initial_source_sequence;
  v2_watermark_blocked := app_private.release_management_interest_week_v2(
    gen_random_uuid(), v_actor_id, v_project_id
  );
  IF v2_watermark_blocked->>'result_status' IS DISTINCT FROM 'blocked'
    OR v2_watermark_blocked->'reason_codes' IS DISTINCT FROM jsonb_build_array('release_source_watermark_regressed')
    OR v2_watermark_blocked->>'compared_snapshot_id' IS DISTINCT FROM v2_next_snapshot_id::text
    OR v2_watermark_blocked->>'released_snapshot_id' IS NOT NULL
  THEN
    RAISE EXCEPTION 'a regressed interest source watermark changed the approved head: %', v2_watermark_blocked;
  END IF;

  INSERT INTO app_data.app_users (app_user_id, status)
  VALUES
    ('a4710000-0000-4000-8000-000000000002'::uuid, 'active'),
    ('a4710000-0000-4000-8000-000000000003'::uuid, 'active');
  changed_period_contact_at_utc := (
    (date_trunc('week', transaction_timestamp() AT TIME ZONE (context->>'zone'))::date
      - 6)::timestamp AT TIME ZONE (context->>'zone')
  );
  INSERT INTO app_data.contacts (
    contact_id, app_user_id, workspace_id, project_id, questionnaire_version_id,
    occurred_at_utc, occurred_time_zone, first_submitted_at_utc, channel,
    location_kind, reach_count, interest_level
  )
  SELECT
    'interest-week-v2-count-change-' || interest_level || '-' || series_row::text,
    CASE
      WHEN series_row <= 4 THEN v_actor_id
      WHEN series_row <= 7 THEN 'a4710000-0000-4000-8000-000000000002'::uuid
      ELSE 'a4710000-0000-4000-8000-000000000003'::uuid
    END,
    (context->>'workspace')::uuid,
    v_project_id,
    questionnaire.questionnaire_version_id,
    changed_period_contact_at_utc
      + (interest_level * 10 + series_row) * interval '1 minute',
    context->>'zone',
    transaction_timestamp(),
    'voice_call',
    'not_applicable',
    1,
    interest_level
  FROM generate_series(0, 4) AS interest_level
  CROSS JOIN generate_series(1, 10) AS series_row
  CROSS JOIN LATERAL (
    SELECT questionnaire_version_id
    FROM app_data.questionnaire_versions
    WHERE project_id = v_project_id AND version_number = 1
  ) AS questionnaire;

  INSERT INTO app_data.change_feed (
    app_user_id, workspace_id, project_id, aggregate_id, revision_number, change_type
  ) VALUES (
    v_actor_id,
    (context->>'workspace')::uuid,
    v_project_id,
    'interest-week-v2-count-change',
    1,
    'contact.submitted'
  );

  SELECT count(*) INTO v2_release_count
  FROM app_private.management_interest_week_v2_releases
  WHERE project_id = v_project_id;
  v2_blocked := app_private.release_management_interest_week_v2(
    v2_blocked_request_id, v_actor_id, v_project_id
  );
  IF v2_blocked->>'result_status' IS DISTINCT FROM 'blocked'
    OR v2_blocked->>'report_version' IS DISTINCT FROM '2'
    OR v2_blocked->>'compared_snapshot_id' IS DISTINCT FROM v2_next_snapshot_id::text
    OR v2_blocked->>'released_snapshot_id' IS NOT NULL
    OR (v2_blocked->>'source_change_sequence')::bigint <= initial_source_sequence
    OR v2_blocked->>'shared_period_count' IS DISTINCT FROM '2'
    OR v2_blocked->>'assessed_cell_count' IS DISTINCT FROM '10'
    OR v2_blocked->'reason_codes' <> jsonb_build_array('shared_cell_privacy_status_changed')
    OR NOT EXISTS (
      SELECT 1
      FROM app_private.management_interest_week_v2_releases AS release_row
      WHERE release_row.release_request_id = v2_blocked_request_id
        AND release_row.snapshot_id IS NULL
        AND release_row.prior_snapshot_id = v2_next_snapshot_id
        AND release_row.protected_report IS NULL
        AND release_row.result_status = 'blocked'
        AND release_row.result_document = v2_blocked
        AND release_row.source_change_sequence =
          (v2_blocked->>'source_change_sequence')::bigint
    )
    OR (SELECT count(*) FROM app_private.management_interest_week_v2_releases
        WHERE project_id = v_project_id AND snapshot_id IS NOT NULL) <> 2
  THEN
    RAISE EXCEPTION 'changed protected interest cells did not block without a snapshot: %', v2_blocked;
  END IF;

  v2_blocked_replay := app_private.release_management_interest_week_v2(
    v2_blocked_request_id, v_actor_id, v_project_id
  );
  IF v2_blocked_replay IS DISTINCT FROM v2_blocked
    OR (SELECT count(*) FROM app_private.management_interest_week_v2_releases
        WHERE project_id = v_project_id) <> v2_release_count + 1
    OR (SELECT count(*) FROM app_private.management_interest_week_v2_releases
        WHERE project_id = v_project_id AND snapshot_id IS NOT NULL) <> 2
  THEN
    RAISE EXCEPTION 'blocked interest v2 replay changed receipt or created a snapshot';
  END IF;

  v1_replay := app_private.release_management_interest_report_snapshot_v1(
    v1_request_id,
    v_actor_id,
    v_project_id,
    'contact_sessions_by_interest_level_two_periods',
    1
  );
  IF v1_replay IS DISTINCT FROM v1_baseline
    OR NOT EXISTS (
      SELECT 1
      FROM app_private.management_report_snapshots AS snapshot_row
      WHERE snapshot_row.snapshot_id = v1_snapshot_id
        AND snapshot_row.project_id = v_project_id
        AND snapshot_row.report_version = 1
        AND snapshot_row.protected_report->>'report_version' = '1'
    )
    OR NOT EXISTS (
      SELECT 1
      FROM app_private.management_interest_report_release_attempts AS attempt
      WHERE attempt.release_request_id = v1_request_id
        AND attempt.released_snapshot_id = v1_snapshot_id
        AND attempt.result_document = v1_baseline
    )
  THEN
    RAISE EXCEPTION 'legacy v1 interest receipt or snapshot changed after v2 release';
  END IF;
END
$release_v2$;

ROLLBACK;

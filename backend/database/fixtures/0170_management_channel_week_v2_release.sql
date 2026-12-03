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
  v2_blocked jsonb;
  v2_blocked_replay jsonb;
  v2_snapshot_id uuid;
  v2_next_snapshot_id uuid;
  v2_release_count bigint;
  changed_contact_at_utc timestamptz;
BEGIN
  context := pg_temp.fixture_0164_seed('channel-week-v2-release');
  v_actor_id := (context->>'actor')::uuid;
  v_project_id := (context->>'project')::uuid;

  v1_baseline := app_private.release_management_report_snapshot_v2(
    v1_request_id,
    v_actor_id,
    v_project_id,
    'contact_sessions_by_channel_two_periods',
    1
  );
  IF v1_baseline->>'result_status' IS DISTINCT FROM 'approved_baseline'
    OR v1_baseline->>'report_version' IS DISTINCT FROM '1'
    OR v1_baseline->>'released_snapshot_id' IS NULL
  THEN
    RAISE EXCEPTION 'legacy channel snapshot was not approved first: %', v1_baseline;
  END IF;
  v1_snapshot_id := (v1_baseline->>'released_snapshot_id')::uuid;

  IF NOT EXISTS (
    SELECT 1
    FROM app_private.management_report_snapshots AS snapshot_row
    WHERE snapshot_row.snapshot_id = v1_snapshot_id
      AND snapshot_row.report_version = 1
      AND snapshot_row.project_id = v_project_id
  ) THEN
    RAISE EXCEPTION 'legacy v1 snapshot is missing before v2 release';
  END IF;

  BEGIN
    PERFORM app_private.release_management_channel_week_v2(
      v1_request_id, v_actor_id, v_project_id
    );
    RAISE EXCEPTION 'a v1 request id was accepted by the separate v2 release contract';
  EXCEPTION WHEN invalid_parameter_value THEN
    NULL;
  END;

  v2_baseline := app_private.release_management_channel_week_v2(
    v2_request_id, v_actor_id, v_project_id
  );
  IF v2_baseline->>'result_status' IS DISTINCT FROM 'approved_baseline'
    OR v2_baseline->>'report_version' IS DISTINCT FROM '2'
    OR v2_baseline->>'compared_snapshot_id' IS NOT NULL
    OR v2_baseline->>'released_snapshot_id' IS NULL
  THEN
    RAISE EXCEPTION 'channel v2 did not create an independent baseline: %', v2_baseline;
  END IF;
  v2_snapshot_id := (v2_baseline->>'released_snapshot_id')::uuid;

  IF v2_snapshot_id = v1_snapshot_id
    OR NOT EXISTS (
      SELECT 1
      FROM app_private.management_channel_week_v2_releases AS release_row
      WHERE release_row.release_request_id = v2_request_id
        AND release_row.project_id = v_project_id
        AND release_row.requested_by_app_user_id = v_actor_id
        AND release_row.protected_report->>'report_version' = '2'
        AND release_row.snapshot_id = v2_snapshot_id
        AND release_row.prior_snapshot_id IS NULL
        AND release_row.result_status = 'approved_baseline'
        AND release_row.result_document = v2_baseline
    ) THEN
    RAISE EXCEPTION 'channel v2 baseline did not persist its isolated v2 report and receipt';
  END IF;

  SELECT count(*) INTO v2_release_count
  FROM app_private.management_channel_week_v2_releases
  WHERE project_id = v_project_id;

  v2_replay := app_private.release_management_channel_week_v2(
    v2_request_id, v_actor_id, v_project_id
  );
  IF v2_replay IS DISTINCT FROM v2_baseline
    OR (SELECT count(*) FROM app_private.management_channel_week_v2_releases
        WHERE project_id = v_project_id) <> v2_release_count
  THEN
    RAISE EXCEPTION 'channel v2 exact replay changed its receipt or release history';
  END IF;

  v2_next := app_private.release_management_channel_week_v2(
    v2_next_request_id, v_actor_id, v_project_id
  );
  IF v2_next->>'result_status' IS DISTINCT FROM 'approved'
    OR v2_next->>'report_version' IS DISTINCT FROM '2'
    OR v2_next->>'compared_snapshot_id' IS DISTINCT FROM v2_snapshot_id::text
    OR v2_next->>'released_snapshot_id' IS NULL
    OR v2_next->>'released_snapshot_id' = v2_snapshot_id::text
    OR NOT EXISTS (
      SELECT 1
      FROM app_private.management_channel_week_v2_releases AS release_row
      WHERE release_row.release_request_id = v2_next_request_id
        AND release_row.snapshot_id = (v2_next->>'released_snapshot_id')::uuid
        AND release_row.prior_snapshot_id = v2_snapshot_id
        AND release_row.result_status = 'approved'
    )
  THEN
    RAISE EXCEPTION 'unchanged channel v2 report did not receive the ordinary next approval: %', v2_next;
  END IF;
  v2_next_snapshot_id := (v2_next->>'released_snapshot_id')::uuid;

  INSERT INTO app_data.app_users (app_user_id, status)
  VALUES
    ('a4700000-0000-4000-8000-000000000002'::uuid, 'active'),
    ('a4700000-0000-4000-8000-000000000003'::uuid, 'active');
  changed_contact_at_utc := (
    (date_trunc('week', transaction_timestamp() AT TIME ZONE (context->>'zone'))::date
      - 6)::timestamp AT TIME ZONE (context->>'zone')
  );
  INSERT INTO app_data.contacts (
    contact_id, app_user_id, workspace_id, project_id, questionnaire_version_id,
    occurred_at_utc, occurred_time_zone, first_submitted_at_utc, channel,
    location_kind, reach_count, interest_level
  )
  SELECT
    'channel-week-v2-count-change-' || series_row::text,
    CASE
      WHEN series_row <= 4 THEN v_actor_id
      WHEN series_row <= 7 THEN 'a4700000-0000-4000-8000-000000000002'::uuid
      ELSE 'a4700000-0000-4000-8000-000000000003'::uuid
    END,
    (context->>'workspace')::uuid,
    v_project_id,
    questionnaire.questionnaire_version_id,
    changed_contact_at_utc + series_row * interval '1 minute',
    context->>'zone',
    transaction_timestamp(),
    'voice_call',
    'not_applicable',
    1,
    2
  FROM generate_series(1, 10) AS series_row
  CROSS JOIN LATERAL (
    SELECT questionnaire_version_id
    FROM app_data.questionnaire_versions
    WHERE project_id = v_project_id AND version_number = 1
  ) AS questionnaire;

  SELECT count(*) INTO v2_release_count
  FROM app_private.management_channel_week_v2_releases
  WHERE project_id = v_project_id;
  v2_blocked := app_private.release_management_channel_week_v2(
    v2_blocked_request_id, v_actor_id, v_project_id
  );
  IF v2_blocked->>'result_status' IS DISTINCT FROM 'blocked'
    OR v2_blocked->>'report_version' IS DISTINCT FROM '2'
    OR v2_blocked->>'compared_snapshot_id' IS DISTINCT FROM v2_next_snapshot_id::text
    OR v2_blocked->>'released_snapshot_id' IS NOT NULL
    OR v2_blocked->'reason_codes' <> jsonb_build_array('shared_cell_privacy_status_changed')
    OR NOT EXISTS (
      SELECT 1
      FROM app_private.management_channel_week_v2_releases AS release_row
      WHERE release_row.release_request_id = v2_blocked_request_id
        AND release_row.snapshot_id IS NULL
        AND release_row.prior_snapshot_id = v2_next_snapshot_id
        AND release_row.protected_report IS NULL
        AND release_row.result_status = 'blocked'
        AND release_row.result_document = v2_blocked
    )
    OR (SELECT count(*) FROM app_private.management_channel_week_v2_releases
        WHERE project_id = v_project_id AND snapshot_id IS NOT NULL) <> 2
  THEN
    RAISE EXCEPTION 'changed protected channel counts did not block without a snapshot: %', v2_blocked;
  END IF;

  v2_blocked_replay := app_private.release_management_channel_week_v2(
    v2_blocked_request_id, v_actor_id, v_project_id
  );
  IF v2_blocked_replay IS DISTINCT FROM v2_blocked
    OR (SELECT count(*) FROM app_private.management_channel_week_v2_releases
        WHERE project_id = v_project_id) <> v2_release_count + 1
    OR (SELECT count(*) FROM app_private.management_channel_week_v2_releases
        WHERE project_id = v_project_id AND snapshot_id IS NOT NULL) <> 2
  THEN
    RAISE EXCEPTION 'blocked channel v2 replay changed receipt or created a snapshot';
  END IF;

  v1_replay := app_private.release_management_report_snapshot_v2(
    v1_request_id,
    v_actor_id,
    v_project_id,
    'contact_sessions_by_channel_two_periods',
    1
  );
  IF v1_replay IS DISTINCT FROM v1_baseline
    OR NOT EXISTS (
      SELECT 1
      FROM app_private.management_report_snapshots AS snapshot_row
      WHERE snapshot_row.snapshot_id = v1_snapshot_id
        AND snapshot_row.report_version = 1
        AND snapshot_row.project_id = v_project_id
    )
    OR NOT EXISTS (
      SELECT 1
      FROM app_private.management_report_release_v2_attempts AS attempt
      WHERE attempt.release_request_id = v1_request_id
        AND attempt.released_snapshot_id = v1_snapshot_id
        AND attempt.result_document = v1_baseline
    )
  THEN
    RAISE EXCEPTION 'legacy v1 exact replay or snapshot changed after v2 releases';
  END IF;
END
$release_v2$;

ROLLBACK;

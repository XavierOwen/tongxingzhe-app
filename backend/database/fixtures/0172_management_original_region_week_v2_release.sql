-- Synthetic rollback fixture for the original-region calendar v2 release.
-- Reuse the real 0110 project seed so the legacy v1 publication is present
-- before v2 starts its independent release history.
\set ON_ERROR_STOP on
\set original_region_project_id 'f2458ab8-c322-4abc-8def-74bd3f9b34c0'

BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/original_region_report_project_uuid_seed.sql

CREATE TEMP TABLE fixture_0172_v1_before AS
SELECT
  context.project_id,
  context.app_user_id,
  receipt.receipt AS result_document,
  (receipt.receipt->>'released_snapshot_id')::uuid AS snapshot_id,
  snapshot.protected_report
FROM fixture_0110_context AS context
CROSS JOIN fixture_0110_receipt AS receipt
JOIN app_private.management_report_snapshots AS snapshot
  ON snapshot.snapshot_id = (receipt.receipt->>'released_snapshot_id')::uuid;

CREATE TEMP TABLE fixture_0172_empty_project AS
SELECT
  actor.app_user_id,
  org.organization_workspace_id AS workspace_id,
  'a1720000-0000-4000-8000-000000000002'::uuid AS project_id,
  gen_random_uuid() AS questionnaire_version_id,
  clock_timestamp() AS cutoff
FROM fixture_0110_actor AS actor
CROSS JOIN fixture_0110_org AS org;

INSERT INTO app_data.projects (project_id, workspace_id, display_name)
SELECT project_id, workspace_id, '0172 empty original-region project'
FROM fixture_0172_empty_project;

INSERT INTO app_data.questionnaire_versions (
  questionnaire_version_id, project_id, version_number, status, is_current
)
SELECT questionnaire_version_id, project_id, 1, 'published', true
FROM fixture_0172_empty_project;

CREATE TEMP TABLE fixture_0172_empty_membership AS
SELECT assigned.*
FROM fixture_0172_empty_project AS context
CROSS JOIN fixture_0110_org AS org
CROSS JOIN LATERAL app_private.assign_organization_project_member_v1(
  context.app_user_id, gen_random_uuid(), context.workspace_id,
  context.project_id, org.organization_membership_id
) AS assigned;

INSERT INTO app_data.management_report_capability_grants (
  capability_grant_id, project_membership_id, capability_id, active_from_utc
)
SELECT gen_random_uuid(), project_membership_id, 'release_management_reports', active_from_utc
FROM fixture_0172_empty_membership;

SELECT app_private.configure_project_reporting_time_zone_v1(
  gen_random_uuid(), app_user_id, project_id, 0, 'UTC', cutoff - interval '365 days'
)
FROM fixture_0172_empty_project;

DO $release_v2$
DECLARE
  context fixture_0110_context%ROWTYPE;
  empty_context fixture_0172_empty_project%ROWTYPE;
  v1_document jsonb;
  v1_snapshot_id uuid;
  v1_snapshot_report jsonb;
  v2_request_id uuid := gen_random_uuid();
  v2_next_request_id uuid := gen_random_uuid();
  v2_empty_request_id uuid := gen_random_uuid();
  v2_baseline jsonb;
  v2_replay jsonb;
  v2_next jsonb;
  v2_next_replay jsonb;
  v2_empty jsonb;
  v2_empty_replay jsonb;
  v2_snapshot_id uuid;
  v2_next_snapshot_id uuid;
  v2_release_count bigint;
  v1_after jsonb;
BEGIN
  SELECT * INTO STRICT context FROM fixture_0110_context;
  SELECT * INTO STRICT empty_context FROM fixture_0172_empty_project;
  SELECT result_document, snapshot_id, protected_report
    INTO STRICT v1_document, v1_snapshot_id, v1_snapshot_report
  FROM fixture_0172_v1_before;

  v2_baseline := app_private.release_management_original_region_week_v2(
    v2_request_id, context.app_user_id, context.project_id
  );
  IF v2_baseline->>'result_status' IS DISTINCT FROM 'approved_baseline'
    OR v2_baseline->>'report_version' IS DISTINCT FROM '2'
    OR v2_baseline->>'compared_snapshot_id' IS NOT NULL
    OR v2_baseline->>'released_snapshot_id' IS NULL
    OR v2_baseline->>'source_tree_version' IS DISTINCT FROM context.tree_version
    OR v2_baseline->>'source_content_fingerprint' !~ '^[0-9a-f]{64}$'
    OR v2_baseline->'source_change_sequence' IS NULL
    OR v2_baseline->>'shared_period_count' IS DISTINCT FROM '0'
    OR v2_baseline->>'assessed_cell_count' IS DISTINCT FROM '0'
    OR v2_baseline ? 'protected_report'
    OR v2_baseline ? 'cells'
  THEN
    RAISE EXCEPTION 'original-region v2 baseline did not preserve its source context: %', v2_baseline;
  END IF;
  v2_snapshot_id := (v2_baseline->>'released_snapshot_id')::uuid;

  IF v2_snapshot_id = v1_snapshot_id
    OR NOT EXISTS (
      SELECT 1
      FROM app_private.management_original_region_week_v2_releases AS release_row
      WHERE release_row.release_request_id = v2_request_id
        AND release_row.project_id = context.project_id
        AND release_row.requested_by_app_user_id = context.app_user_id
        AND release_row.protected_report->>'report_version' = '2'
        AND release_row.snapshot_id = v2_snapshot_id
        AND release_row.prior_snapshot_id IS NULL
        AND release_row.result_status = 'approved_baseline'
        AND release_row.result_document = v2_baseline
        AND release_row.source_change_sequence =
          (v2_baseline->>'source_change_sequence')::bigint
        AND release_row.protected_report->'source_tree_context'->>'source_tree_version'
          = context.tree_version
        AND release_row.protected_report->'source_tree_context'->>'source_content_fingerprint'
          = v2_baseline->>'source_content_fingerprint'
    )
  THEN
    RAISE EXCEPTION 'original-region v2 baseline did not persist independently';
  END IF;

  SELECT count(*) INTO v2_release_count
  FROM app_private.management_original_region_week_v2_releases
  WHERE project_id = context.project_id;
  v2_replay := app_private.release_management_original_region_week_v2(
    v2_request_id, context.app_user_id, context.project_id
  );
  IF v2_replay IS DISTINCT FROM v2_baseline
    OR (SELECT count(*) FROM app_private.management_original_region_week_v2_releases
        WHERE project_id = context.project_id) <> v2_release_count
  THEN
    RAISE EXCEPTION 'original-region v2 baseline replay changed its receipt or history';
  END IF;

  v2_next := app_private.release_management_original_region_week_v2(
    v2_next_request_id, context.app_user_id, context.project_id
  );
  IF v2_next->>'result_status' IS DISTINCT FROM 'approved'
    OR v2_next->>'report_version' IS DISTINCT FROM '2'
    OR v2_next->>'compared_snapshot_id' IS DISTINCT FROM v2_snapshot_id::text
    OR v2_next->>'released_snapshot_id' IS NULL
    OR v2_next->>'source_tree_version' IS DISTINCT FROM v2_baseline->>'source_tree_version'
    OR v2_next->>'source_content_fingerprint'
      IS DISTINCT FROM v2_baseline->>'source_content_fingerprint'
    OR v2_next->>'source_change_sequence' IS DISTINCT FROM v2_baseline->>'source_change_sequence'
    OR v2_next->>'shared_period_count' IS DISTINCT FROM '2'
    OR v2_next->>'assessed_cell_count' IS DISTINCT FROM '2'
    OR v2_next ? 'protected_report'
    OR v2_next ? 'cells'
  THEN
    RAISE EXCEPTION 'unchanged original-region v2 report did not receive approval: %', v2_next;
  END IF;
  v2_next_snapshot_id := (v2_next->>'released_snapshot_id')::uuid;

  IF NOT EXISTS (
    SELECT 1
    FROM app_private.management_original_region_week_v2_releases AS release_row
    WHERE release_row.release_request_id = v2_next_request_id
      AND release_row.project_id = context.project_id
      AND release_row.snapshot_id = v2_next_snapshot_id
      AND release_row.prior_snapshot_id = v2_snapshot_id
      AND release_row.result_status = 'approved'
      AND release_row.result_document = v2_next
        AND release_row.protected_report->'cells' = (
        SELECT snapshot_row.protected_report->'cells'
        FROM app_private.management_original_region_week_v2_releases AS snapshot_row
        WHERE snapshot_row.release_request_id = v2_request_id
      )
        AND release_row.protected_report->'source_tree_context' = (
        SELECT snapshot_row.protected_report->'source_tree_context'
        FROM app_private.management_original_region_week_v2_releases AS snapshot_row
        WHERE snapshot_row.release_request_id = v2_request_id
      )
  ) THEN
    RAISE EXCEPTION 'unchanged original-region v2 successor did not retain the identical report';
  END IF;
  v2_next_replay := app_private.release_management_original_region_week_v2(
    v2_next_request_id, context.app_user_id, context.project_id
  );
  IF v2_next_replay IS DISTINCT FROM v2_next THEN
    RAISE EXCEPTION 'original-region v2 successor replay changed its receipt';
  END IF;

  v2_empty := app_private.release_management_original_region_week_v2(
    v2_empty_request_id, empty_context.app_user_id, empty_context.project_id
  );
  IF v2_empty->>'result_status' IS DISTINCT FROM 'blocked'
    OR v2_empty->'reason_codes' IS DISTINCT FROM
      jsonb_build_array('release_source_tree_unavailable')
    OR v2_empty->>'released_snapshot_id' IS NOT NULL
    OR v2_empty->>'compared_snapshot_id' IS NOT NULL
    OR v2_empty ? 'protected_report'
    OR v2_empty ? 'cells'
    OR NOT EXISTS (
      SELECT 1
      FROM app_private.management_original_region_week_v2_releases AS release_row
      WHERE release_row.release_request_id = v2_empty_request_id
        AND release_row.project_id = empty_context.project_id
        AND release_row.snapshot_id IS NULL
        AND release_row.prior_snapshot_id IS NULL
        AND release_row.protected_report IS NULL
        AND release_row.result_status = 'blocked'
        AND release_row.result_document = v2_empty
    )
    OR EXISTS (
      SELECT 1
      FROM app_private.management_report_snapshots AS snapshot_row
      WHERE snapshot_row.project_id = empty_context.project_id
    )
  THEN
    RAISE EXCEPTION 'empty authorized original-region project did not fail closed: %', v2_empty;
  END IF;
  v2_empty_replay := app_private.release_management_original_region_week_v2(
    v2_empty_request_id, empty_context.app_user_id, empty_context.project_id
  );
  IF v2_empty_replay IS DISTINCT FROM v2_empty
    OR (SELECT count(*) FROM app_private.management_report_snapshots
        WHERE project_id = empty_context.project_id) <> 0
  THEN
    RAISE EXCEPTION 'empty original-region replay changed its receipt or created a snapshot';
  END IF;

  -- The v1 receipt and protected snapshot remain byte-for-byte the original
  -- publication after the independent calendar v2 baseline and successor.
  v1_after := app_private.release_management_original_region_report_snapshot_v1(
    (v1_document->>'release_request_id')::uuid,
    context.app_user_id,
    context.project_id,
    'contact_sessions_by_original_region_two_periods',
    1
  );
  IF v1_after IS DISTINCT FROM v1_document
    OR NOT EXISTS (
      SELECT 1
      FROM app_private.management_report_snapshots AS snapshot_row
      WHERE snapshot_row.snapshot_id = v1_snapshot_id
        AND snapshot_row.project_id = context.project_id
        AND snapshot_row.report_version = 1
        AND snapshot_row.protected_report = v1_snapshot_report
    )
  THEN
    RAISE EXCEPTION 'legacy original-region v1 receipt or snapshot changed after v2 releases';
  END IF;
END
$release_v2$;

ROLLBACK;

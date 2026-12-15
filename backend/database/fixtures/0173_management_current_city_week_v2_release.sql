-- Synthetic rollback fixture for the current-city calendar v2 release.
-- It exercises the legacy writer and ordinary current target selection before
-- v2, then checks the independent v2 archive and a project with no selection.
\set ON_ERROR_STOP on

BEGIN;
SET LOCAL TIME ZONE 'UTC';

INSERT INTO app_data.app_users (app_user_id, status)
VALUES
  ('a1730000-0000-4000-8000-000000000001'::uuid, 'active'),
  ('a1730000-0000-4000-8000-000000000002'::uuid, 'active'),
  ('a1730000-0000-4000-8000-000000000003'::uuid, 'active');

INSERT INTO app_data.workspaces (workspace_id, workspace_kind, display_name)
VALUES ('a1731000-0000-4000-8000-000000000001'::uuid, 'organization',
        '0173 current-city week workspace');

INSERT INTO app_data.projects (project_id, workspace_id, display_name)
VALUES
  ('a1732000-0000-4000-8000-000000000001'::uuid,
   'a1731000-0000-4000-8000-000000000001'::uuid, '0173 selected target project'),
  ('a1732000-0000-4000-8000-000000000002'::uuid,
   'a1731000-0000-4000-8000-000000000001'::uuid, '0173 no selection project');

INSERT INTO app_data.questionnaire_versions (
  questionnaire_version_id, project_id, version_number, status, is_current
)
VALUES
  ('a1733000-0000-4000-8000-000000000001'::uuid,
   'a1732000-0000-4000-8000-000000000001'::uuid, 1, 'published', true),
  ('a1733000-0000-4000-8000-000000000002'::uuid,
   'a1732000-0000-4000-8000-000000000002'::uuid, 1, 'published', true);

INSERT INTO app_data.organization_memberships (
  organization_membership_id, organization_workspace_id, app_user_id,
  active_from_utc, inactive_from_utc
)
VALUES ('a1734000-0000-4000-8000-000000000001'::uuid,
        'a1731000-0000-4000-8000-000000000001'::uuid,
        'a1730000-0000-4000-8000-000000000001'::uuid,
        clock_timestamp() - interval '30 days', NULL);

-- Satisfy the same active-owner invariant used by normal organization flows.
INSERT INTO app_data.organization_owner_assignments (
  organization_owner_assignment_id, organization_membership_id,
  active_from_utc, inactive_from_utc
)
VALUES ('a1734500-0000-4000-8000-000000000001'::uuid,
        'a1734000-0000-4000-8000-000000000001'::uuid,
        transaction_timestamp(), NULL);

INSERT INTO app_data.project_memberships (
  project_membership_id, organization_membership_id, project_id,
  active_from_utc, inactive_from_utc
)
VALUES
  ('a1735000-0000-4000-8000-000000000001'::uuid,
   'a1734000-0000-4000-8000-000000000001'::uuid,
   'a1732000-0000-4000-8000-000000000001'::uuid,
   clock_timestamp() - interval '30 days', NULL),
  ('a1735000-0000-4000-8000-000000000002'::uuid,
   'a1734000-0000-4000-8000-000000000001'::uuid,
   'a1732000-0000-4000-8000-000000000002'::uuid,
   clock_timestamp() - interval '30 days', NULL);

INSERT INTO app_data.management_report_capability_grants (
  capability_grant_id, project_membership_id, capability_id,
  active_from_utc, inactive_from_utc
)
VALUES
  ('a1736000-0000-4000-8000-000000000001'::uuid,
   'a1735000-0000-4000-8000-000000000001'::uuid,
   'release_management_reports', clock_timestamp() - interval '30 days', NULL),
  ('a1736000-0000-4000-8000-000000000002'::uuid,
   'a1735000-0000-4000-8000-000000000002'::uuid,
   'release_management_reports', clock_timestamp() - interval '30 days', NULL);

SELECT app_private.configure_project_reporting_time_zone_v1(
  gen_random_uuid(), 'a1730000-0000-4000-8000-000000000001'::uuid,
  'a1732000-0000-4000-8000-000000000001'::uuid, 0, 'UTC',
  clock_timestamp() - interval '30 days'
);
SELECT app_private.configure_project_reporting_time_zone_v1(
  gen_random_uuid(), 'a1730000-0000-4000-8000-000000000001'::uuid,
  'a1732000-0000-4000-8000-000000000002'::uuid, 0, 'UTC',
  clock_timestamp() - interval '30 days'
);

-- The probe database begins without a current target selection. Exercise the
-- normal unavailable policy before this fixture publishes its ordinary tree.
DO $unavailable_target$
DECLARE
  request_id uuid := 'a1737000-0000-4000-8000-000000000004'::uuid;
  actor_id uuid := 'a1730000-0000-4000-8000-000000000001'::uuid;
  v_project_id uuid := 'a1732000-0000-4000-8000-000000000002'::uuid;
  receipt jsonb;
  replay jsonb;
  target_probe jsonb;
BEGIN
  target_probe := app_private.execute_management_current_city_contact_session_report_v2(
    v_project_id, clock_timestamp()
  );
  IF target_probe->>'result_status' = 'unavailable' THEN
    receipt := app_private.release_management_current_city_week_v2(
      request_id, actor_id, v_project_id
    );
    IF receipt->>'result_status' IS DISTINCT FROM 'blocked'
      OR receipt->'reason_codes' IS DISTINCT FROM jsonb_build_array('release_target_context_unavailable')
      OR receipt->>'released_snapshot_id' IS NOT NULL
      OR receipt->>'compared_snapshot_id' IS NOT NULL
      OR receipt ? 'protected_report'
      OR receipt ? 'cells'
      OR NOT EXISTS (
        SELECT 1 FROM app_private.management_current_city_week_v2_releases release_row
        WHERE release_row.release_request_id = request_id
          AND release_row.project_id = v_project_id
          AND release_row.snapshot_id IS NULL
          AND release_row.prior_snapshot_id IS NULL
          AND release_row.protected_report IS NULL
          AND release_row.result_status = 'blocked'
          AND release_row.result_document = receipt
      )
      OR EXISTS (
        SELECT 1 FROM app_private.management_report_snapshots snapshot_row
        WHERE snapshot_row.project_id = v_project_id
      )
    THEN
      RAISE EXCEPTION 'current-city v2 did not block an authorized project without a selection: %', receipt;
    END IF;
    replay := app_private.release_management_current_city_week_v2(
      request_id, actor_id, v_project_id
    );
    IF replay IS DISTINCT FROM receipt
      OR EXISTS (
        SELECT 1 FROM app_private.management_report_snapshots snapshot_row
        WHERE snapshot_row.project_id = v_project_id
      )
    THEN
      RAISE EXCEPTION 'current-city unavailable replay changed receipt or created snapshot';
    END IF;
  ELSE
    RAISE NOTICE '0173 unavailable-target case skipped; current target resolver is available';
  END IF;
END
$unavailable_target$;

-- Ordinary published and selected target tree, matching the 0057 current-city
-- fixture's complete four-city grid and real city/venue hierarchy.
INSERT INTO app_data.canonical_region_tree_releases (
  tree_version, lifecycle_state, is_current
)
VALUES ('fixture-0173-target-v1', 'draft', false);

INSERT INTO app_data.canonical_region_versions (
  region_id, tree_version, parent_region_id, canonical_name, kind
)
VALUES
  ('fixture-0173-country', 'fixture-0173-target-v1', NULL, '0173 Country', 'country'),
  ('fixture-0173-city-a', 'fixture-0173-target-v1', 'fixture-0173-country', '0173 City A', 'city'),
  ('fixture-0173-city-b', 'fixture-0173-target-v1', 'fixture-0173-country', '0173 City B', 'city'),
  ('fixture-0173-city-c', 'fixture-0173-target-v1', 'fixture-0173-country', '0173 City C', 'city'),
  ('fixture-0173-city-d', 'fixture-0173-target-v1', 'fixture-0173-country', '0173 City D', 'city'),
  ('fixture-0173-venue-a', 'fixture-0173-target-v1', 'fixture-0173-city-a', '0173 Venue A', 'venue'),
  ('fixture-0173-venue-b', 'fixture-0173-target-v1', 'fixture-0173-city-b', '0173 Venue B', 'venue'),
  ('fixture-0173-venue-c', 'fixture-0173-target-v1', 'fixture-0173-city-c', '0173 Venue C', 'venue'),
  ('fixture-0173-venue-d', 'fixture-0173-target-v1', 'fixture-0173-city-d', '0173 Venue D', 'venue');

INSERT INTO app_data.canonical_region_boundaries (
  boundary_id, region_id, tree_version, boundary
)
VALUES
  ('fixture-0173-boundary-a', 'fixture-0173-venue-a', 'fixture-0173-target-v1', polygon '((-87.81,41.69),(-87.79,41.69),(-87.79,41.71),(-87.81,41.71))'),
  ('fixture-0173-boundary-b', 'fixture-0173-venue-b', 'fixture-0173-target-v1', polygon '((-87.61,41.69),(-87.59,41.69),(-87.59,41.71),(-87.61,41.71))'),
  ('fixture-0173-boundary-c', 'fixture-0173-venue-c', 'fixture-0173-target-v1', polygon '((-87.41,41.69),(-87.39,41.69),(-87.39,41.71),(-87.41,41.71))'),
  ('fixture-0173-boundary-d', 'fixture-0173-venue-d', 'fixture-0173-target-v1', polygon '((-87.21,41.69),(-87.19,41.69),(-87.19,41.71),(-87.21,41.71))');

SELECT app_private.publish_canonical_region_tree_v1('fixture-0173-target-v1', true);

CREATE TEMP TABLE fixture_0173_clock AS
WITH captured AS (SELECT clock_timestamp() AS data_cutoff_utc)
SELECT captured.data_cutoff_utc,
       app_private.resolve_management_report_periods_v1('UTC', captured.data_cutoff_utc) AS periods
FROM captured;

CREATE TEMP TABLE fixture_0173_contacts AS
SELECT period_row.period_key, city_row.city_key, contributor_row.contributor_number,
       format('fixture-0173-%s-%s-u%s-n%s', period_row.period_key, city_row.city_key,
              contributor_row.contributor_number, unit_row.unit_number) AS contact_id,
       CASE period_row.period_key
         WHEN 'previous' THEN (clock.periods->'previous_period'->>'start_utc')::timestamptz + interval '1 day'
         ELSE (clock.periods->'current_period'->>'start_utc')::timestamptz + interval '1 day'
       END AS occurred_at_utc
FROM fixture_0173_clock AS clock
CROSS JOIN (VALUES ('previous'), ('current')) AS period_row(period_key)
CROSS JOIN (VALUES ('a'), ('b'), ('c'), ('d')) AS city_row(city_key)
CROSS JOIN (VALUES (1, 5), (2, 3), (3, 2)) AS contributor_row(contributor_number, ordinary_count)
CROSS JOIN LATERAL generate_series(
  1,
  CASE WHEN city_row.city_key = 'c' THEN
    CASE contributor_row.contributor_number WHEN 1 THEN 4 WHEN 2 THEN 3 ELSE 2 END
  ELSE contributor_row.ordinary_count END
) AS unit_row(unit_number);

INSERT INTO app_data.contacts (
  contact_id, app_user_id, workspace_id, project_id, questionnaire_version_id,
  occurred_at_utc, occurred_time_zone, first_submitted_at_utc, channel,
  location_kind, place_name, smallest_region_id, region_tree_version,
  reach_count, interest_level
)
SELECT contact.contact_id,
       CASE contact.contributor_number
         WHEN 1 THEN 'a1730000-0000-4000-8000-000000000001'::uuid
         WHEN 2 THEN 'a1730000-0000-4000-8000-000000000002'::uuid
         ELSE 'a1730000-0000-4000-8000-000000000003'::uuid
       END,
       'a1731000-0000-4000-8000-000000000001'::uuid,
       'a1732000-0000-4000-8000-000000000001'::uuid,
       'a1733000-0000-4000-8000-000000000001'::uuid,
       contact.occurred_at_utc, 'UTC', contact.occurred_at_utc,
       'face_to_face', 'resolved', '0173 synthetic venue',
       format('fixture-0173-venue-%s', contact.city_key),
       'fixture-0173-target-v1', 1, 2
FROM fixture_0173_contacts AS contact;

INSERT INTO app_data.contact_revisions (
  contact_id, revision_number, revision_kind, revised_by_app_user_id, snapshot
)
SELECT contact.contact_id, 1, 'submitted',
       CASE contact.contributor_number
         WHEN 1 THEN 'a1730000-0000-4000-8000-000000000001'::uuid
         WHEN 2 THEN 'a1730000-0000-4000-8000-000000000002'::uuid
         ELSE 'a1730000-0000-4000-8000-000000000003'::uuid
       END,
       jsonb_build_object('contactId', contact.contact_id,
         'location', jsonb_build_object('kind', 'resolved', 'placeName', '0173 synthetic venue',
           'smallestRegionId', format('fixture-0173-venue-%s', contact.city_key),
           'regionTreeVersion', 'fixture-0173-target-v1'))
FROM fixture_0173_contacts AS contact;

INSERT INTO app_data.change_feed (
  app_user_id, workspace_id, project_id, aggregate_id, revision_number, change_type
)
VALUES ('a1730000-0000-4000-8000-000000000001'::uuid,
        'a1731000-0000-4000-8000-000000000001'::uuid,
        'a1732000-0000-4000-8000-000000000001'::uuid,
        'fixture-0173-current-city-watermark', 1, 'contact.submitted');

DO $release_v2$
DECLARE
  v1_request_id uuid := 'a1737000-0000-4000-8000-000000000001'::uuid;
  v2_request_id uuid := 'a1737000-0000-4000-8000-000000000002'::uuid;
  v2_next_request_id uuid := 'a1737000-0000-4000-8000-000000000003'::uuid;
  actor_id uuid := 'a1730000-0000-4000-8000-000000000001'::uuid;
  v_project_id uuid := 'a1732000-0000-4000-8000-000000000001'::uuid;
  v1_receipt jsonb;
  v1_receipt_replay jsonb;
  v1_snapshot_id uuid;
  v1_snapshot_report jsonb;
  v2_baseline jsonb;
  v2_baseline_replay jsonb;
  v2_next jsonb;
  v2_next_replay jsonb;
  v2_snapshot_id uuid;
  v2_next_snapshot_id uuid;
BEGIN
  -- Capture the existing v1 publication before creating an independent v2 one.
  v1_receipt := app_private.release_management_current_city_report_snapshot_v1(
    v1_request_id, actor_id, v_project_id,
    'contact_sessions_by_current_city_two_periods', 1
  );
  IF v1_receipt->>'result_status' IS DISTINCT FROM 'approved_baseline'
    OR v1_receipt->>'released_snapshot_id' IS NULL
    OR v1_receipt ? 'protected_report'
    OR v1_receipt ? 'cells'
  THEN
    RAISE EXCEPTION 'current-city v1 baseline did not publish: %', v1_receipt;
  END IF;
  v1_snapshot_id := (v1_receipt->>'released_snapshot_id')::uuid;
  SELECT protected_report INTO STRICT v1_snapshot_report
  FROM app_private.management_report_snapshots
  WHERE snapshot_id = v1_snapshot_id AND project_id = v_project_id;

  v2_baseline := app_private.release_management_current_city_week_v2(
    v2_request_id, actor_id, v_project_id
  );
  IF v2_baseline->>'result_status' IS DISTINCT FROM 'approved_baseline'
    OR v2_baseline->>'report_version' IS DISTINCT FROM '2'
    OR v2_baseline->>'released_snapshot_id' IS NULL
    OR v2_baseline->>'compared_snapshot_id' IS NOT NULL
    OR v2_baseline->>'target_tree_version' IS DISTINCT FROM 'fixture-0173-target-v1'
    OR v2_baseline->>'target_content_fingerprint' !~ '^[0-9a-f]{64}$'
    OR v2_baseline->>'source_change_sequence' IS NULL
    OR v2_baseline->>'shared_period_count' IS DISTINCT FROM '0'
    OR v2_baseline->>'assessed_cell_count' IS DISTINCT FROM '0'
    OR v2_baseline ? 'protected_report'
    OR v2_baseline ? 'cells'
  THEN
    RAISE EXCEPTION 'current-city v2 baseline receipt is invalid: %', v2_baseline;
  END IF;
  v2_snapshot_id := (v2_baseline->>'released_snapshot_id')::uuid;
  IF v2_snapshot_id = v1_snapshot_id OR NOT EXISTS (
    SELECT 1 FROM app_private.management_current_city_week_v2_releases release_row
    WHERE release_row.release_request_id = v2_request_id
      AND release_row.project_id = v_project_id
      AND release_row.snapshot_id = v2_snapshot_id
      AND release_row.prior_snapshot_id IS NULL
      AND release_row.result_status = 'approved_baseline'
      AND release_row.result_document = v2_baseline
      AND release_row.protected_report->>'report_version' = '2'
      AND release_row.protected_report #>> '{periods,period_boundary_id}' = 'iso_week_monday_v2'
      AND jsonb_array_length(release_row.protected_report->'cells') = 8
      AND release_row.protected_report->'source_change_sequence' =
        v2_baseline->'source_change_sequence'
      AND release_row.protected_report->'target_context'->>'target_tree_version'
        = 'fixture-0173-target-v1'
      AND release_row.protected_report->'target_context'->>'target_content_fingerprint'
        = v2_baseline->>'target_content_fingerprint'
  ) THEN
    RAISE EXCEPTION 'current-city v2 baseline did not persist its private target report';
  END IF;
  v2_baseline_replay := app_private.release_management_current_city_week_v2(
    v2_request_id, actor_id, v_project_id
  );
  IF v2_baseline_replay IS DISTINCT FROM v2_baseline THEN
    RAISE EXCEPTION 'current-city v2 baseline replay changed its receipt';
  END IF;

  PERFORM pg_sleep(0.01);
  v2_next := app_private.release_management_current_city_week_v2(
    v2_next_request_id, actor_id, v_project_id
  );
  IF v2_next->>'result_status' IS DISTINCT FROM 'approved'
    OR v2_next->>'report_version' IS DISTINCT FROM '2'
    OR v2_next->>'compared_snapshot_id' IS DISTINCT FROM v2_snapshot_id::text
    OR v2_next->>'released_snapshot_id' IS NULL
    OR v2_next->>'target_tree_version' IS DISTINCT FROM v2_baseline->>'target_tree_version'
    OR v2_next->>'target_content_fingerprint' IS DISTINCT FROM v2_baseline->>'target_content_fingerprint'
    OR v2_next->>'source_change_sequence' IS DISTINCT FROM v2_baseline->>'source_change_sequence'
    OR v2_next->>'shared_period_count' IS DISTINCT FROM '2'
    OR v2_next->>'assessed_cell_count' IS DISTINCT FROM '8'
    OR v2_next ? 'protected_report'
    OR v2_next ? 'cells'
  THEN
    RAISE EXCEPTION 'unchanged current-city v2 report did not receive approval: %', v2_next;
  END IF;
  v2_next_snapshot_id := (v2_next->>'released_snapshot_id')::uuid;
  IF NOT EXISTS (
    SELECT 1 FROM app_private.management_current_city_week_v2_releases later
    JOIN app_private.management_current_city_week_v2_releases earlier
      ON earlier.release_request_id = v2_request_id
    WHERE later.release_request_id = v2_next_request_id
      AND later.snapshot_id = v2_next_snapshot_id
      AND later.prior_snapshot_id = v2_snapshot_id
      AND later.result_status = 'approved'
      AND later.result_document = v2_next
      AND later.protected_report->'cells' = earlier.protected_report->'cells'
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
      AND later.protected_report->'target_context'->>'target_tree_version' =
          earlier.protected_report->'target_context'->>'target_tree_version'
      AND later.protected_report->'target_context'->>'target_content_fingerprint' =
          earlier.protected_report->'target_context'->>'target_content_fingerprint'
  ) THEN
    RAISE EXCEPTION 'current-city v2 successor changed the target report or source grid';
  END IF;
  v2_next_replay := app_private.release_management_current_city_week_v2(
    v2_next_request_id, actor_id, v_project_id
  );
  IF v2_next_replay IS DISTINCT FROM v2_next THEN
    RAISE EXCEPTION 'current-city v2 successor replay changed its receipt';
  END IF;

  v1_receipt_replay := app_private.release_management_current_city_report_snapshot_v1(
    v1_request_id, actor_id, v_project_id,
    'contact_sessions_by_current_city_two_periods', 1
  );
  IF v1_receipt_replay IS DISTINCT FROM v1_receipt
    OR NOT EXISTS (
      SELECT 1 FROM app_private.management_report_snapshots snapshot_row
      WHERE snapshot_row.snapshot_id = v1_snapshot_id
        AND snapshot_row.project_id = v_project_id
        AND snapshot_row.report_version = 1
        AND snapshot_row.protected_report = v1_snapshot_report
    )
  THEN
    RAISE EXCEPTION 'legacy current-city v1 receipt or snapshot changed after v2 releases';
  END IF;
END
$release_v2$;

SET CONSTRAINTS ALL IMMEDIATE;
\set author_project a1732000-0000-4000-8000-000000000001
CREATE TEMP VIEW author_report AS
SELECT app_private.execute_management_current_city_contact_session_report_v2(
  :'author_project'::uuid, data_cutoff_utc
) AS report FROM fixture_0173_clock;
\ir shared/organization_report_author_equivalence.sql
ROLLBACK;

-- Only for a disposable PostgreSQL 16 synthetic database. Run from repository root.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\set fixture_0164_definitions_only true
\ir 0164_management_report_frozen_periods.sql
\unset fixture_0164_definitions_only

CREATE TEMP TABLE proof AS
SELECT pg_temp.fixture_0164_seed('0237-' || gen_random_uuid()) AS context,
  gen_random_uuid() AS release_id, gen_random_uuid() AS cycle;
CREATE TEMP TABLE control AS
SELECT * FROM app_data.bootstrap_personal_context('https://synthetic-0237.example.test',gen_random_uuid()::text);
INSERT INTO app_data.organization_memberships
  (organization_membership_id,organization_workspace_id,app_user_id,active_from_utc)
SELECT gen_random_uuid(),(context->>'workspace')::uuid,app_user_id,transaction_timestamp() FROM proof CROSS JOIN control;
INSERT INTO app_data.organization_owner_assignments
  (organization_owner_assignment_id,organization_membership_id,active_from_utc)
SELECT gen_random_uuid(),m.organization_membership_id,transaction_timestamp()
FROM app_data.organization_memberships m CROSS JOIN control CROSS JOIN proof
WHERE m.app_user_id=control.app_user_id AND m.organization_workspace_id=(context->>'workspace')::uuid;

SELECT app_private.release_management_channel_week_v2(release_id,(context->>'actor')::uuid,(context->>'project')::uuid) FROM proof;
CREATE TEMP TABLE original_release AS
SELECT to_jsonb(r) AS document FROM app_private.management_channel_week_v2_releases r JOIN proof p ON r.release_request_id=p.release_id;

SELECT app_private.request_account_deletion_v1((context->>'actor')::uuid,cycle) FROM proof;
-- Backdate only this synthetic cycle and its membership periods.
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE app_user_id=(SELECT (context->>'actor')::uuid FROM proof);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM proof);
UPDATE app_data.organization_memberships SET active_from_utc=now()-interval '2 hours'
WHERE app_user_id=(SELECT (context->>'actor')::uuid FROM proof);
UPDATE app_data.organization_owner_assignments SET active_from_utc=now()-interval '2 hours'
WHERE organization_membership_id IN (SELECT organization_membership_id FROM app_data.organization_memberships
  WHERE app_user_id=(SELECT (context->>'actor')::uuid FROM proof));
UPDATE app_data.project_memberships SET active_from_utc=now()-interval '2 hours'
WHERE organization_membership_id IN (SELECT organization_membership_id FROM app_data.organization_memberships
  WHERE app_user_id=(SELECT (context->>'actor')::uuid FROM proof));
UPDATE app_data.management_report_capability_grants SET active_from_utc=now()-interval '2 hours'
WHERE project_membership_id IN (SELECT project_membership_id FROM app_data.project_memberships
  JOIN app_data.organization_memberships USING(organization_membership_id)
  WHERE app_user_id=(SELECT (context->>'actor')::uuid FROM proof));
SET LOCAL session_replication_role=origin;
SELECT app_private.end_due_account_memberships_v1((context->>'actor')::uuid,cycle) FROM proof;
SET CONSTRAINTS ALL IMMEDIATE;

DO $proof$
DECLARE p record; actor uuid; project uuid;
BEGIN
  SELECT * INTO STRICT p FROM proof;
  actor := (p.context->>'actor')::uuid;
  project := (p.context->>'project')::uuid;
  IF (SELECT count(*) FROM original_release)<>1 OR NOT EXISTS (
    SELECT FROM app_private.management_channel_week_v2_releases r
    JOIN app_data.organization_memberships m ON m.organization_membership_id=r.organization_membership_id
    JOIN app_data.project_memberships pm ON pm.project_membership_id=r.project_membership_id
      AND pm.organization_membership_id=m.organization_membership_id
    JOIN app_data.management_report_capability_grants g ON g.capability_grant_id=r.capability_grant_id
      AND g.project_membership_id=pm.project_membership_id
    WHERE r.release_request_id=p.release_id AND r.requested_by_app_user_id=actor AND m.app_user_id=actor
      AND r.result_status='approved_baseline' AND r.snapshot_id IS NOT NULL
      AND pm.project_id=r.project_id AND m.organization_workspace_id=r.organization_workspace_id
      AND g.capability_id='release_management_reports' AND m.inactive_from_utc=transaction_timestamp()
      AND pm.inactive_from_utc=transaction_timestamp() AND g.inactive_from_utc=transaction_timestamp()
      AND to_jsonb(r)=(SELECT document FROM original_release)
  ) THEN RAISE EXCEPTION 'original release or indirect account path changed'; END IF;
  BEGIN
    PERFORM app_private.release_management_channel_week_v2(gen_random_uuid(),actor,project);
    RAISE EXCEPTION 'new release authorized after expiry';
  EXCEPTION WHEN insufficient_privilege THEN
    IF SQLERRM<>'management report authorization forbidden' THEN RAISE; END IF;
  END;
  BEGIN
    UPDATE app_private.management_channel_week_v2_releases SET requested_by_app_user_id=(SELECT app_user_id FROM control)
    WHERE release_request_id=p.release_id;
    RAISE EXCEPTION 'original release rewritten';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'management report release history is immutable' THEN RAISE; END IF;
  END;
  IF (SELECT count(*) FROM app_private.management_channel_week_v2_releases WHERE project_id=project)<>1
    OR NOT EXISTS (SELECT FROM app_private.management_channel_week_v2_releases r
      WHERE release_request_id=p.release_id AND to_jsonb(r)=(SELECT document FROM original_release))
  THEN RAISE EXCEPTION 'release history changed'; END IF;
END
$proof$;
SELECT '0237 original release unchanged; account path retained; new release denied' AS result;
ROLLBACK;

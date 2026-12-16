CREATE TEMP TABLE purge_cycle_0233 AS
SELECT * FROM app_private.request_organization_deletion_v1(
  (SELECT second_author_id FROM report_fixture_0227),gen_random_uuid(),
  (SELECT workspace_id FROM report_fixture_0227));
SET LOCAL session_replication_role=replica;
UPDATE app_private.organization_deletion_current
SET effective_at_utc=transaction_timestamp()-interval '721 hours',purge_after_utc=transaction_timestamp()-interval '1 hour'
WHERE organization_workspace_id=(SELECT workspace_id FROM report_fixture_0227);
UPDATE app_private.organization_deletion_request_claims claim
SET effective_at_utc=cycle.effective_at_utc,purge_after_utc=cycle.purge_after_utc
FROM app_private.organization_deletion_current cycle
WHERE claim.request_id=cycle.deletion_request_id
  AND cycle.organization_workspace_id=(SELECT workspace_id FROM report_fixture_0227);
UPDATE app_private.organization_deletion_audit_events audit
SET occurred_at_utc=cycle.effective_at_utc FROM app_private.organization_deletion_current cycle
WHERE audit.request_id=cycle.deletion_request_id
  AND cycle.organization_workspace_id=(SELECT workspace_id FROM report_fixture_0227);
UPDATE app_data.workspaces workspace SET deleted_at=cycle.effective_at_utc
FROM app_private.organization_deletion_current cycle
WHERE workspace.workspace_id=cycle.organization_workspace_id
  AND workspace.workspace_id=(SELECT workspace_id FROM report_fixture_0227);
SET LOCAL session_replication_role=origin;

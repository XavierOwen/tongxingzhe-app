CREATE TEMP TABLE other_history_0271 AS
SELECT h.* FROM organization_history_0243 h JOIN editor_cycles_0270 a ON h.workspace_id=a.second_org;
CREATE TEMP TABLE organization_cycle_0271 AS
SELECT a.first_org,r.deletion_request_id
FROM editor_cycles_0270 a
CROSS JOIN LATERAL app_private.request_organization_deletion_v1(a.control_owner,gen_random_uuid(),a.first_org) r;

SET LOCAL session_replication_role=replica;
UPDATE app_private.organization_deletion_current c
SET effective_at_utc=now()-interval '721 hours',purge_after_utc=now()-interval '1 hour'
FROM organization_cycle_0271 a WHERE c.organization_workspace_id=a.first_org;
UPDATE app_private.organization_deletion_request_claims c
SET effective_at_utc=d.effective_at_utc,purge_after_utc=d.purge_after_utc
FROM app_private.organization_deletion_current d JOIN organization_cycle_0271 a
  ON a.first_org=d.organization_workspace_id WHERE c.request_id=a.deletion_request_id;
UPDATE app_private.organization_deletion_audit_events e SET occurred_at_utc=d.effective_at_utc
FROM app_private.organization_deletion_current d JOIN organization_cycle_0271 a
  ON a.first_org=d.organization_workspace_id WHERE e.request_id=a.deletion_request_id;
UPDATE app_data.workspaces w SET deleted_at=d.effective_at_utc
FROM app_private.organization_deletion_current d JOIN organization_cycle_0271 a
  ON a.first_org=d.organization_workspace_id WHERE w.workspace_id=a.first_org;
SET LOCAL session_replication_role=origin;

DO $purge$
DECLARE a record; org record; completed record; replay record; before_purge jsonb; after_purge jsonb;
BEGIN
  SELECT * INTO STRICT a FROM editor_cycles_0270;
  SELECT * INTO STRICT org FROM organization_cycle_0271;
  before_purge:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT completed FROM app_private.finalize_organization_purge_v1(org.first_org,org.deletion_request_id);
  after_purge:=pg_temp.fixture_database_state();

  IF completed.purge_completed_at_utc IS NULL
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.first_org)
    OR NOT EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.second_org AND deleted_at IS NULL)
    OR EXISTS (TABLE other_history_0271 EXCEPT ALL TABLE organization_history_0243)
    OR EXISTS (TABLE organization_history_0243 EXCEPT ALL TABLE other_history_0271)
    OR EXISTS (TABLE personal_before_0270 EXCEPT ALL TABLE personal_contacts_0270)
    OR EXISTS (TABLE personal_contacts_0270 EXCEPT ALL TABLE personal_before_0270)
    OR EXISTS (TABLE revisions_before_0270 EXCEPT ALL TABLE personal_revisions_0270)
    OR EXISTS (TABLE personal_revisions_0270 EXCEPT ALL TABLE revisions_before_0270)
    OR before_purge->'app_data.processed_commands' IS DISTINCT FROM after_purge->'app_data.processed_commands'
    OR before_purge->'app_data.change_feed' IS DISTINCT FROM after_purge->'app_data.change_feed'
    OR before_purge->'app_private.account_deletion_current' IS DISTINCT FROM after_purge->'app_private.account_deletion_current'
    OR NOT EXISTS (SELECT FROM app_private.organization_purge_request_tombstones
      WHERE request_uuid=org.deletion_request_id AND claim_family='organization-deletion-request'
        AND purge_completed_at_utc=completed.purge_completed_at_utc)
  THEN RAISE EXCEPTION '0271 organization purge changed independent archived or personal history'; END IF;

  SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(org.first_org,org.deletion_request_id);
  IF completed IS DISTINCT FROM replay OR after_purge IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0271 organization purge replay changed preserved facts'; END IF;
END
$purge$;

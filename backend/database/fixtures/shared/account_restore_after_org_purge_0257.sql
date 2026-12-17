-- Invoked while the original account cycle is still recoverable, after both
-- organization finalizers have committed their facts within this test.
SAVEPOINT recovery_0257;
DO $restore$
DECLARE
  a record; personal record; restored record; replay record; org record; purge_receipt record;
  restore_request uuid:=gen_random_uuid(); next_cycle uuid:=gen_random_uuid();
  original jsonb:=pg_temp.fixture_database_state(); saved jsonb;
  allowed text[]:=ARRAY['app_data.app_users','app_private.account_deletion_current',
    'app_private.account_deletion_restore_claims','app_private.account_deletion_audit_events'];
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  SELECT * INTO STRICT personal FROM context_0226;
  SELECT * INTO STRICT restored FROM app_private.restore_account_v1(a.app_user_id,restore_request,a.cycle);
  saved:=pg_temp.fixture_database_state();
  IF restored.deletion_request_id IS DISTINCT FROM a.cycle OR restored.restored_at_utc IS NULL
    OR NOT EXISTS (SELECT FROM app_data.app_users WHERE app_user_id=a.app_user_id AND status='active')
    OR original-allowed IS DISTINCT FROM saved-allowed
    OR EXISTS (SELECT FROM app_data.organization_memberships WHERE app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id IN (SELECT workspace_id FROM orgs_0251))
  THEN RAISE EXCEPTION '0257 restored account or terminal organization history changed unexpectedly'; END IF;
  SELECT * INTO STRICT replay FROM app_private.restore_account_v1(a.app_user_id,restore_request,a.cycle);
  IF restored IS DISTINCT FROM replay THEN RAISE EXCEPTION '0257 restore replay differs'; END IF;
  FOR org IN TABLE orgs_0251 LOOP
    SELECT * INTO STRICT purge_receipt FROM app_private.finalize_organization_purge_v1(org.workspace_id,org.deletion_request_id);
    IF NOT EXISTS (SELECT FROM app_private.organization_purge_request_tombstones t
      WHERE t.claim_family='organization-deletion-request' AND t.request_uuid=org.deletion_request_id
        AND t.purge_completed_at_utc=purge_receipt.purge_completed_at_utc)
    THEN RAISE EXCEPTION '0257 purge completion receipt differs after account recovery'; END IF;
  END LOOP;
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0257 accepted the restored cycle for expiry';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'account expiry unavailable' THEN RAISE; END IF; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0257 replay changed state'; END IF;

  -- Listing may select the original default project again if the current
  -- project pointer previously referenced a purged organization.
  IF NOT EXISTS (SELECT FROM app_data.list_personal_project_contexts(
      'https://synthetic-0226.example.test','fixture-0251-membership')
      WHERE app_user_id=a.app_user_id AND workspace_id=personal.workspace_id
        AND project_id=personal.project_id AND is_current)
  THEN RAISE EXCEPTION '0257 original personal context unavailable after recovery'; END IF;
  IF saved-'app_data.user_current_projects'
      IS DISTINCT FROM pg_temp.fixture_database_state()-'app_data.user_current_projects'
    OR NOT EXISTS (SELECT FROM app_data.user_current_projects
      WHERE app_user_id=a.app_user_id AND project_id=personal.project_id)
  THEN RAISE EXCEPTION '0257 default-project selection changed unrelated facts'; END IF;

  PERFORM app_private.request_account_deletion_v1(a.app_user_id,next_cycle);
  saved:=pg_temp.fixture_database_state();
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0257 old cycle applied to a new pending deletion';
  EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'account expiry cycle conflict' THEN RAISE; END IF; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR NOT EXISTS (SELECT FROM app_private.account_deletion_current WHERE app_user_id=a.app_user_id
      AND deletion_request_id=next_cycle AND status='deletion_pending')
  THEN RAISE EXCEPTION '0257 stale cycle changed data'; END IF;
END
$restore$;
ROLLBACK TO recovery_0257;

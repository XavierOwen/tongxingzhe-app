-- Continue the retained-membership arm after 0227. Both organizations have
-- a different active owner who requests their own independent deletion.
CREATE TEMP TABLE orgs_0247 AS
SELECT q.ordinal,q.workspace_id,receipt.deletion_request_id
FROM actor_0226 a
CROSS JOIN LATERAL (VALUES (1,a.org_id),(2,a.second_org_id)) q(ordinal,workspace_id)
CROSS JOIN LATERAL app_private.request_organization_deletion_v1(a.other_id,gen_random_uuid(),q.workspace_id) receipt;
SET LOCAL session_replication_role=replica;
UPDATE app_private.organization_deletion_current c
SET effective_at_utc=transaction_timestamp()-interval '721 hours',purge_after_utc=transaction_timestamp()-interval '1 hour'
FROM orgs_0247 o WHERE c.organization_workspace_id=o.workspace_id AND c.deletion_request_id=o.deletion_request_id;
UPDATE app_private.organization_deletion_request_claims r
SET effective_at_utc=c.effective_at_utc,purge_after_utc=c.purge_after_utc
FROM app_private.organization_deletion_current c JOIN orgs_0247 o ON o.workspace_id=c.organization_workspace_id
WHERE r.request_id=c.deletion_request_id;
UPDATE app_private.organization_deletion_audit_events e
SET occurred_at_utc=c.effective_at_utc
FROM app_private.organization_deletion_current c JOIN orgs_0247 o ON o.workspace_id=c.organization_workspace_id
WHERE e.request_id=c.deletion_request_id;
UPDATE app_data.workspaces w SET deleted_at=c.effective_at_utc
FROM app_private.organization_deletion_current c JOIN orgs_0247 o ON o.workspace_id=c.organization_workspace_id
WHERE w.workspace_id=c.organization_workspace_id;
SET LOCAL session_replication_role=origin;

DO $scope$
DECLARE
  actor record; o record; first_call record; replay record;
  saved jsonb; constraint_name text;
BEGIN
  SELECT * INTO STRICT actor FROM actor_0226;
  IF (SELECT count(*) FROM orgs_0247)<>2 THEN RAISE EXCEPTION '0247 expected two organization cycles'; END IF;
  FOR o IN SELECT * FROM orgs_0247 ORDER BY ordinal LOOP
    SELECT * INTO STRICT first_call FROM app_private.finalize_organization_purge_v1(o.workspace_id,o.deletion_request_id);
    saved:=pg_temp.fixture_database_state();
    SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(o.workspace_id,o.deletion_request_id);
    IF replay IS DISTINCT FROM first_call OR replay.purge_completed_at_utc IS NULL
      OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
      OR EXISTS (SELECT FROM app_data.organization_memberships WHERE organization_workspace_id=o.workspace_id)
    THEN RAISE EXCEPTION '0247 purge history or replay changed'; END IF;
    IF o.ordinal=1 THEN
      BEGIN
        DELETE FROM app_data.external_identities WHERE app_user_id=actor.app_user_id;
        DELETE FROM app_data.app_users WHERE app_user_id=actor.app_user_id;
        RAISE EXCEPTION '0247 account removed with second organization still retained';
      EXCEPTION WHEN foreign_key_violation THEN
        GET STACKED DIAGNOSTICS constraint_name=CONSTRAINT_NAME;
        IF constraint_name<>'organization_memberships_app_user_id_fkey' THEN RAISE; END IF;
      END;
      IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0247 failed retirement changed state'; END IF;
    END IF;
  END LOOP;
  DELETE FROM app_data.external_identities WHERE app_user_id=actor.app_user_id;
  DELETE FROM app_data.app_users WHERE app_user_id=actor.app_user_id;
  SET CONSTRAINTS ALL IMMEDIATE;
  IF EXISTS (SELECT FROM app_data.app_users WHERE app_user_id=actor.app_user_id)
    OR NOT EXISTS (SELECT FROM app_data.external_identities WHERE app_user_id=actor.other_id)
    OR NOT EXISTS (SELECT FROM app_data.workspaces WHERE personal_owner_app_user_id=actor.other_id)
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id IN (SELECT workspace_id FROM orgs_0247))
    OR (SELECT count(*) FROM app_private.organization_purge_request_tombstones t JOIN orgs_0247 matched_org
        ON t.request_uuid=matched_org.deletion_request_id WHERE t.claim_family='organization-deletion-request')<>2
    OR NOT EXISTS (SELECT FROM app_private.account_deletion_request_claims c
         WHERE c.request_id=actor.cycle AND c.actor_app_user_id IS NULL)
    OR EXISTS (TABLE receipt_0246 EXCEPT ALL
        SELECT w.*,m.ended_at_utc FROM app_private.personal_workspace_purge_completions_v1 w
        JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id))
  THEN RAISE EXCEPTION '0247 unexpected final retirement scope'; END IF;
END
$scope$;

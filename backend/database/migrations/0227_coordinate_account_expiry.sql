-- Keep a single definition of the two attribution rules. The body checks
-- below require these queries to match their deployed callers verbatim.
CREATE FUNCTION app_private.account_governance_claim_keys_v1(trusted_app_user_id uuid)
RETURNS TABLE(lock_rank integer,lock_namespace text,request_uuid uuid,workspace_id uuid)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog
AS $sql$
        SELECT 1 AS lock_rank,'organization-creation-request' AS lock_namespace,
          request_id AS request_uuid,organization_workspace_id AS workspace_id
        FROM app_private.organization_creation_request_claims WHERE actor_app_user_id=trusted_app_user_id
        UNION ALL SELECT 2,'organization-directed-account-invitation-request',invitation_id,organization_workspace_id
        FROM app_private.organization_directed_account_invitation_request_claims
        WHERE inviter_app_user_id=trusted_app_user_id OR target_app_user_id=trusted_app_user_id
        UNION ALL SELECT 3,'organization-owner-transfer-request',request_id,organization_workspace_id
        FROM app_private.organization_owner_transfer_request_claims WHERE actor_app_user_id=trusted_app_user_id
        UNION ALL SELECT 4,'organization-membership-self-leave-request',request_id,organization_workspace_id
        FROM app_private.organization_membership_self_leave_request_claims WHERE actor_app_user_id=trusted_app_user_id
        UNION ALL SELECT 5,'organization-shareable-join-link-request',link_id,organization_workspace_id
        FROM app_private.organization_shareable_join_link_request_claims WHERE creator_app_user_id=trusted_app_user_id
        UNION ALL SELECT 6,'organization-shareable-join-application-request',application_id,organization_workspace_id
        FROM app_private.organization_shareable_join_application_request_claims WHERE applicant_app_user_id=trusted_app_user_id
        UNION ALL SELECT 7,'organization-project-membership-assignment-request',request_id,organization_workspace_id
        FROM app_private.organization_project_membership_assignment_request_claims WHERE actor_app_user_id=trusted_app_user_id
        UNION ALL SELECT 8,'organization-deletion-request',request_id,organization_workspace_id
        FROM app_private.organization_deletion_request_claims WHERE actor_app_user_id=trusted_app_user_id
        UNION ALL SELECT 9,'organization-deletion-restore-request',request_id,organization_workspace_id
        FROM app_private.organization_deletion_restore_claims WHERE actor_app_user_id=trusted_app_user_id
$sql$;
CREATE FUNCTION app_private.account_contribution_scope_v1(trusted_app_user_id uuid)
RETURNS TABLE(preview_keys uuid[],confirmation_keys uuid[],organization_keys uuid[])
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog
AS $sql$
    WITH attributed_previews AS (
      SELECT preview.preview_id
      FROM app_private.personal_history_contribution_previews_v1 AS preview
      LEFT JOIN app_data.contacts AS source ON source.contact_id = preview.source_contact_id
      LEFT JOIN app_data.workspaces AS workspace ON workspace.workspace_id = source.workspace_id
      WHERE preview.actor_app_user_id = trusted_app_user_id OR source.app_user_id = trusted_app_user_id
        OR workspace.personal_owner_app_user_id = trusted_app_user_id
    ), attributed_confirmations AS (
      SELECT claim.preview_id
      FROM app_private.personal_history_contribution_confirmations_v1 AS claim
      LEFT JOIN app_data.contacts AS source ON source.contact_id = claim.source_contact_id
      LEFT JOIN app_data.workspaces AS workspace ON workspace.workspace_id = source.workspace_id
      WHERE claim.actor_app_user_id = trusted_app_user_id OR source.app_user_id = trusted_app_user_id
        OR workspace.personal_owner_app_user_id = trusted_app_user_id
    ), selected_previews AS (
      SELECT preview_id FROM attributed_previews UNION SELECT preview_id FROM attributed_confirmations
    ), selected_confirmations AS (
      SELECT claim.request_id, claim.target_project_id
      FROM app_private.personal_history_contribution_confirmations_v1 AS claim
      WHERE claim.preview_id IN (SELECT selected.preview_id FROM selected_previews AS selected)
    ), selected_projects AS (
      SELECT preview.target_project_id FROM app_private.personal_history_contribution_previews_v1 AS preview
      WHERE preview.preview_id IN (SELECT selected.preview_id FROM selected_previews AS selected)
      UNION SELECT target_project_id FROM selected_confirmations
    )
    SELECT ARRAY(SELECT selected.preview_id FROM selected_previews AS selected ORDER BY selected.preview_id),
      ARRAY(SELECT selected.request_id FROM selected_confirmations AS selected ORDER BY selected.request_id),
      ARRAY(SELECT DISTINCT project.workspace_id FROM app_data.projects AS project
        WHERE project.project_id IN (SELECT target_project_id FROM selected_projects) ORDER BY project.workspace_id)
$sql$;

REVOKE ALL ON FUNCTION app_private.account_governance_claim_keys_v1(uuid),
  app_private.account_contribution_scope_v1(uuid) FROM PUBLIC,tongxingzhe_runtime;
DO $reuse$
DECLARE
  item record;
  original pg_proc%ROWTYPE;
  anchor text;
  revised text;
BEGIN
  FOR item IN SELECT * FROM (VALUES
    ('app_private.unlink_due_account_governance_claims_v1(uuid,uuid)'::regprocedure,
      'app_private.account_governance_claim_keys_v1(uuid)'::regprocedure,
      'SELECT * FROM app_private.account_governance_claim_keys_v1(trusted_app_user_id)'),
    ('app_private.unlink_due_account_history_contributions_v1(uuid,uuid)'::regprocedure,
      'app_private.account_contribution_scope_v1(uuid)'::regprocedure,
      'SELECT s.preview_keys,s.confirmation_keys,s.organization_keys
    FROM app_private.account_contribution_scope_v1(trusted_app_user_id) s')
  ) selectors(caller,selector,replacement) LOOP
    SELECT * INTO STRICT original FROM pg_proc WHERE oid=item.caller;
    SELECT btrim(prosrc,E' \n') INTO STRICT anchor FROM pg_proc WHERE oid=item.selector;
    IF length(original.prosrc)-length(replace(original.prosrc,anchor,''))<>length(anchor)
    THEN RAISE EXCEPTION '0227 attribution query drift: %',item.caller; END IF;
    EXECUTE format('ALTER FUNCTION %s OWNER TO %I',item.selector,pg_get_userbyid(original.proowner));
    revised := replace(original.prosrc,anchor,item.replacement);
    EXECUTE replace(pg_get_functiondef(original.oid),original.prosrc,revised);
    IF NOT EXISTS (SELECT 1 FROM pg_proc f WHERE f.oid=original.oid
      AND f.prosrc=revised AND to_jsonb(f)-'prosrc'=to_jsonb(original)-'prosrc')
    THEN RAISE EXCEPTION '0227 caller metadata drift: %',item.caller; END IF;
  END LOOP;
END
$reuse$;

-- Each existing operation has a different request family to lock before
-- touching the account. Neither can simply be called after the other.
CREATE FUNCTION app_private.expire_due_account_workspace_and_memberships_v1(
  trusted_app_user_id uuid,expected_deletion_request_id uuid
)
RETURNS TABLE(deletion_request_id uuid,workspace_purged_at_utc timestamptz,memberships_ended_at_utc timestamptz)
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog
AS $function$
DECLARE
  pass integer;
  requests jsonb;
  organizations uuid[];
  locked_requests jsonb;
  locked_organizations uuid[];
  request_row record;
  org uuid;
  membership_result record;
  workspace_result record;
BEGIN
  IF current_setting('transaction_isolation')<>'read committed' THEN
    RAISE EXCEPTION USING ERRCODE='0A000', MESSAGE='account expiry requires read committed';
  END IF;
  IF expected_deletion_request_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE='22023', MESSAGE='invalid account expiry request';
  END IF;
  IF trusted_app_user_id IS NULL THEN
    RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='account expiry forbidden';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('account-governance-unlink:'||expected_deletion_request_id::text,0));
  PERFORM pg_advisory_xact_lock(hashtextextended('account-history-contribution-unlink:'||expected_deletion_request_id::text,0));
  FOR pass IN 1..2 LOOP
    -- 0109 ranks governance requests 1..9 and contribution confirmations 14.
    -- A pending invitation, a preview and a historical membership are each
    -- enough to require a governance lock, even without the other two.
    WITH governance AS (
      SELECT * FROM app_private.account_governance_claim_keys_v1(trusted_app_user_id)
    ), history AS (
      SELECT * FROM app_private.account_contribution_scope_v1(trusted_app_user_id)
    ), keys AS (
      SELECT lock_rank,lock_namespace,request_uuid FROM governance
      UNION ALL SELECT 14,'personal-history-contribution-confirmation',unnest(confirmation_keys) FROM history
    ), orgs AS (
      SELECT workspace_id FROM governance
      UNION SELECT unnest(organization_keys) FROM history
      UNION SELECT m.organization_workspace_id FROM app_data.organization_memberships m WHERE m.app_user_id=trusted_app_user_id
    )
    SELECT coalesce((SELECT jsonb_agg(to_jsonb(k) ORDER BY k.lock_rank,k.request_uuid) FROM keys k),'[]'::jsonb),
      ARRAY(SELECT workspace_id FROM orgs ORDER BY workspace_id)
      INTO requests,organizations;

    IF pass=1 THEN
      locked_requests := requests;
      locked_organizations := organizations;
      FOR request_row IN SELECT * FROM jsonb_to_recordset(requests)
        AS r(lock_rank integer,lock_namespace text,request_uuid uuid) ORDER BY r.lock_rank,r.request_uuid
      LOOP
        PERFORM pg_advisory_xact_lock(hashtextextended(request_row.lock_namespace||':'||request_row.request_uuid::text,0));
      END LOOP;
      PERFORM app_private.lock_due_account_cycle_v1(trusted_app_user_id,expected_deletion_request_id);
      FOREACH org IN ARRAY organizations LOOP
        PERFORM app_private.lock_organization_governance_v1(org);
      END LOOP;
    ELSIF requests IS DISTINCT FROM locked_requests OR organizations IS DISTINCT FROM locked_organizations THEN
      RAISE EXCEPTION USING ERRCODE='40001', MESSAGE='account expiry scope changed';
    END IF;
  END LOOP;

  SELECT * INTO STRICT membership_result FROM app_private.end_due_account_memberships_v1(
    trusted_app_user_id,expected_deletion_request_id);
  SELECT * INTO STRICT workspace_result FROM app_private.purge_due_personal_workspace_v1(
    trusted_app_user_id,expected_deletion_request_id);
  IF membership_result.deletion_request_id IS DISTINCT FROM expected_deletion_request_id
    OR workspace_result.deletion_request_id IS DISTINCT FROM expected_deletion_request_id
    OR membership_result.ended_at_utc IS NULL OR workspace_result.purged_at_utc IS NULL
  THEN RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='account expiry receipts inconsistent'; END IF;
  RETURN QUERY SELECT expected_deletion_request_id,workspace_result.purged_at_utc,membership_result.ended_at_utc;
END
$function$;
REVOKE ALL ON FUNCTION app_private.expire_due_account_workspace_and_memberships_v1(uuid,uuid)
  FROM PUBLIC,tongxingzhe_runtime;
DO $owner$
DECLARE trusted_owner text;
BEGIN
  SELECT pg_get_userbyid(proowner) INTO STRICT trusted_owner FROM pg_proc
    WHERE oid='app_private.lock_due_account_cycle_v1(uuid,uuid)'::regprocedure;
  IF EXISTS (SELECT FROM pg_proc WHERE oid IN ('app_private.account_governance_claim_keys_v1(uuid)'::regprocedure,
    'app_private.account_contribution_scope_v1(uuid)'::regprocedure) AND pg_get_userbyid(proowner)<>trusted_owner)
  THEN RAISE EXCEPTION '0227 private owner mismatch'; END IF;
  EXECUTE format('ALTER FUNCTION app_private.expire_due_account_workspace_and_memberships_v1(uuid,uuid) OWNER TO %I',trusted_owner);
END
$owner$;

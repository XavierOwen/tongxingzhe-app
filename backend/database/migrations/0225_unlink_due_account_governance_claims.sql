-- These nine governance claim families already allow one-way removal of a
-- direct user reference. Keep the claim, the organization and all audit facts.
CREATE TABLE app_private.account_governance_unlink_completions_v1 (
  deletion_request_id uuid PRIMARY KEY,
  unlinked_at_utc timestamptz NOT NULL CHECK (isfinite(unlinked_at_utc))
);
REVOKE ALL ON app_private.account_governance_unlink_completions_v1 FROM PUBLIC,tongxingzhe_runtime;
CREATE TRIGGER account_governance_unlink_completions_immutable
BEFORE UPDATE OR DELETE ON app_private.account_governance_unlink_completions_v1
FOR EACH ROW EXECUTE FUNCTION app_data.reject_promotion_target_audit_mutation();

CREATE FUNCTION app_private.unlink_due_account_governance_claims_v1(
  trusted_app_user_id uuid,expected_deletion_request_id uuid
)
RETURNS TABLE(deletion_request_id uuid,unlinked_at_utc timestamptz)
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog
AS $function$
DECLARE
  pass integer;
  claims jsonb;
  locked_claims jsonb;
  claim record;
  organization_ids uuid[];
  org uuid;
  deadline timestamptz;
  completed timestamptz;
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

  -- A replay must collect its own set after the first transaction has ended.
  PERFORM pg_advisory_xact_lock(hashtextextended(
    'account-governance-unlink:'||expected_deletion_request_id::text,0));
  FOR pass IN 1..3 LOOP
    -- Same family ranks and namespaces as organization_purge_requests_v1.
    -- A user may have invitations or applications without a membership.
    SELECT coalesce(jsonb_agg(to_jsonb(c) ORDER BY c.lock_rank,c.request_uuid),'[]'::jsonb)
      INTO claims FROM (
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
      ) c;

    IF pass=1 THEN
      locked_claims := claims;
      FOR claim IN SELECT * FROM jsonb_to_recordset(locked_claims)
        AS c(lock_rank integer,lock_namespace text,request_uuid uuid) ORDER BY c.lock_rank,c.request_uuid
      LOOP
        PERFORM pg_advisory_xact_lock(hashtextextended(claim.lock_namespace||':'||claim.request_uuid::text,0));
      END LOOP;
      deadline := app_private.lock_due_account_cycle_v1(trusted_app_user_id,expected_deletion_request_id);
      organization_ids := ARRAY(SELECT DISTINCT workspace_id FROM jsonb_to_recordset(locked_claims)
        AS c(workspace_id uuid) ORDER BY workspace_id);
      FOREACH org IN ARRAY organization_ids LOOP
        PERFORM app_private.lock_organization_governance_v1(org);
      END LOOP;
      FOREACH org IN ARRAY organization_ids LOOP
        PERFORM pg_advisory_xact_lock(hashtextextended(
          'organization-membership:'||org::text||':'||trusted_app_user_id::text,0));
      END LOOP;
      PERFORM 1 FROM app_data.organization_memberships m
        WHERE m.app_user_id=trusted_app_user_id AND m.organization_workspace_id=ANY(organization_ids)
        ORDER BY m.organization_workspace_id,m.organization_membership_id FOR UPDATE;
      CONTINUE;
    END IF;

    IF pass=3 THEN
      IF claims<>'[]'::jsonb THEN
        RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='account governance unlink incomplete';
      END IF;
      EXIT;
    END IF;
    IF claims IS DISTINCT FROM locked_claims THEN
      RAISE EXCEPTION USING ERRCODE='40001', MESSAGE='account governance claims changed';
    END IF;
    IF EXISTS (SELECT FROM unnest(organization_ids) AS ids(id)
      LEFT JOIN app_data.workspaces w ON w.workspace_id=ids.id
      WHERE w.workspace_kind IS DISTINCT FROM 'organization') THEN
      RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='account governance organization inconsistent';
    END IF;
    SELECT receipt.unlinked_at_utc INTO completed FROM app_private.account_governance_unlink_completions_v1 receipt
      WHERE receipt.deletion_request_id=expected_deletion_request_id;
    IF FOUND THEN
      IF claims<>'[]'::jsonb OR completed<deadline OR completed>clock_timestamp() THEN
        RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='account governance completion inconsistent';
      END IF;
      RETURN QUERY SELECT expected_deletion_request_id,completed;
      RETURN;
    END IF;

    -- Only update keys in the locked set. In particular, do not remove the
    -- opposite party on an invitation or follow a membership to another user.
    FOR claim IN SELECT * FROM jsonb_to_recordset(locked_claims)
      AS c(lock_rank integer,request_uuid uuid,workspace_id uuid) ORDER BY c.lock_rank,c.request_uuid
    LOOP
      CASE claim.lock_rank
        WHEN 1 THEN
          UPDATE app_private.organization_creation_request_claims SET actor_app_user_id=NULL
          WHERE request_id=claim.request_uuid AND organization_workspace_id=claim.workspace_id
            AND actor_app_user_id=trusted_app_user_id;
        WHEN 2 THEN
          UPDATE app_private.organization_directed_account_invitation_request_claims
          SET inviter_app_user_id=nullif(inviter_app_user_id,trusted_app_user_id),
              target_app_user_id=nullif(target_app_user_id,trusted_app_user_id)
          WHERE invitation_id=claim.request_uuid AND organization_workspace_id=claim.workspace_id
            AND (inviter_app_user_id=trusted_app_user_id OR target_app_user_id=trusted_app_user_id);
        WHEN 3 THEN
          UPDATE app_private.organization_owner_transfer_request_claims SET actor_app_user_id=NULL
          WHERE request_id=claim.request_uuid AND organization_workspace_id=claim.workspace_id
            AND actor_app_user_id=trusted_app_user_id;
        WHEN 4 THEN
          UPDATE app_private.organization_membership_self_leave_request_claims SET actor_app_user_id=NULL
          WHERE request_id=claim.request_uuid AND organization_workspace_id=claim.workspace_id
            AND actor_app_user_id=trusted_app_user_id;
        WHEN 5 THEN
          UPDATE app_private.organization_shareable_join_link_request_claims SET creator_app_user_id=NULL
          WHERE link_id=claim.request_uuid AND organization_workspace_id=claim.workspace_id
            AND creator_app_user_id=trusted_app_user_id;
        WHEN 6 THEN
          UPDATE app_private.organization_shareable_join_application_request_claims SET applicant_app_user_id=NULL
          WHERE application_id=claim.request_uuid AND organization_workspace_id=claim.workspace_id
            AND applicant_app_user_id=trusted_app_user_id;
        WHEN 7 THEN
          UPDATE app_private.organization_project_membership_assignment_request_claims SET actor_app_user_id=NULL
          WHERE request_id=claim.request_uuid AND organization_workspace_id=claim.workspace_id
            AND actor_app_user_id=trusted_app_user_id;
        WHEN 8 THEN
          UPDATE app_private.organization_deletion_request_claims SET actor_app_user_id=NULL
          WHERE request_id=claim.request_uuid AND organization_workspace_id=claim.workspace_id
            AND actor_app_user_id=trusted_app_user_id;
        WHEN 9 THEN
          UPDATE app_private.organization_deletion_restore_claims SET actor_app_user_id=NULL
          WHERE request_id=claim.request_uuid AND organization_workspace_id=claim.workspace_id
            AND actor_app_user_id=trusted_app_user_id;
      END CASE;
      IF NOT FOUND THEN
        RAISE EXCEPTION USING ERRCODE='40001', MESSAGE='account governance claims changed';
      END IF;
    END LOOP;
  END LOOP;

  completed := clock_timestamp();
  INSERT INTO app_private.account_governance_unlink_completions_v1 VALUES (expected_deletion_request_id,completed);
  RETURN QUERY SELECT expected_deletion_request_id,completed;
END
$function$;

REVOKE ALL ON FUNCTION app_private.unlink_due_account_governance_claims_v1(uuid,uuid) FROM PUBLIC,tongxingzhe_runtime;
DO $owner$
DECLARE trusted_owner text;
BEGIN
  SELECT pg_get_userbyid(proowner) INTO STRICT trusted_owner FROM pg_proc
  WHERE oid='app_private.lock_due_account_cycle_v1(uuid,uuid)'::regprocedure;
  EXECUTE format('ALTER TABLE app_private.account_governance_unlink_completions_v1 OWNER TO %I',trusted_owner);
  EXECUTE format('ALTER FUNCTION app_private.unlink_due_account_governance_claims_v1(uuid,uuid) OWNER TO %I',trusted_owner);
END
$owner$;

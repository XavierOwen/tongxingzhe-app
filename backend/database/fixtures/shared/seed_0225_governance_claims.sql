-- Private-writer governance claims for the active subject_0225 account.
\set ON_ERROR_STOP on

CREATE TEMP TABLE context_0225 AS
SELECT * FROM app_data.bootstrap_personal_context(
  'https://synthetic-0225.example.test', :'subject_0225'
);
CREATE TEMP TABLE other_context_0225 AS
SELECT * FROM app_data.bootstrap_personal_context(
  'https://synthetic-0225.example.test', :'subject_0225' || '-other'
);
CREATE TEMP TABLE actor_0225 AS
SELECT actor.app_user_id, gen_random_uuid() AS cycle,
  other.app_user_id AS other_id, NULL::uuid AS org_id,
  NULL::uuid AS second_org_id, gen_random_uuid() AS common_id
FROM context_0225 AS actor CROSS JOIN other_context_0225 AS other;

CREATE TEMP TABLE organization_0225 AS
SELECT created.*
FROM actor_0225 AS actor
CROSS JOIN LATERAL app_private.create_organization_v1(
  actor.app_user_id, actor.common_id, '0225 first governance organization'
) AS created;
UPDATE actor_0225 SET org_id = (SELECT organization_workspace_id FROM organization_0225);

CREATE TEMP TABLE deletion_0225 AS
SELECT deleted.* FROM actor_0225 AS actor
CROSS JOIN LATERAL app_private.request_organization_deletion_v1(
  actor.app_user_id, actor.cycle, actor.org_id
) AS deleted;
CREATE TEMP TABLE restoration_0225 AS
SELECT restored.* FROM actor_0225 AS actor CROSS JOIN deletion_0225 AS deleted
CROSS JOIN LATERAL app_private.restore_organization_v1(
  actor.app_user_id, gen_random_uuid(), actor.org_id, deleted.deletion_request_id
) AS restored;

-- Reuse the creation request UUID in the separate share-link namespace.
CREATE TEMP TABLE created_link_0225 AS
SELECT link.* FROM actor_0225 AS actor
CROSS JOIN LATERAL app_private.create_organization_shareable_join_link_v1(
  actor.app_user_id, actor.common_id, actor.org_id
) AS link;

CREATE TEMP TABLE invitation_to_other_0225 AS
SELECT invitation.* FROM actor_0225 AS actor
CROSS JOIN LATERAL app_private.create_organization_directed_account_invitation_v1(
  actor.app_user_id, gen_random_uuid(), actor.org_id, actor.other_id
) AS invitation;
CREATE TEMP TABLE other_membership_0225 AS
SELECT accepted.* FROM actor_0225 AS actor CROSS JOIN invitation_to_other_0225 AS invitation
CROSS JOIN LATERAL app_private.accept_organization_directed_account_invitation_v1(
  actor.other_id, invitation.invitation_id
) AS accepted;

CREATE TEMP TABLE project_0225 AS
SELECT gen_random_uuid() AS project_id, organization_workspace_id
FROM organization_0225;
INSERT INTO app_data.projects (project_id, workspace_id, display_name)
SELECT project_id, organization_workspace_id, '0225 governance project' FROM project_0225;
CREATE TEMP TABLE project_assignment_0225 AS
SELECT assigned.* FROM actor_0225 AS actor CROSS JOIN project_0225 AS project
CROSS JOIN other_membership_0225 AS member
CROSS JOIN LATERAL app_private.assign_organization_project_member_v1(
  actor.app_user_id, gen_random_uuid(), actor.org_id,
  project.project_id, member.organization_membership_id
) AS assigned;

CREATE TEMP TABLE second_organization_0225 AS
SELECT created.* FROM other_context_0225 AS owner
CROSS JOIN LATERAL app_private.create_organization_v1(
  owner.app_user_id, gen_random_uuid(), '0225 second governance organization'
) AS created;
UPDATE actor_0225 SET second_org_id =
  (SELECT organization_workspace_id FROM second_organization_0225);
CREATE TEMP TABLE second_link_0225 AS
SELECT link.* FROM other_context_0225 AS owner CROSS JOIN second_organization_0225 AS organization
CROSS JOIN LATERAL app_private.create_organization_shareable_join_link_v1(
  owner.app_user_id, gen_random_uuid(), organization.organization_workspace_id
) AS link;
CREATE TEMP TABLE invitation_to_actor_0225 AS
SELECT invitation.* FROM other_context_0225 AS owner CROSS JOIN second_organization_0225 AS organization
CROSS JOIN actor_0225 AS actor
CROSS JOIN LATERAL app_private.create_organization_directed_account_invitation_v1(
  owner.app_user_id, gen_random_uuid(), organization.organization_workspace_id, actor.app_user_id
) AS invitation;
CREATE TEMP TABLE actor_membership_0225 AS
SELECT accepted.* FROM actor_0225 AS actor CROSS JOIN invitation_to_actor_0225 AS invitation
CROSS JOIN LATERAL app_private.accept_organization_directed_account_invitation_v1(
  actor.app_user_id, invitation.invitation_id
) AS accepted;
CREATE TEMP TABLE self_leave_0225 AS
SELECT left_org.* FROM actor_0225 AS actor
CROSS JOIN LATERAL app_private.leave_organization_membership_v1(
  actor.app_user_id, gen_random_uuid(), actor.second_org_id
) AS left_org;
CREATE TEMP TABLE join_application_0225 AS
SELECT application.* FROM actor_0225 AS actor CROSS JOIN second_link_0225 AS link
CROSS JOIN LATERAL app_private.submit_organization_shareable_join_application_v1(
  actor.app_user_id, gen_random_uuid(), link.link_id
) AS application;

-- 0086 validates effective ownership against transaction-start membership ranges.
-- Backdate only the starts needed for this transfer, following the 0109 fixture.
SET LOCAL session_replication_role = replica;
UPDATE app_data.organization_memberships
SET active_from_utc = transaction_timestamp() - interval '1 hour'
WHERE organization_workspace_id = (SELECT org_id FROM actor_0225);
UPDATE app_data.organization_owner_assignments
SET active_from_utc = transaction_timestamp() - interval '1 hour'
WHERE organization_membership_id =
  (SELECT organization_membership_id FROM organization_0225);
SET LOCAL session_replication_role = origin;

CREATE TEMP TABLE owner_transfer_0225 AS
SELECT transfer.* FROM actor_0225 AS actor CROSS JOIN other_membership_0225 AS member
CROSS JOIN LATERAL app_private.transfer_organization_owner_v1(
  actor.app_user_id, gen_random_uuid(), actor.org_id, member.organization_membership_id
) AS transfer;

DO $assert$
BEGIN
  IF (SELECT count(*) FROM actor_0225) <> 1
    OR NOT EXISTS (SELECT 1 FROM app_private.organization_creation_request_claims
      WHERE request_id = (SELECT common_id FROM actor_0225)
        AND actor_app_user_id = (SELECT app_user_id FROM actor_0225))
    OR NOT EXISTS (SELECT 1 FROM app_private.organization_shareable_join_link_request_claims
      WHERE link_id = (SELECT common_id FROM actor_0225)
        AND creator_app_user_id = (SELECT app_user_id FROM actor_0225))
    OR NOT EXISTS (SELECT 1 FROM app_private.organization_directed_account_invitation_request_claims
      WHERE inviter_app_user_id = (SELECT app_user_id FROM actor_0225)
        AND target_app_user_id = (SELECT other_id FROM actor_0225))
    OR NOT EXISTS (SELECT 1 FROM app_private.organization_directed_account_invitation_request_claims
      WHERE inviter_app_user_id = (SELECT other_id FROM actor_0225)
        AND target_app_user_id = (SELECT app_user_id FROM actor_0225))
    OR NOT EXISTS (SELECT 1 FROM app_private.organization_owner_transfer_request_claims
      WHERE actor_app_user_id = (SELECT app_user_id FROM actor_0225))
    OR NOT EXISTS (SELECT 1 FROM app_private.organization_membership_self_leave_request_claims
      WHERE actor_app_user_id = (SELECT app_user_id FROM actor_0225))
    OR NOT EXISTS (SELECT 1 FROM app_private.organization_shareable_join_application_request_claims
      WHERE applicant_app_user_id = (SELECT app_user_id FROM actor_0225))
    OR NOT EXISTS (SELECT 1 FROM app_private.organization_project_membership_assignment_request_claims
      WHERE actor_app_user_id = (SELECT app_user_id FROM actor_0225))
    OR NOT EXISTS (SELECT 1 FROM app_private.organization_deletion_request_claims
      WHERE actor_app_user_id = (SELECT app_user_id FROM actor_0225))
    OR NOT EXISTS (SELECT 1 FROM app_private.organization_deletion_restore_claims
      WHERE actor_app_user_id = (SELECT app_user_id FROM actor_0225)) THEN
    RAISE EXCEPTION '0225 governance claims are incomplete';
  END IF;
END
$assert$;

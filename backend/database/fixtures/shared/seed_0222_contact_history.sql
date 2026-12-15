-- Reuse 0221's active contributor and pending contact in the caller transaction.
\set ON_ERROR_STOP on
\set subject_0221 :subject_0222
\ir seed_0221_pending_contacts.sql

CREATE TEMP TABLE owner_0222 AS
SELECT c.*, gen_random_uuid() AS cycle
FROM app_data.bootstrap_personal_context(
  'https://synthetic-0222.example.test', :'subject_0222' || '-owner'
) AS c;

CREATE TEMP TABLE organization_0222 AS
SELECT receipt.*
FROM owner_0222 AS owner
CROSS JOIN LATERAL app_private.create_organization_v1(
  owner.app_user_id, gen_random_uuid(), '0222 history contribution organization'
) AS receipt;

CREATE TEMP TABLE project_0222 AS
SELECT gen_random_uuid() AS project_id, organization_workspace_id
FROM organization_0222;
INSERT INTO app_data.projects (project_id, workspace_id, display_name)
SELECT project_id, organization_workspace_id, '0222 history contribution project'
FROM project_0222;

CREATE TEMP TABLE invitation_0222 AS
SELECT receipt.*
FROM owner_0222 AS owner
CROSS JOIN organization_0222 AS organization
CROSS JOIN actor_0221 AS contributor
CROSS JOIN LATERAL app_private.create_organization_directed_account_invitation_v1(
  owner.app_user_id, gen_random_uuid(), organization.organization_workspace_id, contributor.app_user_id
) AS receipt;

CREATE TEMP TABLE membership_0222 AS
SELECT receipt.*
FROM invitation_0222 AS invitation
CROSS JOIN actor_0221 AS contributor
CROSS JOIN LATERAL app_private.accept_organization_directed_account_invitation_v1(
  contributor.app_user_id, invitation.invitation_id
) AS receipt;

CREATE TEMP TABLE project_membership_0222 AS
SELECT receipt.*
FROM owner_0222 AS owner
CROSS JOIN organization_0222 AS organization
CROSS JOIN project_0222 AS project
CROSS JOIN membership_0222 AS member
CROSS JOIN LATERAL app_private.assign_organization_project_member_v1(
  owner.app_user_id, gen_random_uuid(), organization.organization_workspace_id,
  project.project_id, member.organization_membership_id
) AS receipt;

CREATE TEMP TABLE personal_contact_0222 AS
SELECT submitted.*
FROM owner_0222 AS owner
CROSS JOIN LATERAL app_data.apply_contact_submit_v3(
  owner.app_user_id, :'subject_0222' || '-owner-contact-submit', 1,
  'contact.submit.v1', '0222-owner-device', :'subject_0222' || '-owner-contact', 0,
  jsonb_build_object(
    'contactId', :'subject_0222' || '-owner-contact',
    'workspaceId', owner.workspace_id, 'projectId', owner.project_id,
    'questionnaireVersionId', owner.questionnaire_version_id,
    'occurredAtUtc', '2030-01-08T18:00:00Z', 'occurredTimeZone', 'UTC',
    'channel', 'voice_call', 'location', jsonb_build_object('kind', 'not_applicable'),
    'reachCount', 1, 'interestLevel', 2, 'answers', '[]'::jsonb, 'targetLinks', '[]'::jsonb
  )
) AS submitted;

CREATE TEMP TABLE contribution_preview_0222 AS
SELECT receipt.*
FROM actor_0221 AS contributor
CROSS JOIN project_0222 AS project
CROSS JOIN LATERAL app_private.preview_personal_history_contribution_v1(
  contributor.app_user_id, contributor.subject || '-contact', project.project_id
) AS receipt;

CREATE TEMP TABLE contribution_request_0222 AS SELECT gen_random_uuid() AS request_id;
CREATE TEMP TABLE contribution_confirm_0222 AS
SELECT receipt.*
FROM actor_0221 AS contributor
CROSS JOIN contribution_preview_0222 AS preview
CROSS JOIN contribution_request_0222 AS request
CROSS JOIN LATERAL app_private.confirm_personal_history_contribution_v1(
  contributor.app_user_id, request.request_id, preview.preview_id
) AS receipt;

DO $assert$
BEGIN
  IF (SELECT count(*) FROM project_membership_0222) <> 1
    OR NOT EXISTS (SELECT 1 FROM personal_contact_0222 WHERE result_code = 'accepted') THEN
    RAISE EXCEPTION '0222 organization membership or personal control contact was not accepted';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM contribution_preview_0222 AS preview
    JOIN contribution_confirm_0222 AS confirmation
      ON confirmation.target_project_id = preview.target_project_id
    JOIN app_private.personal_history_contribution_confirmations_v1 AS claim
      ON claim.preview_id = preview.preview_id AND claim.copy_id = confirmation.copy_id
    JOIN app_private.organization_historical_contact_copies_v1 AS copy ON copy.copy_id = claim.copy_id
    WHERE claim.source_contact_id = (SELECT subject || '-contact' FROM actor_0221)
      AND preview.target_project_id = (SELECT project_id FROM project_0222)
      AND copy.target_project_id = preview.target_project_id
  ) THEN
    RAISE EXCEPTION '0222 history contribution was not previewed and confirmed';
  END IF;
END
$assert$;

-- Open and ended governance periods for subject_0226; caller owns the transaction.
\set ON_ERROR_STOP on

CREATE TEMP TABLE context_0226 AS
SELECT * FROM app_data.bootstrap_personal_context('https://synthetic-0226.example.test', :'subject_0226');
CREATE TEMP TABLE other_context_0226 AS
SELECT * FROM app_data.bootstrap_personal_context('https://synthetic-0226.example.test', :'subject_0226' || '-other');
CREATE TEMP TABLE actor_0226 AS
SELECT c.app_user_id, o.app_user_id AS other_id, NULL::uuid AS org_id,
  NULL::uuid AS second_org_id, gen_random_uuid() AS cycle
FROM context_0226 c CROSS JOIN other_context_0226 o;

CREATE TEMP TABLE organization_0226 AS
SELECT created.* FROM actor_0226 a CROSS JOIN LATERAL app_private.create_organization_v1(
  a.app_user_id, gen_random_uuid(), '0226 first organization') created;
UPDATE actor_0226 SET org_id=(SELECT organization_workspace_id FROM organization_0226);
CREATE TEMP TABLE other_owner_0226 AS SELECT gen_random_uuid() AS membership_id;
INSERT INTO app_data.organization_memberships
SELECT membership_id, (SELECT org_id FROM actor_0226), (SELECT other_id FROM actor_0226), transaction_timestamp(), NULL
FROM other_owner_0226;
INSERT INTO app_data.organization_owner_assignments
SELECT gen_random_uuid(), membership_id, transaction_timestamp(), NULL FROM other_owner_0226;

CREATE TEMP TABLE second_organization_0226 AS
SELECT created.* FROM other_context_0226 o CROSS JOIN LATERAL app_private.create_organization_v1(
  o.app_user_id, gen_random_uuid(), '0226 second organization') created;
UPDATE actor_0226 SET second_org_id=(SELECT organization_workspace_id FROM second_organization_0226);
CREATE TEMP TABLE invitation_0226 AS
SELECT invite.* FROM actor_0226 a CROSS JOIN second_organization_0226 org
CROSS JOIN other_context_0226 o CROSS JOIN LATERAL app_private.create_organization_directed_account_invitation_v1(
  o.app_user_id, gen_random_uuid(), org.organization_workspace_id, a.app_user_id) invite;
CREATE TEMP TABLE second_actor_membership_0226 AS
SELECT accepted.* FROM actor_0226 a CROSS JOIN invitation_0226 i
CROSS JOIN LATERAL app_private.accept_organization_directed_account_invitation_v1(a.app_user_id,i.invitation_id) accepted;

CREATE TEMP TABLE projects_0226 AS
SELECT org_id AS organization_workspace_id, gen_random_uuid() AS project_id FROM actor_0226
UNION ALL SELECT second_org_id, gen_random_uuid() FROM actor_0226;
INSERT INTO app_data.projects(project_id,workspace_id,display_name)
SELECT project_id,organization_workspace_id,'0226 membership project' FROM projects_0226;
CREATE TEMP TABLE assignment_roster_0226 AS
SELECT p.organization_workspace_id,p.project_id,a.app_user_id AS assignment_actor_id,
  a.app_user_id AS assignee_app_user_id,o.organization_membership_id
FROM actor_0226 a JOIN organization_0226 o ON true JOIN projects_0226 p ON p.organization_workspace_id=a.org_id
UNION ALL SELECT p.organization_workspace_id,p.project_id,a.app_user_id,a.other_id,o.membership_id
FROM actor_0226 a JOIN other_owner_0226 o ON true JOIN projects_0226 p ON p.organization_workspace_id=a.org_id
UNION ALL SELECT p.organization_workspace_id,p.project_id,a.other_id,a.app_user_id,m.organization_membership_id
FROM actor_0226 a JOIN second_actor_membership_0226 m ON true JOIN projects_0226 p ON p.organization_workspace_id=a.second_org_id
UNION ALL SELECT p.organization_workspace_id,p.project_id,a.other_id,a.other_id,o.organization_membership_id
FROM actor_0226 a JOIN second_organization_0226 o ON true JOIN projects_0226 p ON p.organization_workspace_id=a.second_org_id;
CREATE TEMP TABLE project_assignments_0226 AS
SELECT r.organization_workspace_id,r.project_id,r.assignee_app_user_id,assigned.project_membership_id
FROM assignment_roster_0226 r CROSS JOIN LATERAL app_private.assign_organization_project_member_v1(
  r.assignment_actor_id,gen_random_uuid(),r.organization_workspace_id,r.project_id,r.organization_membership_id) assigned;
INSERT INTO app_data.management_report_capability_grants
SELECT gen_random_uuid(),project_membership_id,'view_anonymous_analytics',clock_timestamp(),NULL
FROM project_assignments_0226;

-- The end writer closes every open actor period at transaction_timestamp().
-- Backdate only this synthetic actor's open starts; leave other-user controls intact.
SET LOCAL session_replication_role=replica;
UPDATE app_data.organization_memberships SET active_from_utc=transaction_timestamp()-interval '2 hours'
WHERE app_user_id=(SELECT app_user_id FROM actor_0226) AND inactive_from_utc IS NULL;
UPDATE app_data.organization_owner_assignments SET active_from_utc=transaction_timestamp()-interval '2 hours'
WHERE organization_membership_id IN (SELECT organization_membership_id FROM app_data.organization_memberships
  WHERE app_user_id=(SELECT app_user_id FROM actor_0226) AND inactive_from_utc IS NULL)
  AND inactive_from_utc IS NULL;
UPDATE app_data.project_memberships SET active_from_utc=transaction_timestamp()-interval '2 hours'
WHERE organization_membership_id IN (SELECT organization_membership_id FROM app_data.organization_memberships
  WHERE app_user_id=(SELECT app_user_id FROM actor_0226) AND inactive_from_utc IS NULL) AND inactive_from_utc IS NULL;
UPDATE app_data.management_report_capability_grants SET active_from_utc=transaction_timestamp()-interval '2 hours'
WHERE project_membership_id IN (SELECT project_membership_id FROM project_assignments_0226
  WHERE assignee_app_user_id=(SELECT app_user_id FROM actor_0226)) AND inactive_from_utc IS NULL;
SET LOCAL session_replication_role=origin;
INSERT INTO app_data.management_report_capability_grants
SELECT gen_random_uuid(),project_membership_id,'release_management_reports',
  transaction_timestamp()-interval '1 hour',transaction_timestamp()
FROM project_assignments_0226
WHERE assignee_app_user_id=(SELECT app_user_id FROM actor_0226)
  AND organization_workspace_id=(SELECT org_id FROM actor_0226);

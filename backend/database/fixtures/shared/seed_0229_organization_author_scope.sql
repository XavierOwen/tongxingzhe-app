-- Synthetic organization contacts for the 0229 author scope query.
-- Requires actor_0221, organization_0222, project_0222 from seed_0222_contact_history.sql.
CREATE TEMP TABLE author_scope_0229_ids AS
SELECT a.app_user_id AS subject_id, owner.app_user_id AS other_id,
       a.workspace_id AS personal_workspace_id, a.project_id AS personal_project_id,
       a.questionnaire_version_id, o.organization_workspace_id, p.project_id AS organization_project_id,
       a.subject
FROM actor_0221 a CROSS JOIN owner_0222 owner CROSS JOIN organization_0222 o CROSS JOIN project_0222 p;

CREATE TEMP TABLE author_scope_0229_second_org AS
SELECT created.organization_workspace_id, gen_random_uuid() AS project_id
FROM owner_0222 owner
CROSS JOIN LATERAL app_private.create_organization_v1(
  owner.app_user_id, gen_random_uuid(), '0229 edit-only organization') created;
INSERT INTO app_data.projects(project_id,workspace_id,display_name)
SELECT project_id,organization_workspace_id,'0229 edit-only project' FROM author_scope_0229_second_org;

-- One contact authored by subject with three revisions (two edited by subject,
-- one by another user); another person's contact revised by subject; and a
-- personal-space control that must not appear in organization scope.
INSERT INTO app_data.contacts (
  contact_id, app_user_id, workspace_id, project_id, questionnaire_version_id,
  occurred_at_utc, occurred_time_zone, channel, location_kind, reach_count, interest_level,
  current_revision
)
SELECT subject || '-org-authored', subject_id, organization_workspace_id, organization_project_id,
       questionnaire_version_id, now(), 'UTC', 'voice_call', 'not_applicable', 1, 2, 3
FROM author_scope_0229_ids ids
UNION ALL
SELECT subject || '-org-other', other_id, organization_workspace_id, organization_project_id,
       questionnaire_version_id, now(), 'UTC', 'voice_call', 'not_applicable', 1, 2, 2
FROM author_scope_0229_ids ids
UNION ALL
SELECT subject || '-personal-control', subject_id, personal_workspace_id, personal_project_id,
       questionnaire_version_id, now(), 'UTC', 'voice_call', 'not_applicable', 1, 2, 2
FROM author_scope_0229_ids
UNION ALL
SELECT (SELECT subject FROM author_scope_0229_ids) || '-org-edit-only', ids.other_id,
       second.organization_workspace_id, second.project_id,
       ids.questionnaire_version_id, now(), 'UTC', 'voice_call', 'not_applicable', 1, 2, 2
FROM author_scope_0229_ids ids CROSS JOIN author_scope_0229_second_org second;

INSERT INTO app_data.contact_revisions (
  contact_id, revision_number, revision_kind, revised_by_app_user_id, revised_at_utc, reason, snapshot
)
SELECT ids.subject || '-org-authored', n,
       CASE WHEN n=1 THEN 'submitted' ELSE 'corrected' END,
       CASE WHEN n=3 THEN ids.other_id ELSE ids.subject_id END,
       now() + n * interval '1 second', CASE WHEN n=1 THEN NULL ELSE 'synthetic revision' END,
       jsonb_build_object('revision',n)
FROM author_scope_0229_ids ids CROSS JOIN generate_series(1,3) n
UNION ALL
SELECT ids.subject || '-org-other', 1, 'submitted', ids.other_id, now(), NULL, '{"revision":1}'::jsonb
FROM author_scope_0229_ids ids
UNION ALL
SELECT ids.subject || '-org-other', 2, 'corrected', ids.subject_id, now()+interval '1 second', 'synthetic revision', '{"revision":2}'::jsonb
FROM author_scope_0229_ids ids
UNION ALL
SELECT ids.subject || '-personal-control', 1, 'submitted', ids.subject_id, now(), NULL, '{"revision":1}'::jsonb
FROM author_scope_0229_ids ids
UNION ALL
SELECT ids.subject || '-personal-control', 2, 'corrected', ids.subject_id, now()+interval '1 second', 'synthetic revision', '{"revision":2}'::jsonb
FROM author_scope_0229_ids ids
UNION ALL
SELECT ids.subject || '-org-edit-only', 1, 'submitted', ids.other_id, now(), NULL, '{"revision":1}'::jsonb
FROM author_scope_0229_ids ids
UNION ALL
SELECT ids.subject || '-org-edit-only', 2, 'corrected', ids.subject_id, now()+interval '1 second', 'synthetic revision', '{"revision":2}'::jsonb
FROM author_scope_0229_ids ids;

-- Synthetic follow-up history. Caller owns the transaction and sets subject_0226.
\set ON_ERROR_STOP on
\ir seed_0226_memberships.sql

CREATE TEMP TABLE samples_0277 AS
SELECT CASE WHEN p.organization_workspace_id=a.org_id THEN 'org_a' ELSE 'org_b' END AS label,
  p.organization_workspace_id AS workspace_id,p.project_id,gen_random_uuid() AS person,
  gen_random_uuid() AS institution,gen_random_uuid() AS control_target,
  gen_random_uuid() AS relationship_id,gen_random_uuid() AS conflict_id
FROM actor_0226 a CROSS JOIN projects_0226 p;

-- Organization writers are intentionally not exposed by the personal-only API.
-- Membership periods in seed_0226 are real and begin two hours before this transaction.
INSERT INTO app_data.promotion_targets(promotion_target_id,workspace_id,target_type,display_name,
  created_by_app_user_id,created_at)
SELECT s.person,s.workspace_id,'person','0277 person',a.app_user_id,now()-interval '110 minutes'
FROM samples_0277 s CROSS JOIN actor_0226 a
UNION ALL SELECT s.institution,s.workspace_id,'institution','0277 institution',a.app_user_id,now()-interval '110 minutes'
FROM samples_0277 s CROSS JOIN actor_0226 a
UNION ALL SELECT s.control_target,s.workspace_id,'person','0277 control',a.other_id,now()-interval '110 minutes'
FROM samples_0277 s CROSS JOIN actor_0226 a;

INSERT INTO app_data.promotion_target_assignments(promotion_target_id,app_user_id,assigned_by_app_user_id,
  assigned_at,ended_at,end_reason)
SELECT s.person,a.app_user_id,a.other_id,now()-interval '70 minutes',NULL,NULL
FROM samples_0277 s CROSS JOIN actor_0226 a
UNION ALL SELECT s.person,a.app_user_id,a.app_user_id,now()-interval '100 minutes',
  now()-interval '80 minutes','0277 ended assignment'
FROM samples_0277 s CROSS JOIN actor_0226 a
UNION ALL SELECT s.control_target,a.other_id,a.app_user_id,now()-interval '70 minutes',NULL,NULL
FROM samples_0277 s CROSS JOIN actor_0226 a;

INSERT INTO app_data.promotion_target_creation_requests(actor_app_user_id,request_id,promotion_target_id,created_at)
SELECT a.app_user_id,CASE WHEN s.label='org_a' THEN '0277-shared-request' ELSE '0277-org-request-org_b' END,s.person,now()-interval '110 minutes'
FROM samples_0277 s CROSS JOIN actor_0226 a;

INSERT INTO app_data.promotion_target_access_events(workspace_id,promotion_target_id,actor_app_user_id,action,occurred_at)
SELECT s.workspace_id,s.person,a.app_user_id,'viewed',now()-interval '60 minutes'
FROM samples_0277 s CROSS JOIN actor_0226 a
UNION ALL SELECT s.workspace_id,s.control_target,a.other_id,'viewed',now()-interval '60 minutes'
FROM samples_0277 s CROSS JOIN actor_0226 a;

INSERT INTO app_data.promotion_target_project_relationships(promotion_target_id,project_id,current_stage,
  established_by_app_user_id,established_at,current_revision,updated_by_app_user_id,updated_at)
SELECT s.person,s.project_id,0,a.app_user_id,now()-interval '65 minutes',1,
  a.app_user_id,now()-interval '65 minutes'
FROM samples_0277 s CROSS JOIN actor_0226 a;

INSERT INTO app_data.promotion_target_relationship_revisions(promotion_target_id,project_id,revision_number,
  old_stage,new_stage,old_lifecycle_status,new_lifecycle_status,changed_fields,reason_code,changed_by_app_user_id,changed_at,
  mutation_id,requested_base_revision,requested_stage,requested_lifecycle_status)
SELECT s.person,s.project_id,2,0,1,'active','active',ARRAY['stage'],'progress_update',
  CASE WHEN s.label='org_a' THEN a.app_user_id ELSE a.other_id END,now()-interval '45 minutes',
  '0277-shared-project-mutation',1,1,'active'
FROM samples_0277 s CROSS JOIN actor_0226 a;
UPDATE app_data.promotion_target_project_relationships r
SET current_revision=2,current_stage=1,updated_by_app_user_id=
  CASE WHEN s.label='org_a' THEN a.app_user_id ELSE a.other_id END,updated_at=now()-interval '45 minutes'
FROM samples_0277 s CROSS JOIN actor_0226 a
WHERE r.promotion_target_id=s.person AND r.project_id=s.project_id;

INSERT INTO app_data.promotion_target_relationship_conflicts(conflict_id,promotion_target_id,project_id,
  base_revision,current_revision,proposed_stage,proposed_lifecycle_status,proposed_reason_code,
  conflicting_fields,created_by_app_user_id,mutation_id,created_at)
SELECT s.conflict_id,s.person,s.project_id,1,2,2,'active','progress_update',ARRAY['stage'],
  a.app_user_id,'0277-conflict-'||s.label,now()-interval '42 minutes'
FROM samples_0277 s CROSS JOIN actor_0226 a;
INSERT INTO app_data.promotion_target_relationship_conflict_resolutions(conflict_id,resolved_by_app_user_id,
  resolved_revision,resolution_choice,resolved_at)
SELECT s.conflict_id,CASE WHEN s.label='org_a' THEN a.app_user_id ELSE a.other_id END,2,'keep_current',now()-interval '40 minutes'
FROM samples_0277 s CROSS JOIN actor_0226 a;
INSERT INTO app_data.promotion_target_stage_aliases(project_id,stage,display_name,updated_by_app_user_id)
SELECT s.project_id,1,'0277 stage',a.app_user_id FROM samples_0277 s CROSS JOIN actor_0226 a;

INSERT INTO app_data.promotion_target_institution_relationships(relationship_id,workspace_id,person_target_id,
  institution_target_id,relationship_kind,started_at,created_by_app_user_id,created_at,updated_by_app_user_id,updated_at)
SELECT s.relationship_id,s.workspace_id,s.person,s.institution,'partnership_service',now()-interval '55 minutes',
  a.app_user_id,now()-interval '55 minutes',a.app_user_id,now()-interval '55 minutes'
FROM samples_0277 s CROSS JOIN actor_0226 a;
INSERT INTO app_data.promotion_target_institution_relation_revisions(relationship_id,revision_number,event_type,
  new_status,changed_by_app_user_id,mutation_id,changed_at)
SELECT s.relationship_id,1,'created','active',a.app_user_id,'0277-institution-create-'||s.label,now()-interval '55 minutes'
FROM samples_0277 s CROSS JOIN actor_0226 a;
UPDATE app_data.promotion_target_institution_relationships r
SET ended_at=now()-interval '35 minutes',current_revision=2,
  updated_by_app_user_id=CASE WHEN s.label='org_a' THEN a.app_user_id ELSE a.other_id END,
  updated_at=now()-interval '35 minutes'
FROM samples_0277 s CROSS JOIN actor_0226 a WHERE r.relationship_id=s.relationship_id;
INSERT INTO app_data.promotion_target_institution_relation_revisions(relationship_id,revision_number,event_type,
  old_status,new_status,ended_at,changed_by_app_user_id,mutation_id,requested_base_revision,changed_at)
SELECT s.relationship_id,2,'ended','active','ended',now()-interval '35 minutes',
  CASE WHEN s.label='org_a' THEN a.app_user_id ELSE a.other_id END,'0277-shared-mutation',1,now()-interval '35 minutes'
FROM samples_0277 s CROSS JOIN actor_0226 a;

INSERT INTO app_data.promotion_target_retention_policies(workspace_id,updated_by_app_user_id)
SELECT s.workspace_id,a.app_user_id FROM samples_0277 s CROSS JOIN actor_0226 a;
INSERT INTO app_data.promotion_target_retention_events(workspace_id,promotion_target_id,actor_app_user_id,
  event_type,reason,mutation_id,review_due_at)
SELECT s.workspace_id,s.person,a.app_user_id,'renewed','purpose_confirmed','0277-event-'||s.label,now()+interval '30 days'
FROM samples_0277 s CROSS JOIN actor_0226 a
UNION ALL SELECT s.workspace_id,s.control_target,a.other_id,'renewed','purpose_confirmed',
  '0277-event-org_b',now()+interval '30 days'
FROM samples_0277 s CROSS JOIN actor_0226 a WHERE s.label='org_b';

CREATE TEMP TABLE personal_controls_0277 AS
SELECT a.app_user_id AS actor_id,c.workspace_id,c.project_id,
  (created.target->>'target_id')::uuid AS target_id,'0277-personal-a'::text AS request_id
FROM actor_0226 a CROSS JOIN context_0226 c
CROSS JOIN LATERAL app_data.create_promotion_target(a.app_user_id,c.workspace_id,c.project_id,
  'person','0277 personal A',NULL,NULL,'0277-personal-a') created
UNION ALL
SELECT a.other_id,c.workspace_id,c.project_id,(created.target->>'target_id')::uuid,'0277-shared-request'
FROM actor_0226 a CROSS JOIN other_context_0226 c
CROSS JOIN LATERAL app_data.create_promotion_target(a.other_id,c.workspace_id,c.project_id,
  'person','0277 personal B',NULL,NULL,'0277-shared-request') created;

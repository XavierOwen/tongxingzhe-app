-- Requires actor_0221, owner_0222 and organization_0222 from the 0222 seed.
-- Reuse 0224's target/API coverage; the role matrix below is direct synthetic evidence.
\ir seed_0224_targets.sql

CREATE TEMP TABLE followup_0230_org2 AS
SELECT created.organization_workspace_id, gen_random_uuid() AS project_id
FROM owner_0222 owner CROSS JOIN LATERAL app_private.create_organization_v1(
  owner.app_user_id,gen_random_uuid(),'0230 follow-up scope organization two') created;
INSERT INTO app_data.projects(project_id,workspace_id,display_name)
SELECT project_id,organization_workspace_id,'0230 follow-up scope project two' FROM followup_0230_org2;

CREATE TEMP TABLE followup_0230_targets AS
SELECT gen_random_uuid() AS t1, gen_random_uuid() AS t2, gen_random_uuid() AS t3,
       gen_random_uuid() AS t4, gen_random_uuid() AS t5;
INSERT INTO app_data.promotion_targets(promotion_target_id,workspace_id,target_type,display_name,created_by_app_user_id)
SELECT ids.t1,org.organization_workspace_id,'person','0230 target 1',actor.app_user_id
FROM followup_0230_targets ids CROSS JOIN organization_0222 org CROSS JOIN actor_0221 actor
UNION ALL SELECT ids.t2,org.organization_workspace_id,'person','0230 target 2',owner.app_user_id
FROM followup_0230_targets ids CROSS JOIN organization_0222 org CROSS JOIN owner_0222 owner
UNION ALL SELECT ids.t3,org.organization_workspace_id,'institution','0230 target 3',owner.app_user_id
FROM followup_0230_targets ids CROSS JOIN organization_0222 org CROSS JOIN owner_0222 owner
UNION ALL SELECT ids.t4,org.organization_workspace_id,'person','0230 target 4',actor.app_user_id
FROM followup_0230_targets ids CROSS JOIN followup_0230_org2 org CROSS JOIN actor_0221 actor
UNION ALL SELECT ids.t5,org.organization_workspace_id,'person','0230 target 5',owner.app_user_id
FROM followup_0230_targets ids CROSS JOIN followup_0230_org2 org CROSS JOIN owner_0222 owner;

-- Assignee and assigner roles overlap on selected rows; open and ended periods
-- are both represented. The same actor also has unrelated people in the roster.
INSERT INTO app_data.promotion_target_assignments(assignment_id,promotion_target_id,app_user_id,assigned_by_app_user_id,assigned_at,ended_at,end_reason)
SELECT gen_random_uuid(),ids.t1,actor.app_user_id,owner.app_user_id,now(),NULL,NULL
FROM followup_0230_targets ids CROSS JOIN actor_0221 actor CROSS JOIN owner_0222 owner
UNION ALL SELECT gen_random_uuid(),ids.t2,actor.app_user_id,owner.app_user_id,now(),now(),'ended synthetic assignment'
FROM followup_0230_targets ids CROSS JOIN actor_0221 actor CROSS JOIN owner_0222 owner
UNION ALL SELECT gen_random_uuid(),ids.t3,owner.app_user_id,actor.app_user_id,now(),NULL,NULL
FROM followup_0230_targets ids CROSS JOIN actor_0221 actor CROSS JOIN owner_0222 owner
UNION ALL SELECT gen_random_uuid(),ids.t4,actor.app_user_id,owner.app_user_id,now(),now(),'ended synthetic assignment'
FROM followup_0230_targets ids CROSS JOIN actor_0221 actor CROSS JOIN owner_0222 owner;

INSERT INTO app_data.promotion_target_creation_requests(actor_app_user_id,request_id,promotion_target_id)
SELECT actor.app_user_id,actor.subject||'-0230-creation-1',ids.t1 FROM actor_0221 actor CROSS JOIN followup_0230_targets ids
UNION ALL SELECT actor.app_user_id,actor.subject||'-0230-creation-4',ids.t4 FROM actor_0221 actor CROSS JOIN followup_0230_targets ids;

-- One event intentionally carries org2 in its own workspace while referencing
-- an org1 target: access-event scope is the event workspace by contract.
INSERT INTO app_data.promotion_target_access_events(event_id,workspace_id,promotion_target_id,actor_app_user_id,action,occurred_at)
SELECT gen_random_uuid(),org.organization_workspace_id,ids.t2,actor.app_user_id,'viewed',now()
FROM followup_0230_targets ids CROSS JOIN actor_0221 actor CROSS JOIN organization_0222 org
UNION ALL SELECT gen_random_uuid(),org.organization_workspace_id,ids.t1,actor.app_user_id,'viewed',now()
FROM followup_0230_targets ids CROSS JOIN actor_0221 actor CROSS JOIN followup_0230_org2 org;

INSERT INTO app_data.promotion_target_project_relationships(
  promotion_target_id,project_id,current_stage,established_by_app_user_id,established_at,
  current_lifecycle_status,current_follow_up_note,current_revision,updated_by_app_user_id,updated_at
)
SELECT ids.t1,actor.project_id,1,actor.app_user_id,now(),'active','follow-up',1,
       actor.app_user_id,now() FROM followup_0230_targets ids CROSS JOIN actor_0221 actor
UNION ALL SELECT ids.t4,org.project_id,0,actor.app_user_id,now(),'active',NULL,1,
       owner.app_user_id,now() FROM followup_0230_targets ids CROSS JOIN followup_0230_org2 org
       CROSS JOIN actor_0221 actor CROSS JOIN owner_0222 owner;

INSERT INTO app_data.promotion_target_relationship_revisions(
  promotion_target_id,project_id,revision_number,old_stage,new_stage,old_lifecycle_status,
  new_lifecycle_status,changed_fields,reason_code,changed_by_app_user_id
)
SELECT ids.t1,actor.project_id,2,0,1,'active','active',ARRAY['stage'],'progress_update',actor.app_user_id
FROM followup_0230_targets ids CROSS JOIN actor_0221 actor
;

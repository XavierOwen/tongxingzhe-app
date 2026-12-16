-- Synthetic PostgreSQL 16 proof for the eight follow-up actor roles.
-- Run from repository root with psql -X -f backend/database/fixtures/0236_followup_history_proof.sql.
-- All rows, including deliberately inconsistent controls, are rolled back.
\set ON_ERROR_STOP on
\set subject_0226 'fixture-0236-followup-history'
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\o /dev/null
\i backend/database/fixtures/shared/seed_0226_memberships.sql
CREATE TEMP TABLE samples AS
SELECT CASE WHEN p.organization_workspace_id=a.org_id THEN 'org_a' ELSE 'org_b' END AS label,
 p.organization_workspace_id AS workspace_id,p.project_id,a.app_user_id AS actor,a.other_id,
 gen_random_uuid() AS person,gen_random_uuid() AS institution,gen_random_uuid() AS rel,
 gen_random_uuid() AS conflict
FROM actor_0226 a CROSS JOIN projects_0226 p
UNION ALL SELECT 'personal',c.workspace_id,c.project_id,c.app_user_id,a.other_id,
 gen_random_uuid(),gen_random_uuid(),gen_random_uuid(),gen_random_uuid()
FROM context_0226 c CROSS JOIN actor_0226 a;
INSERT INTO app_data.promotion_targets(promotion_target_id,workspace_id,target_type,display_name,created_by_app_user_id)
SELECT person,workspace_id,'person','sample person',actor FROM samples
UNION ALL SELECT institution,workspace_id,'institution','sample institution',actor FROM samples;
INSERT INTO app_data.promotion_target_project_relationships(promotion_target_id,project_id,current_stage,
 established_by_app_user_id,updated_by_app_user_id,updated_at,current_revision)
SELECT person,project_id,0,actor,actor,now(),1 FROM samples;
INSERT INTO app_data.promotion_target_relationship_revisions(promotion_target_id,project_id,revision_number,
 old_stage,new_stage,old_lifecycle_status,new_lifecycle_status,changed_fields,reason_code,changed_by_app_user_id)
SELECT person,project_id,2,0,1,'active','active',ARRAY['stage'],'progress_update',actor FROM samples;
UPDATE app_data.promotion_target_project_relationships SET current_revision=2,current_stage=1
WHERE promotion_target_id IN (SELECT person FROM samples);
INSERT INTO app_data.promotion_target_relationship_conflicts(conflict_id,promotion_target_id,project_id,
 base_revision,current_revision,proposed_stage,proposed_lifecycle_status,proposed_reason_code,
 conflicting_fields,created_by_app_user_id,mutation_id)
SELECT conflict,person,project_id,1,2,2,'active','progress_update',ARRAY['stage'],actor,'conflict-'||label FROM samples;
INSERT INTO app_data.promotion_target_relationship_conflict_resolutions(conflict_id,resolved_by_app_user_id,
 resolved_revision,resolution_choice)
SELECT conflict,CASE WHEN label='org_b' THEN other_id ELSE actor END,2,'keep_current' FROM samples;
INSERT INTO app_data.promotion_target_stage_aliases(project_id,stage,display_name,updated_by_app_user_id)
SELECT project_id,1,'synthetic',actor FROM samples;
INSERT INTO app_data.promotion_target_institution_relationships(relationship_id,workspace_id,person_target_id,
 institution_target_id,relationship_kind,created_by_app_user_id,updated_by_app_user_id)
SELECT rel,workspace_id,person,institution,'partnership_service',actor,actor FROM samples;
INSERT INTO app_data.promotion_target_institution_relation_revisions(relationship_id,revision_number,event_type,
 new_status,changed_by_app_user_id,mutation_id)
SELECT rel,1,'created','active',actor,'revision-'||label FROM samples;
INSERT INTO app_data.promotion_target_retention_policies(workspace_id,updated_by_app_user_id)
SELECT workspace_id,actor FROM samples;
INSERT INTO app_data.promotion_target_retention_events(workspace_id,promotion_target_id,actor_app_user_id,
 event_type,reason,mutation_id,review_due_at)
SELECT workspace_id,person,actor,'renewed','purpose_confirmed','renew-'||label,now()+interval '30 days' FROM samples;

CREATE TEMP VIEW extra_refs AS
WITH conflicts AS (
 SELECT c.*,t.workspace_id,p.workspace_id AS project_space
 FROM app_data.promotion_target_relationship_conflicts c
 JOIN app_data.promotion_targets t USING(promotion_target_id)
 JOIN app_data.projects p USING(project_id)
), institutions AS (
 SELECT r.*,p.workspace_id AS person_space,i.workspace_id AS institution_space
 FROM app_data.promotion_target_institution_relationships r
 JOIN app_data.promotion_targets p ON p.promotion_target_id=r.person_target_id
 JOIN app_data.promotion_targets i ON i.promotion_target_id=r.institution_target_id
), facts AS (
 SELECT workspace_id,'conflict_creator' AS role,created_by_app_user_id AS actor,workspace_id=project_space AS aligned FROM conflicts
 UNION ALL SELECT c.workspace_id,'conflict_resolver',r.resolved_by_app_user_id,c.workspace_id=c.project_space
 FROM app_data.promotion_target_relationship_conflict_resolutions r JOIN conflicts c USING(conflict_id)
 UNION ALL SELECT p.workspace_id,'stage_alias',a.updated_by_app_user_id,true
 FROM app_data.promotion_target_stage_aliases a JOIN app_data.projects p USING(project_id)
 UNION ALL SELECT workspace_id,'institution_creator',created_by_app_user_id,
   workspace_id=person_space AND workspace_id=institution_space FROM institutions
 UNION ALL SELECT workspace_id,'institution_updater',updated_by_app_user_id,
   workspace_id=person_space AND workspace_id=institution_space FROM institutions
 UNION ALL SELECT i.workspace_id,'institution_revision',v.changed_by_app_user_id,
   i.workspace_id=i.person_space AND i.workspace_id=i.institution_space
 FROM app_data.promotion_target_institution_relation_revisions v JOIN institutions i USING(relationship_id)
 UNION ALL SELECT workspace_id,'retention_policy',updated_by_app_user_id,true
 FROM app_data.promotion_target_retention_policies
 UNION ALL SELECT e.workspace_id,'retention_event',e.actor_app_user_id,e.workspace_id=t.workspace_id
 FROM app_data.promotion_target_retention_events e JOIN app_data.promotion_targets t USING(promotion_target_id)
)
SELECT s.label,f.role,f.aligned FROM facts f JOIN samples s USING(workspace_id)
JOIN app_data.workspaces w USING(workspace_id)
WHERE f.actor=s.actor AND w.workspace_kind='organization';
-- Keep the unaligned rows visible for diagnostics, but exclude them from
-- organization attribution. Each role is counted separately even for one actor.
-- Preserve complete historical rows, including the other actor's controls.
CREATE TEMP VIEW history_rows AS
SELECT 'conflict' AS kind,to_jsonb(r) AS row_data
FROM app_data.promotion_target_relationship_conflicts r WHERE conflict_id IN (SELECT conflict FROM samples)
UNION ALL SELECT 'resolution',to_jsonb(r)
FROM app_data.promotion_target_relationship_conflict_resolutions r WHERE conflict_id IN (SELECT conflict FROM samples)
UNION ALL SELECT 'alias',to_jsonb(r)
FROM app_data.promotion_target_stage_aliases r WHERE project_id IN (SELECT project_id FROM samples)
UNION ALL SELECT 'institution',to_jsonb(r)
FROM app_data.promotion_target_institution_relationships r WHERE relationship_id IN (SELECT rel FROM samples)
UNION ALL SELECT 'institution_revision',to_jsonb(r)
FROM app_data.promotion_target_institution_relation_revisions r WHERE relationship_id IN (SELECT rel FROM samples)
UNION ALL SELECT 'policy',to_jsonb(r)
FROM app_data.promotion_target_retention_policies r WHERE workspace_id IN (SELECT workspace_id FROM samples)
UNION ALL SELECT 'event',to_jsonb(r)
FROM app_data.promotion_target_retention_events r WHERE workspace_id IN (SELECT workspace_id FROM samples);
CREATE TEMP TABLE baseline_history AS TABLE history_rows;
CREATE TEMP TABLE baseline_refs AS SELECT * FROM extra_refs WHERE aligned;
DO $before$
BEGIN
  IF (SELECT count(*) FROM baseline_refs)<>15
    OR (SELECT count(DISTINCT role) FROM baseline_refs WHERE label='org_a')<>8
    OR (SELECT count(DISTINCT role) FROM baseline_refs WHERE label='org_b')<>7
    OR EXISTS (SELECT FROM extra_refs WHERE NOT aligned OR label='personal')
    OR EXISTS (SELECT FROM baseline_refs WHERE label='org_b' AND role='conflict_resolver')
    OR NOT EXISTS (SELECT FROM app_data.promotion_target_relationship_conflict_resolutions r
      JOIN samples s ON s.conflict=r.conflict_id WHERE s.label='org_b' AND r.resolved_by_app_user_id=s.other_id)
  THEN RAISE EXCEPTION '0236 initial role coverage differs'; END IF;
END
$before$;

SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM actor_0226;
DO $early$
BEGIN
  BEGIN
    PERFORM app_private.end_due_account_memberships_v1(app_user_id,cycle) FROM actor_0226;
    RAISE EXCEPTION '0236 accepted before expiry';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'account expiry not due' THEN RAISE; END IF;
  END;
END
$early$;

-- Simulate an invalid cross-workspace project link without changing constraints.
-- The conflict must be unassignable to either organization in the proof.
SET LOCAL session_replication_role=replica;
UPDATE app_data.promotion_target_relationship_conflicts c
SET project_id=(SELECT project_id FROM samples WHERE label='org_b')
WHERE c.conflict_id=(SELECT conflict FROM samples WHERE label='org_a');
SET LOCAL session_replication_role=origin;
DO $mismatch$
BEGIN
  IF (SELECT count(*) FROM extra_refs WHERE label='org_a' AND NOT aligned
      AND role IN ('conflict_creator','conflict_resolver'))<>2
    OR EXISTS (SELECT FROM extra_refs WHERE label='org_b' AND NOT aligned)
    OR (SELECT count(*) FROM extra_refs WHERE aligned)<>13
  THEN RAISE EXCEPTION '0236 cross-workspace control attributed incorrectly'; END IF;
END
$mismatch$;
SET LOCAL session_replication_role=replica;
UPDATE app_data.promotion_target_relationship_conflicts c
SET project_id=(SELECT project_id FROM samples WHERE label='org_a')
WHERE c.conflict_id=(SELECT conflict FROM samples WHERE label='org_a');
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE app_user_id=(SELECT app_user_id FROM actor_0226);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM actor_0226);
SET LOCAL session_replication_role=origin;

-- Exercise the real 0226 writer at the deadline, including an idempotent replay.
SELECT app_private.end_due_account_memberships_v1(app_user_id,cycle) FROM actor_0226;
SELECT app_private.end_due_account_memberships_v1(app_user_id,cycle) FROM actor_0226;
SET CONSTRAINTS ALL IMMEDIATE;
DO $proof$
BEGIN
  IF EXISTS (TABLE baseline_history EXCEPT ALL TABLE history_rows)
    OR EXISTS (TABLE history_rows EXCEPT ALL TABLE baseline_history)
    OR EXISTS (TABLE baseline_refs EXCEPT ALL SELECT * FROM extra_refs WHERE aligned)
    OR EXISTS (SELECT * FROM extra_refs WHERE aligned EXCEPT ALL TABLE baseline_refs)
    OR EXISTS (SELECT FROM extra_refs WHERE NOT aligned OR label='personal')
    OR EXISTS (SELECT FROM app_data.organization_memberships
      WHERE app_user_id=(SELECT app_user_id FROM actor_0226) AND inactive_from_utc IS NULL)
    OR NOT EXISTS (SELECT FROM app_data.organization_memberships
      WHERE app_user_id=(SELECT other_id FROM actor_0226) AND inactive_from_utc IS NULL)
  THEN RAISE EXCEPTION '0236 follow-up references or memberships differed'; END IF;
END
$proof$;
\o
COPY (SELECT label,role,count(*) AS references_after FROM extra_refs
      GROUP BY 1,2 ORDER BY 1,2) TO STDOUT WITH CSV HEADER;
ROLLBACK;

-- Locate a generation through every independent root used by this terminal
-- subset. The scope is intentionally open to references in another account,
-- so a malformed actor, workspace or generation cannot hide its other end.
CREATE TEMP VIEW generation_refs_0280 AS
SELECT 'generation'::text AS role,generation_id,created_by_app_user_id AS actor_id,workspace_id,NULL::uuid AS project_id,NULL::uuid AS target_id
FROM app_private.personal_target_merge_generations_v1
UNION ALL SELECT 'member',generation_id,NULL,workspace_id,NULL,promotion_target_id FROM app_private.personal_target_merge_generation_members_v1
UNION ALL SELECT 'active_member',generation_id,NULL,workspace_id,NULL,promotion_target_id FROM app_private.personal_target_merge_active_members_v1
UNION ALL SELECT 'activation',a.generation_id,a.actor_app_user_id,a.workspace_id,NULL,s.target_id
FROM app_private.personal_target_merge_activation_requests_v1 a
CROSS JOIN LATERAL unnest(ARRAY[a.retained_target_id,a.display_name_source_target_id,a.phone_source_target_id,a.email_source_target_id]) s(target_id)
UNION ALL SELECT 'activation_audit',a.generation_id,e.actor_app_user_id,e.workspace_id,NULL,NULL
FROM app_private.personal_target_merge_activation_audit_v1 e JOIN app_private.personal_target_merge_activation_requests_v1 a USING(actor_app_user_id,request_id)
UNION ALL SELECT 'consumed_preview',a.generation_id,p.actor_app_user_id,p.workspace_id,NULL,s.target_id
FROM app_private.personal_target_pair_preview_receipts p JOIN app_private.personal_target_merge_activation_requests_v1 a USING(preview_id)
CROSS JOIN LATERAL unnest(ARRAY[p.first_target_id,p.second_target_id]) s(target_id)
UNION ALL SELECT 'end',generation_id,actor_app_user_id,workspace_id,project_id,NULL FROM app_private.personal_target_merge_end_events_v1
UNION ALL SELECT 'pending_contact',generation_id,actor_app_user_id,workspace_id,project_id,NULL FROM app_private.personal_merge_unassigned_contact_requests_v1
UNION ALL SELECT 'pending_contact_source',p.generation_id,c.app_user_id,c.workspace_id,c.project_id,NULL
FROM app_private.personal_merge_unassigned_contact_requests_v1 p LEFT JOIN app_data.contacts c USING(contact_id)
UNION ALL SELECT 'pending_project',generation_id,actor_app_user_id,workspace_id,project_id,NULL FROM app_private.personal_merge_unassigned_project_relationship_requests_v1
UNION ALL SELECT 'contact_purge',q.generation_id,p.actor_app_user_id,p.workspace_id,p.project_id,NULL
FROM app_private.personal_merge_unassigned_contact_purges_v1 q LEFT JOIN app_private.personal_merge_unassigned_contact_requests_v1 p USING(pending_fact_id)
UNION ALL SELECT 'project_purge',q.generation_id,p.actor_app_user_id,p.workspace_id,p.project_id,NULL
FROM app_private.personal_merge_unassigned_project_relationship_purges_v1 q LEFT JOIN app_private.personal_merge_unassigned_project_relationship_requests_v1 p USING(pending_fact_id)
UNION ALL SELECT 'dispatch_unit',u.generation_id,u.actor_app_user_id,r.workspace_id,r.project_id,u.promotion_target_id
FROM app_private.personal_target_expiry_dispatch_units_v1 u LEFT JOIN app_private.personal_target_expiry_dispatch_requests_v1 r USING(actor_app_user_id,request_id)
UNION ALL SELECT 'contact_link',l.merge_generation_id,c.app_user_id,c.workspace_id,c.project_id,l.promotion_target_id
FROM app_data.contact_target_links l LEFT JOIN app_data.contacts c USING(contact_id)
UNION ALL SELECT 'project_relationship',r.merge_generation_id,r.established_by_app_user_id,p.workspace_id,r.project_id,r.promotion_target_id
FROM app_data.promotion_target_project_relationships r LEFT JOIN app_data.projects p USING(project_id)
UNION ALL SELECT 'project_revision',r.merge_generation_id,r.changed_by_app_user_id,p.workspace_id,r.project_id,r.promotion_target_id
FROM app_data.promotion_target_relationship_revisions r LEFT JOIN app_data.projects p USING(project_id)
UNION ALL SELECT 'institution_relationship',s.generation_id,r.created_by_app_user_id,r.workspace_id,NULL,s.target_id
FROM app_data.promotion_target_institution_relationships r
CROSS JOIN LATERAL (VALUES(r.person_merge_generation_id,r.person_target_id),(r.institution_merge_generation_id,r.institution_target_id)) s(generation_id,target_id)
UNION ALL SELECT 'institution_revision',s.generation_id,v.changed_by_app_user_id,r.workspace_id,NULL,s.target_id
FROM app_data.promotion_target_institution_relation_revisions v LEFT JOIN app_data.promotion_target_institution_relationships r USING(relationship_id)
CROSS JOIN LATERAL (VALUES(v.person_merge_generation_id,r.person_target_id),(v.institution_merge_generation_id,r.institution_target_id)) s(generation_id,target_id)
UNION ALL SELECT 'contact_confirmation',generation_id,actor_app_user_id,workspace_id,project_id,NULL FROM app_private.personal_merge_contact_confirmation_requests_v1
UNION ALL SELECT 'contact_resolution',generation_id,actor_app_user_id,workspace_id,project_id,NULL FROM app_private.personal_merge_contact_resolution_requests_v1
UNION ALL SELECT 'project_resolution',generation_id,actor_app_user_id,workspace_id,project_id,NULL FROM app_private.personal_merge_project_relationship_resolution_requests_v1
UNION ALL SELECT 'project_entry_resolution',generation_id,actor_app_user_id,workspace_id,project_id,NULL FROM app_private.personal_merge_project_entry_resolution_requests_v1
UNION ALL SELECT 'mixed_resolution',generation_id,actor_app_user_id,NULL,NULL,NULL FROM app_private.personal_merge_mixed_resolution_requests_v1
UNION ALL SELECT 'mixed_entry_resolution',generation_id,actor_app_user_id,workspace_id,project_id,NULL FROM app_private.personal_merge_mixed_project_entry_requests_v1;

CREATE TEMP VIEW generation_proofs_0280 AS
SELECT g.*,e.actor_app_user_id AS end_actor,e.request_id AS end_request,e.project_id AS end_project,e.ended_at_utc,
  members.target_ids,manifest.fact_count AS current_fact_count,manifest.fact_fingerprint AS current_fact_fingerprint,
  (w.workspace_kind='personal' AND w.personal_owner_app_user_id=g.created_by_app_user_id
    AND e.actor_app_user_id=g.created_by_app_user_id AND e.workspace_id=g.workspace_id AND p.workspace_id=g.workspace_id
    AND e.operation='personal_target_known_source_merge_expire' AND e.reason='retention_expired' AND e.outcome='ended'
    AND e.ended_at_utc>=g.activated_at_utc
    AND e.target_count=2 AND members.member_count=2 AND members.valid_members
    AND NOT EXISTS (SELECT FROM app_private.personal_target_merge_active_members_v1 a WHERE a.generation_id=g.generation_id)
    AND manifest.fact_count IS NOT NULL) AS valid_source
FROM app_private.personal_target_merge_generations_v1 g LEFT JOIN app_data.workspaces w USING(workspace_id)
LEFT JOIN app_private.personal_target_merge_end_events_v1 e USING(generation_id)
LEFT JOIN app_data.projects p ON p.project_id=e.project_id
CROSS JOIN LATERAL (
  SELECT count(*) AS member_count,array_agg(m.promotion_target_id ORDER BY m.promotion_target_id) AS target_ids,
    bool_and((m.workspace_id=g.workspace_id AND m.target_type=g.target_type AND t.workspace_id=g.workspace_id
      AND t.target_type=g.target_type AND t.created_by_app_user_id=g.created_by_app_user_id
      AND t.status='anonymized' AND t.display_name='已匿名化对象' AND t.phone IS NULL AND t.email IS NULL
      AND t.anonymization_reason='retention_expired' AND t.anonymized_at=e.ended_at_utc) IS TRUE) AS valid_members
  FROM app_private.personal_target_merge_generation_members_v1 m LEFT JOIN app_data.promotion_targets t USING(promotion_target_id)
  WHERE m.generation_id=g.generation_id
) members
LEFT JOIN LATERAL app_private.personal_target_merge_known_source_manifest_v1(g.generation_id) manifest ON true;

-- A preview receipt can already have been removed by 0113. When present,
-- check the original two endpoints, assignments and activation interval.
-- The immutable activation request and audit still need to prove the same
-- generation, original source target IDs, owner and activation time.
CREATE TEMP VIEW activation_proofs_0280 AS
SELECT g.generation_id,g.workspace_id,g.created_by_app_user_id AS actor_id,a.request_id,a.preview_id,
  (a.actor_app_user_id=g.created_by_app_user_id AND a.workspace_id=g.workspace_id AND a.activated_at_utc=g.activated_at_utc
    AND a.retained_target_id=ANY(g.target_ids) AND a.display_name_source_target_id=ANY(g.target_ids)
    AND a.phone_source_target_id=ANY(g.target_ids) AND a.email_source_target_id=ANY(g.target_ids)
    AND audit.workspace_id=g.workspace_id AND audit.occurred_at_utc=g.activated_at_utc
    AND audit.operation='personal_target_merge_activation' AND audit.outcome='activated' AND audit.target_count=2
    AND CASE WHEN p.preview_id IS NULL THEN true ELSE
      p.actor_app_user_id=a.actor_app_user_id AND p.workspace_id=a.workspace_id
      AND p.first_target_id=ANY(g.target_ids) AND p.second_target_id=ANY(g.target_ids)
      AND p.first_target_id<>p.second_target_id AND a.activated_at_utc>=p.previewed_at_utc AND a.activated_at_utc<p.expires_at_utc
      AND first_assignment.app_user_id=a.actor_app_user_id AND first_assignment.promotion_target_id=p.first_target_id
      AND second_assignment.app_user_id=a.actor_app_user_id AND second_assignment.promotion_target_id=p.second_target_id
      AND first_assignment.assigned_at<=p.previewed_at_utc AND (first_assignment.ended_at IS NULL OR first_assignment.ended_at>p.previewed_at_utc)
      AND second_assignment.assigned_at<=p.previewed_at_utc AND (second_assignment.ended_at IS NULL OR second_assignment.ended_at>p.previewed_at_utc)
    END) AS valid_source
FROM generation_proofs_0280 g LEFT JOIN app_private.personal_target_merge_activation_requests_v1 a USING(generation_id)
LEFT JOIN app_private.personal_target_merge_activation_audit_v1 audit USING(actor_app_user_id,request_id)
LEFT JOIN app_private.personal_target_pair_preview_receipts p USING(preview_id)
LEFT JOIN app_data.promotion_target_assignments first_assignment ON first_assignment.assignment_id=p.first_assignment_id
LEFT JOIN app_data.promotion_target_assignments second_assignment ON second_assignment.assignment_id=p.second_assignment_id;

CREATE TEMP VIEW terminal_pending_0280 AS
SELECT 'contact'::text AS kind,p.pending_fact_id,p.generation_id,p.actor_app_user_id,p.workspace_id,p.project_id,
  (p.actor_app_user_id=g.created_by_app_user_id AND p.workspace_id=g.workspace_id AND project.workspace_id=p.workspace_id
    AND p.target_type=g.target_type AND e.generation_id=g.generation_id AND e.actor_app_user_id=p.actor_app_user_id
    AND e.workspace_id=p.workspace_id AND e.reason='retention_expired' AND e.operation='personal_target_known_source_merge_expire'
    AND p.staged_at_utc>=g.activated_at_utc AND p.staged_at_utc<=e.ended_at_utc
    AND purge.generation_id=p.generation_id AND purge.purged_at_utc=e.ended_at_utc AND fact.pending_fact_id IS NULL
    AND (c.app_user_id,c.workspace_id,c.project_id)=(p.actor_app_user_id,p.workspace_id,p.project_id)
    AND revision.contact_id=p.contact_id AND revision.revision_number=p.revision_number
    AND revision.revised_by_app_user_id=p.actor_app_user_id) AS valid_source
FROM app_private.personal_merge_unassigned_contact_requests_v1 p
LEFT JOIN app_private.personal_target_merge_generations_v1 g USING(generation_id)
LEFT JOIN app_private.personal_target_merge_end_events_v1 e USING(generation_id)
LEFT JOIN app_data.projects project ON project.project_id=p.project_id
LEFT JOIN app_data.contacts c ON c.contact_id=p.contact_id
LEFT JOIN app_data.contact_revisions revision ON (revision.contact_id,revision.revision_number)=(p.contact_id,p.revision_number)
LEFT JOIN app_private.personal_merge_unassigned_contact_purges_v1 purge USING(pending_fact_id)
LEFT JOIN app_data.personal_merge_unassigned_contact_facts_v1 fact USING(pending_fact_id)
UNION ALL
SELECT 'project',p.pending_fact_id,p.generation_id,p.actor_app_user_id,p.workspace_id,p.project_id,
  (p.actor_app_user_id=g.created_by_app_user_id AND p.workspace_id=g.workspace_id AND project.workspace_id=p.workspace_id
    AND p.target_type=g.target_type AND e.generation_id=g.generation_id AND e.actor_app_user_id=p.actor_app_user_id
    AND e.workspace_id=p.workspace_id AND e.reason='retention_expired' AND e.operation='personal_target_known_source_merge_expire'
    AND p.staged_at_utc>=g.activated_at_utc AND p.staged_at_utc<=e.ended_at_utc
    AND purge.generation_id=p.generation_id AND purge.purged_at_utc=e.ended_at_utc AND fact.pending_fact_id IS NULL)
FROM app_private.personal_merge_unassigned_project_relationship_requests_v1 p
LEFT JOIN app_private.personal_target_merge_generations_v1 g USING(generation_id)
LEFT JOIN app_private.personal_target_merge_end_events_v1 e USING(generation_id)
LEFT JOIN app_data.projects project ON project.project_id=p.project_id
LEFT JOIN app_private.personal_merge_unassigned_project_relationship_purges_v1 purge USING(pending_fact_id)
LEFT JOIN app_data.personal_merge_unassigned_project_relationship_facts_v1 fact USING(pending_fact_id);

CREATE FUNCTION pg_temp.bound_member_0280(generation uuid,target uuid,workspace uuid,selected uuid[])
RETURNS boolean LANGUAGE sql STABLE AS $member$
  SELECT CASE WHEN generation IS NULL THEN true ELSE generation=ANY(selected) AND EXISTS (
    SELECT FROM app_private.personal_target_merge_generation_members_v1 m JOIN app_data.promotion_targets t USING(promotion_target_id)
    WHERE m.generation_id=generation AND m.promotion_target_id=target AND m.workspace_id=workspace
      AND t.workspace_id=workspace AND m.target_type=t.target_type) END
$member$;

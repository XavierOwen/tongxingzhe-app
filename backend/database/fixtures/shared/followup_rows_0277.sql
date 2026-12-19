-- Every role takes its organization from business ancestry. The access
-- event's own workspace is retained, but a different target workspace
-- makes it unsafe to clear either side by inference.
CREATE TEMP VIEW followup_rows_0277 AS
SELECT t.tableoid AS relation_id,jsonb_build_object('promotion_target_id',t.promotion_target_id) AS row_key,
  t.workspace_id,true AS aligned,to_jsonb(t) AS document,t.ctid AS row_version
FROM app_data.promotion_targets t
UNION ALL SELECT t.tableoid,jsonb_build_object('assignment_id',t.assignment_id),p.workspace_id,p.promotion_target_id IS NOT NULL,to_jsonb(t),t.ctid
FROM app_data.promotion_target_assignments t LEFT JOIN app_data.promotion_targets p USING(promotion_target_id)
UNION ALL SELECT t.tableoid,jsonb_build_object('promotion_target_id',t.promotion_target_id),p.workspace_id,
  (p.promotion_target_id IS NOT NULL AND (t.actor_app_user_id,to_jsonb(t)->>'deleted_requester_key')
    IS NOT DISTINCT FROM (p.created_by_app_user_id,to_jsonb(p)->>'deleted_creator_key')),to_jsonb(t),t.ctid
FROM app_data.promotion_target_creation_requests t LEFT JOIN app_data.promotion_targets p USING(promotion_target_id)
UNION ALL SELECT t.tableoid,jsonb_build_object('event_id',t.event_id),t.workspace_id,t.workspace_id=p.workspace_id,to_jsonb(t),t.ctid
FROM app_data.promotion_target_access_events t LEFT JOIN app_data.promotion_targets p USING(promotion_target_id)
UNION ALL SELECT t.tableoid,jsonb_build_object('promotion_target_id',t.promotion_target_id,'project_id',t.project_id),p.workspace_id,
  p.workspace_id=j.workspace_id,to_jsonb(t),t.ctid
FROM app_data.promotion_target_project_relationships t LEFT JOIN app_data.promotion_targets p USING(promotion_target_id)
LEFT JOIN app_data.projects j USING(project_id)
UNION ALL SELECT t.tableoid,jsonb_build_object('promotion_target_id',t.promotion_target_id,'project_id',t.project_id,'revision_number',t.revision_number),
  p.workspace_id,p.workspace_id=j.workspace_id AND (t.resolved_conflict_id IS NULL OR (c.promotion_target_id,c.project_id)=(t.promotion_target_id,t.project_id)),to_jsonb(t),t.ctid
FROM app_data.promotion_target_relationship_revisions t LEFT JOIN app_data.promotion_targets p USING(promotion_target_id)
LEFT JOIN app_data.projects j USING(project_id) LEFT JOIN app_data.promotion_target_relationship_conflicts c ON c.conflict_id=t.resolved_conflict_id
UNION ALL SELECT t.tableoid,jsonb_build_object('conflict_id',t.conflict_id),p.workspace_id,p.workspace_id=j.workspace_id,to_jsonb(t),t.ctid
FROM app_data.promotion_target_relationship_conflicts t LEFT JOIN app_data.promotion_targets p USING(promotion_target_id)
LEFT JOIN app_data.projects j USING(project_id)
UNION ALL SELECT t.tableoid,jsonb_build_object('conflict_id',t.conflict_id),p.workspace_id,p.workspace_id=j.workspace_id
  AND EXISTS (SELECT FROM app_data.promotion_target_relationship_revisions v WHERE
    (v.promotion_target_id,v.project_id,v.revision_number)=(c.promotion_target_id,c.project_id,t.resolved_revision)),to_jsonb(t),t.ctid
FROM app_data.promotion_target_relationship_conflict_resolutions t LEFT JOIN app_data.promotion_target_relationship_conflicts c USING(conflict_id)
LEFT JOIN app_data.promotion_targets p ON p.promotion_target_id=c.promotion_target_id LEFT JOIN app_data.projects j ON j.project_id=c.project_id
UNION ALL SELECT t.tableoid,jsonb_build_object('project_id',t.project_id,'stage',t.stage),j.workspace_id,j.project_id IS NOT NULL,to_jsonb(t),t.ctid
FROM app_data.promotion_target_stage_aliases t LEFT JOIN app_data.projects j USING(project_id)
UNION ALL SELECT t.tableoid,jsonb_build_object('relationship_id',t.relationship_id),t.workspace_id,
  t.workspace_id=p.workspace_id AND t.workspace_id=i.workspace_id AND p.target_type='person' AND i.target_type='institution',to_jsonb(t),t.ctid
FROM app_data.promotion_target_institution_relationships t LEFT JOIN app_data.promotion_targets p ON p.promotion_target_id=t.person_target_id
LEFT JOIN app_data.promotion_targets i ON i.promotion_target_id=t.institution_target_id
UNION ALL SELECT t.tableoid,jsonb_build_object('relationship_id',t.relationship_id,'revision_number',t.revision_number),r.workspace_id,
  r.workspace_id=p.workspace_id AND r.workspace_id=i.workspace_id AND p.target_type='person' AND i.target_type='institution',to_jsonb(t),t.ctid
FROM app_data.promotion_target_institution_relation_revisions t LEFT JOIN app_data.promotion_target_institution_relationships r USING(relationship_id)
LEFT JOIN app_data.promotion_targets p ON p.promotion_target_id=r.person_target_id LEFT JOIN app_data.promotion_targets i ON i.promotion_target_id=r.institution_target_id
UNION ALL SELECT t.tableoid,jsonb_build_object('workspace_id',t.workspace_id),t.workspace_id,true,to_jsonb(t),t.ctid
FROM app_data.promotion_target_retention_policies t
UNION ALL SELECT t.tableoid,jsonb_build_object('event_id',t.event_id),t.workspace_id,t.workspace_id=p.workspace_id,to_jsonb(t),t.ctid
FROM app_data.promotion_target_retention_events t LEFT JOIN app_data.promotion_targets p USING(promotion_target_id);

CREATE TEMP VIEW role_rows_0277 AS
SELECT r.*,spec.actor_column,spec.key_column,
  (r.document->>spec.actor_column)::uuid AS actor_id,(r.document->>spec.key_column)::uuid AS deleted_key
FROM followup_rows_0277 r JOIN roles_0277 spec ON spec.relation=r.relation_id;

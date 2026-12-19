CREATE TEMP TABLE roles_0277 AS
SELECT ('app_data.'||relation_name)::regclass AS relation,actor_column,key_column
FROM (VALUES
  ('promotion_targets','created_by_app_user_id','deleted_creator_key'),
  ('promotion_target_assignments','app_user_id','deleted_assignee_key'),
  ('promotion_target_assignments','assigned_by_app_user_id','deleted_assigner_key'),
  ('promotion_target_creation_requests','actor_app_user_id','deleted_requester_key'),
  ('promotion_target_access_events','actor_app_user_id','deleted_access_actor_key'),
  ('promotion_target_project_relationships','established_by_app_user_id','deleted_establisher_key'),
  ('promotion_target_project_relationships','updated_by_app_user_id','deleted_updater_key'),
  ('promotion_target_relationship_revisions','changed_by_app_user_id','deleted_editor_key'),
  ('promotion_target_relationship_conflicts','created_by_app_user_id','deleted_creator_key'),
  ('promotion_target_relationship_conflict_resolutions','resolved_by_app_user_id','deleted_resolver_key'),
  ('promotion_target_stage_aliases','updated_by_app_user_id','deleted_updater_key'),
  ('promotion_target_institution_relationships','created_by_app_user_id','deleted_creator_key'),
  ('promotion_target_institution_relationships','updated_by_app_user_id','deleted_updater_key'),
  ('promotion_target_institution_relation_revisions','changed_by_app_user_id','deleted_editor_key'),
  ('promotion_target_retention_policies','updated_by_app_user_id','deleted_updater_key'),
  ('promotion_target_retention_events','actor_app_user_id','deleted_retention_actor_key')
) columns(relation_name,actor_column,key_column);

CREATE TEMP VIEW schema_0277 AS
WITH relations AS (SELECT DISTINCT relation::oid AS id FROM roles_0277
  UNION SELECT 'app_data.organization_memberships'::regclass
  UNION SELECT 'app_data.projects'::regclass)
SELECT
  (SELECT jsonb_agg(to_jsonb(a) ORDER BY attrelid,attnum) FROM pg_attribute a JOIN relations r ON r.id=a.attrelid) AS columns,
  (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.oid) FROM pg_constraint c JOIN relations r ON r.id=c.conrelid) AS constraints,
  (SELECT jsonb_agg(to_jsonb(i) ORDER BY i.indexrelid) FROM pg_index i JOIN relations r ON r.id=i.indrelid) AS indexes,
  (SELECT jsonb_agg(to_jsonb(g) ORDER BY g.oid) FROM pg_trigger g JOIN relations r ON r.id=g.tgrelid) AS triggers,
  (SELECT jsonb_agg((to_jsonb(p)-'proargdefaults')||jsonb_build_object('arguments',pg_get_function_arguments(p.oid))
    ORDER BY p.oid) FROM pg_proc p WHERE p.proname LIKE '%promotion_target%'
      OR p.oid IN ('app_private.protect_membership_history_v1()'::regprocedure,
        'app_private.finalize_organization_purge_v1(uuid,uuid)'::regprocedure)) AS routines;
CREATE TEMP TABLE schema_before_0277 AS TABLE schema_0277;

\ir legacy_publisher_catalog_0275.sql
\ir report_audit_catalog_0274.sql

-- The same candidate row representation covers these additional roles.
-- The old time-zone writer has a project and a requester, but no member key.
INSERT INTO history_relations_0275
SELECT ('app_private.management_'||family||'_week_v2_releases')::regclass,'release_request_id','requested_by_app_user_id','week',family,true,
  'app_private.reject_management_report_history_mutation()'::regprocedure FROM families_0275
UNION ALL SELECT relation,id_column,'requested_by_app_user_id','access',report_family,true,
  'app_private.reject_management_report_history_mutation()'::regprocedure FROM audit_relations_0274
UNION ALL SELECT 'app_private.management_follow_up_consent_opt_in_versions'::regclass,'request_id','requested_by_app_user_id','opt_in',NULL,true,
  'app_private.reject_management_follow_up_consent_opt_in_mutation_v1()'::regprocedure
UNION ALL SELECT 'app_private.project_reporting_time_zone_versions'::regclass,'change_request_id','requested_by_app_user_id','zone',NULL,false,
  'app_private.reject_project_reporting_time_zone_mutation_v1()'::regprocedure;

CREATE TEMP VIEW schema_0276 AS
WITH relations AS (SELECT relation::oid AS id FROM history_relations_0275
  UNION ALL SELECT 'app_data.organization_memberships'::regclass)
SELECT
 (SELECT jsonb_agg(to_jsonb(a) ORDER BY attrelid,attnum) FROM pg_attribute a JOIN relations t ON t.id=a.attrelid) AS columns,
 (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.oid) FROM pg_constraint c JOIN relations t ON t.id=c.conrelid) AS constraints,
 (SELECT jsonb_agg(to_jsonb(tg) ORDER BY tg.oid) FROM pg_trigger tg JOIN relations t ON t.id=tg.tgrelid) AS triggers,
 (SELECT jsonb_agg((to_jsonb(p)-'proargdefaults')||jsonb_build_object('arguments',pg_get_function_arguments(p.oid))
   ORDER BY p.oid) FROM pg_proc p WHERE p.pronamespace='app_private'::regnamespace
   AND (proname LIKE '%management%' OR proname LIKE '%snapshot%' OR proname LIKE '%reporting_time_zone%' OR proname IN (
     'protect_membership_history_v1','finalize_organization_purge_v1'))) AS routines;
CREATE TEMP TABLE schema_before_0276 AS TABLE schema_0276;

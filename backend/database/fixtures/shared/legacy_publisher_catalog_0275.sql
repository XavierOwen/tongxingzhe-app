CREATE TEMP TABLE families_0275 AS
SELECT family,release_function,report_id,replacement_function,read_function,directory_function,reason,
  ('app_private.'||attempt_table)::regclass AS attempt_relation,('app_private.'||replacement_table)::regclass AS replacement_relation
FROM (VALUES
  ('channel','release_management_report_snapshot_v2','contact_sessions_by_channel_two_periods',
    'declare_management_report_snapshot_replacement_v1','read_authorized_management_report_snapshot_v1','list_authorized_management_report_snapshots_v1','contact_revision',
    'management_report_release_v2_attempts','management_report_snapshot_replacements'),
  ('current_city','release_management_current_city_report_snapshot_v1','contact_sessions_by_current_city_two_periods',
    'declare_management_current_city_snapshot_replacement_v1','read_authorized_management_current_city_report_snapshot_v1','list_authorized_management_current_city_report_snapshots_v1','late_accepted_data',
    'management_current_city_report_release_attempts','management_current_city_report_snapshot_replacements'),
  ('interest','release_management_interest_report_snapshot_v1','contact_sessions_by_interest_level_two_periods',
    'declare_management_interest_snapshot_replacement_v1','read_authorized_management_interest_report_snapshot_v1','list_authorized_management_interest_report_snapshots_v1','late_accepted_data',
    'management_interest_report_release_attempts','management_interest_report_snapshot_replacements'),
  ('original_region','release_management_original_region_report_snapshot_v1','contact_sessions_by_original_region_two_periods',
    'declare_management_original_region_snapshot_replacement_v1','read_authorized_management_original_region_report_snapshot_v1','list_authorized_management_original_region_report_snapshots_v1','late_accepted_data',
    'management_original_region_report_release_attempts','management_original_region_report_snapshot_replacements'),
  ('consent','release_management_follow_up_consent_ratio_report_snapshot_v1','contact_target_follow_up_consent_ratio_two_periods',
    'declare_management_follow_up_consent_snapshot_replacement_v1','read_authorized_management_follow_up_consent_report_snapshot_v1','list_authorized_management_follow_up_consent_snapshots_v1','late_accepted_data',
    'management_follow_up_consent_report_release_attempts','management_follow_up_consent_ratio_report_snapshot_replacements')
) spec(family,release_function,report_id,replacement_function,read_function,directory_function,reason,attempt_table,replacement_table);

CREATE TEMP TABLE history_relations_0275 AS
SELECT attempt_relation AS relation,'release_request_id'::text AS id_column,'requested_by_app_user_id'::text AS actor_column,'attempt'::text AS kind,family,true AS has_membership,
  CASE WHEN family='current_city' THEN 'app_private.reject_management_current_city_report_release_mutation()'::regprocedure
    ELSE 'app_private.reject_management_report_history_mutation()'::regprocedure END AS history_guard FROM families_0275
UNION ALL SELECT replacement_relation,'replacement_request_id','requested_by_app_user_id','replacement',family,true,
  'app_private.reject_management_report_history_mutation()'::regprocedure FROM families_0275
UNION ALL SELECT 'app_private.management_report_snapshots'::regclass,'snapshot_id','created_by_app_user_id','snapshot',NULL,false,'app_private.reject_management_report_history_mutation()'::regprocedure
UNION ALL SELECT 'app_private.management_report_release_attempts'::regclass,'release_request_id','requested_by_app_user_id','delegated','channel',false,'app_private.reject_management_report_history_mutation()'::regprocedure;

CREATE TEMP TABLE audit_relations_0274 AS
SELECT ('app_private.'||relation_name)::regclass AS relation, id_column,
  capability, report_family
FROM (VALUES
  ('management_report_snapshot_access_events','access_event_id','view_anonymous_analytics','channel'),
  ('management_report_snapshot_directory_access_events','access_event_id','view_anonymous_analytics',NULL),
  ('management_current_city_report_snapshot_access_events','access_event_id','view_anonymous_analytics','current_city'),
  ('management_current_city_report_snapshot_directory_access_events','access_event_id','view_anonymous_analytics',NULL),
  ('management_interest_report_snapshot_access_events','access_event_id','view_anonymous_analytics','interest'),
  ('management_interest_report_snapshot_directory_access_events','access_event_id','view_anonymous_analytics',NULL),
  ('management_original_region_report_snapshot_access_events','access_event_id','view_anonymous_analytics','original_region'),
  ('management_original_region_snapshot_directory_access_events','access_event_id','view_anonymous_analytics',NULL),
  ('management_follow_up_consent_report_snapshot_access_events','access_event_id','view_anonymous_analytics','consent'),
  ('management_follow_up_consent_snapshot_directory_access_events','access_event_id','view_anonymous_analytics',NULL),
  ('management_report_snapshot_export_events','export_event_id','export_management_reports','channel'),
  ('deidentified_location_anomaly_access_events','access_event_id','view_deidentified_anomalies',NULL)
) spec(relation_name,id_column,capability,report_family);

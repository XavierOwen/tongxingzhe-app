\ir legacy_publisher_comparisons_0275.sql
DO $replay$
DECLARE r record; original text;
BEGIN
  FOR r IN SELECT 'release_management_'||family||'_week_v2' AS routine,'existing_release.requested_by_app_user_id <> requested_app_user_id' AS anchor,
    'existing_release.requested_by_app_user_id IS DISTINCT FROM requested_app_user_id' AS replacement FROM families_0275
    UNION ALL SELECT 'configure_project_reporting_time_zone_v1','replay_version.requested_by_app_user_id <> requested_app_user_id',
      'replay_version.requested_by_app_user_id IS DISTINCT FROM requested_app_user_id'
    UNION ALL SELECT 'configure_management_follow_up_consent_opt_in_v1','replay_version.requested_by_app_user_id <> trusted_app_user_id',
      'replay_version.requested_by_app_user_id IS DISTINCT FROM trusted_app_user_id' LOOP
    SELECT pg_get_functiondef(oid) INTO STRICT original FROM pg_proc WHERE pronamespace='app_private'::regnamespace AND proname=r.routine;
    IF length(original)-length(replace(original,r.anchor,''))<>length(r.anchor)
    THEN RAISE EXCEPTION '0276 configuration/week replay comparison drift in %',r.routine; END IF;
    EXECUTE replace(original,r.anchor,r.replacement);
  END LOOP;
END
$replay$;

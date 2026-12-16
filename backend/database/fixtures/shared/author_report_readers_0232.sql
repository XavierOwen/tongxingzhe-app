\set ON_ERROR_STOP on
SAVEPOINT before_report_reader_changes;
-- Only the isolated fixture transaction can see the new column. Exercise the
-- actual five builder bodies and their existing invoker roles.
DO $builders$
DECLARE
  builder regprocedure;
  anchor constant text := 'contact_row.app_user_id::text AS contributor_key';
  replacement constant text := 'coalesce(contact_row.app_user_id::text, ''deleted:'' || contact_row.deleted_author_key::text) AS contributor_key';
  definition text;
  owner_name name;
BEGIN
  FOREACH builder IN ARRAY ARRAY[
    'app_private.build_management_contact_session_report_v1(uuid,jsonb,text,timestamptz)'::regprocedure,
    'app_private.build_management_interest_distribution_report_v1(uuid,jsonb,text,timestamptz,jsonb)'::regprocedure,
    'app_private.build_management_current_city_contact_session_report_v1(uuid,jsonb,text,timestamptz,jsonb)'::regprocedure,
    'app_private.build_management_original_region_contact_session_report_v1(uuid,jsonb,text,timestamptz,jsonb)'::regprocedure,
    'app_private.build_management_follow_up_consent_ratio_report_v1(uuid,uuid,text,timestamptz,integer)'::regprocedure
  ] LOOP
    SELECT pg_get_functiondef(oid),pg_get_userbyid(proowner) INTO STRICT definition,owner_name
    FROM pg_proc WHERE oid=builder;
    IF length(definition)-length(replace(definition,anchor,''))<>length(anchor)
    THEN RAISE EXCEPTION 'unexpected contributor expression in %',builder; END IF;
    IF NOT has_column_privilege(owner_name,'app_data.contacts','deleted_author_key','SELECT') THEN
      EXECUTE format('GRANT SELECT (deleted_author_key) ON app_data.contacts TO %I',owner_name);
    END IF;
    EXECUTE replace(definition,anchor,replacement);
  END LOOP;
END
$builders$;

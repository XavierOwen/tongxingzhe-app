CREATE FUNCTION pg_temp.patch_legacy_finalizer_0275(archived_match text) RETURNS void LANGUAGE plpgsql AS $provenance$
DECLARE
  original text:=pg_get_functiondef('app_private.finalize_organization_purge_v1(uuid,uuid)'::regprocedure);
  identity_anchor constant text:=$old$om.app_user_id=coalesce(to_jsonb(t)->>''requested_by_app_user_id'',to_jsonb(t)->>''app_user_id'')::uuid$old$;
  purge_anchor constant text:=$old$  UPDATE app_private.organization_deletion_current SET status='purging'$old$;
  proof_template constant text:=$proof$
  IF EXISTS (
    WITH attempts AS (%1$s)
    SELECT FROM app_private.management_report_snapshots s LEFT JOIN attempts a
      ON a.release_request_id=s.release_request_id OR a.released_snapshot_id=s.snapshot_id
    WHERE s.project_id=ANY(project_ids) AND (s.deleted_author_key IS NOT NULL OR a.deleted_author_key IS NOT NULL)
      AND (a.requested_by_app_user_id IS NULL AND s.created_by_app_user_id IS NULL
        AND a.deleted_author_key=s.deleted_author_key AND s.deleted_author_key IS NOT NULL
        AND a.release_request_id=s.release_request_id AND a.released_snapshot_id=s.snapshot_id AND a.project_id=s.project_id
        AND a.report_id=s.report_id AND a.report_version=s.report_version AND a.release_lineage_id=s.release_lineage_id
        AND a.query_fingerprint=s.query_fingerprint AND a.reporting_time_zone=s.reporting_time_zone AND a.data_cutoff_utc=s.data_cutoff_utc
        AND a.compared_snapshot_id IS NOT DISTINCT FROM s.previous_snapshot_id
        AND a.result_status IN ('approved_baseline','approved') AND a.reason_codes='[]'::jsonb) IS NOT TRUE
  ) OR EXISTS (
    WITH attempts AS (%1$s)
    SELECT FROM attempts a LEFT JOIN app_private.management_report_snapshots s
      ON s.snapshot_id=a.released_snapshot_id AND s.project_id=a.project_id AND s.release_request_id=a.release_request_id
    WHERE a.project_id=ANY(project_ids) AND a.deleted_author_key IS NOT NULL AND a.result_status IN ('approved_baseline','approved')
      AND (s.created_by_app_user_id IS NULL AND s.deleted_author_key=a.deleted_author_key) IS NOT TRUE
  ) OR EXISTS (
    SELECT FROM app_private.management_report_release_attempts d
    LEFT JOIN app_private.management_report_release_v2_attempts a ON a.delegated_release_request_id=d.release_request_id OR a.release_request_id=d.release_request_id
    WHERE d.project_id=ANY(project_ids) AND (d.deleted_author_key IS NOT NULL OR a.deleted_author_key IS NOT NULL)
      AND (d.requested_by_app_user_id IS NULL AND a.requested_by_app_user_id IS NULL AND d.deleted_author_key IS NOT NULL
        AND d.deleted_author_key=a.deleted_author_key AND a.release_request_id=d.release_request_id
        AND a.delegated_release_request_id=d.release_request_id AND a.project_id=d.project_id
        AND a.report_id=d.report_id AND a.report_version=d.report_version AND a.release_lineage_id=d.release_lineage_id
        AND a.query_fingerprint=d.query_fingerprint AND a.reporting_time_zone=d.reporting_time_zone AND a.data_cutoff_utc=d.data_cutoff_utc
        AND a.compared_snapshot_id IS NOT DISTINCT FROM d.compared_snapshot_id
        AND a.released_snapshot_id IS NOT DISTINCT FROM d.released_snapshot_id
        AND a.result_status=d.result_status AND a.reason_codes=d.reason_codes) IS NOT TRUE
  ) OR EXISTS (
    SELECT FROM app_private.management_report_release_v2_attempts a LEFT JOIN app_private.management_report_release_attempts d
      ON d.release_request_id=a.delegated_release_request_id AND d.project_id=a.project_id
    WHERE a.project_id=ANY(project_ids) AND a.deleted_author_key IS NOT NULL AND a.delegated_release_request_id IS NOT NULL
      AND (d.requested_by_app_user_id IS NULL AND d.deleted_author_key=a.deleted_author_key) IS NOT TRUE
  ) THEN RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='0275 organization purge legacy publisher mismatch'; END IF;
$proof$;
  attempt_query text;
BEGIN
  IF length(original)-length(replace(original,identity_anchor,''))<>length(identity_anchor)
    OR length(original)-length(replace(original,purge_anchor,''))<>length(purge_anchor)
  THEN RAISE EXCEPTION '0275 organization finalizer anchors changed'; END IF;
  SELECT string_agg(format('SELECT release_request_id,project_id,released_snapshot_id,compared_snapshot_id,
    requested_by_app_user_id,deleted_author_key,report_id,report_version,release_lineage_id,query_fingerprint,reporting_time_zone,
    data_cutoff_utc,result_status,reason_codes FROM %s',attempt_relation),' UNION ALL ' ORDER BY family)
  INTO STRICT attempt_query FROM families_0275;
  original:=replace(original,identity_anchor,'('||identity_anchor||archived_match||')');
  EXECUTE replace(original,purge_anchor,format(proof_template,attempt_query)||purge_anchor);
END
$provenance$;

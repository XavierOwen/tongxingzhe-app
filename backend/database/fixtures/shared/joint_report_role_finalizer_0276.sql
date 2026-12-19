-- Reuse the legacy snapshot/delegate check and extend the same typed member
-- comparison to current-calendar releases, access and configuration history.
\ir legacy_publisher_finalizer_0275.sql
SELECT pg_temp.patch_legacy_finalizer_0275($new$
  OR (om.app_user_id IS NULL AND om.deleted_author_key IS NOT NULL
    AND to_jsonb(t)->>''requested_by_app_user_id'' IS NULL AND to_jsonb(t)->>''app_user_id'' IS NULL
    AND om.deleted_author_key=(to_jsonb(t)->>''deleted_author_key'')::uuid AND om.inactive_from_utc<=now()
    AND EXISTS (SELECT 1 FROM app_data.project_memberships pm
      CROSS JOIN LATERAL (SELECT coalesce((to_jsonb(t)->>''authorization_reference_at_utc'')::timestamptz,
        (to_jsonb(t)->>''requested_at_utc'')::timestamptz,(to_jsonb(t)->>''data_cutoff_utc'')::timestamptz) AS reference_at) a
      JOIN app_data.management_report_capability_grants g ON g.capability_grant_id=
        coalesce((to_jsonb(t)->>''capability_grant_id'')::uuid,(to_jsonb(t)->>''export_capability_grant_id'')::uuid)
      WHERE pm.organization_membership_id=om.organization_membership_id AND pm.project_id=t.project_id
        AND pm.project_membership_id=(to_jsonb(t)->>''project_membership_id'')::uuid AND g.project_membership_id=pm.project_membership_id
        AND pm.inactive_from_utc<=now() AND g.inactive_from_utc<=now()
        AND a.reference_at>=greatest(om.active_from_utc,pm.active_from_utc,g.active_from_utc)
        AND a.reference_at<least(om.inactive_from_utc,pm.inactive_from_utc,g.inactive_from_utc)
        AND CASE WHEN to_jsonb(t) ? ''export_capability_grant_id'' THEN
          g.capability_id=''export_management_reports''
          AND EXISTS (SELECT 1 FROM app_data.management_report_capability_grants vg
            WHERE vg.capability_grant_id=(to_jsonb(t)->>''view_capability_grant_id'')::uuid
              AND vg.project_membership_id=pm.project_membership_id AND vg.capability_id=''view_anonymous_analytics''
              AND vg.inactive_from_utc<=now() AND tstzrange(vg.active_from_utc,vg.inactive_from_utc,''[)'') @> a.reference_at)
        ELSE g.capability_id=coalesce(to_jsonb(t)->>''capability_id'',''release_management_reports'')
          AND g.capability_id IN (''release_management_reports'',''view_anonymous_analytics'',''view_deidentified_anomalies'') END))
$new$);

-- The zone record has no original member FK. Check only that a candidate
-- deleted key refers to the same project's organization, without claiming
-- historical membership authorization for that older request contract.
DO $zone_proof$
DECLARE original text:=pg_get_functiondef('app_private.finalize_organization_purge_v1(uuid,uuid)'::regprocedure);
  anchor constant text:=$old$  UPDATE app_private.organization_deletion_current SET status='purging'$old$;
  proof constant text:=$new$
  IF EXISTS (SELECT FROM app_private.project_reporting_time_zone_versions z
    WHERE z.project_id=ANY(project_ids) AND z.deleted_author_key IS NOT NULL
      AND NOT EXISTS (SELECT FROM app_data.organization_memberships om
        WHERE om.organization_workspace_id=requested_organization_workspace_id
          AND om.app_user_id IS NULL AND om.deleted_author_key=z.deleted_author_key AND om.inactive_from_utc<=now()))
  THEN RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='0276 organization purge time-zone identity mismatch'; END IF;
$new$;
BEGIN
  IF length(original)-length(replace(original,anchor,''))<>length(anchor) THEN RAISE EXCEPTION '0276 finalizer anchor drift'; END IF;
  EXECUTE replace(original,anchor,proof||anchor);
END
$zone_proof$;

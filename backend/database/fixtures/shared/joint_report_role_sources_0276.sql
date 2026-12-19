-- Reuse the actual legacy snapshot source checks, then independently check
-- the roles that were not present in the legacy publisher experiment.
CREATE TEMP VIEW additional_authorization_0276 AS
WITH evidence AS (
  SELECT h.*,coalesce((document->>'authorization_reference_at_utc')::timestamptz,
    (document->>'requested_at_utc')::timestamptz,(document->>'data_cutoff_utc')::timestamptz) AS reference_at,
    coalesce((document->>'capability_grant_id')::uuid,(document->>'export_capability_grant_id')::uuid) AS primary_grant,
    (document->>'view_capability_grant_id')::uuid AS view_grant,
    CASE WHEN h.kind='access' THEN audit.capability ELSE 'release_management_reports' END AS required_capability
  FROM history_0275 h LEFT JOIN audit_relations_0274 audit ON audit.relation=h.relation_id
  WHERE h.kind IN ('week','access','opt_in')
)
SELECT a.*,m.app_user_id AS member_actor,pm_owner.app_user_id AS project_actor,g_owner.app_user_id AS grant_actor,
  vg_owner.app_user_id AS view_actor,
  ((document->>'organization_workspace_id')::uuid=a.workspace_id AND m.organization_workspace_id=a.workspace_id
    AND pm.organization_membership_id=m.organization_membership_id AND pm.project_id=a.project_id
    AND g.project_membership_id=pm.project_membership_id AND g.capability_id=a.required_capability
    AND (m.app_user_id,m.deleted_author_key) IS NOT DISTINCT FROM (a.actor_id,a.deleted_author_key)
    AND tstzrange(m.active_from_utc,m.inactive_from_utc,'[)') @> a.reference_at
    AND tstzrange(pm.active_from_utc,pm.inactive_from_utc,'[)') @> a.reference_at
    AND tstzrange(g.active_from_utc,g.inactive_from_utc,'[)') @> a.reference_at
    AND CASE WHEN a.required_capability='export_management_reports'
      THEN vg.project_membership_id=pm.project_membership_id AND vg.capability_id='view_anonymous_analytics'
        AND tstzrange(vg.active_from_utc,vg.inactive_from_utc,'[)') @> a.reference_at
      WHEN kind='week' THEN c.release_family_id=
        (CASE WHEN a.family='consent' THEN 'follow_up_consent_ratio' ELSE a.family END)||'_management_report_week_v2_release'
      ELSE a.document->>'capability_id'=a.required_capability END
    AND CASE WHEN a.kind<>'access' OR a.family IS NULL THEN true
      WHEN a.document->>'result_status'='not_found' THEN document->>'resolved_snapshot_id' IS NULL AND NOT EXISTS (
        SELECT FROM app_private.management_report_snapshots s WHERE s.project_id=a.project_id
          AND s.snapshot_id=(a.document->>'requested_snapshot_id')::uuid)
      ELSE rs.project_id=a.project_id AND rs.snapshot_id=(a.document->>'requested_snapshot_id')::uuid
      END) AS valid_source,
  (m.inactive_from_utc<=now() AND pm.inactive_from_utc<=now() AND g.inactive_from_utc<=now()
    AND (a.required_capability<>'export_management_reports' OR vg.inactive_from_utc<=now())) AS ended
FROM evidence a
LEFT JOIN app_data.organization_memberships m ON m.organization_membership_id=(a.document->>'organization_membership_id')::uuid
LEFT JOIN app_data.project_memberships pm ON pm.project_membership_id=(a.document->>'project_membership_id')::uuid
LEFT JOIN app_data.organization_memberships pm_owner ON pm_owner.organization_membership_id=pm.organization_membership_id
LEFT JOIN app_data.management_report_capability_grants g ON g.capability_grant_id=a.primary_grant
LEFT JOIN app_data.project_memberships g_pm ON g_pm.project_membership_id=g.project_membership_id
LEFT JOIN app_data.organization_memberships g_owner ON g_owner.organization_membership_id=g_pm.organization_membership_id
LEFT JOIN app_data.management_report_capability_grants vg ON vg.capability_grant_id=a.view_grant
LEFT JOIN app_data.project_memberships vg_pm ON vg_pm.project_membership_id=vg.project_membership_id
LEFT JOIN app_data.organization_memberships vg_owner ON vg_owner.organization_membership_id=vg_pm.organization_membership_id
LEFT JOIN app_private.management_report_snapshots rs ON rs.snapshot_id=(a.document->>'resolved_snapshot_id')::uuid
LEFT JOIN app_private.management_report_release_request_claims c ON c.release_request_id=a.row_id;

-- This is a key/scope check, not historical time-zone authorization: the
-- old time-zone table never captured a member/permission reference.
CREATE TEMP VIEW zone_scope_0276 AS
SELECT h.*,w.workspace_kind,
  (w.workspace_kind='organization' AND EXISTS (SELECT FROM app_data.organization_memberships m
    WHERE m.organization_workspace_id=h.workspace_id
      AND ((h.actor_id IS NOT NULL AND m.app_user_id=h.actor_id)
        OR (h.actor_id IS NULL AND h.deleted_author_key IS NOT NULL AND m.app_user_id IS NULL
          AND m.deleted_author_key=h.deleted_author_key AND m.inactive_from_utc<=now())))) AS valid_key_scope
FROM history_0275 h LEFT JOIN app_data.workspaces w USING(workspace_id) WHERE h.kind='zone';

CREATE FUNCTION pg_temp.unlink_report_roles_0276(actor uuid,cycle_id uuid) RETURNS integer
LANGUAGE plpgsql AS $joint$
DECLARE affected integer; member_ids uuid[];
BEGIN
  PERFORM app_private.lock_due_account_cycle_v1(actor,cycle_id);
  IF EXISTS (SELECT FROM additional_authorization_0276 a WHERE actor IN (a.actor_id,a.member_actor,a.project_actor,a.grant_actor,a.view_actor)
      AND (a.valid_source AND a.ended) IS NOT TRUE)
    OR EXISTS (SELECT FROM zone_scope_0276 z WHERE z.actor_id=actor AND z.valid_key_scope IS NOT TRUE)
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0276 inconsistent report role source'; END IF;

  -- The legacy candidate processes the union of all listed relations with
  -- a single mapping. No role re-identifies the actor after its member was
  -- replaced, and no old account to key mapping is retained.
  SELECT array_agg(organization_membership_id) INTO member_ids
    FROM app_data.organization_memberships WHERE app_user_id=actor;
  affected:=pg_temp.unlink_legacy_publisher_0275(actor,cycle_id);
  -- Check the transformed identities and their references, including a
  -- mis-scoped row pointing at one of these keys. Other archived histories
  -- may predate this experiment and are outside its candidate contract.
  IF EXISTS (SELECT FROM additional_authorization_0276 a
      WHERE a.deleted_author_key IN (
        SELECT m.deleted_author_key FROM app_data.organization_memberships m
        WHERE m.organization_membership_id=ANY(member_ids))
        AND (a.valid_source AND a.ended) IS NOT TRUE)
    OR EXISTS (SELECT FROM zone_scope_0276 z WHERE z.deleted_author_key IN (
        SELECT m.deleted_author_key FROM app_data.organization_memberships m
        WHERE m.organization_membership_id=ANY(member_ids))
        AND z.valid_key_scope IS NOT TRUE)
  THEN RAISE EXCEPTION '0276 incomplete joint report roles'; END IF;
  RETURN affected;
END
$joint$;

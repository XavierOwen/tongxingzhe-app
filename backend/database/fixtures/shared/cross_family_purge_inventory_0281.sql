CREATE TEMP VIEW surviving_0281 AS
WITH member_rows AS (SELECT m.* FROM app_data.organization_memberships m JOIN scope_0275 s ON s.other_org_id=m.organization_workspace_id),
 project_members AS (SELECT p.* FROM app_data.project_memberships p JOIN member_rows USING(organization_membership_id))
SELECT jsonb_build_array(
  (SELECT to_jsonb(w) FROM app_data.workspaces w JOIN scope_0275 s ON s.other_org_id=w.workspace_id),
  (SELECT jsonb_agg(m ORDER BY organization_membership_id) FROM member_rows m),
  (SELECT jsonb_agg(p ORDER BY project_membership_id) FROM project_members p),
  (SELECT jsonb_agg(g ORDER BY capability_grant_id) FROM app_data.management_report_capability_grants g JOIN project_members USING(project_membership_id)),
  (SELECT jsonb_agg(o ORDER BY organization_owner_assignment_id) FROM app_data.organization_owner_assignments o JOIN member_rows USING(organization_membership_id)),
  (SELECT jsonb_agg(h.document ORDER BY relation_id,row_id) FROM history_0275 h JOIN scope_0275 s ON s.other_org_id=h.workspace_id),
  (SELECT jsonb_agg(r ORDER BY relation_id,row_key) FROM followup_rows_0277 r
    WHERE workspace_id IN (SELECT other_org_id FROM scope_0275 UNION ALL SELECT workspace_id FROM personal_controls_0277 c JOIN scope_0275 s ON s.owner_id=c.actor_id)),
  (SELECT jsonb_agg(r ORDER BY relation_id,row_key) FROM contact_roles_0281 r JOIN scope_0275 s ON s.other_org_id=r.workspace_id),
  (SELECT jsonb_agg(p ORDER BY source_id) FROM app_data.contact_location_provenance p JOIN app_data.contacts c USING(contact_id)
    JOIN scope_0275 s ON s.other_org_id=c.workspace_id),
  (SELECT jsonb_agg(c ORDER BY release_request_id) FROM app_private.management_report_release_request_claims c
    WHERE EXISTS (SELECT FROM history_0275 h JOIN scope_0275 s ON s.other_org_id=h.workspace_id
      WHERE c.release_request_id=h.row_id AND h.kind IN ('attempt','replacement','week','opt_in','zone')))
) AS history;
CREATE TEMP TABLE surviving_before_0281 AS TABLE surviving_0281;

CREATE TEMP TABLE expected_claims_0281 AS
SELECT h.row_id AS request_id,CASE h.kind
  WHEN 'attempt' THEN (CASE WHEN h.family='consent' THEN 'follow_up_consent_ratio' ELSE h.family END)||'_management_report_snapshot_release'
  WHEN 'replacement' THEN CASE WHEN h.family='channel' THEN 'management-report-snapshot-replacement-request'
    ELSE (CASE WHEN h.family='consent' THEN 'follow_up_consent_ratio' ELSE h.family END)||'_management_report_snapshot_replacement' END
  WHEN 'week' THEN (CASE WHEN h.family='consent' THEN 'follow_up_consent_ratio' ELSE h.family END)||'_management_report_week_v2_release'
  WHEN 'opt_in' THEN 'management-follow-up-consent-opt-in-request'
  WHEN 'zone' THEN 'project-reporting-time-zone-change-request' END AS claim_family
FROM history_0275 h JOIN scope_0275 s ON s.org_id=h.workspace_id WHERE h.kind IN ('attempt','replacement','week','opt_in','zone');

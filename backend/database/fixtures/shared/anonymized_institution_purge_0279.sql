CREATE TEMP VIEW completions_0279 AS
SELECT to_jsonb(w) AS workspace,to_jsonb(m) AS membership,to_jsonb(g) AS governance
FROM actor_0226 a JOIN app_private.personal_workspace_purge_completions_v1 w ON w.deletion_request_id=a.cycle
JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id);
CREATE TEMP TABLE completions_before_0279 AS TABLE completions_0279;
DO $retire$
DECLARE a record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  IF (SELECT jsonb_object_agg(table_name,reference_count) FROM pg_temp.direct_account_fk_counts_0254(a.app_user_id))
    IS DISTINCT FROM '{"external_identities":1}'::jsonb
  THEN RAISE EXCEPTION '0279 residual FK from anonymization history'; END IF;
  DELETE FROM app_data.external_identities WHERE app_user_id=a.app_user_id;
  DELETE FROM app_data.app_users WHERE app_user_id=a.app_user_id;
  IF NOT FOUND THEN RAISE EXCEPTION '0279 missing retired synthetic account'; END IF;
END
$retire$;

CREATE TEMP VIEW report_fixture_0227 AS SELECT org_id AS workspace_id,other_id AS second_author_id FROM actor_0226;
\ir seed_organization_expiry_0233.sql

CREATE TEMP VIEW preserved_0279 AS
WITH member_rows AS (
  SELECT m.* FROM app_data.organization_memberships m JOIN actor_0226 a ON a.second_org_id=m.organization_workspace_id
), project_members AS (SELECT p.* FROM app_data.project_memberships p JOIN member_rows USING(organization_membership_id))
SELECT jsonb_build_array(
  (SELECT to_jsonb(w) FROM app_data.workspaces w JOIN actor_0226 a ON a.second_org_id=w.workspace_id),
  (SELECT jsonb_agg(m ORDER BY organization_membership_id) FROM member_rows m),
  (SELECT jsonb_agg(p ORDER BY project_membership_id) FROM project_members p),
  (SELECT jsonb_agg(g ORDER BY capability_grant_id) FROM app_data.management_report_capability_grants g JOIN project_members USING(project_membership_id)),
  (SELECT jsonb_agg(o ORDER BY organization_owner_assignment_id) FROM app_data.organization_owner_assignments o JOIN member_rows USING(organization_membership_id)),
  (SELECT jsonb_agg(to_jsonb(r) ORDER BY relation_id,row_key) FROM followup_rows_0277 r
    WHERE workspace_id IN (SELECT second_org_id FROM actor_0226 UNION ALL SELECT workspace_id FROM personal_redaction_0279))
) AS history;
CREATE TEMP TABLE preserved_before_0279 AS TABLE preserved_0279;
CREATE TEMP TABLE selected_0279 AS SELECT relation_id,row_key FROM followup_rows_0277 r JOIN actor_0226 a ON a.org_id=r.workspace_id;
CREATE TEMP TABLE selected_events_0279 AS SELECT event_id FROM app_data.promotion_target_retention_events t JOIN actor_0226 a ON a.org_id=t.workspace_id;
DO $purge$
DECLARE a record; c record; completed record; replay record; saved jsonb; receipt jsonb;
  cycle_id uuid:=(SELECT deletion_request_id FROM purge_cycle_0233);
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  SELECT * INTO STRICT c FROM personal_redaction_0279;
  SELECT * INTO STRICT completed FROM app_private.finalize_organization_purge_v1(a.org_id,cycle_id);
  SET CONSTRAINTS ALL IMMEDIATE;
  IF completed.deletion_request_id IS DISTINCT FROM cycle_id OR completed.purge_completed_at_utc IS NULL
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.org_id)
    OR EXISTS (SELECT FROM selected_0279 p JOIN followup_rows_0277 f USING(relation_id,row_key))
    OR EXISTS (SELECT FROM followup_rows_0277 WHERE workspace_id=a.org_id)
    OR EXISTS (SELECT FROM app_private.organization_purge_request_tombstones t JOIN selected_events_0279 e ON t.request_uuid=e.event_id)
    OR EXISTS (TABLE preserved_before_0279 EXCEPT TABLE preserved_0279)
    OR EXISTS (SELECT FROM institution_sources_0279 WHERE workspace_id IN (a.second_org_id,c.workspace_id) AND valid_source IS NOT TRUE)
    OR (SELECT count(*) FROM completions_before_0279)<>1 OR EXISTS (TABLE completions_before_0279 EXCEPT TABLE completions_0279)
  THEN RAISE EXCEPTION '0279 original organization finalizer lost unrelated redaction history'; END IF;
  RAISE NOTICE '0279 removed % organization history rows, preserving % in the continuing organization',
    (SELECT count(*) FROM selected_0279),(SELECT count(*) FROM followup_rows_0277 WHERE workspace_id=a.second_org_id);

  saved:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(a.org_id,cycle_id);
  SELECT result INTO STRICT receipt FROM app_data.apply_promotion_target_retention_action(
    c.actor_id,c.workspace_id,c.project_id,c.person,'anonymize','withdrawal',c.retention_mutation);
  IF replay IS DISTINCT FROM completed OR receipt->>'duplicate' IS DISTINCT FROM 'true' OR receipt->>'status' IS DISTINCT FROM 'anonymized'
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0279 finalizer or independent retention replay changed history'; END IF;
END
$purge$;

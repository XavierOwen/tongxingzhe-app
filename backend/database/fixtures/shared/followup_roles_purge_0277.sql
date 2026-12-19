CREATE TEMP VIEW completions_0277 AS
SELECT to_jsonb(w) AS workspace,to_jsonb(m) AS membership,to_jsonb(g) AS governance
FROM actor_0226 a JOIN app_private.personal_workspace_purge_completions_v1 w ON w.deletion_request_id=a.cycle
JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id);
CREATE TEMP TABLE completions_before_0277 AS TABLE completions_0277;
DO $retire$
DECLARE a record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  IF (SELECT jsonb_object_agg(table_name,reference_count) FROM pg_temp.direct_account_fk_counts_0254(a.app_user_id))
    IS DISTINCT FROM '{"external_identities":1}'::jsonb
  THEN RAISE EXCEPTION '0277 unexpected remaining actor references'; END IF;
  DELETE FROM app_data.external_identities WHERE app_user_id=a.app_user_id;
  DELETE FROM app_data.app_users WHERE app_user_id=a.app_user_id;
  IF NOT FOUND THEN RAISE EXCEPTION '0277 missing retired synthetic actor'; END IF;
END
$retire$;

CREATE TEMP VIEW report_fixture_0227 AS SELECT org_id AS workspace_id,other_id AS second_author_id FROM actor_0226;
\ir seed_organization_expiry_0233.sql
SAVEPOINT mismatched_access_0277;
SET LOCAL session_replication_role=replica;
UPDATE app_data.promotion_target_access_events SET promotion_target_id=(SELECT person FROM samples_0277 WHERE label='org_b')
WHERE workspace_id=(SELECT org_id FROM actor_0226) AND deleted_access_actor_key IS NOT NULL;
SET LOCAL session_replication_role=origin;
DO $cross_root$
DECLARE saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  BEGIN
    PERFORM app_private.finalize_organization_purge_v1(org_id,deletion_request_id)
    FROM actor_0226 CROSS JOIN purge_cycle_0233;
    RAISE EXCEPTION '0277 organization finalizer accepted an access event pointing to another organization';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'organization purge cross-root reference' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0277 cross-root purge left partial state'; END IF;
END
$cross_root$;
ROLLBACK TO mismatched_access_0277;

-- The original 0109 catalog-derived exact primary-key authorization can use
-- the proposed stable creation-target key without replacing its predicates.
CREATE TEMP VIEW surviving_0277 AS
WITH members AS (SELECT m.* FROM app_data.organization_memberships m JOIN actor_0226 a ON a.second_org_id=m.organization_workspace_id),
 project_members AS (SELECT p.* FROM app_data.project_memberships p JOIN members USING(organization_membership_id))
SELECT jsonb_build_array(
  (SELECT to_jsonb(w) FROM app_data.workspaces w JOIN actor_0226 a ON a.second_org_id=w.workspace_id),
  (SELECT jsonb_agg(m ORDER BY organization_membership_id) FROM members m),
  (SELECT jsonb_agg(p ORDER BY project_membership_id) FROM project_members p),
  (SELECT jsonb_agg(g ORDER BY capability_grant_id) FROM app_data.management_report_capability_grants g JOIN project_members USING(project_membership_id)),
  (SELECT jsonb_agg(o ORDER BY organization_owner_assignment_id) FROM app_data.organization_owner_assignments o JOIN members USING(organization_membership_id)),
  (SELECT jsonb_agg(r.document ORDER BY relation_id,row_key) FROM followup_rows_0277 r JOIN actor_0226 a ON a.second_org_id=r.workspace_id),
  (SELECT jsonb_agg(r.document ORDER BY relation_id,row_key) FROM followup_rows_0277 r JOIN personal_controls_0277 c USING(workspace_id)
    JOIN actor_0226 a ON a.other_id=c.actor_id)
) AS history;
CREATE TEMP TABLE surviving_before_0277 AS TABLE surviving_0277;
CREATE TEMP TABLE selected_rows_0277 AS
SELECT relation_id,row_key FROM followup_rows_0277 f JOIN actor_0226 a ON a.org_id=f.workspace_id;
CREATE TEMP TABLE selected_audits_0277 AS
SELECT event_id FROM app_data.promotion_target_access_events JOIN actor_0226 a ON a.org_id=workspace_id
UNION SELECT event_id FROM app_data.promotion_target_retention_events JOIN actor_0226 a ON a.org_id=workspace_id;

DO $purge$
DECLARE a record; c record; replay_target record; completed record; replay record; saved jsonb;
  cycle_id uuid:=(SELECT deletion_request_id FROM purge_cycle_0233);
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  SELECT * INTO STRICT c FROM personal_controls_0277 WHERE actor_id=a.other_id;
  SELECT * INTO STRICT completed FROM app_private.finalize_organization_purge_v1(a.org_id,cycle_id);
  SET CONSTRAINTS ALL IMMEDIATE;
  IF completed.deletion_request_id IS DISTINCT FROM cycle_id OR completed.purge_completed_at_utc IS NULL
    OR (SELECT count(*) FROM selected_rows_0277)<>20
    OR (SELECT count(*) FROM followup_rows_0277 WHERE workspace_id=a.second_org_id)<>21
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.org_id)
    OR EXISTS (SELECT FROM selected_rows_0277 p JOIN followup_rows_0277 f USING(relation_id,row_key))
    OR EXISTS (SELECT FROM followup_rows_0277 WHERE workspace_id=a.org_id)
    OR EXISTS (SELECT FROM app_private.organization_purge_request_tombstones t JOIN selected_audits_0277 e ON t.request_uuid=e.event_id)
    OR EXISTS (TABLE surviving_before_0277 EXCEPT TABLE surviving_0277)
    OR (SELECT count(*) FROM completions_before_0277)<>1 OR EXISTS (TABLE completions_before_0277 EXCEPT TABLE completions_0277)
  THEN RAISE EXCEPTION '0277 independent organization purge changed other history'; END IF;

  saved:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(a.org_id,cycle_id);
  SELECT * INTO STRICT replay_target FROM app_data.create_promotion_target(a.other_id,c.workspace_id,c.project_id,
    'person','0277 personal B',NULL,NULL,c.request_id);
  IF replay IS DISTINCT FROM completed OR replay_target.target->>'target_id' IS DISTINCT FROM c.target_id::text
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0277 organization or personal receipt replay changed state'; END IF;
END
$purge$;

-- Exercise a second independent account within the joint representation.
-- The branch rolls back before the original one-actor successor and purge.
CREATE TEMP TABLE before_second_branch_0284 AS
SELECT pg_temp.fixture_database_state() AS state,
  pg_get_functiondef('app_private.finalize_organization_purge_v1(uuid,uuid)'::regprocedure) AS finalizer,
  pg_get_functiondef('app_private.resolve_management_report_authorization_v1(uuid,uuid,text)'::regprocedure) AS resolver;
SAVEPOINT consecutive_authors_0284;

CREATE TEMP TABLE scope_0284 AS TABLE scope_0275;
CREATE TEMP TABLE first_members_0284 AS
SELECT m.* FROM app_data.organization_memberships m JOIN scope_0284 s
ON m.organization_workspace_id IN (s.org_id,s.other_org_id)
WHERE m.app_user_id IS NULL AND m.deleted_author_key IS NOT NULL;
CREATE TEMP TABLE first_roles_0284 AS
SELECT r.* FROM organization_roles_0281 r JOIN first_members_0284 m
ON (r.workspace_id,r.deleted_key)=(m.organization_workspace_id,m.deleted_author_key);
CREATE TEMP TABLE third_roles_0284 AS
SELECT r.* FROM organization_roles_0281 r JOIN third_actor_0281 c ON r.actor_id=c.actor_id;
CREATE TEMP TABLE second_cycle_0284 AS SELECT gen_random_uuid() AS cycle;
CREATE TEMP TABLE weeks_0284 AS TABLE week_requests_0276;

-- The whole candidate must roll back in one transaction. Keep the actual
-- report authorization logic and use distinct historical reference times
-- after A's baseline and before this transaction's member end time.
DO $clock$
DECLARE original text:=(SELECT resolver FROM before_second_branch_0284);
  anchor constant text:='reference_at_utc = clock_timestamp();';
BEGIN
  IF length(original)-length(replace(original,anchor,''))<>length(anchor)
  THEN RAISE EXCEPTION '0284 report resolver clock changed'; END IF;
  EXECUTE replace(original,anchor,'reference_at_utc = current_setting(''fixture_0284.clock'')::timestamptz;');
END
$clock$;
CREATE FUNCTION pg_temp.advance_weeks_0284(publisher uuid,clock_base timestamptz) RETURNS void LANGUAGE plpgsql AS $publish$
DECLARE w record; request uuid; result jsonb; replay jsonb; saved jsonb; tick int:=0;
BEGIN
  FOR w IN SELECT * FROM weeks_0284 ORDER BY family,project_id LOOP
    tick:=tick+1;
    PERFORM set_config('fixture_0284.clock',(clock_base+tick*interval '0.01 seconds')::text,true);
    request:=gen_random_uuid();
    EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||w.family||'_week_v2')
      INTO STRICT result USING request,publisher,w.project_id;
    IF result->>'result_status' IS DISTINCT FROM 'approved'
      OR result->>'compared_snapshot_id' IS DISTINCT FROM w.receipt->>'released_snapshot_id'
    THEN RAISE EXCEPTION '0284 subsequent % publication failed: %',w.family,result; END IF;
    UPDATE weeks_0284 SET request_id=request,receipt=result WHERE family=w.family AND project_id=w.project_id;
    saved:=pg_temp.fixture_database_state();
    EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||w.family||'_week_v2')
      INTO STRICT replay USING request,publisher,w.project_id;
    IF result IS DISTINCT FROM replay OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
    THEN RAISE EXCEPTION '0284 subsequent % replay changed history',w.family; END IF;
  END LOOP;
  IF tick<>6 OR EXISTS(TABLE calculated_before_0281 EXCEPT TABLE calculated_reports_0281)
  THEN RAISE EXCEPTION '0284 subsequent report protection changed'; END IF;
END
$publish$;

SELECT pg_temp.advance_weeks_0284(owner_id,transaction_timestamp()-interval '0.9 seconds') FROM scope_0284;

-- B is the continuing owner of both organizations. Only the actual owner
-- transfer can make B's own deletion request independent of organization
-- deletion. C has its own project memberships and synthetic release grants.
INSERT INTO app_data.management_report_capability_grants
SELECT gen_random_uuid(),pm.project_membership_id,'release_management_reports',
  greatest(pm.active_from_utc,transaction_timestamp()-interval '1 minute'),NULL
FROM app_data.project_memberships pm JOIN app_data.organization_memberships m USING(organization_membership_id)
JOIN third_actor_0281 c ON c.actor_id=m.app_user_id JOIN scope_0284 s ON pm.project_id IN (s.project_id,s.other_project_id);
CREATE TEMP TABLE transfers_0284(workspace_id uuid,request_id uuid,assignment_id uuid);
DO $transfer$
DECLARE s record; c uuid; m record; request uuid; receipt record;
BEGIN
  SELECT * INTO STRICT s FROM scope_0284;
  SELECT actor_id INTO STRICT c FROM third_actor_0281;
  FOR m IN SELECT organization_membership_id,organization_workspace_id FROM app_data.organization_memberships
    WHERE app_user_id=c AND organization_workspace_id IN (s.org_id,s.other_org_id) LOOP
    request:=gen_random_uuid();
    SELECT * INTO STRICT receipt FROM app_private.transfer_organization_owner_v1(s.owner_id,request,m.organization_workspace_id,m.organization_membership_id);
    INSERT INTO transfers_0284 VALUES(m.organization_workspace_id,request,receipt.organization_owner_assignment_id);
  END LOOP;
  IF (SELECT count(*) FROM transfers_0284)<>2 OR EXISTS (
    SELECT FROM transfers_0284 t WHERE NOT EXISTS (
      SELECT FROM app_data.organization_owner_assignments o JOIN app_data.organization_memberships owner_member USING(organization_membership_id)
      WHERE o.organization_owner_assignment_id=t.assignment_id AND o.inactive_from_utc IS NULL
        AND owner_member.organization_workspace_id=t.workspace_id AND owner_member.app_user_id=c))
  THEN RAISE EXCEPTION '0284 both actual owner transfers required'; END IF;
END
$transfer$;

SELECT app_private.request_account_deletion_v1(s.owner_id,b.cycle) FROM scope_0284 s CROSS JOIN second_cycle_0284 b;
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id=(SELECT cycle FROM second_cycle_0284);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM second_cycle_0284);
SET LOCAL session_replication_role=origin;
SELECT app_private.expire_due_account_workspace_and_memberships_v1(s.owner_id,b.cycle) FROM scope_0284 s CROSS JOIN second_cycle_0284 b;
SET CONSTRAINTS ALL IMMEDIATE;
INSERT INTO actor_0226 SELECT s.owner_id,c.actor_id,s.org_id,s.other_org_id,b.cycle
FROM scope_0284 s CROSS JOIN second_cycle_0284 b CROSS JOIN third_actor_0281 c;
INSERT INTO scope_0275(owner_id,org_id,project_id,other_org_id,other_project_id,actor_id,cycle)
SELECT c.actor_id,s.org_id,s.project_id,s.other_org_id,s.other_project_id,s.owner_id,b.cycle
FROM scope_0284 s CROSS JOIN second_cycle_0284 b CROSS JOIN third_actor_0281 c;

CREATE TEMP TABLE second_members_0284 AS
SELECT m.* FROM app_data.organization_memberships m JOIN scope_0284 s ON m.app_user_id=s.owner_id;
CREATE TEMP TABLE second_roles_0284 AS SELECT r.* FROM organization_roles_0281 r JOIN scope_0284 s ON r.actor_id=s.owner_id;
CREATE TEMP TABLE prior_reports_0284 AS
SELECT r.* FROM history_0275 r JOIN scope_0284 s ON r.workspace_id IN (s.org_id,s.other_org_id);
DO $second$
DECLARE s record; b record; result record; replay record; saved jsonb; versions jsonb;
BEGIN
  SELECT * INTO STRICT s FROM scope_0284;
  SELECT * INTO STRICT b FROM second_cycle_0284;
  SELECT * INTO STRICT result FROM pg_temp.unlink_cross_family_0281(s.owner_id,b.cycle);
  IF (result.members_changed,result.report_rows,result.followup_rows,result.followup_roles,result.assignments_ended,
    result.contact_authors,result.contact_editors,result.contact_feeds)
    IS DISTINCT FROM (2::bigint,40::bigint,14::bigint,14::bigint,2::bigint,20::bigint,21::bigint,20::bigint)
  THEN RAISE EXCEPTION '0284 second actor role coverage differs: %',result; END IF;

  IF (SELECT count(*) FROM first_members_0284)<>2 OR (SELECT count(*) FROM second_members_0284)<>2
    OR EXISTS(TABLE first_members_0284 EXCEPT SELECT m.* FROM app_data.organization_memberships m)
    OR EXISTS(TABLE first_roles_0284 EXCEPT TABLE organization_roles_0281)
    OR EXISTS (SELECT r.* FROM organization_roles_0281 r JOIN first_members_0284 a
      ON (r.workspace_id,r.deleted_key)=(a.organization_workspace_id,a.deleted_author_key) EXCEPT TABLE first_roles_0284)
    OR EXISTS(TABLE third_roles_0284 EXCEPT TABLE organization_roles_0281)
    OR EXISTS (SELECT r.* FROM organization_roles_0281 r JOIN third_actor_0281 c ON r.actor_id=c.actor_id EXCEPT TABLE third_roles_0284)
    OR EXISTS (SELECT FROM second_members_0284 m LEFT JOIN app_data.organization_memberships n USING(organization_membership_id)
      LEFT JOIN first_members_0284 a ON a.organization_workspace_id=m.organization_workspace_id
      WHERE n.app_user_id IS NOT NULL OR n.deleted_author_key IS NULL OR n.deleted_author_key=a.deleted_author_key
        OR (to_jsonb(m)-'app_user_id'-'deleted_author_key') IS DISTINCT FROM (to_jsonb(n)-'app_user_id'-'deleted_author_key'))
    OR (SELECT count(DISTINCT m.deleted_author_key) FROM app_data.organization_memberships m JOIN scope_0284 branch
      ON m.organization_workspace_id IN (branch.org_id,branch.other_org_id) WHERE m.app_user_id IS NULL)<>4
    OR EXISTS (SELECT FROM organization_roles_0281 r WHERE r.actor_id=s.owner_id)
    OR EXISTS (SELECT FROM second_roles_0284 old LEFT JOIN organization_roles_0281 r USING(family,role,relation_id,row_key,workspace_id)
      LEFT JOIN second_members_0284 bmem ON bmem.organization_workspace_id=old.workspace_id
      LEFT JOIN app_data.organization_memberships m ON m.organization_membership_id=bmem.organization_membership_id
      WHERE r.actor_id IS NOT NULL OR r.deleted_key IS NULL OR r.deleted_key IS DISTINCT FROM m.deleted_author_key)
    OR EXISTS (SELECT FROM prior_reports_0284 old LEFT JOIN history_0275 h USING(relation_id,row_id)
      JOIN history_relations_0275 catalog ON catalog.relation=old.relation_id
      WHERE CASE WHEN old.actor_id=s.owner_id THEN
        (old.document-catalog.actor_column-'deleted_author_key') IS DISTINCT FROM (h.document-catalog.actor_column-'deleted_author_key')
        ELSE old.document IS DISTINCT FROM h.document END)
    OR EXISTS(TABLE calculated_before_0281 EXCEPT TABLE calculated_reports_0281)
    OR EXISTS (SELECT FROM editor_controls_0281 e JOIN app_data.contacts c USING(contact_id)
      JOIN app_data.contact_revisions v ON v.contact_id=c.contact_id AND v.revision_number=2
      JOIN first_members_0284 amem ON amem.organization_workspace_id=c.workspace_id
      JOIN second_members_0284 bmem ON bmem.organization_workspace_id=c.workspace_id
      JOIN app_data.organization_memberships current_b ON current_b.organization_membership_id=bmem.organization_membership_id
      WHERE (c.deleted_author_key,v.deleted_editor_key) IS DISTINCT FROM
        (CASE WHEN e.author_id=s.actor_id THEN amem.deleted_author_key ELSE current_b.deleted_author_key END,
         CASE WHEN e.editor_id=s.actor_id THEN amem.deleted_author_key ELSE current_b.deleted_author_key END))
  THEN RAISE EXCEPTION '0284 second actor changed another archived role, member, report or editor source'; END IF;

  SELECT v.versions INTO STRICT versions FROM versions_0281 v;
  saved:=pg_temp.fixture_database_state();
  PERFORM app_private.expire_due_account_workspace_and_memberships_v1(s.owner_id,b.cycle);
  SELECT * INTO STRICT replay FROM pg_temp.unlink_cross_family_0281(s.owner_id,b.cycle);
  IF (replay.members_changed,replay.report_rows,replay.followup_rows,replay.followup_roles,replay.assignments_ended,
    replay.contact_authors,replay.contact_editors,replay.contact_feeds)
    IS DISTINCT FROM (0::bigint,0::bigint,0::bigint,0::bigint,0::bigint,0::bigint,0::bigint,0::bigint)
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM (SELECT v.versions FROM versions_0281 v)
  THEN RAISE EXCEPTION '0284 second account replay changed data or role versions'; END IF;
END
$second$;
-- The retiring B and the still-authorized C must both be refused when
-- replaying B's now-archived publication requests.
DO $archived_requests$
DECLARE s record; w record; c uuid:=(SELECT actor_id FROM third_actor_0281); saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT s FROM scope_0284;
  FOR w IN TABLE weeks_0284 LOOP
    BEGIN
      EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||w.family||'_week_v2')
        USING w.request_id,s.owner_id,w.project_id;
      RAISE EXCEPTION '0284 expired B obtained its old publication request';
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
    BEGIN
      EXECUTE format('SELECT app_private.%I($1,$2,$3)','release_management_'||w.family||'_week_v2')
        USING w.request_id,c,w.project_id;
      RAISE EXCEPTION '0284 C borrowed B publication request';
    EXCEPTION WHEN invalid_parameter_value THEN
      IF SQLERRM NOT LIKE '%release idempotency conflict' THEN RAISE; END IF;
    END;
  END LOOP;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0284 archived publication refusals changed history'; END IF;
END
$archived_requests$;
DELETE FROM scope_0275 WHERE cycle=(SELECT cycle FROM second_cycle_0284);

SELECT pg_temp.advance_weeks_0284(actor_id,transaction_timestamp()-interval '0.7 seconds') FROM third_actor_0281;
DO $restore$ BEGIN EXECUTE (SELECT resolver FROM before_second_branch_0284); END $restore$;

CREATE TEMP VIEW completions_0284 AS
SELECT to_jsonb(w) AS workspace,to_jsonb(m) AS membership,to_jsonb(g) AS governance
FROM actor_0226 a JOIN app_private.personal_workspace_purge_completions_v1 w ON w.deletion_request_id=a.cycle
JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id);
CREATE TEMP TABLE completions_before_0284 AS TABLE completions_0284;
DO $retire$
DECLARE a record;
BEGIN
  FOR a IN TABLE actor_0226 LOOP
    IF (SELECT jsonb_object_agg(table_name,reference_count) FROM pg_temp.direct_account_fk_counts_0254(a.app_user_id))
      IS DISTINCT FROM '{"external_identities":1}'::jsonb
    THEN RAISE EXCEPTION '0284 surviving actor references: %',a.app_user_id; END IF;
    DELETE FROM app_data.external_identities WHERE app_user_id=a.app_user_id;
    DELETE FROM app_data.app_users WHERE app_user_id=a.app_user_id;
    IF NOT FOUND THEN RAISE EXCEPTION '0284 missing retired account'; END IF;
  END LOOP;
END
$retire$;

CREATE TEMP VIEW report_fixture_0227 AS SELECT s.org_id AS workspace_id,c.actor_id AS second_author_id FROM scope_0284 s CROSS JOIN third_actor_0281 c;
\ir seed_organization_expiry_0233.sql
CREATE FUNCTION pg_temp.reject_purge_0284(expected text) RETURNS void LANGUAGE plpgsql AS $reject$
DECLARE saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  BEGIN
    PERFORM app_private.finalize_organization_purge_v1(org_id,deletion_request_id) FROM scope_0284 CROSS JOIN purge_cycle_0233;
    RAISE EXCEPTION '0284 accepted inconsistent multi-author purge';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM IS DISTINCT FROM expected THEN RAISE; END IF; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0284 rejected purge changed state'; END IF;
END
$reject$;
SELECT pg_temp.reject_purge_0284('organization purge report provenance mismatch');
\ir cross_family_finalizer_0281.sql

-- Two real archived members satisfy the same-organization scope condition.
-- A key from the other author must fail where an independent source exists.
CREATE TEMP TABLE second_keys_0284 AS
SELECT m.organization_workspace_id AS workspace_id,m.deleted_author_key FROM second_members_0284 b
JOIN app_data.organization_memberships m USING(organization_membership_id);

CREATE FUNCTION pg_temp.corrupt_projection_0284() RETURNS void LANGUAGE plpgsql AS $fault$
DECLARE changed bigint;
BEGIN
  UPDATE app_data.promotion_target_project_relationships r SET deleted_updater_key=b.deleted_author_key
  FROM scope_0284 s JOIN first_members_0284 a ON a.organization_workspace_id=s.org_id
  JOIN second_keys_0284 b ON b.workspace_id=s.org_id
  WHERE r.project_id=s.project_id AND r.deleted_updater_key=a.deleted_author_key;
  GET DIAGNOSTICS changed=ROW_COUNT;
  IF changed<>1 OR NOT EXISTS (
    SELECT FROM projections_0277 p JOIN followup_rows_0277 r USING(relation_id,row_key)
    JOIN scope_0284 s ON s.org_id=r.workspace_id WHERE p.archived AND p.valid_source IS NOT TRUE)
  THEN RAISE EXCEPTION '0284 same-organization projection fault did not change the source'; END IF;
END
$fault$;

-- The earlier finalizer checked the same-organization membership of the
-- key. Under this corruption both keys pass that check, but the projection
-- no longer agrees with the independently recorded current revision.
SAVEPOINT scope_only_projection_0284;
SET LOCAL session_replication_role=replica;
SELECT pg_temp.corrupt_projection_0284();
SET LOCAL session_replication_role=origin;
SET CONSTRAINTS app_data.feed_0281 DEFERRED;
SELECT app_private.finalize_organization_purge_v1(org_id,deletion_request_id) FROM scope_0284 CROSS JOIN purge_cycle_0233;
SET CONSTRAINTS ALL IMMEDIATE;
DO $scope_only$
BEGIN
  IF EXISTS (SELECT FROM app_data.workspaces w JOIN scope_0284 s ON s.org_id=w.workspace_id)
  THEN RAISE EXCEPTION '0284 scope-only counterexample did not reach purge'; END IF;
END
$scope_only$;
ROLLBACK TO scope_only_projection_0284;
\ir cross_family_followup_finalizer_0284.sql

SAVEPOINT wrong_publisher_0284;
SET LOCAL session_replication_role=replica;
UPDATE app_private.management_report_snapshots r SET deleted_author_key=b.deleted_author_key
FROM scope_0284 s JOIN second_keys_0284 b ON b.workspace_id=s.org_id
JOIN first_members_0284 a ON a.organization_workspace_id=s.org_id
WHERE r.created_by_app_user_id IS NULL AND r.deleted_author_key=a.deleted_author_key;
SET LOCAL session_replication_role=origin;
SET CONSTRAINTS app_data.feed_0281 DEFERRED;
SELECT pg_temp.reject_purge_0284('0275 organization purge legacy publisher mismatch');
ROLLBACK TO wrong_publisher_0284;

SAVEPOINT wrong_first_editor_0284;
SET LOCAL session_replication_role=replica;
UPDATE app_data.contact_revisions v SET deleted_editor_key=b.deleted_author_key
FROM app_data.contacts c JOIN scope_0284 s ON s.org_id=c.workspace_id
JOIN second_keys_0284 b ON b.workspace_id=s.org_id JOIN first_members_0284 a ON a.organization_workspace_id=s.org_id
WHERE v.contact_id=c.contact_id AND v.revision_number=1 AND c.deleted_author_key=a.deleted_author_key;
SET LOCAL session_replication_role=origin;
SET CONSTRAINTS app_data.feed_0281 DEFERRED;
SELECT pg_temp.reject_purge_0284('0281 organization purge first contact author mismatch');
ROLLBACK TO wrong_first_editor_0284;

SAVEPOINT wrong_followup_projection_0284;
SET LOCAL session_replication_role=replica;
SELECT pg_temp.corrupt_projection_0284();
SET LOCAL session_replication_role=origin;
SET CONSTRAINTS app_data.feed_0281 DEFERRED;
SELECT pg_temp.reject_purge_0284('0284 organization purge follow-up projection mismatch');
ROLLBACK TO wrong_followup_projection_0284;

SAVEPOINT wrong_creation_0284;
SET LOCAL session_replication_role=replica;
UPDATE app_data.promotion_target_creation_requests r SET deleted_requester_key=b.deleted_author_key
FROM app_data.promotion_targets p JOIN scope_0284 s ON s.org_id=p.workspace_id
JOIN first_members_0284 a ON a.organization_workspace_id=s.org_id JOIN second_keys_0284 b ON b.workspace_id=s.org_id
WHERE r.promotion_target_id=p.promotion_target_id AND r.deleted_requester_key=a.deleted_author_key;
SET LOCAL session_replication_role=origin;
SET CONSTRAINTS app_data.feed_0281 DEFERRED;
SELECT pg_temp.reject_purge_0284('0284 organization purge follow-up creation mismatch');
ROLLBACK TO wrong_creation_0284;

\ir cross_family_purge_inventory_0281.sql
CREATE TEMP TABLE outside_roles_0284 AS SELECT r.* FROM organization_roles_0281 r CROSS JOIN scope_0284 s
WHERE r.workspace_id IS DISTINCT FROM s.org_id;
CREATE TEMP VIEW surviving_transfer_0284 AS
SELECT to_jsonb(c) AS claim,to_jsonb(a) AS audit
FROM app_private.organization_owner_transfer_request_claims c JOIN app_private.organization_owner_transfer_audit_events a USING(request_id)
JOIN scope_0284 s ON c.organization_workspace_id=s.other_org_id;
CREATE TEMP TABLE surviving_transfer_before_0284 AS TABLE surviving_transfer_0284;

SET CONSTRAINTS app_data.feed_0281 DEFERRED;
DO $purge$
DECLARE s record; p record; completed record; replay record; saved jsonb; w record; receipt jsonb;
  cycle_id uuid:=(SELECT deletion_request_id FROM purge_cycle_0233); c uuid:=(SELECT actor_id FROM third_actor_0281);
BEGIN
  SELECT * INTO STRICT s FROM scope_0284;
  SELECT * INTO STRICT p FROM contact_projects_0281 WHERE label='other';
  SELECT * INTO STRICT completed FROM app_private.finalize_organization_purge_v1(s.org_id,cycle_id);
  SET CONSTRAINTS ALL IMMEDIATE;
  IF completed.deletion_request_id IS DISTINCT FROM cycle_id OR completed.purge_completed_at_utc IS NULL
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=s.org_id)
    OR EXISTS (SELECT FROM organization_roles_0281 WHERE workspace_id=s.org_id)
    OR EXISTS(TABLE outside_roles_0284 EXCEPT TABLE organization_roles_0281)
    OR EXISTS (SELECT r.* FROM organization_roles_0281 r WHERE r.workspace_id IS DISTINCT FROM s.org_id EXCEPT TABLE outside_roles_0284)
    OR EXISTS(TABLE surviving_before_0281 EXCEPT TABLE surviving_0281)
    OR EXISTS(TABLE surviving_transfer_before_0284 EXCEPT TABLE surviving_transfer_0284)
    OR EXISTS (SELECT FROM transfers_0284 t WHERE t.workspace_id=s.org_id AND NOT EXISTS (
      SELECT FROM app_private.organization_owner_transfer_request_tombstones x WHERE x.request_id=t.request_id AND x.claim_family='organization-owner-transfer:v1'))
    OR app_private.execute_management_contact_session_report_v1(p.project_id,'contact_sessions_by_channel_two_periods',1,p.reporting_zone,p.cutoff)
      IS DISTINCT FROM (SELECT r.report FROM calculated_before_0281 r WHERE label='other')
    OR EXISTS (SELECT FROM expected_claims_0281 e JOIN app_private.management_report_release_request_claims q ON q.release_request_id=e.request_id)
    OR (SELECT count(*) FROM expected_claims_0281)<>(SELECT count(*) FROM expected_claims_0281 e
      JOIN app_private.organization_purge_request_tombstones t
      ON (e.claim_family,e.request_id,completed.purge_completed_at_utc)=(t.claim_family,t.request_uuid,t.purge_completed_at_utc))
    OR (SELECT count(*) FROM completions_before_0284)<>2 OR EXISTS(TABLE completions_before_0284 EXCEPT TABLE completions_0284)
  THEN RAISE EXCEPTION '0284 independent purge changed surviving multi-author history'; END IF;
  saved:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(s.org_id,cycle_id);
  SELECT * INTO STRICT w FROM weeks_0284 WHERE project_id=s.other_project_id AND family='channel';
  SELECT app_private.release_management_channel_week_v2(w.request_id,c,w.project_id) INTO receipt;
  IF replay IS DISTINCT FROM completed OR receipt IS DISTINCT FROM w.receipt OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0284 independent purge or surviving C replay changed data'; END IF;
END
$purge$;

ROLLBACK TO consecutive_authors_0284;
DO $rollback$
BEGIN
  IF (SELECT state FROM before_second_branch_0284) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR (SELECT finalizer FROM before_second_branch_0284) IS DISTINCT FROM pg_get_functiondef('app_private.finalize_organization_purge_v1(uuid,uuid)'::regprocedure)
    OR (SELECT resolver FROM before_second_branch_0284) IS DISTINCT FROM pg_get_functiondef('app_private.resolve_management_report_authorization_v1(uuid,uuid,text)'::regprocedure)
  THEN RAISE EXCEPTION '0284 second-author candidate did not roll back completely'; END IF;
END
$rollback$;

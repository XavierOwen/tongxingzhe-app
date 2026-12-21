-- Original 0287 coordinates the already validated personal artifact and
-- terminal merge sources at 0227's real workspace/merge fence.
\set combined_artifact_merge_0287 1
\set combined_personal_0285 1
\ir personal_artifact_clearance_0278.sql
\ir terminal_merge_clearance_0280.sql
\unset combined_artifact_merge_0287
\unset combined_personal_0285
\ir artifact_merge_clearance_0287.sql

CREATE FUNCTION pg_temp.expire_with_artifacts_0298(actor uuid,cycle_id uuid)
RETURNS TABLE(expiry jsonb,transition jsonb) LANGUAGE plpgsql AS $atomic$
DECLARE completed record; converted record;
BEGIN
  SELECT * INTO STRICT completed FROM app_private.expire_due_account_workspace_and_memberships_v1(actor,cycle_id);
  SELECT * INTO STRICT converted FROM pg_temp.unlink_cross_family_0281(actor,cycle_id);
  RETURN QUERY SELECT to_jsonb(completed),to_jsonb(converted);
END
$atomic$;

CREATE FUNCTION pg_temp.empty_proofs_0298() RETURNS boolean LANGUAGE sql AS $empty$
SELECT NOT (EXISTS(TABLE shared_artifact_0287) OR EXISTS(TABLE clearance_keys_0278)
  OR EXISTS(TABLE merge_clearance_keys_0280) OR EXISTS(TABLE bound_links_0280)
  OR EXISTS(TABLE project_groups_0280) OR EXISTS(TABLE institution_groups_0280)
  OR EXISTS(TABLE keys_0281) OR EXISTS(TABLE affected_roles_0281)
  OR EXISTS(TABLE changes_0275) OR EXISTS(TABLE changes_0277) OR EXISTS(TABLE keys_0277))
$empty$;

CREATE TEMP VIEW personal_ids_0298 AS
SELECT workspace_id::text AS id FROM scope_0298 WHERE label='control'
UNION SELECT project_id::text FROM scope_0298 WHERE label='control'
UNION SELECT questionnaire_version_id::text FROM scope_0298 WHERE label='control'
UNION SELECT preview_id::text FROM imports_0298 WHERE label='control'
UNION SELECT first_target::text FROM terminal_0298 WHERE label='control'
UNION SELECT second_target::text FROM terminal_0298 WHERE label='control'
UNION SELECT preview_id::text FROM terminal_0298 WHERE label='control'
UNION SELECT generation_id::text FROM terminal_0298 WHERE label='control'
UNION SELECT known_contact_id FROM terminal_0298 WHERE label='control'
UNION SELECT unknown_contact_id FROM terminal_0298 WHERE label='control'
UNION SELECT pending_fact_id::text FROM pending_0298 WHERE label='control'
UNION SELECT p.target_id::text FROM personal_0288 p JOIN scope_0298 s ON s.workspace_id=p.workspace_id WHERE s.label='control'
UNION SELECT p.contact_id FROM personal_0288 p JOIN scope_0298 s ON s.workspace_id=p.workspace_id WHERE s.label='control'
UNION SELECT p.draft_id FROM personal_0288 p JOIN scope_0298 s ON s.workspace_id=p.workspace_id WHERE s.label='control';

-- Only the continuing owner's unique private IDs enter this snapshot; the
-- same actor's two organization histories may be independently finalized.
CREATE FUNCTION pg_temp.personal_control_0298() RETURNS jsonb LANGUAGE plpgsql AS $state$
DECLARE statements text; result jsonb;
BEGIN
  SELECT string_agg(format(
    'SELECT %L::text AS relation_name,coalesce(jsonb_agg(jsonb_build_array(to_jsonb(t),t.ctid::text,t.xmin::text)
      ORDER BY to_jsonb(t)::text),''[]''::jsonb) AS contents FROM %I.%I t
      WHERE EXISTS (SELECT FROM pg_temp.personal_ids_0298 i WHERE position(to_jsonb(i.id)::text IN to_jsonb(t)::text)>0)',
    schemaname||'.'||tablename,schemaname,tablename),' UNION ALL ' ORDER BY schemaname,tablename)
  INTO statements FROM pg_catalog.pg_tables WHERE schemaname IN ('app_data','app_private');
  EXECUTE 'SELECT jsonb_object_agg(relation_name,contents) FROM ('||statements||') snapshot' INTO result;
  RETURN result;
END
$state$;
CREATE TEMP TABLE personal_control_before_0298 AS SELECT pg_temp.personal_control_0298() AS state;

-- Personal faults must stop before selecting even temporary organization
-- keys. This trigger catches an attempted map insertion in that branch.
SAVEPOINT reject_personal_0298;
CREATE FUNCTION pg_temp.no_key_after_invalid_personal_0298() RETURNS trigger LANGUAGE plpgsql AS $fault$
BEGIN
  RAISE EXCEPTION USING ERRCODE='P2980',MESSAGE='0298 invalid personal source reached organization key sampling';
END
$fault$;
CREATE TRIGGER no_key_after_invalid_personal_0298 BEFORE INSERT ON keys_0281
FOR EACH ROW EXECUTE FUNCTION pg_temp.no_key_after_invalid_personal_0298();

DO $refusals$
DECLARE a record; issue text; expected text; saved jsonb:=pg_temp.fixture_database_state(); versions jsonb:=pg_temp.row_versions_0290();
  corrupt jsonb; corrupt_versions jsonb;
BEGIN
  SELECT * INTO STRICT a FROM scope_0298 WHERE label='due';
  FOREACH issue IN ARRAY ARRAY['foreign CSV target','wrong retention child'] LOOP
    BEGIN
      SET LOCAL session_replication_role=replica;
      IF issue='foreign CSV target' THEN
        expected:='0278 inconsistent or unexpired personal artifact';
        UPDATE app_private.personal_target_csv_import_request_claims
        SET created_targets=jsonb_set(created_targets,'{0,target_id}',to_jsonb((SELECT first_target FROM terminal_0298 WHERE label='control')))
        WHERE actor_app_user_id=a.app_user_id AND request_id=(SELECT request_id FROM imports_0298 WHERE label='due');
      ELSE
        expected:='0280 inconsistent dispatch source';
        UPDATE app_private.personal_target_expiry_dispatch_units_v1 SET child_request_id=gen_random_uuid()
        WHERE actor_app_user_id=a.app_user_id AND generation_id=(SELECT generation_id FROM terminal_0298 WHERE label='due');
      END IF;
      IF NOT FOUND THEN RAISE EXCEPTION '0298 fault did not alter a genuine source: %',issue; END IF;
      SET LOCAL session_replication_role=origin;
      corrupt:=pg_temp.fixture_database_state();
      corrupt_versions:=pg_temp.row_versions_0290();
      BEGIN
        PERFORM pg_temp.expire_with_artifacts_0298(a.app_user_id,a.cycle);
        RAISE EXCEPTION '0298 accepted personal source: %',issue;
      EXCEPTION WHEN SQLSTATE '55000' THEN
        IF SQLERRM IS DISTINCT FROM expected THEN RAISE; END IF;
      END;
      IF corrupt IS DISTINCT FROM pg_temp.fixture_database_state()
        OR corrupt_versions IS DISTINCT FROM pg_temp.row_versions_0290() OR NOT pg_temp.empty_proofs_0298()
      THEN RAISE EXCEPTION '0298 rejected personal source changed private or organization history: %',issue; END IF;
      RAISE EXCEPTION USING ERRCODE='P2981',MESSAGE='restore synthetic source';
    EXCEPTION WHEN SQLSTATE 'P2981' THEN NULL; END;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
      OR NOT pg_temp.empty_proofs_0298()
    THEN RAISE EXCEPTION '0298 restored source changed private or organization rows'; END IF;
  END LOOP;
END
$refusals$;
ROLLBACK TO reject_personal_0298;

-- Verify actual completion and removal of the extra private history at the
-- very same last report configuration fault used by 0288. No cleanup is
-- inferred from the error or from the organization author-key count alone.
SAVEPOINT late_organization_0298;
CREATE FUNCTION pg_temp.fail_final_zone_0298() RETURNS trigger LANGUAGE plpgsql AS $fault$
DECLARE a record;
BEGIN
  SELECT * INTO STRICT a FROM scope_0298 WHERE label='due';
  IF EXISTS (SELECT FROM artifact_rows_0278 r WHERE r.actor_id=a.app_user_id OR a.app_user_id=ANY(r.related_actors)
      OR r.workspace_id=a.workspace_id OR a.workspace_id=ANY(r.related_workspaces))
    OR EXISTS (SELECT FROM generation_refs_0280 r WHERE r.actor_id=a.app_user_id OR r.workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_requests_v1 WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.contacts WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.contact_drafts WHERE app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_data.processed_commands WHERE app_user_id=a.app_user_id)
    OR EXISTS(TABLE shared_artifact_0287) OR EXISTS(TABLE clearance_keys_0278) OR EXISTS(TABLE merge_clearance_keys_0280)
    OR NOT EXISTS (SELECT FROM app_private.personal_workspace_purge_completions_v1 w
      JOIN app_private.account_contact_purge_completions_v1 c USING(deletion_request_id)
      JOIN app_private.account_draft_purge_completions_v1 d USING(deletion_request_id)
      JOIN app_private.account_membership_end_completions_v1 m USING(deletion_request_id)
      JOIN app_private.account_governance_unlink_completions_v1 g USING(deletion_request_id)
      WHERE w.deletion_request_id=a.cycle)
    OR (SELECT count(*) FROM keys_0281 WHERE actor_id=a.app_user_id)<>2
    OR NOT EXISTS (SELECT FROM contact_roles_0281 r JOIN keys_0281 k USING(workspace_id) WHERE r.deleted_key=k.author_key)
    OR NOT EXISTS (SELECT FROM role_rows_0277 r JOIN keys_0281 k USING(workspace_id) WHERE r.deleted_key=k.author_key)
    OR NOT EXISTS (SELECT FROM app_data.organization_memberships m JOIN keys_0281 k ON k.workspace_id=m.organization_workspace_id
      WHERE m.deleted_author_key=k.author_key AND m.inactive_from_utc IS NOT NULL)
    OR NOT EXISTS (SELECT FROM history_0275 h JOIN keys_0281 k USING(workspace_id) WHERE h.deleted_author_key=k.author_key AND h.kind='snapshot')
  THEN RAISE EXCEPTION '0298 final organization fault did not reach personal artifact and all organization phases'; END IF;
  RAISE EXCEPTION USING ERRCODE='P0298',MESSAGE='0298 simulated final organization report failure';
END
$fault$;
CREATE TRIGGER fail_final_zone_0298 AFTER UPDATE ON app_private.project_reporting_time_zone_versions
FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_final_zone_0298();
DO $late$
DECLARE saved jsonb:=pg_temp.fixture_database_state(); versions jsonb:=pg_temp.row_versions_0290();
BEGIN
  BEGIN
    PERFORM pg_temp.expire_with_artifacts_0298(app_user_id,cycle) FROM scope_0298 WHERE label='due';
    RAISE EXCEPTION '0298 missed final organization failure';
  EXCEPTION WHEN SQLSTATE 'P0298' THEN
    IF SQLERRM<>'0298 simulated final organization report failure' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
    OR NOT pg_temp.empty_proofs_0298()
    OR (SELECT state FROM personal_control_before_0298) IS DISTINCT FROM pg_temp.personal_control_0298()
  THEN RAISE EXCEPTION '0298 final failure left partial private artifact, membership or organization history'; END IF;
END
$late$;
ROLLBACK TO late_organization_0298;

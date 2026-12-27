CREATE FUNCTION pg_temp.empty_proofs_0306() RETURNS boolean LANGUAGE sql AS $empty$
SELECT NOT (EXISTS(TABLE merge_clearance_keys_0280) OR EXISTS(TABLE bound_links_0280)
  OR EXISTS(TABLE project_groups_0280) OR EXISTS(TABLE institution_groups_0280)
  OR EXISTS(TABLE keys_0281) OR EXISTS(TABLE affected_roles_0281)
  OR EXISTS(TABLE changes_0275) OR EXISTS(TABLE changes_0277) OR EXISTS(TABLE keys_0277))
$empty$;

SELECT pg_temp.reject_expiry_0306(old_cycle,'22023','account expiry cycle conflict') FROM cycles_0304;
DO $sources$
DECLARE a uuid:=(SELECT app_user_id FROM actor_0226);
BEGIN
  IF (SELECT count(*) FROM dispatch_closure_0301 WHERE actor_app_user_id=a AND valid_source)<>5
    OR (SELECT count(*) FROM dispatch_closure_0301 p JOIN dispatch_evidence_0300 e ON p.ending_request_id=e.request_id
      WHERE p.actor_app_user_id=a AND p.valid_source AND e.label='due'
        AND ((p.outcome='failed' AND e.phase='generation-retry') OR (p.outcome='skipped' AND e.phase='target-retry')))<>2
  THEN RAISE EXCEPTION '0306 prior recovered dispatch history does not prove both exact personal roots'; END IF;
END
$sources$;

-- Verify the existing two-phase call's actual last configuration failure
-- precisely after the additional old/new private dispatch records are gone.
SAVEPOINT report_fault_0306;
CREATE FUNCTION pg_temp.fail_report_0306() RETURNS trigger LANGUAGE plpgsql AS $fault$
DECLARE a record; personal record; x record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  SELECT * INTO STRICT personal FROM scope_0280 WHERE label='due';
  SELECT * INTO STRICT x FROM cycles_0304;
  IF EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_requests_v1 WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_units_v1 WHERE actor_app_user_id=a.app_user_id)
    OR EXISTS (SELECT FROM generation_refs_0280 WHERE actor_id=a.app_user_id OR workspace_id=personal.workspace_id)
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=personal.workspace_id)
    OR EXISTS (SELECT FROM app_data.contacts WHERE workspace_id=personal.workspace_id)
    OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=personal.workspace_id)
    OR EXISTS(TABLE merge_clearance_keys_0280) OR EXISTS(TABLE bound_links_0280)
    OR (SELECT count(*) FROM completed_cycles_0306 WHERE deletion_request_id=x.current_cycle)<>6
    OR EXISTS (SELECT FROM completed_cycles_0306 WHERE deletion_request_id=x.old_cycle)
    OR (SELECT count(*) FROM keys_0281 WHERE actor_id=a.app_user_id)<>2
    OR NOT EXISTS (SELECT FROM contact_roles_0281 r JOIN keys_0281 k USING(workspace_id) WHERE r.deleted_key=k.author_key)
    OR NOT EXISTS (SELECT FROM role_rows_0277 r JOIN keys_0281 k USING(workspace_id) WHERE r.deleted_key=k.author_key)
    OR NOT EXISTS (SELECT FROM app_data.organization_memberships m JOIN keys_0281 k ON k.workspace_id=m.organization_workspace_id
      WHERE m.deleted_author_key=k.author_key AND m.inactive_from_utc IS NOT NULL)
    OR NOT EXISTS (SELECT FROM history_0275 h JOIN keys_0281 k USING(workspace_id) WHERE h.deleted_author_key=k.author_key AND h.kind='snapshot')
  THEN RAISE EXCEPTION '0306 final organization fault did not follow exact private dispatch, completion and organization clearing phases'; END IF;
  RAISE EXCEPTION USING ERRCODE='P0306',MESSAGE='0306 simulated final organization report failure';
END
$fault$;
CREATE TRIGGER fail_report_0306 AFTER UPDATE ON app_private.project_reporting_time_zone_versions
FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_report_0306();

CREATE FUNCTION pg_temp.expire_fault_trial_0306(actor uuid,cycle_id uuid) RETURNS void LANGUAGE plpgsql AS $trial$
BEGIN
  PERFORM app_private.expire_due_account_workspace_and_memberships_v1(actor,cycle_id);
  PERFORM pg_temp.unlink_cross_family_0281(actor,cycle_id);
END
$trial$;
DO $late$
DECLARE saved jsonb:=pg_temp.fixture_database_state(); versions jsonb:=pg_temp.row_versions_0290();
BEGIN
  BEGIN
    PERFORM pg_temp.expire_fault_trial_0306(app_user_id,cycle) FROM actor_0226;
    RAISE EXCEPTION '0306 missed final report configuration fault';
  EXCEPTION WHEN SQLSTATE 'P0306' THEN
    IF SQLERRM<>'0306 simulated final organization report failure' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
    OR NOT pg_temp.empty_proofs_0306()
    OR EXISTS(TABLE old_cycle_before_0306 EXCEPT TABLE old_cycle_0306)
  THEN RAISE EXCEPTION '0306 final report failure did not restore all dispatches, personal/member receipts or organization history'; END IF;
END
$late$;
ROLLBACK TO report_fault_0306;

-- Only B's private identifiers are selected. The very same author's
-- organization rows will correctly change during independent finalization.
CREATE TEMP TABLE personal_control_ids_0306 AS
SELECT workspace_id::text AS id FROM scope_0280 WHERE label='control'
UNION SELECT project_id::text FROM scope_0280 WHERE label='control'
UNION SELECT questionnaire_version_id::text FROM scope_0280 WHERE label='control'
UNION SELECT target_id::text FROM targets_0280 WHERE label='control'
UNION SELECT contact_id FROM contacts_0280 WHERE label='control'
UNION SELECT generation_id::text FROM merges_0280 WHERE label='control'
UNION SELECT preview_id::text FROM merges_0280 WHERE label='control'
UNION SELECT pending_fact_id::text FROM pending_0280 WHERE label='control';
CREATE FUNCTION pg_temp.personal_control_0306() RETURNS jsonb LANGUAGE sql AS $state$
SELECT jsonb_object_agg(relation_name,coalesce((
  SELECT jsonb_agg(doc ORDER BY doc::text) FROM jsonb_array_elements(contents) doc
  WHERE EXISTS (SELECT FROM personal_control_ids_0306 i WHERE position(to_jsonb(i.id)::text IN doc::text)>0)
),'[]'::jsonb))
FROM jsonb_each(pg_temp.fixture_database_state()) t(relation_name,contents)
$state$;
CREATE TEMP TABLE personal_control_before_0306 AS SELECT pg_temp.personal_control_0306() AS state;

CREATE FUNCTION pg_temp.replay_control_0306() RETURNS void LANGUAGE plpgsql AS $replay$
DECLARE b record; original record; actual record; replay jsonb;
BEGIN
  SELECT * INTO STRICT b FROM scope_0280 WHERE label='control';
  SELECT * INTO STRICT original FROM dispatch_evidence_0300 WHERE label='control' AND phase='initial';
  SELECT * INTO STRICT actual FROM pg_temp.dispatch_snapshot_0300(b.app_user_id,original.request_id);
  SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO replay
  FROM app_private.dispatch_assigned_personal_target_expiry_v1(b.app_user_id,b.workspace_id,b.project_id,original.request_id) d;
  IF (actual.parent_row,actual.units) IS DISTINCT FROM (original.parent_row,original.units)
    OR replay IS DISTINCT FROM original.result
    OR app_private.personal_target_expiry_dispatch_receipt_valid_v1(b.app_user_id,original.request_id) IS NOT TRUE
  THEN RAISE EXCEPTION '0306 independent author private dispatch receipt or replay changed'; END IF;
END
$replay$;

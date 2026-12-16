\set ON_ERROR_STOP on
SAVEPOINT before_organization_expiry;
SET CONSTRAINTS ALL DEFERRED;
CREATE TEMP TABLE retained_0233 AS
SELECT contact_id,to_jsonb(c) AS original
FROM app_data.contacts c WHERE workspace_id<>(SELECT workspace_id FROM report_fixture_0227);
CREATE TEMP TABLE target_0233 AS
SELECT contact_id,to_jsonb(c) AS original
FROM app_data.contacts c WHERE workspace_id=(SELECT workspace_id FROM report_fixture_0227);

CREATE TEMP TABLE purge_cycle_0233 AS
SELECT * FROM app_private.request_organization_deletion_v1(
  (SELECT second_author_id FROM report_fixture_0227),gen_random_uuid(),
  (SELECT workspace_id FROM report_fixture_0227));
SET LOCAL session_replication_role=replica;
UPDATE app_private.organization_deletion_current
SET effective_at_utc=transaction_timestamp()-interval '721 hours',purge_after_utc=transaction_timestamp()-interval '1 hour'
WHERE organization_workspace_id=(SELECT workspace_id FROM report_fixture_0227);
UPDATE app_private.organization_deletion_request_claims claim
SET effective_at_utc=cycle.effective_at_utc,purge_after_utc=cycle.purge_after_utc
FROM app_private.organization_deletion_current cycle
WHERE claim.request_id=cycle.deletion_request_id
  AND cycle.organization_workspace_id=(SELECT workspace_id FROM report_fixture_0227);
UPDATE app_private.organization_deletion_audit_events audit
SET occurred_at_utc=cycle.effective_at_utc FROM app_private.organization_deletion_current cycle
WHERE audit.request_id=cycle.deletion_request_id
  AND cycle.organization_workspace_id=(SELECT workspace_id FROM report_fixture_0227);
UPDATE app_data.workspaces workspace SET deleted_at=cycle.effective_at_utc
FROM app_private.organization_deletion_current cycle
WHERE workspace.workspace_id=cycle.organization_workspace_id
  AND workspace.workspace_id=(SELECT workspace_id FROM report_fixture_0227);
SET LOCAL session_replication_role=origin;

-- Keep the identical historical actor on a conflict in both arms.
-- The unchanged finalizer must reject it only when the contact lost that actor.
SAVEPOINT conflict_0233;
UPDATE app_data.contacts SET current_revision=2 WHERE contact_id='0227-report-1-0-1';
INSERT INTO app_data.contact_revision_conflicts(app_user_id,command_id,contact_id,workspace_id,
  project_id,base_revision,current_revision,conflicting_fields,base_snapshot,current_snapshot,proposed_snapshot)
SELECT a.app_user_id,'0233-conflict',c.contact_id,c.workspace_id,c.project_id,1,2,
  ARRAY['channel'],'{}','{}','{}' FROM app_data.contacts c CROSS JOIN actor_0221 a
WHERE c.contact_id='0227-report-1-0-1';
DO $conflict$
DECLARE
  w uuid := (SELECT workspace_id FROM report_fixture_0227);
  cycle uuid := (SELECT deletion_request_id FROM purge_cycle_0233);
  actor uuid; saved jsonb := pg_temp.fixture_database_state();
BEGIN
  SELECT app_user_id INTO STRICT actor FROM app_data.contacts WHERE contact_id='0227-report-1-0-1';
  IF actor IS NULL THEN
    BEGIN
      PERFORM app_private.finalize_organization_purge_v1(w,cycle);
      RAISE EXCEPTION '0233 accepted conflict with missing contact actor';
    EXCEPTION WHEN SQLSTATE '55000' THEN
      IF SQLERRM<>'organization purge cross-root reference' THEN RAISE; END IF;
    END;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
    THEN RAISE EXCEPTION '0233 conflicting history partially deleted'; END IF;
  ELSE
    PERFORM app_private.finalize_organization_purge_v1(w,cycle);
    IF EXISTS (SELECT FROM app_data.contact_revision_conflicts WHERE workspace_id=w)
    THEN RAISE EXCEPTION '0233 retained aligned conflict'; END IF;
  END IF;
END
$conflict$;
ROLLBACK TO conflict_0233;

-- Fail at the final workspace delete, after dependent records were visited.
CREATE FUNCTION pg_temp.fail_purge_0233() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF OLD.workspace_id=(SELECT workspace_id FROM report_fixture_0227) THEN
    RAISE EXCEPTION USING ERRCODE='P0233',MESSAGE='0233 final workspace delete';
  END IF;
  RETURN OLD;
END
$$;
CREATE TRIGGER fail_purge_0233 BEFORE DELETE ON app_data.workspaces
FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_purge_0233();

DO $late_fault$
DECLARE
  w uuid := (SELECT workspace_id FROM report_fixture_0227);
  cycle uuid := (SELECT deletion_request_id FROM purge_cycle_0233);
  saved jsonb := pg_temp.fixture_database_state();
BEGIN
  IF (SELECT count(*) FROM target_0233)<>60
    OR NOT EXISTS (SELECT FROM retained_0233 WHERE contact_id=(SELECT subject||'-owner-contact' FROM actor_0221))
    OR EXISTS (SELECT FROM target_0233 t LEFT JOIN app_data.contacts c USING(contact_id)
       WHERE t.original IS DISTINCT FROM to_jsonb(c))
  THEN RAISE EXCEPTION '0233 missing controls or history changed before expiry'; END IF;
  BEGIN
    PERFORM app_private.finalize_organization_purge_v1(w,cycle);
    RAISE EXCEPTION '0233 did not reach workspace delete';
  EXCEPTION WHEN SQLSTATE 'P0233' THEN NULL; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0233 finalizer left partial changes'; END IF;
END
$late_fault$;
DROP TRIGGER fail_purge_0233 ON app_data.workspaces;

DO $purge$
DECLARE
  w uuid := (SELECT workspace_id FROM report_fixture_0227);
  cycle uuid := (SELECT deletion_request_id FROM purge_cycle_0233);
  first_call record; replay record; saved jsonb;
BEGIN
  SELECT * INTO STRICT first_call FROM app_private.finalize_organization_purge_v1(w,cycle);
  SET CONSTRAINTS ALL IMMEDIATE;
  saved := pg_temp.fixture_database_state();
  IF first_call.deletion_request_id IS DISTINCT FROM cycle OR first_call.purge_completed_at_utc IS NULL
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=w)
    OR EXISTS (SELECT FROM app_data.contacts WHERE workspace_id=w OR contact_id IN (SELECT contact_id FROM target_0233))
    OR EXISTS (SELECT FROM app_private.organization_historical_contact_copies_v1
       WHERE target_project_id=(SELECT project_id FROM report_fixture_0227))
    OR EXISTS (SELECT FROM retained_0233 t FULL JOIN app_data.contacts c USING(contact_id)
       WHERE t.original IS DISTINCT FROM to_jsonb(c))
  THEN RAISE EXCEPTION '0233 unexpected purge scope'; END IF;
  SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(w,cycle);
  IF first_call IS DISTINCT FROM replay OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0233 terminal replay changed receipt or facts'; END IF;
END
$purge$;
ROLLBACK TO before_organization_expiry;

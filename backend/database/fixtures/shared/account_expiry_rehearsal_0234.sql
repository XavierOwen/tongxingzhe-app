-- Rehearse the additional steps before 0227 exercises the unchanged path.
\set ON_ERROR_STOP on
SAVEPOINT account_rehearsal_0234;
\ir end_assignments_0231.sql
\ir author_transition_0232.sql
CREATE TEMP TABLE cases_0234 AS
SELECT workspace_id,second_author_id AS owner_id,gen_random_uuid() AS target_id
FROM report_fixture_0227
UNION ALL
SELECT o.organization_workspace_id,f.second_author_id,gen_random_uuid()
FROM report_fixture_0227 f CROSS JOIN LATERAL app_private.create_organization_v1(
  f.second_author_id,gen_random_uuid(),'0234 second organization') o;
INSERT INTO app_data.promotion_targets(promotion_target_id,workspace_id,target_type,display_name,created_by_app_user_id)
SELECT target_id,workspace_id,'person','0234 synthetic target',owner_id FROM cases_0234;
INSERT INTO app_data.promotion_target_assignments(
  promotion_target_id,app_user_id,assigned_by_app_user_id,assigned_at)
SELECT t.target_id,a.app_user_id,t.owner_id,now()-interval '2 hours' FROM cases_0234 t CROSS JOIN actor_0221 a
UNION ALL
SELECT t.target_id,t.owner_id,a.app_user_id,now()-interval '1 hour' FROM cases_0234 t CROSS JOIN actor_0221 a;
CREATE TEMP TABLE kept_0234 AS
SELECT x.* FROM app_data.promotion_target_assignments x JOIN cases_0234 t
  ON t.target_id=x.promotion_target_id AND x.app_user_id=t.owner_id;

CREATE FUNCTION pg_temp.expire_0234(actor uuid,cycle uuid)
RETURNS TABLE(ended bigint,unlinked bigint)
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
  PERFORM app_private.expire_due_account_workspace_and_memberships_v1(actor,cycle);
  ended := pg_temp.end_assignments_0231(actor,cycle);
  unlinked := pg_temp.unlink_author_0232(actor);
  RETURN NEXT;
END
$$;

-- An unresolved actor reference must roll back assignments and receipts.
SAVEPOINT conflicting_history_0234;
INSERT INTO app_data.contact_revision_conflicts(app_user_id,command_id,contact_id,workspace_id,
  project_id,base_revision,current_revision,conflicting_fields,base_snapshot,current_snapshot,proposed_snapshot)
SELECT (SELECT app_user_id FROM actor_0221),'0234-conflict',c.contact_id,c.workspace_id,c.project_id,1,2,
  ARRAY['channel'],'{}','{}','{}' FROM app_data.contacts c WHERE c.contact_id='0227-report-1-0-1';
DO $conflict$
DECLARE saved jsonb := pg_temp.fixture_database_state();
BEGIN
  BEGIN
    PERFORM pg_temp.expire_0234((SELECT app_user_id FROM actor_0221),(SELECT cycle FROM actor_0221));
    RAISE EXCEPTION '0234 failed to reject conflicting reference';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'conflict history requires joint handling' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0234 conflict left partial cleanup'; END IF;
END
$conflict$;
ROLLBACK TO conflicting_history_0234;

CREATE FUNCTION pg_temp.check_expiry_0234(prior boolean) RETURNS void LANGUAGE plpgsql AS $rehearsal$
DECLARE
  a record;
  result record;
  saved jsonb;
  receipts jsonb;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  IF (SELECT count(*) FROM kept_0234)<>2 THEN RAISE EXCEPTION '0234 missing other assignees'; END IF;
  -- Start the second case with both real completion records already present.
  IF prior THEN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  END IF;
  saved := pg_temp.fixture_database_state();
  BEGIN
    SELECT * INTO STRICT result FROM pg_temp.expire_0234(a.app_user_id,a.cycle);
    IF result.ended<>2 OR result.unlinked<>20
      OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.workspace_id)
      OR EXISTS (SELECT FROM app_data.organization_memberships WHERE app_user_id=a.app_user_id AND inactive_from_utc IS NULL)
    THEN RAISE EXCEPTION '0234 failure injection did not reach all steps'; END IF;
    RAISE EXCEPTION USING ERRCODE='P0234',MESSAGE='synthetic fault after all steps';
  EXCEPTION WHEN SQLSTATE 'P0234' THEN NULL; END;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved
  THEN RAISE EXCEPTION '0234 failed call changed facts or prior receipts'; END IF;

  SELECT * INTO STRICT result FROM pg_temp.expire_0234(a.app_user_id,a.cycle);
  IF result.ended<>2 OR result.unlinked<>20
    OR EXISTS (TABLE kept_0234 EXCEPT ALL TABLE app_data.promotion_target_assignments)
    OR (SELECT count(*) FROM app_data.promotion_target_assignments x JOIN cases_0234 t
       ON t.target_id=x.promotion_target_id WHERE x.app_user_id=a.app_user_id
       AND x.ended_at=transaction_timestamp() AND x.end_reason='account_expired')<>2
    OR EXISTS (SELECT FROM app_data.contacts WHERE app_user_id=a.app_user_id)
    OR NOT EXISTS (SELECT FROM app_data.contacts WHERE contact_id=a.subject||'-owner-contact')
  THEN RAISE EXCEPTION '0234 unexpected success scope'; END IF;
  receipts := pg_temp.fixture_database_state();
  IF prior AND (saved-'app_data.contacts'-'app_data.promotion_target_assignments') IS DISTINCT FROM
     (receipts-'app_data.contacts'-'app_data.promotion_target_assignments')
  THEN RAISE EXCEPTION '0234 previously completed steps changed'; END IF;
  SELECT * INTO STRICT result FROM pg_temp.expire_0234(a.app_user_id,a.cycle);
  IF result.ended<>0 OR result.unlinked<>0 OR receipts IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0234 combined replay changed facts'; END IF;
END
$rehearsal$;
SAVEPOINT fresh_0234;
SELECT pg_temp.check_expiry_0234(false);
ROLLBACK TO fresh_0234;
SELECT pg_temp.check_expiry_0234(true);
ROLLBACK TO account_rehearsal_0234;

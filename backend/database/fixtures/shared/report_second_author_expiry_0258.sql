-- The first due author was already rekeyed by 0232. This savepoint exercises
-- one further real account cycle, while leaving the original arm intact.
SAVEPOINT entire_second_author_0258;
CREATE TEMP TABLE second_cycle_0258 AS
SELECT third_author_id AS actor,second_author_id AS active_actor,workspace_id,gen_random_uuid() AS cycle
FROM report_fixture_0227;
SELECT app_private.request_account_deletion_v1(actor,cycle) FROM second_cycle_0258;
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE app_user_id=(SELECT actor FROM second_cycle_0258);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM second_cycle_0258);
SET LOCAL session_replication_role=origin;
SAVEPOINT second_author_0258;
CREATE TEMP TABLE first_cohort_0258 AS
SELECT contact_id,deleted_author_key FROM app_data.contacts
WHERE workspace_id=(SELECT workspace_id FROM second_cycle_0258) AND deleted_author_key IS NOT NULL;
DO $second$
DECLARE a record; saved jsonb;
BEGIN
  SELECT * INTO STRICT a FROM second_cycle_0258;
  IF (SELECT count(*) FROM first_cohort_0258)<>20 THEN RAISE EXCEPTION '0258 first cohort missing'; END IF;
  PERFORM app_private.lock_due_account_cycle_v1(a.actor,a.cycle);
  IF pg_temp.unlink_author_0232(a.actor)<>20 THEN RAISE EXCEPTION '0258 second cohort missing'; END IF;
  IF (SELECT report FROM mixed_report_0232) IS DISTINCT FROM (SELECT report FROM mixed_before_0232)
    OR (SELECT count(DISTINCT deleted_author_key) FROM app_data.contacts WHERE workspace_id=a.workspace_id)<>2
    OR EXISTS (TABLE first_cohort_0258 EXCEPT ALL
      SELECT contact_id,deleted_author_key FROM app_data.contacts WHERE workspace_id=a.workspace_id)
    OR (SELECT count(*) FROM app_data.contacts WHERE workspace_id=a.workspace_id AND app_user_id=a.active_actor)<>20
  THEN RAISE EXCEPTION '0258 sequential author expiry changed report or another cohort'; END IF;
  saved:=pg_temp.fixture_database_state();
  IF pg_temp.unlink_author_0232(a.actor)<>0 OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0258 second author replay changed data'; END IF;
END
$second$;
ROLLBACK TO second_author_0258;

-- Force equal UUID text across identity kinds to exercise the grouping rule.
-- Real keys are still generated randomly in the preceding arm.
DO $collision$
DECLARE a record; affected bigint;
BEGIN
  SELECT * INTO STRICT a FROM second_cycle_0258;
  PERFORM app_private.lock_due_account_cycle_v1(a.actor,a.cycle);
  UPDATE app_data.contacts SET app_user_id=NULL,deleted_author_key=a.active_actor
  WHERE workspace_id=a.workspace_id AND app_user_id=a.actor;
  GET DIAGNOSTICS affected=ROW_COUNT;
  IF affected<>20 OR (SELECT report FROM mixed_report_0232) IS DISTINCT FROM (SELECT report FROM mixed_before_0232)
  THEN RAISE EXCEPTION '0258 equal UUID across kinds merged contributors'; END IF;
END
$collision$;

DO $omit_kind$
DECLARE
  original text:=pg_get_functiondef('app_private.build_management_contact_session_report_v1(uuid,jsonb,text,timestamptz)'::regprocedure);
  anchor text:=$old$'deleted:' || contact_row.deleted_author_key::text$old$;
BEGIN
  IF length(original)-length(replace(original,anchor,''))<>length(anchor)
  THEN RAISE EXCEPTION '0258 channel key expression changed'; END IF;
  EXECUTE replace(original,anchor,'contact_row.deleted_author_key::text');
  IF (SELECT report FROM mixed_report_0232) IS NOT DISTINCT FROM (SELECT report FROM mixed_before_0232)
  THEN RAISE EXCEPTION '0258 negative control did not detect contributor collapse'; END IF;
END
$omit_kind$;
ROLLBACK TO entire_second_author_0258;

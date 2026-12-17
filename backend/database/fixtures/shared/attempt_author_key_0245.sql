\ir attempt_author_setup_0245.sql

DO $proof$
DECLARE a uuid := (SELECT app_user_id FROM authors_0241 WHERE tag='due');
  cycle uuid := (SELECT deletion_request_id FROM app_private.account_deletion_current WHERE app_user_id=a);
  w uuid := (SELECT workspace_id FROM organizations_0241 WHERE tag='due');
  key uuid := (SELECT deleted_author_key FROM app_data.contacts WHERE contact_id='0241-due');
  original jsonb := (SELECT jsonb_agg(to_jsonb(x) ORDER BY attempt_id) FROM attempt_rows_0245 x);
  saved jsonb:=pg_temp.fixture_database_state(); after_call jsonb;
BEGIN
  IF (SELECT count(*) FROM attempt_rows_0245)<>4 THEN RAISE EXCEPTION '0245 missing linked and unanswered attempts'; END IF;
  BEGIN
    UPDATE app_data.contact_attempts SET linked_contact_id=NULL WHERE attempt_id='0245-control-linked';
    UPDATE app_data.contact_attempts SET linked_contact_id='0241-control' WHERE attempt_id='0245-due-linked';
    PERFORM pg_temp.rekey_attempts_0245(a,cycle,w,key);
    RAISE EXCEPTION '0245 accepted wrong linked workspace';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'0245 inconsistent attempt history' THEN RAISE; END IF; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0245 rejected call changed rows'; END IF;
  IF pg_temp.rekey_attempts_0245(a,cycle,w,key)<>2 THEN RAISE EXCEPTION '0245 expected two replacements'; END IF;
  IF original IS DISTINCT FROM (SELECT jsonb_agg(to_jsonb(x) ORDER BY attempt_id) FROM attempt_rows_0245 x)
    OR (SELECT count(*) FROM app_data.contact_attempts WHERE workspace_id=w AND app_user_id IS NULL
      AND deleted_author_key=key)<>2
  THEN RAISE EXCEPTION '0245 attempt or linked history changed'; END IF;
  after_call:=pg_temp.fixture_database_state();
  IF pg_temp.rekey_attempts_0245(a,cycle,w,key)<>0 THEN RAISE EXCEPTION '0245 replay rewrote receipts'; END IF;
  IF after_call IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0245 unstable replay'; END IF;
END
$proof$;

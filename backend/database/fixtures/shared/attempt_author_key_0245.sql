-- The contact is already rekeyed in this arm. Attempt-only organizations
-- require a separate source for the organization random key.
ALTER TABLE app_data.contact_attempts
  ADD COLUMN deleted_author_key uuid,
  ALTER COLUMN app_user_id DROP NOT NULL,
  ADD CHECK (num_nonnulls(app_user_id,deleted_author_key)=1),
  ADD UNIQUE(attempt_id,workspace_id,project_id,deleted_author_key),
  ADD CONSTRAINT attempt_contact_0245 FOREIGN KEY (linked_contact_id,workspace_id,project_id,deleted_author_key)
    REFERENCES app_data.contacts(contact_id,workspace_id,project_id,deleted_author_key);
ALTER TABLE app_data.change_feed
  DROP CONSTRAINT feed_0242,
  ADD COLUMN attempt_id_0245 text GENERATED ALWAYS AS
    (CASE WHEN change_type='contact.attempt.submitted' THEN aggregate_id END) STORED,
  ADD COLUMN contact_id_0245 text GENERATED ALWAYS AS
    (CASE WHEN change_type IN ('contact.submitted','contact.revised','contact.voided') THEN aggregate_id END) STORED,
  ADD CHECK (deleted_author_key IS NULL OR num_nonnulls(attempt_id_0245,contact_id_0245)=1),
  ADD CONSTRAINT feed_attempt_0245 FOREIGN KEY (attempt_id_0245,workspace_id,project_id,deleted_author_key)
    REFERENCES app_data.contact_attempts(attempt_id,workspace_id,project_id,deleted_author_key) DEFERRABLE,
  ADD CONSTRAINT feed_contact_0245 FOREIGN KEY (contact_id_0245,workspace_id,project_id,deleted_author_key)
    REFERENCES app_data.contacts(contact_id,workspace_id,project_id,deleted_author_key) DEFERRABLE;

CREATE TEMP VIEW attempt_rows_0245 AS
SELECT x.tag,x.kind,a.attempt_id,a.linked_contact_id,
  to_jsonb(a)-ARRAY['app_user_id','deleted_author_key'] AS attempt,
  to_jsonb(g)-ARRAY['app_user_id','deleted_author_key'] AS event,
  to_jsonb(p)-ARRAY['app_user_id','deleted_author_key','organization_id'] AS receipt
FROM attempts_0245 x JOIN app_data.contact_attempts a USING(attempt_id)
JOIN app_data.change_feed g ON g.cursor_token=x.server_cursor::uuid
JOIN app_data.processed_commands p ON p.server_cursor=g.cursor_token AND p.command_id=x.command_id;
CREATE TEMP TABLE kept_attempts_0245 AS SELECT * FROM attempt_rows_0245 WHERE tag='control';

CREATE FUNCTION pg_temp.rekey_attempts_0245(actor uuid,cycle uuid,scope uuid,author_key uuid)
RETURNS bigint LANGUAGE plpgsql SET search_path=pg_catalog AS $$
DECLARE ids text[]; n bigint;
BEGIN
  PERFORM app_private.lock_due_account_cycle_v1(actor,cycle);
  IF NOT EXISTS (SELECT FROM app_data.contacts c JOIN app_data.workspaces w USING(workspace_id)
    WHERE c.workspace_id=scope AND w.workspace_kind='organization' AND c.deleted_author_key=author_key)
  THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0245 missing contact author key'; END IF;
  SELECT ARRAY(SELECT attempt_id FROM app_data.contact_attempts WHERE app_user_id=actor AND workspace_id=scope) INTO ids;
  IF EXISTS (
    SELECT a.attempt_id FROM app_data.contact_attempts a
    JOIN app_data.projects project ON project.project_id=a.project_id
    LEFT JOIN app_data.contacts c ON (c.contact_id,c.workspace_id,c.project_id,c.deleted_author_key)=
      (a.linked_contact_id,a.workspace_id,a.project_id,author_key)
    LEFT JOIN app_data.change_feed g ON (g.aggregate_id,g.workspace_id,g.project_id,g.app_user_id,g.change_type,g.revision_number)=
      (a.attempt_id,a.workspace_id,a.project_id,actor,'contact.attempt.submitted',1)
    LEFT JOIN app_data.processed_commands p ON p.server_cursor=g.cursor_token
      AND (p.app_user_id,p.command_type,p.aggregate_id,p.result_code)=(actor,'contact.attempt.submit.v1',a.attempt_id,'accepted')
    WHERE a.attempt_id=ANY(ids)
    GROUP BY a.attempt_id,a.linked_contact_id,a.workspace_id,project.workspace_id,c.contact_id
    HAVING count(p.receipt_id_0242)<>1 OR count(g.cursor_token)<>1
      OR a.workspace_id<>project.workspace_id OR (a.linked_contact_id IS NOT NULL AND c.contact_id IS NULL)
  ) OR EXISTS (
    SELECT FROM app_data.processed_commands p JOIN app_data.change_feed g ON p.server_cursor=g.cursor_token
    JOIN app_data.processed_commands x ON p.server_cursor=x.server_cursor AND p.receipt_id_0242<>x.receipt_id_0242
    WHERE g.change_type='contact.attempt.submitted' AND g.aggregate_id=ANY(ids)
  ) THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='0245 inconsistent attempt history'; END IF;

  UPDATE app_data.contact_attempts SET app_user_id=NULL,deleted_author_key=author_key WHERE attempt_id=ANY(ids);
  UPDATE app_data.change_feed SET app_user_id=NULL,deleted_author_key=author_key
  WHERE aggregate_id=ANY(ids) AND app_user_id=actor AND workspace_id=scope AND change_type='contact.attempt.submitted';
  UPDATE app_data.processed_commands p SET app_user_id=NULL,deleted_author_key=author_key,organization_id=scope
  FROM app_data.change_feed g WHERE g.cursor_token=p.server_cursor AND g.deleted_author_key=author_key
    AND g.workspace_id=scope AND g.aggregate_id=ANY(ids) AND g.change_type='contact.attempt.submitted';
  GET DIAGNOSTICS n=ROW_COUNT;
  IF n<>cardinality(ids) THEN RAISE EXCEPTION '0245 incomplete attempt transition'; END IF;
  RETURN n;
END
$$;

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

\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/accepted_contact_seed_0241.sql

-- 0248 generated receipts before the candidate schema exists. Only a new
-- terminal result, after the writer has locked and checked the contact, gets
-- authoritative lineage. The client aggregate is not used as that source.
ALTER TABLE app_data.contacts ADD UNIQUE (contact_id,workspace_id,project_id,app_user_id);
ALTER TABLE app_data.processed_commands
  ADD COLUMN terminal_contact_id text,
  ADD COLUMN terminal_workspace_id uuid,
  ADD COLUMN terminal_project_id uuid,
  ADD CHECK (num_nonnulls(terminal_contact_id,terminal_workspace_id,terminal_project_id)=0 OR (
    num_nonnulls(terminal_contact_id,terminal_workspace_id,terminal_project_id)=3
    AND command_type='contact.void.v1' AND result_code='conflict'
    AND failure_code IS NOT DISTINCT FROM 'contact_already_voided' AND server_cursor IS NULL
    AND aggregate_id=terminal_contact_id)),
  ADD CONSTRAINT terminal_scope_0249 FOREIGN KEY (terminal_contact_id,terminal_workspace_id,terminal_project_id,app_user_id)
    REFERENCES app_data.contacts(contact_id,workspace_id,project_id,app_user_id) DEFERRABLE;

DO $candidate_writer$
DECLARE
  entry regprocedure := 'app_data.apply_contact_void_v2(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure;
  original text := pg_get_functiondef(entry);
  anchor constant text := $old$    RETURN QUERY SELECT 'conflict', NULL::text,
      CASE WHEN current_contact.lifecycle_status = 'voided'$old$;
  addition constant text := $new$    IF current_contact.lifecycle_status = 'voided' THEN
      UPDATE app_data.processed_commands SET terminal_contact_id=current_contact.contact_id,
        terminal_workspace_id=current_contact.workspace_id,terminal_project_id=current_contact.project_id
      WHERE app_user_id=trusted_app_user_id AND command_id=client_command_id;
    END IF;
$new$;
BEGIN
  IF length(original)-length(replace(original,anchor,''))<>length(anchor)
  THEN RAISE EXCEPTION '0249 terminal branch changed'; END IF;
  EXECUTE replace(original,anchor,addition||anchor);
END
$candidate_writer$;

CREATE TEMP VIEW terminal_requests_0249 AS
SELECT h.tag,h.app_user_id,h.contact_id,jsonb_build_object(
  'contactId',h.contact_id,'workspaceId',h.workspace_id,'projectId',h.project_id,'reason','0249 scoped terminal retry') AS payload
FROM history_0241 h;
CREATE TEMP TABLE bound_0249 AS
SELECT h.tag,r.* FROM terminal_requests_0249 h CROSS JOIN LATERAL app_data.apply_contact_void_v3(
  h.app_user_id,'0249-terminal',1,'contact.void.v1','0249-device',h.contact_id,3,h.payload) r;

CREATE TEMP TABLE rejected_0249 AS
SELECT r.* FROM history_0241 h CROSS JOIN LATERAL app_data.apply_contact_void_v3(
  h.app_user_id,'0249-no-contact',1,'contact.void.v1','0249-device','0249-absent',1,
  jsonb_build_object('contactId','0249-absent','workspaceId',h.workspace_id,'projectId',h.project_id,'reason','0249 missing contact')) r
WHERE h.tag='due';

DO $new_receipts$
DECLARE before_replay jsonb:=pg_temp.fixture_database_state(); request_row record; reread record;
BEGIN
  IF (SELECT count(*) FROM bound_0249 WHERE result_code='conflict' AND failure_code='contact_already_voided'
        AND server_cursor IS NULL)<>2
    OR (SELECT count(*) FROM app_data.processed_commands p JOIN history_0241 h USING(app_user_id)
      WHERE p.command_id='0249-terminal' AND
        (p.terminal_contact_id,p.terminal_workspace_id,p.terminal_project_id)=(h.contact_id,h.workspace_id,h.project_id))<>2
    OR (SELECT count(*) FROM rejected_0249 WHERE result_code='forbidden' AND failure_code='contact_forbidden')<>1
    OR EXISTS (SELECT FROM app_data.processed_commands p JOIN history_0241 h USING(app_user_id)
      WHERE command_id IN ('0248-terminal','0249-no-contact') AND p.terminal_contact_id IS NOT NULL)
  THEN RAISE EXCEPTION '0249 new or legacy scope incorrect'; END IF;
  SELECT * INTO STRICT request_row FROM terminal_requests_0249 WHERE tag='due';
  SELECT * INTO STRICT reread FROM app_data.apply_contact_void_v3(
    request_row.app_user_id,'0249-terminal',1,'contact.void.v1','0249-device',request_row.contact_id,3,request_row.payload);
  IF reread.result_code IS DISTINCT FROM 'conflict' OR reread.failure_code IS DISTINCT FROM 'contact_already_voided'
    OR reread.server_cursor IS NOT NULL OR before_replay IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0249 replay rewrote original terminal command'; END IF;
END
$new_receipts$;

SET CONSTRAINTS app_data.terminal_scope_0249 DEFERRED;
\ir shared/import_contact_history_0241.sql
-- The shared import switches the imported contacts and feed. Move the
-- diagnostic scope columns with that synthetic import, never the payload.
SET CONSTRAINTS app_data.terminal_scope_0249 DEFERRED;
UPDATE app_data.processed_commands p SET terminal_workspace_id=o.workspace_id
FROM history_0241 h JOIN organizations_0241 o USING(tag)
WHERE p.command_id='0249-terminal' AND p.app_user_id=h.app_user_id;
SET CONSTRAINTS ALL IMMEDIATE;

CREATE TEMP TABLE keep_0249 AS
SELECT p.* FROM app_data.processed_commands p JOIN history_0241 h USING(app_user_id)
WHERE p.command_id IN ('0248-terminal','0249-terminal') AND (h.tag='control' OR p.command_id='0248-terminal');
DO $scope$
DECLARE before_check jsonb:=pg_temp.fixture_database_state();
BEGIN
  BEGIN
    UPDATE app_data.processed_commands p SET terminal_workspace_id=o.workspace_id
    FROM organizations_0241 o
    WHERE o.tag='control' AND p.command_id='0249-terminal'
      AND p.app_user_id=(SELECT app_user_id FROM history_0241 WHERE tag='due');
    RAISE EXCEPTION '0249 cross-workspace lineage survived';
  EXCEPTION WHEN foreign_key_violation THEN NULL; END;
  IF before_check IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0249 partial lineage change'; END IF;
END
$scope$;

CREATE TEMP VIEW report_fixture_0227 AS
SELECT workspace_id,owner_id AS second_author_id FROM organizations_0241 WHERE tag='due';
SET CONSTRAINTS ALL DEFERRED;
\ir shared/seed_organization_expiry_0233.sql
SET CONSTRAINTS ALL IMMEDIATE;

-- First prove the unchanged finalizer cannot attribute the newly scoped
-- no-cursor receipt. Then exercise the same synthetic rows with one extra
-- predicate that uses complete, foreign-key-constrained scope.
DO $baseline$
DECLARE saved jsonb:=pg_temp.fixture_database_state(); constraint_name text;
BEGIN
  BEGIN
    PERFORM app_private.finalize_organization_purge_v1(
      (SELECT workspace_id FROM report_fixture_0227),(SELECT deletion_request_id FROM purge_cycle_0233));
    RAISE EXCEPTION '0249 unchanged finalizer ignored the new reference';
  EXCEPTION WHEN foreign_key_violation THEN
    GET STACKED DIAGNOSTICS constraint_name=CONSTRAINT_NAME;
    IF constraint_name<>'terminal_scope_0249' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0249 unchanged finalizer left partial history'; END IF;
END
$baseline$;

DO $candidate_finalizer$
DECLARE
  original text := pg_get_functiondef('app_private.finalize_organization_purge_v1(uuid,uuid)'::regprocedure);
  anchor constant text := 'EXISTS (SELECT 1 FROM app_data.contact_revision_conflicts c WHERE c.app_user_id=t.app_user_id AND (c.command_id=t.command_id OR c.resolution_command_id=t.command_id) AND c.workspace_id=$1 AND c.project_id=ANY($2))';
  extra constant text := ' OR (t.terminal_workspace_id=$1 AND t.terminal_project_id=ANY($2) AND t.terminal_contact_id=ANY($3))';
BEGIN
  IF length(original)-length(replace(original,anchor,''))<>length(anchor)
  THEN RAISE EXCEPTION '0249 finalizer scope changed'; END IF;
  EXECUTE replace(original,anchor,anchor||extra);
END
$candidate_finalizer$;
DO $purge$
DECLARE
  w uuid := (SELECT workspace_id FROM report_fixture_0227);
  cycle uuid := (SELECT deletion_request_id FROM purge_cycle_0233);
  first_call record; replay record; completed jsonb;
BEGIN
  SELECT * INTO STRICT first_call FROM app_private.finalize_organization_purge_v1(w,cycle);
  SET CONSTRAINTS ALL IMMEDIATE;
  completed:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(w,cycle);
  IF first_call IS DISTINCT FROM replay OR replay.purge_completed_at_utc IS NULL
    OR EXISTS (SELECT FROM app_data.processed_commands WHERE terminal_workspace_id=w)
    OR EXISTS (SELECT FROM app_data.contacts WHERE workspace_id=w)
    OR (SELECT count(*) FROM app_data.processed_commands p JOIN history_0241 h USING(app_user_id)
        WHERE p.command_id IN ('0248-terminal','0249-terminal'))<>3
    OR EXISTS (TABLE keep_0249 EXCEPT ALL TABLE app_data.processed_commands)
    OR completed IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0249 anchored purge or replay changed outside its scope'; END IF;
END
$purge$;
ROLLBACK;

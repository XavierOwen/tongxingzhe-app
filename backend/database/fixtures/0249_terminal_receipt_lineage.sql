\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/accepted_contact_seed_0241.sql

-- Keep a different live personal project outside the synthetic organization import.
CREATE TEMP TABLE context_0252 AS
SELECT * FROM app_data.create_personal_project_context(
  'https://synthetic-0241.example','due','0252 new synthetic project');
\ir shared/terminal_receipt_seed_0249.sql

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

\ir shared/terminal_receipt_purge_scope_0249.sql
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
\ir shared/legacy_terminal_receipt_reuse_0252.sql
ROLLBACK;

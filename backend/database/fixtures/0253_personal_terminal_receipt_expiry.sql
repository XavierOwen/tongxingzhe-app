\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/direct_account_fk_counts_0254.sql
\ir shared/accepted_contact_seed_0241.sql

CREATE TEMP TABLE personal_scope_0253 AS
SELECT h.app_user_id,h.contact_id,h.workspace_id,gen_random_uuid() AS cycle
FROM history_0241 h WHERE h.tag='due';
CREATE FUNCTION pg_temp.make_personal_cycle_due_0253()
RETURNS void LANGUAGE plpgsql AS $$
DECLARE a record;
BEGIN
  SELECT * INTO STRICT a FROM personal_scope_0253;
  PERFORM app_private.request_account_deletion_v1(a.app_user_id,a.cycle);
  SET LOCAL session_replication_role=replica;
  UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
  WHERE app_user_id=a.app_user_id AND deletion_request_id=a.cycle;
  UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
  WHERE request_id=a.cycle AND actor_app_user_id=a.app_user_id;
  SET LOCAL session_replication_role=origin;
END
$$;

-- The original personal coordinator succeeds but leaves an old conflict
-- receipt without a trustworthy historical anchor. It still references the
-- original account. Deletion of a test account should fail atomically.
SAVEPOINT legacy_only_0253;
SELECT pg_temp.make_personal_cycle_due_0253();
DO $legacy$
DECLARE a record; legacy jsonb; saved jsonb; failed_constraint text;
BEGIN
  SELECT * INTO STRICT a FROM personal_scope_0253;
  SELECT to_jsonb(p) INTO STRICT legacy FROM app_data.processed_commands p
  WHERE p.app_user_id=a.app_user_id AND p.command_id='0248-terminal';
  PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  IF EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.contacts WHERE contact_id=a.contact_id)
    OR EXISTS (SELECT FROM app_data.processed_commands WHERE app_user_id=a.app_user_id AND result_code='accepted')
    OR NOT EXISTS (SELECT FROM app_data.processed_commands p WHERE to_jsonb(p)=legacy)
  THEN RAISE EXCEPTION '0253 legacy control did not preserve unscoped receipt'; END IF;
  IF NOT EXISTS (SELECT FROM pg_temp.direct_account_fk_counts_0254(a.app_user_id)
      WHERE schema_name='app_data' AND table_name='processed_commands'
        AND column_name='app_user_id' AND reference_count=1)
  THEN RAISE EXCEPTION '0254 unexpected legacy receipt blocker count'; END IF;
  saved:=pg_temp.fixture_database_state();
  BEGIN
    DELETE FROM app_data.external_identities WHERE app_user_id=a.app_user_id;
    DELETE FROM app_data.app_users WHERE app_user_id=a.app_user_id;
    RAISE EXCEPTION '0253 account deleted despite legacy receipt reference';
  EXCEPTION WHEN foreign_key_violation THEN
    GET STACKED DIAGNOSTICS failed_constraint=CONSTRAINT_NAME;
    IF failed_constraint<>'processed_commands_app_user_id_fkey' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0253 incomplete retirement changed state'; END IF;
END
$legacy$;
ROLLBACK TO legacy_only_0253;

\ir shared/record_terminal_scope_0249.sql
SELECT pg_temp.make_personal_cycle_due_0253();
CREATE TEMP TABLE kept_0253 AS
SELECT p.* FROM app_data.processed_commands p
WHERE p.app_user_id=(SELECT app_user_id FROM history_0241 WHERE tag='control')
  OR p.command_id IN ('0248-terminal','0249-no-contact');
DO $unchanged$
DECLARE a record; saved jsonb:=pg_temp.fixture_database_state(); failed_constraint text;
BEGIN
  SELECT * INTO STRICT a FROM personal_scope_0253;
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0253 deleted contact with an unhandled scope reference';
  EXCEPTION WHEN foreign_key_violation THEN
    GET STACKED DIAGNOSTICS failed_constraint=CONSTRAINT_NAME;
    IF failed_constraint<>'terminal_scope_0249' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0253 failed cleanup left partial state'; END IF;
END
$unchanged$;

-- Rehearse the narrow extension with ordinary personal scope checks and no
-- fallback to the receipt's client aggregate. The entire update rolls back.
DO $candidate$
DECLARE
  entry regprocedure:='app_private.purge_due_personal_contact_history_v1(uuid,uuid)'::regprocedure;
  original text;
  anchor constant text:='UNION SELECT command_id FROM app_data.contact_audit_events WHERE contact_id=ANY(contact_ids)';
  additional constant text:='
    UNION SELECT cmd.command_id FROM app_data.processed_commands cmd
      JOIN app_data.contacts c ON (c.contact_id,c.workspace_id,c.project_id,c.app_user_id)=
        (cmd.terminal_contact_id,cmd.terminal_workspace_id,cmd.terminal_project_id,cmd.app_user_id)
      WHERE cmd.app_user_id=trusted_app_user_id AND c.contact_id=ANY(contact_ids)
        AND c.workspace_id=ANY(workspace_ids) AND c.project_id=ANY(project_ids)';
BEGIN
  original:=pg_get_functiondef(entry);
  IF length(original)-length(replace(original,anchor,''))<>length(anchor)
  THEN RAISE EXCEPTION '0253 personal cleanup scope changed'; END IF;
  EXECUTE replace(original,anchor,anchor||additional);
END
$candidate$;

DO $personal$
DECLARE a record; expired record; replay record; saved jsonb;
BEGIN
  SELECT * INTO STRICT a FROM personal_scope_0253;
  SELECT * INTO STRICT expired FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  SET CONSTRAINTS ALL IMMEDIATE;
  saved:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  IF expired IS DISTINCT FROM replay OR expired.workspace_purged_at_utc IS NULL
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.processed_commands WHERE terminal_workspace_id=a.workspace_id)
    OR (SELECT count(*) FROM app_data.processed_commands WHERE app_user_id=a.app_user_id)<>2
    OR EXISTS (TABLE kept_0253 EXCEPT ALL TABLE app_data.processed_commands)
    OR NOT EXISTS (SELECT FROM app_data.contacts WHERE contact_id='0241-control')
  THEN RAISE EXCEPTION '0253 candidate removed unrelated or unscoped history'; END IF;
END
$personal$;
ROLLBACK;

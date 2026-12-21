-- Synthetic contributions after a real leave and rejoin. All changes roll back.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/database_state.sql
CREATE FUNCTION pg_temp.assert_0297(condition boolean,label text) RETURNS void LANGUAGE plpgsql AS $assert$
BEGIN
  IF condition IS DISTINCT FROM true THEN RAISE EXCEPTION '0297 %',label; END IF;
END
$assert$;
CREATE FUNCTION pg_temp.physical_0297() RETURNS jsonb LANGUAGE plpgsql AS $physical$
DECLARE statements text; result jsonb;
BEGIN
  SELECT string_agg(format(
    'SELECT %L::text AS name,coalesce(jsonb_agg(jsonb_build_array(ctid::text,xmin::text,to_jsonb(t)) ORDER BY ctid),''[]''::jsonb) AS rows FROM %I.%I t',
    schemaname||'.'||tablename,schemaname,tablename),' UNION ALL ' ORDER BY schemaname,tablename)
  INTO statements FROM pg_tables WHERE schemaname IN ('app_data','app_private');
  EXECUTE 'SELECT jsonb_object_agg(name,rows) FROM ('||statements||') x' INTO result;
  RETURN result;
END
$physical$;



\if :{?check_0226_legacy_reuse}
CREATE TEMP TABLE history_0241 AS TABLE public.fixture_0297_history;
CREATE TEMP TABLE context_0297 AS TABLE public.fixture_0297_context;
CREATE TEMP TABLE saved_0297 AS TABLE public.fixture_0297_saved;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.physical_0297() IS DISTINCT FROM (SELECT state FROM public.fixture_0297_before)
  THEN RAISE EXCEPTION '0297 upgrade changed stored history'; END IF;
END
$upgrade$;
\else
\ir shared/accepted_contact_seed_0241.sql
CREATE TEMP TABLE context_0297 AS SELECT * FROM app_data.create_personal_project_context(
  'https://synthetic-0241.example','due','0297 new synthetic project');
\ir shared/import_contact_history_0241.sql
CREATE TEMP VIEW report_fixture_0227 AS
SELECT workspace_id,owner_id AS second_author_id FROM organizations_0241 WHERE tag='due';
\ir shared/seed_organization_expiry_0233.sql
CREATE TEMP TABLE org_completion_0297 AS SELECT r.* FROM report_fixture_0227 o,purge_cycle_0233 c,
LATERAL app_private.finalize_organization_purge_v1(o.workspace_id,c.deletion_request_id) r;
-- The terminal receipt has no server cursor or authoritative scope. Reuse
-- the client-supplied contact ID through a genuine personal submission.
DO $reuse$
DECLARE a record; result record; legacy jsonb; saved jsonb;
BEGIN
  SELECT * INTO STRICT a FROM context_0297;
  SELECT to_jsonb(p) INTO STRICT legacy FROM app_data.processed_commands p
    WHERE p.app_user_id=a.app_user_id AND p.command_id='0248-terminal';
  IF legacy->>'server_cursor' IS NOT NULL OR legacy->>'result_code'<>'conflict'
    OR EXISTS (SELECT FROM app_data.contacts WHERE contact_id='0241-due')
  THEN RAISE EXCEPTION '0297 legacy receipt or prior purge missing'; END IF;
  SELECT * INTO STRICT result FROM app_data.apply_contact_submit_v3(a.app_user_id,'0297-new-submit',1,
    'contact.submit.v1','0297-device','0241-due',0,jsonb_build_object(
      'contactId','0241-due','workspaceId',a.workspace_id,'projectId',a.project_id,
      'questionnaireVersionId',a.questionnaire_version_id,'occurredAtUtc','2030-01-08T18:00:00Z',
      'occurredTimeZone','UTC','channel','voice_call','location',jsonb_build_object('kind','not_applicable'),
      'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,'targetLinks','[]'::jsonb));
  IF result.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0297 new personal submit failed'; END IF;
  saved:=pg_temp.physical_0297();
  SELECT * INTO STRICT result FROM app_data.apply_contact_void_v3(a.app_user_id,'0248-terminal',1,
    'contact.void.v1','0297-device','0241-due',1,jsonb_build_object('contactId','0241-due',
      'workspaceId',a.workspace_id,'projectId',a.project_id,'reason','0297 old retry'));
  IF (result.result_code,result.failure_code,result.server_cursor) IS DISTINCT FROM ('conflict','contact_already_voided',NULL::text)
    OR saved IS DISTINCT FROM pg_temp.physical_0297()
    OR NOT EXISTS (SELECT FROM app_data.processed_commands p WHERE to_jsonb(p)=legacy)
  THEN RAISE EXCEPTION '0297 legacy replay changed new or old facts'; END IF;
END
$reuse$;
CREATE TEMP TABLE saved_0297 AS
SELECT a.app_user_id,a.workspace_id,a.project_id,gen_random_uuid() AS cycle
FROM context_0297 a;
SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM saved_0297;
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE app_user_id=(SELECT app_user_id FROM saved_0297);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM saved_0297);
SET LOCAL session_replication_role=origin;
\if :{?seed_0226_legacy_reuse}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0297 requires actual 0226'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0297_history AS TABLE history_0241;
CREATE TABLE public.fixture_0297_context AS TABLE context_0297;
CREATE TABLE public.fixture_0297_saved AS TABLE saved_0297;
CREATE TABLE public.fixture_0297_before AS SELECT pg_temp.physical_0297() AS state;
COMMIT;
\quit
\endif
\endif

CREATE TEMP TABLE legacy_before_0297 AS SELECT p.*,p.ctid::text AS row_tid,p.xmin::text AS row_xmin
FROM app_data.processed_commands p JOIN saved_0297 a USING(app_user_id) WHERE p.command_id='0248-terminal';
CREATE TEMP TABLE control_before_0297 AS SELECT p.*,p.ctid::text AS row_tid,p.xmin::text AS row_xmin
FROM app_data.processed_commands p JOIN history_0241 h USING(app_user_id) WHERE h.tag='control';
DO $fault$
DECLARE a record; saved jsonb:=pg_temp.physical_0297();
BEGIN
  SELECT * INTO STRICT a FROM saved_0297;
  BEGIN
    SET LOCAL session_replication_role=replica;
    UPDATE app_data.processed_commands SET aggregate_id='0297-wrong-aggregate'
      WHERE app_user_id=a.app_user_id AND command_id='0297-new-submit';
    SET LOCAL session_replication_role=origin;
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0297 accepted inconsistent new command';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'personal contact receipt inconsistent' THEN RAISE; END IF; END;
  IF saved IS DISTINCT FROM pg_temp.physical_0297() THEN RAISE EXCEPTION '0297 rejection changed rows'; END IF;
END
$fault$;
CREATE TEMP TABLE completed_0297 AS SELECT r.* FROM saved_0297 a,
LATERAL app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle) r;
DO $expiry$
DECLARE a record; result record; saved jsonb:=pg_temp.physical_0297(); constraint_name text;
BEGIN
  SELECT * INTO STRICT a FROM saved_0297;
  IF (SELECT count(*) FROM legacy_before_0297)<>1 OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.contacts WHERE contact_id='0241-due')
    OR EXISTS (SELECT FROM app_data.processed_commands WHERE app_user_id=a.app_user_id AND command_id='0297-new-submit')
    OR EXISTS (SELECT * FROM legacy_before_0297 EXCEPT
      SELECT p.*,p.ctid::text,p.xmin::text FROM app_data.processed_commands p)
    OR EXISTS (SELECT * FROM control_before_0297 EXCEPT
      SELECT p.*,p.ctid::text,p.xmin::text FROM app_data.processed_commands p)
  THEN RAISE EXCEPTION '0297 expiry changed legacy or control history'; END IF;
  SELECT * INTO STRICT result FROM app_data.apply_contact_void_v3(a.app_user_id,'0248-terminal',1,
    'contact.void.v1','0297-device','0241-due',1,jsonb_build_object('contactId','0241-due',
    'workspaceId',a.workspace_id,'projectId',a.project_id,'reason','0297 old retry'));
  IF (result.result_code,result.failure_code,result.server_cursor) IS DISTINCT FROM ('forbidden','project_forbidden',NULL::text)
    OR EXISTS (SELECT * FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle)
      EXCEPT TABLE completed_0297)
    OR saved IS DISTINCT FROM pg_temp.physical_0297()
  THEN RAISE EXCEPTION '0297 post-expiry refusal or replay changed rows'; END IF;
  -- The legacy receipt still directly references the account. It has no
  -- trustworthy project lineage and cannot be retired using the new contact.
  BEGIN
    DELETE FROM app_data.external_identities WHERE app_user_id=a.app_user_id;
    DELETE FROM app_data.app_users WHERE app_user_id=a.app_user_id;
    RAISE EXCEPTION '0297 removed account despite legacy receipt';
  EXCEPTION WHEN foreign_key_violation THEN
    GET STACKED DIAGNOSTICS constraint_name=CONSTRAINT_NAME;
    IF constraint_name<>'processed_commands_app_user_id_fkey' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.physical_0297() THEN RAISE EXCEPTION '0297 blocked retirement changed rows'; END IF;
END
$expiry$;
ROLLBACK;

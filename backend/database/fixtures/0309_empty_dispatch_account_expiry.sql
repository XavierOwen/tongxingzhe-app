-- Synthetic zero-unit dispatch receipts, independently scoped by actor.
\set ON_ERROR_STOP on
\ir shared/database_state.sql
\ir shared/direct_account_fk_counts_0254.sql
BEGIN;
\if :{?check_0226_empty_dispatch}
CREATE TEMP TABLE empty_scope_0309 AS TABLE public.fixture_0309_scope;
DO $upgrade$
BEGIN
 IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
 OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0309_before)
 THEN RAISE EXCEPTION '0309 upgrade changed seed'; END IF;
END
$upgrade$;
\else
CREATE TEMP TABLE empty_scope_0309 AS
SELECT label,c.*,'00000000-0000-4000-8000-000000000309'::uuid AS request,gen_random_uuid() AS cycle
FROM (VALUES ('due'),('control')) labels(label)
CROSS JOIN LATERAL app_data.bootstrap_personal_context('https://synthetic-0309.example.test',label) c;
DO $seed$
DECLARE a record; n bigint;
BEGIN
 FOR a IN TABLE empty_scope_0309 LOOP
  PERFORM app_data.select_personal_project_context('https://synthetic-0309.example.test',a.label,a.project_id);
  SELECT count(*) INTO n FROM app_private.dispatch_assigned_personal_target_expiry_v1(a.app_user_id,a.workspace_id,a.project_id,a.request);
  IF n<>0 OR app_private.personal_target_expiry_dispatch_receipt_valid_v1(a.app_user_id,a.request) IS NOT TRUE
  THEN RAISE EXCEPTION '0309 expected valid empty receipt'; END IF;
 END LOOP;
END
$seed$;
\if :{?seed_0226_empty_dispatch}
DO $prior$
BEGIN
 IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
 THEN RAISE EXCEPTION '0309 requires 0226'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0309_scope AS TABLE empty_scope_0309;
CREATE TABLE public.fixture_0309_before AS SELECT pg_temp.fixture_database_state() state;
COMMIT;
\quit
\endif
\endif
CREATE FUNCTION pg_temp.due_0309() RETURNS void LANGUAGE plpgsql AS $due$
DECLARE a record;
BEGIN
 SELECT * INTO STRICT a FROM empty_scope_0309 WHERE label='due';
 PERFORM app_private.request_account_deletion_v1(a.app_user_id,a.cycle);
 SET LOCAL session_replication_role=replica;
 UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now() WHERE deletion_request_id=a.cycle;
 UPDATE app_private.account_deletion_request_claims claim SET effective_at_utc=cur.effective_at_utc,purge_after_utc=cur.purge_after_utc
 FROM app_private.account_deletion_current cur WHERE cur.app_user_id=a.app_user_id AND claim.request_id=cur.deletion_request_id;
 SET LOCAL session_replication_role=origin;
END
$due$;
SELECT pg_temp.due_0309();
SAVEPOINT original_0309;
DO $original$
DECLARE a record;
BEGIN
 SELECT * INTO STRICT a FROM empty_scope_0309 WHERE label='due';
 BEGIN
  PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  RAISE EXCEPTION '0309 original expiry unexpectedly succeeded';
 EXCEPTION WHEN SQLSTATE '55000' THEN
  IF SQLERRM<>'personal workspace dependencies remain' THEN RAISE; END IF;
 END;
END
$original$;
ROLLBACK TO original_0309;
CREATE TEMP TABLE before_0309 AS SELECT pg_temp.fixture_database_state() state;
SAVEPOINT candidate_0309;
\ir shared/terminal_merge_sources_0280.sql
\set combined_personal_0285 true
\ir shared/terminal_merge_clearance_0280.sql
\unset combined_personal_0285
\ir shared/reconciled_dispatch_clearance_0301.sql
-- A parent pointing into another account's project is not owned by this scope.
SAVEPOINT corrupt_0309;
SET LOCAL session_replication_role=replica;
UPDATE app_private.personal_target_expiry_dispatch_requests_v1 r
SET project_id=b.project_id FROM empty_scope_0309 a,empty_scope_0309 b
WHERE a.label='due' AND b.label='control' AND r.actor_app_user_id=a.app_user_id AND r.request_id=a.request;
SET LOCAL session_replication_role=origin;
DO $wrong_project$
DECLARE a record;
BEGIN
 SELECT * INTO STRICT a FROM empty_scope_0309 WHERE label='due';
 BEGIN
  PERFORM pg_temp.clear_terminal_merge_0280(a.app_user_id,ARRAY[a.workspace_id],ARRAY[a.project_id]);
  RAISE EXCEPTION '0309 accepted cross-account project';
 EXCEPTION WHEN SQLSTATE '55000' THEN
  IF SQLERRM<>'0280 inconsistent dispatch source' THEN RAISE; END IF;
 END;
END
$wrong_project$;
ROLLBACK TO corrupt_0309;
SAVEPOINT orphan_0309;
SET LOCAL session_replication_role=replica;
UPDATE app_private.personal_target_expiry_dispatch_requests_v1 r SET project_id=gen_random_uuid()
FROM empty_scope_0309 a WHERE a.label='due' AND r.actor_app_user_id=a.app_user_id AND r.request_id=a.request;
SET LOCAL session_replication_role=origin;
DO $orphan$
DECLARE a record;
BEGIN
 SELECT * INTO STRICT a FROM empty_scope_0309 WHERE label='due';
 BEGIN
  PERFORM pg_temp.clear_terminal_merge_0280(a.app_user_id,ARRAY[a.workspace_id],ARRAY[a.project_id]);
  RAISE EXCEPTION '0309 accepted orphan project';
 EXCEPTION WHEN SQLSTATE '55000' THEN
  IF SQLERRM<>'0280 inconsistent dispatch source' THEN RAISE; END IF;
 END;
END
$orphan$;
ROLLBACK TO orphan_0309;
DO $candidate$
DECLARE a record; b record; completed record; saved jsonb;
BEGIN
 SELECT * INTO STRICT a FROM empty_scope_0309 WHERE label='due';
 SELECT * INTO STRICT b FROM empty_scope_0309 WHERE label='control';
 SELECT * INTO STRICT completed FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
 IF EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_requests_v1 WHERE actor_app_user_id=a.app_user_id)
 OR NOT EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_requests_v1 WHERE (actor_app_user_id,request_id)=(b.app_user_id,b.request))
 THEN RAISE EXCEPTION '0309 wrong actor scope'; END IF;
 saved:=pg_temp.fixture_database_state();
 PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
 IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0309 replay wrote data'; END IF;
END
$candidate$;
ROLLBACK TO candidate_0309;
DO $rollback$
BEGIN
 IF (SELECT state FROM before_0309) IS DISTINCT FROM pg_temp.fixture_database_state()
 OR to_regclass('pg_temp.merge_clearance_keys_0280') IS NOT NULL
 THEN RAISE EXCEPTION '0309 failed to restore state'; END IF;
END
$rollback$;
ROLLBACK;

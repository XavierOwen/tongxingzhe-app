-- Disposable synthetic PG16. All candidate changes roll back.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/database_state.sql
\ir shared/mixed_reuse_observations_0290.sql

\if :{?check_0226_mixed_retention}
CREATE TEMP TABLE scope_0283 AS TABLE public.fixture_0292_scope;
CREATE TEMP TABLE merge_0283 AS TABLE public.fixture_0292_merge;
CREATE TEMP TABLE pending_0283 AS TABLE public.fixture_0292_pending;
CREATE TEMP TABLE contacts_0283 AS TABLE public.fixture_0292_contacts;
CREATE TEMP TABLE children_0283 AS TABLE public.fixture_0292_children;
CREATE TEMP TABLE terminal_0292 AS TABLE public.fixture_0292_terminal;
CREATE TEMP TABLE terminal_pending_0292 AS TABLE public.fixture_0292_terminal_pending;
CREATE TEMP TABLE end_manifest_0292 AS TABLE public.fixture_0292_manifests;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0292_before)
  THEN RAISE EXCEPTION '0292 upgrade changed actual sequential mixed/retention history'; END IF;
END
$upgrade$;
\else
\ir shared/mixed_retention_reuse_seed_0292.sql
\if :{?seed_0226_mixed_retention}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0292 requires actual 0226 before upgrade'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0292_scope AS TABLE scope_0283;
CREATE TABLE public.fixture_0292_merge AS TABLE merge_0283;
CREATE TABLE public.fixture_0292_pending AS TABLE pending_0283;
CREATE TABLE public.fixture_0292_contacts AS TABLE contacts_0283;
CREATE TABLE public.fixture_0292_children AS TABLE children_0283;
CREATE TABLE public.fixture_0292_terminal AS TABLE terminal_0292;
CREATE TABLE public.fixture_0292_terminal_pending AS TABLE terminal_pending_0292;
CREATE TABLE public.fixture_0292_manifests AS TABLE end_manifest_0292;
CREATE TABLE public.fixture_0292_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

SET CONSTRAINTS ALL IMMEDIATE;
\ir shared/confirmed_split_sources_0283.sql

\ir shared/mixed_retention_reuse_proof_0292.sql

SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM scope_0283 WHERE label='due';
-- Advance the synthetic account recovery clock only.
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id=(SELECT cycle FROM scope_0283 WHERE label='due');
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM scope_0283 WHERE label='due');
SET LOCAL session_replication_role=origin;
SET CONSTRAINTS ALL IMMEDIATE;

CREATE TEMP TABLE facts_before_0292 AS SELECT pg_temp.fixture_database_state() AS state,pg_temp.row_versions_0290() AS versions;
DO $baseline$
BEGIN
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,cycle) FROM scope_0283 WHERE label='due';
    RAISE EXCEPTION '0292 original expiry unexpectedly cleared reused mixed history';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'personal workspace dependencies remain' THEN RAISE; END IF;
  END;
  IF (SELECT state FROM facts_before_0292) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR (SELECT versions FROM facts_before_0292) IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0292 original account expiry changed actual history'; END IF;
END
$baseline$;

CREATE TEMP VIEW schema_0292 AS
SELECT (SELECT jsonb_agg((to_jsonb(p)-'proargdefaults')||jsonb_build_object('arguments',pg_get_function_arguments(p.oid)) ORDER BY p.oid)
        FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('app_data','app_private')) AS routines,
       (SELECT jsonb_agg(to_jsonb(t) ORDER BY t.oid) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid
        JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('app_data','app_private')) AS triggers;
CREATE TEMP TABLE schema_before_0292 AS TABLE schema_0292;

-- The existing joint candidate rejects overlapping generation roots. The
-- first mixed proof is already invalid, so do not install any new clearance.
SAVEPOINT overlap_0292;
\set combined_personal_0285 1
\ir shared/terminal_merge_clearance_0280.sql
\ir shared/confirmed_split_clearance_0283.sql
\ir shared/combined_personal_clearance_0285.sql
DO $overlap$
BEGIN
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,cycle) FROM scope_0283 WHERE label='due';
    RAISE EXCEPTION '0292 prior joint candidate ignored reused mixed/terminal generations';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'0285 incomplete, overlapping or foreign combined roots' THEN RAISE; END IF;
  END;
  IF (SELECT state FROM facts_before_0292) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR (SELECT versions FROM facts_before_0292) IS DISTINCT FROM pg_temp.row_versions_0290()
    OR EXISTS(TABLE clearance_0283) OR EXISTS(TABLE links_0283) OR EXISTS(TABLE groups_0283)
    OR EXISTS(TABLE merge_clearance_keys_0280) OR EXISTS(TABLE bound_links_0280)
    OR EXISTS(TABLE project_groups_0280) OR EXISTS(TABLE institution_groups_0280)
  THEN RAISE EXCEPTION '0292 rejected joint expiry changed actual history or local authorization rows'; END IF;
END
$overlap$;
ROLLBACK TO overlap_0292;
\unset combined_personal_0285

DO $rollback$
BEGIN
  -- Control account can still return both original results after attempted
  -- expiry of the other account. Neither historical request writes anything.
  PERFORM pg_temp.replay_0292('control');
  IF EXISTS(TABLE schema_before_0292 EXCEPT TABLE schema_0292)
    OR (SELECT state FROM facts_before_0292) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR (SELECT versions FROM facts_before_0292) IS DISTINCT FROM pg_temp.row_versions_0290()
    OR to_regclass('pg_temp.clearance_0283') IS NOT NULL OR to_regclass('pg_temp.merge_clearance_keys_0280') IS NOT NULL
    OR to_regprocedure('pg_temp.clear_combined_personal_0285(uuid,uuid[],uuid[])') IS NOT NULL
  THEN RAISE EXCEPTION '0292 rollback did not restore original structure and both accounts'; END IF;
END
$rollback$;
ROLLBACK;

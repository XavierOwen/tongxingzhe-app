-- Disposable synthetic PostgreSQL 16. The candidate is rolled back.
\set ON_ERROR_STOP on
\set combined_personal_0285 1
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/database_state.sql
\ir shared/direct_account_fk_counts_0254.sql

\if :{?check_0226_combined_personal}
CREATE TEMP TABLE scope_0280 AS TABLE public.fixture_0285_scope;
CREATE TEMP TABLE merges_0280 AS TABLE public.fixture_0285_terminal_merges;
CREATE TEMP TABLE dispatch_0280 AS TABLE public.fixture_0285_dispatch;
CREATE TEMP TABLE pending_0280 AS TABLE public.fixture_0285_terminal_pending;
CREATE TEMP TABLE targets_0280 AS TABLE public.fixture_0285_targets;
CREATE TEMP TABLE contacts_0280 AS TABLE public.fixture_0285_terminal_contacts;
CREATE TEMP TABLE end_manifest_0280 AS TABLE public.fixture_0285_manifests;
CREATE TEMP TABLE scope_0283 AS TABLE public.fixture_0285_split_scope;
CREATE TEMP TABLE merge_0283 AS TABLE public.fixture_0285_split_merges;
CREATE TEMP TABLE pending_0283 AS TABLE public.fixture_0285_split_pending;
CREATE TEMP TABLE contacts_0283 AS TABLE public.fixture_0285_split_contacts;
CREATE TEMP TABLE children_0283 AS TABLE public.fixture_0285_split_children;
DO $upgraded$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0285_before)
  THEN RAISE EXCEPTION '0285 upgrade changed actual combined history'; END IF;
END
$upgraded$;
\else
\ir shared/terminal_merge_seed_0280.sql
\ir shared/confirmed_split_seed_0283.sql
\if :{?seed_0226_combined_personal}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0285 requires actual 0226 before upgrade'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0285_scope AS TABLE scope_0280;
CREATE TABLE public.fixture_0285_terminal_merges AS TABLE merges_0280;
CREATE TABLE public.fixture_0285_dispatch AS TABLE dispatch_0280;
CREATE TABLE public.fixture_0285_terminal_pending AS TABLE pending_0280;
CREATE TABLE public.fixture_0285_targets AS TABLE targets_0280;
CREATE TABLE public.fixture_0285_terminal_contacts AS TABLE contacts_0280;
CREATE TABLE public.fixture_0285_manifests AS TABLE end_manifest_0280;
CREATE TABLE public.fixture_0285_split_scope AS TABLE scope_0283;
CREATE TABLE public.fixture_0285_split_merges AS TABLE merge_0283;
CREATE TABLE public.fixture_0285_split_pending AS TABLE pending_0283;
CREATE TABLE public.fixture_0285_split_contacts AS TABLE contacts_0283;
CREATE TABLE public.fixture_0285_split_children AS TABLE children_0283;
CREATE TABLE public.fixture_0285_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

SET CONSTRAINTS ALL IMMEDIATE;
\ir shared/confirmed_split_sources_0283.sql

-- Check simultaneous native proofs before any account deletion work.
DO $seed$
BEGIN
  IF (SELECT count(*) FROM merges_0280)<>5 OR (SELECT count(*) FROM end_manifest_0280)<>4
    OR (SELECT count(*) FROM merge_0283)<>2
    OR EXISTS (SELECT FROM scope_0283 c JOIN scope_0280 s USING(label)
      WHERE (c.app_user_id,c.workspace_id,c.project_id,c.cycle) IS DISTINCT FROM (s.app_user_id,s.workspace_id,s.project_id,s.cycle))
    OR (SELECT count(*) FROM merges_0280 m JOIN generation_proofs_0280 g USING(generation_id)
      JOIN activation_proofs_0280 v USING(generation_id) WHERE m.label IN ('due','control') AND g.valid_source AND v.valid_source)<>4
    OR (SELECT count(*) FROM end_manifest_0280 m JOIN app_private.personal_target_merge_end_events_v1 e USING(generation_id)
      WHERE (m.fact_count,m.fact_fingerprint,m.ended_at)=(e.fact_count,e.fact_fingerprint,e.ended_at_utc))<>4
    OR (SELECT count(*) FROM pending_0280 p JOIN terminal_pending_0280 t USING(pending_fact_id)
      WHERE p.label IN ('due','control') AND t.valid_source)<>8
    OR (SELECT count(*) FROM dispatch_0280 d JOIN scope_0280 s USING(label)
      WHERE app_private.personal_target_expiry_dispatch_receipt_valid_v1(s.app_user_id,d.request_id))<>2
    OR (SELECT count(*) FROM merge_0283 m JOIN confirmed_generations_0283 g USING(generation_id)
      JOIN activation_proofs_0280 a USING(generation_id) WHERE g.valid_source AND a.valid_source)<>2
    OR (SELECT count(DISTINCT request_id) FROM dispatch_0280)<>1
    OR (SELECT count(DISTINCT mixed_request_id) FROM merge_0283)<>1
  THEN RAISE EXCEPTION '0285 real dispatch and mixed split do not coexist with their native proofs'; END IF;
END
$seed$;

SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM scope_0280 WHERE label IN ('due','open');
-- Advance only the synthetic account-deletion recovery clock.
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id IN (SELECT cycle FROM scope_0280 WHERE label IN ('due','open'));
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id IN (SELECT cycle FROM scope_0280 WHERE label IN ('due','open'));
SET LOCAL session_replication_role=origin;
SET CONSTRAINTS ALL IMMEDIATE;

CREATE TEMP TABLE facts_before_0285 AS SELECT pg_temp.fixture_database_state() AS state;
DO $baseline$
DECLARE a record;
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0285 actual expiry ignored combined merge dependencies';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'personal workspace dependencies remain' THEN RAISE; END IF;
  END;
  IF (SELECT state FROM facts_before_0285) IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0285 original refusal changed history'; END IF;
END
$baseline$;

CREATE TEMP VIEW schema_0285 AS
SELECT (SELECT jsonb_agg((to_jsonb(p)-'proargdefaults')||jsonb_build_object('arguments',pg_get_function_arguments(p.oid)) ORDER BY p.oid)
        FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('app_data','app_private')) AS routines,
       (SELECT jsonb_agg(to_jsonb(t) ORDER BY t.oid) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid
        JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('app_data','app_private')) AS triggers;
CREATE TEMP TABLE schema_before_0285 AS TABLE schema_0285;

SAVEPOINT candidate_0285;
\ir shared/terminal_merge_clearance_0280.sql
\ir shared/confirmed_split_clearance_0283.sql
\ir shared/combined_personal_clearance_0285.sql
\ir shared/combined_personal_proof_0285.sql
ROLLBACK TO candidate_0285;
DO $rollback$
BEGIN
  IF EXISTS(TABLE schema_before_0285 EXCEPT TABLE schema_0285)
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM facts_before_0285)
    OR to_regclass('pg_temp.clearance_0283') IS NOT NULL
    OR to_regclass('pg_temp.merge_clearance_keys_0280') IS NOT NULL
    OR to_regprocedure('pg_temp.clear_combined_personal_0285(uuid,uuid[],uuid[])') IS NOT NULL
  THEN RAISE EXCEPTION '0285 candidate routines, triggers or business state failed to roll back'; END IF;
END
$rollback$;
ROLLBACK;

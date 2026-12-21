-- Disposable synthetic PostgreSQL 16. All candidate changes roll back.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/database_state.sql
\ir shared/direct_account_fk_counts_0254.sql
\ir shared/mixed_reuse_observations_0290.sql

\if :{?check_0226_triple_merge_artifacts}
CREATE TEMP TABLE scope_0295 AS TABLE public.fixture_0295_scope;
CREATE TEMP TABLE scope_0283 AS SELECT * FROM scope_0295 WHERE label IN ('due','control');
CREATE TEMP TABLE merge_0283 AS TABLE public.fixture_0295_mixed;
CREATE TEMP TABLE pending_0283 AS TABLE public.fixture_0295_mixed_pending;
CREATE TEMP TABLE contacts_0283 AS TABLE public.fixture_0295_mixed_contacts;
CREATE TEMP TABLE children_0283 AS TABLE public.fixture_0295_mixed_children;
CREATE TEMP TABLE csv_0295 AS TABLE public.fixture_0295_csv;
CREATE TEMP TABLE direct_0295 AS TABLE public.fixture_0295_direct;
CREATE TEMP TABLE terminal_0295 AS TABLE public.fixture_0295_terminal;
CREATE TEMP TABLE terminal_pending_0295 AS TABLE public.fixture_0295_terminal_pending;
CREATE TEMP TABLE contacts_0295 AS TABLE public.fixture_0295_contacts;
CREATE TEMP TABLE end_manifest_0295 AS TABLE public.fixture_0295_manifests;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0295_before)
  THEN RAISE EXCEPTION '0295 upgrade changed genuine triple-contract and CSV history'; END IF;
END
$upgrade$;
\else
\ir shared/triple_merge_artifacts_seed_0295.sql
\if :{?seed_0226_triple_merge_artifacts}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0295 requires actual 0226 before upgrade'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0295_scope AS TABLE scope_0295;
CREATE TABLE public.fixture_0295_mixed AS TABLE merge_0283;
CREATE TABLE public.fixture_0295_mixed_pending AS TABLE pending_0283;
CREATE TABLE public.fixture_0295_mixed_contacts AS TABLE contacts_0283;
CREATE TABLE public.fixture_0295_mixed_children AS TABLE children_0283;
CREATE TABLE public.fixture_0295_csv AS TABLE csv_0295;
CREATE TABLE public.fixture_0295_direct AS TABLE direct_0295;
CREATE TABLE public.fixture_0295_terminal AS TABLE terminal_0295;
CREATE TABLE public.fixture_0295_terminal_pending AS TABLE terminal_pending_0295;
CREATE TABLE public.fixture_0295_contacts AS TABLE contacts_0295;
CREATE TABLE public.fixture_0295_manifests AS TABLE end_manifest_0295;
CREATE TABLE public.fixture_0295_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

SET CONSTRAINTS ALL IMMEDIATE;
\set mixed_reuse_0290 1
\ir shared/mixed_reuse_sources_0290.sql
\unset mixed_reuse_0290
\ir shared/personal_artifact_sources_0278.sql

\ir shared/triple_merge_artifacts_native_0295.sql

SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM scope_0295 WHERE label IN ('due','open');
SET LOCAL session_replication_role=replica;
SELECT pg_temp.age_artifacts_0295(app_user_id,workspace_id,interval '721 hours') FROM scope_0295 WHERE label IN ('due','open');
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id IN (SELECT cycle FROM scope_0295 WHERE label IN ('due','open'));
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id IN (SELECT cycle FROM scope_0295 WHERE label IN ('due','open'));
SET LOCAL session_replication_role=origin;
SET CONSTRAINTS ALL IMMEDIATE;
CREATE TEMP TABLE facts_before_0295 AS SELECT pg_temp.fixture_database_state() AS state,pg_temp.row_versions_0290() AS versions;
CREATE TEMP TABLE artifact_before_0295 AS TABLE artifact_rows_0278;
DO $baseline$
DECLARE a record;
BEGIN
  IF (SELECT count(*) FROM artifact_rows_0278 r JOIN scope_0295 s ON s.app_user_id=r.actor_id
      WHERE r.valid_source AND s.label='due' AND r.kind IN ('csv_preview','pair_receipt')
        AND (r.document->>'expires_at_utc')::timestamptz<=now())<>4
    OR (SELECT count(*) FROM confirmed_generations_0283 g JOIN
      (SELECT generation_id FROM direct_0295 UNION ALL SELECT generation_id FROM merge_0283) r USING(generation_id) WHERE g.valid_source)<>4
    OR EXISTS (SELECT FROM artifact_rows_0278 r JOIN scope_0295 s ON r.actor_id=s.app_user_id WHERE r.valid_source IS NOT TRUE)
  THEN RAISE EXCEPTION '0295 synthetic historical clock invalidated source proofs'; END IF;
  FOR a IN SELECT * FROM scope_0295 WHERE label IN ('due','open') LOOP
    BEGIN
      PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
      RAISE EXCEPTION '0295 original expiry ignored private roots';
    EXCEPTION WHEN SQLSTATE '55000' THEN
      IF SQLERRM<>'personal workspace dependencies remain' THEN RAISE; END IF;
    END;
    IF (SELECT state FROM facts_before_0295) IS DISTINCT FROM pg_temp.fixture_database_state()
      OR (SELECT versions FROM facts_before_0295) IS DISTINCT FROM pg_temp.row_versions_0290()
    THEN RAISE EXCEPTION '0295 original refusal changed rows'; END IF;
  END LOOP;
END
$baseline$;

CREATE TEMP VIEW schema_0295 AS
SELECT (SELECT jsonb_agg((to_jsonb(p)-'proargdefaults')||jsonb_build_object('arguments',pg_get_function_arguments(p.oid)) ORDER BY p.oid)
        FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('app_data','app_private')) AS routines,
       (SELECT jsonb_agg(to_jsonb(t) ORDER BY t.oid) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid
        JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('app_data','app_private')) AS triggers;
CREATE TEMP TABLE schema_before_0295 AS TABLE schema_0295;

SAVEPOINT candidate_0295;
\ir shared/triple_merge_artifacts_clearance_0295.sql
\ir shared/triple_merge_artifacts_proof_0295.sql
ROLLBACK TO candidate_0295;
DO $rollback$
BEGIN
  IF EXISTS(TABLE schema_before_0295 EXCEPT TABLE schema_0295)
    OR (SELECT state FROM facts_before_0295) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR (SELECT versions FROM facts_before_0295) IS DISTINCT FROM pg_temp.row_versions_0290()
    OR to_regclass('pg_temp.clearance_keys_0278') IS NOT NULL OR to_regclass('pg_temp.clearance_0283') IS NOT NULL
    OR to_regclass('pg_temp.merge_clearance_keys_0280') IS NOT NULL OR to_regclass('pg_temp.shared_artifact_0287') IS NOT NULL
    OR to_regprocedure('pg_temp.clear_artifact_merge_0287(uuid,uuid[],uuid[],timestamptz)') IS NOT NULL
    OR to_regprocedure('pg_temp.clear_combined_personal_0285(uuid,uuid[],uuid[])') IS NOT NULL
  THEN RAISE EXCEPTION '0295 candidate factual or structural rollback incomplete'; END IF;
END
$rollback$;
ROLLBACK;

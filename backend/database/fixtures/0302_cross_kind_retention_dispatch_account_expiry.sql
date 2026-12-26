-- Disposable synthetic PG16. The optional legacy seed commits real history.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/database_state.sql
\ir shared/mixed_reuse_observations_0290.sql
\ir shared/partial_dispatch_retry_0300.sql

\if :{?check_0226_cross_kind_dispatch}
CREATE TEMP TABLE scope_0280 AS TABLE public.fixture_0302_scope;
CREATE TEMP TABLE merges_0280 AS TABLE public.fixture_0302_merges;
CREATE TEMP TABLE dispatch_0280 AS TABLE public.fixture_0302_dispatch;
CREATE TEMP TABLE pending_0280 AS TABLE public.fixture_0302_pending;
CREATE TEMP TABLE targets_0280 AS TABLE public.fixture_0302_targets;
CREATE TEMP TABLE contacts_0280 AS TABLE public.fixture_0302_contacts;
CREATE TEMP TABLE end_manifest_0280 AS TABLE public.fixture_0302_manifests;
CREATE TEMP TABLE dispatch_evidence_0300 AS TABLE public.fixture_0302_evidence;
CREATE TEMP TABLE cross_kind_0302 AS TABLE public.fixture_0302_cross_kind;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0302_before)
  THEN RAISE EXCEPTION '0302 upgrade changed actual cross-kind dispatch history'; END IF;
END
$upgrade$;
\else
\if :{?seed_0226_cross_kind_dispatch}
\else
-- The original 0300 ordinary target has no matching phone or email. Check
-- that exact fixture at the real preview boundary and restore the trial.
SAVEPOINT missing_pair_identity_0302;
\ir shared/partial_dispatch_seed_0300.sql
DO $blank$
DECLARE a record; skipped uuid; partner uuid; saved jsonb; versions jsonb;
BEGIN
  SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
  SELECT u.promotion_target_id INTO STRICT skipped FROM app_private.personal_target_expiry_dispatch_units_v1 u
  JOIN dispatch_0280 d USING(request_id) WHERE (u.actor_app_user_id,d.label,u.outcome)=(a.app_user_id,'due','skipped');
  IF NOT EXISTS (SELECT FROM app_data.promotion_targets WHERE promotion_target_id=skipped AND phone IS NULL AND email IS NULL)
  THEN RAISE EXCEPTION '0302 original blank matching data missing'; END IF;
  SELECT (target->>'target_id')::uuid INTO STRICT partner FROM app_data.create_promotion_target(
    a.app_user_id,a.workspace_id,a.project_id,'person','0302 unmatchable control',NULL,NULL,'0302-no-match');
  saved:=pg_temp.fixture_database_state();
  versions:=pg_temp.row_versions_0290();
  BEGIN
    PERFORM app_data.preview_personal_target_pair_v1('https://synthetic-0280.example.test',a.subject,a.project_id,skipped,partner);
    RAISE EXCEPTION '0302 unmatchable ordinary target passed actual preview';
  EXCEPTION WHEN insufficient_privilege THEN
    IF SQLERRM<>'personal target pair preview is forbidden' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0302 real preview rejection changed data'; END IF;
END
$blank$;
ROLLBACK TO missing_pair_identity_0302;
\endif

-- Supply matching information through the native create input from the start.
SET LOCAL fixture_0280.ordinary_target_phone='+1 312 555 0302';
\ir shared/partial_dispatch_seed_0300.sql
\ir shared/cross_kind_dispatch_seed_0302.sql
\if :{?seed_0226_cross_kind_dispatch}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0302 requires actual 0226 before upgrade'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0302_scope AS TABLE scope_0280;
CREATE TABLE public.fixture_0302_merges AS TABLE merges_0280;
CREATE TABLE public.fixture_0302_dispatch AS TABLE dispatch_0280;
CREATE TABLE public.fixture_0302_pending AS TABLE pending_0280;
CREATE TABLE public.fixture_0302_targets AS TABLE targets_0280;
CREATE TABLE public.fixture_0302_contacts AS TABLE contacts_0280;
CREATE TABLE public.fixture_0302_manifests AS TABLE end_manifest_0280;
CREATE TABLE public.fixture_0302_evidence AS TABLE dispatch_evidence_0300;
CREATE TABLE public.fixture_0302_cross_kind AS TABLE cross_kind_0302;
CREATE TABLE public.fixture_0302_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

SET CONSTRAINTS ALL IMMEDIATE;
\ir shared/terminal_merge_sources_0280.sql
\ir shared/cross_kind_dispatch_proof_0302.sql
ROLLBACK;

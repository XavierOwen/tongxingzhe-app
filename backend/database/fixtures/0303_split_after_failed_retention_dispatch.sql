-- Disposable synthetic PG16. The optional legacy seed commits real history.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/database_state.sql
\ir shared/mixed_reuse_observations_0290.sql
\ir shared/partial_dispatch_retry_0300.sql

\if :{?check_0226_split_after_failed_dispatch}
CREATE TEMP TABLE scope_0280 AS TABLE public.fixture_0303_scope;
CREATE TEMP TABLE merges_0280 AS TABLE public.fixture_0303_merges;
CREATE TEMP TABLE dispatch_0280 AS TABLE public.fixture_0303_dispatch;
CREATE TEMP TABLE pending_0280 AS TABLE public.fixture_0303_pending;
CREATE TEMP TABLE targets_0280 AS TABLE public.fixture_0303_targets;
CREATE TEMP TABLE contacts_0280 AS TABLE public.fixture_0303_contacts;
CREATE TEMP TABLE end_manifest_0280 AS TABLE public.fixture_0303_manifests;
CREATE TEMP TABLE dispatch_evidence_0300 AS TABLE public.fixture_0303_evidence;
CREATE TEMP TABLE split_after_failure_0303 AS TABLE public.fixture_0303_split;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0303_before)
  THEN RAISE EXCEPTION '0303 upgrade changed actual split and original failed dispatch history'; END IF;
END
$upgrade$;
\else
\ir shared/partial_dispatch_seed_0300.sql
\ir shared/split_after_failed_dispatch_seed_0303.sql
\if :{?seed_0226_split_after_failed_dispatch}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0303 requires actual 0226 before upgrade'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0303_scope AS TABLE scope_0280;
CREATE TABLE public.fixture_0303_merges AS TABLE merges_0280;
CREATE TABLE public.fixture_0303_dispatch AS TABLE dispatch_0280;
CREATE TABLE public.fixture_0303_pending AS TABLE pending_0280;
CREATE TABLE public.fixture_0303_targets AS TABLE targets_0280;
CREATE TABLE public.fixture_0303_contacts AS TABLE contacts_0280;
CREATE TABLE public.fixture_0303_manifests AS TABLE end_manifest_0280;
CREATE TABLE public.fixture_0303_evidence AS TABLE dispatch_evidence_0300;
CREATE TABLE public.fixture_0303_split AS TABLE split_after_failure_0303;
CREATE TABLE public.fixture_0303_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

SET CONSTRAINTS ALL IMMEDIATE;
\ir shared/terminal_merge_sources_0280.sql
\ir shared/split_after_failed_dispatch_proof_0303.sql
ROLLBACK;

-- Disposable synthetic PG16. The optional legacy seed commits real history.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/database_state.sql
\ir shared/mixed_reuse_observations_0290.sql
\ir shared/partial_dispatch_retry_0300.sql

\if :{?check_0226_standalone_retention}
CREATE TEMP TABLE scope_0280 AS TABLE public.fixture_0305_scope;
CREATE TEMP TABLE merges_0280 AS TABLE public.fixture_0305_merges;
CREATE TEMP TABLE dispatch_0280 AS TABLE public.fixture_0305_dispatch;
CREATE TEMP TABLE pending_0280 AS TABLE public.fixture_0305_pending;
CREATE TEMP TABLE targets_0280 AS TABLE public.fixture_0305_targets;
CREATE TEMP TABLE contacts_0280 AS TABLE public.fixture_0305_contacts;
CREATE TEMP TABLE end_manifest_0280 AS TABLE public.fixture_0305_manifests;
CREATE TEMP TABLE dispatch_evidence_0300 AS TABLE public.fixture_0305_evidence;
CREATE TEMP TABLE standalone_0305 AS TABLE public.fixture_0305_standalone;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0305_before)
  THEN RAISE EXCEPTION '0305 upgrade changed actual standalone retention and original mixed dispatch history'; END IF;
END
$upgrade$;
\else
\ir shared/partial_dispatch_seed_0300.sql
\ir shared/standalone_retention_seed_0305.sql
\if :{?seed_0226_standalone_retention}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0305 requires actual 0226 before upgrade'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0305_scope AS TABLE scope_0280;
CREATE TABLE public.fixture_0305_merges AS TABLE merges_0280;
CREATE TABLE public.fixture_0305_dispatch AS TABLE dispatch_0280;
CREATE TABLE public.fixture_0305_pending AS TABLE pending_0280;
CREATE TABLE public.fixture_0305_targets AS TABLE targets_0280;
CREATE TABLE public.fixture_0305_contacts AS TABLE contacts_0280;
CREATE TABLE public.fixture_0305_manifests AS TABLE end_manifest_0280;
CREATE TABLE public.fixture_0305_evidence AS TABLE dispatch_evidence_0300;
CREATE TABLE public.fixture_0305_standalone AS TABLE standalone_0305;
CREATE TABLE public.fixture_0305_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

SET CONSTRAINTS ALL IMMEDIATE;
\ir shared/terminal_merge_sources_0280.sql
\ir shared/standalone_retention_proof_0305.sql
ROLLBACK;

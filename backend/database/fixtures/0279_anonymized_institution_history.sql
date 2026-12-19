-- Disposable synthetic PostgreSQL 16 database only.
\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/direct_account_fk_counts_0254.sql
\ir shared/followup_roles_catalog_0277.sql

\if :{?check_0226_anonymized_institution}
CREATE TEMP TABLE actor_0226 AS TABLE public.fixture_0279_actor;
CREATE TEMP TABLE samples_0277 AS TABLE public.fixture_0279_samples;
CREATE TEMP TABLE personal_controls_0277 AS TABLE public.fixture_0279_personal_controls;
CREATE TEMP TABLE redaction_relations_0279 AS TABLE public.fixture_0279_redactions;
CREATE TEMP TABLE anonymizations_0279 AS TABLE public.fixture_0279_anonymizations;
CREATE TEMP TABLE personal_redaction_0279 AS TABLE public.fixture_0279_personal_redaction;
CREATE TEMP TABLE reverse_relation_0279 AS TABLE public.fixture_0279_reverse;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0279_before)
  THEN RAISE EXCEPTION '0279 upgrade changed anonymized endpoint history'; END IF;
END
$upgrade$;
\else
\set subject_0226 'fixture-0279-institution-anon'
\ir shared/followup_roles_seed_0277.sql
\ir shared/anonymized_institution_seed_0279.sql
\if :{?seed_0226_anonymized_institution}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0279 requires a populated 0226 database'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0279_actor AS TABLE actor_0226;
CREATE TABLE public.fixture_0279_samples AS TABLE samples_0277;
CREATE TABLE public.fixture_0279_personal_controls AS TABLE personal_controls_0277;
CREATE TABLE public.fixture_0279_redactions AS TABLE redaction_relations_0279;
CREATE TABLE public.fixture_0279_anonymizations AS TABLE anonymizations_0279;
CREATE TABLE public.fixture_0279_personal_redaction AS TABLE personal_redaction_0279;
CREATE TABLE public.fixture_0279_reverse AS TABLE reverse_relation_0279;
CREATE TABLE public.fixture_0279_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

\ir shared/followup_rows_0277.sql
CREATE TEMP TABLE history_before_expiry_0279 AS
SELECT r.* FROM followup_rows_0277 r WHERE r.workspace_id IN (
  SELECT org_id FROM actor_0226 UNION ALL SELECT second_org_id FROM actor_0226
  UNION ALL SELECT c.workspace_id FROM personal_controls_0277 c JOIN actor_0226 a ON a.other_id=c.actor_id);
SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM actor_0226;
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id=(SELECT cycle FROM actor_0226);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM actor_0226);
SET LOCAL session_replication_role=origin;
SELECT app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,cycle) FROM actor_0226;
SET CONSTRAINTS ALL IMMEDIATE;
DO $expiry$
BEGIN
  IF EXISTS (TABLE history_before_expiry_0279 EXCEPT TABLE followup_rows_0277)
  THEN RAISE EXCEPTION '0279 ordinary account expiry changed the unrelated retention history'; END IF;
END
$expiry$;
CREATE TEMP TABLE facts_before_0279 AS SELECT pg_temp.fixture_database_state() AS state;

\ir shared/followup_roles_transition_0277.sql
\ir shared/anonymized_institution_transition_0279.sql
\ir shared/anonymized_institution_proof_0279.sql
\ir shared/anonymized_institution_purge_0279.sql

ROLLBACK TO transition_0277;
DO $rollback$
BEGIN
  IF EXISTS (TABLE schema_before_0277 EXCEPT TABLE schema_0277)
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM facts_before_0279)
  THEN RAISE EXCEPTION '0279 candidate identity, retention and structure rollback failed'; END IF;
END
$rollback$;
ROLLBACK;

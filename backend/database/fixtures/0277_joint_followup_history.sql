-- Disposable PG16 synthetic database only. The pre-upgrade seed is optional.
\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/direct_account_fk_counts_0254.sql

\ir shared/followup_roles_catalog_0277.sql

\if :{?check_0226_followup_roles}
CREATE TEMP TABLE actor_0226 AS TABLE public.fixture_0277_actor;
CREATE TEMP TABLE samples_0277 AS TABLE public.fixture_0277_samples;
CREATE TEMP TABLE personal_controls_0277 AS TABLE public.fixture_0277_personal;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0277_before)
  THEN RAISE EXCEPTION '0277 upgrade changed populated follow-up history'; END IF;
END
$upgrade$;
\else
\set subject_0226 'fixture-0277-followup-role'
\ir shared/followup_roles_seed_0277.sql
\if :{?seed_0226_followup_roles}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0277 requires 0226 before upgrade'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0277_actor AS TABLE actor_0226;
CREATE TABLE public.fixture_0277_samples AS TABLE samples_0277;
CREATE TABLE public.fixture_0277_personal AS TABLE personal_controls_0277;
CREATE TABLE public.fixture_0277_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

\ir shared/followup_rows_0277.sql
CREATE TEMP TABLE organization_history_before_0277 AS SELECT r.* FROM followup_rows_0277 r JOIN app_data.workspaces w USING(workspace_id)
WHERE w.workspace_kind='organization';
CREATE TEMP TABLE continuing_personal_before_0277 AS SELECT r.* FROM followup_rows_0277 r JOIN personal_controls_0277 c USING(workspace_id)
JOIN actor_0226 a ON a.other_id=c.actor_id;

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
  IF EXISTS (TABLE organization_history_before_0277 EXCEPT SELECT r.* FROM followup_rows_0277 r JOIN app_data.workspaces w USING(workspace_id) WHERE w.workspace_kind='organization')
    OR EXISTS (TABLE continuing_personal_before_0277 EXCEPT SELECT r.* FROM followup_rows_0277 r JOIN personal_controls_0277 c USING(workspace_id)
      JOIN actor_0226 a ON a.other_id=c.actor_id)
    OR EXISTS (SELECT FROM app_data.workspaces w JOIN personal_controls_0277 c USING(workspace_id)
      JOIN actor_0226 a ON a.app_user_id=c.actor_id)
  THEN RAISE EXCEPTION '0277 expiry changed organization history or missed personal clearance'; END IF;
END
$expiry$;
CREATE TEMP TABLE facts_before_0277 AS SELECT pg_temp.fixture_database_state() AS state;

\ir shared/followup_roles_transition_0277.sql
\ir shared/followup_roles_proof_0277.sql
\ir shared/followup_roles_purge_0277.sql
ROLLBACK TO transition_0277;
DO $rollback$
BEGIN
  IF EXISTS (TABLE schema_before_0277 EXCEPT TABLE schema_0277)
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM facts_before_0277)
  THEN RAISE EXCEPTION '0277 candidate structure or facts failed to roll back'; END IF;
END
$rollback$;
ROLLBACK;

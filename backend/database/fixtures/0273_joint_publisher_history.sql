-- Disposable PG16 only. Only the optional pre-upgrade synthetic seed commits.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/direct_account_fk_counts_0254.sql
\set fixture_0164_definitions_only true
\ir 0164_management_report_frozen_periods.sql
\unset fixture_0164_definitions_only
CREATE TEMP TABLE families_0273 AS
SELECT family,('app_private.management_'||family||'_week_v2_releases')::regclass AS relation,
  ('app_private.release_management_'||family||'_week_v2(uuid,uuid,uuid)')::regprocedure AS writer
FROM (VALUES ('channel'),('interest'),('current_city'),('original_region'),('consent')) names(family);

CREATE TEMP VIEW schema_0273 AS
WITH tables AS (SELECT relation::oid AS id FROM families_0273
  UNION ALL SELECT 'app_data.organization_memberships'::regclass)
SELECT
  (SELECT jsonb_agg(to_jsonb(a) ORDER BY attrelid,attnum) FROM pg_attribute a JOIN tables t ON t.id=a.attrelid) AS columns,
  (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.oid) FROM pg_constraint c JOIN tables t ON t.id=c.conrelid) AS constraints,
  (SELECT jsonb_agg(to_jsonb(g) ORDER BY g.oid) FROM pg_trigger g JOIN tables t ON t.id=g.tgrelid) AS triggers,
  (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.oid) FROM pg_proc p WHERE p.oid IN (SELECT writer FROM families_0273)
    OR p.oid IN ('app_private.resolve_management_report_authorization_v1(uuid,uuid,text)'::regprocedure,
      'app_private.protect_membership_history_v1()'::regprocedure,
      'app_private.reject_management_report_history_mutation()'::regprocedure,
      'app_private.finalize_organization_purge_v1(uuid,uuid)'::regprocedure)) AS routines;
CREATE TEMP TABLE original_schema_0273 AS TABLE schema_0273;

\if :{?check_0226_joint_publishers}
CREATE TEMP TABLE scope_0273 AS TABLE public.fixture_0273_scope;
CREATE TEMP TABLE publishers_0273 AS TABLE public.fixture_0273_publishers;
CREATE TEMP TABLE requests_0273 AS TABLE public.fixture_0273_requests;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0273_before)
  THEN RAISE EXCEPTION '0273 upgrade did not preserve released history'; END IF;
END
$upgrade$;
\else
\ir shared/publisher_seed_0273.sql
\if :{?seed_0226_joint_publishers}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0273 requires 0226 before upgrade'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0273_scope AS TABLE scope_0273;
CREATE TABLE public.fixture_0273_publishers AS TABLE publishers_0273;
CREATE TABLE public.fixture_0273_requests AS TABLE requests_0273;
CREATE TABLE public.fixture_0273_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM publishers_0273;
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id IN (SELECT cycle FROM publishers_0273);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id IN (SELECT cycle FROM publishers_0273);
SET LOCAL session_replication_role=origin;
SELECT app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,cycle) FROM publishers_0273;
SET CONSTRAINTS ALL IMMEDIATE;
CREATE TEMP TABLE original_state_0273 AS SELECT pg_temp.fixture_database_state() AS state;
\ir shared/publisher_transition_0273.sql
\ir shared/publisher_proof_0273.sql
\ir shared/publisher_replay_0273.sql
\ir shared/publisher_purge_0273.sql
ROLLBACK TO transition_0273;
DO $rollback$
BEGIN
  IF EXISTS (TABLE original_schema_0273 EXCEPT TABLE schema_0273)
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM original_state_0273)
  THEN RAISE EXCEPTION '0273 failed to restore schema or data'; END IF;
END
$rollback$;
ROLLBACK;

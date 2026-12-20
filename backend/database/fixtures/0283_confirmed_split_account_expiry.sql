-- Disposable synthetic PostgreSQL 16. No candidate changes persist.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/database_state.sql
\ir shared/direct_account_fk_counts_0254.sql

\if :{?check_0226_confirmed_split}
CREATE TEMP TABLE scope_0283 AS TABLE public.fixture_0283_scope;
CREATE TEMP TABLE merge_0283 AS TABLE public.fixture_0283_merge;
CREATE TEMP TABLE pending_0283 AS TABLE public.fixture_0283_pending;
CREATE TEMP TABLE contacts_0283 AS TABLE public.fixture_0283_contacts;
CREATE TEMP TABLE children_0283 AS TABLE public.fixture_0283_children;
DO $upgraded$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0283_before)
  THEN RAISE EXCEPTION '0283 0227 upgrade changed real confirmed split history'; END IF;
END
$upgraded$;
\else
\ir shared/confirmed_split_seed_0283.sql
\if :{?seed_0226_confirmed_split}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0283 requires actual 0226 before upgrade'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0283_scope AS TABLE scope_0283;
CREATE TABLE public.fixture_0283_merge AS TABLE merge_0283;
CREATE TABLE public.fixture_0283_pending AS TABLE pending_0283;
CREATE TABLE public.fixture_0283_contacts AS TABLE contacts_0283;
CREATE TABLE public.fixture_0283_children AS TABLE children_0283;
CREATE TABLE public.fixture_0283_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif
SET CONSTRAINTS ALL IMMEDIATE;

CREATE FUNCTION pg_temp.replay_split_0283(requested_label text) RETURNS timestamptz LANGUAGE sql AS $replay$
SELECT app_private.confirm_personal_merge_mixed_resolutions_v2(s.app_user_id,s.workspace_id,s.project_id,
  m.mixed_request_id,m.generation_id,m.known_fingerprint,m.contact_fingerprint,m.project_fingerprint,
  m.resolution_fingerprint,m.contact_assignments,m.contact_choices,m.project_assignments,m.project_choices,m.explicit_entry_ack)
FROM scope_0283 s JOIN merge_0283 m USING(label) WHERE s.label=requested_label
$replay$;
CREATE FUNCTION pg_temp.request_due_0283() RETURNS void LANGUAGE plpgsql AS $due$
BEGIN
  PERFORM app_private.request_account_deletion_v1(app_user_id,cycle) FROM scope_0283 WHERE label='due';
  -- The synthetic cycle clock is advanced to the account recovery deadline.
  SET LOCAL session_replication_role=replica;
  UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
  WHERE deletion_request_id=(SELECT cycle FROM scope_0283 WHERE label='due');
  UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
  WHERE request_id=(SELECT cycle FROM scope_0283 WHERE label='due');
  SET LOCAL session_replication_role=origin;
END
$due$;

\ir shared/confirmed_split_sources_0283.sql
DO $seed$
DECLARE s record; saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  IF (SELECT count(DISTINCT mixed_request_id) FROM merge_0283)<>1 OR
    (SELECT count(DISTINCT activation_request_id) FROM merge_0283)<>1
    OR (SELECT count(*) FROM confirmed_generations_0283 g JOIN merge_0283 m USING(generation_id) WHERE g.valid_source)<>2
  THEN RAISE EXCEPTION '0283 actual confirmations or actor-scoped request control missing'; END IF;
  FOR s IN TABLE merge_0283 LOOP
    IF pg_temp.replay_split_0283(s.label) IS DISTINCT FROM s.confirmed_at
    THEN RAISE EXCEPTION '0283 original mixed replay mismatch'; END IF;
  END LOOP;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0283 original replay changed history'; END IF;
END
$seed$;

SAVEPOINT original_due_0283;
SELECT pg_temp.request_due_0283();
DO $baseline$
DECLARE a record; saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT a FROM scope_0283 WHERE label='due';
  IF NOT EXISTS (SELECT FROM confirmed_generations_0283 g WHERE g.actor_id=a.app_user_id AND g.valid_source)
  THEN RAISE EXCEPTION '0283 confirmed live proof unexpectedly lost on account deletion request'; END IF;
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0283 actual account expiry ignored confirmed split dependencies';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'personal workspace dependencies remain' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0283 actual expiry refusal changed history'; END IF;
END
$baseline$;
ROLLBACK TO original_due_0283;

CREATE TEMP VIEW schema_0283 AS
SELECT jsonb_agg((to_jsonb(p)-'proargdefaults')||jsonb_build_object('arguments',pg_get_function_arguments(p.oid)) ORDER BY p.oid) AS routines
FROM pg_proc p WHERE p.oid IN (
  'app_private.reject_personal_target_merge_history_mutation_v1()'::regprocedure,
  'app_data.reject_promotion_target_audit_mutation()'::regprocedure,
  'app_private.personal_merge_mixed_project_entry_resolution_proof_v1(uuid,uuid)'::regprocedure,
  'app_private.personal_merge_mixed_resolution_proof_v1(uuid,uuid)'::regprocedure,
  'app_private.purge_due_personal_workspace_v1(uuid,uuid)'::regprocedure,
  'app_private.purge_due_personal_contact_history_v1(uuid,uuid)'::regprocedure,
  'app_private.expire_due_account_workspace_and_memberships_v1(uuid,uuid)'::regprocedure);
CREATE TEMP TABLE schema_before_0283 AS TABLE schema_0283;
CREATE TEMP TABLE facts_before_0283 AS SELECT pg_temp.fixture_database_state() AS state;

SAVEPOINT candidate_0283;
\ir shared/confirmed_split_clearance_0283.sql
\ir shared/confirmed_split_proof_0283.sql
ROLLBACK TO candidate_0283;
DO $rollback$
BEGIN
  IF EXISTS(TABLE schema_before_0283 EXCEPT TABLE schema_0283)
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM facts_before_0283)
  THEN RAISE EXCEPTION '0283 original history or database structure did not return'; END IF;
END
$rollback$;
ROLLBACK;

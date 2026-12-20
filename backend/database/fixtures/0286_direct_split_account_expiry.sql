-- Disposable synthetic PostgreSQL 16. No candidate changes persist.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/database_state.sql
\ir shared/direct_account_fk_counts_0254.sql

\if :{?check_0226_direct_split}
CREATE TEMP TABLE scope_0286 AS TABLE public.fixture_0286_scope;
CREATE TEMP TABLE merge_0286 AS TABLE public.fixture_0286_merge;
CREATE TEMP TABLE pending_0286 AS TABLE public.fixture_0286_pending;
CREATE TEMP TABLE contacts_0286 AS TABLE public.fixture_0286_contacts;
DO $upgraded$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0286_before)
  THEN RAISE EXCEPTION '0286 0227 upgrade changed real direct split history'; END IF;
END
$upgraded$;
\else
\ir shared/direct_split_seed_0286.sql
\if :{?seed_0226_direct_split}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0286 requires actual 0226 before upgrade'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0286_scope AS TABLE scope_0286;
CREATE TABLE public.fixture_0286_merge AS TABLE merge_0286;
CREATE TABLE public.fixture_0286_pending AS TABLE pending_0286;
CREATE TABLE public.fixture_0286_contacts AS TABLE contacts_0286;
CREATE TABLE public.fixture_0286_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif
SET CONSTRAINTS ALL IMMEDIATE;

CREATE FUNCTION pg_temp.replay_0286(requested_label text) RETURNS TABLE(kind text,ended_at timestamptz) LANGUAGE sql AS $replay$
SELECT m.kind,CASE m.kind
  WHEN 'known' THEN app_private.end_known_source_personal_target_merge_generation_v1(s.app_user_id,s.workspace_id,s.project_id,
    m.split_request_id,m.generation_id,m.known_fingerprint)
  WHEN 'contact' THEN app_private.confirm_personal_merge_contact_resolutions_v1(s.app_user_id,s.workspace_id,s.project_id,
    m.split_request_id,m.generation_id,m.known_fingerprint,m.pending_fingerprint,m.resolution_fingerprint,m.assignments,m.choices)
  WHEN 'project' THEN app_private.confirm_personal_merge_project_relationship_resolutions_v1(s.app_user_id,s.workspace_id,s.project_id,
    m.split_request_id,m.generation_id,m.known_fingerprint,m.pending_fingerprint,m.resolution_fingerprint,m.assignments,m.choices)
END FROM scope_0286 s JOIN merge_0286 m USING(label) WHERE s.label=requested_label
$replay$;
CREATE FUNCTION pg_temp.request_due_0286() RETURNS void LANGUAGE plpgsql AS $due$
BEGIN
  PERFORM app_private.request_account_deletion_v1(app_user_id,cycle) FROM scope_0286 WHERE label='due';
  -- The synthetic cycle clock is advanced to the account recovery deadline.
  SET LOCAL session_replication_role=replica;
  UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
  WHERE deletion_request_id=(SELECT cycle FROM scope_0286 WHERE label='due');
  UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
  WHERE request_id=(SELECT cycle FROM scope_0286 WHERE label='due');
  SET LOCAL session_replication_role=origin;
END
$due$;


\ir shared/direct_split_sources_0286.sql
DO $seed$
DECLARE saved jsonb:=pg_temp.fixture_database_state(); actor_label text;
BEGIN
  IF (SELECT count(*) FROM merge_0286)<>6
    OR (SELECT count(DISTINCT split_request_id) FROM merge_0286)<>3
    OR (SELECT count(DISTINCT activation_request_id) FROM merge_0286)<>3
    OR (SELECT count(*) FROM confirmed_generations_0283 g JOIN merge_0286 m USING(generation_id) WHERE g.valid_source)<>6
  THEN RAISE EXCEPTION '0286 actual direct split source or actor-scoped request control missing'; END IF;
  FOREACH actor_label IN ARRAY ARRAY['due','control'] LOOP
    IF EXISTS (SELECT * FROM pg_temp.replay_0286(actor_label) EXCEPT
      SELECT kind,ended_at FROM merge_0286 WHERE label=actor_label)
    THEN RAISE EXCEPTION '0286 original replay mismatch'; END IF;
  END LOOP;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0286 original replay changed history'; END IF;
END
$seed$;

SELECT pg_temp.request_due_0286();
DO $baseline$
DECLARE a record; saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT a FROM scope_0286 WHERE label='due';
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0286 actual account expiry ignored direct split dependencies';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'personal workspace dependencies remain' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0286 actual expiry refusal changed history'; END IF;
END
$baseline$;
CREATE TEMP VIEW schema_0286 AS
SELECT jsonb_agg((to_jsonb(p)-'proargdefaults')||jsonb_build_object('arguments',pg_get_function_arguments(p.oid)) ORDER BY p.oid) AS routines
FROM pg_proc p WHERE p.oid IN (
  'app_private.reject_personal_target_merge_history_mutation_v1()'::regprocedure,
  'app_data.reject_promotion_target_audit_mutation()'::regprocedure,
  'app_private.personal_merge_contact_resolution_proof_v1(uuid,uuid)'::regprocedure,
  'app_private.personal_merge_project_relationship_resolution_proof_v1(uuid,uuid)'::regprocedure,
  'app_private.purge_due_personal_workspace_v1(uuid,uuid)'::regprocedure,
  'app_private.purge_due_personal_contact_history_v1(uuid,uuid)'::regprocedure,
  'app_private.expire_due_account_workspace_and_memberships_v1(uuid,uuid)'::regprocedure);
CREATE TEMP TABLE schema_before_0286 AS TABLE schema_0286;
CREATE TEMP TABLE facts_before_0286 AS SELECT pg_temp.fixture_database_state() AS state;


SAVEPOINT candidate_0286;
\ir shared/confirmed_split_clearance_0283.sql
\ir shared/direct_split_proof_0286.sql
ROLLBACK TO candidate_0286;
DO $rollback$
BEGIN
  IF EXISTS(TABLE schema_before_0286 EXCEPT TABLE schema_0286)
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM facts_before_0286)
  THEN RAISE EXCEPTION '0286 original history or database structure did not return'; END IF;
END
$rollback$;
ROLLBACK;

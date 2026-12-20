-- Disposable synthetic PostgreSQL 16. All candidate changes roll back.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/database_state.sql
\ir shared/direct_account_fk_counts_0254.sql
\ir shared/reused_merge_observations_0289.sql

\if :{?check_0226_reused_target}
CREATE TEMP TABLE scope_0289 AS TABLE public.fixture_0289_scope;
CREATE TEMP TABLE merges_0289 AS TABLE public.fixture_0289_merges;
CREATE TEMP TABLE contacts_0289 AS TABLE public.fixture_0289_contacts;
CREATE TEMP TABLE observations_0289 AS TABLE public.fixture_0289_observations;
DO $upgraded$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0289_before)
  THEN RAISE EXCEPTION '0289 upgrade changed actual reused target history'; END IF;
END
$upgraded$;
\else
\ir shared/reused_merge_seed_0289.sql
\if :{?seed_0226_reused_target}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0289 requires actual 0226 before upgrade'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0289_scope AS TABLE scope_0289;
CREATE TABLE public.fixture_0289_merges AS TABLE merges_0289;
CREATE TABLE public.fixture_0289_contacts AS TABLE contacts_0289;
CREATE TABLE public.fixture_0289_observations AS TABLE observations_0289;
CREATE TABLE public.fixture_0289_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

SET CONSTRAINTS ALL IMMEDIATE;
\ir shared/direct_split_sources_0286.sql

CREATE FUNCTION pg_temp.replay_0289(requested_label text) RETURNS TABLE(epoch integer,ended_at timestamptz)
LANGUAGE sql AS $replay$
SELECT m.epoch,CASE m.epoch
  WHEN 1 THEN app_private.confirm_personal_merge_contact_resolutions_v1(s.app_user_id,s.workspace_id,s.project_id,m.split_request_id,
    m.generation_id,m.known_fingerprint,m.pending_fingerprint,m.resolution_fingerprint,m.assignments,m.choices)
  WHEN 2 THEN app_private.end_known_source_personal_target_merge_generation_v1(s.app_user_id,s.workspace_id,s.project_id,
    m.split_request_id,m.generation_id,m.known_fingerprint)
END FROM scope_0289 s JOIN merges_0289 m USING(label) WHERE s.label=requested_label
$replay$;

-- These proofs distinguish repeat activation from a later business edit. The
-- stale sample has the same catalog size and unchanged historical rows.
DO $native$
DECLARE c record; old_row jsonb; new_row jsonb; saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  IF (SELECT count(*) FROM merges_0289)<>6
    OR (SELECT count(DISTINCT activation_request_id) FROM merges_0289)<>2
    OR (SELECT count(DISTINCT split_request_id) FROM merges_0289)<>2
    OR (SELECT count(*) FROM merges_0289 m JOIN activation_proofs_0280 a USING(generation_id) WHERE a.valid_source)<>6
    OR (SELECT count(*) FROM merges_0289 m JOIN confirmed_generations_0283 g USING(generation_id) WHERE g.valid_source)<>5
    OR EXISTS (SELECT FROM observations_0289 o WHERE o.proof_on_reactivation IS NOT TRUE OR o.proof_after_contact IS NOT TRUE
      OR o.original_facts IS DISTINCT FROM o.after_reactivation OR o.after_second_end IS DISTINCT FROM pg_temp.catalog_0289(o.first_generation)
      OR o.original_receipts IS DISTINCT FROM pg_temp.immutable_first_0289(o.first_generation)
      OR o.proof_after_end IS DISTINCT FROM (o.label<>'stale')
      OR (o.label<>'stale' AND o.original_facts IS DISTINCT FROM o.after_second_end))
    OR EXISTS (SELECT FROM merges_0289 m JOIN confirmed_generations_0283 g USING(generation_id)
      WHERE g.valid_source IS DISTINCT FROM (m.label<>'stale' OR m.epoch=2))
    OR EXISTS (SELECT FROM merges_0289 m JOIN app_private.personal_target_merge_end_events_v1 e USING(generation_id)
      WHERE e.fact_count<=0)
    OR EXISTS (SELECT FROM merges_0289 m JOIN app_private.personal_target_merge_active_members_v1 a USING(generation_id))
  THEN RAISE EXCEPTION '0289 actual sequential proof classification differs'; END IF;

  FOR c IN TABLE scope_0289 LOOP
    IF NOT EXISTS (SELECT FROM merges_0289 prior JOIN merges_0289 newer USING(label)
      JOIN app_private.personal_target_merge_generations_v1 g ON g.generation_id=newer.generation_id
      WHERE prior.label=c.label AND prior.epoch=1 AND newer.epoch=2
        AND prior.first_target=newer.first_target AND prior.second_target<>newer.second_target
        AND prior.ended_at<=g.activated_at_utc
        AND (SELECT count(*) FROM app_private.personal_target_merge_generation_members_v1 m WHERE m.promotion_target_id=prior.first_target)=2)
      OR (SELECT count(*) FROM merges_0289 m JOIN contacts_0289 k USING(label)
        JOIN app_data.contact_target_links l ON l.contact_id=k.contact_id
          AND l.merge_generation_id=m.generation_id AND l.promotion_target_id=m.first_target
        WHERE m.label=c.label AND (m.epoch,k.kind) IN ((1,'first-known'),(2,'second-known')) )<>2
    THEN RAISE EXCEPTION '0289 shared target or two original known links missing: %',c.label; END IF;
    IF EXISTS(SELECT * FROM pg_temp.replay_0289(c.label) EXCEPT SELECT epoch,ended_at FROM merges_0289 WHERE label=c.label)
    THEN RAISE EXCEPTION '0289 original replay differs for %',c.label; END IF;
  END LOOP;

  SELECT x INTO STRICT old_row FROM observations_0289 o CROSS JOIN LATERAL jsonb_array_elements(o.original_facts) x WHERE o.label='stale'
  EXCEPT SELECT x FROM observations_0289 o CROSS JOIN LATERAL jsonb_array_elements(o.after_second_end) x WHERE o.label='stale';
  SELECT x INTO STRICT new_row FROM observations_0289 o CROSS JOIN LATERAL jsonb_array_elements(o.after_second_end) x WHERE o.label='stale'
  EXCEPT SELECT x FROM observations_0289 o CROSS JOIN LATERAL jsonb_array_elements(o.original_facts) x WHERE o.label='stale';
  IF old_row->>0<>'project_relationship' OR new_row->>0<>'project_relationship'
    OR (old_row->>1,old_row->>2,old_row->>3) IS DISTINCT FROM (new_row->>1,new_row->>2,'2')
    OR new_row->>3<>'3' OR old_row->>4=new_row->>4
    OR NOT EXISTS (SELECT FROM merges_0289 prior JOIN merges_0289 newer USING(label)
      JOIN app_data.promotion_target_project_relationships p ON p.promotion_target_id=prior.first_target
      JOIN app_data.promotion_target_relationship_revisions v ON (v.promotion_target_id,v.project_id,v.revision_number)
        =(p.promotion_target_id,p.project_id,p.current_revision)
      WHERE prior.label='stale' AND prior.epoch=1 AND newer.epoch=2 AND p.current_revision=3
        AND p.merge_generation_id=prior.generation_id AND v.merge_generation_id=newer.generation_id)
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0289 stale proof does not match a real unchanged-ownership relationship-head update'; END IF;
END
$native$;

SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM scope_0289 WHERE label IN ('due','stale');
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id IN (SELECT cycle FROM scope_0289 WHERE label IN ('due','stale'));
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id IN (SELECT cycle FROM scope_0289 WHERE label IN ('due','stale'));
SET LOCAL session_replication_role=origin;
SET CONSTRAINTS ALL IMMEDIATE;

CREATE TEMP TABLE facts_before_0289 AS SELECT pg_temp.fixture_database_state() AS state;
DO $baseline$
DECLARE a record;
BEGIN
  FOR a IN SELECT * FROM scope_0289 WHERE label IN ('due','stale') LOOP
    BEGIN
      PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
      RAISE EXCEPTION '0289 original expiry ignored repeated generation history';
    EXCEPTION WHEN SQLSTATE '55000' THEN
      IF SQLERRM<>'personal workspace dependencies remain' THEN RAISE; END IF;
    END;
  END LOOP;
  IF (SELECT state FROM facts_before_0289) IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0289 original expiry refusal changed history'; END IF;
END
$baseline$;

CREATE TEMP VIEW schema_0289 AS
SELECT (SELECT jsonb_agg((to_jsonb(p)-'proargdefaults')||jsonb_build_object('arguments',pg_get_function_arguments(p.oid)) ORDER BY p.oid)
        FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('app_data','app_private')) AS routines,
       (SELECT jsonb_agg(to_jsonb(t) ORDER BY t.oid) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid
        JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('app_data','app_private')) AS triggers;
CREATE TEMP TABLE schema_before_0289 AS TABLE schema_0289;

-- The earlier 0285 joint candidate uses a deliberately disjoint-member
-- contract. Verify its overlap rejection without changing that contract.
SAVEPOINT overlap_0289;
\set combined_personal_0285 1
\ir shared/terminal_merge_clearance_0280.sql
\ir shared/confirmed_split_clearance_0283.sql
\ir shared/combined_personal_clearance_0285.sql
DO $overlap$
BEGIN
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,cycle) FROM scope_0289 WHERE label='due';
    RAISE EXCEPTION '0289 previous joint candidate accepted its unsupported overlapping history';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'0285 incomplete, overlapping or foreign combined roots' THEN RAISE; END IF;
  END;
  IF (SELECT state FROM facts_before_0289) IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0289 overlap refusal changed history'; END IF;
END
$overlap$;
ROLLBACK TO overlap_0289;
\unset combined_personal_0285

SAVEPOINT candidate_0289;
-- Both generations are completed direct contracts. The 0286 source view and
-- original 0283 clearance can evaluate all generations in one account scope.
\ir shared/confirmed_split_clearance_0283.sql
\ir shared/reused_merge_proof_0289.sql
ROLLBACK TO candidate_0289;
DO $rollback$
BEGIN
  IF EXISTS(TABLE schema_before_0289 EXCEPT TABLE schema_0289)
    OR (SELECT state FROM facts_before_0289) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR to_regclass('pg_temp.clearance_0283') IS NOT NULL OR to_regclass('pg_temp.merge_clearance_keys_0280') IS NOT NULL
  THEN RAISE EXCEPTION '0289 candidate structure or factual rollback incomplete'; END IF;
END
$rollback$;
ROLLBACK;

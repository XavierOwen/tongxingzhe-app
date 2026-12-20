-- Disposable synthetic PG16. All candidate changes roll back.
\set ON_ERROR_STOP on
\set mixed_reuse_0290 1
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/database_state.sql
\ir shared/direct_account_fk_counts_0254.sql
\ir shared/mixed_reuse_observations_0290.sql

\if :{?check_0226_mixed_reuse}
CREATE TEMP TABLE scope_0283 AS TABLE public.fixture_0290_scope;
CREATE TEMP TABLE merge_0283 AS TABLE public.fixture_0290_merge;
CREATE TEMP TABLE pending_0283 AS TABLE public.fixture_0290_pending;
CREATE TEMP TABLE contacts_0283 AS TABLE public.fixture_0290_contacts;
CREATE TEMP TABLE children_0283 AS TABLE public.fixture_0290_children;
CREATE TEMP TABLE later_0290 AS TABLE public.fixture_0290_later;
CREATE TEMP TABLE observations_0290 AS TABLE public.fixture_0290_observations;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0290_before)
  THEN RAISE EXCEPTION '0290 upgrade changed real sequential mixed/direct history'; END IF;
END
$upgrade$;
\else
\ir shared/mixed_reuse_seed_0290.sql
\if :{?seed_0226_mixed_reuse}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0290 requires actual 0226 before upgrade'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0290_scope AS TABLE scope_0283;
CREATE TABLE public.fixture_0290_merge AS TABLE merge_0283;
CREATE TABLE public.fixture_0290_pending AS TABLE pending_0283;
CREATE TABLE public.fixture_0290_contacts AS TABLE contacts_0283;
CREATE TABLE public.fixture_0290_children AS TABLE children_0283;
CREATE TABLE public.fixture_0290_later AS TABLE later_0290;
CREATE TABLE public.fixture_0290_observations AS TABLE observations_0290;
CREATE TABLE public.fixture_0290_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

SET CONSTRAINTS ALL IMMEDIATE;
\ir shared/mixed_reuse_sources_0290.sql

CREATE FUNCTION pg_temp.replay_0290(requested_label text) RETURNS TABLE(epoch integer,ended_at timestamptz)
LANGUAGE sql AS $replay$
SELECT 1,app_private.confirm_personal_merge_mixed_resolutions_v2(s.app_user_id,s.workspace_id,s.project_id,
  m.mixed_request_id,m.generation_id,m.known_fingerprint,m.contact_fingerprint,m.project_fingerprint,
  m.resolution_fingerprint,m.contact_assignments,m.contact_choices,m.project_assignments,m.project_choices,m.explicit_entry_ack)
FROM scope_0283 s JOIN merge_0283 m USING(label) WHERE s.label=requested_label
UNION ALL
SELECT 2,app_private.end_known_source_personal_target_merge_generation_v1(s.app_user_id,s.workspace_id,
  s.project_id,l.split_request_id,l.generation_id,l.known_fingerprint)
FROM scope_0283 s JOIN later_0290 l USING(label) WHERE s.label=requested_label
$replay$;

DO $native$
DECLARE c record; saved jsonb:=pg_temp.fixture_database_state(); versions jsonb:=pg_temp.row_versions_0290();
BEGIN
  IF (SELECT count(*) FROM merge_0283)<>3 OR (SELECT count(*) FROM later_0290)<>3
    OR (SELECT count(DISTINCT mixed_request_id) FROM merge_0283)<>1
    OR (SELECT count(DISTINCT split_request_id) FROM later_0290)<>1
    OR (SELECT count(DISTINCT activation_request_id) FROM merge_0283)<>1
    OR (SELECT count(DISTINCT activation_request_id) FROM later_0290)<>1
    OR (SELECT count(*) FROM confirmed_generations_0283 g JOIN
      (SELECT generation_id FROM merge_0283 UNION ALL SELECT generation_id FROM later_0290) m USING(generation_id) WHERE g.valid_source)<>5
    OR (SELECT count(*) FROM activation_proofs_0280 a JOIN
      (SELECT generation_id FROM merge_0283 UNION ALL SELECT generation_id FROM later_0290) m USING(generation_id) WHERE a.valid_source)<>6
    OR EXISTS (SELECT FROM merge_0283 m JOIN direct_generations_0290 g USING(generation_id) WHERE g.valid_source)
    OR EXISTS (SELECT FROM later_0290 m JOIN mixed_generations_0290 g USING(generation_id) WHERE g.valid_source)
    OR EXISTS (SELECT FROM children_0283 h WHERE ((saved->CASE h.kind
      WHEN 'mixed' THEN 'app_private.personal_merge_mixed_resolution_requests_v1'
      WHEN 'entry' THEN 'app_private.personal_merge_mixed_project_entry_requests_v1'
      WHEN 'origin' THEN 'app_private.personal_merge_mixed_project_entry_origins_v1'
      ELSE h.kind END) @> jsonb_build_array(h.document)) IS NOT TRUE)
    OR EXISTS (SELECT FROM observations_0290 o JOIN merge_0283 m USING(label)
      WHERE jsonb_array_length(o.original_facts)<>10 OR jsonb_array_length(o.after_second_end)<>10
        OR o.proof_on_reactivation IS NOT TRUE OR o.proof_after_contact IS NOT TRUE
        OR o.original_facts IS DISTINCT FROM o.after_reactivation OR o.original_facts IS DISTINCT FROM o.after_contact
        OR o.after_second_end IS DISTINCT FROM pg_temp.catalog_0290(m.generation_id)
        OR o.original_history IS DISTINCT FROM pg_temp.immutable_mixed_0290(m.generation_id)
        OR o.proof_after_end IS DISTINCT FROM (o.label<>'stale')
        OR (o.original_facts IS DISTINCT FROM o.after_second_end) IS DISTINCT FROM (o.label='stale'))
    OR EXISTS (SELECT FROM merge_0283 m JOIN confirmed_generations_0283 g USING(generation_id)
      WHERE g.valid_source IS DISTINCT FROM (m.label<>'stale'))
    OR EXISTS (SELECT FROM later_0290 m JOIN confirmed_generations_0283 g USING(generation_id) WHERE g.valid_source IS NOT TRUE)
    OR (SELECT count(*) FROM merge_0283 m JOIN app_private.personal_target_merge_end_events_v1 e USING(generation_id) WHERE e.fact_count>0)<>3
    OR (SELECT count(*) FROM later_0290 m JOIN app_private.personal_target_merge_end_events_v1 e USING(generation_id) WHERE e.fact_count>0)<>3
    OR NOT EXISTS (SELECT FROM merge_0283 m JOIN later_0290 l USING(label)
      JOIN app_data.promotion_target_project_relationships p ON p.promotion_target_id=l.shared_target
      JOIN app_data.promotion_target_relationship_revisions v ON (v.promotion_target_id,v.project_id,v.revision_number)
        =(p.promotion_target_id,p.project_id,p.current_revision)
      WHERE m.label='stale' AND p.current_revision=4 AND p.merge_generation_id=m.generation_id AND v.merge_generation_id=l.generation_id)
  THEN RAISE EXCEPTION '0290 native mixed/direct classification differs'; END IF;

  FOR c IN TABLE scope_0283 LOOP
    IF NOT EXISTS (SELECT FROM merge_0283 m JOIN later_0290 l USING(label)
      JOIN app_private.personal_target_merge_generations_v1 g ON g.generation_id=l.generation_id
      WHERE m.label=c.label AND m.generation_id=l.first_generation AND m.second_target=l.shared_target
        AND l.third_target<>m.first_target AND m.confirmed_at<=g.activated_at_utc
        AND (SELECT count(*) FROM app_private.personal_target_merge_generation_members_v1 r WHERE r.promotion_target_id=l.shared_target)=2
        AND EXISTS (SELECT FROM app_data.contact_target_links x WHERE x.contact_id=l.contact_id
          AND x.merge_generation_id=l.generation_id AND x.promotion_target_id=l.shared_target))
      OR EXISTS (SELECT * FROM pg_temp.replay_0290(c.label) EXCEPT
        (SELECT 1,confirmed_at FROM merge_0283 WHERE label=c.label
          UNION ALL SELECT 2,ended_at FROM later_0290 WHERE label=c.label))
    THEN RAISE EXCEPTION '0290 missing shared source or changed native replay for %',c.label; END IF;
  END LOOP;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0290 native replay changed history or row versions'; END IF;
END
$native$;
SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM scope_0283 WHERE label IN ('due','stale');
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id IN (SELECT cycle FROM scope_0283 WHERE label IN ('due','stale'));
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id IN (SELECT cycle FROM scope_0283 WHERE label IN ('due','stale'));
SET LOCAL session_replication_role=origin;
SET CONSTRAINTS ALL IMMEDIATE;

CREATE TEMP TABLE facts_before_0290 AS SELECT pg_temp.fixture_database_state() AS state;
DO $baseline$
DECLARE a record;
BEGIN
  FOR a IN SELECT * FROM scope_0283 WHERE label IN ('due','stale') LOOP
    BEGIN
      PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
      RAISE EXCEPTION '0290 original expiry ignored mixed/direct generation history';
    EXCEPTION WHEN SQLSTATE '55000' THEN
      IF SQLERRM<>'personal workspace dependencies remain' THEN RAISE; END IF;
    END;
  END LOOP;
  IF (SELECT state FROM facts_before_0290) IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0290 original expiry refusal changed history'; END IF;
END
$baseline$;

CREATE TEMP VIEW schema_0290 AS
SELECT (SELECT jsonb_agg((to_jsonb(p)-'proargdefaults')||jsonb_build_object('arguments',pg_get_function_arguments(p.oid)) ORDER BY p.oid)
        FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('app_data','app_private')) AS routines,
       (SELECT jsonb_agg(to_jsonb(t) ORDER BY t.oid) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid
        JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('app_data','app_private')) AS triggers;
CREATE TEMP TABLE schema_before_0290 AS TABLE schema_0290;

-- The earlier 0285 joint candidate uses a deliberately disjoint-member
-- contract. Verify its overlap rejection without changing that contract.
SAVEPOINT overlap_0290;
\set combined_personal_0285 1
\ir shared/terminal_merge_clearance_0280.sql
\ir shared/confirmed_split_clearance_0283.sql
\ir shared/combined_personal_clearance_0285.sql
DO $overlap$
BEGIN
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,cycle) FROM scope_0283 WHERE label='due';
    RAISE EXCEPTION '0290 previous joint candidate accepted its unsupported overlapping history';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'0285 incomplete, overlapping or foreign combined roots' THEN RAISE; END IF;
  END;
  IF (SELECT state FROM facts_before_0290) IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0290 overlap refusal changed history'; END IF;
END
$overlap$;
ROLLBACK TO overlap_0290;
\unset combined_personal_0285

SAVEPOINT candidate_0290;
-- Both contracts and all shared object facts are validated before any deletion.
\ir shared/confirmed_split_clearance_0283.sql
\ir shared/mixed_reuse_proof_0290.sql
ROLLBACK TO candidate_0290;
DO $rollback$
BEGIN
  IF EXISTS(TABLE schema_before_0290 EXCEPT TABLE schema_0290)
    OR (SELECT state FROM facts_before_0290) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR to_regclass('pg_temp.clearance_0283') IS NOT NULL OR to_regclass('pg_temp.merge_clearance_keys_0280') IS NOT NULL
  THEN RAISE EXCEPTION '0290 candidate structure or factual rollback incomplete'; END IF;
END
$rollback$;
ROLLBACK;

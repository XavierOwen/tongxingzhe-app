-- Disposable synthetic PG16. All candidate changes roll back.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/database_state.sql
\ir shared/direct_account_fk_counts_0254.sql
\ir shared/mixed_reuse_observations_0290.sql

\if :{?check_0226_second_project_mixed}
CREATE TEMP TABLE scope_0283 AS TABLE public.fixture_0294_scope;
CREATE TEMP TABLE merge_0283 AS TABLE public.fixture_0294_merge;
CREATE TEMP TABLE pending_0283 AS TABLE public.fixture_0294_pending;
CREATE TEMP TABLE contacts_0283 AS TABLE public.fixture_0294_contacts;
CREATE TEMP TABLE children_0283 AS TABLE public.fixture_0294_children;
CREATE TEMP TABLE later_0294 AS TABLE public.fixture_0294_later;
CREATE TEMP TABLE observations_0294 AS TABLE public.fixture_0294_observations;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0294_before)
  THEN RAISE EXCEPTION '0294 upgrade changed actual two-project mixed history'; END IF;
END
$upgrade$;
\else
\ir shared/mixed_second_project_seed_0294.sql
\if :{?seed_0226_second_project_mixed}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0294 requires actual 0226 before upgrade'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0294_scope AS TABLE scope_0283;
CREATE TABLE public.fixture_0294_merge AS TABLE merge_0283;
CREATE TABLE public.fixture_0294_pending AS TABLE pending_0283;
CREATE TABLE public.fixture_0294_contacts AS TABLE contacts_0283;
CREATE TABLE public.fixture_0294_children AS TABLE children_0283;
CREATE TABLE public.fixture_0294_later AS TABLE later_0294;
CREATE TABLE public.fixture_0294_observations AS TABLE observations_0294;
CREATE TABLE public.fixture_0294_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif

SET CONSTRAINTS ALL IMMEDIATE;
\ir shared/confirmed_split_sources_0283.sql

CREATE FUNCTION pg_temp.replay_0294(requested_label text,requested_epoch integer) RETURNS timestamptz
LANGUAGE sql AS $replay$
SELECT app_private.confirm_personal_merge_mixed_resolutions_v2(s.app_user_id,s.workspace_id,s.project_id,
  m.mixed_request_id,m.generation_id,m.known_fingerprint,m.contact_fingerprint,m.project_fingerprint,m.resolution_fingerprint,
  m.contact_assignments,m.contact_choices,m.project_assignments,m.project_choices,m.explicit_entry_ack)
FROM scope_0283 s JOIN merge_0283 m USING(label) WHERE s.label=requested_label AND requested_epoch=1
UNION ALL
SELECT app_private.confirm_personal_merge_mixed_resolutions_v2(s.app_user_id,s.workspace_id,l.project_id,
  l.mixed_request_id,l.generation_id,l.known_fingerprint,l.contact_fingerprint,l.project_fingerprint,l.resolution_fingerprint,
  l.contact_assignments,l.contact_choices,l.project_assignments,l.project_choices,l.explicit_entry_ack)
FROM scope_0283 s JOIN later_0294 l USING(label) WHERE s.label=requested_label AND requested_epoch=2
$replay$;

CREATE FUNCTION pg_temp.verify_replays_0294(requested_label text) RETURNS void LANGUAGE plpgsql AS $replays$
DECLARE s record; m record; l record; saved jsonb:=pg_temp.fixture_database_state(); versions jsonb:=pg_temp.row_versions_0290();
  selected_state jsonb; selected_versions jsonb;
BEGIN
  SELECT * INTO STRICT s FROM scope_0283 WHERE label=requested_label;
  SELECT * INTO STRICT m FROM merge_0283 WHERE label=requested_label;
  SELECT * INTO STRICT l FROM later_0294 WHERE label=requested_label;
  IF NOT EXISTS (SELECT FROM app_data.user_current_projects WHERE app_user_id=s.app_user_id AND project_id=l.project_id)
    OR pg_temp.replay_0294(requested_label,2) IS DISTINCT FROM l.confirmed_at
    OR app_private.activate_personal_target_merge_generation_v2(s.app_user_id,l.project_id,l.activation_request_id,
      l.preview_id,l.shared_target,l.shared_target,l.new_target,l.shared_target) IS DISTINCT FROM l.generation_id
  THEN RAISE EXCEPTION '0294 second project replay differs'; END IF;
  BEGIN
    PERFORM pg_temp.replay_0294(requested_label,1);
    RAISE EXCEPTION '0294 historical mixed replay ignored actual current-project requirement';
  EXCEPTION WHEN insufficient_privilege THEN
    IF SQLERRM<>'known-source personal target merge end is forbidden' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0294 replay or wrong-project refusal changed data'; END IF;

  -- Try the real earlier project selection in a subtransaction; the two
  -- receipt replays must not write within that authorized context either.
  BEGIN
    PERFORM app_data.select_personal_project_context(s.issuer,s.subject,s.project_id);
    selected_state:=pg_temp.fixture_database_state();
    selected_versions:=pg_temp.row_versions_0290();
    IF pg_temp.replay_0294(requested_label,1) IS DISTINCT FROM m.confirmed_at
      OR app_private.activate_personal_target_merge_generation_v2(s.app_user_id,s.project_id,m.activation_request_id,
        m.preview_id,m.first_target,m.first_target,m.second_target,m.first_target) IS DISTINCT FROM m.generation_id
      OR selected_state IS DISTINCT FROM pg_temp.fixture_database_state() OR selected_versions IS DISTINCT FROM pg_temp.row_versions_0290()
    THEN RAISE EXCEPTION '0294 earlier project replay differs or writes'; END IF;
    RAISE EXCEPTION USING ERRCODE='P2941',MESSAGE='0294 restore original project selection';
  EXCEPTION WHEN SQLSTATE 'P2941' THEN NULL; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0294 original project selection did not roll back'; END IF;
END
$replays$;

DO $native$
DECLARE c record; prior_row jsonb; changed_row jsonb; saved jsonb:=pg_temp.fixture_database_state(); versions jsonb:=pg_temp.row_versions_0290();
BEGIN
  IF (SELECT count(*) FROM merge_0283)<>3 OR (SELECT count(*) FROM later_0294)<>3
    OR (SELECT count(DISTINCT mixed_request_id) FROM merge_0283)<>1 OR (SELECT count(DISTINCT mixed_request_id) FROM later_0294)<>1
    OR (SELECT count(DISTINCT activation_request_id) FROM merge_0283)<>1 OR (SELECT count(DISTINCT activation_request_id) FROM later_0294)<>1
    OR (SELECT count(*) FROM confirmed_generations_0283 g JOIN
      (SELECT generation_id FROM merge_0283 UNION ALL SELECT generation_id FROM later_0294) m USING(generation_id) WHERE g.valid_source)<>5
    OR (SELECT count(*) FROM activation_proofs_0280 a JOIN
      (SELECT generation_id FROM merge_0283 UNION ALL SELECT generation_id FROM later_0294) m USING(generation_id) WHERE a.valid_source)<>6
    OR EXISTS (SELECT FROM children_0283 h WHERE ((saved->CASE h.kind
      WHEN 'mixed' THEN 'app_private.personal_merge_mixed_resolution_requests_v1'
      WHEN 'entry' THEN 'app_private.personal_merge_mixed_project_entry_requests_v1'
      WHEN 'origin' THEN 'app_private.personal_merge_mixed_project_entry_origins_v1'
      ELSE h.kind END) @> jsonb_build_array(h.document)) IS NOT TRUE)
    OR EXISTS (SELECT FROM observations_0294 o JOIN merge_0283 m USING(label) JOIN later_0294 l USING(label)
      WHERE jsonb_array_length(o.old_catalog)<>10 OR jsonb_array_length(o.second_catalog)<>10
        OR o.old_proof_on_reactivation IS NOT TRUE OR o.old_proof_after_second IS NOT TRUE OR o.old_proof_after_edit IS NOT TRUE
        OR o.old_catalog IS DISTINCT FROM pg_temp.catalog_0290(m.generation_id)
        OR o.old_history IS DISTINCT FROM pg_temp.immutable_mixed_0290(m.generation_id)
        OR o.second_history IS DISTINCT FROM pg_temp.immutable_mixed_0290(l.generation_id)
        OR o.second_proof_after_edit IS DISTINCT FROM (o.label<>'stale')
        OR (o.second_catalog IS DISTINCT FROM pg_temp.catalog_0290(l.generation_id)) IS DISTINCT FROM (o.label='stale'))
    OR EXISTS (SELECT FROM merge_0283 m JOIN confirmed_generations_0283 g USING(generation_id) WHERE g.valid_source IS NOT TRUE)
    OR EXISTS (SELECT FROM later_0294 m JOIN confirmed_generations_0283 g USING(generation_id)
      WHERE g.valid_source IS DISTINCT FROM (m.label<>'stale'))
    OR (SELECT count(*) FROM merge_0283 m JOIN app_private.personal_target_merge_end_events_v1 e USING(generation_id) WHERE e.fact_count=10)<>3
    OR (SELECT count(*) FROM later_0294 m JOIN app_private.personal_target_merge_end_events_v1 e USING(generation_id) WHERE e.fact_count=10)<>3
    OR NOT EXISTS (SELECT FROM later_0294 l JOIN app_data.promotion_target_project_relationships p
      ON p.promotion_target_id=l.shared_target AND p.project_id=l.project_id
      JOIN app_data.promotion_target_relationship_revisions v ON (v.promotion_target_id,v.project_id,v.revision_number)
        =(p.promotion_target_id,p.project_id,p.current_revision)
      WHERE l.label='stale' AND p.current_revision=4 AND p.merge_generation_id=l.generation_id AND v.merge_generation_id IS NULL)
  THEN RAISE EXCEPTION '0294 native mixed/mixed classification differs'; END IF;

  FOR c IN TABLE scope_0283 LOOP
    IF NOT EXISTS (SELECT FROM merge_0283 m JOIN later_0294 l USING(label)
      JOIN app_private.personal_target_merge_generations_v1 g ON g.generation_id=l.generation_id
      JOIN app_private.personal_merge_mixed_project_entry_origins_v1 a ON (a.actor_app_user_id,a.request_id)=(c.app_user_id,m.mixed_request_id)
      JOIN app_private.personal_merge_mixed_project_entry_origins_v1 b ON (b.actor_app_user_id,b.request_id)=(c.app_user_id,l.mixed_request_id)
      JOIN app_data.promotion_target_project_relationships old_head ON (old_head.promotion_target_id,old_head.project_id)=(l.shared_target,c.project_id)
      JOIN app_data.promotion_target_project_relationships next_head ON (next_head.promotion_target_id,next_head.project_id)=(l.shared_target,l.project_id)
      WHERE m.label=c.label AND m.second_target=l.shared_target AND l.new_target<>m.first_target AND c.project_id<>l.project_id
        AND m.confirmed_at<=g.activated_at_utc AND a.source_target_id=l.shared_target AND b.source_target_id=l.shared_target
        AND a.project_id=c.project_id AND b.project_id=l.project_id
        AND old_head.merge_generation_id=m.generation_id AND next_head.merge_generation_id=l.generation_id
        AND (SELECT count(*) FROM app_private.personal_target_merge_generation_members_v1 r WHERE r.promotion_target_id=l.shared_target)=2
        AND NOT EXISTS (SELECT FROM app_private.personal_target_merge_active_members_v1 r WHERE r.generation_id IN (m.generation_id,l.generation_id))
        AND EXISTS (SELECT FROM app_data.contact_target_links x JOIN app_data.contacts k USING(contact_id)
          WHERE x.contact_id=l.unknown_contact_id AND k.project_id=l.project_id
            AND x.merge_generation_id=l.generation_id AND x.promotion_target_id=l.shared_target))
    THEN RAISE EXCEPTION '0294 actual cross-project entry differs for %',c.label; END IF;
    PERFORM pg_temp.verify_replays_0294(c.label);
  END LOOP;

  SELECT x INTO STRICT prior_row FROM observations_0294 o CROSS JOIN LATERAL jsonb_array_elements(o.second_catalog) x WHERE o.label='stale'
  EXCEPT SELECT x FROM later_0294 l CROSS JOIN LATERAL jsonb_array_elements(pg_temp.catalog_0290(l.generation_id)) x WHERE l.label='stale';
  SELECT x INTO STRICT changed_row FROM later_0294 l CROSS JOIN LATERAL jsonb_array_elements(pg_temp.catalog_0290(l.generation_id)) x WHERE l.label='stale'
  EXCEPT SELECT x FROM observations_0294 o CROSS JOIN LATERAL jsonb_array_elements(o.second_catalog) x WHERE o.label='stale';
  IF (prior_row->>0,prior_row->>1,prior_row->>2,prior_row->>3) IS DISTINCT FROM (changed_row->>0,changed_row->>1,changed_row->>2,'3')
    OR prior_row->>0<>'project_relationship' OR changed_row->>3<>'4' OR prior_row->>4=changed_row->>4
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
  THEN RAISE EXCEPTION '0294 stale second proof or historical replay evidence changed'; END IF;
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

CREATE TEMP TABLE facts_before_0294 AS SELECT pg_temp.fixture_database_state() AS state;
DO $baseline$
DECLARE a record;
BEGIN
  FOR a IN SELECT * FROM scope_0283 WHERE label IN ('due','stale') LOOP
    BEGIN
      PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
      RAISE EXCEPTION '0294 original expiry ignored mixed generation history';
    EXCEPTION WHEN SQLSTATE '55000' THEN
      IF SQLERRM<>'personal workspace dependencies remain' THEN RAISE; END IF;
    END;
  END LOOP;
  IF (SELECT state FROM facts_before_0294) IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0294 original expiry refusal changed history'; END IF;
END
$baseline$;

CREATE TEMP VIEW schema_0294 AS
SELECT (SELECT jsonb_agg((to_jsonb(p)-'proargdefaults')||jsonb_build_object('arguments',pg_get_function_arguments(p.oid)) ORDER BY p.oid)
        FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname IN ('app_data','app_private')) AS routines,
       (SELECT jsonb_agg(to_jsonb(t) ORDER BY t.oid) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid
        JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('app_data','app_private')) AS triggers;
CREATE TEMP TABLE schema_before_0294 AS TABLE schema_0294;

-- The earlier 0285 joint candidate uses a deliberately disjoint-member
-- contract. Verify its overlap rejection without changing that contract.
SAVEPOINT overlap_0294;
\set combined_personal_0285 1
\ir shared/terminal_merge_clearance_0280.sql
\ir shared/confirmed_split_clearance_0283.sql
\ir shared/combined_personal_clearance_0285.sql
DO $overlap$
BEGIN
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(app_user_id,cycle) FROM scope_0283 WHERE label='due';
    RAISE EXCEPTION '0294 previous joint candidate accepted its unsupported overlapping history';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'0285 incomplete, overlapping or foreign combined roots' THEN RAISE; END IF;
  END;
  IF (SELECT state FROM facts_before_0294) IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0294 overlap refusal changed history'; END IF;
END
$overlap$;
ROLLBACK TO overlap_0294;
\unset combined_personal_0285

SAVEPOINT candidate_0294;
-- Both contracts and all shared object facts are validated before any deletion.
\ir shared/confirmed_split_clearance_0283.sql
\ir shared/mixed_second_project_proof_0294.sql
ROLLBACK TO candidate_0294;
DO $rollback$
BEGIN
  IF EXISTS(TABLE schema_before_0294 EXCEPT TABLE schema_0294)
    OR (SELECT state FROM facts_before_0294) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR to_regclass('pg_temp.clearance_0283') IS NOT NULL OR to_regclass('pg_temp.merge_clearance_keys_0280') IS NOT NULL
  THEN RAISE EXCEPTION '0294 candidate structure or factual rollback incomplete'; END IF;
END
$rollback$;
ROLLBACK;

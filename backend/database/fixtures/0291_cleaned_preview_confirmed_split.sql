-- Synthetic PG16 only. Advance only the 0113 cleanup clock in a savepoint.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/database_state.sql
\if :{?check_0226_cleaned_preview}
CREATE TEMP TABLE scope_0283 AS TABLE public.fixture_0291_scope;
CREATE TEMP TABLE merge_0283 AS TABLE public.fixture_0291_merge;
CREATE TEMP TABLE pending_0283 AS TABLE public.fixture_0291_pending;
CREATE TEMP TABLE contacts_0283 AS TABLE public.fixture_0291_contacts;
CREATE TEMP TABLE children_0283 AS TABLE public.fixture_0291_children;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0291_before)
  THEN RAISE EXCEPTION '0291 upgrade changed confirmed history'; END IF;
END
$upgrade$;
\else
\ir shared/confirmed_split_seed_0283.sql
\if :{?seed_0226_cleaned_preview}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0291 requires actual 0226'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0291_scope AS TABLE scope_0283;
CREATE TABLE public.fixture_0291_merge AS TABLE merge_0283;
CREATE TABLE public.fixture_0291_pending AS TABLE pending_0283;
CREATE TABLE public.fixture_0291_contacts AS TABLE contacts_0283;
CREATE TABLE public.fixture_0291_children AS TABLE children_0283;
CREATE TABLE public.fixture_0291_before AS SELECT pg_temp.fixture_database_state() AS state;
COMMIT;
\quit
\endif
\endif
SET CONSTRAINTS ALL IMMEDIATE;
\ir shared/confirmed_split_sources_0283.sql

CREATE FUNCTION pg_temp.replay_confirmed_0291(label_value text) RETURNS timestamptz LANGUAGE sql AS $replay$
SELECT app_private.confirm_personal_merge_mixed_resolutions_v2(s.app_user_id,s.workspace_id,s.project_id,
  m.mixed_request_id,m.generation_id,m.known_fingerprint,m.contact_fingerprint,m.project_fingerprint,
  m.resolution_fingerprint,m.contact_assignments,m.contact_choices,m.project_assignments,m.project_choices,m.explicit_entry_ack)
FROM scope_0283 s JOIN merge_0283 m USING(label) WHERE s.label=label_value
$replay$;

CREATE FUNCTION pg_temp.physical_0291() RETURNS jsonb LANGUAGE plpgsql AS $physical$
DECLARE statements text; result jsonb;
BEGIN
  SELECT string_agg(format(
    'SELECT %L::text AS name,coalesce(jsonb_agg(jsonb_build_array(ctid::text,xmin::text,to_jsonb(t)) ORDER BY ctid),''[]''::jsonb) AS rows FROM %I.%I t',
    schemaname||'.'||tablename,schemaname,tablename),' UNION ALL ' ORDER BY schemaname,tablename)
  INTO statements FROM pg_tables WHERE schemaname IN ('app_data','app_private');
  EXECUTE 'SELECT jsonb_object_agg(name,rows) FROM ('||statements||') x' INTO result;
  RETURN result;
END
$physical$;
CREATE TEMP TABLE before_0291 AS SELECT pg_temp.physical_0291() AS state,
  pg_get_functiondef('app_private.cleanup_personal_target_pair_preview_receipts_v1()'::regprocedure) AS cleanup;
CREATE TEMP VIEW routines_0291 AS
SELECT p.oid,pg_get_functiondef(p.oid) AS definition,to_jsonb(p) AS metadata
FROM pg_proc p WHERE p.oid IN (
  'app_private.cleanup_personal_target_pair_preview_receipts_v1()'::regprocedure,
  'app_private.reject_personal_target_merge_history_mutation_v1()'::regprocedure,
  'app_data.reject_promotion_target_audit_mutation()'::regprocedure,
  'app_private.purge_due_personal_workspace_v1(uuid,uuid)'::regprocedure,
  'app_private.expire_due_account_workspace_and_memberships_v1(uuid,uuid)'::regprocedure
);
CREATE TEMP TABLE routines_before_0291 AS TABLE routines_0291;
CREATE TEMP TABLE preview_audit_before_0291 AS
SELECT audit_event_id,ctid::text AS row_tid,xmin::text AS row_xmin,to_jsonb(e) AS document
FROM app_private.personal_target_pair_preview_audit_events e
WHERE e.actor_app_user_id IN (SELECT app_user_id FROM scope_0283);
-- Fix the synthetic cutoff once. The cleaner retains its global selection,
-- ordering, batch limit and locking semantics.
CREATE TEMP TABLE cleanup_clock_0291 AS SELECT clock_timestamp()+interval '16 minutes' AS cutoff_at_utc;
CREATE TEMP TABLE eligible_0291 AS SELECT p.preview_id FROM app_private.personal_target_pair_preview_receipts p
CROSS JOIN cleanup_clock_0291 c WHERE p.expires_at_utc<=c.cutoff_at_utc;
CREATE TEMP TABLE other_previews_before_0291 AS
SELECT p.preview_id,p.ctid::text AS row_tid,p.xmin::text AS row_xmin,to_jsonb(p) AS document
FROM app_private.personal_target_pair_preview_receipts p
WHERE p.preview_id NOT IN (SELECT preview_id FROM eligible_0291);
SAVEPOINT clock_0291;
DO $clock$
DECLARE original pg_proc%ROWTYPE; revised text; cutoff timestamptz;
  anchor constant text:='SELECT clock_timestamp() AS cutoff_at_utc';
BEGIN
  SELECT * INTO STRICT original FROM pg_proc WHERE oid='app_private.cleanup_personal_target_pair_preview_receipts_v1()'::regprocedure;
  IF length(original.prosrc)-length(replace(original.prosrc,anchor,''))<>length(anchor)
  THEN RAISE EXCEPTION '0291 cleanup clock anchor changed'; END IF;
  SELECT cutoff_at_utc INTO STRICT cutoff FROM cleanup_clock_0291;
  revised:=replace(original.prosrc,anchor,format('SELECT %L::timestamptz AS cutoff_at_utc',cutoff));
  EXECUTE replace(pg_get_functiondef(original.oid),original.prosrc,revised);
END
$clock$;
DO $cleanup$
DECLARE n integer; remaining integer:=(SELECT count(*) FROM eligible_0291);
BEGIN
  IF (SELECT count(*) FROM confirmed_generations_0283 g JOIN merge_0283 m USING(generation_id) WHERE g.valid_source)<>2
    OR (SELECT count(*) FROM merge_0283 m JOIN activation_proofs_0280 a USING(generation_id) WHERE a.valid_source)<>2
    OR (SELECT count(*) FROM merge_0283 m JOIN app_private.personal_target_pair_preview_receipts p USING(preview_id))<>2
  THEN RAISE EXCEPTION '0291 original sources missing'; END IF;
  IF EXISTS (SELECT FROM merge_0283 m WHERE NOT EXISTS (SELECT FROM eligible_0291 e WHERE e.preview_id=m.preview_id))
  THEN RAISE EXCEPTION '0291 seeded previews not eligible'; END IF;
  WHILE remaining>0 LOOP
    n:=app_private.cleanup_personal_target_pair_preview_receipts_v1();
    IF n<>least(100,remaining) THEN RAISE EXCEPTION '0291 global cleanup batch differs'; END IF;
    remaining:=remaining-n;
  END LOOP;
  IF app_private.cleanup_personal_target_pair_preview_receipts_v1()<>0
    OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_receipts p JOIN eligible_0291 e USING(preview_id))
    OR EXISTS (TABLE other_previews_before_0291 EXCEPT
      SELECT p.preview_id,p.ctid::text,p.xmin::text,to_jsonb(p) FROM app_private.personal_target_pair_preview_receipts p)
  THEN RAISE EXCEPTION '0291 cleanup scope differs'; END IF;
END
$cleanup$;
DO $proof$
DECLARE a record; m record; r record; saved jsonb;
BEGIN
  saved:=pg_temp.physical_0291();
  IF (SELECT count(*) FROM preview_audit_before_0291)<>2 OR EXISTS (
    SELECT audit_event_id,row_tid,row_xmin,document FROM preview_audit_before_0291
    EXCEPT SELECT e.audit_event_id,e.ctid::text,e.xmin::text,to_jsonb(e)
      FROM app_private.personal_target_pair_preview_audit_events e)
    OR EXISTS (SELECT FROM pg_attribute WHERE attrelid='app_private.personal_target_pair_preview_audit_events'::regclass
      AND NOT attisdropped AND attname IN ('preview_id','first_target_id','second_target_id','first_assignment_id',
        'second_assignment_id','first_profile_revision','second_profile_revision','merge_deadline_at_utc','phone_match','email_match'))
  THEN RAISE EXCEPTION '0291 preview audit identity or available fields differ'; END IF;
  FOR m IN SELECT * FROM merge_0283 LOOP
    SELECT * INTO STRICT a FROM scope_0283 WHERE label=m.label;
    IF NOT EXISTS (SELECT FROM activation_proofs_0280 p WHERE p.generation_id=m.generation_id AND p.valid_source)
      OR NOT EXISTS (SELECT FROM confirmed_generations_0283 p WHERE p.generation_id=m.generation_id AND p.valid_source)
      OR app_private.personal_merge_mixed_project_entry_resolution_proof_v1(a.app_user_id,m.mixed_request_id) IS NOT TRUE
      OR EXISTS (SELECT FROM app_private.personal_target_pair_preview_receipts p WHERE p.preview_id=m.preview_id)
      OR NOT EXISTS (SELECT FROM app_private.personal_target_pair_preview_audit_events e
        WHERE e.actor_app_user_id=a.app_user_id AND e.workspace_id=a.workspace_id
          AND e.operation='personal_target_pair_preview' AND e.outcome='previewed' AND e.target_count=2)
      OR pg_temp.replay_confirmed_0291(m.label) IS DISTINCT FROM m.confirmed_at
    THEN RAISE EXCEPTION '0291 native proof or mixed replay lost'; END IF;
    SELECT * INTO STRICT r FROM app_private.activate_personal_target_merge_generation_v2(
      a.app_user_id,a.project_id,m.activation_request_id,m.preview_id,m.first_target,m.first_target,m.second_target,m.first_target) AS result;
    IF r.result IS DISTINCT FROM m.generation_id THEN RAISE EXCEPTION '0291 activation replay changed'; END IF;
  END LOOP;
  IF saved IS DISTINCT FROM pg_temp.physical_0291() THEN RAISE EXCEPTION '0291 replays wrote rows'; END IF;
END
$proof$;
-- Do not infer the missing preview's complete contents from the activation
-- request. The strict 0283 candidate requires that receipt and must refuse.
\ir shared/confirmed_split_clearance_0283.sql
CREATE FUNCTION pg_temp.request_due_0291() RETURNS void LANGUAGE plpgsql AS $due$
BEGIN
  PERFORM app_private.request_account_deletion_v1(app_user_id,cycle) FROM scope_0283 WHERE label='due';
  SET LOCAL session_replication_role=replica;
  UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
  WHERE deletion_request_id=(SELECT cycle FROM scope_0283 WHERE label='due');
  UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
  WHERE request_id=(SELECT cycle FROM scope_0283 WHERE label='due');
  SET LOCAL session_replication_role=origin;
END
$due$;
SELECT pg_temp.request_due_0291();
DO $refusal$
DECLARE a record; b record; m record; issue text; expected text; saved jsonb;
BEGIN
  SELECT * INTO STRICT a FROM scope_0283 WHERE label='due';
  SELECT * INTO STRICT b FROM scope_0283 WHERE label='control';
  SELECT * INTO STRICT m FROM merge_0283 WHERE label='due';
  saved:=pg_temp.physical_0291();
  FOREACH issue IN ARRAY ARRAY['missing preview','wrong activation actor','missing activation audit','wrong entry origin'] LOOP
    BEGIN
      IF issue<>'missing preview' THEN
        SET LOCAL session_replication_role=replica;
        CASE issue
          WHEN 'wrong activation actor' THEN
            UPDATE app_private.personal_target_merge_activation_requests_v1 SET actor_app_user_id=gen_random_uuid()
            WHERE actor_app_user_id=a.app_user_id AND request_id=m.activation_request_id;
          WHEN 'missing activation audit' THEN
            DELETE FROM app_private.personal_target_merge_activation_audit_v1
            WHERE actor_app_user_id=a.app_user_id AND request_id=m.activation_request_id;
          WHEN 'wrong entry origin' THEN
            DELETE FROM app_private.personal_merge_mixed_project_entry_origins_v1
            WHERE actor_app_user_id=a.app_user_id AND request_id=m.mixed_request_id;
        END CASE;
        IF NOT FOUND THEN RAISE EXCEPTION '0291 fault did not change source %',issue; END IF;
        SET LOCAL session_replication_role=origin;
      END IF;
      expected:=CASE WHEN issue IN ('wrong entry origin','wrong activation actor') THEN '0283 unverified confirmed split'
        ELSE '0283 inconsistent activation or preview source' END;
      PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
      RAISE EXCEPTION '0291 strict candidate accepted %',issue;
    EXCEPTION WHEN SQLSTATE '55000' THEN
      IF SQLERRM IS DISTINCT FROM expected THEN RAISE; END IF;
    END;
    IF saved IS DISTINCT FROM pg_temp.physical_0291() THEN RAISE EXCEPTION '0291 refusal changed rows %',issue; END IF;
  END LOOP;
END
$refusal$;
ROLLBACK TO clock_0291;
DO $rollback$
BEGIN
  IF EXISTS (TABLE routines_before_0291 EXCEPT TABLE routines_0291)
    OR EXISTS (TABLE routines_0291 EXCEPT TABLE routines_before_0291)
    OR pg_temp.physical_0291() IS DISTINCT FROM (SELECT state FROM before_0291)
    OR pg_get_functiondef('app_private.cleanup_personal_target_pair_preview_receipts_v1()'::regprocedure)
       IS DISTINCT FROM (SELECT cleanup FROM before_0291)
  THEN RAISE EXCEPTION '0291 structure or row versions not restored'; END IF;
END
$rollback$;
ROLLBACK;

-- Synthetic only. Reuse native mixed dispatch history; no persisted product changes.
\set ON_ERROR_STOP on
\ir shared/database_state.sql
\ir shared/direct_account_fk_counts_0254.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\if :{?check_0226_cross_project}
CREATE TEMP TABLE scope_0280 AS TABLE public.fixture_0307_scope;
CREATE TEMP TABLE merges_0280 AS TABLE public.fixture_0307_merges;
CREATE TEMP TABLE dispatch_0280 AS TABLE public.fixture_0307_dispatch;
CREATE TEMP TABLE pending_0280 AS TABLE public.fixture_0307_pending;
CREATE TEMP TABLE targets_0280 AS TABLE public.fixture_0307_targets;
CREATE TEMP TABLE contacts_0280 AS TABLE public.fixture_0307_contacts;
CREATE TEMP TABLE end_manifest_0280 AS TABLE public.fixture_0307_manifests;
CREATE TEMP TABLE dispatch_evidence_0300 AS TABLE public.fixture_0307_evidence;
DO $upgrade$
BEGIN
 IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0227_coordinate_account_expiry'
 OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT state FROM public.fixture_0307_before)
 THEN RAISE EXCEPTION '0307 upgrade changed seed'; END IF;
END
$upgrade$;
\else
\ir shared/partial_dispatch_seed_0300.sql
\if :{?seed_0226_cross_project}
DO $prior$
BEGIN
 IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0226_end_due_account_memberships'
 THEN RAISE EXCEPTION '0307 requires actual 0226'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0307_scope AS TABLE scope_0280;
CREATE TABLE public.fixture_0307_merges AS TABLE merges_0280;
CREATE TABLE public.fixture_0307_dispatch AS TABLE dispatch_0280;
CREATE TABLE public.fixture_0307_pending AS TABLE pending_0280;
CREATE TABLE public.fixture_0307_targets AS TABLE targets_0280;
CREATE TABLE public.fixture_0307_contacts AS TABLE contacts_0280;
CREATE TABLE public.fixture_0307_manifests AS TABLE end_manifest_0280;
CREATE TABLE public.fixture_0307_evidence AS TABLE dispatch_evidence_0300;
CREATE TABLE public.fixture_0307_before AS SELECT pg_temp.fixture_database_state() state;
COMMIT;
\quit
\endif
\endif

\ir shared/mixed_reuse_observations_0290.sql
\ir shared/partial_dispatch_retry_0300.sql
CREATE TEMP TABLE before_0307 AS SELECT pg_temp.fixture_database_state() state,pg_temp.row_versions_0290() versions;
SAVEPOINT candidate_0307;
\ir shared/terminal_merge_sources_0280.sql
\set combined_personal_0285 true
\ir shared/terminal_merge_clearance_0280.sql
\unset combined_personal_0285
\ir shared/reconciled_dispatch_clearance_0301.sql
DO $cross_project$
DECLARE a record; original record; snapshot record; result jsonb; request uuid:=gen_random_uuid();
 new_project uuid; failed uuid; skipped uuid; saved jsonb; versions jsonb;
BEGIN
 SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
 SELECT * INTO STRICT original FROM dispatch_evidence_0300 WHERE label='due' AND phase='initial';
 SELECT generation_id INTO STRICT failed FROM merges_0280 WHERE label='due' AND kind='institution';
 SELECT t.target_id INTO STRICT skipped FROM targets_0280 t WHERE t.label='due'
 AND NOT EXISTS (SELECT FROM merges_0280 m WHERE m.label=t.label AND t.target_id IN (m.first_target,m.second_target));
 SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO result
 FROM app_private.dispatch_assigned_personal_target_expiry_v1(a.app_user_id,a.workspace_id,a.project_id,request) d;
 IF jsonb_array_length(result) IS DISTINCT FROM 1 OR NOT result @> jsonb_build_array(jsonb_build_object('unit_kind','generation','unit_id',failed,'outcome','expired'))
 THEN RAISE EXCEPTION '0307 generation retry unexpected %',result; END IF;
 SELECT project_id INTO STRICT new_project FROM app_data.create_personal_project_context(
 'https://synthetic-0280.example.test',a.subject,'0307 second project');
 IF new_project=a.project_id OR NOT EXISTS (SELECT FROM app_data.projects WHERE project_id=new_project AND workspace_id=a.workspace_id)
 THEN RAISE EXCEPTION '0307 project not in original workspace'; END IF;
 UPDATE app_data.promotion_targets SET created_at=clock_timestamp()-interval '14 months'
 WHERE promotion_target_id=skipped AND status='active';
 IF NOT FOUND THEN RAISE EXCEPTION '0307 missing skipped target'; END IF;
 request:=gen_random_uuid();
 SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO result
 FROM app_private.dispatch_assigned_personal_target_expiry_v1(a.app_user_id,a.workspace_id,new_project,request) d;
 IF jsonb_array_length(result) IS DISTINCT FROM 1 OR NOT result @> jsonb_build_array(jsonb_build_object('unit_kind','target','unit_id',skipped,'outcome','expired'))
 OR app_private.personal_target_expiry_dispatch_receipt_valid_v1(a.app_user_id,request) IS NOT TRUE
 OR NOT EXISTS (SELECT FROM app_private.personal_target_expiry_dispatch_requests_v1 WHERE actor_app_user_id=a.app_user_id AND request_id=request AND project_id=new_project)
 THEN RAISE EXCEPTION '0307 cross-project dispatch unexpected %',result; END IF;
 PERFORM app_data.select_personal_project_context('https://synthetic-0280.example.test',a.subject,a.project_id);
 saved:=pg_temp.fixture_database_state(); versions:=pg_temp.row_versions_0290();
 SELECT jsonb_agg(to_jsonb(d) ORDER BY d.unit_kind,d.unit_id) INTO result
 FROM app_private.dispatch_assigned_personal_target_expiry_v1(a.app_user_id,a.workspace_id,a.project_id,original.request_id) d;
 SELECT * INTO STRICT snapshot FROM pg_temp.dispatch_snapshot_0300(a.app_user_id,original.request_id);
 IF result IS DISTINCT FROM original.result OR (snapshot.parent_row,snapshot.units) IS DISTINCT FROM (original.parent_row,original.units)
 OR saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
 OR EXISTS (SELECT FROM dispatch_closure_0301 WHERE actor_app_user_id=a.app_user_id AND request_id=original.request_id AND promotion_target_id=skipped AND valid_source)
 THEN RAISE EXCEPTION '0307 original replay or cross-project closure changed'; END IF;
END
$cross_project$;
-- Expiry rejection and whole-state restoration under the unchanged 0301 scope rule.
CREATE FUNCTION pg_temp.mark_due_0307() RETURNS void LANGUAGE plpgsql AS $due$
DECLARE a record;
BEGIN
 SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
 PERFORM app_private.request_account_deletion_v1(a.app_user_id,a.cycle);
 SET LOCAL session_replication_role=replica;
 UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now() WHERE deletion_request_id=a.cycle;
 UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now() WHERE request_id=a.cycle;
 SET LOCAL session_replication_role=origin;
END
$due$;
SELECT pg_temp.mark_due_0307();
DO $reject$
DECLARE a record; saved jsonb:=pg_temp.fixture_database_state(); versions jsonb:=pg_temp.row_versions_0290();
BEGIN
 SELECT * INTO STRICT a FROM scope_0280 WHERE label='due';
 BEGIN
  PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  RAISE EXCEPTION '0307 unexpected expiry';
 EXCEPTION WHEN SQLSTATE '55000' THEN
  IF SQLERRM<>'0280 inconsistent dispatch source' THEN RAISE; END IF;
 END;
 IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM pg_temp.row_versions_0290()
 THEN RAISE EXCEPTION '0307 rejection changed state'; END IF;
END
$reject$;
ROLLBACK TO candidate_0307;
DO $rollback$
BEGIN
 IF (SELECT state FROM before_0307) IS DISTINCT FROM pg_temp.fixture_database_state()
 OR (SELECT versions FROM before_0307) IS DISTINCT FROM pg_temp.row_versions_0290()
 OR to_regclass('pg_temp.merge_clearance_keys_0280') IS NOT NULL
 THEN RAISE EXCEPTION '0307 structure or data did not roll back'; END IF;
END
$rollback$;
ROLLBACK;

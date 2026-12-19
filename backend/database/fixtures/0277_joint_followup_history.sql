-- Disposable PG16 synthetic database only. The pre-upgrade seed is optional.
\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/direct_account_fk_counts_0254.sql

CREATE TEMP TABLE roles_0277 AS
SELECT ('app_data.'||relation_name)::regclass AS relation,actor_column,key_column
FROM (VALUES
  ('promotion_targets','created_by_app_user_id','deleted_creator_key'),
  ('promotion_target_assignments','app_user_id','deleted_assignee_key'),
  ('promotion_target_assignments','assigned_by_app_user_id','deleted_assigner_key'),
  ('promotion_target_creation_requests','actor_app_user_id','deleted_requester_key'),
  ('promotion_target_access_events','actor_app_user_id','deleted_access_actor_key'),
  ('promotion_target_project_relationships','established_by_app_user_id','deleted_establisher_key'),
  ('promotion_target_project_relationships','updated_by_app_user_id','deleted_updater_key'),
  ('promotion_target_relationship_revisions','changed_by_app_user_id','deleted_editor_key'),
  ('promotion_target_relationship_conflicts','created_by_app_user_id','deleted_creator_key'),
  ('promotion_target_relationship_conflict_resolutions','resolved_by_app_user_id','deleted_resolver_key'),
  ('promotion_target_stage_aliases','updated_by_app_user_id','deleted_updater_key'),
  ('promotion_target_institution_relationships','created_by_app_user_id','deleted_creator_key'),
  ('promotion_target_institution_relationships','updated_by_app_user_id','deleted_updater_key'),
  ('promotion_target_institution_relation_revisions','changed_by_app_user_id','deleted_editor_key'),
  ('promotion_target_retention_policies','updated_by_app_user_id','deleted_updater_key'),
  ('promotion_target_retention_events','actor_app_user_id','deleted_retention_actor_key')
) columns(relation_name,actor_column,key_column);

CREATE TEMP VIEW schema_0277 AS
WITH relations AS (SELECT DISTINCT relation::oid AS id FROM roles_0277
  UNION SELECT 'app_data.organization_memberships'::regclass
  UNION SELECT 'app_data.projects'::regclass)
SELECT
  (SELECT jsonb_agg(to_jsonb(a) ORDER BY attrelid,attnum) FROM pg_attribute a JOIN relations r ON r.id=a.attrelid) AS columns,
  (SELECT jsonb_agg(to_jsonb(c) ORDER BY c.oid) FROM pg_constraint c JOIN relations r ON r.id=c.conrelid) AS constraints,
  (SELECT jsonb_agg(to_jsonb(i) ORDER BY i.indexrelid) FROM pg_index i JOIN relations r ON r.id=i.indrelid) AS indexes,
  (SELECT jsonb_agg(to_jsonb(g) ORDER BY g.oid) FROM pg_trigger g JOIN relations r ON r.id=g.tgrelid) AS triggers,
  (SELECT jsonb_agg((to_jsonb(p)-'proargdefaults')||jsonb_build_object('arguments',pg_get_function_arguments(p.oid))
    ORDER BY p.oid) FROM pg_proc p WHERE p.proname LIKE '%promotion_target%'
      OR p.oid IN ('app_private.protect_membership_history_v1()'::regprocedure,
        'app_private.finalize_organization_purge_v1(uuid,uuid)'::regprocedure)) AS routines;
CREATE TEMP TABLE schema_before_0277 AS TABLE schema_0277;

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

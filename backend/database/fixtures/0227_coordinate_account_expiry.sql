\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;

\if :{?check_0226_scope}
CREATE TEMP TABLE actor_0221 AS SELECT * FROM public.fixture_0226_scope;
CREATE TEMP TABLE draft_attempt_scope_0267 AS TABLE public.fixture_0226_coordinated_draft_attempt;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0227_coordinate_account_expiry'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT saved FROM actor_0221)
  THEN RAISE EXCEPTION '0227 modified stored facts'; END IF;
END
$upgrade$;
\else
\if :{?seed_0226_scope}
\set subject_0222 'upgrade-0227'
\else
\set subject_0222 'fresh-0227'
\endif
\ir shared/seed_0222_contact_history.sql
\ir shared/seed_0224_targets.sql
\ir shared/seed_draft_attempt_dependency_0267.sql
-- In a single fixture transaction 0226 requires these open intervals to
-- start strictly before the effective membership end.
SET LOCAL session_replication_role=replica;
UPDATE app_data.organization_memberships SET active_from_utc=now()-interval '1 hour'
  WHERE app_user_id=(SELECT app_user_id FROM actor_0221);
UPDATE app_data.project_memberships SET active_from_utc=now()-interval '1 hour'
  WHERE organization_membership_id=(SELECT organization_membership_id FROM membership_0222);
SET LOCAL session_replication_role=origin;
SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM actor_0221;
\if :{?seed_0226_scope}
DO $old$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0227 requires populated 0226'; END IF;
END
$old$;
CREATE TABLE public.fixture_0226_scope AS SELECT a.*,pg_temp.fixture_database_state() AS saved FROM actor_0221 a;
CREATE TABLE public.fixture_0226_coordinated_draft_attempt AS TABLE draft_attempt_scope_0267;
COMMIT;
\quit
\endif
\endif

DO $early$
DECLARE a record; saved jsonb := pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  IF EXISTS (SELECT FROM pg_proc p WHERE p.oid IN (
      'app_private.expire_due_account_workspace_and_memberships_v1(uuid,uuid)'::regprocedure,
      'app_private.account_governance_claim_keys_v1(uuid)'::regprocedure,
      'app_private.account_contribution_scope_v1(uuid)'::regprocedure
    ) AND (has_function_privilege('tongxingzhe_runtime',p.oid,'EXECUTE')
      OR p.proconfig IS DISTINCT FROM ARRAY['search_path=pg_catalog']
      OR p.proowner<>(SELECT proowner FROM pg_proc WHERE oid='app_private.lock_due_account_cycle_v1(uuid,uuid)'::regprocedure)))
    OR NOT EXISTS (SELECT FROM app_private.account_governance_claim_keys_v1(a.app_user_id) WHERE lock_rank=2)
    OR NOT EXISTS (SELECT FROM app_private.account_contribution_scope_v1(a.app_user_id) WHERE cardinality(confirmation_keys)=1)
  THEN RAISE EXCEPTION '0227 ACL or coverage'; END IF;
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0227 early expiry';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'account expiry not due' THEN RAISE; END IF; END;
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,gen_random_uuid());
    RAISE EXCEPTION '0227 accepted wrong cycle';
  EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'account expiry cycle conflict' THEN RAISE; END IF; END;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved THEN RAISE EXCEPTION '0227 early call changed rows'; END IF;
END
$early$;

SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE app_user_id=(SELECT app_user_id FROM actor_0221);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM actor_0221);
SET LOCAL session_replication_role=origin;

-- Synthetic organization report input: three authors, four contacts each,
-- in one completed reporting week. One author is the account expiring below.
CREATE TEMP TABLE report_fixture_0227 AS
SELECT gen_random_uuid() AS third_author_id, gen_random_uuid() AS questionnaire_version_id,
  project.project_id, project.workspace_id,
  owner.app_user_id AS second_author_id
FROM actor_0221 AS actor
JOIN app_data.organization_memberships AS member ON member.app_user_id=actor.app_user_id
JOIN app_data.project_memberships AS project_member
  ON project_member.organization_membership_id=member.organization_membership_id
JOIN app_data.projects AS project ON project.project_id=project_member.project_id
JOIN app_data.organization_owner_assignments AS owner_assignment
  ON owner_assignment.inactive_from_utc IS NULL
JOIN app_data.organization_memberships AS owner
  ON owner.organization_membership_id=owner_assignment.organization_membership_id
WHERE project.workspace_id=member.organization_workspace_id
  AND owner.organization_workspace_id=member.organization_workspace_id
  AND owner.app_user_id<>actor.app_user_id
LIMIT 1;
INSERT INTO app_data.app_users (app_user_id)
SELECT third_author_id FROM report_fixture_0227;
INSERT INTO app_data.questionnaire_versions (
  questionnaire_version_id, project_id, version_number, status, is_current
) SELECT questionnaire_version_id, project_id, 1, 'published', true FROM report_fixture_0227;
INSERT INTO app_data.contacts (
  contact_id, app_user_id, workspace_id, project_id, questionnaire_version_id,
  occurred_at_utc, occurred_time_zone, first_submitted_at_utc, channel,
  location_kind, reach_count, interest_level
)
SELECT '0227-report-' || author_no || '-' || level_no || '-' || contact_no,
  CASE author_no
    WHEN 1 THEN (SELECT app_user_id FROM actor_0221)
    WHEN 2 THEN (SELECT second_author_id FROM report_fixture_0227)
    ELSE (SELECT third_author_id FROM report_fixture_0227)
  END,
  (SELECT workspace_id FROM report_fixture_0227),
  (SELECT project_id FROM report_fixture_0227),
  (SELECT questionnaire_version_id FROM report_fixture_0227),
  '2030-01-15 12:00:00+00'::timestamptz, 'UTC',
  '2030-01-15 12:01:00+00'::timestamptz,
  'voice_call', 'not_applicable', 1, level_no
FROM generate_series(1, 3) AS authors(author_no)
CROSS JOIN generate_series(0, 4) AS levels(level_no)
CROSS JOIN generate_series(1, 4) AS contacts(contact_no);

CREATE FUNCTION pg_temp.fail_0227() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NOT EXISTS (SELECT FROM app_private.account_membership_end_completions_v1
    WHERE deletion_request_id=NEW.deletion_request_id)
  THEN RAISE EXCEPTION '0227 did not exercise rollback after membership end'; END IF;
  RAISE EXCEPTION USING ERRCODE='P0227',MESSAGE='synthetic workspace receipt fault';
END $$;
CREATE TRIGGER fail_0227 BEFORE INSERT ON app_private.personal_workspace_purge_completions_v1
FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_0227();
DO $failure$
DECLARE a record; saved jsonb := pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  BEGIN
    INSERT INTO app_private.personal_target_pii_export_events VALUES (
      gen_random_uuid(),a.app_user_id,a.workspace_id,'personal_promotion_target_pii_export_v1',
      'password',now(),'prepared',0,179,now());
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0227 discarded export dependency';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'personal workspace dependencies remain' THEN RAISE; END IF; END;
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0227 missed late fault';
  EXCEPTION WHEN SQLSTATE 'P0227' THEN NULL; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0227 partial expiry'; END IF;
END
$failure$;
DROP TRIGGER fail_0227 ON app_private.personal_workspace_purge_completions_v1;

\if :{?check_0226_scope}
\else
\ir shared/account_expiry_rehearsal_0234.sql
\endif

DO $success$
DECLARE
  a record;
  first_result record;
  replay record;
  earlier timestamptz;
  after_expiry jsonb;
  copies jsonb := pg_temp.fixture_database_state()->'app_private.organization_historical_contact_copies_v1';
  channel_before jsonb;
  interest_before jsonb;
  channel_after jsonb;
  interest_after jsonb;
  channel_request jsonb;
  interest_request jsonb;
  project_id_value uuid := (SELECT project_id FROM report_fixture_0227);
  report_cutoff timestamptz := '2030-01-21 00:00:00+00';
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  SELECT app_private.canonicalize_management_report_request_v1(jsonb_build_object(
    'report_id','contact_sessions_by_channel_two_periods','report_version',1
  )) INTO STRICT channel_request;
  SELECT app_private.canonicalize_management_interest_distribution_report_request_v1(jsonb_build_object(
    'report_id','contact_sessions_by_interest_level_two_periods','report_version',1
  )) INTO STRICT interest_request;
  channel_before := app_private.build_management_contact_session_report_v1(
    project_id_value, channel_request, 'UTC', report_cutoff);
  interest_before := app_private.build_management_interest_distribution_report_v1(
    project_id_value, interest_request, 'UTC', report_cutoff, NULL);
  IF NOT EXISTS (SELECT FROM jsonb_array_elements(channel_before->'cells') cell
      WHERE cell->>'period_key'='current' AND cell->>'category_key'='voice_call'
        AND cell->>'value_count'='60' AND cell->>'privacy_status'='displayed')
    OR NOT EXISTS (SELECT FROM jsonb_array_elements(interest_before->'cells') cell
      WHERE cell->>'period_key'='current' AND cell->>'interest_level'='2'
        AND cell->>'value_count'='12' AND cell->>'privacy_status'='displayed')
  THEN RAISE EXCEPTION '0227 report fixture did not establish three distinct contributors'; END IF;
  IF EXISTS (SELECT FROM app_private.protect_management_contact_session_grid_v1(
      '[{"period_key":"current","channel":"voice_call","contributor_key":"deleted-member","unit_count":12}]'::jsonb)
      WHERE period_key='current' AND category_key='voice_call'
        AND value_count IS NOT NULL AND privacy_status='displayed')
  THEN RAISE EXCEPTION '0227 shared deleted-member key counterexample was not suppressed'; END IF;
  -- Exercise either prior completion independently, then restore the fixture
  -- and run with neither step previously complete.
  BEGIN
    SELECT purged_at_utc INTO STRICT earlier FROM app_private.purge_due_personal_workspace_v1(a.app_user_id,a.cycle);
    SELECT * INTO STRICT replay FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
    IF replay.workspace_purged_at_utc IS DISTINCT FROM earlier THEN RAISE EXCEPTION '0227 changed workspace receipt'; END IF;
    RAISE EXCEPTION USING ERRCODE='P0227';
  EXCEPTION WHEN SQLSTATE 'P0227' THEN NULL; END;
  BEGIN
    SELECT ended_at_utc INTO STRICT earlier FROM app_private.end_due_account_memberships_v1(a.app_user_id,a.cycle);
    SELECT * INTO STRICT replay FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
    IF replay.memberships_ended_at_utc IS DISTINCT FROM earlier THEN RAISE EXCEPTION '0227 changed membership receipt'; END IF;
    RAISE EXCEPTION USING ERRCODE='P0227';
  EXCEPTION WHEN SQLSTATE 'P0227' THEN NULL; END;
  SELECT * INTO STRICT first_result FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  after_expiry := pg_temp.fixture_database_state();
  channel_after := app_private.build_management_contact_session_report_v1(
    project_id_value, channel_request, 'UTC', report_cutoff);
  interest_after := app_private.build_management_interest_distribution_report_v1(
    project_id_value, interest_request, 'UTC', report_cutoff, NULL);
  SELECT * INTO STRICT replay FROM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  IF first_result IS DISTINCT FROM replay OR replay.deletion_request_id IS DISTINCT FROM a.cycle
    OR after_expiry IS DISTINCT FROM pg_temp.fixture_database_state()
    OR channel_after IS DISTINCT FROM channel_before
    OR interest_after IS DISTINCT FROM interest_before
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=a.workspace_id)
    OR EXISTS (SELECT FROM app_data.organization_memberships WHERE app_user_id=a.app_user_id AND inactive_from_utc IS NULL)
    OR NOT EXISTS (SELECT FROM app_data.organization_memberships WHERE app_user_id=a.app_user_id
        AND inactive_from_utc=first_result.memberships_ended_at_utc)
    OR EXISTS (SELECT FROM app_private.account_governance_claim_keys_v1(a.app_user_id))
    OR EXISTS (SELECT FROM app_private.account_contribution_scope_v1(a.app_user_id)
        WHERE cardinality(confirmation_keys)<>0 OR cardinality(preview_keys)<>0)
    OR copies IS DISTINCT FROM after_expiry->'app_private.organization_historical_contact_copies_v1'
    OR NOT EXISTS (SELECT FROM app_data.contacts WHERE contact_id=a.subject||'-owner-contact')
    OR NOT EXISTS (SELECT FROM app_data.app_users WHERE app_user_id=a.app_user_id AND status='deletion_pending')
    OR NOT EXISTS (SELECT FROM app_data.external_identities WHERE app_user_id=a.app_user_id)
  THEN RAISE EXCEPTION '0227 incorrect scope or replay'; END IF;
END
$success$;
SET CONSTRAINTS ALL IMMEDIATE;
\ir shared/coordinated_draft_attempt_expiry_0269.sql
-- The standalone 0226 upgrade still exercises only the original migration.
\if :{?check_0226_scope}
\else
\ir shared/after_expiry_author_0232.sql
\endif
ROLLBACK;

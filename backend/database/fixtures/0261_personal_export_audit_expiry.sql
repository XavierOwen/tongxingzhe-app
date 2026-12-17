\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\ir shared/direct_account_fk_counts_0254.sql

\if :{?check_0226_export_audit}
CREATE TEMP TABLE export_scope_0261 AS TABLE public.fixture_0226_export_audit;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0227_coordinate_account_expiry'
  THEN RAISE EXCEPTION '0261 requires an upgraded 0227 database'; END IF;
END
$upgrade$;
\else
CREATE TEMP TABLE export_scope_0261 AS
SELECT context.*, subject, gen_random_uuid() AS cycle, NULL::jsonb AS audit_evidence
FROM (VALUES ('0261-exported'), ('0261-control')) AS subjects(subject)
CROSS JOIN LATERAL app_data.bootstrap_personal_context(
  'https://synthetic-0261.example.test', subject
) AS context;

INSERT INTO app_data.user_current_projects (app_user_id, project_id)
SELECT app_user_id, project_id FROM export_scope_0261
ON CONFLICT (app_user_id) DO UPDATE SET project_id=excluded.project_id;

DO $prepare$
DECLARE
  actor record;
  artifact bytea;
  export jsonb;
BEGIN
  SELECT * INTO STRICT actor FROM export_scope_0261 WHERE subject='0261-exported';
  artifact:=app_data.prepare_personal_target_pii_export_v1(
    'https://synthetic-0261.example.test',actor.subject,actor.project_id,now()
  );
  export:=convert_from(artifact,'UTF8')::jsonb;
  UPDATE export_scope_0261 SET audit_evidence=(
    SELECT to_jsonb(e) FROM app_private.personal_target_pii_export_events e
    WHERE e.export_event_id=(export->>'export_event_id')::uuid
  ) WHERE app_user_id=actor.app_user_id;
  IF export->'targets' IS DISTINCT FROM '[]'::jsonb
    OR NOT EXISTS (
      SELECT FROM app_private.personal_target_pii_export_events e
      WHERE e.export_event_id=(export->>'export_event_id')::uuid
        AND e.workspace_id=actor.workspace_id AND e.actor_app_user_id=actor.app_user_id
        AND e.result='prepared' AND e.target_count=0 AND e.byte_count=octet_length(artifact)
    )
  THEN RAISE EXCEPTION '0261 actual empty export did not write the expected audit'; END IF;
END
$prepare$;

SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM export_scope_0261;
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current
SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id IN (SELECT cycle FROM export_scope_0261);
UPDATE app_private.account_deletion_request_claims
SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id IN (SELECT cycle FROM export_scope_0261);
SET LOCAL session_replication_role=origin;

\if :{?seed_0226_export_audit}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0261 requires a populated 0226 database'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0226_export_audit AS TABLE export_scope_0261;
COMMIT;
\quit
\endif
\endif

DO $expiry$
DECLARE
  exported record;
  control record;
  original jsonb;
  completed record;
  replay record;
BEGIN
  SELECT * INTO STRICT exported FROM export_scope_0261 WHERE subject='0261-exported';
  SELECT * INTO STRICT control FROM export_scope_0261 WHERE subject='0261-control';
  IF NOT EXISTS (SELECT FROM app_private.personal_target_pii_export_events
      WHERE export_event_id=(exported.audit_evidence->>'export_event_id')::uuid
        AND to_jsonb(personal_target_pii_export_events)=exported.audit_evidence
        AND workspace_id=exported.workspace_id
        AND actor_app_user_id=exported.app_user_id AND target_count=0)
    OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id=exported.workspace_id)
    OR EXISTS (
      SELECT FROM pg_temp.direct_account_fk_counts_0254(exported.app_user_id)
      WHERE schema_name='app_private' AND table_name='personal_target_pii_export_events'
    )
  THEN RAISE EXCEPTION '0261 export dependency setup differs from direct FK diagnostic'; END IF;
  original:=pg_temp.fixture_database_state();
  BEGIN
    PERFORM app_private.expire_due_account_workspace_and_memberships_v1(exported.app_user_id,exported.cycle);
    RAISE EXCEPTION '0261 expiry ignored export audit dependency';
  EXCEPTION WHEN object_not_in_prerequisite_state THEN
    IF SQLERRM<>'personal workspace dependencies remain' THEN RAISE; END IF;
  END;
  IF original IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0261 refused expiry modified business rows'; END IF;

  SELECT * INTO STRICT completed FROM app_private.expire_due_account_workspace_and_memberships_v1(control.app_user_id,control.cycle);
  original:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.expire_due_account_workspace_and_memberships_v1(control.app_user_id,control.cycle);
  IF completed IS DISTINCT FROM replay OR completed.workspace_purged_at_utc IS NULL
    OR original IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=control.workspace_id)
    OR NOT EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=exported.workspace_id)
    OR NOT EXISTS (SELECT FROM app_private.personal_target_pii_export_events
      WHERE export_event_id=(exported.audit_evidence->>'export_event_id')::uuid
        AND to_jsonb(personal_target_pii_export_events)=exported.audit_evidence)
  THEN RAISE EXCEPTION '0261 clean control or exported workspace changed incorrectly'; END IF;
END
$expiry$;
ROLLBACK;

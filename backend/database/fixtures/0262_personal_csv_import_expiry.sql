\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?check_0226_csv_import}
CREATE TEMP TABLE import_scope_0262 AS TABLE public.fixture_0226_import_scope;
CREATE TEMP TABLE previews_0262 AS TABLE public.fixture_0226_import_previews;
CREATE TEMP TABLE skipped_0262 AS TABLE public.fixture_0226_import_skipped;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0227_coordinate_account_expiry'
  THEN RAISE EXCEPTION '0262 requires an upgraded 0227 database'; END IF;
END
$upgrade$;
\else
CREATE TEMP TABLE import_scope_0262 AS
SELECT context.*, subject, gen_random_uuid() AS cycle,
  '[{"target_type":"person","display_name":"0262 synthetic","phone":null,"email":null}]'::jsonb AS import_rows
FROM (VALUES ('abandoned-preview'), ('skipped-confirmation'), ('control')) AS subjects(subject)
CROSS JOIN LATERAL app_data.bootstrap_personal_context('https://synthetic-0262.example.test',subject) AS context;

CREATE TEMP TABLE previews_0262 AS
SELECT a.subject,p.*
FROM import_scope_0262 a
CROSS JOIN LATERAL app_data.preview_personal_target_csv_import_v1(
  'https://synthetic-0262.example.test',a.subject,a.project_id,a.import_rows
) p
WHERE a.subject<>'control';

CREATE TEMP TABLE skipped_0262 AS
SELECT c.*
FROM import_scope_0262 a JOIN previews_0262 p USING(subject)
CROSS JOIN LATERAL app_data.confirm_personal_target_csv_import_v1(
  'https://synthetic-0262.example.test',a.subject,a.project_id,p.preview_id,
  gen_random_uuid(),a.import_rows,'["skip"]'::jsonb
) c
WHERE a.subject='skipped-confirmation';

SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM import_scope_0262;
-- Age only the synthetic rows. Both previews predate the deletion request
-- and their 15-minute validity has ended when the account becomes due.
SET LOCAL session_replication_role=replica;
UPDATE app_private.personal_target_csv_import_previews
SET previewed_at_utc=now()-interval '721 hours',expires_at_utc=now()-interval '720 hours 45 minutes'
WHERE preview_id IN (SELECT preview_id FROM previews_0262);
UPDATE app_private.personal_target_csv_import_audit_events
SET occurred_at_utc=now()-interval '721 hours'
WHERE preview_id IN (SELECT preview_id FROM previews_0262);
UPDATE app_private.personal_target_csv_import_request_claims
SET completed_at_utc=now()-interval '721 hours'
WHERE preview_id IN (SELECT preview_id FROM previews_0262);
UPDATE app_private.account_deletion_current
SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id IN (SELECT cycle FROM import_scope_0262);
UPDATE app_private.account_deletion_request_claims
SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id IN (SELECT cycle FROM import_scope_0262);
SET LOCAL session_replication_role=origin;

\if :{?seed_0226_csv_import}
DO $prior$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations)<>'0226_end_due_account_memberships'
  THEN RAISE EXCEPTION '0262 requires a populated 0226 database'; END IF;
END
$prior$;
CREATE TABLE public.fixture_0226_import_scope AS TABLE import_scope_0262;
CREATE TABLE public.fixture_0226_import_previews AS TABLE previews_0262;
CREATE TABLE public.fixture_0226_import_skipped AS TABLE skipped_0262;
COMMIT;
\quit
\endif
\endif

DO $expiry$
DECLARE
  control record;
  actor record;
  original jsonb;
  completed record;
  replay record;
BEGIN
  IF (SELECT count(*) FROM app_private.personal_target_csv_import_previews
      WHERE preview_id IN (SELECT preview_id FROM previews_0262)
        AND row_count=1 AND expires_at_utc<now())<>2
    OR (SELECT count(*) FROM app_private.personal_target_csv_import_audit_events
      WHERE preview_id IN (SELECT preview_id FROM previews_0262) AND created_count=0)<>3
    OR (SELECT count(*) FROM app_private.personal_target_csv_import_request_claims
      WHERE preview_id IN (SELECT preview_id FROM previews_0262))<>1
    OR NOT EXISTS (
      SELECT FROM app_private.personal_target_csv_import_request_claims c
      JOIN skipped_0262 s USING(request_id,preview_id)
      WHERE c.outcome='confirmed' AND c.actions='["skip"]'::jsonb
        AND c.created_count=0 AND c.created_targets='[]'::jsonb
    )
    OR EXISTS (SELECT FROM app_data.promotion_targets WHERE workspace_id IN (SELECT workspace_id FROM import_scope_0262))
  THEN RAISE EXCEPTION '0262 expected real zero-creation import evidence'; END IF;
  original:=pg_temp.fixture_database_state();
  FOR actor IN SELECT * FROM import_scope_0262 WHERE subject<>'control' LOOP
    BEGIN
      PERFORM app_private.expire_due_account_workspace_and_memberships_v1(actor.app_user_id,actor.cycle);
      RAISE EXCEPTION '0262 expiry discarded % import evidence',actor.subject;
    EXCEPTION WHEN object_not_in_prerequisite_state THEN
      IF SQLERRM<>'personal workspace dependencies remain' THEN RAISE; END IF;
    END;
    IF original IS DISTINCT FROM pg_temp.fixture_database_state()
    THEN RAISE EXCEPTION '0262 refused expiry modified rows for %',actor.subject; END IF;
  END LOOP;

  SELECT * INTO STRICT control FROM import_scope_0262 WHERE subject='control';
  SELECT * INTO STRICT completed FROM app_private.expire_due_account_workspace_and_memberships_v1(control.app_user_id,control.cycle);
  original:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_private.expire_due_account_workspace_and_memberships_v1(control.app_user_id,control.cycle);
  IF completed IS DISTINCT FROM replay OR completed.workspace_purged_at_utc IS NULL
    OR original IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS (SELECT FROM app_data.workspaces WHERE workspace_id=control.workspace_id)
    OR (SELECT count(*) FROM app_data.workspaces
      WHERE workspace_id IN (SELECT workspace_id FROM import_scope_0262 WHERE subject<>'control'))<>2
  THEN RAISE EXCEPTION '0262 clean control or imported scope was wrong'; END IF;
END
$expiry$;
ROLLBACK;

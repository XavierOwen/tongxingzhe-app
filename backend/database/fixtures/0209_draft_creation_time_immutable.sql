\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\if :{?seed_0208_draft_created}
SET LOCAL fixture.draft_created = 'seed';
CREATE TABLE public.fixture_0208_draft_created (
  owner_id uuid NOT NULL, payload jsonb NOT NULL, receipt text NOT NULL, business_state jsonb NOT NULL
);
\elif :{?check_0208_draft_created}
SET LOCAL fixture.draft_created = 'check';
\endif

DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.draft_created',true),'');
  id text := CASE WHEN history='' THEN 'draft-created-fresh' ELSE 'draft-created-old' END;
  actor record;
  owner_id uuid;
  payload jsonb;
  legacy_payload jsonb;
  r record;
  saved_state jsonb;
  receipt text;
  actual_message text;
  fixed_time constant timestamptz := '2030-01-09 18:00:00+00';
BEGIN
  IF history='check' THEN
    SELECT h.owner_id,h.payload,h.receipt,h.business_state INTO STRICT owner_id,legacy_payload,receipt,saved_state
    FROM public.fixture_0208_draft_created h;
    IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0209_draft_creation_time_immutable'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0209 changed stored history'; END IF;
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'draft-created-change',1,'draft.upsert.v1','b',id,1,legacy_payload);
    IF r.result_code IS DISTINCT FROM 'duplicate' OR r.server_cursor IS DISTINCT FROM receipt
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0209 changed old receipt %',r; END IF;
    SET LOCAL TIME ZONE 'America/Chicago';
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'draft-created-save',1,'draft.upsert.v1','b',id,2,
      legacy_payload || '{"channel":"voice_call","updatedAtUtc":"2030-01-09T21:00:00Z"}');
    IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0209 blocked an unrelated save %',r; END IF;
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'draft-created-fix',1,'draft.upsert.v1','b',id,3,
      legacy_payload || '{"createdAtUtc":"2030-01-09T12:00:00-06:00","updatedAtUtc":"2030-01-09T22:00:00Z"}');
  ELSE
    IF history='seed' AND (SELECT max(version) FROM app_migrations.schema_migrations)
      IS DISTINCT FROM '0208_draft_occurrence_pair' THEN RAISE EXCEPTION '0209 wrong baseline'; END IF;
    SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context('https://synthetic-'||id||'.example.test','owner');
    owner_id := actor.app_user_id;
    payload := jsonb_build_object('draftId',id,'workspaceId',actor.workspace_id,'projectId',actor.project_id,
      'questionnaireVersionId',actor.questionnaire_version_id,'createdAtUtc','2030-01-09T18:00:00Z',
      'updatedAtUtc','2030-01-09T18:00:00Z','answers','[]'::jsonb,'targetLinks','[]'::jsonb);
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'draft-created-first',1,'draft.upsert.v1','a',id,0,payload);
    IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0209 draft setup %',r; END IF;
    legacy_payload := payload || '{"createdAtUtc":"2030-01-09T19:00:00","updatedAtUtc":"2030-01-09T20:00:00Z"}';
    IF history='seed' THEN
      SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'draft-created-change',1,'draft.upsert.v1','b',id,1,legacy_payload);
      IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0209 legacy save %',r; END IF;
      INSERT INTO public.fixture_0208_draft_created VALUES(owner_id,legacy_payload,r.server_cursor,pg_temp.fixture_database_state());
      RETURN;
    END IF;
    saved_state := pg_temp.fixture_database_state();
    BEGIN
      PERFORM * FROM app_data.apply_draft_upsert_v3(owner_id,'draft-created-change',1,'draft.upsert.v1','b',id,1,
        payload || '{"createdAtUtc":"2030-01-09T19:00:00Z","updatedAtUtc":"2030-01-09T20:00:00Z"}');
    EXCEPTION WHEN invalid_parameter_value THEN GET STACKED DIAGNOSTICS actual_message=MESSAGE_TEXT;
    END;
    IF actual_message IS DISTINCT FROM 'draft creation time cannot change' THEN
      RAISE EXCEPTION '0209 accepted a changed draft creation time';
    END IF;
    IF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0209 rejection left writes'; END IF;
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'draft-created-change',1,'draft.upsert.v1','b',id,1,
      payload || '{"createdAtUtc":"2030-01-09T12:00:00-06:00","updatedAtUtc":"2030-01-09T20:00:00Z"}');
  END IF;
  IF r.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
    SELECT 1 FROM app_data.contact_drafts d JOIN app_data.change_feed f ON f.cursor_token=r.server_cursor::uuid
    WHERE d.draft_id=id AND d.created_at_utc=fixed_time
      AND (d.content->>'createdAtUtc')::timestamptz=fixed_time
      AND f.change_payload->'createdAtUtc'=d.content->'createdAtUtc'
  ) THEN RAISE EXCEPTION '0209 valid save disagreed on creation time %',r; END IF;
END
$fixture$;

\if :{?seed_0208_draft_created}
COMMIT;
\else
ROLLBACK;
\endif

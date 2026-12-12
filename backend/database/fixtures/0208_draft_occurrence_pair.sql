\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?seed_0207_draft_time}
SET LOCAL fixture.draft_time_history = 'seed';
CREATE TABLE public.fixture_0207_draft_time (
  owner_id uuid NOT NULL, draft_payload jsonb NOT NULL, receipt text NOT NULL, business_state jsonb NOT NULL
);
\elif :{?check_0207_draft_time}
SET LOCAL fixture.draft_time_history = 'check';
\endif

DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.draft_time_history', true),'');
  id text := CASE WHEN history = '' THEN 'draft-time-fresh' ELSE 'draft-time-legacy' END;
  actor record;
  owner_id uuid;
  payload jsonb;
  old_payload jsonb;
  r record;
  receipt text;
  saved_state jsonb;
  sample jsonb;
  actual_message text;
  occurrence constant jsonb := '{"occurredAtUtc":"2030-01-08T18:00:00Z"}';
BEGIN
  IF history = 'check' THEN
    SELECT h.owner_id,h.draft_payload,h.receipt,h.business_state INTO STRICT owner_id,old_payload,receipt,saved_state
    FROM public.fixture_0207_draft_time h;
    IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0208_draft_occurrence_pair'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0208 historical rows changed'; END IF;
    payload := old_payload - 'occurredAtUtc';
  ELSE
    IF history = 'seed' AND (SELECT max(version) FROM app_migrations.schema_migrations)
      IS DISTINCT FROM '0207_contact_resolved_location_type' THEN RAISE EXCEPTION '0208 wrong baseline'; END IF;
    SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context('https://synthetic-'||id||'.example.test','owner');
    owner_id := actor.app_user_id;
    payload := jsonb_build_object('draftId',id,'workspaceId',actor.workspace_id,'projectId',actor.project_id,
      'questionnaireVersionId',actor.questionnaire_version_id,'createdAtUtc','2030-01-09T18:00:00Z',
      'updatedAtUtc','2030-01-09T18:00:00Z','answers','[]'::jsonb,'targetLinks','[]'::jsonb);
    old_payload := payload || occurrence;
  END IF;
  IF history <> '' THEN
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'draft-time-original',1,'draft.upsert.v1','a',id,0,old_payload);
    IF history = 'seed' THEN
      IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0208 legacy setup %',r; END IF;
      INSERT INTO public.fixture_0207_draft_time VALUES (owner_id,old_payload,r.server_cursor,pg_temp.fixture_database_state());
      RETURN;
    END IF;
    IF r.result_code IS DISTINCT FROM 'duplicate' OR r.server_cursor IS DISTINCT FROM receipt
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0208 changed historical replay'; END IF;
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'draft-time-unrelated',1,'draft.upsert.v1','a',id,1,
      old_payload || '{"channel":"voice_call","occurredTimeZone":null}');
    IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0208 blocked an unrelated edit %',r; END IF;
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'draft-time-repair',1,'draft.upsert.v1','a',id,2,
      old_payload || '{"occurredTimeZone":"UTC"}');
    IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0208 blocked adding the missing time zone %',r; END IF;
    RETURN;
  END IF;

  saved_state := pg_temp.fixture_database_state();
  FOREACH sample IN ARRAY ARRAY[occurrence,'{"occurredTimeZone":"UTC","occurredAtUtc":null}'::jsonb] LOOP
    actual_message := NULL;
    BEGIN
      PERFORM * FROM app_data.apply_draft_upsert_v3(owner_id,'draft-time-new',1,'draft.upsert.v1','a',id,0,payload||sample);
    EXCEPTION WHEN invalid_parameter_value THEN GET STACKED DIAGNOSTICS actual_message = MESSAGE_TEXT;
    END;
    IF actual_message IS DISTINCT FROM 'draft occurrence requires both time and time zone' THEN
      RAISE EXCEPTION '0208 accepted incomplete new draft occurrence';
    END IF;
  END LOOP;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0208 rejection left writes'; END IF;
  SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'draft-time-new',1,'draft.upsert.v1','a',id,0,payload);
  IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0208 blocked empty draft occurrence %',r; END IF;
  SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'draft-time-complete',1,'draft.upsert.v1','a',id,1,
    payload||occurrence||'{"occurredTimeZone":"UTC"}');
  IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0208 blocked complete draft occurrence %',r; END IF;
  actual_message := NULL;
  BEGIN
    PERFORM * FROM app_data.apply_draft_upsert_v3(owner_id,'draft-time-clear',1,'draft.upsert.v1','a',id,2,
      payload||occurrence);
  EXCEPTION WHEN invalid_parameter_value THEN GET STACKED DIAGNOSTICS actual_message = MESSAGE_TEXT;
  END;
  IF actual_message IS DISTINCT FROM 'draft occurrence requires both time and time zone' THEN
    RAISE EXCEPTION '0208 accepted partially cleared occurrence';
  END IF;
  SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'draft-time-clear',1,'draft.upsert.v1','a',id,2,
    payload||'{"occurredAtUtc":null,"occurredTimeZone":null}');
  IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0208 blocked clearing both fields %',r; END IF;
END
$fixture$;

\if :{?seed_0207_draft_time}
COMMIT;
\else
ROLLBACK;
\endif

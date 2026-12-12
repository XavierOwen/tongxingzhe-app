\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;

\if :{?seed_0210_draft_scalars}
SET LOCAL fixture.draft_scalars = 'seed';
CREATE TABLE public.fixture_0210_draft_scalars (
  owner_id uuid NOT NULL, payload jsonb NOT NULL, receipt text NOT NULL, business_state jsonb NOT NULL
);
\elif :{?check_0210_draft_scalars}
SET LOCAL fixture.draft_scalars = 'check';
\endif

DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.draft_scalars',true),'');
  id text := CASE WHEN history='' THEN 'draft-scalars-fresh' ELSE 'draft-scalars-legacy' END;
  actor record;
  owner_id uuid;
  payload jsonb;
  receipt text;
  saved_state jsonb;
  r record;
  sample jsonb;
  valid constant jsonb := '{
    "occurredAtUtc":"2030-01-08T12:00:00-06:00","occurredTimeZone":"America/Chicago",
    "channel":"other_direct","channelDetail":null,"reachCount":1,"interestLevel":0
  }';
BEGIN
  IF history='check' THEN
    SELECT h.owner_id,h.payload,h.receipt,h.business_state INTO STRICT owner_id,payload,receipt,saved_state
    FROM public.fixture_0210_draft_scalars h;
    IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0211_draft_sync_scalars'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0211 changed stored history'; END IF;
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'scalars-new',1,'draft.upsert.v1','a',id,0,payload);
    IF r.result_code IS DISTINCT FROM 'duplicate' OR r.server_cursor IS DISTINCT FROM receipt
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0211 changed receipt %',r; END IF;
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'scalars-edit',1,'draft.upsert.v1','a',id,1,
      payload || '{"channel":"video_call"}');
    IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0211 blocked unrelated edit %',r; END IF;
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'scalars-repair',1,'draft.upsert.v1','a',id,2,payload || valid);
    IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0211 blocked repair %',r; END IF;
    RETURN;
  END IF;

  SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context('https://synthetic-'||id||'.example.test','owner');
  owner_id := actor.app_user_id;
  payload := jsonb_build_object('draftId',id,'workspaceId',actor.workspace_id,'projectId',actor.project_id,
    'questionnaireVersionId',actor.questionnaire_version_id,'createdAtUtc','2030-01-09T18:00:00Z',
    'updatedAtUtc','2030-01-09T18:00:00Z','answers','[]'::jsonb,'targetLinks','[]'::jsonb);
  IF history='seed' THEN
    IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0210_draft_save_instants'
      THEN RAISE EXCEPTION '0211 wrong baseline'; END IF;
    payload := payload || '{"occurredAtUtc":"2030-01-08T18:00:00","occurredTimeZone":42,"reachCount":"3","interestLevel":5,"channelDetail":true}';
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'scalars-new',1,'draft.upsert.v1','a',id,0,payload);
    IF r.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
      SELECT 1 FROM app_data.change_feed WHERE cursor_token=r.server_cursor::uuid
        AND change_payload - ARRAY['serverRevision','sourceDeviceId'] = payload
    ) THEN RAISE EXCEPTION '0211 legacy setup %',r; END IF;
    INSERT INTO public.fixture_0210_draft_scalars VALUES (owner_id,payload,r.server_cursor,pg_temp.fixture_database_state());
    RETURN;
  END IF;

  saved_state := pg_temp.fixture_database_state();
  FOREACH sample IN ARRAY ARRAY[
    '{"occurredAtUtc":"2030-01-08T18:00:00"}'::jsonb, '{"occurredAtUtc":"infinity"}',
    '{"occurredTimeZone":42}', '{"occurredTimeZone":"\u3000"}', '{"channel":"unknown"}',
    '{"channelDetail":true}', '{"channelDetail":"\t"}', '{"sourceAttemptId":[]}',
    '{"reachCount":"3"}', '{"reachCount":0}', '{"reachCount":1.5}', '{"reachCount":9223372036854775808}',
    '{"interestLevel":false}', '{"interestLevel":-1}', '{"interestLevel":5}'
  ] LOOP
    BEGIN
      SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'scalars-new',1,'draft.upsert.v1','a',id,0,payload||valid||sample);
      RAISE EXCEPTION '0211 invalid draft scalar % returned %',sample,r;
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
  END LOOP;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0211 rejection left writes'; END IF;
  SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'scalars-new',1,'draft.upsert.v1','a',id,0,payload||valid);
  IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0211 rejected incomplete draft %',r; END IF;
  SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'scalars-stale',1,'draft.upsert.v1','b',id,0,
    payload||'{"interestLevel":5}');
  IF r.failure_code IS DISTINCT FROM 'draft_revision_conflict' THEN RAISE EXCEPTION '0211 changed stale conflict %',r; END IF;
  BEGIN
    PERFORM * FROM app_data.apply_draft_upsert_v3(owner_id,'scalars-clear',1,'draft.upsert.v1','a',id,1,payload||'{"reachCount":false}');
    RAISE EXCEPTION '0211 accepted invalid update';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;
  SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'scalars-clear',1,'draft.upsert.v1','a',id,1,
    payload||'{"channel":null,"interestLevel":4,"reachCount":null}');
  IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0211 blocked clearing optional fields %',r; END IF;
END
$fixture$;

\if :{?seed_0210_draft_scalars}
COMMIT;
\else
ROLLBACK;
\endif

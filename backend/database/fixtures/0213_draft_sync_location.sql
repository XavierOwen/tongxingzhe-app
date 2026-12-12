\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;

\if :{?seed_0212_draft_location}
SET LOCAL fixture.draft_location = 'seed';
CREATE TABLE public.fixture_0212_draft_location (
  owner_id uuid NOT NULL, payload jsonb NOT NULL, receipt text NOT NULL, business_state jsonb NOT NULL
);
\elif :{?check_0212_draft_location}
SET LOCAL fixture.draft_location = 'check';
\endif

DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.draft_location',true),'');
  id text := CASE WHEN history='' THEN 'draft-location-fresh' ELSE 'draft-location-legacy' END;
  actor record;
  owner_id uuid;
  payload jsonb;
  legacy_payload jsonb;
  receipt text;
  saved_state jsonb;
  r record;
  sample jsonb;
  source constant jsonb := '{"kind":"captured_coordinates","latitude":41.7897,"longitude":-87.5997,"accuracyMeters":8.5,"resolverContractVersion":"canonical-region-resolution:v1","regionTreeContentFingerprint":"b51b4f8d4a9a6b0c0dc12eff0c41459780ac34d8ee9b9f75919ea69b7fa89127"}';
  resolved constant jsonb := '{"kind":"resolved","placeName":"Synthetic place","smallestRegionId":"synthetic-region","regionTreeVersion":"synthetic-v1"}';
  pending constant jsonb := '{"kind":"pending_resolution","latitude":41.7897,"longitude":-87.5997,"accuracyMeters":8.5,"placeName":null,"smallestRegionId":null,"regionTreeVersion":null}';
  sample_number integer := 0;
BEGIN
  IF history='check' THEN
    SELECT h.owner_id,h.payload,h.receipt,h.business_state INTO STRICT owner_id,legacy_payload,receipt,saved_state
    FROM public.fixture_0212_draft_location h;
    IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0213_draft_sync_location'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0213 changed stored history'; END IF;
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'location-seed',1,'draft.upsert.v1','a',id,0,legacy_payload);
    IF r.result_code IS DISTINCT FROM 'duplicate' OR r.server_cursor IS DISTINCT FROM receipt
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0213 changed receipt %',r; END IF;
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'location-edit',1,'draft.upsert.v1','a',id,1,legacy_payload||'{"channel":"video_call"}');
    IF r.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
      SELECT 1 FROM app_data.change_feed WHERE cursor_token=r.server_cursor::uuid
        AND change_payload->'locationSource'=source AND NOT change_payload ? 'location'
    ) THEN RAISE EXCEPTION '0213 blocked unrelated edit %',r; END IF;
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'location-repair',1,'draft.upsert.v1','a',id,2,
      legacy_payload||jsonb_build_object('location',resolved,'locationSource',source));
    IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0213 blocked location repair %',r; END IF;
    RETURN;
  END IF;

  SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context('https://synthetic-'||id||'.example.test','owner');
  owner_id := actor.app_user_id;
  payload := jsonb_build_object('draftId',id,'workspaceId',actor.workspace_id,'projectId',actor.project_id,
    'questionnaireVersionId',actor.questionnaire_version_id,'createdAtUtc','2030-01-09T18:00:00Z',
    'updatedAtUtc','2030-01-09T18:00:00Z','answers','[]'::jsonb,'targetLinks','[]'::jsonb);

  IF history='seed' THEN
    IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0212_questionnaire_answer_array'
      THEN RAISE EXCEPTION '0213 wrong baseline'; END IF;
    legacy_payload := payload || jsonb_build_object('locationSource',source);
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'location-seed',1,'draft.upsert.v1','a',id,0,legacy_payload);
    IF r.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
      SELECT 1 FROM app_data.change_feed WHERE cursor_token=r.server_cursor::uuid
        AND change_payload - ARRAY['serverRevision','sourceDeviceId'] = legacy_payload
    ) THEN RAISE EXCEPTION '0213 legacy seed %',r; END IF;
    INSERT INTO public.fixture_0212_draft_location VALUES (owner_id,legacy_payload,r.server_cursor,pg_temp.fixture_database_state());
    RETURN;
  END IF;

  saved_state := pg_temp.fixture_database_state();
  BEGIN
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'location-invalid',1,'draft.upsert.v1','a',id,0,payload||jsonb_build_object('locationSource',source));
    RAISE EXCEPTION '0213 invalid draft location: missing location returned %',r;
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0213 invalid draft location wrote state'; END IF;
  FOREACH sample IN ARRAY ARRAY[
    '{"location":{"kind":"not_applicable","latitude":1}}'::jsonb,
    '{"location":{"kind":"pending_resolution","latitude":"north","longitude":0,"accuracyMeters":1}}',
    '{"location":{"kind":"resolved","placeName":42,"smallestRegionId":"r","regionTreeVersion":"v"}}',
    '{"location":{"kind":"resolved","smallestRegionId":"r","regionTreeVersion":"v"}}',
    jsonb_build_object('location',resolved,'locationSource',source||'{"kind":"other"}'),
    jsonb_build_object('location',resolved,'locationSource',source||'{"longitude":181}'),
    jsonb_build_object('location',resolved,'locationSource',source-'regionTreeContentFingerprint'),
    jsonb_build_object('location',pending||'{"accuracyMeters":-1}')
  ] LOOP
    BEGIN
      SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'location-invalid',1,'draft.upsert.v1','a',id,0,payload||sample);
      RAISE EXCEPTION '0213 invalid draft location: % returned %',sample,r;
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;
  END LOOP;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0213 rejected location wrote state'; END IF;
  FOREACH sample IN ARRAY ARRAY[
    jsonb_build_object('location','{"kind":"not_applicable"}'::jsonb),
    jsonb_build_object('location',pending),
    jsonb_build_object('location',resolved),
    jsonb_build_object('location',resolved,'locationSource',source),
    '{"location":null,"locationSource":null}'::jsonb
  ] LOOP
    sample_number := sample_number + 1;
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'location-valid-'||sample_number,1,'draft.upsert.v1','a',id,sample_number-1,payload||sample);
    IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0213 rejected valid draft location %',r; END IF;
  END LOOP;
END
$fixture$;

\if :{?seed_0212_draft_location}
COMMIT;
\else
ROLLBACK;
\endif

\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?seed_0209_draft_instants}
SET LOCAL fixture.draft_instants = 'seed';
CREATE TABLE public.fixture_0209_draft_instants (
  owner_id uuid NOT NULL, payload jsonb NOT NULL, receipt text NOT NULL, business_state jsonb NOT NULL
);
\elif :{?check_0209_draft_instants}
SET LOCAL fixture.draft_instants = 'check';
\endif

DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.draft_instants',true),'');
  id text := CASE WHEN history='' THEN 'draft-instants-fresh' ELSE 'draft-instants-legacy' END;
  actor record;
  owner_id uuid;
  payload jsonb;
  legacy_payload jsonb;
  r record;
  saved_state jsonb;
  receipt text;
  invalid_metadata jsonb;
  rejected boolean;
  fixed_time constant timestamptz := '2030-01-09 18:00:00+00';
BEGIN
  IF history='check' THEN
    SELECT h.owner_id,h.payload,h.receipt,h.business_state INTO STRICT owner_id,legacy_payload,receipt,saved_state
    FROM public.fixture_0209_draft_instants h;
    IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0210_draft_save_instants'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0210 changed stored history'; END IF;
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'draft-instants-create',1,
      'draft.upsert.v1','a',id,0,legacy_payload);
    IF r.result_code IS DISTINCT FROM 'duplicate' OR r.server_cursor IS DISTINCT FROM receipt
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0210 changed old receipt %',r; END IF;
    SET LOCAL TIME ZONE 'America/Chicago';
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'draft-instants-edit',1,
      'draft.upsert.v1','b',id,1,legacy_payload || '{"channel":"voice_call"}');
    IF r.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
      SELECT 1 FROM app_data.contact_drafts WHERE draft_id=id AND updated_at_utc=fixed_time
    ) THEN RAISE EXCEPTION '0210 shifted an unchanged legacy instant %',r; END IF;
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'draft-instants-explicit',1,
      'draft.upsert.v1','b',id,2,legacy_payload || '{"updatedAtUtc":"2030-01-09T13:00:00-06:00"}');
    IF r.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
      SELECT 1 FROM app_data.contact_drafts WHERE draft_id=id AND updated_at_utc=fixed_time+interval '1 hour'
    ) THEN RAISE EXCEPTION '0210 blocked repairing a legacy draft timestamp %',r; END IF;
    RETURN;
  END IF;

  IF history='seed' AND (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0209_draft_creation_time_immutable' THEN RAISE EXCEPTION '0210 wrong baseline'; END IF;
  SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context('https://synthetic-'||id||'.example.test','owner');
  owner_id := actor.app_user_id;
  payload := jsonb_build_object('draftId',id,'workspaceId',actor.workspace_id,'projectId',actor.project_id,
    'questionnaireVersionId',actor.questionnaire_version_id,'createdAtUtc','2030-01-09T10:00:00Z',
    'updatedAtUtc','2030-01-09T18:00:00Z','answers','[]'::jsonb,'targetLinks','[]'::jsonb);
  legacy_payload := payload || '{"updatedAtUtc":"2030-01-09T18:00:00"}';
  IF history='seed' THEN
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'draft-instants-create',1,'draft.upsert.v1','a',id,0,legacy_payload);
    IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0210 legacy setup %',r; END IF;
    INSERT INTO public.fixture_0209_draft_instants VALUES (owner_id,legacy_payload,r.server_cursor,pg_temp.fixture_database_state());
    RETURN;
  END IF;

  saved_state := pg_temp.fixture_database_state();
  FOREACH invalid_metadata IN ARRAY ARRAY['{"updatedAtUtc":"2030-01-09T18:00:00"}'::jsonb,
    '{"updatedAtUtc":"infinity"}'::jsonb,'{"createdAtUtc":"-infinity"}'::jsonb]
  LOOP
    rejected := false;
    BEGIN
      PERFORM * FROM app_data.apply_draft_upsert_v3(owner_id,'draft-instants-create',1,
        'draft.upsert.v1','a',id,0,payload || invalid_metadata);
    EXCEPTION WHEN invalid_parameter_value THEN rejected := true;
    END;
    IF NOT rejected THEN RAISE EXCEPTION '0210 accepted invalid draft save instant'; END IF;
  END LOOP;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0210 rejected saves left writes'; END IF;
  SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'draft-instants-create',1,'draft.upsert.v1','a',id,0,payload);
  IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0210 rejected explicit create %',r; END IF;
  SELECT * INTO STRICT r FROM app_data.apply_draft_delete(owner_id,'draft-instants-delete',1,'draft.delete.v1','a',id,1,
    jsonb_build_object('draftId',id,'workspaceId',actor.workspace_id,'projectId',actor.project_id));
  IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0210 could not stage delete %',r; END IF;
  SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'draft-instants-restore',1,'draft.upsert.v1','a',id,2,payload);
  IF r.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
    SELECT 1 FROM app_data.contact_drafts WHERE draft_id=id AND deleted_at_utc IS NULL AND updated_at_utc=fixed_time
  ) THEN RAISE EXCEPTION '0210 explicit restore did not use the supplied time %',r; END IF;
END
$fixture$;

\if :{?seed_0209_draft_instants}
COMMIT;
\else
ROLLBACK;
\endif

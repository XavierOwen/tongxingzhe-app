\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
\if :{?seed_0213_draft_source}
SET LOCAL fixture.draft_source = 'seed';
CREATE TABLE public.fixture_0213_draft_source (
  owner_id uuid NOT NULL, payload jsonb NOT NULL, receipt text NOT NULL, business_state jsonb NOT NULL
);
\elif :{?check_0213_draft_source}
SET LOCAL fixture.draft_source = 'check';
\endif

DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.draft_source',true),'');
  actor record;
  owner_id uuid;
  draft jsonb;
  linked jsonb;
  sample jsonb;
  receipt text;
  saved_state jsonb;
  new_version uuid := gen_random_uuid();
  r record;
BEGIN
  IF history='check' THEN
    SELECT h.owner_id,h.payload,h.receipt,h.business_state INTO STRICT owner_id,linked,receipt,saved_state
    FROM public.fixture_0213_draft_source h;
    IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0214_draft_source_identity'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0214 changed prior rows'; END IF;
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'source-upgrade',1,'draft.upsert.v1','d','upgraded',0,linked);
    IF r.result_code IS DISTINCT FROM 'duplicate' OR r.server_cursor IS DISTINCT FROM receipt
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0214 changed old receipt %',r; END IF;
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'source-edit',1,'draft.upsert.v1','d','upgraded',1,
      linked||'{"interestLevel":2}');
    IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0214 blocked unrelated edit %',r; END IF;
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'source-align',1,'draft.upsert.v1','d','upgraded',2,
      linked||'{"upgradedFromDraftId":"original"}');
    IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0214 blocked aligning the stored source %',r; END IF;
    RETURN;
  END IF;

  SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context('https://draft-source.example.test','owner-'||history);
  owner_id := actor.app_user_id;
  INSERT INTO app_data.questionnaire_versions (questionnaire_version_id,project_id,version_number,status,is_current)
    VALUES (new_version,actor.project_id,2,'published',false);
  draft := jsonb_build_object('draftId','original','workspaceId',actor.workspace_id,'projectId',actor.project_id,
    'questionnaireVersionId',actor.questionnaire_version_id,'createdAtUtc','2030-01-09T18:00:00Z',
    'updatedAtUtc','2030-01-09T18:00:00Z','sourceAttemptId','attempt-a','answers','[]'::jsonb);
  SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'original',1,'draft.upsert.v1','d','original',0,draft);
  IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0214 original draft %',r; END IF;
  linked := draft||jsonb_build_object('draftId','upgraded','questionnaireVersionId',new_version,'upgradedFromDraftId',' original ');

  IF history='seed' THEN
    IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0213_draft_sync_location'
      THEN RAISE EXCEPTION '0214 wrong baseline'; END IF;
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'source-upgrade',1,'draft.upsert.v1','d','upgraded',0,linked);
    IF r.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
      SELECT 1 FROM app_data.contact_drafts WHERE app_user_id=owner_id AND draft_id='upgraded'
        AND upgraded_from_draft_id='original' AND content->>'upgradedFromDraftId'=' original '
    ) THEN RAISE EXCEPTION '0214 legacy upgrade source %',r; END IF;
    INSERT INTO public.fixture_0213_draft_source VALUES (owner_id,linked,r.server_cursor,pg_temp.fixture_database_state());
    RETURN;
  END IF;

  saved_state := pg_temp.fixture_database_state();
  FOREACH sample IN ARRAY ARRAY[draft||'{"sourceAttemptId":"attempt-b"}',draft-'sourceAttemptId',draft||'{"sourceAttemptId":null}'] LOOP
    BEGIN
      SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'change-attempt',1,'draft.upsert.v1','d','original',1,sample);
      RAISE EXCEPTION '0214 changed draft attempt returned %',r;
    EXCEPTION WHEN check_violation THEN
      IF SQLERRM <> 'draft source attempt is immutable' THEN RAISE; END IF;
    END;
  END LOOP;
  BEGIN
    PERFORM * FROM app_data.apply_draft_upsert_v3(owner_id,'source-upgrade',1,'draft.upsert.v1','d','upgraded',0,linked);
    RAISE EXCEPTION '0214 accepted mismatched upgrade source';
  EXCEPTION WHEN check_violation THEN
    IF SQLERRM <> 'draft upgrade source must match its stored ID' THEN RAISE; END IF;
  END;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0214 rejection left writes'; END IF;
  SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'source-upgrade',1,'draft.upsert.v1','d','upgraded',0,
    linked||'{"upgradedFromDraftId":"original"}');
  IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0214 rejected a valid upgrade %',r; END IF;
  SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'no-source',1,'draft.upsert.v1','d','plain',0,
    (draft-'sourceAttemptId')||'{"draftId":"plain"}');
  IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0214 missing source %',r; END IF;
  SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'null-source',1,'draft.upsert.v1','d','plain',1,
    draft||'{"draftId":"plain","sourceAttemptId":null}');
  IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0214 null source %',r; END IF;
  BEGIN
    PERFORM * FROM app_data.apply_draft_upsert_v3(owner_id,'attach',1,'draft.upsert.v1','d','plain',2,draft||'{"draftId":"plain"}');
    RAISE EXCEPTION '0214 attached a source after creation';
  EXCEPTION WHEN check_violation THEN
    IF SQLERRM <> 'draft source attempt is immutable' THEN RAISE; END IF;
  END;
END
$fixture$;

\if :{?seed_0213_draft_source}
COMMIT;
\else
ROLLBACK;
\endif

\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;

\if :{?seed_0211_answer_array}
SET LOCAL fixture.answer_array = 'seed';
CREATE TABLE public.fixture_0211_answer_array (
  owner_id uuid NOT NULL, draft jsonb NOT NULL, correction jsonb NOT NULL,
  draft_cursor text NOT NULL, revision_cursor text NOT NULL, business_state jsonb NOT NULL
);
\elif :{?check_0211_answer_array}
SET LOCAL fixture.answer_array = 'check';
\endif

DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.answer_array',true),'');
  contact_key text := CASE WHEN history='' THEN 'array-contact-current' ELSE 'array-contact-legacy' END;
  owner_id uuid;
  actor record;
  draft jsonb;
  correction jsonb;
  contact jsonb;
  draft_cursor text;
  revision_cursor text;
  saved_state jsonb;
  r record;
  question_draft uuid;
  version_id uuid;
  expected constant text := 'invalid_answers:?';
BEGIN
  IF history='check' THEN
    SELECT h.owner_id,h.draft,h.correction,h.draft_cursor,h.revision_cursor,h.business_state
      INTO STRICT owner_id,draft,correction,draft_cursor,revision_cursor,saved_state
    FROM public.fixture_0211_answer_array h;
    IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0212_questionnaire_answer_array'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0212 changed stored rows'; END IF;
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v2(owner_id,'array-draft',1,'draft.upsert.v1','d','array-draft',0,draft);
    IF r.result_code IS DISTINCT FROM 'duplicate' OR r.server_cursor IS DISTINCT FROM draft_cursor THEN
      RAISE EXCEPTION '0212 changed historical draft receipt %',r;
    END IF;
    SELECT * INTO STRICT r FROM app_data.apply_contact_revise_v2(owner_id,'array-edit',1,'contact.revise.v1','d',contact_key,1,correction);
    IF r.result_code IS DISTINCT FROM 'duplicate' OR r.server_cursor IS DISTINCT FROM revision_cursor
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0212 changed old revision receipt %',r; END IF;
    RETURN;
  END IF;

  SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context('https://synthetic-'||contact_key||'.example.test','owner');
  owner_id := actor.app_user_id;
  SELECT (q.draft->>'draft_id')::uuid INTO STRICT question_draft FROM app_data.create_questionnaire_draft(
    owner_id,actor.workspace_id,actor.project_id,NULL) AS q;
  PERFORM * FROM app_data.update_questionnaire_draft(owner_id,actor.workspace_id,actor.project_id,question_draft,1,
    '[{"question_id":"consent","position":1,"prompt":"Consent?","type":"boolean","required":false,"allow_unknown":true,"allow_refused":true,"allow_not_applicable":true}]'::jsonb);
  SELECT (p.publication#>>'{summary,questionnaire_version_id}')::uuid INTO STRICT version_id
    FROM app_data.publish_questionnaire_draft(owner_id,actor.workspace_id,actor.project_id,question_draft,2,
      'array-publish','Optional response') AS p;
  draft := jsonb_build_object('workspaceId',actor.workspace_id,'projectId',actor.project_id,'questionnaireVersionId',version_id,
    'draftId','array-draft','createdAtUtc','2030-01-09T18:00:00Z','updatedAtUtc','2030-01-09T18:00:00Z');
  contact := jsonb_build_object('workspaceId',actor.workspace_id,'projectId',actor.project_id,'questionnaireVersionId',version_id,
    'contactId',contact_key,'occurredAtUtc','2030-01-09T18:00:00Z','occurredTimeZone','UTC','channel','voice_call',
    'location','{"kind":"not_applicable"}'::jsonb,'reachCount',1,'interestLevel',2,
    'answers','[{"questionId":"consent","state":"answered","type":"boolean","value":false}]'::jsonb);
  correction := (contact - 'answers') || '{"channel":"video_call","reason":"Correct channel"}';

  IF history='seed' THEN
    IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0211_draft_sync_scalars'
      THEN RAISE EXCEPTION '0212 wrong baseline'; END IF;
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v2(owner_id,'array-draft',1,'draft.upsert.v1','d','array-draft',0,draft);
    IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0212 draft seed %',r; END IF;
    draft_cursor := r.server_cursor;
  ELSE
    saved_state := pg_temp.fixture_database_state();
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'array-draft',1,'draft.upsert.v1','d','array-draft',0,draft);
    IF r.result_code IS DISTINCT FROM 'rejected' OR r.failure_code IS DISTINCT FROM expected THEN
      RAISE EXCEPTION '0212 missing answers on draft returned %',r;
    END IF;
    SELECT * INTO STRICT r FROM app_data.apply_contact_submit_v3(owner_id,'array-submit',1,'contact.submit.v1','d',contact_key,0,contact-'answers');
    IF r.result_code IS DISTINCT FROM 'rejected' OR r.failure_code IS DISTINCT FROM expected
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0212 missing submit answers %',r; END IF;
    SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(owner_id,'array-draft',1,'draft.upsert.v1','d','array-draft',0,draft||'{"answers":[]}');
    IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0212 rejected empty draft array %',r; END IF;
  END IF;
  SELECT * INTO STRICT r FROM app_data.apply_contact_submit_v3(owner_id,'array-submit',1,'contact.submit.v1','d',contact_key,0,contact);
  IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0212 failed to stage contact %',r; END IF;
  saved_state := pg_temp.fixture_database_state();
  SELECT * INTO STRICT r FROM app_data.apply_contact_revise_v2(owner_id,'array-edit',1,'contact.revise.v1','d',contact_key,1,correction);
  IF history='seed' THEN
    IF r.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
      SELECT 1 FROM app_data.contact_revisions WHERE contact_id=contact_key AND revision_number=2 AND snapshot->'answers'='[]'::jsonb
    ) THEN RAISE EXCEPTION '0212 legacy correction %',r; END IF;
    INSERT INTO public.fixture_0211_answer_array VALUES (owner_id,draft,correction,draft_cursor,r.server_cursor,pg_temp.fixture_database_state());
    RETURN;
  END IF;
  IF r.result_code IS DISTINCT FROM 'rejected' OR r.failure_code IS DISTINCT FROM expected
    OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0212 missing correction answers %',r; END IF;
  SELECT * INTO STRICT r FROM app_data.apply_contact_revise_v2(owner_id,'array-edit',1,'contact.revise.v1','d',contact_key,1,
    correction||'{"answers":[]}');
  IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0212 rejected explicit clear %',r; END IF;
END
$fixture$;

\if :{?seed_0211_answer_array}
COMMIT;
\else
ROLLBACK;
\endif

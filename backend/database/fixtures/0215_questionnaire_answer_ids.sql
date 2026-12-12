\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
\if :{?seed_0214_answer_ids}
SET LOCAL fixture.answer_ids = 'seed';
CREATE TABLE public.fixture_0214_answer_ids (
  owner_id uuid, writer text, command_type text, item_id text, base_revision integer, payload jsonb, receipt text
);
CREATE TABLE public.fixture_0214_answer_ids_state (saved jsonb NOT NULL);
\elif :{?check_0214_answer_ids}
SET LOCAL fixture.answer_ids = 'check';
\endif

DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.answer_ids',true),'');
  actor record;
  item record;
  question_draft uuid;
  version_id uuid;
  common jsonb;
  contact jsonb;
  draft jsonb;
  key_value text := CASE WHEN history='' THEN 'question-id-new' ELSE 'question-id-old' END;
  command_payload jsonb;
  saved_state jsonb;
  result record;
  call_sql text;
  answer constant jsonb := '[{"questionId":"7","state":"answered","type":"boolean","value":false}]';
BEGIN
  IF history='check' THEN
    SELECT saved INTO STRICT saved_state FROM public.fixture_0214_answer_ids_state;
    IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0215_questionnaire_answer_ids'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0215 changed history'; END IF;
    FOR item IN SELECT * FROM public.fixture_0214_answer_ids LOOP
      EXECUTE format('SELECT * FROM app_data.%I($1,$2,1,$3,''d'',$4,$5,$6)',item.writer)
        INTO STRICT result USING item.owner_id,item.writer,item.command_type,item.item_id,item.base_revision,item.payload;
      IF result.result_code IS DISTINCT FROM 'duplicate' OR result.server_cursor IS DISTINCT FROM item.receipt
        THEN RAISE EXCEPTION '0215 changed legacy receipt through %: %',item.writer,result; END IF;
    END LOOP;
    IF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0215 replay changed rows'; END IF;
    RETURN;
  END IF;
  IF history='seed' AND (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0214_draft_source_identity'
    THEN RAISE EXCEPTION '0215 wrong baseline'; END IF;

  SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context('https://synthetic-'||key_value||'.example.test','owner');
  SELECT (q.draft->>'draft_id')::uuid INTO STRICT question_draft FROM app_data.create_questionnaire_draft(
    actor.app_user_id,actor.workspace_id,actor.project_id,NULL) AS q;
  PERFORM * FROM app_data.update_questionnaire_draft(actor.app_user_id,actor.workspace_id,actor.project_id,question_draft,1,
    '[{"question_id":"7","position":1,"prompt":"Optional?","type":"boolean","required":false,
       "allow_unknown":true,"allow_refused":true,"allow_not_applicable":true}]'::jsonb);
  SELECT (p.publication#>>'{summary,questionnaire_version_id}')::uuid INTO STRICT version_id
    FROM app_data.publish_questionnaire_draft(actor.app_user_id,actor.workspace_id,actor.project_id,question_draft,2,
      'id-publish','Match answer IDs') AS p;
  common := jsonb_build_object('workspaceId',actor.workspace_id,'projectId',actor.project_id,'questionnaireVersionId',version_id);
  contact := common||jsonb_build_object('contactId',key_value,'occurredAtUtc','2030-01-09T18:00:00Z','occurredTimeZone','UTC',
    'channel','voice_call','location','{"kind":"not_applicable"}'::jsonb,'reachCount',1,'interestLevel',2);
  draft := common||jsonb_build_object('draftId',key_value,'createdAtUtc','2030-01-09T18:00:00Z','updatedAtUtc','2030-01-09T18:00:00Z');
  FOR item IN SELECT * FROM (VALUES
    (1,'apply_contact_submit_v2','contact.submit.v1',0,contact,'" 7 "'::jsonb),
    (2,'apply_contact_revise_v2','contact.revise.v1',1,contact||'{"channel":"video_call","reason":"Fix channel"}','7'::jsonb),
    (3,'apply_draft_upsert_v2','draft.upsert.v1',0,draft,'7'::jsonb)
  ) AS examples(step,writer,command_type,base_revision,payload,bad_id) ORDER BY step LOOP
    command_payload := item.payload||jsonb_build_object('answers',jsonb_set(answer,'{0,questionId}',item.bad_id));
    call_sql := format('SELECT * FROM app_data.%I($1,$2,1,$3,''d'',$4,$5,$6)',item.writer);
    saved_state := pg_temp.fixture_database_state();
    EXECUTE call_sql INTO STRICT result USING actor.app_user_id,item.writer,item.command_type,key_value,item.base_revision,command_payload;
    IF history='seed' THEN
      IF result.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0215 seed % %',item.writer,result; END IF;
      INSERT INTO public.fixture_0214_answer_ids VALUES (
        actor.app_user_id,item.writer,item.command_type,key_value,item.base_revision,command_payload,result.server_cursor);
      CONTINUE;
    END IF;
    IF result.result_code IS DISTINCT FROM 'rejected' OR result.failure_code IS DISTINCT FROM 'invalid_question_id:?'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN
      RAISE EXCEPTION '0215 invalid question ID through % returned %',item.writer,result;
    END IF;
    EXECUTE call_sql INTO STRICT result USING actor.app_user_id,item.writer,item.command_type,key_value,item.base_revision,
      item.payload||jsonb_build_object('answers',answer);
    IF result.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0215 rejected exact ID % %',item.writer,result; END IF;
  END LOOP;
  IF history='seed' THEN
    IF NOT EXISTS (SELECT 1 FROM app_data.contact_answers WHERE contact_id=key_value AND revision_number=1 AND question_id=' 7 ')
      THEN RAISE EXCEPTION '0215 legacy padded ID did not reach storage'; END IF;
    INSERT INTO public.fixture_0214_answer_ids_state VALUES (pg_temp.fixture_database_state());
  END IF;
END
$fixture$;

\if :{?seed_0214_answer_ids}
COMMIT;
\else
ROLLBACK;
\endif

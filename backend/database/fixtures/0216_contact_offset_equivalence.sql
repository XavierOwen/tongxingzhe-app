\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'Asia/Tokyo';
\if :{?seed_0215_contact_offset}
SET LOCAL fixture.contact_offset = 'seed';
CREATE TABLE public.fixture_0215_contact_offset (owner_id uuid, proposal jsonb, saved jsonb);
\elif :{?check_0215_contact_offset}
SET LOCAL fixture.contact_offset = 'check';
\endif

DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.contact_offset',true),'');
  id text := CASE WHEN history='' THEN 'offset-current' ELSE 'offset-old' END;
  actor record;
  owner_id uuid;
  base jsonb;
  proposed jsonb;
  saved_state jsonb;
  r record;
BEGIN
  IF history='check' THEN
    SELECT h.owner_id,h.proposal,h.saved INTO STRICT owner_id,proposed,saved_state FROM public.fixture_0215_contact_offset h;
    IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0216_contact_offset_equivalence'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0216 changed stored history'; END IF;
    SELECT * INTO STRICT r FROM app_data.apply_contact_revise_v3(owner_id,'offset-b',1,'contact.revise.v1','b',id,1,proposed);
    IF r.result_code IS DISTINCT FROM 'conflict' OR r.failure_code IS DISTINCT FROM 'contact_revision_conflict'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0216 changed conflict replay %',r; END IF;
    RETURN;
  END IF;
  IF history='seed' AND (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0215_questionnaire_answer_ids' THEN RAISE EXCEPTION '0216 wrong baseline'; END IF;
  SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context('https://synthetic-'||id||'.example.test','owner');
  owner_id := actor.app_user_id;
  base := jsonb_build_object('contactId',id,'workspaceId',actor.workspace_id,'projectId',actor.project_id,
    'questionnaireVersionId',actor.questionnaire_version_id,'occurredAtUtc','2030-01-08T18:00:00.123456Z',
    'occurredTimeZone','America/Chicago','channel','voice_call','location','{"kind":"not_applicable"}'::jsonb,
    'reachCount',1,'interestLevel',2,'answers','[]'::jsonb);
  SELECT * INTO STRICT r FROM app_data.apply_contact_submit_v3(owner_id,'offset-base',1,'contact.submit.v1','a',id,0,base);
  IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0216 submit %',r; END IF;
  SELECT * INTO STRICT r FROM app_data.apply_contact_revise_v3(owner_id,'offset-a',1,'contact.revise.v1','a',id,1,
    base||'{"occurredAtUtc":"2030-01-08T13:00:00.123456-06:00","reason":"Correct time"}');
  IF r.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0216 first edit %',r; END IF;
  proposed := base||'{"occurredAtUtc":"2030-01-09T03:00:00.1234560+09:00","interestLevel":4,"reason":"Correct interest"}';
  SELECT * INTO STRICT r FROM app_data.apply_contact_revise_v3(owner_id,'offset-b',1,'contact.revise.v1','b',id,1,proposed);
  IF history='seed' THEN
    IF r.result_code IS DISTINCT FROM 'conflict' OR NOT EXISTS (
      SELECT 1 FROM app_data.contact_revision_conflicts WHERE contact_id=id AND conflicting_fields=ARRAY['occurredAt']
    ) THEN RAISE EXCEPTION '0216 unexpected prior result %',r; END IF;
    INSERT INTO public.fixture_0215_contact_offset VALUES (owner_id,proposed,pg_temp.fixture_database_state());
    RETURN;
  END IF;
  IF r.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
    SELECT 1 FROM app_data.contact_revisions WHERE contact_id=id AND revision_number=3
      AND snapshot->>'occurredAtUtc'='2030-01-08T13:00:00.123456-06:00' AND snapshot->'interestLevel'='4'::jsonb
  ) THEN RAISE EXCEPTION '0216 equivalent offset lost independent correction %',r; END IF;
  IF app_data.contact_revision_changed_fields(base,base||'{"occurredAtUtc":"2030-01-08T12:00:00.123456-0600"}')
      IS DISTINCT FROM ARRAY[]::text[]
    OR app_data.contact_revision_changed_fields(base,base||'{"occurredAtUtc":"2030-01-08T12:00:00.1234561-06:00"}')
      IS DISTINCT FROM ARRAY['occurredAt']
    OR app_data.contact_revision_changed_fields(base,base||'{"occurredTimeZone":"UTC"}') IS DISTINCT FROM ARRAY['occurredAt']
    OR app_data.contact_revision_changed_fields(base,base||'{"occurredAtUtc":"2030-01-08T18:00:00.123456"}')
      IS DISTINCT FROM ARRAY['occurredAt']
  THEN RAISE EXCEPTION '0216 offset, precision, time zone or legacy distinction lost'; END IF;
END
$fixture$;

\if :{?seed_0215_contact_offset}
COMMIT;
\else
ROLLBACK;
\endif

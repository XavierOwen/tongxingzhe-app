\set ON_ERROR_STOP on
\ir shared/database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?seed_0200_link_history}
SET LOCAL fixture.link_history = 'seed';
CREATE TABLE public.fixture_0200_link_history (
  owner_id uuid NOT NULL, submitted jsonb NOT NULL, original_cursor text NOT NULL, business_state jsonb NOT NULL
);
\elif :{?check_0200_link_history}
SET LOCAL fixture.link_history = 'check';
\endif

DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.link_history', true), '');
  actor record;
  actor_id uuid;
  target_key text;
  link jsonb;
  original jsonb;
  payload jsonb;
  draft jsonb;
  original_cursor text;
  saved_state jsonb;
  sample record;
  result_row record;
  conflict_key uuid;
BEGIN
  IF history = 'check' THEN
    SELECT h.owner_id, h.submitted, h.original_cursor, h.business_state
      INTO STRICT actor_id, original, original_cursor, saved_state FROM public.fixture_0200_link_history h;
    IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0201_contact_target_link_typed_fields'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN
      RAISE EXCEPTION '0201 changed historical rows or receipts';
    END IF;
  ELSE
    IF history = 'seed' AND (SELECT max(version) FROM app_migrations.schema_migrations)
      IS DISTINCT FROM '0200_contact_target_uuid_equivalence' THEN
      RAISE EXCEPTION 'link history requires the 0200 baseline';
    END IF;
    SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context(
      'https://synthetic-link-validation-0201.example.test', 'owner'
    );
    actor_id := actor.app_user_id;
    SELECT created.target->>'target_id' INTO STRICT target_key FROM app_data.create_promotion_target(
      actor_id, actor.workspace_id, actor.project_id, 'person', 'Synthetic', NULL, NULL, 'typed-link-target'
    ) AS created;
    original := jsonb_build_object(
      'contactId', 'typed-link-legacy', 'workspaceId', actor.workspace_id, 'projectId', actor.project_id,
      'questionnaireVersionId', actor.questionnaire_version_id,
      'occurredAtUtc', '2030-01-08T18:00:00Z', 'occurredTimeZone', 'UTC', 'channel', 'video_call',
      'location', jsonb_build_object('kind', 'not_applicable'), 'reachCount', 1, 'interestLevel', 2, 'answers', '[]'::jsonb,
      'targetLinks', jsonb_build_array(jsonb_build_object('targetId', target_key, 'followUpConsent', 'unknown',
        'institutionRepresentativeConfirmed', false, 'confirmStageZero', true, 'responseLevel', '3'))
    );
  END IF;
  IF history <> '' THEN
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_submit_v3(
      actor_id, 'typed-link-old', 1, 'contact.submit.v1', 'device', 'typed-link-legacy', 0, original
    );
    IF history = 'seed' THEN
      IF result_row.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
        SELECT 1 FROM app_data.contact_target_links WHERE contact_id = 'typed-link-legacy' AND response_level = 3
      ) THEN RAISE EXCEPTION '0200 legacy link seed failed'; END IF;
      INSERT INTO public.fixture_0200_link_history VALUES (
        actor_id, original, result_row.server_cursor, pg_temp.fixture_database_state()
      );
      RETURN;
    END IF;
    IF result_row.result_code IS DISTINCT FROM 'duplicate' OR result_row.server_cursor IS DISTINCT FROM original_cursor
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0201 lost receipt replay'; END IF;
  END IF;

  link := (original#>'{targetLinks,0}') || '{"targetType":"person","responseLevel":0}';
  draft := jsonb_build_object('draftId', 'typed-link-draft', 'workspaceId', original->'workspaceId',
    'projectId', original->'projectId', 'questionnaireVersionId', original->'questionnaireVersionId',
    'createdAtUtc', '2030-01-08T18:00:00Z', 'updatedAtUtc', '2030-01-08T18:05:00Z', 'answers', '[]'::jsonb);
  saved_state := pg_temp.fixture_database_state();
  FOR sample IN SELECT * FROM (VALUES
    (link || '{"displayName":"Synthetic Name","email":"synthetic@example.test"}', 'invalid_target_link'),
    (link || '{"profile":{"extra":true}}', 'invalid_target_link'),
    (link || '{"mergeGenerationId":{"extra":true}}', 'invalid_target_link'),
    (link - 'targetType', 'invalid_target_link'),
    (link || '{"targetType":null}', 'invalid_target_link'),
    (link || '{"targetType":"institution"}', 'target_type_mismatch'),
    (link - 'followUpConsent', 'invalid_target_link'),
    (link || '{"followUpConsent":null}', 'invalid_target_link'),
    (link - 'institutionRepresentativeConfirmed', 'invalid_target_link'),
    (link || '{"institutionRepresentativeConfirmed":null}', 'invalid_target_link'),
    (link - 'confirmStageZero', 'invalid_target_link'),
    (link || '{"confirmStageZero":null}', 'invalid_target_link'),
    (link || '{"responseLevel":"3"}', 'invalid_target_response_level'),
    (link || '{"responseLevel":5}', 'invalid_target_response_level')
  ) AS cases(bad_link, expected) LOOP
    payload := original || jsonb_build_object('contactId', 'typed-link-new', 'targetLinks', jsonb_build_array(sample.bad_link));
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_submit_v3(
      actor_id, 'typed-link-submit', 1, 'contact.submit.v1', 'device', 'typed-link-new', 0, payload
    );
    IF result_row.result_code IS DISTINCT FROM 'rejected' OR result_row.failure_code IS DISTINCT FROM sample.expected
      OR result_row.server_cursor IS NOT NULL THEN RAISE EXCEPTION '0201 invalid submit outcome: %', result_row; END IF;
    SELECT * INTO STRICT result_row FROM app_data.apply_draft_upsert_v3(
      actor_id, 'typed-link-draft', 1, 'draft.upsert.v1', 'device', 'typed-link-draft', 0,
      draft || jsonb_build_object('targetLinks', jsonb_build_array(sample.bad_link))
    );
    IF result_row.result_code IS DISTINCT FROM 'rejected' OR result_row.failure_code IS DISTINCT FROM sample.expected
      OR result_row.server_cursor IS NOT NULL THEN RAISE EXCEPTION '0201 invalid draft outcome: %', result_row; END IF;
  END LOOP;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0201 failed writes left rows'; END IF;
  payload := original || jsonb_build_object('contactId', 'typed-link-new', 'targetLinks', jsonb_build_array(link));
  SELECT * INTO STRICT result_row FROM app_data.apply_contact_submit_v3(
    actor_id, 'typed-link-submit', 1, 'contact.submit.v1', 'device', 'typed-link-new', 0, payload
  );
  IF result_row.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
    SELECT 1 FROM app_data.contact_target_links WHERE contact_id = 'typed-link-new' AND response_level = 0
  ) THEN RAISE EXCEPTION '0201 lost valid zero'; END IF;
  SELECT * INTO STRICT result_row FROM app_data.apply_draft_upsert_v3(
    actor_id, 'typed-link-draft', 1, 'draft.upsert.v1', 'device', 'typed-link-draft', 0,
    draft || jsonb_build_object('targetLinks', jsonb_build_array(link - 'responseLevel'))
  );
  IF result_row.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0201 draft: %', result_row; END IF;
  saved_state := pg_temp.fixture_database_state();
  SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
    actor_id, 'typed-link-first', 1, 'contact.revise.v1', 'a', 'typed-link-new', 1,
    (payload #- '{targetLinks,0,followUpConsent}') || '{"reason":"Correct reach","reachCount":2}'
  );
  IF result_row.result_code IS DISTINCT FROM 'rejected' OR result_row.failure_code IS DISTINCT FROM 'invalid_target_link'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0201 invalid correction'; END IF;
  SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
    actor_id, 'typed-link-first', 1, 'contact.revise.v1', 'a', 'typed-link-new', 1,
    payload || '{"reason":"Correct reach","reachCount":2}'
  );
  IF result_row.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0201 valid correction failed'; END IF;
  SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
    actor_id, 'typed-link-second', 1, 'contact.revise.v1', 'b', 'typed-link-new', 1,
    payload || '{"reason":"Correct reach","reachCount":3}'
  );
  IF result_row.result_code IS DISTINCT FROM 'conflict' THEN RAISE EXCEPTION '0201 conflict setup failed'; END IF;
  SELECT conflict_id INTO STRICT conflict_key FROM app_data.contact_revision_conflicts WHERE command_id = 'typed-link-second';
  payload := payload || jsonb_build_object('conflictId', conflict_key, 'reason', 'Resolve reach', 'reachCount', 3);
  saved_state := pg_temp.fixture_database_state();
  SELECT * INTO STRICT result_row FROM app_data.apply_contact_conflict_resolution_v3(
    actor_id, 'typed-link-resolve', 1, 'contact.resolve.v1', 'b', 'typed-link-new', 2,
    jsonb_set(payload, '{targetLinks,0,responseLevel}', '"0"')
  );
  IF result_row.result_code IS DISTINCT FROM 'rejected'
    OR result_row.failure_code IS DISTINCT FROM 'invalid_target_response_level'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0201 invalid resolution'; END IF;
  SELECT * INTO STRICT result_row FROM app_data.apply_contact_conflict_resolution_v3(
    actor_id, 'typed-link-resolve', 1, 'contact.resolve.v1', 'b', 'typed-link-new', 2,
    jsonb_set(payload, '{targetLinks,0,responseLevel}', 'null')
  );
  IF result_row.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0201 valid resolution: %', result_row; END IF;
END
$fixture$;

\if :{?seed_0200_link_history}
COMMIT;
\else
ROLLBACK;
\endif

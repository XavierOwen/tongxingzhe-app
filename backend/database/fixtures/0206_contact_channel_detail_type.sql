\set ON_ERROR_STOP on
\ir shared/database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?seed_0205_detail_type}
SET LOCAL fixture.channel_detail_type = 'seed';
CREATE TABLE public.fixture_0205_channel_detail_type (
  actor_id uuid NOT NULL, contact_payload jsonb NOT NULL, attempt_payload jsonb NOT NULL,
  submit_cursor text NOT NULL, attempt_cursor text NOT NULL, business_state jsonb NOT NULL
);
\elif :{?check_0205_detail_type}
SET LOCAL fixture.channel_detail_type = 'check';
\endif

DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.channel_detail_type', true), '');
  id_prefix text := CASE WHEN history = 'seed' THEN 'channel-detail-type-legacy'
    WHEN history = 'check' THEN 'channel-detail-type-check' ELSE 'channel-detail-type-fresh' END;
  actor record;
  owner_id uuid;
  contact_payload jsonb;
  attempt_payload jsonb;
  correction_payload jsonb;
  void_payload jsonb;
  answer record;
  submit_cursor text;
  attempt_cursor text;
  saved_state jsonb;
  actual_message text;
  bad_detail jsonb;
  example jsonb;
  expected_type constant jsonb := '{"source":"legacy"}';
  expected_message constant text := 'contact channel detail must be text';
BEGIN
  IF history = 'check' THEN
    SELECT h.actor_id, h.contact_payload, h.attempt_payload, h.submit_cursor, h.attempt_cursor, h.business_state
    INTO STRICT owner_id, contact_payload, attempt_payload, submit_cursor, attempt_cursor, saved_state
    FROM public.fixture_0205_channel_detail_type h;
    IF (SELECT max(version) FROM app_migrations.schema_migrations)
        IS DISTINCT FROM '0206_contact_channel_detail_type'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN
      RAISE EXCEPTION '0206 changed historical channel detail data or receipts';
    END IF;
    SELECT * INTO STRICT answer FROM app_data.apply_contact_submit_v3(
      owner_id, 'detail-type-legacy-submit', 1, 'contact.submit.v1', 'detail-device',
      contact_payload->>'contactId', 0, contact_payload
    );
    IF answer.result_code IS DISTINCT FROM 'duplicate' OR answer.server_cursor IS DISTINCT FROM submit_cursor THEN
      RAISE EXCEPTION '0206 changed historical contact replay: %', answer;
    END IF;
    SELECT * INTO STRICT answer FROM app_data.apply_contact_attempt_submit(
      owner_id, 'detail-type-legacy-attempt', 1, 'contact.attempt.submit.v1', 'detail-device',
      attempt_payload->>'attemptId', 0, attempt_payload
    );
    IF answer.result_code IS DISTINCT FROM 'duplicate' OR answer.server_cursor IS DISTINCT FROM attempt_cursor
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN
      RAISE EXCEPTION '0206 changed historical attempt replay or wrote rows: %', answer;
    END IF;
  ELSE
    IF history = 'seed' AND (SELECT max(version) FROM app_migrations.schema_migrations)
      IS DISTINCT FROM '0205_contact_revision_reason_type' THEN
      RAISE EXCEPTION 'channel detail history requires the 0205 baseline';
    END IF;
    SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context(
      'https://synthetic-' || id_prefix || '.example.test', 'owner'
    );
    owner_id := actor.app_user_id;
    contact_payload := jsonb_build_object(
      'contactId', id_prefix || '-contact', 'workspaceId', actor.workspace_id,
      'projectId', actor.project_id, 'questionnaireVersionId', actor.questionnaire_version_id,
      'occurredAtUtc', '2030-04-01T18:00:00Z', 'occurredTimeZone', 'UTC', 'channel', 'other_direct',
      'channelDetail', expected_type, 'location', jsonb_build_object('kind', 'not_applicable'),
      'reachCount', 1, 'interestLevel', 2, 'answers', '[]'::jsonb, 'targetLinks', '[]'::jsonb
    );
    attempt_payload := jsonb_build_object(
      'attemptId', id_prefix || '-attempt', 'workspaceId', actor.workspace_id, 'projectId', actor.project_id,
      'occurredAtUtc', '2030-04-01T18:00:00Z', 'occurredTimeZone', 'UTC', 'channel', 'other_direct',
      'channelDetail', expected_type
    );
    IF history = 'seed' THEN
      SELECT * INTO STRICT answer FROM app_data.apply_contact_submit_v3(
        owner_id, 'detail-type-legacy-submit', 1, 'contact.submit.v1', 'detail-device',
        contact_payload->>'contactId', 0, contact_payload
      );
      IF answer.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0205 legacy submit failed: %', answer; END IF;
      submit_cursor := answer.server_cursor;
      SELECT * INTO STRICT answer FROM app_data.apply_contact_attempt_submit(
        owner_id, 'detail-type-legacy-attempt', 1, 'contact.attempt.submit.v1', 'detail-device',
        attempt_payload->>'attemptId', 0, attempt_payload
      );
      IF answer.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0205 legacy attempt failed: %', answer; END IF;
      INSERT INTO public.fixture_0205_channel_detail_type VALUES (
        owner_id, contact_payload, attempt_payload, submit_cursor, answer.server_cursor,
        pg_temp.fixture_database_state()
      );
      RETURN;
    END IF;
  END IF;

  IF history = 'check' THEN
    correction_payload := contact_payload || jsonb_build_object('reason', 'Unrelated legacy edit', 'reachCount', 2);
    SELECT * INTO STRICT answer FROM app_data.apply_contact_revise_v3(
      owner_id, id_prefix || '-legacy-edit', 1, 'contact.revise.v1', 'detail-device',
      contact_payload->>'contactId', 1, correction_payload
    );
    IF answer.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
      SELECT 1 FROM app_data.contacts c JOIN app_data.contact_revisions r USING (contact_id)
      WHERE c.contact_id = contact_payload->>'contactId' AND c.current_revision = 2 AND c.reach_count = 2
        AND c.channel_detail = contact_payload->>'channelDetail'
        AND r.revision_number = 2 AND r.snapshot->'channelDetail' = contact_payload->'channelDetail'
    ) THEN RAISE EXCEPTION '0206 blocked unrelated edit of legacy non-text detail: %', answer; END IF;
    SELECT * INTO STRICT answer FROM app_data.apply_contact_revise_v3(
      owner_id, id_prefix || '-legacy-repair', 1, 'contact.revise.v1', 'detail-device',
      contact_payload->>'contactId', 2,
      correction_payload || jsonb_build_object('reason', 'Repair detail', 'channel', 'other_direct', 'channelDetail', 'Community event')
    );
    IF answer.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
      SELECT 1 FROM app_data.contacts c JOIN app_data.contact_revisions r USING (contact_id)
      WHERE c.contact_id = contact_payload->>'contactId' AND c.current_revision = 3
        AND c.channel_detail = 'Community event' AND r.revision_number = 3
        AND r.snapshot->'channelDetail' = '"Community event"'::jsonb
    ) THEN RAISE EXCEPTION '0206 rejected conversion of legacy detail to text: %', answer; END IF;
    void_payload := jsonb_build_object(
      'contactId', contact_payload->'contactId', 'workspaceId', contact_payload->'workspaceId',
      'projectId', contact_payload->'projectId', 'reason', 'Legacy contact withdrawn'
    );
    SELECT * INTO STRICT answer FROM app_data.apply_contact_void_v3(
      owner_id, id_prefix || '-legacy-void', 1, 'contact.void.v1', 'detail-device',
      contact_payload->>'contactId', 3, void_payload
    );
    IF answer.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
      SELECT 1 FROM app_data.contacts c JOIN app_data.contact_revisions r USING (contact_id)
      WHERE c.contact_id = contact_payload->>'contactId' AND c.lifecycle_status = 'voided'
        AND c.channel_detail = 'Community event'
        AND r.revision_number = 4 AND r.snapshot->'channelDetail' = '"Community event"'::jsonb
    ) OR NOT EXISTS (
      SELECT 1 FROM app_data.contact_attempts a
      WHERE a.attempt_id = attempt_payload->>'attemptId'
        AND a.channel_detail = attempt_payload->>'channelDetail'
    ) THEN RAISE EXCEPTION '0206 did not preserve legacy detail through void: %', answer; END IF;
  END IF;

  -- Use a fresh contact for current writes, including during historical upgrade checks.
  contact_payload := (contact_payload - 'channelDetail') ||
    jsonb_build_object('contactId', id_prefix || '-current', 'channel', 'voice_call');
  SELECT * INTO STRICT answer FROM app_data.apply_contact_submit_v3(
    owner_id, id_prefix || '-base-submit', 1, 'contact.submit.v1', 'detail-device',
    contact_payload->>'contactId', 0, contact_payload
  );
  IF answer.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0206 base contact failed: %', answer; END IF;
  correction_payload := contact_payload || jsonb_build_object('reason', 'Correct detail', 'reachCount', 2);
  SELECT * INTO STRICT answer FROM app_data.apply_contact_revise_v3(
    owner_id, id_prefix || '-base-edit', 1, 'contact.revise.v1', 'detail-device',
    contact_payload->>'contactId', 1, correction_payload
  );
  IF answer.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0206 base correction failed: %', answer; END IF;
  attempt_payload := jsonb_build_object(
    'attemptId', id_prefix || '-valid-attempt', 'workspaceId', contact_payload->'workspaceId',
    'projectId', contact_payload->'projectId',
    'occurredAtUtc', '2030-04-01T18:00:00Z', 'occurredTimeZone', 'UTC', 'channel', 'voice_call'
  );
  SELECT * INTO STRICT answer FROM app_data.apply_contact_attempt_submit(
    owner_id, id_prefix || '-base-attempt', 1, 'contact.attempt.submit.v1', 'detail-device',
    attempt_payload->>'attemptId', 0, attempt_payload
  );
  IF answer.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0206 base attempt failed: %', answer; END IF;

  saved_state := pg_temp.fixture_database_state();
  FOREACH bad_detail IN ARRAY ARRAY['{"x":1}'::jsonb, '[1]'::jsonb, 'true'::jsonb, '12'::jsonb] LOOP
    actual_message := NULL;
    BEGIN
      PERFORM * FROM app_data.apply_contact_submit_v3(
        owner_id, id_prefix || '-bad-submit', 1, 'contact.submit.v1', 'detail-device',
        id_prefix || '-bad-contact', 0,
        contact_payload || jsonb_build_object('contactId', id_prefix || '-bad-contact', 'channel', 'other_direct', 'channelDetail', bad_detail)
      );
    EXCEPTION WHEN invalid_parameter_value THEN GET STACKED DIAGNOSTICS actual_message = MESSAGE_TEXT;
    END;
    IF actual_message IS DISTINCT FROM expected_message THEN
      RAISE EXCEPTION '0206 accepted non-text detail on submit';
    END IF;
    actual_message := NULL;
    BEGIN
      PERFORM * FROM app_data.apply_contact_attempt_submit(
        owner_id, id_prefix || '-bad-attempt', 1, 'contact.attempt.submit.v1', 'detail-device',
        id_prefix || '-bad-attempt', 0,
        jsonb_build_object('attemptId', id_prefix || '-bad-attempt', 'workspaceId', contact_payload->'workspaceId',
          'projectId', contact_payload->'projectId', 'occurredAtUtc', '2030-04-01T18:00:00Z', 'occurredTimeZone', 'UTC',
          'channel', 'other_direct', 'channelDetail', bad_detail)
      );
    EXCEPTION WHEN invalid_parameter_value THEN GET STACKED DIAGNOSTICS actual_message = MESSAGE_TEXT;
    END;
    IF actual_message IS DISTINCT FROM expected_message THEN
      RAISE EXCEPTION '0206 accepted non-text detail on attempt';
    END IF;
    actual_message := NULL;
    BEGIN
      PERFORM * FROM app_data.apply_contact_revise_v3(
        owner_id, id_prefix || '-bad-correction', 1, 'contact.revise.v1', 'detail-device',
        contact_payload->>'contactId', 2,
        correction_payload || jsonb_build_object('channel', 'other_direct', 'channelDetail', bad_detail)
      );
    EXCEPTION WHEN invalid_parameter_value THEN GET STACKED DIAGNOSTICS actual_message = MESSAGE_TEXT;
    END;
    IF actual_message IS DISTINCT FROM expected_message THEN
      RAISE EXCEPTION '0206 accepted non-text detail on correction';
    END IF;
  END LOOP;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN
    RAISE EXCEPTION '0206 non-text rejection left writes';
  END IF;

  actual_message := NULL;
  BEGIN
    PERFORM * FROM app_data.apply_contact_revise_v3(
      owner_id, id_prefix || '-stale-bad-correction', 1, 'contact.revise.v1', 'detail-device',
      contact_payload->>'contactId', 1,
      contact_payload || jsonb_build_object('reason', 'Stale bad detail', 'reachCount', 3,
        'channel', 'other_direct', 'channelDetail', expected_type)
    );
  EXCEPTION WHEN invalid_parameter_value THEN GET STACKED DIAGNOSTICS actual_message = MESSAGE_TEXT;
  END;
  IF actual_message IS DISTINCT FROM expected_message OR EXISTS (
    SELECT 1 FROM app_data.contact_revision_conflicts WHERE command_id = id_prefix || '-stale-bad-correction'
  ) OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN
    RAISE EXCEPTION '0206 stale non-text edit wrote a conflict or failed its type check';
  END IF;

  -- Null, omission and actual conversion to text retain their existing meanings.
  example := contact_payload || jsonb_build_object('contactId', id_prefix || '-null-contact', 'channel', 'voice_call', 'channelDetail', NULL);
  SELECT * INTO STRICT answer FROM app_data.apply_contact_submit_v3(
    owner_id, id_prefix || '-null-submit', 1, 'contact.submit.v1', 'detail-device',
    id_prefix || '-null-contact', 0, example
  );
  IF answer.result_code IS DISTINCT FROM 'accepted' OR EXISTS (
    SELECT 1 FROM app_data.contacts WHERE contact_id = id_prefix || '-null-contact' AND channel_detail IS NOT NULL
  ) THEN RAISE EXCEPTION '0206 changed explicit null detail semantics: %', answer; END IF;
  example := contact_payload || jsonb_build_object('contactId', id_prefix || '-omitted-contact', 'channel', 'voice_call');
  SELECT * INTO STRICT answer FROM app_data.apply_contact_submit_v3(
    owner_id, id_prefix || '-omitted-submit', 1, 'contact.submit.v1', 'detail-device',
    id_prefix || '-omitted-contact', 0, example - 'channelDetail'
  );
  IF answer.result_code IS DISTINCT FROM 'accepted' OR EXISTS (
    SELECT 1 FROM app_data.contacts WHERE contact_id = id_prefix || '-omitted-contact' AND channel_detail IS NOT NULL
  ) THEN RAISE EXCEPTION '0206 changed omitted detail semantics: %', answer; END IF;
  example := contact_payload || jsonb_build_object('contactId', id_prefix || '-text-contact', 'channel', 'other_direct', 'channelDetail', 'Event');
  SELECT * INTO STRICT answer FROM app_data.apply_contact_submit_v3(
    owner_id, id_prefix || '-text-submit', 1, 'contact.submit.v1', 'detail-device',
    id_prefix || '-text-contact', 0, example
  );
  IF answer.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
    SELECT 1 FROM app_data.contacts c JOIN app_data.contact_revisions r USING (contact_id)
    WHERE c.contact_id = id_prefix || '-text-contact' AND c.channel_detail = 'Event'
      AND r.revision_number = 1 AND r.snapshot->'channelDetail' = '"Event"'::jsonb
  ) THEN RAISE EXCEPTION '0206 rejected or changed valid text detail: %', answer; END IF;
END
$fixture$;

\if :{?seed_0205_detail_type}
COMMIT;
\else
ROLLBACK;
\endif

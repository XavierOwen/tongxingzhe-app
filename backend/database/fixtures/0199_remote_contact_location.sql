\set ON_ERROR_STOP on
\ir shared/database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?seed_0198_remote_history}
SET LOCAL fixture.remote_history = 'seed';
CREATE TABLE public.fixture_0198_remote_history (
  actor_id uuid NOT NULL, submitted jsonb NOT NULL, original_cursor text NOT NULL, business_state jsonb NOT NULL
);
\elif :{?check_0198_remote_history}
SET LOCAL fixture.remote_history = 'check';
\endif

DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.remote_history', true), '');
  actor record;
  owner_id uuid;
  payload jsonb;
  candidate jsonb;
  sample record;
  channel_edit jsonb;
  location_edit jsonb;
  conflict_data jsonb;
  original_cursor text;
  saved_state jsonb;
  result_row record;
  channel_value text;
  location_value jsonb;
  constraint_name text;
  id text;
  pending constant jsonb := '{"kind":"pending_resolution","latitude":40,"longitude":-90}';
  resolved constant jsonb := '{"kind":"resolved","placeName":"City","smallestRegionId":"remote-city","regionTreeVersion":"remote-0199"}';
  na constant jsonb := '{"kind":"not_applicable"}';
BEGIN
  IF history = 'check' THEN
    SELECT h.actor_id, h.submitted, h.original_cursor, h.business_state
      INTO STRICT owner_id, payload, original_cursor, saved_state FROM public.fixture_0198_remote_history h;
    IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0199_remote_contact_location'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN
      RAISE EXCEPTION '0199 changed historical locations or receipts';
    END IF;
  ELSE
    IF history = 'seed' AND (SELECT max(version) FROM app_migrations.schema_migrations)
      IS DISTINCT FROM '0198_contact_source_required_identifiers' THEN
      RAISE EXCEPTION 'remote history requires the 0198 baseline';
    END IF;
    SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context(
      'https://synthetic-remote-0199.example.test', 'owner'
    );
    owner_id := actor.app_user_id;
    INSERT INTO app_data.canonical_region_tree_releases (tree_version, lifecycle_state, is_current)
    VALUES ('remote-0199', 'draft', false);
    INSERT INTO app_data.canonical_region_versions (region_id, tree_version, parent_region_id, canonical_name, kind)
    VALUES ('remote-country', 'remote-0199', NULL, 'Country', 'country'),
      ('remote-city', 'remote-0199', 'remote-country', 'City', 'city');
    INSERT INTO app_data.canonical_region_boundaries (boundary_id, region_id, tree_version, boundary)
    VALUES ('remote-boundary', 'remote-city', 'remote-0199', polygon '((-91,39),(-89,39),(-89,41),(-91,41))');
    PERFORM app_private.publish_canonical_region_tree_v1('remote-0199', false);
    payload := jsonb_build_object(
      'contactId', 'remote-legacy', 'workspaceId', actor.workspace_id, 'projectId', actor.project_id,
      'occurredAtUtc', '2030-01-08T18:00:00Z', 'occurredTimeZone', 'UTC',
      'channel', 'video_call', 'questionnaireVersionId', actor.questionnaire_version_id,
      'location', pending, 'reachCount', 1, 'interestLevel', 2, 'answers', '[]'::jsonb, 'targetLinks', '[]'::jsonb
    );
  END IF;

  IF history <> '' THEN
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_submit_v3(
      owner_id, 'remote-legacy-submit', 1, 'contact.submit.v1', 'device', 'remote-legacy', 0, payload
    );
    IF history = 'seed' THEN
      IF result_row.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0198 legacy seed failed'; END IF;
      INSERT INTO public.fixture_0198_remote_history VALUES (
        owner_id, payload, result_row.server_cursor, pg_temp.fixture_database_state()
      );
      RETURN;
    END IF;
    IF result_row.result_code IS DISTINCT FROM 'duplicate' OR result_row.server_cursor IS DISTINCT FROM original_cursor
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN
      RAISE EXCEPTION '0199 changed historical submit replay';
    END IF;
    BEGIN
      SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
        owner_id, 'remote-move', 1, 'contact.revise.v1', 'device', 'remote-legacy', 1,
        jsonb_set(payload, '{location,latitude}', '40.5') || '{"reason":"Changed coordinates"}'
      );
      RAISE EXCEPTION '0199 accepted changed legacy coordinates';
    EXCEPTION WHEN check_violation THEN
      GET STACKED DIAGNOSTICS constraint_name = CONSTRAINT_NAME;
      IF constraint_name IS DISTINCT FROM 'remote_contact_location_valid' THEN RAISE; END IF;
    END;
    IF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0199 left writes'; END IF;
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
      owner_id, 'remote-correct', 1, 'contact.revise.v1', 'device', 'remote-legacy', 1,
      payload || '{"reason":"Correct reach","reachCount":2}'
    );
    IF result_row.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0199 blocked unrelated edit'; END IF;
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_void_v3(
      owner_id, 'remote-void', 1, 'contact.void.v1', 'device', 'remote-legacy', 2,
      jsonb_build_object('contactId', 'remote-legacy', 'workspaceId', payload->'workspaceId',
        'projectId', payload->'projectId', 'reason', 'Withdraw contact')
    );
    IF result_row.result_code IS DISTINCT FROM 'accepted' OR (
      SELECT count(*) FROM app_data.contact_revisions WHERE contact_id = 'remote-legacy' AND snapshot->'location' = pending
    ) <> 3 THEN RAISE EXCEPTION '0199 blocked void or rewrote history'; END IF;
  END IF;

  saved_state := pg_temp.fixture_database_state();
  FOREACH channel_value IN ARRAY ARRAY['voice_call', 'video_call', 'instant_text', 'asynchronous_message'] LOOP
    FOREACH location_value IN ARRAY ARRAY[pending, resolved] LOOP
      BEGIN
        SELECT * INTO STRICT result_row FROM app_data.apply_contact_submit_v3(
          owner_id, 'remote-new', 1, 'contact.submit.v1', 'device', 'remote-new', 0,
          payload || jsonb_build_object('contactId', 'remote-new', 'channel', channel_value, 'location', location_value)
        );
        RAISE EXCEPTION '0199 accepted physical location on %: %', channel_value, result_row;
      EXCEPTION WHEN check_violation THEN
        GET STACKED DIAGNOSTICS constraint_name = CONSTRAINT_NAME;
        IF constraint_name IS DISTINCT FROM 'remote_contact_location_valid' THEN RAISE; END IF;
      END;
    END LOOP;
  END LOOP;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN
    RAISE EXCEPTION '0199 rejected submits left writes';
  END IF;
  FOREACH channel_value IN ARRAY ARRAY['voice_call', 'video_call', 'instant_text', 'asynchronous_message',
    'face_to_face', 'other_direct', 'mixed'] LOOP
    id := 'remote-' || channel_value;
    candidate := payload || jsonb_build_object(
      'contactId', id, 'channel', channel_value, 'channelDetail', CASE WHEN channel_value = 'other_direct' THEN 'Event' END,
      'location', CASE WHEN channel_value = 'face_to_face' THEN resolved WHEN channel_value = 'other_direct' THEN pending ELSE na END
    );
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_submit_v3(
      owner_id, id, 1, 'contact.submit.v1', 'device', id, 0, candidate
    );
    IF result_row.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0199 valid submit %: %', id, result_row; END IF;
  END LOOP;
  FOR sample IN SELECT * FROM (VALUES
    ('online-a', 'video_call', na, pending, false), ('online-b', 'video_call', na, pending, true),
    ('face-a', 'face_to_face', pending, na, false), ('face-b', 'face_to_face', pending, na, true),
    ('valid-a', 'other_direct', na, pending, false), ('valid-b', 'other_direct', na, pending, true)
  ) AS cases(label, new_channel, initial_location, new_location, location_first) LOOP
    id := 'remote-merge-' || sample.label;
    candidate := payload || jsonb_build_object('contactId', id, 'channel', 'mixed', 'location', sample.initial_location);
    channel_edit := candidate || jsonb_build_object('channel', sample.new_channel, 'reason', 'Correct channel',
      'channelDetail', CASE WHEN sample.new_channel = 'other_direct' THEN 'Event' END);
    location_edit := candidate || jsonb_build_object('location', sample.new_location, 'reason', 'Correct location');
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_submit_v3(
      owner_id, id, 1, 'contact.submit.v1', 'device', id, 0, candidate
    );
    IF result_row.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0199 base failed %', id; END IF;
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
      owner_id, id || '-first', 1, 'contact.revise.v1', 'device-a', id, 1,
      CASE WHEN sample.location_first THEN location_edit ELSE channel_edit END
    );
    IF result_row.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0199 first edit failed %', id; END IF;
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
      owner_id, id || '-second', 1, 'contact.revise.v1', 'device-b', id, 1,
      CASE WHEN sample.location_first THEN channel_edit ELSE location_edit END
    );
    IF sample.new_channel = 'other_direct' THEN
      IF result_row.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
        SELECT 1 FROM app_data.contacts WHERE contact_id = id AND current_revision = 3
          AND channel = 'other_direct' AND location_kind = 'pending_resolution'
      ) THEN RAISE EXCEPTION '0199 blocked valid merge %: %', id, result_row; END IF;
    ELSE
      SELECT conflict_payload INTO STRICT conflict_data FROM app_data.read_contact_revision_conflict(
        owner_id, (payload->>'workspaceId')::uuid, (payload->>'projectId')::uuid, id || '-second'
      );
      IF result_row.result_code IS DISTINCT FROM 'conflict'
        OR result_row.failure_code IS DISTINCT FROM 'contact_revision_conflict'
        OR conflict_data->'conflictingFields' IS DISTINCT FROM '["channel","location"]'::jsonb
        OR (SELECT current_revision FROM app_data.contacts WHERE contact_id = id) IS DISTINCT FROM 2 THEN
        RAISE EXCEPTION '0199 lost incompatible edits %: %, %', id, result_row, conflict_data->'conflictingFields';
      END IF;
      SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
        owner_id, id || '-second', 1, 'contact.revise.v1', 'device-b', id, 1,
        CASE WHEN sample.location_first THEN channel_edit ELSE location_edit END
      );
      IF result_row.result_code IS DISTINCT FROM 'conflict'
        OR result_row.failure_code IS DISTINCT FROM 'contact_revision_conflict' THEN
        RAISE EXCEPTION '0199 lost replay of incompatible edits %', id;
      END IF;
      SET LOCAL ROLE tongxingzhe_runtime;
      SELECT * INTO STRICT result_row FROM app_data.apply_contact_conflict_resolution_v3(
        owner_id, id || '-resolve', 1, 'contact.resolve.v1', 'device-b', id, 2,
        channel_edit || jsonb_build_object('conflictId', conflict_data->'conflictId', 'reason', 'Keep the channel edit')
      );
      RESET ROLE;
      IF result_row.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
        SELECT 1 FROM app_data.contacts WHERE contact_id = id AND current_revision = 3
          AND channel = sample.new_channel AND location_kind = sample.initial_location->>'kind'
      ) THEN RAISE EXCEPTION '0199 could not resolve the pair %: %', id, result_row; END IF;
    END IF;
  END LOOP;
END
$fixture$;

\if :{?seed_0198_remote_history}
COMMIT;
\else
ROLLBACK;
\endif

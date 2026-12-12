\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';
\if :{?seed_0206_location_type}
SET LOCAL fixture.location_type = 'seed';
CREATE TABLE public.fixture_0206_location_type (
  actor_id uuid NOT NULL, payload jsonb NOT NULL, cursor text NOT NULL, business_state jsonb NOT NULL
);
\elif :{?check_0206_location_type}
SET LOCAL fixture.location_type = 'check';
\endif
DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.location_type', true), '');
  prefix text := CASE WHEN history = 'seed' THEN 'location-type-legacy'
    WHEN history = 'check' THEN 'location-type-check' ELSE 'location-type-fresh' END;
  actor record; owner_id uuid; payload jsonb; location jsonb; answer record;
  cursor_value text; saved_state jsonb; actual_message text; example record;
  expected_message constant text := 'resolved contact location fields must be text';
BEGIN
  IF history = 'check' THEN
    SELECT h.actor_id,h.payload,h.cursor,h.business_state INTO STRICT owner_id,payload,cursor_value,saved_state
    FROM public.fixture_0206_location_type h;
    IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0207_contact_resolved_location_type'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0207 changed historical data'; END IF;
    SELECT * INTO STRICT answer FROM app_data.apply_contact_submit_v3(owner_id,'location-type-legacy-submit',1,
      'contact.submit.v1','device',payload->>'contactId',0,payload);
    IF answer.result_code IS DISTINCT FROM 'duplicate' OR answer.server_cursor IS DISTINCT FROM cursor_value
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0207 changed old submit replay'; END IF;
    SELECT * INTO STRICT answer FROM app_data.apply_contact_revise_v3(owner_id,'location-type-legacy-edit',1,
      'contact.revise.v1','device',payload->>'contactId',1,payload || '{"reason":"Correct interest","interestLevel":3}'::jsonb);
    IF answer.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
      SELECT 1 FROM app_data.contact_revisions WHERE contact_id=payload->>'contactId' AND revision_number=2
        AND snapshot->'location'=payload->'location'
    ) THEN RAISE EXCEPTION '0207 blocked unchanged malformed historical location'; END IF;
    SELECT * INTO STRICT answer FROM app_data.apply_contact_revise_v3(owner_id,'location-type-repair',1,
      'contact.revise.v1','device',payload->>'contactId',2,
      payload || jsonb_build_object('reason','Repair location','location',
        '{"kind":"resolved","placeName":"Synthetic city","smallestRegionId":"42","regionTreeVersion":"2029"}'::jsonb));
    IF answer.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
      SELECT 1 FROM app_data.contact_revisions WHERE contact_id=payload->>'contactId' AND revision_number=3
        AND snapshot#>>'{location,placeName}'='Synthetic city'
    ) THEN RAISE EXCEPTION '0207 rejected explicit repair of historical location'; END IF;
  ELSE
    IF history='seed' AND (SELECT max(version) FROM app_migrations.schema_migrations)
      IS DISTINCT FROM '0206_contact_channel_detail_type' THEN RAISE EXCEPTION 'location history requires 0206 baseline'; END IF;
    SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context('https://synthetic-'||prefix||'.example.test','owner');
    owner_id := actor.app_user_id;
    IF NOT EXISTS (SELECT 1 FROM app_data.canonical_region_tree_releases WHERE tree_version = '2029') THEN
      INSERT INTO app_data.canonical_region_tree_releases(tree_version,lifecycle_state,is_current) VALUES ('2029','draft',false);
      INSERT INTO app_data.canonical_region_versions(region_id,tree_version,parent_region_id,canonical_name,kind)
      VALUES ('country','2029',NULL,'Country','country'),('42','2029','country','City','city');
      INSERT INTO app_data.canonical_region_boundaries(boundary_id,region_id,tree_version,boundary)
      VALUES ('city-42','42','2029',polygon '((-91,39),(-89,39),(-89,41),(-91,41))');
      PERFORM app_private.publish_canonical_region_tree_v1('2029',false);
    END IF;
    location := '{"kind":"resolved","placeName":{"label":"Synthetic"},"smallestRegionId":42,"regionTreeVersion":2029}'::jsonb;
    payload := jsonb_build_object('contactId',prefix||'-legacy','workspaceId',actor.workspace_id,'projectId',actor.project_id,
      'questionnaireVersionId',actor.questionnaire_version_id,'occurredAtUtc','2030-01-08T18:00:00Z','occurredTimeZone','UTC',
      'channel','face_to_face','location',location,'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,'targetLinks','[]'::jsonb);
    IF history='seed' THEN
      SELECT * INTO STRICT answer FROM app_data.apply_contact_submit_v3(owner_id,'location-type-legacy-submit',1,
        'contact.submit.v1','device',payload->>'contactId',0,payload);
      IF answer.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0206 malformed history setup failed: %',answer; END IF;
      INSERT INTO public.fixture_0206_location_type VALUES(owner_id,payload,answer.server_cursor,pg_temp.fixture_database_state());
      RETURN;
    END IF;
  END IF;
  location := '{"kind":"resolved","placeName":"Synthetic city","smallestRegionId":"42","regionTreeVersion":"2029"}'::jsonb;
  payload := payload || jsonb_build_object('contactId',prefix||'-fresh','location',location);
  saved_state := pg_temp.fixture_database_state();
  FOR example IN SELECT * FROM (VALUES ('placeName','{"label":"Synthetic"}'::jsonb),
    ('smallestRegionId','42'::jsonb),('regionTreeVersion','2029'::jsonb)) AS bad(field,value)
  LOOP
    actual_message := NULL;
    BEGIN
      PERFORM * FROM app_data.apply_contact_submit_v3(owner_id,prefix||'-bad-submit-'||example.field,1,
        'contact.submit.v1','device',prefix||'-bad-submit-'||example.field,0,
        payload || jsonb_build_object('contactId',prefix||'-bad-submit-'||example.field,
          'location',jsonb_set(location,ARRAY[example.field],example.value)));
    EXCEPTION WHEN check_violation THEN GET STACKED DIAGNOSTICS actual_message=MESSAGE_TEXT;
    END;
    IF actual_message IS DISTINCT FROM expected_message THEN RAISE EXCEPTION '0207 accepted non-text resolved location on submit'; END IF;
  END LOOP;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0207 rejected submits left writes'; END IF;
  SELECT * INTO STRICT answer FROM app_data.apply_contact_submit_v3(owner_id,prefix||'-valid-submit',1,
    'contact.submit.v1','device',payload->>'contactId',0,payload);
  IF answer.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0207 valid contact setup failed'; END IF;
  SELECT * INTO STRICT answer FROM app_data.apply_contact_revise_v3(owner_id,prefix||'-valid-edit',1,
    'contact.revise.v1','device',payload->>'contactId',1,payload || '{"reason":"Change interest","interestLevel":3}'::jsonb);
  IF answer.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0207 valid correction setup failed'; END IF;
  saved_state := pg_temp.fixture_database_state();
  FOR example IN SELECT * FROM (VALUES ('placeName','{"label":"Changed"}'::jsonb),
    ('smallestRegionId','43'::jsonb),('regionTreeVersion','2030'::jsonb)) AS bad(field,value)
  LOOP
    actual_message := NULL;
    BEGIN
      PERFORM * FROM app_data.apply_contact_revise_v3(owner_id,prefix||'-bad-edit-'||example.field,1,
        'contact.revise.v1','device',payload->>'contactId',2,
        payload || jsonb_build_object('reason','Bad location',
          'location',jsonb_set(location,ARRAY[example.field],example.value)));
    EXCEPTION WHEN check_violation THEN GET STACKED DIAGNOSTICS actual_message=MESSAGE_TEXT;
    END;
    IF actual_message IS DISTINCT FROM expected_message THEN RAISE EXCEPTION '0207 accepted non-text resolved location on correction'; END IF;
  END LOOP;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0207 rejected corrections left writes'; END IF;
  actual_message := NULL;
  BEGIN
    PERFORM * FROM app_data.apply_contact_revise_v3(owner_id,prefix||'-bad-stale',1,'contact.revise.v1','device',
      payload->>'contactId',1,payload || jsonb_build_object('reason','Stale location','interestLevel',4,
        'location',jsonb_set(location,'{placeName}','{"label":"Stale"}'::jsonb)));
  EXCEPTION WHEN check_violation THEN GET STACKED DIAGNOSTICS actual_message=MESSAGE_TEXT;
  END;
  IF actual_message IS DISTINCT FROM expected_message OR EXISTS (
    SELECT 1 FROM app_data.contact_revision_conflicts WHERE command_id=prefix||'-bad-stale'
  ) OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN
    RAISE EXCEPTION '0207 stale malformed location wrote conflict or failed its type check';
  END IF;
END
$fixture$;
\if :{?seed_0206_location_type}
COMMIT;
\else
ROLLBACK;
\endif

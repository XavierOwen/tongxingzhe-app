\set ON_ERROR_STOP on
\ir shared/database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?seed_0196_accuracy_history}
SET LOCAL fixture.accuracy_history = 'seed';
CREATE TABLE public.fixture_0196_accuracy_history (
  app_user_id uuid NOT NULL, workspace_id uuid NOT NULL, project_id uuid NOT NULL,
  questionnaire_version_id uuid NOT NULL, business_state jsonb NOT NULL
);
\elif :{?check_0196_accuracy_history}
SET LOCAL fixture.accuracy_history = 'check';
\endif

DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.accuracy_history', true), '');
  actor record;
  expected_write text := CASE WHEN history = 'check' THEN 'duplicate' ELSE 'accepted' END;
  id text;
  path text[];
  original jsonb;
  corrected jsonb;
  proposed jsonb;
  result_row record;
  fingerprint text;
BEGIN
  IF history = 'check' THEN
    SELECT * INTO STRICT actor FROM public.fixture_0196_accuracy_history;
    IF (SELECT max(version) FROM app_migrations.schema_migrations)
      IS DISTINCT FROM '0197_contact_revision_accuracy_equivalence'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM actor.business_state THEN
      RAISE EXCEPTION '0197 changed historical evidence or receipts';
    END IF;
  ELSE
    IF history = 'seed' AND (SELECT max(version) FROM app_migrations.schema_migrations)
      IS DISTINCT FROM '0196_contact_revision_optional_fields' THEN
      RAISE EXCEPTION 'accuracy history requires the 0196 baseline';
    END IF;
    SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context(
      'https://synthetic-accuracy-0197.example.test', 'owner'
    );
    INSERT INTO app_data.canonical_region_tree_releases (tree_version, lifecycle_state, is_current)
    VALUES ('accuracy-0197', 'draft', false);
    INSERT INTO app_data.canonical_region_versions (region_id, tree_version, parent_region_id, canonical_name, kind)
    VALUES ('accuracy-country', 'accuracy-0197', NULL, 'Country', 'country'),
      ('accuracy-city', 'accuracy-0197', 'accuracy-country', 'City', 'city');
    INSERT INTO app_data.canonical_region_boundaries (boundary_id, region_id, tree_version, boundary)
    VALUES ('accuracy-boundary', 'accuracy-city', 'accuracy-0197', polygon '((-91,39),(-89,39),(-89,41),(-91,41))');
    PERFORM app_private.publish_canonical_region_tree_v1('accuracy-0197', false);
  END IF;
  SELECT content_fingerprint INTO STRICT fingerprint FROM app_data.canonical_region_tree_releases
  WHERE tree_version = 'accuracy-0197';

  FOREACH id IN ARRAY ARRAY['accuracy-pending', 'accuracy-resolved'] LOOP
    original := jsonb_build_object(
      'contactId', id, 'workspaceId', actor.workspace_id, 'projectId', actor.project_id,
      'occurredAtUtc', '2030-01-08T18:00:00Z', 'occurredTimeZone', 'UTC',
      'channel', 'face_to_face', 'channelDetail', NULL, 'questionnaireVersionId', actor.questionnaire_version_id,
      'location', jsonb_build_object('kind', 'pending_resolution', 'latitude', 40, 'longitude', -90),
      'reachCount', 1, 'interestLevel', 2, 'answers', '[]'::jsonb, 'targetLinks', '[]'::jsonb
    );
    path := ARRAY['location', 'accuracyMeters'];
    IF id = 'accuracy-resolved' THEN
      original := original || jsonb_build_object(
        'location', jsonb_build_object('kind', 'resolved', 'placeName', 'City',
          'smallestRegionId', 'accuracy-city', 'regionTreeVersion', 'accuracy-0197'),
        'locationSource', jsonb_build_object('kind', 'captured_coordinates', 'latitude', 40, 'longitude', -90,
          'resolverContractVersion', 'canonical-region-resolution:v1', 'regionTreeContentFingerprint', fingerprint)
      );
      path := ARRAY['locationSource', 'accuracyMeters'];
    END IF;
    corrected := jsonb_set(original, path, 'null') || jsonb_build_object('reason', 'Correct reach', 'reachCount', 2);
    proposed := jsonb_set(original, path, 'null') || jsonb_build_object('reason', 'Correct interest', 'interestLevel', 4);
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_submit_v3(
      actor.app_user_id, id || '-submit', 1, 'contact.submit.v1', 'device-a', id, 0, original
    );
    IF result_row.result_code IS DISTINCT FROM expected_write THEN
      RAISE EXCEPTION '0197 failed to submit or replay %: %', id, result_row;
    END IF;
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
      actor.app_user_id, id || '-first', 1, 'contact.revise.v1', 'device-a', id, 1, corrected
    );
    IF result_row.result_code IS DISTINCT FROM expected_write THEN
      RAISE EXCEPTION '0197 failed to revise or replay %: %', id, result_row;
    END IF;
    IF history <> '' THEN
      SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
        actor.app_user_id, id || '-old', 1, 'contact.revise.v1', 'device-b', id, 1, proposed
      );
      IF result_row.result_code IS DISTINCT FROM 'conflict'
        OR result_row.failure_code IS DISTINCT FROM 'contact_revision_conflict' THEN
        RAISE EXCEPTION '0197 failed to retain historical conflict for %: %', id, result_row;
      END IF;
      IF history = 'seed' THEN CONTINUE; END IF;
    END IF;
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
      actor.app_user_id, id || '-second', 1, 'contact.revise.v1', 'device-b', id, 1, proposed
    );
    IF result_row.result_code IS DISTINCT FROM 'accepted' THEN
      RAISE EXCEPTION '0197 expected disjoint corrections to merge for %: %', id, result_row;
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM app_data.contacts c
      JOIN app_data.contact_revisions r ON r.contact_id = c.contact_id AND r.revision_number = c.current_revision
      JOIN app_data.contact_location_provenance p ON p.contact_id = r.contact_id AND p.revision_number = r.revision_number
      WHERE c.contact_id = id AND c.current_revision = 3 AND c.reach_count = 2 AND c.interest_level = 4
        AND r.snapshot #> path = 'null'::jsonb AND p.latitude = 40 AND p.longitude = -90
        AND p.accuracy_meters IS NULL AND (id = 'accuracy-pending' OR p.region_tree_content_fingerprint = fingerprint)
    ) THEN
      RAISE EXCEPTION '0197 lost a correction or its location evidence for %', id;
    END IF;
    IF app_data.contact_revision_changed_fields(original, corrected) IS DISTINCT FROM ARRAY['reachCount']
      OR app_data.contact_revision_changed_fields(original, jsonb_set(original, path, '0'))
        IS DISTINCT FROM ARRAY['location']
      OR app_data.contact_revision_changed_fields(original, jsonb_set(original, ARRAY[path[1], 'latitude'], '39.5'))
        IS DISTINCT FROM ARRAY['location'] THEN
      RAISE EXCEPTION '0197 lost a real coordinate or accuracy change for %', id;
    END IF;
  END LOOP;
  IF history = 'seed' THEN
    INSERT INTO public.fixture_0196_accuracy_history VALUES (actor.app_user_id, actor.workspace_id,
      actor.project_id, actor.questionnaire_version_id, pg_temp.fixture_database_state());
  END IF;
END
$fixture$;

\if :{?seed_0196_accuracy_history}
COMMIT;
\else
ROLLBACK;
\endif

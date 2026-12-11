\set ON_ERROR_STOP on
\ir shared/database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?seed_0197_source_history}
SET LOCAL fixture.source_history = 'seed';
CREATE TABLE public.fixture_0197_source_history (
  actor_id uuid NOT NULL, submitted jsonb NOT NULL, original_cursor text NOT NULL, business_state jsonb NOT NULL
);
\elif :{?check_0197_source_history}
SET LOCAL fixture.source_history = 'check';
\endif

DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.source_history', true), '');
  actor record;
  owner_id uuid;
  original jsonb;
  malformed jsonb;
  proposal jsonb;
  original_cursor text;
  previous_state jsonb;
  result_row record;
  id text;
  field text;
  sample jsonb;
  failure constant text := 'resolved location source requires kind and resolver contract version';
BEGIN
  IF history = 'check' THEN
    SELECT h.actor_id, h.submitted, h.original_cursor, h.business_state
      INTO STRICT owner_id, original, original_cursor, previous_state FROM public.fixture_0197_source_history h;
    IF (SELECT max(version) FROM app_migrations.schema_migrations)
      IS DISTINCT FROM '0198_contact_source_required_identifiers'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM previous_state THEN
      RAISE EXCEPTION '0198 changed historical rows or receipts';
    END IF;
  ELSE
    IF history = 'seed' AND (SELECT max(version) FROM app_migrations.schema_migrations)
      IS DISTINCT FROM '0197_contact_revision_accuracy_equivalence' THEN
      RAISE EXCEPTION 'source history requires the 0197 baseline';
    END IF;
    SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context(
      'https://synthetic-source-0198.example.test', 'owner'
    );
    owner_id := actor.app_user_id;
    INSERT INTO app_data.canonical_region_tree_releases (tree_version, lifecycle_state, is_current)
    VALUES ('source-0198', 'draft', false);
    INSERT INTO app_data.canonical_region_versions (region_id, tree_version, parent_region_id, canonical_name, kind)
    VALUES ('source-country', 'source-0198', NULL, 'Country', 'country'),
      ('source-city', 'source-0198', 'source-country', 'City', 'city');
    INSERT INTO app_data.canonical_region_boundaries (boundary_id, region_id, tree_version, boundary)
    VALUES ('source-boundary', 'source-city', 'source-0198', polygon '((-91,39),(-89,39),(-89,41),(-91,41))');
    PERFORM app_private.publish_canonical_region_tree_v1('source-0198', false);
    original := jsonb_build_object(
      'contactId', 'source-legacy', 'workspaceId', actor.workspace_id, 'projectId', actor.project_id,
      'occurredAtUtc', '2030-01-08T18:00:00Z', 'occurredTimeZone', 'UTC',
      'channel', 'face_to_face', 'questionnaireVersionId', actor.questionnaire_version_id,
      'location', jsonb_build_object('kind', 'resolved', 'placeName', 'City',
        'smallestRegionId', 'source-city', 'regionTreeVersion', 'source-0198'),
      'locationSource', jsonb_build_object('kind', 'captured_coordinates', 'latitude', 40, 'longitude', -90,
        'resolverContractVersion', 'canonical-region-resolution:v1', 'regionTreeContentFingerprint',
        (SELECT content_fingerprint FROM app_data.canonical_region_tree_releases WHERE tree_version = 'source-0198')),
      'reachCount', 1, 'interestLevel', 2, 'answers', '[]'::jsonb, 'targetLinks', '[]'::jsonb
    );
  END IF;

  malformed := original #- '{locationSource,resolverContractVersion}';
  IF history <> '' THEN
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_submit_v3(
      owner_id, 'source-legacy-submit', 1, 'contact.submit.v1', 'device', 'source-legacy', 0, malformed
    );
    IF history = 'seed' THEN
      IF result_row.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
        SELECT 1 FROM app_data.contact_location_provenance WHERE contact_id = 'source-legacy'
          AND revision_number = 1 AND evidence_kind = 'resolved_from_coordinates'
          AND resolver_contract_version = 'canonical-region-resolution:v1'
      ) THEN RAISE EXCEPTION '0197 did not reproduce inferred source metadata'; END IF;
      INSERT INTO public.fixture_0197_source_history VALUES (
        owner_id, original, result_row.server_cursor, pg_temp.fixture_database_state()
      );
      RETURN;
    END IF;
    IF result_row.result_code IS DISTINCT FROM 'duplicate' OR result_row.server_cursor IS DISTINCT FROM original_cursor
      OR pg_temp.fixture_database_state() IS DISTINCT FROM previous_state THEN
      RAISE EXCEPTION '0198 changed historical submit replay';
    END IF;
    BEGIN
      SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
        owner_id, 'source-change', 1, 'contact.revise.v1', 'device', 'source-legacy', 1,
        jsonb_set(malformed, '{locationSource,latitude}', '40.5') || '{"reason":"Changed coordinates"}'
      );
      RAISE EXCEPTION '0198 accepted changed legacy coordinates without a contract';
    EXCEPTION WHEN check_violation THEN
      IF SQLERRM <> failure THEN RAISE; END IF;
    END;
    IF pg_temp.fixture_database_state() IS DISTINCT FROM previous_state THEN
      RAISE EXCEPTION '0198 failed correction left writes';
    END IF;
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
      owner_id, 'source-correct', 1, 'contact.revise.v1', 'device', 'source-legacy', 1,
      malformed || '{"reason":"Correct reach","reachCount":2}'
    );
    IF result_row.result_code IS DISTINCT FROM 'accepted' THEN RAISE EXCEPTION '0198 blocked unrelated edit'; END IF;
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_void_v3(
      owner_id, 'source-void', 1, 'contact.void.v1', 'device', 'source-legacy', 2,
      jsonb_build_object('contactId', 'source-legacy', 'workspaceId', original->'workspaceId',
        'projectId', original->'projectId', 'reason', 'Withdraw contact')
    );
    IF result_row.result_code IS DISTINCT FROM 'accepted' OR (
      SELECT count(*) FROM app_data.contact_location_provenance p
      JOIN app_data.contact_revisions r USING (contact_id, revision_number)
      WHERE p.contact_id = 'source-legacy' AND p.revision_number IN (2, 3)
        AND p.location_kind = 'unknown' AND p.evidence_kind = 'legacy_incomplete'
        AND p.resolver_contract_version IS NULL AND p.latitude IS NULL AND p.longitude IS NULL
        AND r.snapshot->'locationSource' = malformed->'locationSource'
    ) <> 2 THEN RAISE EXCEPTION '0198 blocked void or inferred evidence from old coordinates'; END IF;
  END IF;

  previous_state := pg_temp.fixture_database_state();
  FOREACH field IN ARRAY ARRAY['kind', 'resolverContractVersion'] LOOP
    FOREACH sample IN ARRAY ARRAY[
      original #- ARRAY['locationSource', field], jsonb_set(original, ARRAY['locationSource', field], 'null')
    ] LOOP
      BEGIN
        SELECT * INTO STRICT result_row FROM app_data.apply_contact_submit_v3(
          owner_id, 'source-new', 1, 'contact.submit.v1', 'device', 'source-new', 0,
          sample || '{"contactId":"source-new"}'
        );
        RAISE EXCEPTION '0198 accepted missing or null source field %: %', field, result_row;
      EXCEPTION WHEN check_violation THEN
        IF SQLERRM <> failure THEN RAISE; END IF;
      END;
    END LOOP;
  END LOOP;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM previous_state THEN
    RAISE EXCEPTION '0198 failed submit left writes';
  END IF;
  FOREACH id IN ARRAY ARRAY['source-new', 'source-region-only'] LOOP
    proposal := original || jsonb_build_object('contactId', id);
    IF id = 'source-region-only' THEN proposal := proposal - 'locationSource'; END IF;
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_submit_v3(
      owner_id, id, 1, 'contact.submit.v1', 'device', id, 0, proposal
    );
    IF result_row.result_code IS DISTINCT FROM 'accepted' OR NOT EXISTS (
      SELECT 1 FROM app_data.contact_location_provenance WHERE contact_id = id AND revision_number = 1
        AND evidence_kind = CASE WHEN id = 'source-new' THEN 'resolved_from_coordinates' ELSE 'resolved_region_only' END
    ) THEN RAISE EXCEPTION '0198 rejected valid source %: %', id, result_row; END IF;
  END LOOP;
  IF has_function_privilege('tongxingzhe_runtime',
    'app_private.contact_location_carried_forward_v1(text,integer,jsonb)', 'EXECUTE')
    OR has_table_privilege('tongxingzhe_contact_provenance_writer', 'app_data.contact_revisions', 'SELECT') THEN
    RAISE EXCEPTION '0198 widened revision access';
  END IF;
END
$fixture$;

\if :{?seed_0197_source_history}
COMMIT;
\else
ROLLBACK;
\endif

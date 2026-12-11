\set ON_ERROR_STOP on
\ir shared/database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?seed_0199_uuid_history}
SET LOCAL fixture.uuid_history = 'seed';
CREATE TABLE public.fixture_0199_uuid_history (
  actor_id uuid NOT NULL, submitted jsonb NOT NULL, business_state jsonb NOT NULL
);
\elif :{?check_0199_uuid_history}
SET LOCAL fixture.uuid_history = 'check';
\endif

DO $fixture$
DECLARE
  history text := COALESCE(current_setting('fixture.uuid_history', true), '');
  expected_write text := CASE WHEN history = 'check' THEN 'duplicate' ELSE 'accepted' END;
  actor record;
  owner_id uuid;
  target_key constant text := 'abcdef00-0200-4000-8000-000000000001';
  original jsonb;
  corrected jsonb;
  proposed jsonb;
  saved_state jsonb;
  result_row record;
BEGIN
  IF history = 'check' THEN
    SELECT actor_id, submitted, business_state INTO STRICT owner_id, original, saved_state
    FROM public.fixture_0199_uuid_history;
    IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0200_contact_target_uuid_equivalence'
      OR pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN
      RAISE EXCEPTION '0200 changed historical links or receipts';
    END IF;
  ELSE
    IF history = 'seed' AND (SELECT max(version) FROM app_migrations.schema_migrations)
      IS DISTINCT FROM '0199_remote_contact_location' THEN
      RAISE EXCEPTION 'UUID history requires the 0199 baseline';
    END IF;
    SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context(
      'https://synthetic-uuid-0200.example.test', 'owner'
    );
    owner_id := actor.app_user_id;
    INSERT INTO app_data.promotion_targets (promotion_target_id, workspace_id, target_type, display_name, created_by_app_user_id)
    VALUES (target_key::uuid, actor.workspace_id, 'person', 'Synthetic target', owner_id);
    INSERT INTO app_data.promotion_target_assignments (promotion_target_id, app_user_id, assigned_by_app_user_id)
    VALUES (target_key::uuid, owner_id, owner_id);
    original := jsonb_build_object(
      'contactId', 'uuid-contact', 'workspaceId', actor.workspace_id, 'projectId', actor.project_id,
      'questionnaireVersionId', actor.questionnaire_version_id, 'occurredAtUtc', '2030-01-08T18:00:00Z',
      'occurredTimeZone', 'UTC', 'channel', 'video_call', 'location', jsonb_build_object('kind', 'not_applicable'),
      'reachCount', 1, 'interestLevel', 2, 'answers', '[]'::jsonb,
      'targetLinks', jsonb_build_array(jsonb_build_object('targetId', target_key, 'targetType', 'person',
        'followUpConsent', 'unknown', 'institutionRepresentativeConfirmed', false, 'confirmStageZero', true))
    );
  END IF;
  corrected := jsonb_set(original, '{targetLinks,0,targetId}', to_jsonb(upper(target_key)));
  proposed := corrected || '{"reason":"Correct interest","interestLevel":4}';
  corrected := corrected || '{"reason":"Correct reach","reachCount":2}';

  SELECT * INTO STRICT result_row FROM app_data.apply_contact_submit_v3(
    owner_id, 'uuid-submit', 1, 'contact.submit.v1', 'device-a', 'uuid-contact', 0, original
  );
  IF result_row.result_code IS DISTINCT FROM expected_write THEN RAISE EXCEPTION '0200 submit: %', result_row; END IF;
  SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
    owner_id, 'uuid-first', 1, 'contact.revise.v1', 'device-a', 'uuid-contact', 1, corrected
  );
  IF result_row.result_code IS DISTINCT FROM expected_write THEN RAISE EXCEPTION '0200 revise: %', result_row; END IF;
  IF history <> '' THEN
    SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
      owner_id, 'uuid-old', 1, 'contact.revise.v1', 'device-b', 'uuid-contact', 1, proposed
    );
    IF result_row.result_code IS DISTINCT FROM 'conflict'
      OR result_row.failure_code IS DISTINCT FROM 'contact_revision_conflict' THEN
      RAISE EXCEPTION '0200 historical conflict or replay: %', result_row;
    END IF;
    IF history = 'seed' THEN
      INSERT INTO public.fixture_0199_uuid_history VALUES (owner_id, original, pg_temp.fixture_database_state());
      RETURN;
    END IF;
    IF pg_temp.fixture_database_state() IS DISTINCT FROM saved_state THEN RAISE EXCEPTION '0200 replay left writes'; END IF;
  END IF;
  SELECT * INTO STRICT result_row FROM app_data.apply_contact_revise_v3(
    owner_id, 'uuid-second', 1, 'contact.revise.v1', 'device-b', 'uuid-contact', 1, proposed
  );
  IF result_row.result_code IS DISTINCT FROM 'accepted' THEN
    RAISE EXCEPTION '0200 expected UUID case-only edits to merge: %', result_row;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM app_data.contacts c
    JOIN app_data.contact_revisions r ON r.contact_id = c.contact_id AND r.revision_number = c.current_revision
    JOIN app_data.contact_target_links l ON l.contact_id = r.contact_id AND l.revision_number = r.revision_number
    WHERE c.contact_id = 'uuid-contact' AND c.current_revision = 3 AND c.reach_count = 2 AND c.interest_level = 4
      AND l.promotion_target_id = target_key::uuid AND r.snapshot#>>'{targetLinks,0,targetId}' = upper(target_key)
  ) THEN RAISE EXCEPTION '0200 changed target identity, spelling or disjoint edits'; END IF;
  IF app_data.contact_revision_changed_fields(original, corrected) IS DISTINCT FROM ARRAY['reachCount']
    OR app_data.contact_revision_changed_fields(original, jsonb_set(original, '{targetLinks,0,targetId}',
      '"abcdef00-0200-4000-8000-000000000002"')) IS DISTINCT FROM ARRAY['targetLinks']
    OR app_data.contact_revision_changed_fields(original, jsonb_set(original, '{targetLinks,0,responseLevel}', '0'))
      IS DISTINCT FROM ARRAY['targetLinks']
    OR app_data.contact_target_link_error(owner_id, (original->>'workspaceId')::uuid, (original->>'projectId')::uuid,
      (original->'targetLinks') || (corrected->'targetLinks')) IS DISTINCT FROM 'duplicate_contact_target' THEN
    RAISE EXCEPTION '0200 lost link differences or duplicate detection';
  END IF;
END
$fixture$;

\if :{?seed_0199_uuid_history}
COMMIT;
\else
ROLLBACK;
\endif

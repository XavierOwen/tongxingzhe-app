\set ON_ERROR_STOP on
\ir shared/database_state.sql
BEGIN;
SET LOCAL TIME ZONE 'UTC';

\if :{?seed_0217_legacy_sync_ids}
-- Reuse the six real commands accepted on 0216 and carried through 0217 by the preceding runner step.
DO $seed$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0217_sync_document_id_types' THEN
    RAISE EXCEPTION '0218 wrong baseline';
  END IF;
END
$seed$;
CREATE TABLE public.fixture_0217_legacy_sync_ids AS
SELECT pulled.*,feed.aggregate_id
FROM public.fixture_0216_sync_ids AS h
CROSS JOIN LATERAL app_data.pull_sync_changes(h.app_user_id,h.workspace_id,h.project_id,NULL,100) AS pulled
JOIN app_data.change_feed AS feed ON feed.cursor_token=pulled.server_cursor::uuid;
DO $seed$
BEGIN
  IF (SELECT count(*) FROM public.fixture_0217_legacy_sync_ids) <> 6 OR
    (SELECT count(*) FROM public.fixture_0217_legacy_sync_ids
      WHERE jsonb_typeof(typed_payload->'contactId')='number' OR jsonb_typeof(typed_payload->'draftId')='number') <> 4
  THEN RAISE EXCEPTION '0218 unexpected legacy feed'; END IF;
END
$seed$;
COMMIT;
\elif :{?check_0217_legacy_sync_ids}
DO $upgrade$
DECLARE
  actor record;
  expected jsonb;
  actual jsonb;
BEGIN
  SELECT * INTO STRICT actor FROM public.fixture_0216_sync_ids;
  IF (SELECT max(version) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0218_legacy_sync_id_projection'
    OR pg_temp.fixture_database_state() IS DISTINCT FROM actor.saved THEN RAISE EXCEPTION '0218 changed stored history'; END IF;
  SELECT jsonb_agg(jsonb_build_array(server_cursor,change_type,revision_number,
    CASE WHEN change_type='draft.upserted' THEN jsonb_set(typed_payload,'{draftId}',to_jsonb(aggregate_id))
      WHEN change_type IN ('contact.submitted','contact.revised','contact.voided')
        THEN jsonb_set(typed_payload,'{contactId}',to_jsonb(aggregate_id))
      ELSE typed_payload END) ORDER BY server_cursor) INTO expected
  FROM public.fixture_0217_legacy_sync_ids;
  SELECT jsonb_agg(jsonb_build_array(server_cursor,change_type,revision_number,typed_payload) ORDER BY server_cursor)
    INTO actual FROM app_data.pull_sync_changes(actor.app_user_id,actor.workspace_id,actor.project_id,NULL,100);
  IF actual IS DISTINCT FROM expected OR pg_temp.fixture_database_state() IS DISTINCT FROM actor.saved THEN
    RAISE EXCEPTION '0218 changed more than the four projected IDs';
  END IF;
END
$upgrade$;
ROLLBACK;
\else
DO $fixture$
DECLARE
  actor record;
  first_cursor text;
  second_cursor text;
  page record;
BEGIN
  SELECT * INTO STRICT actor FROM app_data.bootstrap_personal_context('https://synthetic-legacy-sync-ids.example.test','owner');
  INSERT INTO app_data.change_feed (app_user_id,workspace_id,project_id,aggregate_id,revision_number,change_type,change_payload)
  SELECT actor.app_user_id,actor.workspace_id,actor.project_id,id,1,'draft.upserted',payload
  FROM (VALUES
    (1,'42','{"draftId":42,"reachCount":42}'::jsonb),
    (2,'0042','{"draftId":"0042"}'::jsonb),
    (3,'43','{"draftId":42}'::jsonb)
  ) AS cases(position,id,payload) ORDER BY position;
  SELECT * INTO STRICT page FROM app_data.pull_sync_changes(actor.app_user_id,actor.workspace_id,actor.project_id,NULL,1);
  IF page.typed_payload IS DISTINCT FROM '{"draftId":"42","reachCount":42}'::jsonb THEN
    RAISE EXCEPTION '0218 legacy draft ID not projected %',page.typed_payload;
  END IF;
  first_cursor := page.server_cursor;
  SELECT * INTO STRICT page FROM app_data.pull_sync_changes(actor.app_user_id,actor.workspace_id,actor.project_id,first_cursor,1);
  IF page.typed_payload IS DISTINCT FROM '{"draftId":"0042"}'::jsonb THEN RAISE EXCEPTION '0218 changed a text ID'; END IF;
  second_cursor := page.server_cursor;
  SELECT * INTO STRICT page FROM app_data.pull_sync_changes(actor.app_user_id,actor.workspace_id,actor.project_id,second_cursor,1);
  IF page.typed_payload IS DISTINCT FROM '{"draftId":42}'::jsonb THEN RAISE EXCEPTION '0218 inferred a mismatched ID'; END IF;
END
$fixture$;
ROLLBACK;
\endif

\set ON_ERROR_STOP on
\ir database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

DO $fixture$
DECLARE
  expected_state jsonb;
  historical public.fixture_0192_channel_commands%ROWTYPE;
  result_document jsonb;
BEGIN
  SELECT saved.business_state INTO STRICT expected_state FROM public.fixture_0192_channel_state AS saved;
  IF (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0193_contact_channel_detail_whitespace'
    OR (SELECT count(*) FROM public.fixture_0192_channel_commands) <> 3
    OR pg_temp.fixture_database_state() IS DISTINCT FROM expected_state THEN
    RAISE EXCEPTION '0193 changed historical channel facts or receipts';
  END IF;

  FOR historical IN SELECT * FROM public.fixture_0192_channel_commands
  LOOP
    EXECUTE format('SELECT to_jsonb(result) FROM app_data.%I($1,$2,1,$3,''channel-detail-device'',$4,$5,$6) AS result',
      historical.writer)
      INTO STRICT result_document USING historical.actor, historical.writer, historical.command_type,
        historical.aggregate_id, historical.base_revision, historical.payload;
    IF result_document IS DISTINCT FROM historical.replay_result THEN
      RAISE EXCEPTION '0193 changed historical replay through %: %', historical.writer, result_document;
    END IF;
  END LOOP;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM expected_state THEN
    RAISE EXCEPTION '0193 historical channel replay changed rows';
  END IF;

  SELECT * INTO STRICT historical FROM public.fixture_0192_channel_commands
  WHERE writer = 'apply_contact_submit_v3';
  SELECT to_jsonb(result) INTO STRICT result_document FROM app_data.apply_contact_revise_v3(
    historical.actor, '0193-update-reach', 1, 'contact.revise.v1', 'channel-detail-device',
    historical.aggregate_id, 1, historical.payload || jsonb_build_object('reason', 'Update reach count', 'reachCount', 2)
  ) AS result;
  IF result_document->>'result_code' IS DISTINCT FROM 'accepted' OR NOT EXISTS (
    SELECT 1 FROM app_data.contacts AS changed
    WHERE changed.contact_id = historical.aggregate_id AND changed.current_revision = 2 AND changed.reach_count = 2
      AND changed.channel_detail = historical.payload->>'channelDetail'
  ) THEN
    RAISE EXCEPTION '0193 blocked changing another field of a historical contact: %', result_document;
  END IF;
END
$fixture$;

ROLLBACK;

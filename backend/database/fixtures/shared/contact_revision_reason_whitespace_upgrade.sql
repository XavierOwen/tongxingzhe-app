\set ON_ERROR_STOP on
\ir database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

DO $fixture$
DECLARE
  expected_state jsonb;
  historical public.fixture_0191_revision_reasons%ROWTYPE;
  replayed jsonb;
BEGIN
  SELECT saved.business_state INTO STRICT expected_state FROM public.fixture_0191_revision_reason_state AS saved;
  IF (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0192_contact_revision_reason_whitespace'
    OR (SELECT count(*) FROM public.fixture_0191_revision_reasons) <> 2
    OR pg_temp.fixture_database_state() IS DISTINCT FROM expected_state THEN
    RAISE EXCEPTION '0192 changed historical revisions or their receipts';
  END IF;

  FOR historical IN SELECT * FROM public.fixture_0191_revision_reasons
  LOOP
    EXECUTE format('SELECT to_jsonb(result) FROM app_data.%I($1,$2,1,$3,''revision-reason-device'',$4,$5,$6) AS result',
      historical.writer)
      INTO STRICT replayed USING historical.actor, historical.writer,
        historical.command_type, historical.contact_id, historical.base_revision, historical.payload;
    IF replayed IS DISTINCT FROM historical.replay_result THEN
      RAISE EXCEPTION '0192 changed exact historical replay through %: %', historical.writer, replayed;
    END IF;
  END LOOP;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM expected_state THEN
    RAISE EXCEPTION '0192 changed existing rows during historical replays';
  END IF;
END
$fixture$;

ROLLBACK;

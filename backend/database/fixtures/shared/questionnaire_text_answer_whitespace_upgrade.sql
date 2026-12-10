\set ON_ERROR_STOP on
\ir database_state.sql

BEGIN;
SET LOCAL TIME ZONE 'UTC';

DO $fixture$
DECLARE
  expected_state jsonb;
  historical_command public.fixture_0188_text_answer_commands%ROWTYPE;
  replay_document jsonb;
BEGIN
  SELECT saved.business_state INTO STRICT expected_state FROM public.fixture_0188_text_answer_state AS saved;
  IF (SELECT max(version) FROM app_migrations.schema_migrations)
    IS DISTINCT FROM '0189_questionnaire_text_answer_whitespace'
    OR (SELECT count(*) FROM public.fixture_0188_text_answer_commands) <> 4
    OR pg_temp.fixture_database_state() IS DISTINCT FROM expected_state THEN
    RAISE EXCEPTION '0189 changed the pre-existing questionnaire, answers, drafts, or receipts';
  END IF;

  FOR historical_command IN SELECT * FROM public.fixture_0188_text_answer_commands
  LOOP
    EXECUTE format('SELECT to_jsonb(result) FROM app_data.%I($1,$2,1,$3,''text-answer-device'',$4,$5,$6) AS result',
      historical_command.writer)
      INTO STRICT replay_document USING historical_command.actor, historical_command.command_id,
        historical_command.command_type, historical_command.aggregate_id, historical_command.base_revision,
        historical_command.payload;
    IF replay_document IS DISTINCT FROM historical_command.replay_result THEN
      RAISE EXCEPTION '0189 changed exact historical replay through %: %',
        historical_command.writer, replay_document;
    END IF;
  END LOOP;
  IF pg_temp.fixture_database_state() IS DISTINCT FROM expected_state THEN
    RAISE EXCEPTION '0189 historical answer replay changed existing rows';
  END IF;
END
$fixture$;

ROLLBACK;

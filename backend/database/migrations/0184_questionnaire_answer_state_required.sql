-- Missing and JSON-null states both extract as SQL NULL, not a valid answer state.
DO $answer_state$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  source text;
  old_check text := '    IF state_value NOT IN (';
  checked_state text := '    IF state_value IS NULL OR state_value NOT IN (';
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_data.questionnaire_answer_errors_v1(uuid,jsonb,boolean)'::regprocedure;
  IF length(original.prosrc) - length(replace(original.prosrc, old_check, '')) <> length(old_check) THEN
    RAISE EXCEPTION '0184 questionnaire answer state validation drift';
  END IF;
  source := replace(original.prosrc, old_check, checked_state);
  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, source);
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc changed
    WHERE changed.oid = original.oid
      AND to_jsonb(changed) - 'prosrc' = to_jsonb(original) - 'prosrc'
      AND changed.prosrc = source
  ) THEN
    RAISE EXCEPTION '0184 questionnaire answer state validator metadata drift';
  END IF;
END
$answer_state$;

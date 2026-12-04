-- Answer validation trims outer spaces before looking up a published question ID.
DO $question_ids$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  source text;
  range_check text := $anchor$        WHERE item->>'number_kind' = 'integer'
          AND ceil((item->>'minimum')::numeric) > floor((item->>'maximum')::numeric)$anchor$;
  question_checks text := $checks$        WHERE item->>'question_id' <> btrim(item->>'question_id')
          OR (item->>'number_kind' = 'integer'
            AND ceil((item->>'minimum')::numeric) > floor((item->>'maximum')::numeric))$checks$;
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_data.publish_questionnaire_draft(uuid,uuid,uuid,uuid,integer,text,text)'::regprocedure;

  IF length(original.prosrc) - length(replace(original.prosrc, range_check, '')) <> length(range_check) THEN
    RAISE EXCEPTION '0181 questionnaire publication range check drift';
  END IF;

  source := replace(original.prosrc, range_check, question_checks);
  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, source);

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc changed
    WHERE changed.oid = original.oid
      AND to_jsonb(changed) - 'prosrc' = to_jsonb(original) - 'prosrc'
      AND changed.prosrc = source
  ) THEN
    RAISE EXCEPTION '0181 questionnaire publication function metadata drift';
  END IF;
END
$question_ids$;

-- Questionnaire readers trim outer spaces before exposing stable option IDs.
DO $option_ids$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  source text;
  id_check text := $anchor$        WHERE item->>'question_id' <> btrim(item->>'question_id')$anchor$;
  option_check text := $check$
          OR EXISTS (
            SELECT 1 FROM jsonb_array_elements(COALESCE(item->'options', '[]'::jsonb)) AS options(option_value)
            WHERE option_value->>'option_id' <> btrim(option_value->>'option_id')
          )$check$;
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_data.publish_questionnaire_draft(uuid,uuid,uuid,uuid,integer,text,text)'::regprocedure;

  IF length(original.prosrc) - length(replace(original.prosrc, id_check, '')) <> length(id_check) THEN
    RAISE EXCEPTION '0186 questionnaire publication ID check drift';
  END IF;

  source := replace(original.prosrc, id_check, id_check || option_check);
  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, source);

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc changed
    WHERE changed.oid = original.oid
      AND to_jsonb(changed) - 'prosrc' = to_jsonb(original) - 'prosrc'
      AND changed.prosrc = source
  ) THEN
    RAISE EXCEPTION '0186 questionnaire publication function metadata drift';
  END IF;
END
$option_ids$;

-- Reject newly published ranges with no possible integer answer while keeping old drafts editable.
DO $integer_range$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  source text;
  definition_check text := $anchor$      OR NOT app_data.questionnaire_questions_definition_valid(
        draft_row.definition->'questions'
      )$anchor$;
  integer_range_check text := $check$
      OR EXISTS (
        SELECT 1 FROM jsonb_array_elements(draft_row.definition->'questions') AS entries(item)
        WHERE item->>'number_kind' = 'integer'
          AND ceil((item->>'minimum')::numeric) > floor((item->>'maximum')::numeric)
      )$check$;
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_data.publish_questionnaire_draft(uuid,uuid,uuid,uuid,integer,text,text)'::regprocedure;

  IF length(original.prosrc) - length(replace(original.prosrc, definition_check, '')) <> length(definition_check) THEN
    RAISE EXCEPTION '0178 questionnaire publication definition check drift';
  END IF;

  source := replace(original.prosrc, definition_check, definition_check || integer_range_check);
  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, source);

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc changed
    WHERE changed.oid = original.oid
      AND to_jsonb(changed) - 'prosrc' = to_jsonb(original) - 'prosrc'
      AND changed.prosrc = source
  ) THEN
    RAISE EXCEPTION '0178 questionnaire publication function metadata drift';
  END IF;
END
$integer_range$;

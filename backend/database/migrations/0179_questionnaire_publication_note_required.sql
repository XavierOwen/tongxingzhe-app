-- Require a note only when creating a published version, so old requests can replay.
DO $publication_note$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  source text;
  draft_check text := $anchor$    IF jsonb_array_length(draft_row.definition->'questions') = 0$anchor$;
  note_check text := $check$    IF normalized_note IS NULL THEN
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'invalid publication';
    END IF;
$check$;
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_data.publish_questionnaire_draft(uuid,uuid,uuid,uuid,integer,text,text)'::regprocedure;

  IF length(original.prosrc) - length(replace(original.prosrc, draft_check, '')) <> length(draft_check) THEN
    RAISE EXCEPTION '0179 questionnaire publication draft check drift';
  END IF;

  source := replace(original.prosrc, draft_check, note_check || draft_check);
  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, source);

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc changed
    WHERE changed.oid = original.oid
      AND to_jsonb(changed) - 'prosrc' = to_jsonb(original) - 'prosrc'
      AND changed.prosrc = source
  ) THEN
    RAISE EXCEPTION '0179 questionnaire publication function metadata drift';
  END IF;
END
$publication_note$;

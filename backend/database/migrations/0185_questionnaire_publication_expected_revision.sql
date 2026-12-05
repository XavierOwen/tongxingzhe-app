-- Require a revision only when creating a published version.
DO $publication_revision$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  source text;
  revision_check text := $anchor$    IF draft_row.revision <> expected_revision THEN$anchor$;
  required_revision text := $check$    IF expected_revision IS NULL THEN
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'invalid publication';
    ELSIF draft_row.revision <> expected_revision THEN$check$;
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_data.publish_questionnaire_draft(uuid,uuid,uuid,uuid,integer,text,text)'::regprocedure;

  IF length(original.prosrc) - length(replace(original.prosrc, revision_check, '')) <> length(revision_check) THEN
    RAISE EXCEPTION '0185 questionnaire publication revision check drift';
  END IF;

  source := replace(original.prosrc, revision_check, required_revision);
  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, source);

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc changed
    WHERE changed.oid = original.oid
      AND to_jsonb(changed) - 'prosrc' = to_jsonb(original) - 'prosrc'
      AND changed.prosrc = source
  ) THEN
    RAISE EXCEPTION '0185 questionnaire publication function metadata drift';
  END IF;
END
$publication_revision$;

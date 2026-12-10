-- An optional number unit must contain displayable text when supplied at first publication.
DO $number_unit$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  revised_source text;
  definition_anchor constant text := $anchor$          OR item->>'question_id' <>$anchor$;
  unit_check constant text := $check$          OR (item->>'type' = 'number' AND pg_catalog.btrim(item->>'unit',
            U&'\0009\000A\000B\000C\000D\0020\0085\00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\2028\2029\202F\205F\3000\FEFF') = '')
$check$;
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_data.publish_questionnaire_draft(uuid,uuid,uuid,uuid,integer,text,text)'::regprocedure;

  IF length(original.prosrc) - length(replace(original.prosrc, definition_anchor, '')) <> length(definition_anchor) THEN
    RAISE EXCEPTION '0191 questionnaire number unit check drift';
  END IF;
  revised_source := replace(original.prosrc, definition_anchor, unit_check || definition_anchor);
  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, revised_source);

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc AS updated
    WHERE updated.oid = original.oid
      AND to_jsonb(updated) - 'prosrc' = to_jsonb(original) - 'prosrc'
      AND updated.prosrc = revised_source
  ) THEN
    RAISE EXCEPTION '0191 questionnaire publication function metadata drift';
  END IF;
END
$number_unit$;

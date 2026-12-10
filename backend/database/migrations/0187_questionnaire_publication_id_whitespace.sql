-- Reject IDs whose boundary whitespace the application parsers remove.
DO $questionnaire_ids$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  revised_source text;
  id_expression text;
  original_trim text;
  whitespace_expression constant text :=
    $chars$U&'\0009\000A\000B\000C\000D\0020\0085\00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\2028\2029\202F\205F\3000\FEFF'$chars$;
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_data.publish_questionnaire_draft(uuid,uuid,uuid,uuid,integer,text,text)'::regprocedure;
  revised_source := original.prosrc;

  FOREACH id_expression IN ARRAY ARRAY[$id$item->>'question_id'$id$, $id$option_value->>'option_id'$id$]
  LOOP
    original_trim := format('btrim(%s)', id_expression);
    IF length(revised_source) - length(replace(revised_source, original_trim, '')) <> length(original_trim) THEN
      RAISE EXCEPTION '0187 questionnaire identifier trim check drift: %', id_expression;
    END IF;
    revised_source := replace(revised_source, original_trim,
      format('pg_catalog.btrim(%s, %s)', id_expression, whitespace_expression));
  END LOOP;

  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, revised_source);

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc AS updated
    WHERE updated.oid = original.oid
      AND to_jsonb(updated) - 'prosrc' = to_jsonb(original) - 'prosrc'
      AND updated.prosrc = revised_source
  ) THEN
    RAISE EXCEPTION '0187 questionnaire publication function metadata drift';
  END IF;
END
$questionnaire_ids$;

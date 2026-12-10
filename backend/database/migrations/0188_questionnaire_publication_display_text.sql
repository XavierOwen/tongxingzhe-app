-- Fresh publications need prompts and option labels that remain nonempty after application trimming.
DO $questionnaire_display_text$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  revised_source text;
  whitespace_expression constant text :=
    $chars$U&'\0009\000A\000B\000C\000D\0020\0085\00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\2028\2029\202F\205F\3000\FEFF'$chars$;
  prompt_anchor constant text := $anchor$        WHERE item->>'question_id' <>$anchor$;
  label_anchor constant text := $anchor$            WHERE option_value->>'option_id' <>$anchor$;
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_data.publish_questionnaire_draft(uuid,uuid,uuid,uuid,integer,text,text)'::regprocedure;

  IF length(original.prosrc) - length(replace(original.prosrc, prompt_anchor, '')) <> length(prompt_anchor)
    OR length(original.prosrc) - length(replace(original.prosrc, label_anchor, '')) <> length(label_anchor) THEN
    RAISE EXCEPTION '0188 questionnaire display-text check drift';
  END IF;

  revised_source := replace(original.prosrc, prompt_anchor, format($guard$        WHERE pg_catalog.btrim(item->>'prompt', %s) = ''
          OR item->>'question_id' <>$guard$, whitespace_expression));
  revised_source := replace(revised_source, label_anchor, format($guard$            WHERE pg_catalog.btrim(option_value->>'label', %s) = ''
              OR option_value->>'option_id' <>$guard$, whitespace_expression));
  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, revised_source);

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc AS updated
    WHERE updated.oid = original.oid
      AND to_jsonb(updated) - 'prosrc' = to_jsonb(original) - 'prosrc'
      AND updated.prosrc = revised_source
  ) THEN
    RAISE EXCEPTION '0188 questionnaire publication function metadata drift';
  END IF;
END
$questionnaire_display_text$;

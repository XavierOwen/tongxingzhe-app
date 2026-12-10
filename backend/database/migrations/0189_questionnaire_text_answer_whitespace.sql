-- Match application blank-text validation without normalizing stored answers.
DO $text_answer$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  revised_source text;
  space_only constant text := $anchor$length(btrim(answer_row->>'value')) = 0$anchor$;
  whitespace_only constant text :=
    $check$pg_catalog.btrim(answer_row->>'value',
          U&'\0009\000A\000B\000C\000D\0020\0085\00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\2028\2029\202F\205F\3000\FEFF') = ''$check$;
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_data.questionnaire_answer_errors_v1(uuid,jsonb,boolean)'::regprocedure;

  IF length(original.prosrc) - length(replace(original.prosrc, space_only, '')) <> length(space_only) THEN
    RAISE EXCEPTION '0189 questionnaire text answer check drift';
  END IF;

  revised_source := replace(original.prosrc, space_only, whitespace_only);
  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, revised_source);

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc AS updated
    WHERE updated.oid = original.oid
      AND to_jsonb(updated) - ARRAY['prosrc', 'proargdefaults']
        = to_jsonb(original) - ARRAY['prosrc', 'proargdefaults']
      -- A restored function can have different parser offsets in the same default.
      AND regexp_replace(updated.proargdefaults::text, ':location -?[0-9]+', ':location 0', 'g')
        = regexp_replace(original.proargdefaults::text, ':location -?[0-9]+', ':location 0', 'g')
      AND updated.prosrc = revised_source
  ) THEN
    RAISE EXCEPTION '0189 questionnaire answer validator metadata drift';
  END IF;
END
$text_answer$;

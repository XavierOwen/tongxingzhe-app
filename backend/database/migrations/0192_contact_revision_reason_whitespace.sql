-- A new correction or void needs a reason with visible text.
DO $revision_reason$
DECLARE
  target regprocedure;
  original pg_catalog.pg_proc%ROWTYPE;
  revised_source text;
  prior_check constant text := $anchor$    OR reason_value IS NULL$anchor$;
  visible_reason_check constant text := $check$    OR reason_value IS NULL
    OR pg_catalog.btrim(reason_value,
      U&'\0009\000A\000B\000C\000D\0020\0085\00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\2028\2029\202F\205F\3000\FEFF') = ''$check$;
BEGIN
  FOREACH target IN ARRAY ARRAY[
    'app_data.apply_contact_revision_command(uuid,text,integer,text,text,text,integer,jsonb,text)'::regprocedure,
    'app_data.apply_contact_void_v2(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure
  ]
  LOOP
    SELECT * INTO STRICT original FROM pg_catalog.pg_proc WHERE oid = target;
    IF length(original.prosrc) - length(replace(original.prosrc, prior_check, '')) <> length(prior_check) THEN
      RAISE EXCEPTION '0192 contact revision reason check drift: %', target;
    END IF;
    revised_source := replace(original.prosrc, prior_check, visible_reason_check);
    EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, revised_source);

    IF NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_proc AS updated
      WHERE updated.oid = original.oid
        AND to_jsonb(updated) - 'prosrc' = to_jsonb(original) - 'prosrc'
        AND updated.prosrc = revised_source
    ) THEN
      RAISE EXCEPTION '0192 contact revision function metadata drift: %', target;
    END IF;
  END LOOP;
END
$revision_reason$;

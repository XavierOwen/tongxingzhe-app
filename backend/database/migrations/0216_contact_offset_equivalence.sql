-- The parser admits only explicit ISO offsets. Pin settings so comparison never depends on the session.
CREATE FUNCTION app_private.contact_occurrence_comparison_v1(value text)
RETURNS jsonb
LANGUAGE plpgsql
IMMUTABLE STRICT
SET search_path = pg_catalog
SET DateStyle = 'ISO, YMD'
SET TimeZone = 'UTC'
AS $function$
BEGIN
  -- Epoch alone would round distinct sub-microsecond fractions to the same timestamp.
  RETURN jsonb_build_array(
    extract(epoch FROM app_private.contact_occurrence_instant_v1(value)),
    rtrim(COALESCE(substring(value FROM '[.]([0-9]+)'),''),'0')
  );
EXCEPTION WHEN data_exception THEN
  -- Keep old local or unparseable times comparable only by their original text.
  RETURN to_jsonb(value);
END
$function$;

REVOKE ALL ON FUNCTION app_private.contact_occurrence_comparison_v1(text) FROM PUBLIC, tongxingzhe_runtime;

DO $offset_equivalence$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  revised_source text;
  anchor constant text := $old$regexp_replace(snapshot->>'occurredAtUtc',
        '(\.[0-9]*[1-9])0+Z$|\.0+Z$', E'\\1Z')$old$;
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_data.contact_revision_comparison_value(jsonb,text)'::regprocedure;
  IF length(original.prosrc) - length(replace(original.prosrc,anchor,'')) <> length(anchor) THEN
    RAISE EXCEPTION '0216 occurrence comparison drift';
  END IF;
  revised_source := replace(original.prosrc,anchor,
    $new$app_private.contact_occurrence_comparison_v1(snapshot->>'occurredAtUtc')$new$);
  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid),original.prosrc,revised_source);
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc AS updated
    WHERE updated.oid = original.oid AND updated.prosrc = revised_source
      AND to_jsonb(updated) - 'prosrc' = to_jsonb(original) - 'prosrc'
  ) THEN
    RAISE EXCEPTION '0216 comparison metadata drift';
  END IF;
END
$offset_equivalence$;

-- A correction or void must supply a reason as JSON text before extraction can coerce it.
DO $reason_type$
DECLARE
  target regprocedure;
  original pg_catalog.pg_proc%ROWTYPE;
  anchor text;
  updated_source text;
  type_check constant text := $check$    OR jsonb_typeof(typed_payload->'reason') NOT IN ('string', 'null')$check$;
BEGIN
  FOREACH target IN ARRAY ARRAY[
    'app_data.apply_contact_revision_command(uuid,text,integer,text,text,text,integer,jsonb,text)'::regprocedure,
    'app_data.apply_contact_void_v2(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure,
    'app_data.apply_contact_revise(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure
  ] LOOP
    SELECT * INTO STRICT original FROM pg_catalog.pg_proc WHERE oid = target;
    -- Route stale corrections with a non-text reason to the strict validator instead of creating a conflict.
    anchor := CASE original.proname
      WHEN 'apply_contact_revise' THEN $anchor$    OR jsonb_typeof(typed_payload->'answers') <> 'array'$anchor$
      ELSE '    OR reason_value IS NULL'
    END;
    IF length(original.prosrc) - length(replace(original.prosrc, anchor, '')) <> length(anchor) THEN
      RAISE EXCEPTION '0205 reason writer drift: %', target;
    END IF;
    updated_source := replace(original.prosrc, anchor, anchor || E'\n' || type_check);
    EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, updated_source);
    IF NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_proc AS updated
      WHERE updated.oid = original.oid AND updated.prosrc = updated_source
        AND to_jsonb(updated) - 'prosrc' = to_jsonb(original) - 'prosrc'
    ) THEN
      RAISE EXCEPTION '0205 reason writer metadata drift: %', target;
    END IF;
  END LOOP;
END
$reason_type$;

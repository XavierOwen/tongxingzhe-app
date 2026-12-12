-- Check the JSON type before ->> can turn an object, array, number or boolean into text.
-- Keep the existing missing/null checks and the device's original string identifier.
DO $zone_type$
DECLARE
  target regprocedure;
  original pg_catalog.pg_proc%ROWTYPE;
  anchor text;
  revised_source text;
  guard constant text := $guard$IF jsonb_typeof(typed_payload->'occurredTimeZone') NOT IN ('string', 'null')%s THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'contact occurrence time zone must be text';
  END IF;

  $guard$;
  -- Only a correction may carry forward the exact value stored by a legacy writer.
  unchanged constant text := $legacy$
    AND NOT EXISTS (
      SELECT 1 FROM app_data.contact_revisions AS prior
      WHERE prior.contact_id = current_contact.contact_id
        AND prior.revision_number = current_contact.current_revision
        AND (prior.snapshot->'occurredTimeZone')::text = (typed_payload->'occurredTimeZone')::text
    )$legacy$;
BEGIN
  FOREACH target IN ARRAY ARRAY[
    'app_data.apply_contact_submit_without_attempt(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure,
    'app_data.apply_contact_attempt_submit(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure,
    'app_data.apply_contact_revision_command(uuid,text,integer,text,text,text,integer,jsonb,text)'::regprocedure
  ] LOOP
    SELECT * INTO STRICT original FROM pg_catalog.pg_proc WHERE oid = target;
    anchor := CASE original.proname
      WHEN 'apply_contact_submit_without_attempt' THEN 'INSERT INTO app_data.contacts ('
      WHEN 'apply_contact_attempt_submit' THEN 'INSERT INTO app_data.contact_attempts ('
      ELSE E'UPDATE app_data.contacts\n    SET occurred_at_utc ='
    END;
    IF length(original.prosrc) - length(replace(original.prosrc, anchor, '')) <> length(anchor) THEN
      RAISE EXCEPTION '0204 occurrence writer drift: %', target;
    END IF;
    revised_source := replace(original.prosrc, anchor,
      format(guard, CASE WHEN original.proname = 'apply_contact_revision_command' THEN unchanged ELSE '' END) || anchor);
    EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, revised_source);
    IF NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_proc AS updated
      WHERE updated.oid = original.oid AND updated.prosrc = revised_source
        AND to_jsonb(updated) - 'prosrc' = to_jsonb(original) - 'prosrc'
    ) THEN
      RAISE EXCEPTION '0204 occurrence writer metadata drift: %', target;
    END IF;
  END LOOP;
END
$zone_type$;

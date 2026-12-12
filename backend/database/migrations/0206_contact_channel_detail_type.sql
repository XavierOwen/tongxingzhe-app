-- Reject non-text details before projection can coerce them or a conflict can store them.
DO $detail_type$
DECLARE
  target regprocedure;
  original pg_catalog.pg_proc%ROWTYPE;
  anchor text;
  carry_forward text;
  updated_source text;
  guard constant text := $guard$IF jsonb_typeof(typed_payload->'channelDetail') NOT IN ('string', 'null')%s THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'contact channel detail must be text';
  END IF;

  $guard$;
  current_detail constant text := $current$
    AND NOT EXISTS (
      SELECT 1 FROM app_data.contact_revisions AS prior
      WHERE prior.contact_id = current_contact.contact_id
        AND prior.revision_number = current_contact.current_revision
        AND (prior.snapshot->'channelDetail')::text = (typed_payload->'channelDetail')::text
    )$current$;
  base_detail constant text := $base$
    AND (base_snapshot_value->'channelDetail')::text IS DISTINCT FROM (typed_payload->'channelDetail')::text$base$;
BEGIN
  FOREACH target IN ARRAY ARRAY[
    'app_data.apply_contact_submit_without_attempt(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure,
    'app_data.apply_contact_attempt_submit(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure,
    'app_data.apply_contact_revision_command(uuid,text,integer,text,text,text,integer,jsonb,text)'::regprocedure,
    'app_data.apply_contact_revise(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure
  ] LOOP
    SELECT * INTO STRICT original FROM pg_catalog.pg_proc WHERE oid = target;
    anchor := CASE original.proname
      WHEN 'apply_contact_submit_without_attempt' THEN 'INSERT INTO app_data.contacts ('
      WHEN 'apply_contact_attempt_submit' THEN 'INSERT INTO app_data.contact_attempts ('
      WHEN 'apply_contact_revise' THEN 'proposed_changed_fields := app_data.contact_revision_changed_fields('
      ELSE E'UPDATE app_data.contacts\n    SET occurred_at_utc ='
    END;
    carry_forward := CASE original.proname
      WHEN 'apply_contact_revise' THEN base_detail
      WHEN 'apply_contact_revision_command' THEN current_detail
      ELSE ''
    END;
    IF length(original.prosrc) - length(replace(original.prosrc, anchor, '')) <> length(anchor) THEN
      RAISE EXCEPTION '0206 channel detail writer drift: %', target;
    END IF;
    updated_source := replace(original.prosrc, anchor, format(guard, carry_forward) || anchor);
    EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, updated_source);
    IF NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_proc AS updated
      WHERE updated.oid = original.oid AND updated.prosrc = updated_source
        AND to_jsonb(updated) - 'prosrc' = to_jsonb(original) - 'prosrc'
    ) THEN
      RAISE EXCEPTION '0206 channel detail writer metadata drift: %', target;
    END IF;
  END LOOP;
END
$detail_type$;

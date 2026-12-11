-- A local timestamp, relative date or infinity cannot identify an actual occurrence.
CREATE FUNCTION app_private.contact_occurrence_instant_v1(value text)
RETURNS timestamptz
LANGUAGE plpgsql
STABLE STRICT
SET search_path = pg_catalog
AS $function$
BEGIN
  IF value !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}[Tt ][0-9]{2}:[0-9]{2}(:[0-9]{2}([.][0-9]+)?)?([Zz]|[+-][0-9]{2}(:?[0-9]{2}(:[0-9]{2})?)?)$' THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'contact occurrence requires an explicit instant';
  END IF;
  RETURN value::timestamptz;
END
$function$;

REVOKE ALL ON FUNCTION app_private.contact_occurrence_instant_v1(text) FROM PUBLIC, tongxingzhe_runtime;

DO $occurrence$
DECLARE
  target regprocedure;
  original pg_catalog.pg_proc%ROWTYPE;
  revised_source text;
  cast_expression constant text := $cast$(typed_payload->>'occurredAtUtc')::timestamptz$cast$;
  new_instant constant text := $new$app_private.contact_occurrence_instant_v1(typed_payload->>'occurredAtUtc')$new$;
  -- Reinterpreting an old zone-less string during an unrelated edit could move the contact.
  revised_instant constant text := $revised$CASE
          WHEN typed_payload->>'occurredAtUtc' = (
            SELECT prior.snapshot->>'occurredAtUtc' FROM app_data.contact_revisions AS prior
            WHERE prior.contact_id = current_contact.contact_id AND prior.revision_number = current_contact.current_revision
          ) THEN current_contact.occurred_at_utc
          ELSE app_private.contact_occurrence_instant_v1(typed_payload->>'occurredAtUtc')
        END$revised$;
BEGIN
  FOREACH target IN ARRAY ARRAY[
    'app_data.apply_contact_submit_without_attempt(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure,
    'app_data.apply_contact_attempt_submit(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure,
    'app_data.apply_contact_revision_command(uuid,text,integer,text,text,text,integer,jsonb,text)'::regprocedure
  ] LOOP
    SELECT * INTO STRICT original FROM pg_catalog.pg_proc WHERE oid = target;
    IF length(original.prosrc) - length(replace(original.prosrc, cast_expression, '')) <> length(cast_expression) THEN
      RAISE EXCEPTION '0202 occurrence cast drift: %', target;
    END IF;
    revised_source := replace(original.prosrc, cast_expression,
      CASE WHEN original.proname = 'apply_contact_revision_command' THEN revised_instant ELSE new_instant END);
    EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, revised_source);
    IF NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_proc AS updated
      WHERE updated.oid = original.oid AND updated.prosrc = revised_source
        AND to_jsonb(updated) - 'prosrc' = to_jsonb(original) - 'prosrc'
    ) THEN
      RAISE EXCEPTION '0202 occurrence writer metadata drift: %', target;
    END IF;
  END LOOP;
END
$occurrence$;

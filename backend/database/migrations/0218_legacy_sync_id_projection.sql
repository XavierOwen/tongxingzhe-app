-- A legacy JSON number is unambiguous only when it spells the exact stored aggregate key.
CREATE FUNCTION app_private.project_legacy_sync_id_v1(document jsonb, event_type text, aggregate_key text)
RETURNS jsonb
LANGUAGE plpgsql
IMMUTABLE STRICT
SET search_path = pg_catalog
AS $function$
DECLARE
  field_name text := CASE
    WHEN event_type = 'draft.upserted' THEN 'draftId'
    WHEN event_type IN ('contact.submitted','contact.revised','contact.voided') THEN 'contactId'
  END;
BEGIN
  IF jsonb_typeof(document->field_name) = 'number' AND document->>field_name = aggregate_key THEN
    RETURN jsonb_set(document,ARRAY[field_name],to_jsonb(aggregate_key),false);
  END IF;
  RETURN document;
END
$function$;

REVOKE ALL ON FUNCTION app_private.project_legacy_sync_id_v1(jsonb,text,text) FROM PUBLIC, tongxingzhe_runtime;

DO $projection$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  revised_source text;
  anchor constant text := $old$COALESCE(
      feed.change_payload,
      revision_row.snapshot || jsonb_build_object(
        'firstSubmittedAtUtc', contact_row.first_submitted_at_utc
      )
    )$old$;
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_data.pull_sync_changes(uuid,uuid,uuid,text,integer)'::regprocedure;
  IF length(original.prosrc) - length(replace(original.prosrc,anchor,'')) <> length(anchor) THEN
    RAISE EXCEPTION '0218 sync projection drift';
  END IF;
  revised_source := replace(original.prosrc,anchor,
    'app_private.project_legacy_sync_id_v1(' || anchor || ', feed.change_type, feed.aggregate_id)');
  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid),original.prosrc,revised_source);
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc AS updated WHERE updated.oid = original.oid AND updated.prosrc = revised_source
      AND to_jsonb(updated) - 'prosrc' = to_jsonb(original) - 'prosrc'
  ) THEN
    RAISE EXCEPTION '0218 sync reader metadata drift';
  END IF;
END
$projection$;

CREATE FUNCTION app_private.remote_contact_has_physical_location_v1(snapshot jsonb)
RETURNS boolean
LANGUAGE sql
IMMUTABLE STRICT
SET search_path = pg_catalog
AS $function$
  SELECT snapshot->>'channel' IN ('voice_call', 'video_call', 'instant_text', 'asynchronous_message')
    AND snapshot#>>'{location,kind}' IN ('pending_resolution', 'resolved');
$function$;

REVOKE ALL ON FUNCTION app_private.remote_contact_has_physical_location_v1(jsonb)
  FROM PUBLIC, tongxingzhe_runtime;

-- Check the final channel/location pair, including corrections merged from two devices.
CREATE FUNCTION app_private.require_remote_contact_location()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog
AS $function$
BEGIN
  -- Preserve historical observations on unrelated edits and voids.
  IF NEW.revision_number > 1 AND EXISTS (
    SELECT 1 FROM app_data.contact_revisions AS previous
    WHERE previous.contact_id = NEW.contact_id
      AND previous.revision_number = NEW.revision_number - 1
      AND previous.snapshot->>'channel' = NEW.snapshot->>'channel'
      AND app_data.contact_revision_comparison_value(previous.snapshot, 'location')
        = app_data.contact_revision_comparison_value(NEW.snapshot, 'location')
  ) THEN
    RETURN NEW;
  END IF;
  RAISE EXCEPTION USING ERRCODE = '23514',
    MESSAGE = 'remote contact requires a not-applicable location',
    SCHEMA = TG_TABLE_SCHEMA, TABLE = TG_TABLE_NAME, CONSTRAINT = 'remote_contact_location_valid';
END
$function$;

REVOKE ALL ON FUNCTION app_private.require_remote_contact_location()
  FROM PUBLIC, tongxingzhe_runtime;

CREATE TRIGGER remote_contact_location_valid
BEFORE INSERT ON app_data.contact_revisions
FOR EACH ROW WHEN (app_private.remote_contact_has_physical_location_v1(NEW.snapshot))
EXECUTE FUNCTION app_private.require_remote_contact_location();

-- Two individually valid edits can combine into an invalid channel/location pair.
-- Preserve both snapshots through the existing conflict and receipt path.
DO $merge$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  revised_source text;
  strict_write constant text := $write$    RETURN QUERY SELECT *
    FROM app_data.apply_contact_revise_strict(
      trusted_app_user_id, client_command_id, client_protocol_version,
      client_command_type, client_device_id, client_aggregate_id,
      current_contact.current_revision, merged_payload
    );
    RETURN;$write$;
  cross_check constant text := $check$    IF (
      ('channel' = ANY(proposed_changed_fields) AND 'location' = ANY(server_changed_fields))
      OR ('location' = ANY(proposed_changed_fields) AND 'channel' = ANY(server_changed_fields))
    ) AND (
      app_private.remote_contact_has_physical_location_v1(merged_payload)
      OR (merged_payload->>'channel' = 'face_to_face' AND merged_payload#>>'{location,kind}' = 'not_applicable')
    ) THEN
      overlapping_fields := ARRAY['channel', 'location'];
    ELSE
$check$;
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_data.apply_contact_revise(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure;
  IF length(original.prosrc) - length(replace(original.prosrc, strict_write, '')) <> length(strict_write) THEN
    RAISE EXCEPTION '0199 automatic contact revision merge drift';
  END IF;
  revised_source := replace(original.prosrc, strict_write, cross_check || strict_write || E'\n    END IF;');
  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, revised_source);
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc AS updated
    WHERE updated.oid = original.oid AND updated.prosrc = revised_source
      AND to_jsonb(updated) - 'prosrc' = to_jsonb(original) - 'prosrc'
  ) THEN
    RAISE EXCEPTION '0199 revision function metadata drift';
  END IF;
END
$merge$;

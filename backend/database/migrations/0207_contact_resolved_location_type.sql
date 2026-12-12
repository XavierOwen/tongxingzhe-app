CREATE FUNCTION app_private.contact_resolved_location_has_changed_nontext_v1(location jsonb, prior_location jsonb)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SET search_path = pg_catalog
AS $function$
  SELECT location->>'kind' = 'resolved' AND EXISTS (
    SELECT 1
    FROM unnest(ARRAY['placeName', 'smallestRegionId', 'regionTreeVersion']) AS fields(field)
    WHERE jsonb_typeof(location->field) NOT IN ('string', 'null')
      AND (location->field)::text IS DISTINCT FROM (prior_location->field)::text
  );
$function$;

REVOKE ALL ON FUNCTION app_private.contact_resolved_location_has_changed_nontext_v1(jsonb, jsonb)
  FROM PUBLIC, tongxingzhe_runtime;

CREATE FUNCTION app_private.require_resolved_contact_location_text()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog
AS $function$
DECLARE
  location jsonb := NEW.snapshot->'location';
  prior_location jsonb;
BEGIN
  IF app_private.contact_resolved_location_has_changed_nontext_v1(location, NULL) THEN
    IF NEW.revision_number > 1 THEN
      SELECT prior.snapshot->'location' INTO prior_location
      FROM app_data.contact_revisions AS prior
      WHERE prior.contact_id = NEW.contact_id AND prior.revision_number = NEW.revision_number - 1;
    END IF;
    IF app_private.contact_resolved_location_has_changed_nontext_v1(location, prior_location) THEN
      RAISE EXCEPTION USING ERRCODE = '23514', MESSAGE = 'resolved contact location fields must be text';
    END IF;
  END IF;
  RETURN NEW;
END
$function$;

REVOKE ALL ON FUNCTION app_private.require_resolved_contact_location_text()
  FROM PUBLIC, tongxingzhe_runtime;

CREATE TRIGGER contact_revision_resolved_location_text
BEFORE INSERT ON app_data.contact_revisions
FOR EACH ROW WHEN (NEW.snapshot#>>'{location,kind}' = 'resolved')
EXECUTE FUNCTION app_private.require_resolved_contact_location_text();

-- A stale proposal can persist before a new revision reaches the trigger.
DO $location_type$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  revised_source text;
  anchor constant text := 'proposed_changed_fields := app_data.contact_revision_changed_fields(';
  guard constant text := $guard$IF app_private.contact_resolved_location_has_changed_nontext_v1(
    typed_payload->'location', base_snapshot_value->'location'
  ) THEN
    RAISE EXCEPTION USING ERRCODE = '23514', MESSAGE = 'resolved contact location fields must be text';
  END IF;

  $guard$;
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_data.apply_contact_revise(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure;
  IF length(original.prosrc) - length(replace(original.prosrc, anchor, '')) <> length(anchor) THEN
    RAISE EXCEPTION '0207 contact revision writer drift';
  END IF;
  revised_source := replace(original.prosrc, anchor, guard || anchor);
  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, revised_source);
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc AS updated
    WHERE updated.oid = original.oid AND updated.prosrc = revised_source
      AND to_jsonb(updated) - 'prosrc' = to_jsonb(original) - 'prosrc'
  ) THEN
    RAISE EXCEPTION '0207 contact revision writer metadata drift';
  END IF;
END
$location_type$;

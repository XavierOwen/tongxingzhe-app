-- The provenance writer may check continuity without reading revision contents.
CREATE FUNCTION app_private.contact_location_carried_forward_v1(
  requested_contact_id text, requested_revision integer, requested_snapshot jsonb
)
RETURNS boolean
LANGUAGE sql
STABLE STRICT SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM app_data.contact_revisions AS previous
    WHERE previous.contact_id = requested_contact_id
      AND previous.revision_number = requested_revision - 1
      AND app_data.contact_revision_comparison_value(previous.snapshot, 'location')
        = app_data.contact_revision_comparison_value(requested_snapshot, 'location')
  );
$function$;

REVOKE ALL ON FUNCTION app_private.contact_location_carried_forward_v1(text, integer, jsonb)
  FROM PUBLIC, tongxingzhe_runtime;
GRANT EXECUTE ON FUNCTION app_private.contact_location_carried_forward_v1(text, integer, jsonb)
  TO tongxingzhe_contact_provenance_writer;

-- Keep the existing trigger owner, grants and validators. Never infer identifiers from a release.
DO $source_identifiers$
DECLARE
  original pg_catalog.pg_proc%ROWTYPE;
  revised_source text;
  anchor constant text := $anchor$  IF jsonb_typeof(location_value) IS DISTINCT FROM 'object' THEN$anchor$;
  guard constant text := $guard$  IF location_value->>'kind' = 'resolved' AND source_value IS NOT NULL
    AND (source_value->>'kind' IS NULL OR source_value->>'resolverContractVersion' IS NULL)
  THEN
    IF NEW.revision_number = 1 OR NOT app_private.contact_location_carried_forward_v1(
      NEW.contact_id, NEW.revision_number, NEW.snapshot
    ) THEN
      RAISE EXCEPTION USING ERRCODE = '23514',
        MESSAGE = 'resolved location source requires kind and resolver contract version';
    END IF;
    -- The same incomplete legacy observation can accompany an unrelated correction or void.
    location_kind_value := 'unknown';
    evidence_kind_value := 'legacy_incomplete';
  ELSIF jsonb_typeof(location_value) IS DISTINCT FROM 'object' THEN$guard$;
BEGIN
  SELECT * INTO STRICT original FROM pg_catalog.pg_proc
  WHERE oid = 'app_private.capture_contact_location_provenance_v1()'::regprocedure;
  IF length(original.prosrc) - length(replace(original.prosrc, anchor, '')) <> length(anchor) THEN
    RAISE EXCEPTION '0198 location provenance capture check drift';
  END IF;
  revised_source := replace(original.prosrc, anchor, guard);
  EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid), original.prosrc, revised_source);
  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_proc AS updated
    WHERE updated.oid = original.oid AND updated.prosrc = revised_source
      AND to_jsonb(updated) - 'prosrc' = to_jsonb(original) - 'prosrc'
  ) THEN
    RAISE EXCEPTION '0198 provenance trigger metadata drift';
  END IF;
END
$source_identifiers$;

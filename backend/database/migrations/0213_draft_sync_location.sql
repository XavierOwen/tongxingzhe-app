-- Drafts need a readable observation, not a published region or a completed contact.
CREATE FUNCTION app_private.require_draft_sync_location()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog
AS $function$
DECLARE
  location jsonb := NULLIF(NEW.content->'location','null'::jsonb);
  source jsonb := NULLIF(NEW.content->'locationSource','null'::jsonb);
  kind text := location->>'kind';
  coordinates jsonb;
  field_name text;
  whitespace constant text := U&'\0009\000A\000B\000C\000D\0020\0085\00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\2028\2029\202F\205F\3000\FEFF';
BEGIN
  IF location IS NULL AND source IS NULL THEN RETURN NULL; END IF;
  IF TG_OP = 'UPDATE' AND location IS NOT DISTINCT FROM NULLIF(OLD.content->'location','null'::jsonb)
    AND source IS NOT DISTINCT FROM NULLIF(OLD.content->'locationSource','null'::jsonb)
  THEN
    RETURN NULL;
  END IF;
  IF kind IS NULL OR kind NOT IN ('not_applicable','pending_resolution','resolved')
    OR (source IS NOT NULL AND kind <> 'resolved') THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'invalid draft location or source';
  END IF;

  IF location - ARRAY['kind','placeName','smallestRegionId','regionTreeVersion','latitude','longitude','accuracyMeters'] <> '{}'
    OR (kind <> 'pending_resolution' AND COALESCE(location->>'latitude',location->>'longitude',location->>'accuracyMeters') IS NOT NULL)
    OR (kind <> 'resolved' AND COALESCE(location->>'placeName',location->>'smallestRegionId',location->>'regionTreeVersion') IS NOT NULL)
  THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'invalid draft location shape';
  END IF;
  IF kind = 'resolved' THEN
    FOREACH field_name IN ARRAY ARRAY['placeName','smallestRegionId','regionTreeVersion'] LOOP
      IF jsonb_typeof(location->field_name) IS DISTINCT FROM 'string' OR btrim(location->>field_name,whitespace) = '' THEN
        RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'invalid draft region field: ' || field_name;
      END IF;
    END LOOP;
    IF source IS NOT NULL THEN
      IF source->>'kind' IS DISTINCT FROM 'captured_coordinates'
        OR source->>'resolverContractVersion' IS DISTINCT FROM 'canonical-region-resolution:v1'
        OR jsonb_typeof(source->'regionTreeContentFingerprint') IS DISTINCT FROM 'string'
        OR source->>'regionTreeContentFingerprint' !~ '^[0-9a-f]{64}$'
        OR source - ARRAY['kind','latitude','longitude','accuracyMeters','resolverContractVersion','regionTreeContentFingerprint'] <> '{}'
      THEN
        RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'invalid draft coordinate source';
      END IF;
      coordinates := source;
    END IF;
  ELSIF kind = 'pending_resolution' THEN
    coordinates := location;
  END IF;

  IF coordinates IS NOT NULL AND (
    (app_private.contact_location_jsonb_float8_v1(coordinates->'latitude') BETWEEN -90 AND 90) IS NOT TRUE
    OR (app_private.contact_location_jsonb_float8_v1(coordinates->'longitude') BETWEEN -180 AND 180) IS NOT TRUE
    OR (coordinates->>'accuracyMeters' IS NOT NULL
      AND (app_private.contact_location_jsonb_float8_v1(coordinates->'accuracyMeters') >= 0) IS NOT TRUE)
  ) THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'invalid draft coordinates';
  END IF;
  RETURN NULL;
END
$function$;

REVOKE ALL ON FUNCTION app_private.require_draft_sync_location() FROM PUBLIC, tongxingzhe_runtime;

CREATE TRIGGER draft_sync_location
AFTER INSERT OR UPDATE OF content ON app_data.contact_drafts
FOR EACH ROW EXECUTE FUNCTION app_private.require_draft_sync_location();

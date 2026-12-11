-- An integer cast can accept a JSON string even though the saved snapshot keeps its type.
CREATE FUNCTION app_private.require_numeric_contact_measurements()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog
AS $function$
DECLARE
  previous_snapshot jsonb;
BEGIN
  IF NEW.revision_number > 1 THEN
    SELECT prior.snapshot INTO previous_snapshot
    FROM app_data.contact_revisions AS prior
    WHERE prior.contact_id = NEW.contact_id AND prior.revision_number = NEW.revision_number - 1;
  END IF;
  -- Historical text can accompany unrelated edits, including a repair of the other field.
  IF (jsonb_typeof(NEW.snapshot->'reachCount') = 'string'
      AND NEW.snapshot->'reachCount' IS DISTINCT FROM previous_snapshot->'reachCount')
    OR (jsonb_typeof(NEW.snapshot->'interestLevel') = 'string'
      AND NEW.snapshot->'interestLevel' IS DISTINCT FROM previous_snapshot->'interestLevel') THEN
    RAISE EXCEPTION USING ERRCODE = '23514', MESSAGE = 'contact reach and interest must be numbers',
      SCHEMA = TG_TABLE_SCHEMA, TABLE = TG_TABLE_NAME, CONSTRAINT = 'contact_revision_numeric_measurements';
  END IF;
  RETURN NEW;
END
$function$;

REVOKE ALL ON FUNCTION app_private.require_numeric_contact_measurements()
  FROM PUBLIC, tongxingzhe_runtime;

CREATE TRIGGER contact_revision_numeric_measurements
BEFORE INSERT ON app_data.contact_revisions
FOR EACH ROW WHEN (
  jsonb_typeof(NEW.snapshot->'reachCount') = 'string'
  OR jsonb_typeof(NEW.snapshot->'interestLevel') = 'string'
)
EXECUTE FUNCTION app_private.require_numeric_contact_measurements();

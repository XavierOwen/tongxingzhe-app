-- Compare the final row after the upgrade trigger resolves the source and the upsert chooses INSERT or UPDATE.
CREATE FUNCTION app_private.require_draft_source_identity()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog
AS $function$
DECLARE
  old_attempt jsonb;
BEGIN
  IF NEW.content->>'upgradedFromDraftId' IS DISTINCT FROM NEW.upgraded_from_draft_id
    AND (TG_OP = 'INSERT' OR NEW.content->'upgradedFromDraftId' IS DISTINCT FROM OLD.content->'upgradedFromDraftId')
  THEN
    RAISE EXCEPTION USING ERRCODE = '23514', MESSAGE = 'draft upgrade source must match its stored ID';
  END IF;

  IF TG_OP = 'UPDATE' THEN
    old_attempt := NULLIF(OLD.content->'sourceAttemptId','null'::jsonb);
    -- A malformed legacy value was never a usable attempt ID. Allow the owner to repair it.
    IF old_attempt IS DISTINCT FROM NULLIF(NEW.content->'sourceAttemptId','null'::jsonb)
      AND (old_attempt IS NULL OR (jsonb_typeof(old_attempt) = 'string' AND btrim(OLD.content->>'sourceAttemptId',
        U&'\0009\000A\000B\000C\000D\0020\0085\00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\2028\2029\202F\205F\3000\FEFF') <> ''))
    THEN
      RAISE EXCEPTION USING ERRCODE = '23514', MESSAGE = 'draft source attempt is immutable';
    END IF;
  END IF;
  RETURN NULL;
END
$function$;

REVOKE ALL ON FUNCTION app_private.require_draft_source_identity() FROM PUBLIC, tongxingzhe_runtime;

CREATE TRIGGER draft_source_identity
AFTER INSERT OR UPDATE OF content ON app_data.contact_drafts
FOR EACH ROW EXECUTE FUNCTION app_private.require_draft_source_identity();

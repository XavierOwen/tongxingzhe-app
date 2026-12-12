-- AFTER sees the actual upsert action, including OLD for edits to historical drafts.
CREATE FUNCTION app_private.require_draft_sync_scalars()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog
AS $function$
DECLARE
  field_name text;
  raw jsonb;
  whitespace constant text := U&'\0009\000A\000B\000C\000D\0020\0085\00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\2028\2029\202F\205F\3000\FEFF';
BEGIN
  FOREACH field_name IN ARRAY ARRAY['occurredAtUtc','occurredTimeZone','channel','channelDetail',
    'sourceAttemptId','reachCount','interestLevel']
  LOOP
    raw := NEW.content->field_name;
    IF raw IS NULL OR raw = 'null'::jsonb OR
      (TG_OP = 'UPDATE' AND raw::text = (OLD.content->field_name)::text) THEN
      CONTINUE;
    END IF;

    IF field_name = 'occurredAtUtc' THEN
      PERFORM app_private.contact_occurrence_instant_v1(NEW.content->>field_name);
    ELSIF NOT (CASE field_name
      WHEN 'reachCount' THEN raw::text ~ '^[1-9][0-9]*$' AND pg_input_is_valid(raw::text, 'bigint')
      WHEN 'interestLevel' THEN raw::text ~ '^[0-4]$'
      WHEN 'channel' THEN NEW.content->>field_name IN ('face_to_face','voice_call','video_call',
        'instant_text','asynchronous_message','mixed','other_direct')
      ELSE jsonb_typeof(raw) = 'string' AND btrim(NEW.content->>field_name, whitespace) <> ''
    END) THEN
      RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'invalid draft field: ' || field_name;
    END IF;
  END LOOP;
  RETURN NULL;
END
$function$;

REVOKE ALL ON FUNCTION app_private.require_draft_sync_scalars() FROM PUBLIC, tongxingzhe_runtime;

CREATE TRIGGER draft_sync_scalars
AFTER INSERT OR UPDATE OF content ON app_data.contact_drafts
FOR EACH ROW EXECUTE FUNCTION app_private.require_draft_sync_scalars();

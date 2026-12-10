-- Apply the nonblank rule to new channel facts while preserving historical details during unrelated revisions.
CREATE FUNCTION app_private.require_other_direct_channel_detail()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog
AS $channel_detail$
BEGIN
  IF TG_OP = 'UPDATE' AND NEW.channel IS NOT DISTINCT FROM OLD.channel
    AND NEW.channel_detail IS NOT DISTINCT FROM OLD.channel_detail THEN
    RETURN NEW;
  END IF;
  -- The existing table checks handle NULL and ordinary-space-only details.
  IF pg_catalog.btrim(NEW.channel_detail) <> ''
    AND pg_catalog.btrim(NEW.channel_detail,
    U&'\0009\000A\000B\000C\000D\0020\0085\00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\2028\2029\202F\205F\3000\FEFF') = '' THEN
    RAISE EXCEPTION USING ERRCODE = '23514',
      MESSAGE = 'other direct channel requires nonblank detail',
      SCHEMA = TG_TABLE_SCHEMA, TABLE = TG_TABLE_NAME, CONSTRAINT = TG_TABLE_NAME || '_channel_detail_valid';
  END IF;
  RETURN NEW;
END
$channel_detail$;

REVOKE ALL ON FUNCTION app_private.require_other_direct_channel_detail()
  FROM PUBLIC, tongxingzhe_runtime;

CREATE TRIGGER contacts_require_other_direct_channel_detail
BEFORE INSERT OR UPDATE OF channel, channel_detail ON app_data.contacts
FOR EACH ROW WHEN (NEW.channel = 'other_direct')
EXECUTE FUNCTION app_private.require_other_direct_channel_detail();

CREATE TRIGGER contact_attempts_require_other_direct_channel_detail
BEFORE INSERT OR UPDATE OF channel, channel_detail ON app_data.contact_attempts
FOR EACH ROW WHEN (NEW.channel = 'other_direct')
EXECUTE FUNCTION app_private.require_other_direct_channel_detail();

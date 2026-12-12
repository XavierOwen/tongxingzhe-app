-- The aggregate key is text. Check the JSON type after replay and before ->> can erase it.
DO $sync_ids$
DECLARE
  item record;
  original pg_catalog.pg_proc%ROWTYPE;
  anchor text;
  guard text;
  revised_source text;
BEGIN
  FOR item IN SELECT * FROM (VALUES
    ('app_data.apply_contact_attempt_submit(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure,'attemptId'),
    ('app_data.apply_contact_submit_without_attempt(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure,'contactId'),
    ('app_data.apply_contact_revision_command(uuid,text,integer,text,text,text,integer,jsonb,text)'::regprocedure,'contactId'),
    ('app_data.apply_contact_revise(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure,'contactId'),
    ('app_data.apply_contact_void_v2(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure,'contactId'),
    ('app_data.apply_draft_upsert(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure,'draftId'),
    ('app_data.apply_draft_delete(uuid,text,integer,text,text,text,integer,jsonb)'::regprocedure,'draftId')
  ) AS writers(target,field_name) LOOP
    SELECT * INTO STRICT original FROM pg_catalog.pg_proc WHERE oid = item.target;
    anchor := format('  payload_%s_id := typed_payload->>%L;',replace(item.field_name,'Id',''),item.field_name);
    IF length(original.prosrc) - length(replace(original.prosrc,anchor,'')) <> length(anchor) THEN
      RAISE EXCEPTION '0217 sync ID check drift: %',item.target;
    END IF;
    guard := format($check$  IF jsonb_typeof(typed_payload->%L) NOT IN ('string','null')%s THEN
    RAISE EXCEPTION USING ERRCODE = '22023', MESSAGE = 'sync identifier must be text';
  END IF;
$check$,item.field_name,CASE WHEN original.proname='apply_contact_submit_without_attempt'
      THEN $source$
    OR jsonb_typeof(typed_payload->'sourceAttemptId') NOT IN ('string','null')$source$ ELSE '' END);
    revised_source := replace(original.prosrc,anchor,guard||anchor);
    EXECUTE replace(pg_catalog.pg_get_functiondef(original.oid),original.prosrc,revised_source);
    IF NOT EXISTS (
      SELECT 1 FROM pg_catalog.pg_proc AS updated WHERE updated.oid = original.oid AND updated.prosrc = revised_source
        AND to_jsonb(updated) - 'prosrc' = to_jsonb(original) - 'prosrc'
    ) THEN
      RAISE EXCEPTION '0217 sync writer metadata drift: %',item.target;
    END IF;
  END LOOP;
END
$sync_ids$;

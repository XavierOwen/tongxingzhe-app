-- 0133 and 0219 take FOR UPDATE before changing status or purging.
-- KEY SHARE also lets an ordinary command and a mixed split (0142/0143,
-- NO KEY UPDATE) acquire the existing command locks without an inversion.
DO $account$
DECLARE
  entry text;
  original pg_proc%ROWTYPE;
  anchor text;
  replacement text;
  modified text;
BEGIN
  FOREACH entry IN ARRAY ARRAY[
    'apply_contact_attempt_submit',
    'apply_contact_submit','apply_contact_submit_v2','apply_contact_submit_v3',
    'apply_contact_revise','apply_contact_revise_v2','apply_contact_revise_v3',
    'apply_contact_void_v2','apply_contact_void_v3',
    'apply_contact_conflict_resolution','apply_contact_conflict_resolution_v2','apply_contact_conflict_resolution_v3',
    'apply_contact_revision_command','read_contact_revision_conflict'
  ] LOOP
    IF entry='read_contact_revision_conflict' THEN
      SELECT * INTO STRICT original FROM pg_proc
      WHERE oid='app_data.read_contact_revision_conflict(uuid,uuid,uuid,text)'::regprocedure;
      anchor := 'WHERE conflict_row.app_user_id = trusted_app_user_id';
      replacement := anchor || $read$
    AND EXISTS (SELECT FROM app_data.app_users actor
      WHERE actor.app_user_id=trusted_app_user_id AND actor.status='active')$read$;
    ELSE
      -- The legacy SQL void wrapper delegates straight to revision_command.
      SELECT * INTO STRICT original FROM pg_proc
      WHERE oid = format('app_data.%I(uuid,text,integer,text,text,text,integer,jsonb%s)',entry,
        CASE WHEN entry='apply_contact_revision_command' THEN ',text' ELSE '' END)::regprocedure;
      anchor := E'\nBEGIN\n';
      replacement := anchor || $write$  IF trusted_app_user_id IS NOT NULL THEN
    PERFORM 1 FROM app_data.app_users actor
    WHERE actor.app_user_id=trusted_app_user_id AND actor.status='active' FOR KEY SHARE;
    IF NOT FOUND THEN
      RETURN QUERY SELECT 'forbidden'::text, NULL::text, 'project_forbidden'::text;
      RETURN;
    END IF;
  END IF;
$write$;
    END IF;
    IF length(original.prosrc)-length(replace(original.prosrc,anchor,'')) <> length(anchor)
    THEN RAISE EXCEPTION '0221 contact sync entry drift: %',entry; END IF;
    modified := replace(original.prosrc,anchor,replacement);
    EXECUTE replace(pg_get_functiondef(original.oid),original.prosrc,modified);
    IF NOT EXISTS (SELECT 1 FROM pg_proc changed WHERE changed.oid=original.oid
      AND changed.prosrc=modified AND to_jsonb(changed)-'prosrc'=to_jsonb(original)-'prosrc')
    THEN RAISE EXCEPTION '0221 contact sync metadata drift: %',entry; END IF;
  END LOOP;
END
$account$;

\set ON_ERROR_STOP on
-- Included only inside a synthetic fixture transaction. SAVEPOINT also
-- prevents this file from running on its own with psql autocommit.
CREATE TEMP VIEW schema_0232 AS
SELECT (SELECT jsonb_agg(to_jsonb(a) ORDER BY a.attnum) FROM pg_attribute a
          WHERE a.attrelid='app_data.contacts'::regclass AND a.attnum>0) AS columns,
       (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.oid) FROM pg_proc p
          WHERE p.pronamespace='app_private'::regnamespace AND p.proname LIKE 'build_management_%report_v1') AS builders;
CREATE TEMP TABLE schema_before_0232 AS TABLE schema_0232;
SAVEPOINT before_author_transition;
ALTER TABLE app_data.contacts
  ADD COLUMN deleted_author_key uuid,
  ALTER COLUMN app_user_id DROP NOT NULL,
  ADD CONSTRAINT one_author_0232 CHECK (num_nonnulls(app_user_id, deleted_author_key) = 1);

-- The application has no write path for replacement identities. Model the
-- one-way transition here without granting it to any runtime principal.
CREATE FUNCTION pg_temp.check_author_transition_0232() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
  IF TG_OP = 'INSERT' AND NEW.app_user_id IS NOT NULL AND NEW.deleted_author_key IS NULL
  THEN RETURN NEW; END IF;
  IF TG_OP <> 'UPDATE' OR OLD.app_user_id IS NULL OR NEW.app_user_id IS NOT NULL
    OR NEW.deleted_author_key IS NULL OR NEW.workspace_id IS DISTINCT FROM OLD.workspace_id
    OR NEW.project_id IS DISTINCT FROM OLD.project_id OR NEW.contact_id IS DISTINCT FROM OLD.contact_id
    OR NOT EXISTS (SELECT FROM app_data.workspaces w JOIN app_data.projects p USING (workspace_id)
      WHERE w.workspace_id = OLD.workspace_id AND w.workspace_kind = 'organization'
        AND p.project_id = OLD.project_id)
  THEN RAISE EXCEPTION USING ERRCODE='23514', MESSAGE='invalid fixture author transition'; END IF;
  RETURN NEW;
END
$$;
CREATE TRIGGER check_author_transition_0232
BEFORE INSERT OR UPDATE OF app_user_id,deleted_author_key,workspace_id,project_id,contact_id
ON app_data.contacts FOR EACH ROW EXECUTE FUNCTION pg_temp.check_author_transition_0232();

CREATE FUNCTION pg_temp.unlink_author_0232(actor uuid) RETURNS bigint
LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE affected bigint;
BEGIN
  -- 0109 checks conflict owner equality. Do not make those histories unpurgeable.
  IF EXISTS (SELECT FROM app_data.contacts c JOIN app_data.workspaces w USING(workspace_id)
    JOIN app_data.contact_revision_conflicts f ON f.contact_id=c.contact_id
    WHERE w.workspace_kind='organization' AND c.app_user_id=actor)
  THEN RAISE EXCEPTION USING ERRCODE='55000', MESSAGE='conflict history requires joint handling'; END IF;
  WITH replacements AS MATERIALIZED (
    SELECT workspace_id,gen_random_uuid() AS replacement FROM (
      SELECT DISTINCT c.workspace_id FROM app_data.contacts c JOIN app_data.workspaces w USING(workspace_id)
      WHERE c.app_user_id=actor AND w.workspace_kind='organization'
    ) orgs
  )
  UPDATE app_data.contacts c SET app_user_id=NULL,deleted_author_key=r.replacement
  FROM replacements r WHERE c.workspace_id=r.workspace_id AND c.app_user_id=actor;
  GET DIAGNOSTICS affected=ROW_COUNT;
  RETURN affected;
END
$$;

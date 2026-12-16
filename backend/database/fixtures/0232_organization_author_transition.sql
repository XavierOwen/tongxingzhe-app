\set ON_ERROR_STOP on
\ir shared/database_state.sql
CREATE TEMP TABLE baseline_0232 AS SELECT pg_temp.fixture_database_state() AS facts;
BEGIN;
\set subject_0222 'fixture-0232'
\ir shared/seed_0222_contact_history.sql
\ir shared/seed_0229_organization_author_scope.sql

-- Add a second project in the first organization and one authored contact
-- in the second organization. Author and editor are independent roles.
CREATE TEMP TABLE projects_0232 AS
SELECT organization_workspace_id AS workspace_id,gen_random_uuid() AS project_id,
  gen_random_uuid() AS version_id,'same'::text AS tag FROM organization_0222
UNION ALL
SELECT organization_workspace_id,project_id,gen_random_uuid(),'other' FROM author_scope_0229_second_org;
INSERT INTO app_data.projects(project_id,workspace_id,display_name)
SELECT project_id,workspace_id,'0232 other project' FROM projects_0232 WHERE tag='same';
INSERT INTO app_data.questionnaire_versions(questionnaire_version_id,project_id,version_number,status,is_current)
SELECT version_id,project_id,1,'published',true FROM projects_0232;
INSERT INTO app_data.contacts(contact_id,app_user_id,workspace_id,project_id,questionnaire_version_id,
  occurred_at_utc,occurred_time_zone,channel,location_kind,reach_count,interest_level)
SELECT '0232-'||p.tag,a.app_user_id,p.workspace_id,p.project_id,p.version_id,
  now(),'UTC','voice_call','not_applicable',1,2 FROM projects_0232 p CROSS JOIN actor_0221 a;
SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM actor_0221;

\ir shared/author_transition_0232.sql
CREATE FUNCTION pg_temp.expire_author_0232(actor uuid,cycle uuid) RETURNS bigint
LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
  PERFORM app_private.lock_due_account_cycle_v1(actor,cycle);
  RETURN pg_temp.unlink_author_0232(actor);
END
$$;
DO $early$
DECLARE a record; saved jsonb := pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  BEGIN
    PERFORM pg_temp.expire_author_0232(a.app_user_id,a.cycle);
    RAISE EXCEPTION 'accepted early expiry';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'account expiry not due' THEN RAISE; END IF; END;
  BEGIN
    PERFORM pg_temp.expire_author_0232(a.app_user_id,gen_random_uuid());
    RAISE EXCEPTION 'accepted stale cycle';
  EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'account expiry cycle conflict' THEN RAISE; END IF; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION 'early call changed rows'; END IF;
END
$early$;

SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE app_user_id=(SELECT app_user_id FROM actor_0221);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM actor_0221);
SET LOCAL session_replication_role=origin;

CREATE TEMP TABLE original_contacts_0232 AS TABLE app_data.contacts;
DO $proof$
DECLARE a record; saved jsonb := pg_temp.fixture_database_state(); after_call jsonb;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  BEGIN
    UPDATE app_data.contacts SET app_user_id=NULL,deleted_author_key=gen_random_uuid()
      WHERE contact_id=a.subject||'-personal-control';
    RAISE EXCEPTION 'personal transition accepted';
  EXCEPTION WHEN check_violation THEN IF SQLERRM<>'invalid fixture author transition' THEN RAISE; END IF; END;
  BEGIN
    INSERT INTO app_data.contact_revision_conflicts(app_user_id,command_id,contact_id,workspace_id,
      project_id,base_revision,current_revision,conflicting_fields,base_snapshot,current_snapshot,proposed_snapshot)
    SELECT c.app_user_id,'0232-conflict',c.contact_id,c.workspace_id,c.project_id,1,3,
      ARRAY['channel'],'{}','{}','{}' FROM app_data.contacts c WHERE c.contact_id=a.subject||'-org-authored';
    PERFORM pg_temp.expire_author_0232(a.app_user_id,a.cycle);
    RAISE EXCEPTION 'accepted conflicting history';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'conflict history requires joint handling' THEN RAISE; END IF; END;
  BEGIN
    IF pg_temp.expire_author_0232(a.app_user_id,a.cycle)<>3 THEN RAISE EXCEPTION 'wrong scope'; END IF;
    RAISE EXCEPTION USING ERRCODE='P0232',MESSAGE='late fixture fault';
  EXCEPTION WHEN SQLSTATE 'P0232' THEN NULL; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION 'partial transition'; END IF;
  IF pg_temp.expire_author_0232(a.app_user_id,a.cycle)<>3 THEN RAISE EXCEPTION 'missing author rows'; END IF;
  after_call := pg_temp.fixture_database_state();
  IF (saved-'app_data.contacts') IS DISTINCT FROM (after_call-'app_data.contacts')
    OR EXISTS (SELECT FROM original_contacts_0232 o FULL JOIN app_data.contacts c USING(contact_id)
      WHERE (to_jsonb(o)-'app_user_id'-'deleted_author_key') IS DISTINCT FROM
            (to_jsonb(c)-'app_user_id'-'deleted_author_key')
        OR CASE WHEN o.app_user_id=a.app_user_id AND o.workspace_id<>a.workspace_id
          THEN c.app_user_id IS NOT NULL OR c.deleted_author_key IS NULL
          ELSE to_jsonb(o) IS DISTINCT FROM to_jsonb(c) END)
    OR (SELECT count(DISTINCT deleted_author_key) FROM app_data.contacts)<>2
    OR EXISTS (SELECT FROM app_data.contacts WHERE deleted_author_key IS NOT NULL
      GROUP BY workspace_id HAVING count(DISTINCT deleted_author_key)<>1)
  THEN RAISE EXCEPTION 'author grouping or retained facts changed'; END IF;
  IF pg_temp.expire_author_0232(a.app_user_id,a.cycle)<>0 OR after_call IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION 'replayed transition changed history'; END IF;
END
$proof$;
\ir shared/author_write_guards_0232.sql
\ir shared/restore_author_schema_0232.sql

ROLLBACK;
DO $after_rollback$
BEGIN
  IF EXISTS (SELECT FROM pg_attribute WHERE attrelid='app_data.contacts'::regclass
      AND attname='deleted_author_key' AND NOT attisdropped)
    OR NOT EXISTS (SELECT FROM pg_attribute WHERE attrelid='app_data.contacts'::regclass
      AND attname='app_user_id' AND attnotnull)
    OR pg_temp.fixture_database_state() IS DISTINCT FROM (SELECT facts FROM baseline_0232)
  THEN RAISE EXCEPTION '0232 did not restore schema and facts'; END IF;
END
$after_rollback$;
DROP TABLE baseline_0232;

-- The first due user's distinct author/editor keys already exist. Establish
-- a third active owner to authorize the other author's independent cycle.
CREATE TEMP TABLE editor_cycles_0270 AS
SELECT ids.subject_id AS first_actor,ids.other_id AS second_actor,
  gen_random_uuid() AS cycle,c.app_user_id AS control_owner,ids.organization_workspace_id AS first_org,
  second.organization_workspace_id AS second_org
FROM author_scope_0229_ids ids CROSS JOIN author_scope_0229_second_org second
CROSS JOIN app_data.bootstrap_personal_context('https://synthetic-0270.example.test','control-owner') c;

CREATE TEMP TABLE control_members_0270 AS
SELECT gen_random_uuid() AS membership_id,a.control_owner,org.workspace_id
FROM editor_cycles_0270 a
CROSS JOIN LATERAL (VALUES (a.first_org),(a.second_org)) org(workspace_id);
INSERT INTO app_data.organization_memberships(organization_membership_id,organization_workspace_id,app_user_id,active_from_utc)
SELECT membership_id,workspace_id,control_owner,transaction_timestamp() FROM control_members_0270;
INSERT INTO app_data.organization_owner_assignments(organization_owner_assignment_id,organization_membership_id,active_from_utc)
SELECT gen_random_uuid(),membership_id,transaction_timestamp() FROM control_members_0270;

SELECT app_private.request_account_deletion_v1(second_actor,cycle) FROM editor_cycles_0270;
SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE deletion_request_id=(SELECT cycle FROM editor_cycles_0270);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM editor_cycles_0270);
SET LOCAL session_replication_role=origin;

CREATE TEMP TABLE first_history_0270 AS TABLE organization_history_0243;
CREATE TEMP VIEW personal_contacts_0270 AS
SELECT c.contact_id,to_jsonb(c) AS contact_document
FROM app_data.contacts c JOIN app_data.workspaces w USING(workspace_id)
WHERE w.workspace_kind='personal';
CREATE TEMP VIEW personal_revisions_0270 AS
SELECT v.contact_id,v.revision_number,to_jsonb(v) AS revision_document
FROM app_data.contact_revisions v JOIN personal_contacts_0270 c USING(contact_id);
CREATE TEMP TABLE personal_before_0270 AS TABLE personal_contacts_0270;
CREATE TEMP TABLE revisions_before_0270 AS TABLE personal_revisions_0270;

DO $second_editor$
DECLARE
  a record;
  result record;
  saved jsonb;
BEGIN
  SELECT * INTO STRICT a FROM editor_cycles_0270;
  IF (SELECT count(*) FROM app_private.due_organization_author_scope_v1(a.second_actor,a.cycle))<>2
    OR (SELECT count(DISTINCT deleted_editor_key) FROM first_history_0270)<>2
  THEN RAISE EXCEPTION '0270 initial archived author/editor or remaining actor scope missing'; END IF;

  SELECT * INTO STRICT result FROM pg_temp.unlink_roles_0243(a.second_actor,a.cycle);
  IF result.contacts_changed<>2 OR result.revisions_changed<>3
    OR EXISTS (SELECT FROM first_history_0270 o FULL JOIN organization_history_0243 h USING(contact_id,revision_number)
      WHERE (to_jsonb(o)-ARRAY['app_user_id','deleted_author_key','revised_by_app_user_id','deleted_editor_key'])
        IS DISTINCT FROM (to_jsonb(h)-ARRAY['app_user_id','deleted_author_key','revised_by_app_user_id','deleted_editor_key'])
        OR CASE WHEN o.app_user_id=a.second_actor THEN h.app_user_id IS NOT NULL OR h.deleted_author_key IS NULL
          ELSE (h.app_user_id,h.deleted_author_key) IS DISTINCT FROM (o.app_user_id,o.deleted_author_key) END
        OR CASE WHEN o.revised_by_app_user_id=a.second_actor THEN h.revised_by_app_user_id IS NOT NULL OR h.deleted_editor_key IS NULL
          ELSE (h.revised_by_app_user_id,h.deleted_editor_key) IS DISTINCT FROM (o.revised_by_app_user_id,o.deleted_editor_key) END)
    OR EXISTS (SELECT FROM organization_history_0243 GROUP BY workspace_id
      HAVING count(DISTINCT deleted_editor_key)<>2 OR count(DISTINCT deleted_author_key) NOT BETWEEN 1 AND 2)
    OR (SELECT count(DISTINCT deleted_editor_key) FROM organization_history_0243)<>4
    OR EXISTS (
      SELECT FROM organization_history_0243 h JOIN first_history_0270 old USING(contact_id,revision_number)
      WHERE old.app_user_id=a.second_actor AND old.revised_by_app_user_id=a.second_actor
        AND h.deleted_editor_key IS DISTINCT FROM h.deleted_author_key
    )
    OR EXISTS (SELECT FROM app_private.due_organization_author_scope_v1(a.second_actor,a.cycle))
    OR EXISTS (TABLE personal_before_0270 EXCEPT ALL TABLE personal_contacts_0270)
    OR EXISTS (TABLE personal_contacts_0270 EXCEPT ALL TABLE personal_before_0270)
    OR EXISTS (TABLE revisions_before_0270 EXCEPT ALL TABLE personal_revisions_0270)
    OR EXISTS (TABLE personal_revisions_0270 EXCEPT ALL TABLE revisions_before_0270)
  THEN RAISE EXCEPTION '0270 second cycle merged roles, changed history, or affected personal facts'; END IF;

  saved:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT result FROM pg_temp.unlink_roles_0243(a.second_actor,a.cycle);
  IF result.contacts_changed<>0 OR result.revisions_changed<>0 OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0270 repeated second role transition did not retain the original keys'; END IF;
END
$second_editor$;

-- The two organizations remain independently owned. Purge only the first
-- organization through the existing finalizer and keep the other history.
\ir organization_editor_purge_0271.sql

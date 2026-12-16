-- Exercise the three legacy write paths after 0232 has unlinked actor_0221
-- from their organization contact. Caller must run this fixture in a transaction
-- and roll back the entire transaction afterward.
\set ON_ERROR_STOP on

-- The account and personal-space checks run before the author comparison.
-- Keep all three real writers intact and assert the exact denial they return.
CREATE TEMP TABLE author_write_guards_0232_results AS
WITH fixture AS (
  SELECT ids.subject_id, ids.organization_workspace_id, ids.organization_project_id,
         ids.questionnaire_version_id, ids.subject || '-org-authored' AS contact_id
  FROM author_scope_0229_ids ids
), payload AS (
  SELECT fixture.*, jsonb_build_object(
    'contactId',contact_id,'workspaceId',organization_workspace_id,
    'projectId',organization_project_id,'questionnaireVersionId',questionnaire_version_id,
    'occurredAtUtc','2030-01-08T18:00:00Z','occurredTimeZone','UTC',
    'channel','voice_call','location',jsonb_build_object('kind','not_applicable'),
    'reachCount',1,'interestLevel',2,'answers','[]'::jsonb,'targetLinks','[]'::jsonb
  ) AS command_payload
  FROM fixture
)
SELECT 'revision_command'::text AS entry, result.* FROM payload
CROSS JOIN LATERAL app_data.apply_contact_revision_command(
  subject_id,'0232-revision-command',1,'contact.revise.v1','0232-device',contact_id,3,
  command_payload,'corrected') result
UNION ALL
SELECT 'revise', result.* FROM payload
CROSS JOIN LATERAL app_data.apply_contact_revise(
  subject_id,'0232-revise',1,'contact.revise.v1','0232-device',contact_id,3,command_payload) result
UNION ALL
SELECT 'void_v2', result.* FROM payload
CROSS JOIN LATERAL app_data.apply_contact_void_v2(
  subject_id,'0232-void',1,'contact.void.v1','0232-device',contact_id,3,
  command_payload || jsonb_build_object('reason','0232 author unlink guard')) result;

DO $assert$
BEGIN
  IF (SELECT count(*) FROM author_write_guards_0232_results) <> 3
    OR EXISTS (SELECT FROM author_write_guards_0232_results WHERE (result_code,failure_code,server_cursor) IS DISTINCT FROM ('forbidden'::text,'project_forbidden'::text,NULL::text)) THEN
    RAISE EXCEPTION '0232 unlinked organization contact write was accepted';
  END IF;
  IF NOT EXISTS (
    SELECT FROM app_data.contacts c
    JOIN author_scope_0229_ids ids ON c.contact_id=ids.subject||'-org-authored'
    WHERE c.app_user_id IS NULL AND c.deleted_author_key IS NOT NULL AND c.current_revision=3
      AND c.lifecycle_status='active'
  ) THEN
    RAISE EXCEPTION '0232 organization contact changed after guarded writes';
  END IF;
END
$assert$;

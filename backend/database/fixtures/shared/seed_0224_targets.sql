-- Seed two retained targets, their relationship, and linked contact history for actor_0221.
\set ON_ERROR_STOP on

CREATE TEMP TABLE target_person_0224 AS
SELECT created.target
FROM actor_0221 AS actor
CROSS JOIN LATERAL app_data.create_promotion_target(
  actor.app_user_id, actor.workspace_id, actor.project_id,
  'person', '0224 合成个人对象', NULL, NULL, actor.subject || '-0224-person'
) AS created;

CREATE TEMP TABLE target_institution_0224 AS
SELECT created.target
FROM actor_0221 AS actor
CROSS JOIN LATERAL app_data.create_promotion_target(
  actor.app_user_id, actor.workspace_id, actor.project_id,
  'institution', '0224 合成机构', NULL, NULL, actor.subject || '-0224-institution'
) AS created;

CREATE TEMP TABLE institution_relation_0224 AS
SELECT created.result
FROM actor_0221 AS actor
CROSS JOIN target_person_0224 AS person
CROSS JOIN target_institution_0224 AS institution
CROSS JOIN LATERAL app_data.create_target_institution_relationship(
  actor.app_user_id, actor.workspace_id, actor.project_id,
  (person.target->>'target_id')::uuid, (institution.target->>'target_id')::uuid,
  'employment_representative', '0224 sample role', actor.subject || '-0224-institution-relation'
) AS created;

INSERT INTO app_data.promotion_target_project_relationships (
  promotion_target_id, project_id, current_stage, established_by_app_user_id
)
SELECT (person.target->>'target_id')::uuid, actor.project_id, 0, actor.app_user_id
FROM actor_0221 AS actor CROSS JOIN target_person_0224 AS person;

CREATE TEMP TABLE contact_submit_0224 AS
SELECT submitted.*
FROM actor_0221 AS actor
CROSS JOIN target_person_0224 AS person
CROSS JOIN LATERAL app_data.apply_contact_submit_v3(
  actor.app_user_id, actor.subject || '-0224-contact-submit', 1,
  'contact.submit.v1', '0224-device', actor.subject || '-0224-contact', 0,
  jsonb_build_object(
    'contactId', actor.subject || '-0224-contact',
    'workspaceId', actor.workspace_id, 'projectId', actor.project_id,
    'questionnaireVersionId', actor.questionnaire_version_id,
    'occurredAtUtc', '2030-02-01T18:00:00Z', 'occurredTimeZone', 'UTC',
    'channel', 'voice_call', 'location', jsonb_build_object('kind', 'not_applicable'),
    'reachCount', 1, 'interestLevel', 2, 'answers', '[]'::jsonb,
    'targetLinks', jsonb_build_array(jsonb_build_object(
      'targetId', person.target->>'target_id', 'targetType', 'person',
      'responseLevel', 2, 'followUpConsent', 'unknown',
      'institutionRepresentativeConfirmed', false, 'confirmStageZero', true
    ))
  )
) AS submitted;

CREATE TEMP TABLE relationship_revision_0224 AS
SELECT revised.result
FROM actor_0221 AS actor
CROSS JOIN target_person_0224 AS person
CROSS JOIN LATERAL app_data.update_promotion_target_relationship(
  actor.app_user_id, actor.workspace_id, actor.project_id,
  (person.target->>'target_id')::uuid, 1, 1, 'active', '0224 follow-up note',
  'progress_update', NULL, actor.subject || '-0224-relationship-revision', NULL
) AS revised;

DO $assert$
BEGIN
  IF (SELECT target->>'target_type' FROM target_person_0224) IS DISTINCT FROM 'person'
    OR (SELECT target->>'target_type' FROM target_institution_0224) IS DISTINCT FROM 'institution' THEN
    RAISE EXCEPTION '0224 target types were not created';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM institution_relation_0224
      WHERE result->'relationship'->>'relationship_kind' = 'employment_representative')
    OR NOT EXISTS (SELECT 1 FROM contact_submit_0224 WHERE result_code = 'accepted')
    OR NOT EXISTS (SELECT 1 FROM relationship_revision_0224
      WHERE result->>'status' = 'accepted'
        AND result->'relationship'->>'follow_up_note' = '0224 follow-up note') THEN
    RAISE EXCEPTION '0224 relationship, linked contact, or note revision was not accepted';
  END IF;
END
$assert$;

CREATE TEMP TABLE stage_aliases_0224 AS
SELECT aliases FROM app_data.configure_promotion_target_stage_aliases(
  (SELECT app_user_id FROM actor_0221), (SELECT workspace_id FROM actor_0221),
  (SELECT project_id FROM actor_0221),
  jsonb_build_array(
    jsonb_build_object('stage', 0, 'display_name', '初识'),
    jsonb_build_object('stage', 1, 'display_name', '了解'),
    jsonb_build_object('stage', 2, 'display_name', '跟进'),
    jsonb_build_object('stage', 3, 'display_name', NULL),
    jsonb_build_object('stage', 4, 'display_name', '达成目标')
  )
);

CREATE TEMP TABLE relationship_concurrent_0224 AS
SELECT revised.result
FROM actor_0221 AS actor
CROSS JOIN target_person_0224 AS person
CROSS JOIN LATERAL app_data.update_promotion_target_relationship(
  actor.app_user_id, actor.workspace_id, actor.project_id,
  (person.target->>'target_id')::uuid, 2, 2, 'active', '0224 follow-up note',
  'progress_update', NULL, actor.subject || '-0224-relationship-current', NULL
) AS revised;

CREATE TEMP TABLE relationship_conflict_0224 AS
SELECT revised.result
FROM actor_0221 AS actor
CROSS JOIN target_person_0224 AS person
CROSS JOIN LATERAL app_data.update_promotion_target_relationship(
  actor.app_user_id, actor.workspace_id, actor.project_id,
  (person.target->>'target_id')::uuid, 2, 3, 'active', '0224 follow-up note',
  'progress_update', NULL, actor.subject || '-0224-relationship-stale', NULL
) AS revised;

CREATE TEMP TABLE relationship_resolution_0224 AS
SELECT revised.result
FROM actor_0221 AS actor
CROSS JOIN target_person_0224 AS person
CROSS JOIN relationship_conflict_0224 AS conflict
CROSS JOIN LATERAL app_data.update_promotion_target_relationship(
  actor.app_user_id, actor.workspace_id, actor.project_id,
  (person.target->>'target_id')::uuid, 3, 2, 'active', '0224 follow-up note',
  'correction', '保留当前阶段并关闭合成冲突',
  actor.subject || '-0224-relationship-resolution', (conflict.result->>'conflict_id')::uuid
) AS revised;

CREATE TEMP TABLE retention_policy_0224 AS
SELECT app_data.configure_promotion_target_retention_policy(
  (SELECT app_user_id FROM actor_0221), (SELECT workspace_id FROM actor_0221),
  (SELECT project_id FROM actor_0221), 12
) AS retention_months;

CREATE TEMP TABLE retention_event_0224 AS
SELECT action.result
FROM actor_0221 AS actor
CROSS JOIN target_person_0224 AS person
CROSS JOIN LATERAL app_data.apply_promotion_target_retention_action(
  actor.app_user_id, actor.workspace_id, actor.project_id,
  (person.target->>'target_id')::uuid, 'renew', 'purpose_confirmed',
  actor.subject || '-0224-retention-review'
) AS action;

DO $control_assert$
BEGIN
  IF (SELECT result->>'status' FROM relationship_concurrent_0224) IS DISTINCT FROM 'accepted'
    OR NOT EXISTS (SELECT 1 FROM relationship_conflict_0224
      WHERE result->>'status' = 'conflict'
        AND result->'conflicting_fields' = '["stage"]'::jsonb
        AND result#>>'{current,revision_number}' = '3')
    OR NOT EXISTS (SELECT 1 FROM relationship_resolution_0224
      WHERE result->>'status' = 'accepted'
        AND result#>>'{relationship,revision_number}' = '4'
        AND result#>>'{relationship,stage}' = '2'
        AND result#>>'{relationship,follow_up_note}' = '0224 follow-up note') THEN
    RAISE EXCEPTION '0224 relationship conflict or explicit resolution failed';
  END IF;
  IF (SELECT retention_months FROM retention_policy_0224) <> 12
    OR NOT EXISTS (SELECT 1 FROM retention_event_0224
      WHERE result->>'status' = 'active' AND result->>'duplicate' = 'false')
    OR (SELECT count(*) FROM app_data.promotion_targets
      WHERE promotion_target_id IN (
        (SELECT (target->>'target_id')::uuid FROM target_person_0224),
        (SELECT (target->>'target_id')::uuid FROM target_institution_0224)
      ) AND status = 'active') <> 2
    OR NOT EXISTS (SELECT 1 FROM app_data.contact_target_links
      WHERE contact_id = (SELECT subject || '-0224-contact' FROM actor_0221)
        AND promotion_target_id = (SELECT (target->>'target_id')::uuid FROM target_person_0224)) THEN
    RAISE EXCEPTION '0224 retention review or retained target state failed';
  END IF;
END
$control_assert$;

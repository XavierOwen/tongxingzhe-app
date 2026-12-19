CREATE TEMP TABLE before_0279 AS SELECT pg_temp.fixture_database_state() AS state;
CREATE TEMP TABLE members_before_0279 AS TABLE app_data.organization_memberships;
CREATE TEMP TABLE rows_before_0279 AS TABLE followup_rows_0277;

-- 0277 assumed the latest editor also authored the current projection.
-- Actual retention redaction of an ended relationship has no new revision.
DO $old_projection$
BEGIN
  IF (SELECT count(*) FROM redaction_relations_0279 r JOIN projections_0277 p
      ON p.row_key=jsonb_build_object('relationship_id',r.relationship_id)
      WHERE r.ended AND p.valid_source IS NOT TRUE)<>2
  THEN RAISE EXCEPTION '0279 expected two real redaction-updater differences'; END IF;
  BEGIN
    PERFORM pg_temp.unlink_followup_0277(app_user_id,cycle) FROM actor_0226;
    RAISE EXCEPTION '0279 prior projection incorrectly accepted the redaction history';
  EXCEPTION WHEN SQLSTATE '55000' THEN
    IF SQLERRM<>'0277 inconsistent follow-up source' THEN RAISE; END IF;
  END;
  IF (SELECT state FROM before_0279) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS(TABLE keys_0277) OR EXISTS(TABLE changes_0277)
  THEN RAISE EXCEPTION '0279 prior projection refusal changed rows'; END IF;
END
$old_projection$;

-- For an anonymized endpoint, keep the complete target and retention event
-- consistent. An organization event must at least match a member interval.
-- The event itself does not store a separate authorization capability.
CREATE TEMP VIEW target_retention_sources_0279 AS
SELECT t.promotion_target_id,t.workspace_id,t.target_type,t.status,t.anonymized_at,t.created_by_app_user_id,t.deleted_creator_key,
  (CASE WHEN t.status='active' THEN evidence.event_count=0
    ELSE t.status='anonymized' AND t.display_name='已匿名化对象' AND t.phone IS NULL AND t.email IS NULL
      AND evidence.event_count=1 AND evidence.valid_events END) AS valid_source,
  ARRAY[t.created_by_app_user_id]||coalesce(evidence.actors,'{}'::uuid[]) AS related_actors,
  ARRAY[t.deleted_creator_key]||coalesce(evidence.author_keys,'{}'::uuid[]) AS related_keys
FROM app_data.promotion_targets t JOIN app_data.workspaces w USING(workspace_id)
CROSS JOIN LATERAL (
  SELECT count(*) AS event_count,array_agg(e.actor_app_user_id) AS actors,array_agg(e.deleted_retention_actor_key) AS author_keys,
    bool_and((e.workspace_id=t.workspace_id AND e.occurred_at=t.anonymized_at
      AND e.reason=t.anonymization_reason
      AND CASE WHEN w.workspace_kind='personal' THEN
        e.actor_app_user_id=w.personal_owner_app_user_id AND e.deleted_retention_actor_key IS NULL
      WHEN w.workspace_kind='organization' THEN EXISTS (
        SELECT FROM app_data.organization_memberships m
        WHERE m.organization_workspace_id=t.workspace_id
          AND (m.app_user_id,m.deleted_author_key) IS NOT DISTINCT FROM (e.actor_app_user_id,e.deleted_retention_actor_key)
          AND tstzrange(m.active_from_utc,m.inactive_from_utc,'[)') @> e.occurred_at)
      ELSE false END) IS TRUE) AS valid_events
  FROM app_data.promotion_target_retention_events e
  WHERE e.promotion_target_id=t.promotion_target_id AND e.event_type='anonymized'
) evidence;

CREATE TEMP VIEW institution_sources_0279 AS
WITH sources AS (
  SELECT p.tableoid AS relation_id,jsonb_build_object('relationship_id',p.relationship_id) AS row_key,
    p.relationship_id,p.workspace_id,p.created_by_app_user_id AS creator,p.updated_by_app_user_id AS updater,
    first.changed_by_app_user_id AS initial_actor,last.changed_by_app_user_id AS current_actor,
    (first.revision_number=1 AND last.revision_number=p.current_revision
      AND (p.created_by_app_user_id,p.deleted_creator_key) IS NOT DISTINCT FROM (first.changed_by_app_user_id,first.deleted_editor_key)
      AND last.new_status=CASE WHEN p.ended_at IS NULL THEN 'active' ELSE 'ended' END
      AND p.ended_at IS NOT DISTINCT FROM last.ended_at) AS valid_revisions,
    (person.workspace_id=p.workspace_id AND institution.workspace_id=p.workspace_id
      AND person.target_type='person' AND institution.target_type='institution'
      AND person.valid_source AND institution.valid_source
      AND CASE WHEN person.status='active' AND institution.status='active' THEN true
        ELSE p.ended_at IS NOT NULL AND (p.role_description IS NULL OR p.role_description='[已匿名化]')
          AND (person.status='active' OR p.ended_at<=person.anonymized_at)
          AND (institution.status='active' OR p.ended_at<=institution.anonymized_at) END) AS valid_endpoints,
    CASE
      WHEN p.updated_at=last.changed_at
        AND (p.updated_by_app_user_id,p.deleted_updater_key) IS NOT DISTINCT FROM (last.changed_by_app_user_id,last.deleted_editor_key)
      THEN 'revision'
      WHEN p.ended_at IS NOT NULL AND p.role_description='[已匿名化]' AND p.updated_at>last.changed_at
        AND p.updated_at=least(person.anonymized_at,institution.anonymized_at)
        AND redaction.event_count=1 AND redaction.same_actor
      THEN 'retention_event'
    END AS updater_source,
    (p.deleted_creator_key IS NOT NULL OR p.deleted_updater_key IS NOT NULL OR first.deleted_editor_key IS NOT NULL
      OR last.deleted_editor_key IS NOT NULL) AS archived,
    ARRAY[p.created_by_app_user_id,p.updated_by_app_user_id,first.changed_by_app_user_id,last.changed_by_app_user_id]
      ||coalesce(person.related_actors,'{}'::uuid[])||coalesce(institution.related_actors,'{}'::uuid[]) AS related_actors,
    ARRAY[p.deleted_creator_key,p.deleted_updater_key,first.deleted_editor_key,last.deleted_editor_key]
      ||coalesce(person.related_keys,'{}'::uuid[])||coalesce(institution.related_keys,'{}'::uuid[]) AS related_keys
  FROM app_data.promotion_target_institution_relationships p
  LEFT JOIN app_data.promotion_target_institution_relation_revisions first ON (first.relationship_id,first.revision_number)=(p.relationship_id,1)
  LEFT JOIN app_data.promotion_target_institution_relation_revisions last ON (last.relationship_id,last.revision_number)=(p.relationship_id,p.current_revision)
  LEFT JOIN target_retention_sources_0279 person ON person.promotion_target_id=p.person_target_id
  LEFT JOIN target_retention_sources_0279 institution ON institution.promotion_target_id=p.institution_target_id
  CROSS JOIN LATERAL (
    SELECT count(*) AS event_count,bool_and(
      (e.actor_app_user_id,e.deleted_retention_actor_key) IS NOT DISTINCT FROM (p.updated_by_app_user_id,p.deleted_updater_key)
    ) AS same_actor
    FROM app_data.promotion_target_retention_events e JOIN app_data.promotion_targets t USING(promotion_target_id)
    WHERE t.promotion_target_id IN (p.person_target_id,p.institution_target_id)
      AND e.event_type='anonymized' AND e.workspace_id=p.workspace_id AND t.workspace_id=p.workspace_id
      AND e.occurred_at=p.updated_at AND t.status='anonymized'
      AND t.anonymized_at=e.occurred_at AND t.anonymization_reason=e.reason
  ) redaction
)
SELECT s.*,(s.valid_revisions AND s.valid_endpoints AND s.updater_source IS NOT NULL) AS valid_source FROM sources s;

-- Retain the project projection rule. The institution projection has two
-- documented sources for its updater: a revision or a later redaction.
CREATE OR REPLACE TEMP VIEW projections_0277 AS
SELECT p.tableoid AS relation_id,jsonb_build_object('promotion_target_id',p.promotion_target_id,'project_id',p.project_id) AS row_key,
  p.established_by_app_user_id AS creator,p.updated_by_app_user_id AS updater,first.changed_by_app_user_id AS initial_actor,last.changed_by_app_user_id AS current_actor,
  (first.revision_number=1 AND last.revision_number=p.current_revision
    AND (p.established_by_app_user_id,p.deleted_establisher_key) IS NOT DISTINCT FROM (first.changed_by_app_user_id,first.deleted_editor_key)
    AND (p.updated_by_app_user_id,p.deleted_updater_key) IS NOT DISTINCT FROM (last.changed_by_app_user_id,last.deleted_editor_key)
    AND p.current_stage=last.new_stage AND p.current_lifecycle_status=last.new_lifecycle_status
    AND p.current_follow_up_note IS NOT DISTINCT FROM last.follow_up_note) AS valid_source,
  (p.deleted_establisher_key IS NOT NULL OR p.deleted_updater_key IS NOT NULL OR first.deleted_editor_key IS NOT NULL OR last.deleted_editor_key IS NOT NULL) AS archived
FROM app_data.promotion_target_project_relationships p
LEFT JOIN app_data.promotion_target_relationship_revisions first ON (first.promotion_target_id,first.project_id,first.revision_number)=(p.promotion_target_id,p.project_id,1)
LEFT JOIN app_data.promotion_target_relationship_revisions last ON (last.promotion_target_id,last.project_id,last.revision_number)=(p.promotion_target_id,p.project_id,p.current_revision)
UNION ALL SELECT relation_id,row_key,creator,updater,initial_actor,current_actor,valid_source,archived FROM institution_sources_0279;

-- A retirement can also change a retention event or endpoint without
-- changing the relation's own two actor fields. Follow those references in
-- both the preflight and the postflight, using the actual transition keys.
DO $scope$
DECLARE original text:=pg_get_functiondef('pg_temp.unlink_followup_0277(uuid,uuid)'::regprocedure);
  pre_anchor constant text:='OR EXISTS (SELECT FROM projections_0277 p WHERE actor IN (creator,updater,initial_actor,current_actor) AND valid_source IS NOT TRUE)';
  post_anchor constant text:='WHERE r.aligned IS NOT TRUE)';
BEGIN
  IF length(original)-length(replace(original,pre_anchor,''))<>length(pre_anchor)
    OR length(original)-length(replace(original,post_anchor,''))<>length(post_anchor)
  THEN RAISE EXCEPTION '0279 follow-up scope drift'; END IF;
  original:=replace(original,pre_anchor,pre_anchor||
    E'\n    OR EXISTS (SELECT FROM institution_sources_0279 s WHERE actor=ANY(s.related_actors) AND s.valid_source IS NOT TRUE)');
  original:=replace(original,post_anchor,post_anchor||
    E'\n    OR EXISTS (SELECT FROM institution_sources_0279 s JOIN changes_0277 x ON x.author_key=ANY(s.related_keys) WHERE s.valid_source IS NOT TRUE)');
  EXECUTE original;
END
$scope$;

DO $old_endpoint$
DECLARE a record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  IF EXISTS (SELECT FROM institution_sources_0279 WHERE workspace_id IN (a.org_id,a.second_org_id)
      AND valid_source IS NOT TRUE)
    OR EXISTS (SELECT FROM redaction_relations_0279 r JOIN institution_sources_0279 s USING(relationship_id)
      WHERE s.updater_source IS DISTINCT FROM CASE WHEN r.ended THEN 'retention_event' ELSE 'revision' END)
    OR NOT EXISTS (SELECT FROM personal_redaction_0279 r JOIN institution_sources_0279 s USING(relationship_id)
      WHERE s.updater_source='retention_event' AND s.valid_source)
  THEN RAISE EXCEPTION '0279 real redaction provenance not recognized'; END IF;
  BEGIN
    PERFORM pg_temp.unlink_followup_0277(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0279 prior endpoint guard accepted an anonymized endpoint';
  EXCEPTION WHEN invalid_parameter_value THEN
    IF SQLERRM<>'institution relationship endpoints are invalid' THEN RAISE; END IF;
  END;
  IF (SELECT state FROM before_0279) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS(TABLE keys_0277) OR EXISTS(TABLE changes_0277)
  THEN RAISE EXCEPTION '0279 endpoint guard refusal left a partial transition'; END IF;
END
$old_endpoint$;

-- Admit only the exact verified identity-only update before the active
-- endpoint guard, for already ended, redacted relationships. The normal
-- endpoint and existing retention-redaction branches remain unchanged.
DO $guard$
DECLARE original pg_proc%ROWTYPE; revised text;
  anchor constant text:='  IF person_row.promotion_target_id IS NULL';
  branch constant text:=$branch$  IF TG_OP='UPDATE'
    AND person_row.promotion_target_id IS NOT NULL AND institution_row.promotion_target_id IS NOT NULL
    AND person_row.workspace_id=OLD.workspace_id AND institution_row.workspace_id=OLD.workspace_id
    AND person_row.target_type='person' AND institution_row.target_type='institution'
    AND (person_row.status='anonymized' OR institution_row.status='anonymized')
    AND OLD.ended_at IS NOT NULL AND (OLD.role_description IS NULL OR OLD.role_description='[已匿名化]')
    AND (person_row.status='active' OR (person_row.display_name='已匿名化对象' AND person_row.phone IS NULL
      AND person_row.email IS NULL AND OLD.ended_at<=person_row.anonymized_at))
    AND (institution_row.status='active' OR (institution_row.display_name='已匿名化对象' AND institution_row.phone IS NULL
      AND institution_row.email IS NULL AND OLD.ended_at<=institution_row.anonymized_at))
    AND (to_jsonb(OLD)-ARRAY['created_by_app_user_id','updated_by_app_user_id','deleted_creator_key','deleted_updater_key'])
      =(to_jsonb(NEW)-ARRAY['created_by_app_user_id','updated_by_app_user_id','deleted_creator_key','deleted_updater_key'])
    AND EXISTS (SELECT FROM pg_temp.changes_0277 x
      WHERE x.relation=TG_RELID AND x.old_document=to_jsonb(OLD) AND x.new_document=to_jsonb(NEW)
      AND ((OLD.created_by_app_user_id,OLD.deleted_creator_key) IS NOT DISTINCT FROM (NEW.created_by_app_user_id,NEW.deleted_creator_key)
        OR (OLD.created_by_app_user_id IS NOT NULL AND OLD.deleted_creator_key IS NULL
          AND NEW.created_by_app_user_id IS NULL AND NEW.deleted_creator_key=x.author_key))
      AND ((OLD.updated_by_app_user_id,OLD.deleted_updater_key) IS NOT DISTINCT FROM (NEW.updated_by_app_user_id,NEW.deleted_updater_key)
        OR (OLD.updated_by_app_user_id IS NOT NULL AND OLD.deleted_updater_key IS NULL
          AND NEW.updated_by_app_user_id IS NULL AND NEW.deleted_updater_key=x.author_key)))
  THEN RETURN NEW; END IF;
$branch$;
BEGIN
  SELECT * INTO STRICT original FROM pg_proc WHERE oid='app_data.validate_promotion_target_institution_relation()'::regprocedure;
  IF length(original.prosrc)-length(replace(original.prosrc,anchor,''))<>length(anchor)
  THEN RAISE EXCEPTION '0279 institution endpoint guard drift'; END IF;
  revised:=replace(original.prosrc,anchor,branch||anchor);
  EXECUTE replace(pg_get_functiondef(original.oid),original.prosrc,revised);
  IF NOT EXISTS (SELECT FROM pg_proc p WHERE p.oid=original.oid
    AND p.prosrc=revised AND to_jsonb(p)-'prosrc'=to_jsonb(original)-'prosrc')
  THEN RAISE EXCEPTION '0279 institution guard metadata drift'; END IF;
END
$guard$;

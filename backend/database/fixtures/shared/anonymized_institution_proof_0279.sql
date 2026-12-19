DO $preflight$
DECLARE a record; redaction record; reverse_case record; issue text; saved jsonb:=(SELECT state FROM before_0279);
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  SELECT * INTO STRICT redaction FROM redaction_relations_0279 WHERE label='org_a' AND ended;
  SELECT * INTO STRICT reverse_case FROM reverse_relation_0279;
  IF NOT EXISTS (SELECT FROM institution_sources_0279 s WHERE s.relationship_id=reverse_case.relationship_id
      AND s.updater_source='retention_event' AND s.valid_source
      AND s.creator=a.other_id AND s.updater=a.other_id AND s.initial_actor=a.other_id AND s.current_actor=a.other_id
      AND a.app_user_id=ANY(s.related_actors))
    OR EXISTS (SELECT FROM role_rows_0277 r WHERE r.actor_id=a.app_user_id AND
      (r.document->>'relationship_id')::uuid=reverse_case.relationship_id)
  THEN RAISE EXCEPTION '0279 reverse-only retention reference missing'; END IF;

  FOREACH issue IN ARRAY ARRAY['wrong event actor','wrong event time','other workspace','missing event',
    'later endpoint actor','unredacted role','ambiguous event','reverse-only earlier event'] LOOP
    BEGIN
      SET LOCAL session_replication_role=replica;
      CASE issue
        WHEN 'wrong event actor' THEN
          UPDATE app_data.promotion_target_retention_events SET actor_app_user_id=a.app_user_id
          WHERE event_id=(SELECT event_id FROM anonymizations_0279 WHERE label='org_a_institution');
        WHEN 'wrong event time' THEN
          UPDATE app_data.promotion_target_retention_events SET occurred_at=occurred_at+interval '1 microsecond'
          WHERE event_id=(SELECT event_id FROM anonymizations_0279 WHERE label='org_a_institution');
        WHEN 'other workspace' THEN
          UPDATE app_data.promotion_target_retention_events SET workspace_id=a.second_org_id
          WHERE event_id=(SELECT event_id FROM anonymizations_0279 WHERE label='org_a_institution');
        WHEN 'missing event' THEN
          DELETE FROM app_data.promotion_target_retention_events
          WHERE event_id=(SELECT event_id FROM anonymizations_0279 WHERE label='org_b_person');
        WHEN 'later endpoint actor' THEN
          -- The later actual anonymization did not modify an already
          -- redacted relation. Its valid event cannot justify a new updater.
          UPDATE app_data.promotion_target_institution_relationships SET updated_by_app_user_id=a.app_user_id,
            updated_at=(SELECT event_time FROM anonymizations_0279 WHERE label='org_a_person')
          WHERE relationship_id=redaction.relationship_id;
        WHEN 'unredacted role' THEN
          UPDATE app_data.promotion_target_institution_relationships SET role_description='Synthetic forbidden restoration'
          WHERE relationship_id=redaction.relationship_id;
        WHEN 'ambiguous event' THEN
          INSERT INTO app_data.promotion_target_retention_events(workspace_id,promotion_target_id,actor_app_user_id,event_type,reason,occurred_at,mutation_id)
          SELECT workspace_id,promotion_target_id,actor_app_user_id,event_type,reason,occurred_at,'0279-overlapping-anonymization'
          FROM app_data.promotion_target_retention_events
          WHERE event_id=(SELECT event_id FROM anonymizations_0279 WHERE label='org_a_institution');
        WHEN 'reverse-only earlier event' THEN
          UPDATE app_data.promotion_target_retention_events SET occurred_at=occurred_at+interval '1 microsecond'
          WHERE event_id=reverse_case.first_event_id;
      END CASE;
      SET LOCAL session_replication_role=origin;
      PERFORM pg_temp.unlink_followup_0277(a.app_user_id,a.cycle);
      RAISE EXCEPTION '0279 accepted %',issue;
    EXCEPTION WHEN SQLSTATE '55000' THEN
      IF SQLERRM<>'0277 inconsistent follow-up source' THEN RAISE; END IF;
    END;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR EXISTS(TABLE keys_0277) OR EXISTS(TABLE changes_0277)
    THEN RAISE EXCEPTION '0279 refusal of % changed history',issue; END IF;
  END LOOP;

  -- The new branch cannot act without a precise transition proof.
  BEGIN
    UPDATE app_data.promotion_target_institution_relationships SET created_by_app_user_id=a.other_id
    WHERE relationship_id=redaction.relationship_id;
    RAISE EXCEPTION '0279 allowed an unproved anonymized relationship identity rewrite';
  EXCEPTION WHEN invalid_parameter_value THEN
    IF SQLERRM<>'institution relationship endpoints are invalid' THEN RAISE; END IF;
  END;
  BEGIN
    INSERT INTO app_data.promotion_target_institution_relationships(workspace_id,person_target_id,institution_target_id,
      relationship_kind,created_by_app_user_id,updated_by_app_user_id)
    VALUES(redaction.workspace_id,redaction.person,redaction.institution,'partnership_service',a.other_id,a.other_id);
    RAISE EXCEPTION '0279 ordinary insertion accepted anonymized endpoints';
  EXCEPTION WHEN invalid_parameter_value THEN
    IF SQLERRM<>'institution relationship endpoints are invalid' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0279 unproved writes changed history'; END IF;
END
$preflight$;

SAVEPOINT late_failure_0279;
CREATE FUNCTION pg_temp.fail_creation_0279() RETURNS trigger LANGUAGE plpgsql AS $fault$
BEGIN
  IF NOT EXISTS (SELECT FROM app_data.promotion_target_institution_relationships p
      JOIN redaction_relations_0279 r USING(relationship_id)
      WHERE r.label='org_b' AND r.ended AND p.updated_by_app_user_id IS NULL AND p.deleted_updater_key IS NOT NULL
        AND p.role_description='[已匿名化]')
    OR NOT EXISTS (SELECT FROM app_data.promotion_target_retention_events e JOIN reverse_relation_0279 r ON r.second_event_id=e.event_id
      WHERE e.actor_app_user_id IS NULL AND e.deleted_retention_actor_key IS NOT NULL)
  THEN RAISE EXCEPTION '0279 late failure did not reach archived relationship and independent retention event'; END IF;
  RAISE EXCEPTION USING ERRCODE='P0279',MESSAGE='0279 simulated final creation receipt failure';
END
$fault$;
CREATE TRIGGER fail_creation_0279 AFTER UPDATE ON app_data.promotion_target_creation_requests
FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_creation_0279();
DO $atomic$
BEGIN
  BEGIN
    PERFORM pg_temp.unlink_followup_0277(app_user_id,cycle) FROM actor_0226;
    RAISE EXCEPTION '0279 missed the late fault';
  EXCEPTION WHEN SQLSTATE 'P0279' THEN NULL; END;
  IF (SELECT state FROM before_0279) IS DISTINCT FROM pg_temp.fixture_database_state()
    OR EXISTS(TABLE keys_0277) OR EXISTS(TABLE changes_0277)
  THEN RAISE EXCEPTION '0279 late failure left partial history'; END IF;
END
$atomic$;
ROLLBACK TO late_failure_0279;

CREATE TEMP TABLE scope_counts_0279 AS
SELECT count(*) AS role_count,count(DISTINCT (relation_id,row_key)) AS row_count
FROM role_rows_0277 WHERE actor_id=(SELECT app_user_id FROM actor_0226);
CREATE TEMP TABLE identity_fields_0279 AS
SELECT relation,ARRAY(SELECT field FROM roles_0277 r
  CROSS JOIN LATERAL unnest(ARRAY[r.actor_column,r.key_column]) field WHERE r.relation=s.relation) AS fields
FROM (SELECT DISTINCT relation FROM roles_0277) s;
CREATE TEMP VIEW row_versions_0279 AS
SELECT jsonb_agg(v ORDER BY v) AS versions FROM (
  SELECT organization_membership_id::text||ctid AS v FROM app_data.organization_memberships
  UNION ALL SELECT relation_id::text||row_key::text||row_version FROM followup_rows_0277
) rows;

DO $success$
DECLARE a record; expected record; converted record; replay record; saved jsonb; versions jsonb;
  changed_tables text[]:=ARRAY['app_data.organization_memberships']||ARRAY(SELECT DISTINCT relation::text FROM roles_0277);
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  SELECT * INTO STRICT expected FROM scope_counts_0279;
  IF EXISTS (SELECT FROM app_data.promotion_target_assignments t JOIN app_data.promotion_targets p USING(promotion_target_id)
    WHERE t.app_user_id=a.app_user_id AND t.ended_at IS NULL AND p.workspace_id IN (a.org_id,a.second_org_id))
  THEN RAISE EXCEPTION '0279 already anonymized assignments should all be ended'; END IF;
  SELECT * INTO STRICT converted FROM pg_temp.unlink_followup_0277(a.app_user_id,a.cycle);
  IF (converted.members_changed,converted.rows_changed,converted.roles_changed,converted.assignments_ended)
    IS DISTINCT FROM (2::bigint,expected.row_count,expected.role_count,0::bigint)
    OR EXISTS(TABLE keys_0277) OR EXISTS(TABLE changes_0277)
  THEN RAISE EXCEPTION '0279 unexpected joint conversion: %',converted; END IF;
  RAISE NOTICE '0279 converted % history rows and % roles plus % membership rows',converted.rows_changed,converted.roles_changed,converted.members_changed;
  saved:=pg_temp.fixture_database_state();

  IF saved-changed_tables IS DISTINCT FROM (SELECT state FROM before_0279)-changed_tables
    OR EXISTS (SELECT FROM members_before_0279 b FULL JOIN app_data.organization_memberships m USING(organization_membership_id)
      WHERE CASE WHEN b.app_user_id=a.app_user_id THEN m.app_user_id IS NOT NULL OR m.deleted_author_key IS NULL
        OR to_jsonb(b)-'app_user_id'-'deleted_author_key' IS DISTINCT FROM to_jsonb(m)-'app_user_id'-'deleted_author_key'
      ELSE to_jsonb(b) IS DISTINCT FROM to_jsonb(m) END)
    OR EXISTS (SELECT FROM rows_before_0279 b FULL JOIN followup_rows_0277 r USING(relation_id,row_key)
      JOIN identity_fields_0279 f ON f.relation=coalesce(b.relation_id,r.relation_id)
      WHERE b.document-(f.fields||ARRAY['deleted_organization_workspace_id']) IS DISTINCT FROM
        r.document-(f.fields||ARRAY['deleted_organization_workspace_id']))
    OR EXISTS (SELECT FROM role_rows_0277 r JOIN rows_before_0279 b USING(relation_id,row_key)
      WHERE CASE WHEN (b.document->>r.actor_column)::uuid=a.app_user_id
        THEN r.actor_id IS NOT NULL OR r.deleted_key IS NULL OR NOT EXISTS (
          SELECT FROM app_data.organization_memberships m WHERE m.organization_workspace_id=r.workspace_id
            AND m.deleted_author_key=r.deleted_key AND m.app_user_id IS NULL)
        ELSE r.actor_id IS DISTINCT FROM (b.document->>r.actor_column)::uuid
          OR r.deleted_key IS DISTINCT FROM (b.document->>r.key_column)::uuid END)
    OR (SELECT count(DISTINCT deleted_key) FROM role_rows_0277 WHERE workspace_id IN (a.org_id,a.second_org_id))<>2
    OR EXISTS (SELECT FROM role_rows_0277 WHERE workspace_id IN (a.org_id,a.second_org_id) AND deleted_key IS NOT NULL
      GROUP BY workspace_id HAVING count(DISTINCT deleted_key)<>1)
    OR EXISTS (SELECT FROM institution_sources_0279 WHERE workspace_id IN (a.org_id,a.second_org_id) AND valid_source IS NOT TRUE)
    OR EXISTS (SELECT FROM redaction_relations_0279 r JOIN institution_sources_0279 s USING(relationship_id)
      JOIN app_data.promotion_target_institution_relationships p USING(relationship_id)
      JOIN app_data.promotion_target_institution_relation_revisions v ON v.relationship_id=p.relationship_id AND v.revision_number=p.current_revision
      WHERE s.updater_source IS DISTINCT FROM CASE WHEN r.ended THEN 'retention_event' ELSE 'revision' END
        OR p.role_description IS DISTINCT FROM '[已匿名化]' OR p.current_revision<>2 OR p.updated_at<>r.redaction_time
        OR CASE WHEN r.redaction_actor=a.app_user_id THEN p.updated_by_app_user_id IS NOT NULL OR p.deleted_updater_key IS NULL
          ELSE p.updated_by_app_user_id IS DISTINCT FROM r.redaction_actor OR p.deleted_updater_key IS NOT NULL END
        OR CASE WHEN (CASE WHEN r.ended THEN r.last_editor ELSE r.redaction_actor END)=a.app_user_id
          THEN v.changed_by_app_user_id IS NOT NULL OR v.deleted_editor_key IS NULL
          ELSE v.changed_by_app_user_id IS DISTINCT FROM CASE WHEN r.ended THEN r.last_editor ELSE r.redaction_actor END
            OR v.deleted_editor_key IS NOT NULL END)
    OR EXISTS (SELECT FROM anonymizations_0279 x JOIN app_data.promotion_targets t ON t.promotion_target_id=x.target_id
      WHERE t.status<>'anonymized' OR t.display_name<>'已匿名化对象' OR t.phone IS NOT NULL OR t.email IS NOT NULL
        OR t.anonymized_at IS DISTINCT FROM x.event_time)
  THEN RAISE EXCEPTION '0279 non-identity business facts, historical roles or anonymization changed'; END IF;

  -- The relation with only B authors must have the exact original physical
  -- rows, while A's later retention event was reassigned to the organization key.
  IF EXISTS (SELECT FROM rows_before_0279 b JOIN reverse_relation_0279 q
      ON (b.document->>'relationship_id')::uuid=q.relationship_id
        OR (b.document->>'promotion_target_id')::uuid IN (q.person,q.institution)
      LEFT JOIN followup_rows_0277 r USING(relation_id,row_key)
      WHERE b.relation_id<>'app_data.promotion_target_retention_events'::regclass
        AND (b.document,b.row_version) IS DISTINCT FROM (r.document,r.row_version))
    OR NOT EXISTS (SELECT FROM reverse_relation_0279 q JOIN app_data.promotion_target_retention_events first ON first.event_id=q.first_event_id
      JOIN app_data.promotion_target_retention_events last ON last.event_id=q.second_event_id
      JOIN institution_sources_0279 s ON s.relationship_id=q.relationship_id
      WHERE first.actor_app_user_id=a.other_id AND first.deleted_retention_actor_key IS NULL
        AND last.actor_app_user_id IS NULL AND last.deleted_retention_actor_key IS NOT NULL
        AND s.valid_source AND s.updater_source='retention_event' AND s.updater=a.other_id)
  THEN RAISE EXCEPTION '0279 reverse-only case rewrote the independent actor'; END IF;

  SELECT row_versions_0279.versions INTO STRICT versions FROM row_versions_0279;
  PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  SELECT * INTO STRICT replay FROM pg_temp.unlink_followup_0277(a.app_user_id,a.cycle);
  IF (replay.members_changed,replay.rows_changed,replay.roles_changed,replay.assignments_ended)
    IS DISTINCT FROM (0::bigint,0::bigint,0::bigint,0::bigint)
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state() OR versions IS DISTINCT FROM (SELECT r.versions FROM row_versions_0279 r)
  THEN RAISE EXCEPTION '0279 repeat retirement changed roles or row versions'; END IF;
END
$success$;

-- The original real personal writer and its idempotency remain available
-- while the candidate schema and guards are present.
SAVEPOINT personal_writer_0279;
DO $personal$
DECLARE c record; new_person uuid; new_institution uuid; new_relation uuid; receipt jsonb; saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT c FROM personal_redaction_0279;
  SELECT result INTO STRICT receipt FROM app_data.apply_promotion_target_retention_action(
    c.actor_id,c.workspace_id,c.project_id,c.person,'anonymize','withdrawal',c.retention_mutation);
  IF receipt->>'status' IS DISTINCT FROM 'anonymized' OR receipt->>'duplicate' IS DISTINCT FROM 'true'
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0279 original personal retention replay changed'; END IF;

  SELECT (target->>'target_id')::uuid INTO STRICT new_person FROM app_data.create_promotion_target(
    c.actor_id,c.workspace_id,c.project_id,'person','0279 current person','+1 312 555 0299',NULL,'0279-live-person');
  SELECT (target->>'target_id')::uuid INTO STRICT new_institution FROM app_data.create_promotion_target(
    c.actor_id,c.workspace_id,c.project_id,'institution','0279 current institution',NULL,NULL,'0279-live-institution');
  SELECT (result#>>'{relationship,relationship_id}')::uuid INTO STRICT new_relation FROM app_data.create_target_institution_relationship(
    c.actor_id,c.workspace_id,c.project_id,new_person,new_institution,'partnership_service','0279 current role','0279-live-create');
  PERFORM app_data.end_target_institution_relationship(c.actor_id,c.workspace_id,c.project_id,new_relation,1,'0279-live-end');
  SELECT result INTO STRICT receipt FROM app_data.apply_promotion_target_retention_action(
    c.actor_id,c.workspace_id,c.project_id,new_person,'anonymize','withdrawal','0279-live-retention');
  PERFORM set_config('app_data.anonymizing_promotion_target_id','',true);
  IF receipt->>'status' IS DISTINCT FROM 'anonymized'
    OR NOT EXISTS (SELECT FROM institution_sources_0279 s JOIN app_data.promotion_target_institution_relationships p USING(relationship_id)
      WHERE s.relationship_id=new_relation AND s.valid_source AND s.updater_source='retention_event'
        AND p.role_description='[已匿名化]' AND p.current_revision=2 AND p.updated_by_app_user_id=c.actor_id
        AND p.deleted_updater_key IS NULL AND p.deleted_creator_key IS NULL)
  THEN RAISE EXCEPTION '0279 ordinary personal retention redaction changed under candidate'; END IF;
END
$personal$;
ROLLBACK TO personal_writer_0279;

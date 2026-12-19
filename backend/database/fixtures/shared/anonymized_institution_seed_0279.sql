-- Requires the 0277 seed in the caller's transaction. Organization rows are
-- synthetic; the ordinary relationship writer is scoped to personal spaces.
\set ON_ERROR_STOP on
-- The 0226 seed backdates A. B must also belong to both organizations
-- before the synthetic actions, with project and capability periods nested
-- inside the membership period.
SET LOCAL session_replication_role=replica;
UPDATE app_data.organization_memberships m SET active_from_utc=now()-interval '2 hours'
FROM actor_0226 a WHERE m.app_user_id=a.other_id
  AND m.organization_workspace_id IN (a.org_id,a.second_org_id) AND m.inactive_from_utc IS NULL;
UPDATE app_data.organization_owner_assignments o SET active_from_utc=now()-interval '119 minutes'
FROM app_data.organization_memberships m,actor_0226 a
WHERE o.organization_membership_id=m.organization_membership_id AND m.app_user_id=a.other_id
  AND m.organization_workspace_id IN (a.org_id,a.second_org_id) AND o.inactive_from_utc IS NULL;
UPDATE app_data.project_memberships p SET active_from_utc=now()-interval '118 minutes'
FROM app_data.organization_memberships m,actor_0226 a
WHERE p.organization_membership_id=m.organization_membership_id AND m.app_user_id=a.other_id
  AND m.organization_workspace_id IN (a.org_id,a.second_org_id) AND p.inactive_from_utc IS NULL;
UPDATE app_data.management_report_capability_grants g SET active_from_utc=now()-interval '117 minutes'
FROM app_data.project_memberships p,app_data.organization_memberships m,actor_0226 a
WHERE g.project_membership_id=p.project_membership_id AND p.organization_membership_id=m.organization_membership_id
  AND m.app_user_id=a.other_id AND m.organization_workspace_id IN (a.org_id,a.second_org_id)
  AND g.inactive_from_utc IS NULL;
-- The 0277 renewal controls precede anonymization in this scenario.
UPDATE app_data.promotion_target_retention_events e SET occurred_at=now()-interval '50 minutes'
FROM samples_0277 s WHERE e.workspace_id=s.workspace_id
  AND e.promotion_target_id IN (s.person,s.control_target) AND e.event_type='renewed';
UPDATE app_data.promotion_target_retention_policies p SET updated_at=now()-interval '100 minutes'
FROM samples_0277 s WHERE p.workspace_id=s.workspace_id;
UPDATE app_data.promotion_target_stage_aliases t SET updated_at=now()-interval '45 minutes'
FROM samples_0277 s WHERE t.project_id=s.project_id;
SET LOCAL session_replication_role=origin;

UPDATE app_data.promotion_targets t SET phone='+1 312 555 0100',email='synthetic@example.test'
FROM samples_0277 s WHERE t.promotion_target_id IN (s.person,s.institution);

CREATE TEMP TABLE redaction_relations_0279 AS
SELECT s.label,s.workspace_id,gen_random_uuid() AS relationship_id,s.person,s.institution,
  CASE WHEN k.ended AND s.label='org_b' THEN a.other_id ELSE a.app_user_id END AS last_editor,
  CASE WHEN s.label='org_a' THEN a.other_id ELSE a.app_user_id END AS redaction_actor,
  CASE WHEN s.label='org_a' THEN s.institution ELSE s.person END AS redaction_target,
  CASE WHEN s.label='org_a' THEN now()-interval '10 minutes' ELSE now()-interval '8 minutes' END AS redaction_time,
  k.ended,k.kind
FROM samples_0277 s CROSS JOIN actor_0226 a
CROSS JOIN (VALUES (true,'membership_affiliation'),(false,'employment_representative')) k(ended,kind);

INSERT INTO app_data.promotion_target_institution_relationships(relationship_id,workspace_id,person_target_id,
  institution_target_id,relationship_kind,role_description,started_at,created_by_app_user_id,created_at,
  updated_by_app_user_id,updated_at)
SELECT r.relationship_id,r.workspace_id,r.person,r.institution,r.kind,'Synthetic role',
  now()-interval '30 minutes',a.app_user_id,now()-interval '30 minutes',a.app_user_id,now()-interval '30 minutes'
FROM redaction_relations_0279 r CROSS JOIN actor_0226 a;
INSERT INTO app_data.promotion_target_institution_relation_revisions(relationship_id,revision_number,event_type,
  new_status,changed_by_app_user_id,changed_at,mutation_id)
SELECT r.relationship_id,1,'created','active',a.app_user_id,now()-interval '30 minutes',
  '0279-create-'||r.relationship_id::text
FROM redaction_relations_0279 r CROSS JOIN actor_0226 a;
UPDATE app_data.promotion_target_institution_relationships t SET ended_at=now()-interval '20 minutes',
  current_revision=2,updated_by_app_user_id=r.last_editor,updated_at=now()-interval '20 minutes'
FROM redaction_relations_0279 r WHERE t.relationship_id=r.relationship_id AND r.ended;
INSERT INTO app_data.promotion_target_institution_relation_revisions(relationship_id,revision_number,event_type,
  old_status,new_status,ended_at,changed_by_app_user_id,changed_at,mutation_id,requested_base_revision)
SELECT r.relationship_id,2,'ended','active','ended',now()-interval '20 minutes',r.last_editor,
  now()-interval '20 minutes','0279-end-'||r.relationship_id::text,1
FROM redaction_relations_0279 r WHERE r.ended;

-- A second organization-B relationship is authored entirely by B. A appears
-- only in the institution's later retention event.
CREATE TEMP TABLE reverse_relation_0279 AS
SELECT gen_random_uuid() AS relationship_id,a.second_org_id AS workspace_id,
  gen_random_uuid() AS person,gen_random_uuid() AS institution,
  gen_random_uuid() AS first_event_id,gen_random_uuid() AS second_event_id,
  now()-interval '12 minutes' AS first_event_time,now()-interval '6 minutes' AS second_event_time
FROM actor_0226 a;
INSERT INTO app_data.promotion_targets(promotion_target_id,workspace_id,target_type,display_name,phone,email,
  created_by_app_user_id,created_at)
SELECT r.person,r.workspace_id,'person','0279 reverse person','+1 312 555 0103','reverse-person@example.test',
  a.other_id,now()-interval '110 minutes' FROM reverse_relation_0279 r CROSS JOIN actor_0226 a
UNION ALL SELECT r.institution,r.workspace_id,'institution','0279 reverse institution','+1 312 555 0104',
  'reverse-institution@example.test',a.other_id,now()-interval '110 minutes'
FROM reverse_relation_0279 r CROSS JOIN actor_0226 a;
INSERT INTO app_data.promotion_target_institution_relationships(relationship_id,workspace_id,person_target_id,
  institution_target_id,relationship_kind,role_description,started_at,created_by_app_user_id,created_at,
  updated_by_app_user_id,updated_at)
SELECT r.relationship_id,r.workspace_id,r.person,r.institution,'partnership_service','Reverse synthetic role',
  now()-interval '30 minutes',a.other_id,now()-interval '30 minutes',a.other_id,now()-interval '30 minutes'
FROM reverse_relation_0279 r CROSS JOIN actor_0226 a;
INSERT INTO app_data.promotion_target_institution_relation_revisions(relationship_id,revision_number,event_type,
  new_status,changed_by_app_user_id,changed_at,mutation_id)
SELECT r.relationship_id,1,'created','active',a.other_id,now()-interval '30 minutes','0279-reverse-create'
FROM reverse_relation_0279 r CROSS JOIN actor_0226 a;
UPDATE app_data.promotion_target_institution_relationships t SET ended_at=now()-interval '20 minutes',
  current_revision=2,updated_at=now()-interval '20 minutes'
FROM reverse_relation_0279 r WHERE t.relationship_id=r.relationship_id;
INSERT INTO app_data.promotion_target_institution_relation_revisions(relationship_id,revision_number,event_type,
  old_status,new_status,ended_at,changed_by_app_user_id,changed_at,mutation_id,requested_base_revision)
SELECT r.relationship_id,2,'ended','active','ended',now()-interval '20 minutes',a.other_id,
  now()-interval '20 minutes','0279-reverse-end',1
FROM reverse_relation_0279 r CROSS JOIN actor_0226 a;

CREATE TEMP TABLE anonymizations_0279(label text,workspace_id uuid,target_id uuid,actor_id uuid,event_id uuid,event_time timestamptz);
INSERT INTO anonymizations_0279
SELECT 'org_a_institution',s.workspace_id,s.institution,a.other_id,gen_random_uuid(),now()-interval '10 minutes'
FROM samples_0277 s CROSS JOIN actor_0226 a WHERE s.label='org_a'
UNION ALL SELECT 'org_b_person',s.workspace_id,s.person,a.app_user_id,gen_random_uuid(),now()-interval '8 minutes'
FROM samples_0277 s CROSS JOIN actor_0226 a WHERE s.label='org_b'
UNION ALL SELECT 'org_a_person',s.workspace_id,s.person,a.app_user_id,gen_random_uuid(),now()-interval '5 minutes'
FROM samples_0277 s CROSS JOIN actor_0226 a WHERE s.label='org_a'
UNION ALL SELECT 'reverse_first',r.workspace_id,r.person,a.other_id,r.first_event_id,r.first_event_time
FROM reverse_relation_0279 r CROSS JOIN actor_0226 a
UNION ALL SELECT 'reverse_second',r.workspace_id,r.institution,a.app_user_id,r.second_event_id,r.second_event_time
FROM reverse_relation_0279 r CROSS JOIN actor_0226 a;

DO $redact$
DECLARE r record;
BEGIN
  FOR r IN SELECT * FROM anonymizations_0279 ORDER BY event_time LOOP
    PERFORM app_data.anonymize_promotion_target_internal(r.actor_id,r.target_id,'withdrawal',r.event_time);
    PERFORM set_config('app_data.anonymizing_promotion_target_id','',true);
    INSERT INTO app_data.promotion_target_retention_events(event_id,workspace_id,promotion_target_id,actor_app_user_id,
      event_type,reason,occurred_at,mutation_id)
    VALUES(r.event_id,r.workspace_id,r.target_id,r.actor_id,'anonymized','withdrawal',r.event_time,'0279-'||r.label);
  END LOOP;
END
$redact$;

-- Independent personal control: retain the actual request identifiers for replay.
CREATE TEMP TABLE personal_redaction_0279(
  relationship_id uuid,actor_id uuid,workspace_id uuid,project_id uuid,person uuid,institution uuid,
  person_request text,institution_request text,create_mutation text,end_mutation text,retention_mutation text,
  event_id uuid,event_time timestamptz);
DO $personal$
DECLARE c record; person_id uuid; institution_id uuid; rel_id uuid; receipt jsonb; event_row record;
BEGIN
  SELECT * INTO STRICT c FROM other_context_0226;
  SELECT (target->>'target_id')::uuid INTO STRICT person_id FROM app_data.create_promotion_target(
    c.app_user_id,c.workspace_id,c.project_id,'person','0279 personal person','+1 312 555 0101',
    'person@example.test','0279-person');
  SELECT (target->>'target_id')::uuid INTO STRICT institution_id FROM app_data.create_promotion_target(
    c.app_user_id,c.workspace_id,c.project_id,'institution','0279 personal institution','+1 312 555 0102',
    'institution@example.test','0279-institution');
  SELECT result INTO STRICT receipt FROM app_data.create_target_institution_relationship(
    c.app_user_id,c.workspace_id,c.project_id,person_id,institution_id,'partnership_service','Personal role','0279-create');
  rel_id:=(receipt#>>'{relationship,relationship_id}')::uuid;
  PERFORM app_data.end_target_institution_relationship(c.app_user_id,c.workspace_id,c.project_id,rel_id,1,'0279-end');
  SELECT result INTO STRICT receipt FROM app_data.apply_promotion_target_retention_action(
    c.app_user_id,c.workspace_id,c.project_id,person_id,'anonymize','withdrawal','0279-retention');
  IF receipt->>'status'<>'anonymized' THEN RAISE EXCEPTION '0279 personal anonymization failed'; END IF;
  PERFORM set_config('app_data.anonymizing_promotion_target_id','',true);
  SELECT event_id,occurred_at INTO STRICT event_row FROM app_data.promotion_target_retention_events
    WHERE actor_app_user_id=c.app_user_id AND mutation_id='0279-retention';
  INSERT INTO personal_redaction_0279 VALUES(rel_id,c.app_user_id,c.workspace_id,c.project_id,person_id,institution_id,
    '0279-person','0279-institution','0279-create','0279-end','0279-retention',event_row.event_id,event_row.occurred_at);
  INSERT INTO anonymizations_0279 VALUES('personal_b',c.workspace_id,person_id,c.app_user_id,event_row.event_id,event_row.occurred_at);
END
$personal$;

DO $verify$
BEGIN
  IF (SELECT count(*) FROM redaction_relations_0279)<>4
    OR (SELECT count(*) FROM anonymizations_0279)<>6
    OR (SELECT count(*) FROM app_data.promotion_target_retention_events e JOIN anonymizations_0279 a USING(event_id)
      WHERE e.workspace_id=a.workspace_id AND e.promotion_target_id=a.target_id AND e.actor_app_user_id=a.actor_id
        AND e.occurred_at=a.event_time AND e.event_type='anonymized')<>6
    OR EXISTS (SELECT FROM redaction_relations_0279 r JOIN app_data.promotion_target_institution_relationships t USING(relationship_id)
      WHERE t.role_description IS DISTINCT FROM '[已匿名化]' OR t.updated_by_app_user_id<>r.redaction_actor
        OR t.updated_at<>r.redaction_time OR t.current_revision<>2 OR t.ended_at IS NULL)
    OR EXISTS (SELECT FROM redaction_relations_0279 r WHERE
      (SELECT count(*) FROM app_data.promotion_target_institution_relation_revisions v WHERE v.relationship_id=r.relationship_id)<>2)
    OR EXISTS (SELECT FROM redaction_relations_0279 r
      JOIN app_data.promotion_target_institution_relation_revisions v USING(relationship_id)
      CROSS JOIN actor_0226 a
      WHERE (v.revision_number=1 AND (v.event_type<>'created' OR v.changed_by_app_user_id<>a.app_user_id
        OR v.changed_at<>now()-interval '30 minutes'))
        OR (v.revision_number=2 AND (v.event_type<>'ended'
          OR v.changed_by_app_user_id<>CASE WHEN r.ended THEN r.last_editor ELSE r.redaction_actor END
          OR v.changed_at<>CASE WHEN r.ended THEN now()-interval '20 minutes' ELSE r.redaction_time END
          OR v.mutation_id<>CASE WHEN r.ended THEN '0279-end-'||r.relationship_id::text
            ELSE 'target-anonymized:'||r.relationship_id::text END))
        OR v.revision_number NOT IN (1,2))
    OR EXISTS (SELECT FROM samples_0277 s JOIN app_data.promotion_target_institution_relationships t USING(relationship_id)
      CROSS JOIN actor_0226 a WHERE t.role_description IS NOT NULL OR t.current_revision<>2
        OR t.updated_by_app_user_id<>CASE WHEN s.label='org_a' THEN a.app_user_id ELSE a.other_id END)
    OR EXISTS (SELECT FROM anonymizations_0279 a JOIN app_data.promotion_targets t ON t.promotion_target_id=a.target_id
      WHERE t.workspace_id<>a.workspace_id OR t.status<>'anonymized' OR t.anonymized_at<>a.event_time
        OR t.phone IS NOT NULL OR t.email IS NOT NULL)
    OR EXISTS (SELECT FROM anonymizations_0279 x JOIN actor_0226 a ON x.workspace_id IN (a.org_id,a.second_org_id)
      WHERE NOT EXISTS (SELECT FROM app_data.organization_memberships m
        WHERE m.organization_workspace_id=x.workspace_id AND m.app_user_id=x.actor_id
          AND tstzrange(m.active_from_utc,m.inactive_from_utc,'[)') @> x.event_time))
    OR NOT EXISTS (SELECT FROM reverse_relation_0279 r
      JOIN app_data.promotion_target_institution_relationships t USING(relationship_id) CROSS JOIN actor_0226 a
      WHERE t.created_by_app_user_id=a.other_id AND t.updated_by_app_user_id=a.other_id
        AND t.updated_at=r.first_event_time AND t.ended_at=now()-interval '20 minutes'
        AND t.current_revision=2 AND t.role_description='[已匿名化]'
        AND (SELECT count(*) FROM app_data.promotion_target_institution_relation_revisions v
          WHERE v.relationship_id=r.relationship_id AND v.changed_by_app_user_id=a.other_id
            AND ((v.revision_number=1 AND v.mutation_id='0279-reverse-create')
              OR (v.revision_number=2 AND v.mutation_id='0279-reverse-end'))) = 2
        AND (SELECT count(*) FROM app_data.promotion_targets p
          WHERE p.promotion_target_id IN (r.person,r.institution) AND p.created_by_app_user_id=a.other_id
            AND p.status='anonymized') = 2
        AND EXISTS (SELECT FROM anonymizations_0279 x WHERE x.event_id=r.first_event_id
          AND x.actor_id=a.other_id AND x.target_id=r.person AND x.event_time=r.first_event_time)
        AND EXISTS (SELECT FROM anonymizations_0279 x WHERE x.event_id=r.second_event_id
          AND x.actor_id=a.app_user_id AND x.target_id=r.institution AND x.event_time=r.second_event_time))
    OR current_setting('app_data.anonymizing_promotion_target_id',true) IS DISTINCT FROM ''
    OR NOT EXISTS (SELECT FROM personal_redaction_0279 p JOIN app_data.promotion_target_institution_relationships t USING(relationship_id)
      WHERE t.role_description='[已匿名化]' AND t.updated_by_app_user_id=p.actor_id AND t.current_revision=2 AND t.ended_at IS NOT NULL)
  THEN RAISE EXCEPTION '0279 synthetic redaction seed differs'; END IF;
END
$verify$;

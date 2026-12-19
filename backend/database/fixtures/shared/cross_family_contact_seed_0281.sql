-- Synthetic organization contacts for the 0275 report seed. Caller owns the
-- transaction; scope_0275 and its canonical sources and memberships exist.
\set ON_ERROR_STOP on
-- 0237 creates the two original-region controls at wall-clock submission
-- time. The 0275 synthetic release clock precedes that instant.
SET LOCAL session_replication_role=replica;
UPDATE app_data.contacts c SET first_submitted_at_utc=now()-interval '90 minutes'
FROM sources_0237 s WHERE c.contact_id=s.contact_id;
UPDATE app_data.contact_revisions r SET revised_at_utc=now()-interval '90 minutes'
FROM sources_0237 s WHERE r.contact_id=s.contact_id AND r.revision_number=1;
UPDATE app_data.change_feed f SET created_at_utc=now()-interval '90 minutes'
FROM sources_0237 s WHERE f.aggregate_id=s.contact_id AND f.project_id=s.project_id;
SET LOCAL session_replication_role=origin;

CREATE TEMP TABLE third_actor_0281 AS SELECT gen_random_uuid() AS actor_id;
INSERT INTO app_data.app_users(app_user_id) SELECT actor_id FROM third_actor_0281;
CREATE TEMP TABLE contact_projects_0281 AS
SELECT 'primary'::text AS label,org_id AS workspace_id,project_id,'America/Havana'::text AS reporting_zone,
  transaction_timestamp()-interval '60 seconds' AS cutoff,true AS visible FROM scope_0275
UNION ALL SELECT 'other',other_org_id,other_project_id,'UTC',transaction_timestamp()-interval '60 seconds',true
FROM scope_0275
UNION ALL SELECT 'hidden',org_id,gen_random_uuid(),'UTC',transaction_timestamp()-interval '60 seconds',false
FROM scope_0275;

INSERT INTO app_data.projects(project_id,workspace_id,display_name)
SELECT project_id,workspace_id,'0281 hidden contributor control' FROM contact_projects_0281 WHERE label='hidden';
INSERT INTO app_data.questionnaire_versions(questionnaire_version_id,project_id,version_number,status,is_current)
SELECT gen_random_uuid(),project_id,1,'published',true FROM contact_projects_0281 WHERE label<>'primary';
SELECT app_private.configure_project_reporting_time_zone_v1(
  gen_random_uuid(),s.owner_id,p.project_id,0,p.reporting_zone,now()-interval '3 hours')
FROM contact_projects_0281 p CROSS JOIN scope_0275 s WHERE p.label='hidden';

INSERT INTO app_data.organization_memberships
SELECT gen_random_uuid(),org.workspace_id,c.actor_id,now()-interval '3 hours',NULL
FROM third_actor_0281 c CROSS JOIN scope_0275 s
CROSS JOIN LATERAL unnest(ARRAY[s.org_id,s.other_org_id]) org(workspace_id);
INSERT INTO app_data.project_memberships
SELECT gen_random_uuid(),m.organization_membership_id,p.project_id,now()-interval '2 hours',NULL
FROM third_actor_0281 c JOIN app_data.organization_memberships m ON m.app_user_id=c.actor_id
JOIN contact_projects_0281 p ON p.workspace_id=m.organization_workspace_id;
INSERT INTO app_data.project_memberships
SELECT gen_random_uuid(),m.organization_membership_id,p.project_id,now()-interval '2 hours',NULL
FROM scope_0275 s JOIN app_data.organization_memberships m ON m.app_user_id IN (s.actor_id,s.owner_id)
JOIN contact_projects_0281 p ON p.workspace_id=m.organization_workspace_id AND p.label='hidden';

-- The first two projects have 4/3/3 contributors per week. The hidden
-- project has the same total with only two contributors (7/3).
CREATE TEMP TABLE contacts_seed_0281 AS
SELECT '0281-'||p.project_id||'-'||period.key||'-'||n AS contact_id,p.workspace_id,p.project_id,
  CASE WHEN n<=CASE WHEN p.visible THEN 4 ELSE 7 END THEN s.actor_id
    WHEN NOT p.visible OR n<=7 THEN s.owner_id ELSE c.actor_id END AS author_id,
  q.questionnaire_version_id,period.key AS period_key,n AS ordinal,
  (period.bounds->>'start_utc')::timestamptz+interval '1 hour' AS occurred_at_utc,
  now()-interval '90 minutes' AS first_submitted_at_utc,p.reporting_zone
FROM contact_projects_0281 p CROSS JOIN scope_0275 s CROSS JOIN third_actor_0281 c
CROSS JOIN app_data.questionnaire_versions q
CROSS JOIN LATERAL jsonb_each(app_private.resolve_management_report_periods_v1(p.reporting_zone,p.cutoff))
  period(key,bounds)
CROSS JOIN generate_series(1,10) n
WHERE q.project_id=p.project_id AND q.is_current AND period.key IN ('previous_period','current_period');

-- The original-region report requires exact resolved provenance even for
-- voice calls. Use the same published canonical venue as the 0237 controls.
CREATE TEMP TABLE venue_0281 AS SELECT DISTINCT tree_version,tree_version||'-venue' AS region_id
FROM sources_0237;
INSERT INTO app_data.contacts(contact_id,app_user_id,workspace_id,project_id,questionnaire_version_id,
  occurred_at_utc,occurred_time_zone,first_submitted_at_utc,channel,location_kind,place_name,
  smallest_region_id,region_tree_version,reach_count,interest_level)
SELECT contact_id,author_id,workspace_id,project_id,questionnaire_version_id,occurred_at_utc,
  reporting_zone,first_submitted_at_utc,'voice_call','resolved','0281 synthetic venue',
  v.region_id,v.tree_version,1,2
FROM contacts_seed_0281 CROSS JOIN venue_0281 v;
INSERT INTO app_data.contact_revisions(contact_id,revision_number,revision_kind,revised_by_app_user_id,
  revised_at_utc,snapshot)
SELECT contact_id,1,'submitted',author_id,first_submitted_at_utc,
  jsonb_build_object('contactId',contact_id,'revision',1,'location',jsonb_build_object(
    'kind','resolved','placeName','0281 synthetic venue','smallestRegionId',v.region_id,'regionTreeVersion',v.tree_version))
FROM contacts_seed_0281 CROSS JOIN venue_0281 v;
INSERT INTO app_data.change_feed(app_user_id,workspace_id,project_id,aggregate_id,revision_number,change_type,created_at_utc)
SELECT author_id,workspace_id,project_id,contact_id,1,'contact.submitted',first_submitted_at_utc
FROM contacts_seed_0281;

-- Cross-author corrections preserve the original submit feed and do not
-- create a processed command or a second feed for the editor.
CREATE TEMP TABLE editor_controls_0281 AS
SELECT x.contact_id,x.author_id,CASE WHEN x.author_id=s.actor_id THEN s.owner_id ELSE s.actor_id END AS editor_id
FROM contacts_seed_0281 x JOIN contact_projects_0281 p USING(project_id)
CROSS JOIN scope_0275 s
WHERE p.label='primary' AND x.period_key='current_period' AND x.ordinal IN (1,5);
INSERT INTO app_data.contact_revisions(contact_id,revision_number,revision_kind,revised_by_app_user_id,
  revised_at_utc,reason,snapshot)
SELECT e.contact_id,2,'corrected',e.editor_id,now()-interval '80 minutes','0281 synthetic correction',
  jsonb_build_object('contactId',e.contact_id,'revision',2,'location',jsonb_build_object(
    'kind','resolved','placeName','0281 synthetic venue','smallestRegionId',v.region_id,'regionTreeVersion',v.tree_version))
FROM editor_controls_0281 e CROSS JOIN venue_0281 v;
UPDATE app_data.contacts c SET current_revision=2 FROM editor_controls_0281 e WHERE c.contact_id=e.contact_id;

DO $verify$
DECLARE p record; doc jsonb; expected text;
BEGIN
  IF (SELECT count(*) FROM contacts_seed_0281)<>60
    OR (SELECT count(*) FROM editor_controls_0281)<>2
    OR (SELECT count(*) FROM contacts_seed_0281 x JOIN scope_0275 s ON x.author_id=s.actor_id)<>30
    OR (SELECT count(*) FROM app_data.contact_revisions r JOIN contacts_seed_0281 x USING(contact_id)
      JOIN scope_0275 s ON r.revised_by_app_user_id=s.actor_id)<>31
    OR (SELECT count(*) FROM app_data.change_feed f JOIN contacts_seed_0281 x ON f.aggregate_id=x.contact_id
      JOIN scope_0275 s ON f.app_user_id=s.actor_id)<>30
  THEN RAISE EXCEPTION '0281 contact author and editor counts differ'; END IF;
  FOR p IN TABLE contact_projects_0281 LOOP
    doc:=app_private.execute_management_contact_session_report_v1(
      p.project_id,'contact_sessions_by_channel_two_periods',1,p.reporting_zone,p.cutoff);
    expected:=CASE WHEN p.visible THEN 'displayed' ELSE 'suppressed' END;
    IF (SELECT count(*) FROM jsonb_array_elements(doc->'cells') cell
      WHERE cell->>'category_key'='voice_call' AND cell->>'privacy_status'=expected
        AND (NOT p.visible OR cell->>'value_count'='10'))<>2
    THEN RAISE EXCEPTION '0281 % channel calculation differs: %',p.label,doc; END IF;
  END LOOP;
END
$verify$;

-- Nonempty original-region input from the same released canonical tree.
-- Both completed periods have a resolved source and an unchanged feed record.
CREATE TEMP TABLE sources_0237 AS
SELECT '0237-'||period.key||'-'||(p.context->>'project') AS contact_id,
  (p.context->>'actor')::uuid AS actor,q.project_id,q.questionnaire_version_id,
  (p.context->>'workspace')::uuid AS workspace_id,t.tree_version,
  (period.bounds->>'start_utc')::timestamptz AS occurred_at
FROM proof p JOIN app_data.questionnaire_versions q ON q.project_id=(p.context->>'project')::uuid
CROSS JOIN app_data.canonical_region_tree_releases t
CROSS JOIN LATERAL jsonb_each(app_private.resolve_management_report_periods_v1(p.context->>'zone',clock_timestamp()))
  AS period(key,bounds)
WHERE t.is_current AND period.key IN ('previous_period','current_period');
INSERT INTO app_data.contacts(contact_id,app_user_id,workspace_id,project_id,questionnaire_version_id,
  occurred_at_utc,occurred_time_zone,first_submitted_at_utc,channel,location_kind,place_name,
  smallest_region_id,region_tree_version,reach_count,interest_level)
SELECT contact_id,actor,workspace_id,project_id,questionnaire_version_id,occurred_at,
  'UTC',occurred_at,'face_to_face','resolved','0237 venue',tree_version||'-venue',tree_version,1,2
FROM sources_0237;
INSERT INTO app_data.contact_revisions(contact_id,revision_number,revision_kind,revised_by_app_user_id,snapshot)
SELECT contact_id,1,'submitted',actor,jsonb_build_object('contactId',contact_id,
  'location',jsonb_build_object('kind','resolved','placeName','0237 venue',
    'smallestRegionId',tree_version||'-venue','regionTreeVersion',tree_version))
FROM sources_0237;
INSERT INTO app_data.change_feed(app_user_id,workspace_id,project_id,aggregate_id,revision_number,change_type)
SELECT actor,workspace_id,project_id,contact_id,1,'contact.submitted' FROM sources_0237;

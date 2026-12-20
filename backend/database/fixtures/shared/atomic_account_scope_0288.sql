CREATE TEMP TABLE personal_0288 AS
SELECT c.actor_id,c.workspace_id,c.project_id,c.target_id,q.questionnaire_version_id,
  '0288-'||c.actor_id||'-contact' AS contact_id,'0288-'||c.actor_id||'-draft' AS draft_id
FROM personal_controls_0277 c
JOIN app_data.questionnaire_versions q ON q.project_id=c.project_id AND q.is_current;

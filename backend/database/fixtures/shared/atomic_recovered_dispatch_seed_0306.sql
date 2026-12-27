-- The exact two already seeded organization authors own this private history.
CREATE TEMP TABLE scope_0280 AS
SELECT CASE WHEN p.actor_id=a.app_user_id THEN 'due' ELSE 'control' END AS label,
  p.actor_id AS app_user_id,p.workspace_id,p.project_id,p.questionnaire_version_id,
  CASE WHEN p.actor_id=a.app_user_id THEN a.cycle ELSE gen_random_uuid() END AS cycle,i.subject,i.issuer
FROM personal_0288 p CROSS JOIN actor_0226 a JOIN app_data.external_identities i ON i.app_user_id=p.actor_id;
DO $scope$
BEGIN
  IF (SELECT count(*) FROM scope_0280)<>2 OR (SELECT count(DISTINCT label) FROM scope_0280)<>2
  THEN RAISE EXCEPTION '0306 two original organization authors with real personal identities are required'; END IF;
END
$scope$;
\set supplied_scope_0280 true
\ir partial_dispatch_seed_0300.sql
\unset supplied_scope_0280
\ir recovered_dispatch_seed_0304.sql

-- Only fixture handles change: original organization proof helpers should
-- call the actual second cycle produced by the recovery/dispatch seed.
UPDATE scope_0275 SET cycle=(SELECT current_cycle FROM cycles_0304);
UPDATE actor_0226 SET cycle=(SELECT current_cycle FROM cycles_0304);

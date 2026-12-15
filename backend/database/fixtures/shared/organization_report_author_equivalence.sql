-- Only in the caller's synthetic project and rollback transaction. Synthetic
-- account rows satisfy the existing FK. They are not a deletion design.
CREATE TEMP TABLE replacement_authors AS
SELECT app_user_id, gen_random_uuid() AS new_key
FROM (SELECT DISTINCT app_user_id FROM app_data.contacts WHERE project_id = :'author_project') authors;
INSERT INTO app_data.app_users (app_user_id) SELECT new_key FROM replacement_authors;

CREATE TEMP TABLE before_rekey AS SELECT report FROM author_report;

UPDATE app_data.contacts c SET app_user_id = a.new_key
FROM replacement_authors a
WHERE c.project_id = :'author_project' AND c.app_user_id = a.app_user_id;

DO $proof$
BEGIN
  IF (SELECT count(*) FROM replacement_authors) < 3
    OR (SELECT report FROM before_rekey) IS NULL
    OR (SELECT report FROM author_report) IS DISTINCT FROM (SELECT report FROM before_rekey)
  THEN RAISE EXCEPTION 'organization-scoped author substitution changed report'; END IF;
END
$proof$;

-- Negative control: collapsing distinct authors must affect this sample.
UPDATE app_data.contacts SET app_user_id = (SELECT new_key FROM replacement_authors LIMIT 1)
WHERE project_id = :'author_project';

DO $control$
BEGIN
  IF (SELECT coalesce(report->'cells', report->'period_results') FROM author_report) IS NULL
    OR (SELECT coalesce(report->'cells', report->'period_results') FROM author_report)
       IS NOT DISTINCT FROM
       (SELECT coalesce(report->'cells', report->'period_results') FROM before_rekey)
  THEN RAISE EXCEPTION 'report sample insensitive to contributor collapse'; END IF;
END
$control$;
\unset author_project

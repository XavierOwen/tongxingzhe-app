\set ON_ERROR_STOP on
-- Capture the unmodified report first. Both schema and grants roll back.
CREATE TEMP TABLE before_rekey AS SELECT report FROM author_report;
CREATE TEMP TABLE before_authors AS
SELECT DISTINCT app_user_id FROM app_data.contacts WHERE project_id=:'author_project';
CREATE TEMP TABLE collision_pair_0268 AS
SELECT :'author_project'::uuid AS project_id, ids[1] AS retired, ids[2] AS active
FROM (SELECT array_agg(app_user_id ORDER BY app_user_id) AS ids FROM before_authors) authors;

-- Model one retired cohort and one active cohort with equal UUID text. The
-- report must keep their identity namespaces distinct in every report family.
SAVEPOINT equal_author_uuid_0268;
UPDATE app_data.contacts c SET app_user_id=pair.active
FROM collision_pair_0268 pair WHERE c.project_id=pair.project_id AND c.app_user_id=pair.retired;
DO $same_kind$
BEGIN
  IF (SELECT report FROM author_report) IS NOT DISTINCT FROM (SELECT report FROM before_rekey)
  THEN RAISE EXCEPTION '0268 report sample did not detect merging the chosen pair'; END IF;
END
$same_kind$;
ROLLBACK TO equal_author_uuid_0268;

\ir author_transition_0232.sql
\ir author_report_readers_0232.sql
SAVEPOINT mixed_author_uuid_0268;
UPDATE app_data.contacts c SET app_user_id=NULL,deleted_author_key=pair.active
FROM collision_pair_0268 pair WHERE c.project_id=pair.project_id AND c.app_user_id=pair.retired;
DO $mixed$
BEGIN
  IF NOT EXISTS (
    SELECT FROM collision_pair_0268 pair
    JOIN app_data.contacts archived ON archived.project_id=pair.project_id AND archived.deleted_author_key=pair.active
    JOIN app_data.contacts live ON live.project_id=pair.project_id AND live.app_user_id=pair.active
  ) OR (SELECT report FROM author_report) IS DISTINCT FROM (SELECT report FROM before_rekey)
  THEN RAISE EXCEPTION '0268 equal UUID text across identity kinds changed report'; END IF;
END
$mixed$;
ROLLBACK TO mixed_author_uuid_0268;

SELECT pg_temp.unlink_author_0232(app_user_id) FROM before_authors;

CREATE TEMP TABLE after_authors AS
SELECT app_user_id,deleted_author_key FROM app_data.contacts WHERE project_id=:'author_project';
DO $proof$
BEGIN
  IF (SELECT count(*) FROM before_authors)<3
    OR EXISTS (SELECT FROM after_authors WHERE app_user_id IS NOT NULL OR deleted_author_key IS NULL)
    OR (SELECT count(DISTINCT deleted_author_key) FROM after_authors)<>(SELECT count(*) FROM before_authors)
    OR (SELECT report FROM before_rekey) IS NULL
    OR (SELECT report FROM author_report) IS DISTINCT FROM (SELECT report FROM before_rekey)
  THEN RAISE EXCEPTION 'organization-scoped author transition changed report'; END IF;
END
$proof$;

-- Revert to the original schema before the deliberately incorrect grouping.
\ir restore_author_schema_0232.sql
UPDATE app_data.contacts SET app_user_id = (SELECT app_user_id FROM before_authors LIMIT 1)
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

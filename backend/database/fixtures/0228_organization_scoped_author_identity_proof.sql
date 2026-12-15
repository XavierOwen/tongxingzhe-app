-- Only synthetic facts, with no persistent account-to-author directory.
BEGIN;
CREATE TEMP TABLE author_events_0228 (
  organization_id integer NOT NULL,
  project_id integer NOT NULL,
  contact_id integer PRIMARY KEY,
  author_id uuid,
  deleted_author_key uuid,
  reviewer_id uuid NOT NULL,
  CHECK ((author_id IS NULL) <> (deleted_author_key IS NULL))
) ON COMMIT DROP;

-- Project 11 has 4+3+3 contacts. Project 12 has 7+3, with one active author.
-- The first author also contributed in a different organization.
INSERT INTO author_events_0228
SELECT org,project,first_id+i,('10000000-0000-4000-8000-'||lpad(author::text,12,'0'))::uuid,
       NULL,gen_random_uuid()
FROM (VALUES (1,11,0,1,4),(1,11,4,2,3),(1,11,7,3,3),
             (1,12,10,1,7),(1,12,17,4,3),(2,21,20,1,1))
  cases(org,project,first_id,author,n)
CROSS JOIN LATERAL generate_series(1,n) i;

CREATE FUNCTION pg_temp.unlink_author_0228(actor uuid) RETURNS integer
LANGUAGE plpgsql AS $$
DECLARE affected integer;
BEGIN
  -- Generate once per organization. The mapping lives only for this statement.
  WITH replacements AS MATERIALIZED (
    SELECT organization_id,gen_random_uuid() AS replacement
    FROM (SELECT DISTINCT organization_id FROM author_events_0228 WHERE author_id=actor) orgs
  )
  UPDATE author_events_0228 e SET author_id=NULL,deleted_author_key=r.replacement
  FROM replacements r WHERE e.organization_id=r.organization_id AND e.author_id=actor;
  GET DIAGNOSTICS affected=ROW_COUNT;
  RETURN affected;
END $$;

CREATE FUNCTION pg_temp.report_0228(project integer,variant text DEFAULT 'actual')
RETURNS TABLE(n bigint,p bigint,m bigint,grid jsonb) LANGUAGE sql STABLE AS $$
  WITH groups AS (
    SELECT CASE variant
      WHEN 'uniform' THEN coalesce(author_id::text,'deleted-member')
      WHEN 'per-contact' THEN coalesce(author_id::text,contact_id::text)
      ELSE coalesce(author_id,deleted_author_key)::text
    END AS contributor,count(*) AS units
    FROM author_events_0228 WHERE project_id=project GROUP BY 1
  ), totals AS (
    SELECT sum(units)::bigint n,count(*) p,max(units) m,
      jsonb_agg(jsonb_build_object('period_key','current','channel','face_to_face',
        'contributor_key',contributor,'unit_count',units)) AS doc FROM groups
  )
  SELECT n,p,m,(SELECT jsonb_agg(to_jsonb(cell) ORDER BY period_key,category_key)
    FROM app_private.protect_management_contact_session_grid_v1(doc) cell)
  FROM totals
$$;

DO $proof$
DECLARE
  safe record;
  hidden record;
  actual record;
  snapshot jsonb;
  reviewers uuid[];
  actor uuid;
  changed integer;
BEGIN
  SELECT * INTO STRICT safe FROM pg_temp.report_0228(11);
  SELECT * INTO STRICT hidden FROM pg_temp.report_0228(12);
  IF (safe.n,safe.p,safe.m) IS DISTINCT FROM (10::bigint,3::bigint,4::bigint)
    OR (hidden.n,hidden.p,hidden.m) IS DISTINCT FROM (10::bigint,2::bigint,7::bigint)
    OR NOT safe.grid @> '[{"period_key":"current","category_key":"face_to_face","privacy_status":"displayed"}]'
    OR NOT hidden.grid @> '[{"period_key":"current","category_key":"face_to_face","privacy_status":"suppressed"}]'
  THEN RAISE EXCEPTION '0228 invalid baseline'; END IF;
  SELECT array_agg(reviewer_id ORDER BY contact_id) INTO reviewers FROM author_events_0228;
  FOR pass IN 1..2 LOOP
    changed := 0;
    FOR i IN 1..3 LOOP
      actor := ('10000000-0000-4000-8000-'||lpad(i::text,12,'0'))::uuid;
      changed := changed+pg_temp.unlink_author_0228(actor);
    END LOOP;
    IF pass=1 THEN
      IF changed<>18 THEN RAISE EXCEPTION '0228 incomplete unlink'; END IF;
      SELECT jsonb_agg(to_jsonb(e) ORDER BY contact_id) INTO snapshot FROM author_events_0228 e;
    ELSIF changed<>0 OR snapshot IS DISTINCT FROM
      (SELECT jsonb_agg(to_jsonb(e) ORDER BY contact_id) FROM author_events_0228 e)
    THEN RAISE EXCEPTION '0228 retry changed facts'; END IF;
  END LOOP;

  IF (SELECT count(DISTINCT deleted_author_key) FROM author_events_0228)<>4
    OR (SELECT count(DISTINCT deleted_author_key) FROM author_events_0228 WHERE organization_id=1)<>3
    OR (SELECT count(DISTINCT deleted_author_key) FROM author_events_0228 WHERE contact_id<=4 OR contact_id BETWEEN 11 AND 17)<>1
    OR (SELECT count(*) FROM author_events_0228 WHERE contact_id BETWEEN 18 AND 20
        AND author_id='10000000-0000-4000-8000-000000000004')<>3
    OR reviewers IS DISTINCT FROM (SELECT array_agg(reviewer_id ORDER BY contact_id) FROM author_events_0228)
  THEN RAISE EXCEPTION '0228 attribution changed'; END IF;

  SELECT * INTO STRICT actual FROM pg_temp.report_0228(11);
  IF actual IS DISTINCT FROM safe THEN RAISE EXCEPTION '0228 displayed grid or counts changed'; END IF;
  SELECT * INTO STRICT actual FROM pg_temp.report_0228(12);
  IF actual IS DISTINCT FROM hidden THEN RAISE EXCEPTION '0228 suppressed grid or counts changed'; END IF;
  SELECT * INTO STRICT actual FROM pg_temp.report_0228(11,'uniform');
  IF actual.p<>1 OR actual.m<>10 OR NOT actual.grid @>
    '[{"period_key":"current","category_key":"face_to_face","privacy_status":"suppressed"}]'
  THEN RAISE EXCEPTION '0228 uniform key counterexample'; END IF;
  SELECT * INTO STRICT actual FROM pg_temp.report_0228(12,'per-contact');
  IF actual.p<>8 OR actual.m<>3 OR NOT actual.grid @>
    '[{"period_key":"current","category_key":"face_to_face","privacy_status":"displayed"}]'
  THEN RAISE EXCEPTION '0228 per-contact counterexample'; END IF;
END
$proof$;
ROLLBACK;

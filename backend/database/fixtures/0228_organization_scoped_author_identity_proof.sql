-- 0228 合成证明：期满删除账号后，组织历史作者使用组织内随机身份键。
-- 仅临时表；最后回滚。绝不建立原账号到替代键的持久映射。
BEGIN;

CREATE TEMP TABLE synthetic_author_events (
  organization_id uuid NOT NULL,
  project_id uuid NOT NULL,
  source_contact_id uuid PRIMARY KEY,
  original_author_id uuid,
  source_author_test_id uuid NOT NULL,
  author_state text NOT NULL CHECK (author_state IN ('active', 'deleted')),
  anonymous_author_key uuid,
  reviewer_id uuid,
  CHECK (author_state <> 'deleted' OR original_author_id IS NULL)
) ON COMMIT DROP;

-- 原始作者仅存在于模拟输入阶段。替代键独立按组织生成；相同作者跨项目重复
-- 接触保持相同键，不同作者及跨组织同一作者得到不同键。
CREATE TEMP TABLE transient_author_map (
  organization_id uuid NOT NULL,
  original_author_id uuid NOT NULL,
  anonymous_author_key uuid NOT NULL DEFAULT (md5(random()::text || clock_timestamp()::text)::uuid),
  PRIMARY KEY (organization_id, original_author_id)
) ON COMMIT DROP;

INSERT INTO transient_author_map (organization_id, original_author_id)
VALUES
 ('00000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001'),
 ('00000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000002'),
 ('00000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000003'),
 ('00000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000001');

-- 固定合成样本：组织一作者 A 4 次、B 3 次、C 3 次；组织二作者 A 10 次。
WITH authors(org, author, project, n) AS (VALUES
 ('00000000-0000-4000-8000-000000000001'::uuid,'10000000-0000-4000-8000-000000000001'::uuid,'20000000-0000-4000-8000-000000000001'::uuid,4),
 ('00000000-0000-4000-8000-000000000001'::uuid,'10000000-0000-4000-8000-000000000002'::uuid,'20000000-0000-4000-8000-000000000001'::uuid,3),
 ('00000000-0000-4000-8000-000000000001'::uuid,'10000000-0000-4000-8000-000000000003'::uuid,'20000000-0000-4000-8000-000000000002'::uuid,3),
 ('00000000-0000-4000-8000-000000000002'::uuid,'10000000-0000-4000-8000-000000000001'::uuid,'20000000-0000-4000-8000-000000000003'::uuid,10)
), mapped AS (
 SELECT a.*, gen_random_uuid() AS replacement_key FROM authors a
)
INSERT INTO synthetic_author_events
 (organization_id, project_id, source_contact_id, original_author_id,
  source_author_test_id, author_state, anonymous_author_key, reviewer_id)
SELECT org,
       CASE WHEN author='10000000-0000-4000-8000-000000000001'::uuid AND series.i=4
            THEN '20000000-0000-4000-8000-000000000002'::uuid ELSE project END,
       gen_random_uuid(), author, author, 'active', NULL,
       '90000000-0000-4000-8000-000000000001'
FROM mapped CROSS JOIN LATERAL generate_series(1,n) series(i);

INSERT INTO synthetic_author_events
 (organization_id, project_id, source_contact_id, original_author_id,
  source_author_test_id, author_state, anonymous_author_key, reviewer_id)
VALUES ('00000000-0000-4000-8000-000000000002',
        '20000000-0000-4000-8000-000000000003', gen_random_uuid(),
        '10000000-0000-4000-8000-000000000099',
        '10000000-0000-4000-8000-000000000099', 'active', NULL,
        '90000000-0000-4000-8000-000000000002');

DO $proof$
DECLARE
  org1 uuid := '00000000-0000-4000-8000-000000000001';
  org2 uuid := '00000000-0000-4000-8000-000000000002';
  before_report jsonb;
  after_report jsonb;
  expected_authors integer;
  expected_n integer;
  expected_m integer;
  uniform_report jsonb;
  per_contact_report jsonb;
  input jsonb;
BEGIN
  -- 真实“清除”变换：按 transient (org, original author) 键更新，之后移除直接身份。
  SELECT count(DISTINCT source_author_test_id), sum(author_contacts), max(author_contacts)
    INTO expected_authors, expected_n, expected_m
  FROM (
    SELECT source_author_test_id, count(*) author_contacts
    FROM synthetic_author_events WHERE organization_id=org1 GROUP BY source_author_test_id
  ) grouped;
  SELECT jsonb_agg(jsonb_build_object('period_key','current','channel','face_to_face',
    'contributor_key',source_author_test_id::text,'unit_count',n)) INTO input
  FROM (SELECT source_author_test_id, count(*) n FROM synthetic_author_events WHERE organization_id=org1 GROUP BY source_author_test_id) x;
  SELECT jsonb_agg(to_jsonb(p) ORDER BY period_key, category_key, cell_order) INTO before_report
  FROM app_private.protect_management_contact_session_grid_v1(input) p;

  UPDATE synthetic_author_events e SET anonymous_author_key=m.anonymous_author_key,
    original_author_id=NULL, author_state='deleted'
  FROM transient_author_map m
  WHERE e.organization_id=m.organization_id AND e.source_author_test_id=m.original_author_id;
  IF (SELECT count(DISTINCT anonymous_author_key) FROM synthetic_author_events WHERE organization_id=org1 AND project_id IN
      ('20000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000002') AND source_author_test_id='10000000-0000-4000-8000-000000000001') <> 1
     OR (SELECT anonymous_author_key FROM synthetic_author_events WHERE organization_id=org1 AND source_author_test_id='10000000-0000-4000-8000-000000000001' GROUP BY anonymous_author_key) =
        (SELECT anonymous_author_key FROM synthetic_author_events WHERE organization_id=org2 AND source_author_test_id='10000000-0000-4000-8000-000000000001' GROUP BY anonymous_author_key)
     OR (SELECT count(DISTINCT anonymous_author_key) FROM synthetic_author_events WHERE organization_id=org1) <> 3
  THEN RAISE EXCEPTION 'org/project author-key isolation failed'; END IF;
  IF EXISTS (SELECT 1 FROM synthetic_author_events WHERE original_author_id IS NOT NULL AND author_state='deleted')
     OR EXISTS (SELECT 1 FROM synthetic_author_events WHERE reviewer_id IS NULL)
     OR NOT EXISTS (SELECT 1 FROM synthetic_author_events WHERE author_state='active'
                    AND original_author_id='10000000-0000-4000-8000-000000000099' AND anonymous_author_key IS NULL)
  THEN RAISE EXCEPTION 'deleted identity or independent reviewer semantics failed'; END IF;
  IF (SELECT count(*) FROM transient_author_map) <> 4 THEN RAISE EXCEPTION 'unexpected transient map'; END IF;

  CREATE TEMP TABLE retry_snapshot AS SELECT source_contact_id, anonymous_author_key FROM synthetic_author_events;
  DROP TABLE transient_author_map;
  -- 同一步骤重放不再需要原账号映射，只沿用事实中已保存的随机键。
  UPDATE synthetic_author_events e SET anonymous_author_key=r.anonymous_author_key
  FROM retry_snapshot r WHERE e.source_contact_id=r.source_contact_id AND e.author_state='deleted';
  IF EXISTS (SELECT 1 FROM retry_snapshot r JOIN synthetic_author_events e USING(source_contact_id)
             WHERE r.anonymous_author_key IS DISTINCT FROM e.anonymous_author_key)
  THEN RAISE EXCEPTION 'retry replaced retained random key'; END IF;

  SELECT jsonb_agg(jsonb_build_object('period_key','current','channel','face_to_face',
    'contributor_key',anonymous_author_key::text,'unit_count',n)) INTO input
  FROM (SELECT anonymous_author_key, count(*) n FROM synthetic_author_events WHERE organization_id=org1 GROUP BY anonymous_author_key) x;
  SELECT jsonb_agg(to_jsonb(p) ORDER BY period_key, category_key, cell_order) INTO after_report
  FROM app_private.protect_management_contact_session_grid_v1(input) p;
  IF before_report IS DISTINCT FROM after_report OR expected_n <> 10 OR expected_authors <> 3 OR expected_m <> 4
  THEN RAISE EXCEPTION 'report N/P/M protection changed across author unlink'; END IF;

  SELECT jsonb_agg(jsonb_build_object('period_key','current','channel','face_to_face',
    'contributor_key','one-unified-anonymous-author','unit_count',10)) INTO input;
  SELECT jsonb_agg(to_jsonb(p) ORDER BY period_key, category_key, cell_order) INTO uniform_report
  FROM app_private.protect_management_contact_session_grid_v1(input) p;
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(uniform_report) c WHERE c->>'category_key'='face_to_face' AND c->>'privacy_status'='suppressed')
  THEN RAISE EXCEPTION 'uniform anonymous number should fail P/M threshold'; END IF;

  SELECT jsonb_agg(jsonb_build_object('period_key','current','channel','face_to_face',
    'contributor_key',i::text,'unit_count',1)) INTO input FROM generate_series(1,10) i;
  SELECT jsonb_agg(to_jsonb(p) ORDER BY period_key, category_key, cell_order) INTO per_contact_report
  FROM app_private.protect_management_contact_session_grid_v1(input) p;
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(per_contact_report) c WHERE c->>'category_key'='face_to_face' AND c->>'privacy_status'='displayed')
  THEN RAISE EXCEPTION 'per-contact random number should incorrectly pass threshold'; END IF;
END
$proof$;

ROLLBACK;

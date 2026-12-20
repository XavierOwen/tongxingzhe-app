-- Preserve both existing proof contracts. Classify by the durable mixed
-- parent receipts, so an incomplete mixed contract cannot use the direct path.
\ir confirmed_split_sources_0283.sql
DO $views$
BEGIN
  EXECUTE 'CREATE TEMP VIEW mixed_generations_0290 AS '||pg_get_viewdef('pg_temp.confirmed_generations_0283'::regclass);
  EXECUTE 'CREATE TEMP VIEW mixed_children_0290 AS '||pg_get_viewdef('pg_temp.child_roots_0283'::regclass);
END
$views$;
\ir direct_split_sources_0286.sql
DO $views$
BEGIN
  EXECUTE 'CREATE TEMP VIEW direct_generations_0290 AS '||pg_get_viewdef('pg_temp.confirmed_generations_0283'::regclass);
  EXECUTE 'CREATE TEMP VIEW direct_children_0290 AS '||pg_get_viewdef('pg_temp.child_roots_0283'::regclass);
END
$views$;
CREATE TEMP VIEW mixed_parents_0290 AS
SELECT actor_app_user_id,request_id,generation_id FROM app_private.personal_merge_mixed_resolution_requests_v1
UNION
SELECT actor_app_user_id,request_id,generation_id FROM app_private.personal_merge_mixed_project_entry_requests_v1;

CREATE OR REPLACE TEMP VIEW confirmed_generations_0283 AS
SELECT * FROM mixed_generations_0290 g WHERE EXISTS (SELECT FROM mixed_parents_0290 r WHERE r.generation_id=g.generation_id)
UNION ALL
SELECT * FROM direct_generations_0290 g WHERE NOT EXISTS (SELECT FROM mixed_parents_0290 r WHERE r.generation_id=g.generation_id);

CREATE OR REPLACE TEMP VIEW child_roots_0283 AS
SELECT * FROM mixed_children_0290 c WHERE EXISTS (SELECT FROM mixed_parents_0290 r
  WHERE (r.actor_app_user_id,r.request_id)=(c.actor_id,c.request_id))
UNION ALL
SELECT * FROM direct_children_0290 c WHERE NOT EXISTS (SELECT FROM mixed_parents_0290 r
  WHERE (r.actor_app_user_id,r.request_id)=(c.actor_id,c.request_id));

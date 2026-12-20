CREATE FUNCTION pg_temp.catalog_0290(generation uuid) RETURNS jsonb LANGUAGE sql AS $catalog$
SELECT jsonb_agg(metadata ORDER BY metadata::text) FROM app_private.personal_target_merge_known_source_fact_catalog_v1(generation)
$catalog$;

CREATE FUNCTION pg_temp.immutable_mixed_0290(generation uuid) RETURNS jsonb LANGUAGE sql AS $history$
SELECT jsonb_build_object('end',(SELECT to_jsonb(e) FROM app_private.personal_target_merge_end_events_v1 e WHERE e.generation_id=generation),
  'members',(SELECT jsonb_agg(to_jsonb(m) ORDER BY m.promotion_target_id) FROM app_private.personal_target_merge_generation_members_v1 m WHERE m.generation_id=generation),
  'links',(SELECT jsonb_agg(to_jsonb(l) ORDER BY l.contact_id,l.revision_number,l.promotion_target_id)
    FROM app_data.contact_target_links l WHERE l.merge_generation_id=generation),
  'revisions',(SELECT jsonb_agg(to_jsonb(v) ORDER BY v.promotion_target_id,v.project_id,v.revision_number)
    FROM app_data.promotion_target_relationship_revisions v WHERE v.merge_generation_id=generation),
  'mixed',(SELECT to_jsonb(r) FROM app_private.personal_merge_mixed_resolution_requests_v1 r WHERE r.generation_id=generation),
  'entry',(SELECT to_jsonb(r) FROM app_private.personal_merge_mixed_project_entry_requests_v1 r WHERE r.generation_id=generation),
  'origins',(SELECT jsonb_agg(to_jsonb(o) ORDER BY to_jsonb(o)::text) FROM app_private.personal_merge_mixed_project_entry_origins_v1 o
    JOIN app_private.personal_merge_mixed_project_entry_requests_v1 r USING(actor_app_user_id,request_id) WHERE r.generation_id=generation),
  'contact_applications',(SELECT jsonb_agg(to_jsonb(x) ORDER BY x.pending_fact_id)
    FROM app_private.personal_merge_contact_history_applications_v1 x
    JOIN app_private.personal_merge_unassigned_contact_requests_v1 p USING(pending_fact_id) WHERE p.generation_id=generation),
  'project_applications',(SELECT jsonb_agg(to_jsonb(x) ORDER BY x.pending_fact_id)
    FROM app_private.personal_merge_project_relationship_history_applications_v1 x
    JOIN app_private.personal_merge_unassigned_project_relationship_requests_v1 p USING(pending_fact_id) WHERE p.generation_id=generation))
$history$;

CREATE FUNCTION pg_temp.row_versions_0290() RETURNS jsonb LANGUAGE plpgsql AS $versions$
DECLARE statements text; result jsonb;
BEGIN
  SELECT string_agg(format(
    'SELECT %L::text AS relation_name,coalesce(jsonb_agg(jsonb_build_array(t.ctid::text,t.xmin::text) ORDER BY t.ctid),''[]''::jsonb) AS versions FROM %I.%I t',
    schemaname||'.'||tablename,schemaname,tablename),' UNION ALL ' ORDER BY schemaname,tablename)
  INTO statements FROM pg_catalog.pg_tables WHERE schemaname IN ('app_data','app_private');
  EXECUTE 'SELECT jsonb_object_agg(relation_name,versions) FROM ('||statements||') snapshot' INTO result;
  RETURN result;
END
$versions$;

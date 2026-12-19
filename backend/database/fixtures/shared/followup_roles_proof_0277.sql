CREATE TEMP TABLE before_0277 AS SELECT pg_temp.fixture_database_state() AS state;
CREATE TEMP TABLE members_before_0277 AS TABLE app_data.organization_memberships;
CREATE TEMP TABLE followup_before_0277 AS TABLE followup_rows_0277;
-- Capture the actual actor's rows before unlinking, so unrelated archived
-- histories in a restored database cannot affect the sample assertions.
CREATE TEMP TABLE affected_roles_0277 AS
SELECT relation_id,row_key,actor_column FROM role_rows_0277
WHERE actor_id=(SELECT app_user_id FROM actor_0226);
CREATE TEMP TABLE affected_projections_0277 AS
SELECT relation_id,row_key FROM projections_0277
WHERE (SELECT app_user_id FROM actor_0226) IN (creator,updater,initial_actor,current_actor);
CREATE TEMP TABLE role_counts_before_0277 AS
SELECT workspace_id,relation_id,actor_column,count(*) AS reference_count FROM role_rows_0277
WHERE actor_id=(SELECT app_user_id FROM actor_0226) GROUP BY 1,2,3;

DO $preflight$
DECLARE a record; s record; p record; issue text; saved jsonb:=(SELECT state FROM before_0277);
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  SELECT * INTO STRICT s FROM samples_0277 WHERE label='org_a';
  SELECT * INTO STRICT p FROM samples_0277 WHERE label='org_b';
  IF (SELECT sum(reference_count) FROM role_counts_before_0277) IS DISTINCT FROM 37::numeric
    OR (SELECT sum(reference_count) FROM pg_temp.direct_account_fk_counts_0254(a.app_user_id)) IS DISTINCT FROM 40::numeric
    OR (SELECT count(DISTINCT (relation_id,row_key)) FROM role_rows_0277 WHERE actor_id=a.app_user_id)<>33
    OR EXISTS (SELECT FROM role_rows_0277 r WHERE r.actor_id=a.app_user_id AND (r.aligned IS NOT TRUE OR r.workspace_id NOT IN (a.org_id,a.second_org_id)))
    OR EXISTS (SELECT FROM projections_0277 projection JOIN affected_projections_0277 x USING(relation_id,row_key)
      WHERE projection.valid_source IS NOT TRUE)
  THEN RAISE EXCEPTION '0277 incomplete or unaligned synthetic role inventory'; END IF;

  -- 0230 recorded access scope by the event workspace. The 0109 cross-root
  -- dependency also needs that event's target. A contradictory older audit
  -- may not be silently assigned to one of the two organizations.
  FOREACH issue IN ARRAY ARRAY['access cross-root','conflict cross-root','institution cross-root','wrong creation author','wrong projection editor'] LOOP
    BEGIN
      SET LOCAL session_replication_role=replica;
      IF issue='access cross-root' THEN
        UPDATE app_data.promotion_target_access_events SET promotion_target_id=p.person
        WHERE workspace_id=s.workspace_id AND actor_app_user_id=a.app_user_id;
      ELSIF issue='conflict cross-root' THEN
        UPDATE app_data.promotion_target_relationship_conflicts SET project_id=p.project_id WHERE conflict_id=s.conflict_id;
      ELSIF issue='institution cross-root' THEN
        UPDATE app_data.promotion_target_institution_relationships SET institution_target_id=p.institution WHERE relationship_id=s.relationship_id;
      ELSIF issue='wrong creation author' THEN
        UPDATE app_data.promotion_target_creation_requests SET actor_app_user_id=a.other_id,request_id='0277-wrong-receipt-actor'
        WHERE promotion_target_id=s.person;
      ELSE
        UPDATE app_data.promotion_target_project_relationships SET updated_by_app_user_id=a.other_id
        WHERE promotion_target_id=s.person AND project_id=s.project_id;
      END IF;
      SET LOCAL session_replication_role=origin;
      PERFORM pg_temp.unlink_followup_0277(a.app_user_id,a.cycle);
      RAISE EXCEPTION '0277 accepted %',issue;
    EXCEPTION WHEN SQLSTATE '55000' THEN
      IF SQLERRM<>'0277 inconsistent follow-up source' THEN RAISE; END IF;
    END;
    IF saved IS DISTINCT FROM pg_temp.fixture_database_state() OR EXISTS(TABLE changes_0277) OR EXISTS(TABLE keys_0277)
    THEN RAISE EXCEPTION '0277 rejected % changed history',issue; END IF;
  END LOOP;
END
$preflight$;

SAVEPOINT last_failure_0277;
CREATE FUNCTION pg_temp.fail_creation_0277() RETURNS trigger LANGUAGE plpgsql AS $fault$
BEGIN
  IF NOT EXISTS (SELECT FROM changes_0277 x JOIN app_data.organization_memberships m
      ON x.relation=m.tableoid AND x.new_document=to_jsonb(m) WHERE m.deleted_author_key=x.author_key)
    OR NOT EXISTS (SELECT FROM changes_0277 x JOIN app_data.promotion_target_assignments t
      ON x.relation=t.tableoid AND x.new_document=to_jsonb(t) WHERE t.deleted_assignee_key=x.author_key AND t.end_reason='account_expired')
    OR NOT EXISTS (SELECT FROM changes_0277 x JOIN app_data.promotion_target_institution_relation_revisions t
      ON x.relation=t.tableoid AND x.new_document=to_jsonb(t) WHERE t.deleted_editor_key=x.author_key)
  THEN RAISE EXCEPTION '0277 last fault did not reach previous roles'; END IF;
  RAISE EXCEPTION USING ERRCODE='P0277',MESSAGE='0277 simulated creation history fault';
END
$fault$;
CREATE TRIGGER late_failure_0277 AFTER UPDATE ON app_data.promotion_target_creation_requests FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_creation_0277();
DO $atomic$
BEGIN
  BEGIN
    PERFORM pg_temp.unlink_followup_0277(app_user_id,cycle) FROM actor_0226;
    RAISE EXCEPTION '0277 last fault was not triggered';
  EXCEPTION WHEN SQLSTATE 'P0277' THEN NULL; END;
  IF (SELECT state FROM before_0277) IS DISTINCT FROM pg_temp.fixture_database_state() OR EXISTS(TABLE changes_0277) OR EXISTS(TABLE keys_0277)
  THEN RAISE EXCEPTION '0277 partial role or assignment changes after fault'; END IF;
END
$atomic$;
ROLLBACK TO last_failure_0277;

-- Expected row content includes only identity changes and the end of two
-- open assignments whose assignee (not merely assigner) is the retiring user.
CREATE TEMP TABLE expected_0277 AS TABLE followup_before_0277;
UPDATE expected_0277 t SET document=t.document||jsonb_build_object('ended_at',now(),'end_reason','account_expired')
WHERE relation_id='app_data.promotion_target_assignments'::regclass
  AND document->>'app_user_id'=(SELECT app_user_id::text FROM actor_0226) AND document->>'ended_at' IS NULL;
CREATE TEMP TABLE changed_fields_0277 AS
SELECT relation,ARRAY(SELECT field FROM roles_0277 r
  CROSS JOIN LATERAL unnest(ARRAY[r.actor_column,r.key_column]) field WHERE r.relation=s.relation) AS identity_fields
FROM (SELECT DISTINCT relation FROM roles_0277) s;
CREATE TEMP VIEW versions_0277 AS
SELECT jsonb_agg(v ORDER BY v) AS versions FROM (
  SELECT organization_membership_id::text||ctid AS v FROM app_data.organization_memberships
  UNION ALL SELECT r.relation_id::text||r.row_key::text||r.row_version::text FROM followup_rows_0277 r
) versions;
DO $success$
DECLARE a record; changed record; replay record; f record; saved jsonb; observed_versions jsonb;
  changed_tables text[]:=ARRAY['app_data.organization_memberships']||ARRAY(SELECT DISTINCT relation::text FROM roles_0277);
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  SELECT * INTO STRICT changed FROM pg_temp.unlink_followup_0277(a.app_user_id,a.cycle);
  IF (changed.members_changed,changed.rows_changed,changed.roles_changed,changed.assignments_ended) IS DISTINCT FROM (2::bigint,33::bigint,37::bigint,2::bigint)
    OR EXISTS(TABLE changes_0277) OR EXISTS(TABLE keys_0277)
  THEN RAISE EXCEPTION '0277 wrong transition extent: %',changed; END IF;
  saved:=pg_temp.fixture_database_state();
  IF saved-changed_tables IS DISTINCT FROM (SELECT state FROM before_0277)-changed_tables
    OR EXISTS (SELECT FROM members_before_0277 b FULL JOIN app_data.organization_memberships m USING(organization_membership_id)
      WHERE CASE WHEN b.app_user_id=a.app_user_id THEN m.app_user_id IS NOT NULL OR m.deleted_author_key IS NULL
        OR to_jsonb(b)-'app_user_id'-'deleted_author_key' IS DISTINCT FROM to_jsonb(m)-'app_user_id'-'deleted_author_key'
      ELSE to_jsonb(b) IS DISTINCT FROM to_jsonb(m) END)
    OR EXISTS (SELECT FROM expected_0277 b FULL JOIN followup_rows_0277 r USING(relation_id,row_key)
      JOIN changed_fields_0277 spec ON spec.relation=coalesce(b.relation_id,r.relation_id)
      WHERE b.document-(spec.identity_fields||ARRAY['deleted_organization_workspace_id']) IS DISTINCT FROM
        r.document-(spec.identity_fields||ARRAY['deleted_organization_workspace_id']))
    OR EXISTS (SELECT FROM role_rows_0277 r JOIN followup_before_0277 b USING(relation_id,row_key)
      WHERE CASE WHEN (b.document->>r.actor_column)::uuid=a.app_user_id
        THEN r.actor_id IS NOT NULL OR r.deleted_key IS NULL OR NOT EXISTS (
          SELECT FROM app_data.organization_memberships m WHERE m.organization_workspace_id=r.workspace_id
            AND m.deleted_author_key=r.deleted_key AND m.app_user_id IS NULL)
        ELSE r.actor_id IS DISTINCT FROM (b.document->>r.actor_column)::uuid
          OR r.deleted_key IS DISTINCT FROM (b.document->>r.key_column)::uuid END)
    OR EXISTS (SELECT FROM projections_0277 projection JOIN affected_projections_0277 x USING(relation_id,row_key)
      WHERE projection.valid_source IS NOT TRUE)
    OR (SELECT count(DISTINCT r.deleted_key) FROM role_rows_0277 r JOIN affected_roles_0277 x
      USING(relation_id,row_key,actor_column))<>2
    OR EXISTS (SELECT FROM role_rows_0277 r JOIN affected_roles_0277 x USING(relation_id,row_key,actor_column)
      GROUP BY r.workspace_id HAVING count(DISTINCT r.deleted_key)<>1)
  THEN RAISE EXCEPTION '0277 non-identity history or independent role changed'; END IF;
  SELECT versions INTO STRICT observed_versions FROM versions_0277;
  PERFORM app_private.expire_due_account_workspace_and_memberships_v1(a.app_user_id,a.cycle);
  SELECT * INTO STRICT replay FROM pg_temp.unlink_followup_0277(a.app_user_id,a.cycle);
  IF (replay.members_changed,replay.rows_changed,replay.roles_changed,replay.assignments_ended) IS DISTINCT FROM (0::bigint,0::bigint,0::bigint,0::bigint)
    OR saved IS DISTINCT FROM pg_temp.fixture_database_state() OR observed_versions IS DISTINCT FROM (SELECT versions FROM versions_0277)
  THEN RAISE EXCEPTION '0277 replay changed preserved follow-up facts'; END IF;
END
$success$;

-- The live receipt and mutation namespaces keep their original uniqueness.
-- A separate historical organization+key+request namespace handles the
-- original author's archived receipts; no sentinel or new live account.
DO $unique$
DECLARE a record; s record; c record; copied record; constraint_name text; saved jsonb:=pg_temp.fixture_database_state();
BEGIN
  SELECT * INTO STRICT a FROM actor_0226;
  SELECT * INTO STRICT s FROM samples_0277 WHERE label='org_a';
  SELECT * INTO STRICT c FROM personal_controls_0277 WHERE actor_id=a.other_id;
  IF (SELECT count(*) FROM app_data.promotion_target_creation_requests WHERE request_id='0277-shared-request' AND promotion_target_id IN (s.person,c.target_id))<>2
    OR NOT EXISTS (SELECT FROM app_data.promotion_target_creation_requests WHERE request_id='0277-shared-request'
      AND promotion_target_id=c.target_id AND actor_app_user_id=a.other_id AND deleted_requester_key IS NULL)
    OR (SELECT count(*) FROM app_data.promotion_target_institution_relation_revisions WHERE mutation_id='0277-shared-mutation' AND relationship_id IN (SELECT relationship_id FROM samples_0277))<>2
    OR NOT EXISTS (SELECT FROM app_data.promotion_target_institution_relation_revisions WHERE mutation_id='0277-shared-mutation'
      AND changed_by_app_user_id=a.other_id AND deleted_editor_key IS NULL)
    OR (SELECT count(*) FROM app_data.promotion_target_relationship_revisions WHERE mutation_id='0277-shared-project-mutation' AND promotion_target_id IN (SELECT person FROM samples_0277))<>2
    OR NOT EXISTS (SELECT FROM app_data.promotion_target_relationship_revisions WHERE mutation_id='0277-shared-project-mutation'
      AND changed_by_app_user_id=a.other_id AND deleted_editor_key IS NULL)
  THEN RAISE EXCEPTION '0277 shared live/archived request identity collapsed'; END IF;

  -- The historical target in the other role also has the same A key.
  -- Reusing the same archived request for it must fail archived uniqueness.
  BEGIN
    INSERT INTO app_data.promotion_target_creation_requests(actor_app_user_id,request_id,promotion_target_id,created_at,
      deleted_requester_key,deleted_organization_workspace_id)
    SELECT NULL,t.request_id,s.institution,t.created_at,t.deleted_requester_key,s.workspace_id
    FROM app_data.promotion_target_creation_requests t WHERE t.promotion_target_id=s.person;
    RAISE EXCEPTION '0277 accepted duplicate archived request';
  EXCEPTION WHEN unique_violation THEN
    GET STACKED DIAGNOSTICS constraint_name=CONSTRAINT_NAME;
    IF NOT EXISTS (SELECT FROM pg_constraint con WHERE conname=constraint_name
      AND con.conrelid='app_data.promotion_target_creation_requests'::regclass
      AND pg_get_constraintdef(con.oid) LIKE '%deleted_organization_workspace_id, deleted_requester_key, request_id%')
    THEN RAISE; END IF;
  END;
  BEGIN
    INSERT INTO app_data.promotion_target_relationship_conflicts
    SELECT (jsonb_populate_record(NULL::app_data.promotion_target_relationship_conflicts,to_jsonb(f)||jsonb_build_object('conflict_id',gen_random_uuid()))).*
    FROM app_data.promotion_target_relationship_conflicts f WHERE f.conflict_id=s.conflict_id;
    RAISE EXCEPTION '0277 accepted duplicate archived conflict mutation';
  EXCEPTION WHEN unique_violation THEN
    GET STACKED DIAGNOSTICS constraint_name=CONSTRAINT_NAME;
    IF NOT EXISTS (SELECT FROM pg_constraint con WHERE conname=constraint_name
      AND con.conrelid='app_data.promotion_target_relationship_conflicts'::regclass
      AND pg_get_constraintdef(con.oid) LIKE '%deleted_organization_workspace_id, deleted_creator_key, mutation_id%')
    THEN RAISE; END IF;
  END;
  BEGIN
    INSERT INTO app_data.promotion_target_relationship_revisions
    SELECT (jsonb_populate_record(NULL::app_data.promotion_target_relationship_revisions,to_jsonb(f)||jsonb_build_object('revision_number',3))).*
    FROM app_data.promotion_target_relationship_revisions f WHERE f.promotion_target_id=s.person AND f.revision_number=2;
    RAISE EXCEPTION '0277 accepted duplicate archived project mutation';
  EXCEPTION WHEN unique_violation THEN
    GET STACKED DIAGNOSTICS constraint_name=CONSTRAINT_NAME;
    IF NOT EXISTS (SELECT FROM pg_constraint con WHERE conname=constraint_name
      AND con.conrelid='app_data.promotion_target_relationship_revisions'::regclass
      AND pg_get_constraintdef(con.oid) LIKE '%deleted_organization_workspace_id, deleted_editor_key, mutation_id%')
    THEN RAISE; END IF;
  END;
  BEGIN
    INSERT INTO app_data.promotion_target_institution_relation_revisions
    SELECT (jsonb_populate_record(NULL::app_data.promotion_target_institution_relation_revisions,to_jsonb(f)||jsonb_build_object('revision_number',3))).*
    FROM app_data.promotion_target_institution_relation_revisions f WHERE f.relationship_id=s.relationship_id AND f.revision_number=2;
    RAISE EXCEPTION '0277 accepted duplicate archived institution mutation';
  EXCEPTION WHEN unique_violation THEN
    GET STACKED DIAGNOSTICS constraint_name=CONSTRAINT_NAME;
    IF NOT EXISTS (SELECT FROM pg_constraint con WHERE conname=constraint_name
      AND con.conrelid='app_data.promotion_target_institution_relation_revisions'::regclass
      AND pg_get_constraintdef(con.oid) LIKE '%deleted_organization_workspace_id, deleted_editor_key, mutation_id%')
    THEN RAISE; END IF;
  END;
  BEGIN
    INSERT INTO app_data.promotion_target_retention_events
    SELECT (jsonb_populate_record(NULL::app_data.promotion_target_retention_events,to_jsonb(f)||jsonb_build_object('event_id',gen_random_uuid()))).*
    FROM app_data.promotion_target_retention_events f WHERE f.workspace_id=s.workspace_id AND f.deleted_retention_actor_key IS NOT NULL;
    RAISE EXCEPTION '0277 accepted duplicate archived retention mutation';
  EXCEPTION WHEN unique_violation THEN
    GET STACKED DIAGNOSTICS constraint_name=CONSTRAINT_NAME;
    IF NOT EXISTS (SELECT FROM pg_constraint con WHERE conname=constraint_name
      AND con.conrelid='app_data.promotion_target_retention_events'::regclass
      AND pg_get_constraintdef(con.oid) LIKE '%workspace_id, deleted_retention_actor_key, mutation_id%')
    THEN RAISE; END IF;
  END;
  BEGIN
    INSERT INTO app_data.promotion_target_creation_requests(actor_app_user_id,request_id,promotion_target_id,created_at,
      deleted_requester_key,deleted_organization_workspace_id)
    SELECT NULL,'0277-mismatched-target',s.control_target,t.created_at,t.deleted_requester_key,s.workspace_id
    FROM app_data.promotion_target_creation_requests t WHERE t.promotion_target_id=s.person;
    RAISE EXCEPTION '0277 archived creation receipt accepted another creator';
  EXCEPTION WHEN foreign_key_violation THEN NULL; END;

  -- Same original request string, different live actor. This genuine
  -- personal-context replay must still select the continuing user's target.
  SELECT * INTO STRICT copied FROM app_data.create_promotion_target(a.other_id,c.workspace_id,c.project_id,
    'person','0277 personal B',NULL,NULL,c.request_id);
  IF copied.target->>'target_id' IS DISTINCT FROM c.target_id::text OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0277 personal request replay borrowed archived identity or changed rows'; END IF;
END
$unique$;

SAVEPOINT personal_writer_0277;
DO $personal$
DECLARE c record; actor record; created record; replay record; new_target uuid; new_request_id text:='0277-new-live-personal-request'; saved jsonb;
BEGIN
  SELECT * INTO STRICT actor FROM actor_0226;
  SELECT * INTO STRICT c FROM personal_controls_0277 WHERE actor_id=actor.other_id;
  SELECT * INTO STRICT created FROM app_data.create_promotion_target(c.actor_id,c.workspace_id,c.project_id,
    'person','0277 new personal B',NULL,NULL,new_request_id);
  new_target:=(created.target->>'target_id')::uuid;
  IF NOT EXISTS (SELECT FROM app_data.promotion_target_creation_requests t
      WHERE t.promotion_target_id=new_target AND t.actor_app_user_id=c.actor_id
        AND t.deleted_requester_key IS NULL AND t.deleted_organization_workspace_id IS NULL AND t.request_id=new_request_id)
    OR NOT EXISTS (SELECT FROM app_data.promotion_target_assignments
      WHERE promotion_target_id=new_target AND app_user_id=c.actor_id AND ended_at IS NULL
        AND deleted_assignee_key IS NULL AND deleted_assigner_key IS NULL)
  THEN RAISE EXCEPTION '0277 live personal creation changed its author or receipt contract'; END IF;
  saved:=pg_temp.fixture_database_state();
  SELECT * INTO STRICT replay FROM app_data.create_promotion_target(c.actor_id,c.workspace_id,c.project_id,
    'person','0277 new personal B',NULL,NULL,new_request_id);
  IF replay.target IS DISTINCT FROM created.target OR saved IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0277 new live personal replay changed data'; END IF;
  SELECT * INTO STRICT c FROM personal_controls_0277 WHERE actor_id=actor.app_user_id;
  BEGIN
    PERFORM app_data.create_promotion_target(c.actor_id,c.workspace_id,c.project_id,'person','0277 personal A',NULL,NULL,c.request_id);
    RAISE EXCEPTION '0277 expired personal creation was authorized';
  EXCEPTION WHEN insufficient_privilege THEN
    IF SQLERRM<>'promotion target access is forbidden' THEN RAISE; END IF;
  END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0277 rejected personal context changed state'; END IF;
END
$personal$;
ROLLBACK TO personal_writer_0277;

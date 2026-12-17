-- Counterpart to the two orphaned receipts in 0238. Only a simulation:
-- no published writer or migration uses this representation.
\set ON_ERROR_STOP on
CREATE TEMP VIEW receipt_schema_0239 AS
SELECT pg_get_functiondef('app_private.finalize_organization_purge_v1(uuid,uuid)'::regprocedure) AS finalizer,
  (SELECT jsonb_agg(to_jsonb(a) ORDER BY attnum) FROM pg_attribute a
   WHERE attrelid='app_data.processed_commands'::regclass AND attnum>0) AS columns,
  (SELECT jsonb_agg(to_jsonb(c) ORDER BY oid) FROM pg_constraint c
   WHERE conrelid='app_data.processed_commands'::regclass) AS constraints;
CREATE TEMP TABLE original_schema_0239 AS TABLE receipt_schema_0239;
SAVEPOINT joint_receipts_0239;
-- The finalizer needs a primary key even on a row with no active author.
-- Keep the existing active-account uniqueness rule independently.
ALTER TABLE app_data.processed_commands
  DROP CONSTRAINT processed_commands_pkey,
  ADD COLUMN receipt_key_0239 uuid DEFAULT gen_random_uuid() PRIMARY KEY,
  ALTER COLUMN app_user_id DROP NOT NULL,
  ADD COLUMN deleted_author_key uuid,
  ADD COLUMN organization_id uuid,
  ADD UNIQUE (app_user_id,command_id),
  ADD UNIQUE (organization_id,deleted_author_key,command_id),
  ADD CONSTRAINT receipt_shape_0239 CHECK ((app_user_id IS NOT NULL AND deleted_author_key IS NULL AND organization_id IS NULL)
    OR (app_user_id IS NULL AND deleted_author_key IS NOT NULL AND organization_id IS NOT NULL
      AND result_code='conflict' AND command_type='contact.revise.v1' AND server_cursor IS NULL
      AND failure_code IS NOT DISTINCT FROM 'contact_revision_conflict'));
ALTER TABLE app_data.contact_revision_conflicts
  ADD UNIQUE (workspace_id,deleted_author_key,command_id,contact_id);
ALTER TABLE app_data.processed_commands ADD CONSTRAINT receipt_source_0239
  FOREIGN KEY (organization_id,deleted_author_key,command_id,aggregate_id)
  REFERENCES app_data.contact_revision_conflicts(workspace_id,deleted_author_key,command_id,contact_id) DEFERRABLE;

-- Keep all original 0109 predicates. The added path must match a specific
-- original command and its aggregate, not an account-wide command string.
DO $simulate$
DECLARE
  original text := pg_get_functiondef('app_private.finalize_organization_purge_v1(uuid,uuid)'::regprocedure);
  anchor constant text := 'EXISTS (SELECT 1 FROM app_data.contact_revision_conflicts c WHERE c.app_user_id=t.app_user_id AND (c.command_id=t.command_id OR c.resolution_command_id=t.command_id) AND c.workspace_id=$1 AND c.project_id=ANY($2))';
  extra constant text := ' OR EXISTS (SELECT 1 FROM app_data.contact_revision_conflicts c WHERE c.workspace_id=$1 AND c.project_id=ANY($2) AND t.organization_id=c.workspace_id AND t.deleted_author_key=c.deleted_author_key AND t.command_id=c.command_id AND t.aggregate_id=c.contact_id)';
BEGIN
  IF length(original)-length(replace(original,anchor,''))<>length(anchor)
  THEN RAISE EXCEPTION '0239 purge scope changed'; END IF;
  EXECUTE replace(original,anchor,anchor||extra);
END
$simulate$;

-- Preserve all fields besides the actor. The table holding these old
-- identities exists only within the comparison fixture, never in the model.
INSERT INTO app_data.processed_commands(app_user_id,command_id,protocol_version,command_type,
  device_id,aggregate_id,result_code,failure_code)
SELECT actor,cmd,1,'contact.revise.v1','0239',aggregate,'conflict','contact_revision_conflict'
FROM actor_0221 a CROSS JOIN report_fixture_0227 r
CROSS JOIN LATERAL (VALUES (a.app_user_id,'0227-report-1-0-1'),(r.second_author_id,a.subject||'-owner-contact')) x(actor,aggregate)
CROSS JOIN (VALUES ('0235-pending'),('0235-resolved')) y(cmd);
CREATE TEMP TABLE original_receipts_0239 AS SELECT * FROM app_data.processed_commands WHERE device_id='0239';

CREATE FUNCTION pg_temp.joint_receipts_0239(actor uuid,cycle uuid,verified_resolutions uuid[] DEFAULT '{}'::uuid[]) RETURNS bigint
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
DECLARE n bigint; selected uuid[];
BEGIN
  PERFORM app_private.lock_due_account_cycle_v1(actor,cycle);
  IF EXISTS (
    SELECT FROM app_data.contact_revision_conflicts f
    JOIN app_data.workspaces w USING(workspace_id)
    JOIN app_data.processed_commands p ON p.app_user_id=f.app_user_id
      AND (p.command_id=f.command_id OR (p.command_id=f.resolution_command_id AND (f.conflict_id=ANY(verified_resolutions)) IS NOT TRUE))
    WHERE w.workspace_kind='organization' AND f.app_user_id=actor AND (
      p.command_id IS DISTINCT FROM f.command_id OR p.command_id=f.resolution_command_id
      OR p.aggregate_id<>f.contact_id OR p.result_code<>'conflict'
      OR p.command_type<>'contact.revise.v1' OR p.failure_code IS DISTINCT FROM 'contact_revision_conflict'
      OR p.server_cursor IS NOT NULL OR EXISTS (
        SELECT FROM app_data.contact_audit_events e WHERE e.app_user_id=actor AND e.command_id=p.command_id))
  ) THEN RAISE EXCEPTION USING ERRCODE='55000',MESSAGE='unsupported receipt history'; END IF;

  -- Hold only the selected conflict ids across the two updates. Use the
  -- final key already assigned to the corresponding contact and conflict.
  SELECT ARRAY(SELECT f.conflict_id FROM app_data.contact_revision_conflicts f
    JOIN app_data.workspaces w USING(workspace_id)
    WHERE f.app_user_id=actor AND w.workspace_kind='organization') INTO selected;
  PERFORM pg_temp.apply_joint_0235(actor,cycle);
  UPDATE app_data.processed_commands p
  SET app_user_id=NULL,organization_id=f.workspace_id,deleted_author_key=f.deleted_author_key
  FROM app_data.contact_revision_conflicts f
  WHERE f.conflict_id=ANY(selected) AND p.app_user_id=actor
    AND p.command_id=f.command_id AND p.aggregate_id=f.contact_id;
  GET DIAGNOSTICS n=ROW_COUNT;
  RETURN n;
END
$$;

\ir resolved_history_0240.sql
DO $verify$
DECLARE a record; saved jsonb; after_call jsonb;
BEGIN
  SELECT * INTO STRICT a FROM actor_0221;
  saved := pg_temp.fixture_database_state();
  BEGIN
    UPDATE app_data.processed_commands SET aggregate_id='unrelated'
    WHERE app_user_id=a.app_user_id AND command_id='0235-pending';
    PERFORM pg_temp.joint_receipts_0239(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0239 mismatched aggregate accepted';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'unsupported receipt history' THEN RAISE; END IF; END;
  BEGIN
    INSERT INTO app_data.contact_audit_events(app_user_id,command_id,contact_id,event_type,revision_number)
    VALUES (a.app_user_id,'0235-pending','0227-report-1-0-1','contact.revised',2);
    PERFORM pg_temp.joint_receipts_0239(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0239 audited receipt accepted';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM<>'unsupported receipt history' THEN RAISE; END IF; END;
  BEGIN
    IF pg_temp.joint_receipts_0239(a.app_user_id,a.cycle)<>2 THEN RAISE EXCEPTION '0239 missing receipts'; END IF;
    RAISE EXCEPTION USING ERRCODE='P0239',MESSAGE='late receipt failure';
  EXCEPTION WHEN SQLSTATE 'P0239' THEN NULL; END;
  IF saved IS DISTINCT FROM pg_temp.fixture_database_state() THEN RAISE EXCEPTION '0239 partial receipt changes'; END IF;
  IF pg_temp.joint_receipts_0239(a.app_user_id,a.cycle)<>2 THEN RAISE EXCEPTION '0239 wrong receipt count'; END IF;
  IF EXISTS (SELECT to_jsonb(o)-'app_user_id'-'organization_id'-'deleted_author_key'
      FROM original_receipts_0239 o WHERE o.app_user_id=a.app_user_id
    EXCEPT ALL SELECT to_jsonb(p)-'app_user_id'-'organization_id'-'deleted_author_key'
      FROM app_data.processed_commands p WHERE p.device_id='0239' AND p.app_user_id IS NULL)
    OR EXISTS (SELECT FROM app_data.processed_commands WHERE app_user_id=a.app_user_id AND device_id='0239')
  THEN RAISE EXCEPTION '0239 receipt identity or payload mismatch'; END IF;
  BEGIN
    UPDATE app_data.processed_commands SET deleted_author_key=gen_random_uuid()
    WHERE device_id='0239' AND app_user_id IS NULL;
    RAISE EXCEPTION '0239 wrong receipt key accepted';
  EXCEPTION WHEN foreign_key_violation THEN NULL; END;
  after_call := pg_temp.fixture_database_state();
  IF pg_temp.joint_receipts_0239(a.app_user_id,a.cycle)<>0 OR after_call IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0239 replay changed receipts'; END IF;
END
$verify$;

SET CONSTRAINTS ALL DEFERRED;
\ir seed_organization_expiry_0233.sql
-- 0109 deletes conflicts before commands. Only the new reference needs
-- to wait until the end of this operation. Force its check before replay.
SET CONSTRAINTS ALL IMMEDIATE;
SET CONSTRAINTS app_data.receipt_source_0239 DEFERRED;
DO $finalize$
DECLARE
  w uuid := (SELECT workspace_id FROM report_fixture_0227);
  cycle uuid := (SELECT deletion_request_id FROM purge_cycle_0233);
  first_call record; replay record;
BEGIN
  SELECT * INTO STRICT first_call FROM app_private.finalize_organization_purge_v1(w,cycle);
  SET CONSTRAINTS ALL IMMEDIATE;
  SELECT * INTO STRICT replay FROM app_private.finalize_organization_purge_v1(w,cycle);
  IF first_call IS DISTINCT FROM replay OR first_call.purge_completed_at_utc IS NULL
    OR EXISTS (SELECT FROM app_data.processed_commands WHERE organization_id=w)
    OR (SELECT count(*) FROM app_data.processed_commands WHERE device_id='0239')<>2
    OR EXISTS (SELECT * FROM original_receipts_0239 WHERE app_user_id=(SELECT second_author_id FROM report_fixture_0227)
      EXCEPT ALL TABLE app_data.processed_commands)
  THEN RAISE EXCEPTION '0239 purge scope or replay mismatch'; END IF;
END
$finalize$;
ROLLBACK TO joint_receipts_0239;
DO $restore$
BEGIN
  IF EXISTS (TABLE original_schema_0239 EXCEPT TABLE receipt_schema_0239)
  THEN RAISE EXCEPTION '0239 schema or finalizer not restored'; END IF;
END
$restore$;

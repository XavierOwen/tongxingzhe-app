\set ON_ERROR_STOP on
BEGIN;
-- Excluding the subject's draft rows gives an exact comparison for all
-- unrelated events, including the other owner's identically named draft.
CREATE FUNCTION pg_temp.state_0220(exclude_owner uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_array(
    (SELECT jsonb_agg(d ORDER BY app_user_id,draft_id) FROM app_data.contact_drafts d
      WHERE app_user_id IS DISTINCT FROM exclude_owner),
    (SELECT jsonb_agg(f ORDER BY change_sequence) FROM app_data.change_feed f
      WHERE app_user_id IS DISTINCT FROM exclude_owner OR change_type NOT IN ('draft.upserted','draft.deleted')),
    (SELECT jsonb_agg(c ORDER BY app_user_id,command_id) FROM app_data.processed_commands c
      WHERE app_user_id IS DISTINCT FROM exclude_owner OR result_code<>'accepted'
        OR command_type NOT IN ('draft.upsert.v1','draft.delete.v1'))
  )
$$;

\if :{?check_0219_drafts}
CREATE TEMP TABLE actor_0220 AS SELECT * FROM public.fixture_0219_drafts;
DO $upgrade$
BEGIN
  IF (SELECT max(version) FROM app_migrations.schema_migrations) <> '0220_due_account_drafts'
    OR pg_temp.state_0220() IS DISTINCT FROM (SELECT saved FROM actor_0220)
  THEN RAISE EXCEPTION '0220 upgrade rewrote history'; END IF;
END
$upgrade$;
\else
\if :{?seed_0219_drafts}
\set subject_0220 'historical'
\else
\set subject_0220 'current'
\endif
\ir shared/seed_0220_expiry_drafts.sql

-- Same text key, independent non-draft event. A receipt without a cursor
-- must not acquire a workspace just because the draft ID matches.
INSERT INTO app_data.change_feed (app_user_id,workspace_id,project_id,aggregate_id,revision_number,change_type,change_payload)
SELECT app_user_id,workspace_id,project_id,'live',1,'contact.submitted','{"contactId":"live"}' FROM actor_0220;
INSERT INTO app_data.processed_commands (app_user_id,command_id,protocol_version,command_type,device_id,aggregate_id,result_code,failure_code)
SELECT app_user_id,'0220-no-cursor',1,'draft.upsert.v1','device','live','conflict','draft_conflict' FROM actor_0220;

SELECT app_private.request_account_deletion_v1(app_user_id,cycle) FROM actor_0220;
\if :{?seed_0219_drafts}
DO $baseline$
DECLARE a record; r record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0220;
  SELECT * INTO STRICT r FROM app_data.apply_draft_delete(a.app_user_id,'0220-late',1,'draft.delete.v1',
    'device','live',1,jsonb_build_object('draftId','live','workspaceId',a.workspace_id,'projectId',a.project_id));
  IF (SELECT max(version) FROM app_migrations.schema_migrations) <> '0219_due_account_planning'
    OR r.result_code IS DISTINCT FROM 'accepted'
  THEN RAISE EXCEPTION '0220 expected a 0219 pending-account draft deletion'; END IF;
END
$baseline$;
CREATE TABLE public.fixture_0219_drafts AS SELECT a.*,pg_temp.state_0220() AS saved FROM actor_0220 a;
COMMIT;
\quit
\endif
\endif

CREATE TEMP TABLE previous_cycle_0260 AS SELECT app_user_id,cycle FROM actor_0220;

DO $pending$
DECLARE a record; doc jsonb; r record; writer text; before_state jsonb := pg_temp.state_0220();
BEGIN
  SELECT * INTO STRICT a FROM actor_0220;
  SELECT content INTO STRICT doc FROM app_data.contact_drafts WHERE app_user_id=a.app_user_id AND draft_id='live';
  IF has_function_privilege('tongxingzhe_runtime','app_private.purge_due_account_drafts_v1(uuid,uuid)','EXECUTE')
    OR has_table_privilege('tongxingzhe_runtime','app_private.account_draft_purge_completions_v1','SELECT,INSERT,UPDATE,DELETE')
  THEN RAISE EXCEPTION '0220 unexpected runtime privileges'; END IF;
  FOREACH writer IN ARRAY ARRAY['apply_draft_upsert','apply_draft_upsert_v2','apply_draft_upsert_v3','apply_draft_delete'] LOOP
    EXECUTE format('SELECT * FROM app_data.%I($1,$2,1,$3,''0220-device'',''live'',$4,$5)',writer) INTO STRICT r
      USING a.app_user_id,'0220-pending',
        CASE WHEN writer='apply_draft_delete' THEN 'draft.delete.v1' ELSE 'draft.upsert.v1' END,1,doc;
    IF r.result_code IS DISTINCT FROM 'forbidden' OR r.server_cursor IS NOT NULL
      THEN RAISE EXCEPTION '0220 pending writer %',writer; END IF;
  END LOOP;
  FOREACH writer IN ARRAY ARRAY['pull_sync_changes','pull_contact_changes'] LOOP
    BEGIN
      EXECUTE format('SELECT * FROM app_data.%I($1,$2,$3,NULL,10)',writer) USING a.app_user_id,a.workspace_id,a.project_id;
      RAISE EXCEPTION '0220 pending pull %',writer;
    EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  END LOOP;
  BEGIN
    PERFORM app_private.purge_due_account_drafts_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0220 early purge';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM <> 'account expiry not due' THEN RAISE; END IF; END;
  PERFORM app_private.restore_account_v1(a.app_user_id,gen_random_uuid(),a.cycle);
  SELECT * INTO STRICT r FROM app_data.apply_draft_upsert_v3(a.app_user_id,'0220-live',1,'draft.upsert.v1','0220-device','live',0,doc);
  IF r.result_code IS DISTINCT FROM 'duplicate' OR r.server_cursor IS DISTINCT FROM
    (SELECT server_cursor::text FROM app_data.processed_commands WHERE app_user_id=a.app_user_id AND command_id='0220-live')
    OR pg_temp.state_0220() IS DISTINCT FROM before_state THEN RAISE EXCEPTION '0220 restoration changed drafts'; END IF;
  UPDATE actor_0220 SET cycle=gen_random_uuid() RETURNING cycle INTO a.cycle;
  PERFORM app_private.request_account_deletion_v1(a.app_user_id,a.cycle);
END
$pending$;

SET LOCAL session_replication_role=replica;
UPDATE app_private.account_deletion_current SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE app_user_id=(SELECT app_user_id FROM actor_0220);
UPDATE app_private.account_deletion_request_claims SET effective_at_utc=now()-interval '720 hours',purge_after_utc=now()
WHERE request_id=(SELECT cycle FROM actor_0220);
SET LOCAL session_replication_role=origin;

-- The old cycle was restored, then the new cycle became due. The draft
-- worker still has to match the exact deletion request before touching data.
DO $old_cycle$
DECLARE
  a record; old_cycle uuid;
  before_state jsonb:=pg_temp.state_0220();
  before_current jsonb; before_receipts jsonb;
BEGIN
  SELECT * INTO STRICT a FROM actor_0220;
  SELECT c.cycle INTO STRICT old_cycle FROM previous_cycle_0260 c WHERE c.app_user_id=a.app_user_id;
  SELECT to_jsonb(c) INTO STRICT before_current FROM app_private.account_deletion_current c
  WHERE c.app_user_id=a.app_user_id AND c.deletion_request_id=a.cycle
    AND c.status='deletion_pending' AND c.purge_after_utc<=clock_timestamp();
  SELECT jsonb_agg(to_jsonb(r) ORDER BY deletion_request_id) INTO before_receipts
  FROM app_private.account_draft_purge_completions_v1 r;
  IF old_cycle=a.cycle OR NOT EXISTS (
    SELECT FROM app_private.account_deletion_restore_claims r
    WHERE r.deletion_request_id=old_cycle AND r.actor_app_user_id=a.app_user_id)
  THEN RAISE EXCEPTION '0260 missing restored cycle control'; END IF;
  BEGIN
    PERFORM app_private.purge_due_account_drafts_v1(a.app_user_id,old_cycle);
    RAISE EXCEPTION '0260 old cycle applied to due draft cleanup';
  EXCEPTION WHEN SQLSTATE '22023' THEN IF SQLERRM<>'account expiry cycle conflict' THEN RAISE; END IF; END;
  IF before_state IS DISTINCT FROM pg_temp.state_0220()
    OR before_current IS DISTINCT FROM (SELECT to_jsonb(c) FROM app_private.account_deletion_current c WHERE c.app_user_id=a.app_user_id)
    OR before_receipts IS DISTINCT FROM (SELECT jsonb_agg(to_jsonb(r) ORDER BY deletion_request_id)
      FROM app_private.account_draft_purge_completions_v1 r)
  THEN RAISE EXCEPTION '0260 old expiry cycle changed draft history'; END IF;
END
$old_cycle$;

CREATE FUNCTION pg_temp.fail_completion_0220() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN RAISE EXCEPTION USING ERRCODE='P0220', MESSAGE='synthetic receipt fault'; END $$;
CREATE TRIGGER fail_completion_0220 BEFORE INSERT ON app_private.account_draft_purge_completions_v1
FOR EACH ROW EXECUTE FUNCTION pg_temp.fail_completion_0220();
DO $fault$
DECLARE a record; before_state jsonb := pg_temp.state_0220();
BEGIN
  SELECT * INTO STRICT a FROM actor_0220;
  BEGIN
    UPDATE app_data.processed_commands SET aggregate_id='discard'
    WHERE app_user_id=a.app_user_id AND command_id='0220-live';
    PERFORM app_private.purge_due_account_drafts_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0220 mismatched receipt';
  EXCEPTION WHEN SQLSTATE '55000' THEN IF SQLERRM <> 'account draft receipt inconsistent' THEN RAISE; END IF; END;
  BEGIN
    PERFORM app_private.purge_due_account_drafts_v1(a.app_user_id,a.cycle);
    RAISE EXCEPTION '0220 fault not raised';
  EXCEPTION WHEN SQLSTATE 'P0220' THEN NULL; END;
  IF pg_temp.state_0220() IS DISTINCT FROM before_state
    OR EXISTS (SELECT FROM app_private.account_draft_purge_completions_v1 WHERE deletion_request_id=a.cycle)
  THEN RAISE EXCEPTION '0220 partial cleanup'; END IF;
END
$fault$;
DROP TRIGGER fail_completion_0220 ON app_private.account_draft_purge_completions_v1;

DO $purge$
DECLARE a record; expected jsonb; receipt record; replay record;
BEGIN
  SELECT * INTO STRICT a FROM actor_0220;
  expected := pg_temp.state_0220(a.app_user_id);
  SELECT * INTO STRICT receipt FROM app_private.purge_due_account_drafts_v1(a.app_user_id,a.cycle);
  SELECT * INTO STRICT replay FROM app_private.purge_due_account_drafts_v1(a.app_user_id,a.cycle);
  IF receipt IS DISTINCT FROM replay OR receipt.deletion_request_id IS DISTINCT FROM a.cycle
    OR pg_temp.state_0220() IS DISTINCT FROM expected
    OR NOT EXISTS (SELECT FROM app_data.app_users WHERE app_user_id=a.app_user_id AND status='deletion_pending')
  THEN RAISE EXCEPTION '0220 scope or replay changed'; END IF;
END
$purge$;
ROLLBACK;

\ir record_terminal_scope_0249.sql

SET CONSTRAINTS app_data.terminal_scope_0249 DEFERRED;
\ir import_contact_history_0241.sql
-- The shared import switches the imported contacts and feed. Move the
-- diagnostic scope columns with that synthetic import, never the payload.
SET CONSTRAINTS app_data.terminal_scope_0249 DEFERRED;
UPDATE app_data.processed_commands p SET terminal_workspace_id=o.workspace_id
FROM history_0241 h JOIN organizations_0241 o USING(tag)
WHERE p.command_id='0249-terminal' AND p.app_user_id=h.app_user_id;
SET CONSTRAINTS ALL IMMEDIATE;

CREATE TEMP TABLE keep_0249 AS
SELECT p.* FROM app_data.processed_commands p JOIN history_0241 h USING(app_user_id)
WHERE p.command_id IN ('0248-terminal','0249-terminal') AND (h.tag='control' OR p.command_id='0248-terminal');
DO $scope$
DECLARE before_check jsonb:=pg_temp.fixture_database_state();
BEGIN
  BEGIN
    UPDATE app_data.processed_commands p SET terminal_workspace_id=o.workspace_id
    FROM organizations_0241 o
    WHERE o.tag='control' AND p.command_id='0249-terminal'
      AND p.app_user_id=(SELECT app_user_id FROM history_0241 WHERE tag='due');
    RAISE EXCEPTION '0249 cross-workspace lineage survived';
  EXCEPTION WHEN foreign_key_violation THEN NULL; END;
  IF before_check IS DISTINCT FROM pg_temp.fixture_database_state()
  THEN RAISE EXCEPTION '0249 partial lineage change'; END IF;
END
$scope$;

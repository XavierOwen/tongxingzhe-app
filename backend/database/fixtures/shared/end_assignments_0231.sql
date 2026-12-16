CREATE FUNCTION pg_temp.end_assignments_0231(actor uuid,cycle uuid) RETURNS bigint
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
DECLARE affected bigint;
BEGIN
  PERFORM app_private.lock_due_account_cycle_v1(actor,cycle);
  UPDATE app_data.promotion_target_assignments x
  SET ended_at=transaction_timestamp(),end_reason='account_expired'
  FROM app_data.promotion_targets t JOIN app_data.workspaces w USING(workspace_id)
  WHERE t.promotion_target_id=x.promotion_target_id AND w.workspace_kind='organization'
    AND x.app_user_id=actor AND x.ended_at IS NULL;
  GET DIAGNOSTICS affected=ROW_COUNT;
  RETURN affected;
END
$$;

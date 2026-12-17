-- Test-only query for direct RESTRICT/NO ACTION foreign keys to app_user_id.
-- It does not establish deletion safety beyond those declared references.
CREATE FUNCTION pg_temp.direct_account_fk_counts_0254(target_actor uuid)
RETURNS TABLE(schema_name name,table_name name,column_name name,reference_count bigint)
LANGUAGE plpgsql STABLE SET search_path=pg_catalog AS $$
DECLARE fk record;
BEGIN
  FOR fk IN
    SELECT DISTINCT n.nspname,c.relname,child.attname
    FROM pg_constraint con
    JOIN pg_class c ON c.oid=con.conrelid
    JOIN pg_namespace n ON n.oid=c.relnamespace
    JOIN pg_attribute child ON child.attrelid=con.conrelid AND child.attnum=con.conkey[1]
    JOIN pg_attribute parent ON parent.attrelid=con.confrelid AND parent.attnum=con.confkey[1]
    WHERE con.contype='f' AND con.confrelid='app_data.app_users'::regclass
      AND con.confdeltype IN ('a','r') AND cardinality(con.conkey)=1
      AND parent.attname='app_user_id'
    ORDER BY n.nspname,c.relname,child.attname
  LOOP
    EXECUTE format('SELECT count(*) FROM %I.%I WHERE %I=$1',fk.nspname,fk.relname,fk.attname)
      INTO reference_count USING target_actor;
    IF reference_count>0 THEN
      schema_name:=fk.nspname;
      table_name:=fk.relname;
      column_name:=fk.attname;
      RETURN NEXT;
    END IF;
  END LOOP;
END
$$;

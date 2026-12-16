ROLLBACK TO before_author_transition;
DO $restore$
BEGIN
  IF EXISTS (TABLE schema_before_0232 EXCEPT TABLE schema_0232)
  THEN RAISE EXCEPTION 'fixture did not restore contact columns, grants or report builders'; END IF;
END
$restore$;

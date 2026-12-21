#!/usr/bin/env bash

set -euo pipefail
: "${DATABASE_URL:?请设置 synthetic PostgreSQL DATABASE_URL}"
psql_command="${PSQL_COMMAND:-psql}"
export PGOPTIONS="${PGOPTIONS:-} -c timezone=UTC -c statement_timeout=120000 -c lock_timeout=30000"
psql_base=("$psql_command" "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 --set=VERBOSITY=verbose)
run_psql() { "${psql_base[@]}" --quiet --tuples-only --no-align --field-separator='|' "$@"; }
query() { run_psql --command="$1"; }
temporary_directory="$(mktemp -d)"
run_token="$(date -u +%Y%m%d%H%M%S)-$$"
holder_pid=''; waiter_pid=''; holder_app=''; waiter_app=''
cleanup() {
  local pid
  exec 3>&- 2>/dev/null || true
  for pid in "$holder_pid" "$waiter_pid"; do
    [[ -n "$pid" ]] || continue
    if kill -0 "$pid" >/dev/null 2>&1; then kill "$pid" >/dev/null 2>&1 || true; fi
    wait "$pid" >/dev/null 2>&1 || true
  done
  if [[ -n "$holder_app" || -n "$waiter_app" ]]; then
    query "SELECT pg_terminate_backend(pid) FROM pg_stat_activity
      WHERE datname=current_database() AND application_name<>''
        AND application_name IN('$holder_app','$waiter_app') AND pid<>pg_backend_pid();" >/dev/null 2>&1 || true
  fi
  rm -f "$temporary_directory/holder.fifo" "$temporary_directory/holder.out" "$temporary_directory/waiter.out"
  rmdir "$temporary_directory"
}
trap cleanup EXIT
assert_true() {
  local actual
  actual="$(query "$2")"
  [[ "$actual" == t ]] || { echo "0220/0227 $1 invariant failed: $actual" >&2; exit 1; }
}
new_uuid() { query 'SELECT gen_random_uuid();'; }
# Hash values and row versions (including value-preserving physical updates) in every application table.
state_query="$(query "SELECT 'SELECT ''STATE:''||md5(jsonb_object_agg(table_name,rows)::text) FROM ('||string_agg(format(
  'SELECT %L AS table_name,coalesce(jsonb_agg(jsonb_build_array(to_jsonb(t),t.tableoid::text,t.ctid::text,t.xmin::text) ORDER BY to_jsonb(t)::text,t.tableoid,t.ctid),''[]''::jsonb) AS rows FROM %I.%I t',
  schemaname||'.'||tablename,schemaname,tablename),' UNION ALL ' ORDER BY schemaname,tablename)||') state;'
  FROM pg_catalog.pg_tables WHERE schemaname IN('app_data','app_private');")"
wait_for_lock() {
  local app="$1" key="$2" ready
  for _ in $(seq 1 150); do
    ready="$(query "SELECT EXISTS(SELECT 1 FROM pg_locks l JOIN pg_stat_activity a ON a.pid=l.pid
      WHERE a.application_name='$app' AND l.granted AND l.locktype='advisory' AND l.objsubid=1
        AND l.database=(SELECT oid FROM pg_database WHERE datname=current_database())
        AND l.classid=((hashtextextended('$key',0)>>32)&4294967295)::oid
        AND l.objid=(hashtextextended('$key',0)&4294967295)::oid);")"
    [[ "$ready" == t ]] && return
    sleep 0.05
  done
  echo "0220/0227 missing lock $app $key" >&2
  cat "$temporary_directory/holder.out" >&2
  if [[ -f "$temporary_directory/waiter.out" ]]; then cat "$temporary_directory/waiter.out" >&2; fi
  exit 1
}
wait_for_account_blocker() {
  local pair
  for _ in $(seq 1 300); do
    pair="$(query "SELECT waiter.pid||'|'||holder.pid||'|'||l.transactionid::text
      FROM pg_stat_activity waiter JOIN LATERAL unnest(pg_blocking_pids(waiter.pid)) blocked(pid) ON true
      JOIN pg_stat_activity holder ON holder.pid=blocked.pid JOIN pg_locks l ON l.pid=waiter.pid AND NOT l.granted
      WHERE waiter.application_name='$waiter_app' AND holder.application_name='$holder_app'
        AND waiter.datid=(SELECT oid FROM pg_database WHERE datname=current_database())
        AND waiter.wait_event_type='Lock' AND l.locktype='transactionid' AND l.transactionid=holder.backend_xid;")"
    [[ -n "$pair" ]] && { echo "0220/0227 waiter|holder|transactionid: $pair"; return; }
    kill -0 "$waiter_pid" >/dev/null 2>&1 || break
    sleep 0.05
  done
  echo '0220/0227 expected transaction blocker was not observed' >&2
  cat "$temporary_directory/holder.out" "$temporary_directory/waiter.out" >&2
  exit 1
}
run_race() {
  local label="$1" holder_sql="$2" waiter_sql="$3" waiter_request_key="$4" expected="$5" status=0
  local ready_key="draft-expiry-ready-$label-$run_token"
  holder_app="draft-expiry-h-$label-$run_token"; waiter_app="draft-expiry-w-$label-$run_token"
  mkfifo "$temporary_directory/holder.fifo"
  PGAPPNAME="$holder_app" run_psql <"$temporary_directory/holder.fifo" >"$temporary_directory/holder.out" 2>&1 &
  holder_pid=$!
  exec 3>"$temporary_directory/holder.fifo"
  printf "BEGIN; %s SELECT pg_advisory_lock(hashtextextended('%s',0));\n" "$holder_sql" "$ready_key" >&3
  wait_for_lock "$holder_app" "$ready_key"
  PGAPPNAME="$waiter_app" run_psql --command="BEGIN; $waiter_sql COMMIT;" >"$temporary_directory/waiter.out" 2>&1 &
  waiter_pid=$!
  if [[ -n "$waiter_request_key" ]]; then
    wait_for_account_blocker
    wait_for_lock "$waiter_app" "$waiter_request_key"
  else
    # A committed pending status is rejected without locking the row.
    for _ in $(seq 1 100); do
      kill -0 "$waiter_pid" >/dev/null 2>&1 || break
      sleep 0.05
    done
    if kill -0 "$waiter_pid" >/dev/null 2>&1; then
      echo '0220 pending writer did not reject while expiry held the account lock' >&2; exit 1
    fi
    wait "$waiter_pid" || status=$?
    waiter_pid=''
  fi
  printf '%s COMMIT;\n\\q\n' "$state_query" >&3
  exec 3>&-
  wait "$holder_pid" || { cat "$temporary_directory/holder.out" >&2; exit 1; }
  holder_pid=''
  rm -f "$temporary_directory/holder.fifo"
  if [[ -n "$waiter_pid" ]]; then
    wait "$waiter_pid" || status=$?
    waiter_pid=''
  fi
  if [[ "$expected" == success ]]; then
    [[ "$status" -eq 0 ]] || { cat "$temporary_directory/waiter.out" >&2; exit 1; }
  else
    [[ "$status" -ne 0 ]] && grep -Fq "ERROR:  $expected" "$temporary_directory/waiter.out" || {
      cat "$temporary_directory/waiter.out" >&2; exit 1;
    }
    [[ "$(sed -n '/^STATE:/p' "$temporary_directory/holder.out" | tail -n 1)" == "$(query "$state_query")" ]] || {
      echo '0220/0227 rejected operation changed database facts' >&2; exit 1;
    }
  fi
}
new_context() {
  query "SELECT app_user_id,workspace_id,project_id,questionnaire_version_id
    FROM app_data.bootstrap_personal_context('https://draft-expiry.example.test','$1-$run_token');"
}
draft_sql() {
  printf "SELECT * FROM app_data.apply_draft_upsert_v3('%s','save',1,'draft.upsert.v1','device','shared-draft',0,
    jsonb_build_object('draftId','shared-draft','workspaceId','%s','projectId','%s','questionnaireVersionId','%s',
      'createdAtUtc','2030-01-08T18:00:00Z','updatedAtUtc','2030-01-08T18:00:00Z','answers','[]'::jsonb));" "$1" "$2" "$3" "$4"
}
new_case() {
  IFS='|' read -r actor workspace project version <<<"$(new_context "$1")"
  cycle="$(new_uuid)"
  save_sql="$(draft_sql "$actor" "$workspace" "$project" "$version")"
  expire_sql="SELECT * FROM app_private.expire_due_account_workspace_and_memberships_v1('$actor','$cycle');"
  pending_sql="SELECT * FROM app_private.request_account_deletion_v1('$actor','$cycle');
    SET LOCAL session_replication_role=replica;
    UPDATE app_private.account_deletion_current SET effective_at_utc=boundary.at-interval '720 hours',purge_after_utc=boundary.at
      FROM(SELECT clock_timestamp()-interval '1 second' AS at) boundary WHERE app_user_id='$actor';
    UPDATE app_private.account_deletion_request_claims claim SET effective_at_utc=attempt.effective_at_utc,purge_after_utc=attempt.purge_after_utc
      FROM app_private.account_deletion_current attempt WHERE claim.request_id=attempt.deletion_request_id AND attempt.app_user_id='$actor';
    SET LOCAL session_replication_role=origin;"
}
IFS='|' read -r control control_workspace control_project control_version <<<"$(new_context control)"
[[ "$(query "$(draft_sql "$control" "$control_workspace" "$control_project" "$control_version")")" == accepted\|* ]]
control_query="SELECT md5(jsonb_build_array(
  (SELECT jsonb_build_array(to_jsonb(t),t.ctid::text,t.xmin::text) FROM app_data.app_users t WHERE app_user_id='$control'),
  (SELECT jsonb_build_array(to_jsonb(t),t.ctid::text,t.xmin::text) FROM app_data.contact_drafts t WHERE app_user_id='$control' AND draft_id='shared-draft'),
  (SELECT jsonb_build_array(to_jsonb(t),t.ctid::text,t.xmin::text) FROM app_data.processed_commands t WHERE app_user_id='$control' AND command_id='save'),
  (SELECT jsonb_agg(jsonb_build_array(to_jsonb(t),t.ctid::text,t.xmin::text) ORDER BY cursor_token) FROM app_data.change_feed t WHERE app_user_id='$control'))::text);"
control_state="$(query "$control_query")"
assert_expired() {
  assert_true purged "SELECT NOT EXISTS(SELECT FROM app_data.contact_drafts WHERE app_user_id='$actor')
    AND NOT EXISTS(SELECT FROM app_data.processed_commands WHERE app_user_id='$actor' AND command_id='save')
    AND NOT EXISTS(SELECT FROM app_data.change_feed WHERE app_user_id='$actor' AND change_type IN('draft.upserted','draft.deleted'))
    AND NOT EXISTS(SELECT FROM app_data.workspaces WHERE personal_owner_app_user_id='$actor')
    AND EXISTS(SELECT FROM app_private.account_draft_purge_completions_v1 WHERE deletion_request_id='$cycle')
    AND EXISTS(SELECT FROM app_private.personal_workspace_purge_completions_v1 WHERE deletion_request_id='$cycle');"
  [[ "$control_state" == "$(query "$control_query")" ]] || { echo '0220/0227 independent control changed' >&2; exit 1; }
}
assert_replay() {
  local receipt="$1" saved
  saved="$(query "$state_query")"
  [[ -n "$receipt" && "$receipt" == "$(query "$expire_sql")" && "$(awk -F'|' '{print NF}' <<<"$receipt")" -eq 3 ]]
  [[ "$saved" == "$(query "$state_query")" ]] || { echo '0220/0227 replay wrote rows' >&2; exit 1; }
}

echo '0220 draft upsert before 0227 expiry'
new_case draft-first
run_race draft-first "$save_sql $state_query $save_sql $state_query $pending_sql" "$expire_sql" "account-governance-unlink:$cycle" success
grep -Eq '^accepted\|' "$temporary_directory/holder.out"
grep -Eq '^duplicate\|' "$temporary_directory/holder.out"
[[ "$(sed -n '/^STATE:/p' "$temporary_directory/holder.out" | head -n 1)" == "$(sed -n '/^STATE:/p' "$temporary_directory/holder.out" | sed -n '2p')" ]] || {
  echo '0220 active replay wrote rows' >&2; exit 1;
}
assert_expired
assert_replay "$(sed -n "/^$cycle|/p" "$temporary_directory/waiter.out")"

echo '0227 expiry before 0220 draft upsert'
new_case expiry-first
query "BEGIN; $pending_sql COMMIT;" >/dev/null
run_race expiry-first "$expire_sql" "$save_sql" '' success
grep -Fxq 'forbidden||project_forbidden' "$temporary_directory/waiter.out"
[[ "$(sed -n '/^STATE:/p' "$temporary_directory/holder.out" | tail -n 1)" == "$(query "$state_query")" ]] || {
  echo '0220 forbidden write changed rows' >&2; exit 1;
}
assert_expired
assert_replay "$(sed -n "/^$cycle|/p" "$temporary_directory/holder.out")"
echo '0220/0227 both orders, exact lock waits, receipts, row versions and independent draft passed.'

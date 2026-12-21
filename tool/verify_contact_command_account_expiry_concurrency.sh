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
  [[ "$actual" == t ]] || { echo "0221/0227 $1 invariant failed: $actual" >&2; exit 1; }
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
  echo "0221/0227 missing lock $app $key" >&2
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
    [[ -n "$pair" ]] && { echo "0221/0227 waiter|holder|transactionid: $pair"; return; }
    kill -0 "$waiter_pid" >/dev/null 2>&1 || break
    sleep 0.05
  done
  echo '0221/0227 expected transaction blocker was not observed' >&2
  cat "$temporary_directory/holder.out" "$temporary_directory/waiter.out" >&2
  exit 1
}
run_race() {
  local label="$1" holder_sql="$2" waiter_sql="$3" waiter_request_key="$4" expected="$5" status=0
  local ready_key="contact-expiry-ready-$label-$run_token"
  holder_app="contact-expiry-h-$label-$run_token"; waiter_app="contact-expiry-w-$label-$run_token"
  mkfifo "$temporary_directory/holder.fifo"
  PGAPPNAME="$holder_app" run_psql <"$temporary_directory/holder.fifo" >"$temporary_directory/holder.out" 2>&1 &
  holder_pid=$!
  exec 3>"$temporary_directory/holder.fifo"
  printf "BEGIN; %s SELECT pg_advisory_lock(hashtextextended('%s',0));\n" "$holder_sql" "$ready_key" >&3
  wait_for_lock "$holder_app" "$ready_key"
  PGAPPNAME="$waiter_app" run_psql --command="BEGIN; $waiter_sql COMMIT;" >"$temporary_directory/waiter.out" 2>&1 &
  waiter_pid=$!
  wait_for_account_blocker
  if [[ "$waiter_request_key" != transaction ]]; then
    wait_for_lock "$waiter_app" "$waiter_request_key"
  fi
  printf '%s COMMIT;\n\\q\n' "$state_query" >&3
  exec 3>&-
  wait "$holder_pid" || { cat "$temporary_directory/holder.out" >&2; exit 1; }
  holder_pid=''
  rm -f "$temporary_directory/holder.fifo"
  wait "$waiter_pid" || status=$?
  waiter_pid=''
  if [[ "$expected" == success ]]; then
    [[ "$status" -eq 0 ]] || { cat "$temporary_directory/waiter.out" >&2; exit 1; }
  else
    [[ "$status" -ne 0 ]] && grep -Fq "ERROR:  $expected" "$temporary_directory/waiter.out" || {
      cat "$temporary_directory/waiter.out" >&2; exit 1;
    }
    [[ "$(sed -n '/^STATE:/p' "$temporary_directory/holder.out" | tail -n 1)" == "$(query "$state_query")" ]] || {
      echo '0221/0227 rejected operation changed database facts' >&2; exit 1;
    }
  fi
}
new_context() {
  query "SELECT app_user_id,workspace_id,project_id,questionnaire_version_id
    FROM app_data.bootstrap_personal_context('https://contact-expiry.example.test','$1-$run_token');"
}
submit_sql() {
  printf "SELECT * FROM app_data.apply_contact_submit_v3('%s','%s-submit',1,'contact.submit.v1','device','%s',0,
    jsonb_build_object('contactId','%s','workspaceId','%s','projectId','%s','questionnaireVersionId','%s',
      'reason','Synthetic contact expiry','occurredAtUtc','2025-06-07T08:09:10Z','occurredTimeZone','UTC',
      'channel','video_call','location',jsonb_build_object('kind','not_applicable'),'reachCount',2,'interestLevel',3,
      'answers','[]'::jsonb,'targetLinks','[]'::jsonb));" "$1" "$2" "$2" "$2" "$3" "$4" "$5"
}
new_case() {
  IFS='|' read -r actor workspace project version <<<"$(new_context "$1")"
  contact="contact-$1-$run_token"; cycle="$(new_uuid)"
  submit="$(submit_sql "$actor" "$contact" "$workspace" "$project" "$version")"
  request="SELECT * FROM app_private.request_account_deletion_v1('$actor','$cycle');"
  due="SET LOCAL session_replication_role=replica;
    UPDATE app_private.account_deletion_current SET effective_at_utc=boundary.at-interval '720 hours',purge_after_utc=boundary.at
      FROM(SELECT clock_timestamp()-interval '1 second' AS at) boundary WHERE app_user_id='$actor';
    UPDATE app_private.account_deletion_request_claims claim SET effective_at_utc=attempt.effective_at_utc,purge_after_utc=attempt.purge_after_utc
      FROM app_private.account_deletion_current attempt WHERE claim.request_id=attempt.deletion_request_id AND attempt.app_user_id='$actor';
    SET LOCAL session_replication_role=origin;"
  expire="SELECT * FROM app_private.expire_due_account_workspace_and_memberships_v1('$actor','$cycle');"
}
IFS='|' read -r control control_workspace control_project control_version <<<"$(new_context control)"
control_contact="contact-control-$run_token"
[[ "$(query "$(submit_sql "$control" "$control_contact" "$control_workspace" "$control_project" "$control_version")")" == accepted\|* ]]
control_query="SELECT md5(jsonb_build_array(
  (SELECT jsonb_build_array(to_jsonb(t),t.ctid::text,t.xmin::text) FROM app_data.app_users t WHERE app_user_id='$control'),
  (SELECT jsonb_build_array(to_jsonb(t),t.ctid::text,t.xmin::text) FROM app_data.contacts t WHERE contact_id='$control_contact'),
  (SELECT jsonb_agg(jsonb_build_array(to_jsonb(t),t.ctid::text,t.xmin::text) ORDER BY revision_number) FROM app_data.contact_revisions t WHERE contact_id='$control_contact'),
  (SELECT jsonb_agg(jsonb_build_array(to_jsonb(t),t.ctid::text,t.xmin::text) ORDER BY command_id) FROM app_data.processed_commands t WHERE app_user_id='$control'))::text);"
control_state="$(query "$control_query")"
assert_forbidden() {
  local sql="$1" saved
  saved="$(query "$state_query")"
  [[ "$(query "$sql")" == 'forbidden||project_forbidden' ]]
  [[ "$saved" == "$(query "$state_query")" ]] || { echo '0221 forbidden command wrote rows' >&2; exit 1; }
}
assert_all_forbidden() {
  local new_contact="new-$contact" attempt
  attempt="$(new_uuid)"
  assert_forbidden "$submit"
  assert_forbidden "$(submit_sql "$actor" "$new_contact" "$workspace" "$project" "$version")"
  assert_forbidden "SELECT * FROM app_data.apply_contact_revise_v3('$actor','revise-$contact',1,'contact.revise.v1','device','$contact',1,
    '$snapshot'::jsonb||jsonb_build_object('reason','Synthetic revision','interestLevel',2));"
  assert_forbidden "SELECT * FROM app_data.apply_contact_void_v3('$actor','void-$contact',1,'contact.void.v1','device','$contact',1,
    jsonb_build_object('contactId','$contact','workspaceId','$workspace','projectId','$project','reason','Synthetic void'));"
  assert_forbidden "SELECT * FROM app_data.apply_contact_attempt_submit('$actor','attempt-$contact',1,'contact.attempt.submit.v1','device','$attempt',0,
    jsonb_build_object('attemptId','$attempt','workspaceId','$workspace','projectId','$project',
      'occurredAtUtc','2025-06-07T08:09:10Z','occurredTimeZone','UTC','channel','voice_call'));"
  [[ "$control_state" == "$(query "$control_query")" ]] || { echo '0221 independent contact changed' >&2; exit 1; }
}
assert_purged() {
  assert_true purged "SELECT NOT EXISTS(SELECT FROM app_data.contacts WHERE app_user_id='$actor')
    AND NOT EXISTS(SELECT FROM app_data.contact_attempts WHERE app_user_id='$actor')
    AND NOT EXISTS(SELECT FROM app_data.processed_commands WHERE app_user_id='$actor' AND command_type LIKE 'contact.%')
    AND NOT EXISTS(SELECT FROM app_data.workspaces WHERE personal_owner_app_user_id='$actor')
    AND EXISTS(SELECT FROM app_private.personal_workspace_purge_completions_v1 WHERE deletion_request_id='$cycle');"
}
echo '0221 contact submit before 0227 expiry'
new_case submit-first
run_race submit-first "$submit SELECT 'SNAPSHOT:'||snapshot::text FROM app_data.contact_revisions WHERE contact_id='$contact' AND revision_number=1;
  $state_query $submit $state_query $request $due" "$expire" "account-governance-unlink:$cycle" success
grep -Eq '^accepted\|' "$temporary_directory/holder.out"
snapshot="$(sed -n 's/^SNAPSHOT://p' "$temporary_directory/holder.out")"
[[ -n "$snapshot" ]]
accepted_receipt="$(sed -n '/^accepted|/p' "$temporary_directory/holder.out")"
duplicate_receipt="$(sed -n '/^duplicate|/p' "$temporary_directory/holder.out")"
[[ -n "$accepted_receipt" && -n "$duplicate_receipt" && "${accepted_receipt#accepted|}" == "${duplicate_receipt#duplicate|}" ]] || {
  echo '0221 active replay receipt mismatch' >&2; exit 1;
}
[[ "$(sed -n '/^STATE:/p' "$temporary_directory/holder.out" | head -n 1)" == "$(sed -n '/^STATE:/p' "$temporary_directory/holder.out" | sed -n '2p')" ]] || {
  echo '0221 active replay wrote rows' >&2; exit 1;
}
assert_purged
receipt="$(sed -n "/^$cycle|/p" "$temporary_directory/waiter.out")"
saved="$(query "$state_query")"
[[ -n "$receipt" && "$receipt" == "$(query "$expire")" && "$saved" == "$(query "$state_query")" ]]
assert_all_forbidden

echo '0133 deletion before 0221 contact submit'
new_case deletion-first
[[ "$(query "$submit")" == accepted\|* ]]
snapshot="$(query "SELECT snapshot::text FROM app_data.contact_revisions WHERE contact_id='$contact' AND revision_number=1;")"
[[ -n "$snapshot" ]]
run_race deletion-first "$request" "$(submit_sql "$actor" "new-$contact" "$workspace" "$project" "$version")" transaction success
grep -Fxq 'forbidden||project_forbidden' "$temporary_directory/waiter.out"
[[ "$(sed -n '/^STATE:/p' "$temporary_directory/holder.out" | tail -n 1)" == "$(query "$state_query")" ]] || {
  echo '0221 waiting rejected submit wrote rows' >&2; exit 1;
}
assert_all_forbidden
query "BEGIN; $due COMMIT;" >/dev/null
query "$expire" >/dev/null
assert_purged
assert_all_forbidden
echo '0221/0227 contact command lock order, pending and post-purge rejection, replay and independent rows passed.'

#!/usr/bin/env bash

set -euo pipefail

: "${DATABASE_URL:?请设置 DATABASE_URL，例如 postgresql://user:password@host/database}"
psql_command="${PSQL_COMMAND:-psql}"
if ! command -v "${psql_command}" >/dev/null 2>&1; then
  echo '找不到 psql；请安装 PostgreSQL client 或设置 PSQL_COMMAND。' >&2
  exit 1
fi
export PGOPTIONS="${PGOPTIONS:-} -c timezone=UTC -c statement_timeout=60000 -c lock_timeout=45000"

# PSQL_COMMAND wrappers must exec the client, or terminate and reap it on TERM.
# They must not start clients after exit.
psql_base=("${psql_command}" "${DATABASE_URL}" --no-psqlrc --set=ON_ERROR_STOP=1 --set=VERBOSITY=verbose)
run_psql() ( exec 3>&-; "${psql_base[@]}" "$@"; )
run_psql_background() { exec 3>&-; exec "${psql_base[@]}" "$@"; }
temporary_directory="$(mktemp -d)"
run_token="$$-${temporary_directory##*/}"
holder_pid=''; waiter_pid=''; holder_app=''; waiter_app=''
cleanup() {
  local pid
  trap '' INT TERM
  # EOF releases the holder; no child inherits the write descriptor.
  exec 3>&-
  for pid in "$holder_pid" "$waiter_pid"; do
    [[ -n "$pid" ]] || continue
    if kill -0 "$pid" >/dev/null 2>&1; then
      kill -TERM "$pid" >/dev/null 2>&1 || true
      kill -CONT "$pid" >/dev/null 2>&1 || true
    fi
  done
  for pid in "$holder_pid" "$waiter_pid"; do
    [[ -n "$pid" ]] || continue
    wait "$pid" >/dev/null 2>&1 || true
  done
  if [[ -n "$holder_app" || -n "$waiter_app" ]]; then
    run_psql --quiet --command="
      SELECT pg_terminate_backend(pid) FROM pg_stat_activity
      WHERE datname=current_database() AND pid<>pg_backend_pid()
        AND application_name IN ('$holder_app','$waiter_app');
    " >/dev/null 2>&1 || true
  fi
  rm -f "$temporary_directory/holder.fifo" "$temporary_directory/holder.out" "$temporary_directory/waiter.out"
  rmdir "$temporary_directory"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

wait_for_holder() {
  local ready_key="$1" probe
  for _ in $(seq 1 150); do
    probe="$(run_psql --tuples-only --no-align --command="
      SELECT activity.pid FROM pg_stat_activity activity
      JOIN pg_locks lock_row ON lock_row.pid=activity.pid
      WHERE activity.datname=current_database() AND activity.application_name='$holder_app'
        AND lock_row.locktype='advisory' AND lock_row.granted AND lock_row.objsubid=1
        AND lock_row.database=(SELECT oid FROM pg_database WHERE datname=current_database())
        AND lock_row.classid::bigint=((hashtextextended('$ready_key',0)>>32)&4294967295)
        AND lock_row.objid::bigint=(hashtextextended('$ready_key',0)&4294967295);
    ")"
    if [[ "$probe" =~ ^[0-9]+$ ]]; then holder_pg_pid="$probe"; return; fi
    kill -0 "$holder_pid" >/dev/null 2>&1 || break
    sleep 0.05
  done
  echo "没有观察到持锁会话：$holder_app" >&2
  sed -n '1,160p' "$temporary_directory/holder.out" >&2
  exit 1
}

wait_for_governance_waiter() {
  local workspace_id="$1" label="$2" probe before_deadline=''
  local lock_name="organization-governance:${workspace_id}"
  if [[ "${label}" == restore-first ]]; then
    before_deadline="AND EXISTS (
      SELECT 1 FROM app_private.organization_deletion_current attempt
      WHERE attempt.organization_workspace_id='${workspace_id}'
        AND lock_row.waitstart < attempt.purge_after_utc
    )"
  fi
  for _ in $(seq 1 150); do
    probe="$(run_psql --tuples-only --no-align --command="
      SELECT waiter.pid||'|'||holder.pid FROM pg_stat_activity waiter
      JOIN pg_stat_activity holder ON holder.pid=$holder_pg_pid
      JOIN pg_locks lock_row ON lock_row.pid=waiter.pid
      WHERE waiter.datname=current_database() AND holder.datname=current_database()
        AND waiter.application_name='$waiter_app' AND holder.application_name='$holder_app'
        AND holder.pid=ANY(pg_blocking_pids(waiter.pid))
        AND lock_row.locktype='advisory' AND NOT lock_row.granted AND lock_row.objsubid=1
        AND lock_row.database=(SELECT oid FROM pg_database WHERE datname=current_database())
        AND lock_row.classid::bigint=((hashtextextended('$lock_name',0)>>32)&4294967295)
        AND lock_row.objid::bigint=(hashtextextended('$lock_name',0)&4294967295)
        AND EXISTS (
          SELECT 1 FROM pg_locks held WHERE held.pid=holder.pid AND held.granted
            AND held.locktype=lock_row.locktype AND held.database=lock_row.database
            AND held.classid=lock_row.classid AND held.objid=lock_row.objid
            AND held.objsubid=lock_row.objsubid
        ) ${before_deadline};
    ")"
    if [[ "$probe" =~ ^[0-9]+\|[0-9]+$ ]]; then
      echo "治理锁等待 waiter|holder=$probe，key=$lock_name"
      return
    fi
    kill -0 "$waiter_pid" >/dev/null 2>&1 || break
    sleep 0.05
  done
  echo "没有观察到指定治理锁阻塞：$lock_name" >&2
  sed -n '1,160p' "$temporary_directory/holder.out" "$temporary_directory/waiter.out" >&2
  exit 1
}

wait_until_restore_deadline() {
  local due
  for _ in $(seq 1 100); do
    due="$(run_psql --tuples-only --no-align --command="
      SELECT clock_timestamp()>=purge_after_utc FROM app_private.organization_deletion_current
      WHERE organization_workspace_id='$restore_workspace';
    ")"
    [[ "$due" == t ]] && return
    sleep 0.2
  done
  echo '恢复分支的数据库截止时间未到。' >&2
  exit 1
}

run_race() {
  local label="$1" workspace_id="$2" first_sql="$3" second_sql="$4"
  local expected_state="$5" expected_message="$6" first_status=0 second_status=0
  local ready_key="0105-ready:$label:$run_token"
  holder_app="0105-h-$label-$run_token"; waiter_app="0105-w-$label-$run_token"
  mkfifo "$temporary_directory/holder.fifo"
  PGAPPNAME="$holder_app" run_psql_background --quiet <"$temporary_directory/holder.fifo" >"$temporary_directory/holder.out" 2>&1 &
  holder_pid=$!
  exec 3>"$temporary_directory/holder.fifo"
  printf "BEGIN; %s SELECT pg_advisory_lock(hashtextextended('%s',0));\n" "$first_sql" "$ready_key" >&3
  wait_for_holder "$ready_key"
  PGAPPNAME="$waiter_app" run_psql_background --quiet --command="BEGIN; $second_sql; COMMIT;" >"$temporary_directory/waiter.out" 2>&1 &
  waiter_pid=$!
  wait_for_governance_waiter "$workspace_id" "$label"
  # The waiter entered the real lock before the cutoff. Keep it blocked
  # until the database clock crosses that same cutoff.
  if [[ "$label" == restore-first ]]; then
    wait_until_restore_deadline
    echo '0105 恢复先行，阻塞持续至原数据库截止。'
  fi
  printf 'COMMIT;\n\\q\n' >&3
  exec 3>&-
  wait "$holder_pid" || first_status=$?
  holder_pid=''
  wait "$waiter_pid" || second_status=$?
  waiter_pid=''
  rm -f "$temporary_directory/holder.fifo"
  if [[ "$first_status" -ne 0 || "$second_status" -eq 0 ]] \
    || ! grep -Fq "$expected_state: $expected_message" "$temporary_directory/waiter.out"; then
    echo "$label 并发结果不符合预期。" >&2
    sed -n '1,160p' "$temporary_directory/holder.out" "$temporary_directory/waiter.out" >&2
    exit 1
  fi
}
due_workspace='00000000-0507-5000-8000-000000000001'
restore_workspace='00000000-0507-5000-8000-000000000002'
owner_one='00000000-0507-0000-8000-000000000001'
owner_two='00000000-0507-0000-8000-000000000002'
due_request='00000000-0507-4000-8000-000000000001'
restore_request='00000000-0507-4000-8000-000000000002'

run_psql --quiet --command="
  BEGIN;
  INSERT INTO app_data.app_users(app_user_id,status) VALUES ('$owner_one','active'),('$owner_two','active');
  INSERT INTO app_data.workspaces(workspace_id,workspace_kind,display_name,deleted_at)
  VALUES ('$due_workspace','organization','0105 due-first race',NULL),
    ('$restore_workspace','organization','0105 restore-first race',NULL);
  INSERT INTO app_data.organization_memberships(organization_membership_id,organization_workspace_id,app_user_id,active_from_utc,inactive_from_utc)
  VALUES ('00000000-0507-2000-8000-000000000001','$due_workspace','$owner_one',transaction_timestamp(),NULL),
    ('00000000-0507-2000-8000-000000000002','$restore_workspace','$owner_two',transaction_timestamp(),NULL);
  INSERT INTO app_data.organization_owner_assignments(organization_owner_assignment_id,organization_membership_id,active_from_utc,inactive_from_utc)
  VALUES ('00000000-0507-3000-8000-000000000001','00000000-0507-2000-8000-000000000001',transaction_timestamp(),NULL),
    ('00000000-0507-3000-8000-000000000002','00000000-0507-2000-8000-000000000002',transaction_timestamp(),NULL);
  UPDATE app_data.workspaces SET deleted_at=transaction_timestamp()-interval '721 hours'
  WHERE workspace_id='$due_workspace';
  INSERT INTO app_private.organization_deletion_current(organization_workspace_id,deletion_request_id,effective_at_utc,purge_after_utc,status,restored_at_utc)
  SELECT '$due_workspace','$due_request',workspace.deleted_at,workspace.deleted_at+interval '720 hours','deletion_pending',NULL
  FROM app_data.workspaces AS workspace WHERE workspace.workspace_id='$due_workspace';
  UPDATE app_private.organization_deletion_current SET effective_at_utc=transaction_timestamp()-interval '721 hours',
    purge_after_utc=transaction_timestamp()-interval '1 hour' WHERE organization_workspace_id='$due_workspace';
  UPDATE app_data.workspaces AS workspace SET deleted_at=attempt.effective_at_utc
  FROM app_private.organization_deletion_current AS attempt
  WHERE attempt.organization_workspace_id='$due_workspace' AND workspace.workspace_id=attempt.organization_workspace_id;
  INSERT INTO app_private.organization_deletion_request_claims(
    request_id,actor_app_user_id,organization_workspace_id,deletion_request_id,
    effective_at_utc,purge_after_utc)
  SELECT attempt.deletion_request_id,
    CASE attempt.organization_workspace_id
      WHEN '$due_workspace'::uuid THEN '$owner_one'::uuid
      ELSE '$owner_two'::uuid END,
    attempt.organization_workspace_id,attempt.deletion_request_id,
    attempt.effective_at_utc,attempt.purge_after_utc
  FROM app_private.organization_deletion_current AS attempt
  WHERE attempt.organization_workspace_id='$due_workspace';
  COMMIT;
"

run_race due-first "${due_workspace}" \
  "SELECT app_private.mark_organization_deletion_purge_due_v1('${due_workspace}');" \
  "SELECT * FROM app_private.restore_organization_v1('${owner_one}','00000000-0507-5000-8000-000000000011','${due_workspace}','${due_request}');" \
  22023 'organization restoration idempotency conflict'

# Create the second synthetic cycle immediately before its real clock boundary.
run_psql --quiet --command="
  BEGIN;
  UPDATE app_data.workspaces SET deleted_at=clock_timestamp()+interval '8 seconds'-interval '720 hours'
  WHERE workspace_id='$restore_workspace';
  INSERT INTO app_private.organization_deletion_current(organization_workspace_id,deletion_request_id,effective_at_utc,purge_after_utc,status,restored_at_utc)
  SELECT '$restore_workspace','$restore_request',workspace.deleted_at,workspace.deleted_at+interval '720 hours','deletion_pending',NULL
  FROM app_data.workspaces AS workspace WHERE workspace.workspace_id='$restore_workspace';
  INSERT INTO app_private.organization_deletion_request_claims(
    request_id,actor_app_user_id,organization_workspace_id,deletion_request_id,effective_at_utc,purge_after_utc)
  SELECT attempt.deletion_request_id,'$owner_two',attempt.organization_workspace_id,attempt.deletion_request_id,
    attempt.effective_at_utc,attempt.purge_after_utc
  FROM app_private.organization_deletion_current attempt WHERE attempt.organization_workspace_id='$restore_workspace';
  COMMIT;
"

run_race restore-first "${restore_workspace}" \
  "SELECT * FROM app_private.restore_organization_v1('${owner_two}','00000000-0507-5000-8000-000000000012','${restore_workspace}','${restore_request}'); DO \$restored_check\$ BEGIN IF NOT EXISTS (SELECT 1 FROM app_private.organization_deletion_current AS attempt JOIN app_private.organization_deletion_request_claims AS claim ON claim.request_id=attempt.deletion_request_id AND claim.deletion_request_id=attempt.deletion_request_id AND claim.organization_workspace_id=attempt.organization_workspace_id AND claim.effective_at_utc=attempt.effective_at_utc AND claim.purge_after_utc=attempt.purge_after_utc JOIN app_data.workspaces AS workspace ON workspace.workspace_id=attempt.organization_workspace_id WHERE attempt.organization_workspace_id='${restore_workspace}' AND attempt.status='restored' AND workspace.deleted_at IS NULL AND attempt.restored_at_utc < attempt.purge_after_utc AND clock_timestamp() < attempt.purge_after_utc) THEN RAISE EXCEPTION 'restore-first precondition drift'; END IF; END \$restored_check\$;" \
  "SELECT app_private.mark_organization_deletion_purge_due_v1('${restore_workspace}');" \
  55000 'organization purge due unavailable'

echo '0105 restore/due governance-lock races：通过。'

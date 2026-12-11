#!/usr/bin/env bash

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repository_root="$(cd "${script_dir}/.." && pwd)"
postgres_image="${POSTGRES_TEST_IMAGE:-postgres:16}"
backend_image="${BACKEND_POSTGRES_TEST_IMAGE:-node:24-bookworm}"
container_name="${POSTGRES_TEST_CONTAINER:-tongxingzhe-postgres-test-$$}"
restore_container_name="${container_name}-restore"
keep_failed_container="${KEEP_POSTGRES_TEST_CONTAINER:-0}"
test_database='tongxingzhe_test'
restore_database='tongxingzhe_restore'
upgrade_database='tongxingzhe_region_upgrade'
ownerless_upgrade_database='tongxingzhe_ownerless_upgrade'
consent_replacement_upgrade_database='tongxingzhe_consent_replacement_upgrade'
channel_read_upgrade_database='tongxingzhe_channel_read_upgrade'
runtime_read_upgrade_database='tongxingzhe_runtime_read_upgrade'
channel_export_upgrade_database='tongxingzhe_channel_export_upgrade'
channel_claim_upgrade_database='tongxingzhe_channel_claim_upgrade'
snapshot_directory_upgrade_database='tongxingzhe_snapshot_directory_upgrade'
runtime_release_replay_upgrade_database='tongxingzhe_runtime_release_replay_upgrade'
interest_ordinal_upgrade_database='tongxingzhe_interest_ordinal_upgrade'
target_response_upgrade_database='tongxingzhe_target_response_upgrade'
consent_ratio_upgrade_database='tongxingzhe_consent_ratio_upgrade'
channel_replacement_upgrade_database='tongxingzhe_channel_replacement_upgrade'
original_region_replacement_upgrade_database='tongxingzhe_original_region_replacement_upgrade'
current_city_replacement_upgrade_database='tongxingzhe_current_city_replacement_upgrade'
interest_replacement_upgrade_database='tongxingzhe_interest_replacement_upgrade'
owner_transfer_upgrade_database='tongxingzhe_owner_transfer_upgrade'
directed_invitation_upgrade_database='tongxingzhe_directed_invitation_upgrade'
owner_authorization_upgrade_database='tongxingzhe_owner_authorization_upgrade'
organization_directory_upgrade_database='tongxingzhe_organization_directory_upgrade'
membership_leave_upgrade_database='tongxingzhe_membership_leave_upgrade'
invitation_preview_upgrade_database='tongxingzhe_invitation_preview_upgrade'
shareable_link_creation_upgrade_database='tongxingzhe_shareable_link_creation_upgrade'
link_submit_upgrade_database='tongxingzhe_link_submit_upgrade'
application_approval_upgrade_database='tongxingzhe_application_approval_upgrade'
project_assignment_upgrade_database='tongxingzhe_project_assignment_upgrade'
directory_upgrade_database='tongxingzhe_application_directory_upgrade'
organization_deletion_upgrade_database='tongxingzhe_organization_deletion_upgrade'
organization_deletion_preflight_database='tongxingzhe_organization_deletion_preflight'
personal_target_pair_upgrade_database='tongxingzhe_personal_target_pair_upgrade'
database_url="postgresql://postgres:postgres@127.0.0.1:5432/${test_database}"
upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${upgrade_database}"
ownerless_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${ownerless_upgrade_database}"
consent_replacement_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${consent_replacement_upgrade_database}"
channel_read_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${channel_read_upgrade_database}"
runtime_read_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${runtime_read_upgrade_database}"
channel_export_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${channel_export_upgrade_database}"
channel_claim_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${channel_claim_upgrade_database}"
snapshot_directory_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${snapshot_directory_upgrade_database}"
runtime_release_replay_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${runtime_release_replay_upgrade_database}"
interest_ordinal_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${interest_ordinal_upgrade_database}"
target_response_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${target_response_upgrade_database}"
consent_ratio_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${consent_ratio_upgrade_database}"
channel_replacement_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${channel_replacement_upgrade_database}"
original_region_replacement_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${original_region_replacement_upgrade_database}"
current_city_replacement_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${current_city_replacement_upgrade_database}"
interest_replacement_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${interest_replacement_upgrade_database}"
owner_transfer_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${owner_transfer_upgrade_database}"
directed_invitation_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${directed_invitation_upgrade_database}"
owner_authorization_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${owner_authorization_upgrade_database}"
organization_directory_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${organization_directory_upgrade_database}"
membership_leave_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${membership_leave_upgrade_database}"
invitation_preview_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${invitation_preview_upgrade_database}"
shareable_link_creation_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${shareable_link_creation_upgrade_database}"
link_submit_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${link_submit_upgrade_database}"
application_approval_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${application_approval_upgrade_database}"
project_assignment_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${project_assignment_upgrade_database}"
directory_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${directory_upgrade_database}"
organization_deletion_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${organization_deletion_upgrade_database}"
organization_deletion_preflight_url="postgresql://postgres:postgres@127.0.0.1:5432/${organization_deletion_preflight_database}"
personal_target_pair_upgrade_url="postgresql://postgres:postgres@127.0.0.1:5432/${personal_target_pair_upgrade_database}"
container_started=0
restore_container_started=0
restore_temporary_directory=''

cleanup() {
  local status=$?
  local cleanup_failed=0
  trap - EXIT
  if [[ "${restore_container_started}" -eq 1 ]]; then
    if [[ "${status}" -ne 0 && "${keep_failed_container}" == '1' ]]; then
      echo "恢复测试失败；保留独立容器：${restore_container_name}" >&2
    else
      if docker rm --force --volumes "${restore_container_name}" >/dev/null; then
        echo "已删除恢复 PostgreSQL 容器及匿名 volume：${restore_container_name}"
      else
        echo "未能确认删除恢复 PostgreSQL 容器及匿名 volume：${restore_container_name}" >&2
        cleanup_failed=1
      fi
    fi
  fi
  if [[ "${container_started}" -eq 1 ]]; then
    if [[ "${status}" -ne 0 && "${keep_failed_container}" == '1' ]]; then
      echo "PostgreSQL 测试失败；保留容器：${container_name}" >&2
      echo "查看日志：docker logs ${container_name}" >&2
      echo "进入 psql：docker exec -it ${container_name} psql -U postgres -d ${test_database}" >&2
      echo "完成检查后删除：docker rm --force --volumes ${container_name}" >&2
    else
      if docker rm --force --volumes "${container_name}" >/dev/null; then
        echo "已删除临时 PostgreSQL 容器及匿名 volume：${container_name}"
      else
        echo "未能确认删除临时 PostgreSQL 容器及匿名 volume：${container_name}" >&2
        cleanup_failed=1
      fi
    fi
  fi
  if [[ -n "${restore_temporary_directory}" ]]; then
    rm -f "${restore_temporary_directory}/tongxingzhe.dump"
    rmdir "${restore_temporary_directory}"
  fi
  if [[ "${status}" -eq 0 && "${cleanup_failed}" -eq 1 ]]; then
    status=1
  fi
  exit "${status}"
}
trap cleanup EXIT

if ! command -v docker >/dev/null 2>&1; then
  echo "找不到 docker。请先安装并启动 Docker Desktop 或 Docker Engine。" >&2
  exit 1
fi

if ! docker info >/dev/null 2>&1; then
  echo "Docker 已安装，但 daemon 不可用。请启动 Docker 后重试。" >&2
  exit 1
fi

if docker container inspect "${container_name}" >/dev/null 2>&1; then
  echo "容器名已存在，测试没有开始：${container_name}" >&2
  exit 1
fi
if docker container inspect "${restore_container_name}" >/dev/null 2>&1; then
  echo "恢复容器名已存在，测试没有开始：${restore_container_name}" >&2
  exit 1
fi

echo "启动临时 PostgreSQL 容器：${container_name}（${postgres_image}）"
docker run \
  --detach \
  --rm \
  --name "${container_name}" \
  --env POSTGRES_USER=postgres \
  --env POSTGRES_PASSWORD=postgres \
  --env POSTGRES_DB="${test_database}" \
  --health-cmd="pg_isready -U postgres -d ${test_database}" \
  --health-interval=1s \
  --health-timeout=5s \
  --health-retries=30 \
  "${postgres_image}" >/dev/null
container_started=1

for _ in $(seq 1 45); do
  health_status="$(
    docker container inspect \
      --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}starting{{end}}' \
      "${container_name}"
  )"
  if [[ "${health_status}" == 'healthy' ]]; then
    break
  fi
  if [[ "${health_status}" == 'unhealthy' ]]; then
    echo "PostgreSQL 容器健康检查失败。" >&2
    docker logs "${container_name}" >&2
    exit 1
  fi
  sleep 1
done

if [[ "${health_status}" != 'healthy' ]]; then
  echo "等待 PostgreSQL 就绪超时。" >&2
  docker logs "${container_name}" >&2
  exit 1
fi

echo '复制只读测试输入和正式 migration runner。'
docker exec "${container_name}" mkdir -p /workspace/backend /workspace/tool
docker cp \
  "${repository_root}/backend/database" \
  "${container_name}:/workspace/backend/database"
docker cp \
  "${repository_root}/tool/postgres_migrate.sh" \
  "${container_name}:/workspace/tool/postgres_migrate.sh"
docker cp \
  "${repository_root}/tool/postgres_prepare_restore_roles.sh" \
  "${container_name}:/workspace/tool/postgres_prepare_restore_roles.sh"
concurrency_script_count=0
while IFS= read -r concurrency_script; do
  tool_file="$(basename "${concurrency_script}")"
  docker cp \
    "${concurrency_script}" \
    "${container_name}:/workspace/tool/${tool_file}"
  concurrency_script_count=$((concurrency_script_count + 1))
done < <(
  find "${repository_root}/tool" \
    -maxdepth 1 \
    -type f \
    -name 'verify_*_concurrency.sh' \
    -print \
    | LC_ALL=C sort
)
if [[ "${concurrency_script_count}" -eq 0 ]]; then
  echo '没有找到独立会话并发检查脚本。' >&2
  exit 1
fi

run_migrations() {
  run_migrations_for_url "${database_url}"
}

run_migrations_for_url() {
  local target_database_url="$1"
  docker exec \
    --env DATABASE_URL="${target_database_url}" \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
}

run_sql_files() {
  local target_container="$1"
  local database_name="$2"
  local local_directory="$3"
  local container_directory="$4"
  local file_pattern="$5"
  local label="$6"
  local file_count=0
  local source_file
  local file_name

  while IFS= read -r source_file; do
    file_name="$(basename "${source_file}")"
    echo "${label}：${file_name}"
    docker exec \
      --workdir /workspace \
      "${target_container}" \
      psql \
      -U postgres \
      -d "${database_name}" \
      --no-psqlrc \
      --set=ON_ERROR_STOP=1 \
      --file "${container_directory}/${file_name}" \
      >/dev/null
    file_count=$((file_count + 1))
  done < <(
    find "${local_directory}" \
      -maxdepth 1 \
      -type f \
      -name "${file_pattern}" \
      -print \
      | LC_ALL=C sort
  )

  if [[ "${file_count}" -eq 0 ]]; then
    echo "没有找到 ${label} 文件：${local_directory}/${file_pattern}" >&2
    exit 1
  fi
}

echo '验证 0038 会把已有 current 区域树迁移为冻结发布版本。'
docker exec "${container_name}" createdb \
  -U postgres \
  "${upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/pre-region-freeze-migrations && \
   cp /workspace/backend/database/migrations/00{01..37}_*.sql \
     /tmp/pre-region-freeze-migrations/ && \
   test \"\$(find /tmp/pre-region-freeze-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 37"
docker exec \
  --env DATABASE_URL="${upgrade_url}" \
  --env MIGRATION_DIR=/tmp/pre-region-freeze-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres \
  -d "${upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    INSERT INTO app_data.canonical_region_versions (
      region_id, tree_version, parent_region_id, canonical_name, kind
    ) VALUES
      ('upgrade-country', 'upgrade-existing-v1', NULL, 'Country', 'country'),
      ('upgrade-city', 'upgrade-existing-v1', 'upgrade-country', 'City', 'city'),
      ('upgrade-venue', 'upgrade-existing-v1', 'upgrade-city', 'Venue', 'venue');
    INSERT INTO app_data.canonical_region_tree_releases (
      tree_version, published_at_utc, is_current
    ) VALUES ('upgrade-existing-v1', '2029-01-02T03:04:05Z', true);
    INSERT INTO app_data.canonical_region_boundaries (
      boundary_id, region_id, tree_version, boundary
    ) VALUES (
      'upgrade-boundary', 'upgrade-venue', 'upgrade-existing-v1',
      polygon '((-87.61,41.78),(-87.58,41.78),(-87.58,41.80),(-87.61,41.80))'
    );
    -- 在 0038/0039 之前写入一个真实的 resolved revision。0039 必须把
    -- 这种没有 source metadata 的历史事实回填为 resolved_region_only，
    -- 且沿用冻结版本的内容指纹，而不能伪造坐标或重新猜 current。
    SET ROLE tongxingzhe_runtime;
    CREATE TEMP TABLE upgrade_contact_context AS
    SELECT *
    FROM app_data.bootstrap_personal_context(
      'https://synthetic-region-upgrade.supabase.co/auth/v1',
      'synthetic-region-upgrade-owner'
    );
    RESET ROLE;
    INSERT INTO app_data.contacts (
      contact_id, app_user_id, workspace_id, project_id,
      questionnaire_version_id, occurred_at_utc, occurred_time_zone,
      channel, location_kind, place_name, smallest_region_id,
      region_tree_version, reach_count, interest_level
    )
    SELECT
      'upgrade-provenance-contact',
      app_user_id,
      workspace_id,
      project_id,
      questionnaire_version_id,
      '2029-01-02T03:05:00Z',
      'America/Chicago',
      'face_to_face',
      'resolved',
      'Upgrade Venue',
      'upgrade-venue',
      'upgrade-existing-v1',
      1,
      2
    FROM upgrade_contact_context;
    INSERT INTO app_data.contact_revisions (
      contact_id, revision_number, revision_kind, revised_by_app_user_id,
      snapshot
    )
    SELECT
      'upgrade-provenance-contact',
      1,
      'submitted',
      app_user_id,
      jsonb_build_object(
        'location', jsonb_build_object(
          'kind', 'resolved',
          'placeName', 'Upgrade Venue',
          'smallestRegionId', 'upgrade-venue',
          'regionTreeVersion', 'upgrade-existing-v1'
        )
      )
    FROM upgrade_contact_context;
  " \
  >/dev/null

# 先单独应用 0038，再模拟一个已能携带冻结 release 指纹、但尚未安装
# 0039 provenance 表的 revision。这样升级测试同时覆盖有、无 source metadata。
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/region-freeze-only && \
   cp /workspace/backend/database/migrations/0038_*.sql \
     /tmp/region-freeze-only/"
docker exec \
  --env DATABASE_URL="${upgrade_url}" \
  --env MIGRATION_DIR=/tmp/region-freeze-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres \
  -d "${upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    INSERT INTO app_data.contacts (
      contact_id, app_user_id, workspace_id, project_id,
      questionnaire_version_id, occurred_at_utc, occurred_time_zone,
      channel, location_kind, place_name, smallest_region_id,
      region_tree_version, reach_count, interest_level
    )
    SELECT
      'upgrade-coordinate-provenance-contact',
      app_user_id,
      workspace_id,
      project_id,
      questionnaire_version_id,
      occurred_at_utc,
      occurred_time_zone,
      channel,
      location_kind,
      place_name,
      smallest_region_id,
      region_tree_version,
      reach_count,
      interest_level
    FROM app_data.contacts
    WHERE contact_id = 'upgrade-provenance-contact';
    INSERT INTO app_data.contact_revisions (
      contact_id, revision_number, revision_kind, revised_by_app_user_id,
      snapshot
    )
    SELECT
      'upgrade-coordinate-provenance-contact',
      1,
      'submitted',
      revised_by_app_user_id,
      jsonb_build_object(
        'location', jsonb_build_object(
          'kind', 'resolved',
          'placeName', 'Upgrade Venue',
          'smallestRegionId', 'upgrade-venue',
          'regionTreeVersion', 'upgrade-existing-v1'
        ),
        'locationSource', jsonb_build_object(
          'kind', 'captured_coordinates',
          'latitude', 41.7897,
          'longitude', -87.5997,
          'accuracyMeters', 8.5,
          'resolverContractVersion', 'canonical-region-resolution:v1',
          'regionTreeContentFingerprint', (
            SELECT content_fingerprint
            FROM app_data.canonical_region_tree_releases
            WHERE tree_version = 'upgrade-existing-v1'
          )
        )
      )
    FROM app_data.contact_revisions
    WHERE contact_id = 'upgrade-provenance-contact'
      AND revision_number = 1;
    INSERT INTO app_data.contacts (
      contact_id, app_user_id, workspace_id, project_id,
      questionnaire_version_id, occurred_at_utc, occurred_time_zone,
      channel, location_kind, place_name, smallest_region_id,
      region_tree_version, reach_count, interest_level
    )
    SELECT
      'upgrade-malformed-provenance-contact',
      app_user_id,
      workspace_id,
      project_id,
      questionnaire_version_id,
      occurred_at_utc,
      occurred_time_zone,
      channel,
      location_kind,
      place_name,
      smallest_region_id,
      region_tree_version,
      reach_count,
      interest_level
    FROM app_data.contacts
    WHERE contact_id = 'upgrade-provenance-contact';
    INSERT INTO app_data.contact_revisions (
      contact_id, revision_number, revision_kind, revised_by_app_user_id,
      snapshot
    )
    SELECT
      'upgrade-malformed-provenance-contact',
      1,
      'submitted',
      revised_by_app_user_id,
      jsonb_build_object(
        'location', jsonb_build_object(
          'kind', 'pending_resolution',
          'latitude', 1e400::numeric,
          'longitude', -87.5997
        ),
        'locationSource', jsonb_build_object(
          'kind', 'captured_coordinates',
          'latitude', 41.7897,
          'longitude', -87.5997,
          'resolverContractVersion', 'canonical-region-resolution:v1',
          'regionTreeContentFingerprint', (
            SELECT content_fingerprint
            FROM app_data.canonical_region_tree_releases
            WHERE tree_version = 'upgrade-existing-v1'
          )
        )
      )
    FROM app_data.contact_revisions
    WHERE contact_id = 'upgrade-provenance-contact'
      AND revision_number = 1;
  " \
  >/dev/null
run_migrations_for_url "${upgrade_url}" >/dev/null
docker exec "${container_name}" psql \
  -U postgres \
  -d "${upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$upgrade\$
    BEGIN
      IF NOT EXISTS (
        SELECT 1
        FROM app_data.canonical_region_tree_releases
        WHERE tree_version = 'upgrade-existing-v1'
          AND lifecycle_state = 'published'
          AND published_at_utc = '2029-01-02T03:04:05Z'
          AND is_current
          AND content_fingerprint ~ '^[0-9a-f]{64}\$'
      ) OR NOT EXISTS (
        SELECT 1
        FROM app_data.canonical_region_tree_current_selections
        WHERE selected_tree_version = 'upgrade-existing-v1'
          AND previous_tree_version IS NULL
          AND selected_at_utc IS NULL
          AND recorded_at_utc IS NOT NULL
          AND selection_source = 'migration_baseline'
      ) OR NOT EXISTS (
        SELECT 1
        FROM app_data.resolve_canonical_region(41.7897, -87.5997)
        WHERE tree_version = 'upgrade-existing-v1'
          AND region_id = 'upgrade-venue'
      ) OR NOT EXISTS (
        SELECT 1
        FROM app_data.contact_location_provenance AS provenance
        JOIN app_data.canonical_region_tree_releases AS release_row
          ON release_row.tree_version = provenance.region_tree_version
        WHERE provenance.contact_id = 'upgrade-provenance-contact'
          AND provenance.revision_number = 1
          AND provenance.revision_kind = 'submitted'
          AND provenance.location_kind = 'resolved'
          AND provenance.evidence_kind = 'resolved_region_only'
          AND provenance.smallest_region_id = 'upgrade-venue'
          AND provenance.region_tree_version = 'upgrade-existing-v1'
          AND provenance.region_tree_content_fingerprint = release_row.content_fingerprint
          AND provenance.latitude IS NULL
          AND provenance.longitude IS NULL
          AND provenance.accuracy_meters IS NULL
      ) OR (
        SELECT count(*)
        FROM app_data.contact_location_provenance AS provenance
        WHERE provenance.contact_id = 'upgrade-provenance-contact'
          AND provenance.revision_number = 1
      ) <> 1 OR NOT EXISTS (
        SELECT 1
        FROM app_data.contact_location_provenance AS provenance
        JOIN app_data.canonical_region_tree_releases AS release_row
          ON release_row.tree_version = provenance.region_tree_version
        WHERE provenance.contact_id = 'upgrade-coordinate-provenance-contact'
          AND provenance.revision_number = 1
          AND provenance.revision_kind = 'submitted'
          AND provenance.location_kind = 'resolved'
          AND provenance.evidence_kind = 'resolved_from_coordinates'
          AND provenance.smallest_region_id = 'upgrade-venue'
          AND provenance.region_tree_version = 'upgrade-existing-v1'
          AND provenance.region_tree_content_fingerprint = release_row.content_fingerprint
          AND provenance.resolver_contract_version = 'canonical-region-resolution:v1'
          AND provenance.latitude = 41.7897
          AND provenance.longitude = -87.5997
          AND provenance.accuracy_meters = 8.5
      ) OR (
        SELECT count(*)
        FROM app_data.contact_location_provenance AS provenance
        WHERE provenance.contact_id = 'upgrade-coordinate-provenance-contact'
          AND provenance.revision_number = 1
      ) <> 1 OR NOT EXISTS (
        SELECT 1
        FROM app_data.contact_location_provenance AS provenance
        WHERE provenance.contact_id = 'upgrade-malformed-provenance-contact'
          AND provenance.revision_number = 1
          AND provenance.location_kind = 'unknown'
          AND provenance.evidence_kind = 'legacy_incomplete'
          AND provenance.latitude IS NULL
          AND provenance.longitude IS NULL
          AND provenance.smallest_region_id IS NULL
          AND provenance.region_tree_version IS NULL
      ) OR (
        SELECT count(*)
        FROM app_data.contact_location_provenance AS provenance
        WHERE provenance.contact_id = 'upgrade-malformed-provenance-contact'
          AND provenance.revision_number = 1
      ) <> 1 THEN
        RAISE EXCEPTION '0039 did not preserve historical resolved provenance';
      END IF;
    END
    \$upgrade\$;
  " \
  >/dev/null
echo '0038→0039 历史 resolved provenance 回填：通过。'
echo '已有区域树升级为冻结发布版本：通过。'

echo '验证 0031→0032 升级保留旧 trusted-v2 channel 快照，并追加授权读取审计。'
docker exec "${container_name}" createdb \
  -U postgres \
  "${channel_read_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/channel-read-baseline-migrations \
      /tmp/channel-read-upgrade-only && \
   find /workspace/backend/database/migrations \
     -maxdepth 1 -type f \
     \( -name '000[1-9]_*.sql' \
        -o -name '00[12][0-9]_*.sql' \
        -o -name '003[01]_*.sql' \) \
     -exec cp {} /tmp/channel-read-baseline-migrations/ \; && \
   test \"\$(find /tmp/channel-read-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 31 && \
   cp /workspace/backend/database/migrations/0032_*.sql \
     /tmp/channel-read-upgrade-only/ && \
   test \"\$(find /tmp/channel-read-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${channel_read_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/channel-read-baseline-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres \
  -d "${channel_read_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$baseline\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 31
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0031_trusted_management_report_release'
        OR to_regclass(
          'app_private.management_report_snapshot_access_events'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.validate_management_report_snapshot_access_insert_v1()'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.read_authorized_management_report_snapshot_v1(uuid,uuid,uuid)'
        ) IS NOT NULL
      THEN
        RAISE EXCEPTION '0031 authorized channel read upgrade baseline drift';
      END IF;
    END
    \$baseline\$;
  " \
  >/dev/null
channel_read_release_receipt="$(
  docker exec \
    --workdir /workspace \
    "${container_name}" \
    psql \
    -U postgres \
    -d "${channel_read_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --file /workspace/backend/database/fixtures/upgrade/0031_authorized_management_report_snapshot_read_live.sql
)"
if [[ "$(printf '%s\n' "${channel_read_release_receipt}" \
  | awk '/^\{.*\}$/ { count++ } END { print count+0 }')" -ne 1 ]] \
  || [[ "${channel_read_release_receipt}" != \
    *'"result_status": "approved_baseline"'* ]]; then
  echo '0031 旧 writer 没有返回唯一 approved_baseline release receipt。' >&2
  printf '%s\n' "${channel_read_release_receipt}" >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres \
  -d "${channel_read_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$history\$
    BEGIN
      IF (SELECT count(*) FROM app_private.management_report_snapshots) <> 1
        OR (SELECT count(*)
            FROM app_private.management_report_release_v2_attempts) <> 1
        OR (SELECT count(*)
            FROM app_private.management_report_release_attempts) <> 1
      THEN
        RAISE EXCEPTION '0031 release history must contain one row per family';
      END IF;
    END
    \$history\$;
  " \
  >/dev/null
channel_read_history_sql="
  SELECT jsonb_build_object(
    'count', count(*),
    'rows', jsonb_agg(
      jsonb_build_object('kind', entity_kind, 'id', entity_id, 'bytes', entity_bytes)
      ORDER BY entity_kind, entity_id
    )
  )::text
  FROM (
    SELECT 'snapshot'::text AS entity_kind, snapshot_id AS entity_id,
      to_jsonb(snapshot.*) AS entity_bytes
    FROM app_private.management_report_snapshots AS snapshot
    UNION ALL
    SELECT 'v2_attempt', release_request_id, to_jsonb(attempt.*)
    FROM app_private.management_report_release_v2_attempts AS attempt
    UNION ALL
    SELECT 'v1_attempt', release_request_id, to_jsonb(attempt.*)
    FROM app_private.management_report_release_attempts AS attempt
  ) AS history"
channel_read_history_before="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${channel_read_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="${channel_read_history_sql}"
)"
if [[ "${channel_read_history_before}" != *'"count": 3'* ]]; then
  echo '0031 历史 snapshot、v2 attempt 与委托 v1 attempt 未满三行。' >&2
  exit 1
fi
channel_read_before_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${channel_read_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.management_report_snapshot_access_events \
    --restrict-key=3132313231323132313231323132313231323132313231323132313231323132
)"
docker exec \
  --env DATABASE_URL="${channel_read_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/channel-read-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
channel_read_after_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${channel_read_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.management_report_snapshot_access_events \
    --restrict-key=3132313231323132313231323132313231323132313231323132313231323132
)"
if [[ "${channel_read_before_upgrade}" != \
  "${channel_read_after_upgrade}" ]]; then
  echo '0032 升级改写了旧 channel 发布历史或其他业务数据。' >&2
  exit 1
fi
channel_read_history_after_upgrade="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${channel_read_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="${channel_read_history_sql}"
)"
if [[ "${channel_read_history_before}" != \
  "${channel_read_history_after_upgrade}" ]]; then
  echo '0032 升级改写了旧 channel 历史三行。' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres \
  -d "${channel_read_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$empty\$
    BEGIN
      IF (SELECT count(*)
          FROM app_private.management_report_snapshot_access_events) <> 0
      THEN
        RAISE EXCEPTION '0032 access audit table is not empty after upgrade';
      END IF;
    END
    \$empty\$;
  " \
  >/dev/null

docker exec "${container_name}" psql \
  -U postgres \
  -d "${channel_read_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --quiet \
  --command="
    CREATE TEMP TABLE channel_read_result (result jsonb NOT NULL);
    INSERT INTO channel_read_result
    SELECT app_private.read_authorized_management_report_snapshot_v1(
      '00000000-0000-4000-8000-000000007c02'::uuid,
      '00000000-0000-4000-8000-000000007c05'::uuid,
      attempt.released_snapshot_id
    )
    FROM app_private.management_report_release_v2_attempts AS attempt
    WHERE attempt.release_request_id =
      '00000000-0000-4000-8000-000000007c0c'::uuid;
    DO \$read\$
    DECLARE
      result jsonb := (SELECT channel_read_result.result FROM channel_read_result);
      audit_row app_private.management_report_snapshot_access_events%ROWTYPE;
      snapshot_row app_private.management_report_snapshots%ROWTYPE;
    BEGIN
      SELECT * INTO STRICT audit_row
      FROM app_private.management_report_snapshot_access_events;
      SELECT * INTO STRICT snapshot_row
      FROM app_private.management_report_snapshots
      WHERE release_request_id =
        '00000000-0000-4000-8000-000000007c0c'::uuid;
      IF (SELECT count(*) FROM channel_read_result) <> 1
        OR result - ARRAY[
          'access_contract_id', 'access_event_id',
          'requested_snapshot_id', 'resolved_snapshot_id',
          'result_status', 'reason_code', 'protected_report'
        ] <> '{}'::jsonb
        OR NOT result ?& ARRAY[
          'access_contract_id', 'access_event_id',
          'requested_snapshot_id', 'resolved_snapshot_id',
          'result_status', 'reason_code', 'protected_report'
        ]
        OR result->>'access_contract_id' IS DISTINCT FROM
          'authorized_management_report_snapshot_read_v1'
        OR result->>'access_event_id' IS DISTINCT FROM
          audit_row.access_event_id::text
        OR result->>'requested_snapshot_id' IS DISTINCT FROM
          snapshot_row.snapshot_id::text
        OR result->>'resolved_snapshot_id' IS DISTINCT FROM
          snapshot_row.snapshot_id::text
        OR result->>'result_status' IS DISTINCT FROM 'completed'
        OR result->'reason_code' <> 'null'::jsonb
        OR result->'protected_report' IS DISTINCT FROM
          snapshot_row.protected_report
        OR (SELECT count(*) FROM jsonb_object_keys(to_jsonb(audit_row))) <> 17
        OR NOT to_jsonb(audit_row) ?& ARRAY[
          'access_event_id', 'requested_by_app_user_id',
          'organization_workspace_id', 'organization_membership_id',
          'project_membership_id', 'capability_grant_id', 'capability_id',
          'authorization_reference_at_utc', 'project_id',
          'requested_snapshot_id', 'resolved_snapshot_id', 'report_id',
          'report_version', 'query_fingerprint', 'accessed_at_utc',
          'result_status', 'reason_code'
        ]
        OR audit_row.requested_by_app_user_id IS DISTINCT FROM
          '00000000-0000-4000-8000-000000007c02'::uuid
        OR audit_row.organization_workspace_id IS DISTINCT FROM
          '00000000-0000-4000-8000-000000007c03'::uuid
        OR audit_row.organization_membership_id IS DISTINCT FROM
          '00000000-0000-4000-8000-000000007c07'::uuid
        OR audit_row.project_membership_id IS DISTINCT FROM
          '00000000-0000-4000-8000-000000007c09'::uuid
        OR audit_row.capability_grant_id IS DISTINCT FROM
          '00000000-0000-4000-8000-000000007c0b'::uuid
        OR audit_row.capability_id IS DISTINCT FROM
          'view_anonymous_analytics'
        OR audit_row.project_id IS DISTINCT FROM
          '00000000-0000-4000-8000-000000007c05'::uuid
        OR audit_row.requested_snapshot_id IS DISTINCT FROM
          snapshot_row.snapshot_id
        OR audit_row.resolved_snapshot_id IS DISTINCT FROM
          snapshot_row.snapshot_id
        OR audit_row.report_id IS DISTINCT FROM snapshot_row.report_id
        OR audit_row.report_version IS DISTINCT FROM
          snapshot_row.report_version
        OR audit_row.query_fingerprint IS DISTINCT FROM
          snapshot_row.query_fingerprint
        OR audit_row.authorization_reference_at_utc IS DISTINCT FROM
          audit_row.accessed_at_utc
        OR NOT isfinite(audit_row.accessed_at_utc)
        OR audit_row.result_status IS DISTINCT FROM 'completed'
        OR audit_row.reason_code IS NOT NULL
        OR to_jsonb(audit_row)::text ~*
          '\"(protected_report|cells|value_count|contributor|contact_id|reach_count|interest_level|raw_answer)\"[[:space:]]*:'
        OR (SELECT count(*)
            FROM app_private.management_report_snapshot_access_events) <> 1
      THEN
        RAISE EXCEPTION '0032 authorized channel read or access audit drift';
      END IF;
    END
    \$read\$;
  " \
  >/dev/null
channel_read_history_after_access="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${channel_read_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="${channel_read_history_sql}"
)"
if [[ "${channel_read_history_before}" != \
  "${channel_read_history_after_access}" ]]; then
  echo '0032 授权读取改写了旧 channel 历史三行。' >&2
  exit 1
fi
channel_read_after_access_without_audit="$(
  docker exec "${container_name}" pg_dump \
    "${channel_read_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.management_report_snapshot_access_events \
    --restrict-key=3132313231323132313231323132313231323132313231323132313231323132
)"
if [[ "${channel_read_before_upgrade}" != \
  "${channel_read_after_access_without_audit}" ]]; then
  echo '0032 授权读取改写了审计以外的业务数据。' >&2
  exit 1
fi
channel_read_after_access="$(
  docker exec "${container_name}" pg_dump \
    "${channel_read_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=3132313231323132313231323132313231323132313231323132313231323132
)"
channel_read_baseline_replay="$(
  docker exec \
    --env DATABASE_URL="${channel_read_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/channel-read-baseline-migrations \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh \
    2>&1
)"
channel_read_baseline_verified_count="$(
  printf '%s\n' "${channel_read_baseline_replay}" \
    | awk '/^已验证 .*（无需重复执行）$/ { count++ } END { print count+0 }'
)"
if [[ "${channel_read_baseline_verified_count}" -ne 31 ]] \
  || [[ "${channel_read_baseline_replay}" == *'已执行 '* ]]; then
  echo '0001..0031 重复 migrations 没有全部命中 checksum skip。' >&2
  printf '%s\n' "${channel_read_baseline_replay}" >&2
  exit 1
fi
printf '%s\n' "${channel_read_baseline_replay}"
channel_read_migration_replay="$(
  docker exec \
    --env DATABASE_URL="${channel_read_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/channel-read-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${channel_read_migration_replay}" != \
  *'已验证 0032_authorized_management_report_snapshot_read（无需重复执行）'* ]] \
  || [[ "${channel_read_migration_replay}" == *'已执行 '* ]]; then
  echo '0032 重复 migration 没有命中 checksum skip。' >&2
  printf '%s\n' "${channel_read_migration_replay}" >&2
  exit 1
fi
printf '%s\n' "${channel_read_migration_replay}"
channel_read_after_migration_replay="$(
  docker exec "${container_name}" pg_dump \
    "${channel_read_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=3132313231323132313231323132313231323132313231323132313231323132
)"
if [[ "${channel_read_after_access}" != \
  "${channel_read_after_migration_replay}" ]]; then
  echo '重复 0032 migration 改写 channel read 业务或审计数据。' >&2
  exit 1
fi
echo '0031→0032 旧 channel 授权读取、单条 value-free 审计与 checksum 幂等：通过。'

echo '验证 0032→0033 升级后 runtime 可读取旧授权 channel 快照。'
docker exec "${container_name}" createdb -U postgres \
  "${runtime_read_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/runtime-read-baseline-migrations \
      /tmp/runtime-read-upgrade-only && \
   cp /workspace/backend/database/migrations/00{01..32}_*.sql \
     /tmp/runtime-read-baseline-migrations/ && \
   test \"\$(find /tmp/runtime-read-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 32 && \
   cp /workspace/backend/database/migrations/0033_*.sql \
     /tmp/runtime-read-upgrade-only/ && \
   test \"\$(find /tmp/runtime-read-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${runtime_read_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/runtime-read-baseline-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres -d "${runtime_read_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$baseline\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 32
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0032_authorized_management_report_snapshot_read'
        OR to_regprocedure(
          'app_data.read_authorized_management_report_snapshot_v1(text,text,uuid,uuid)'
        ) IS NOT NULL
      THEN
        RAISE EXCEPTION '0032 runtime channel read upgrade baseline drift';
      END IF;
    END
    \$baseline\$;
  " \
  >/dev/null
docker exec --workdir /workspace "${container_name}" psql \
  -U postgres -d "${runtime_read_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --file /workspace/backend/database/fixtures/upgrade/0031_authorized_management_report_snapshot_read_live.sql \
  >/dev/null
docker exec --workdir /workspace "${container_name}" psql \
  -U postgres -d "${runtime_read_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --file /workspace/backend/database/fixtures/upgrade/0032_runtime_authorized_management_report_snapshot_read_live.sql \
  >/dev/null
runtime_read_snapshot_id="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${runtime_read_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="SELECT released_snapshot_id
      FROM app_private.management_report_release_v2_attempts
      WHERE release_request_id =
        '00000000-0000-4000-8000-000000007c0c'"
)"
runtime_read_old_audit_id="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${runtime_read_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="SELECT access_event_id
      FROM app_private.management_report_snapshot_access_events"
)"
runtime_read_history_sql="
  SELECT jsonb_build_object(
    'count', count(*),
    'rows', jsonb_agg(
      jsonb_build_object('kind', entity_kind, 'id', entity_id, 'bytes', entity_bytes)
      ORDER BY entity_kind, entity_id
    )
  )::text
  FROM (
    SELECT 'snapshot'::text AS entity_kind, snapshot_id AS entity_id,
      to_jsonb(snapshot.*) AS entity_bytes
    FROM app_private.management_report_snapshots AS snapshot
    UNION ALL
    SELECT 'v2_attempt', release_request_id, to_jsonb(attempt.*)
    FROM app_private.management_report_release_v2_attempts AS attempt
    UNION ALL
    SELECT 'v1_attempt', release_request_id, to_jsonb(attempt.*)
    FROM app_private.management_report_release_attempts AS attempt
    UNION ALL
    SELECT 'identity', external_identity_id, to_jsonb(identity_row.*)
    FROM app_data.external_identities AS identity_row
    WHERE external_identity_id =
      '00000000-0000-4000-8000-000000007c11'
    UNION ALL
    SELECT 'audit', access_event_id, to_jsonb(access_row.*)
    FROM app_private.management_report_snapshot_access_events AS access_row
    WHERE access_event_id = '${runtime_read_old_audit_id}'
  ) AS history"
runtime_read_history_before="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${runtime_read_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${runtime_read_history_sql}"
)"
if [[ "${runtime_read_history_before}" != *'"count": 5'* ]]; then
  echo '0032 旧 snapshot、v1/v2 attempt、identity、audit 未满五行。' >&2
  exit 1
fi
runtime_read_counts_sql="
  SELECT jsonb_build_object(
    'app_users', (SELECT count(*) FROM app_data.app_users),
    'workspaces', (SELECT count(*) FROM app_data.workspaces),
    'projects', (SELECT count(*) FROM app_data.projects),
    'external_identities', (SELECT count(*) FROM app_data.external_identities)
  )::text"
runtime_read_counts_before="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${runtime_read_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${runtime_read_counts_sql}"
)"
runtime_read_before_upgrade="$(
  docker exec "${container_name}" pg_dump "${runtime_read_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges \
    --restrict-key=3132313231323132313231323132313231323132313231323132313231323132
)"
runtime_read_business_before="$(
  docker exec "${container_name}" pg_dump "${runtime_read_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges \
    --exclude-table-data=app_private.management_report_snapshot_access_events \
    --restrict-key=3132313231323132313231323132313231323132313231323132313231323132
)"
docker exec \
  --env DATABASE_URL="${runtime_read_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/runtime-read-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
docker exec --workdir /workspace "${container_name}" psql \
  -U postgres -d "${runtime_read_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --file /workspace/backend/database/checks/verify_runtime_authorized_management_report_snapshot_read.sql \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres -d "${runtime_read_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$acl\$
    BEGIN
      IF has_table_privilege(
        'tongxingzhe_runtime', 'app_data.app_users', 'SELECT'
      ) OR has_table_privilege(
        'tongxingzhe_runtime', 'app_data.external_identities', 'SELECT'
      ) OR has_table_privilege(
        'tongxingzhe_runtime', 'app_data.workspaces', 'SELECT'
      ) OR has_table_privilege(
        'tongxingzhe_runtime', 'app_data.projects', 'SELECT'
      ) OR has_table_privilege(
        'tongxingzhe_runtime', 'app_data.organization_memberships', 'SELECT'
      ) OR has_table_privilege(
        'tongxingzhe_runtime', 'app_data.project_memberships', 'SELECT'
      ) OR has_table_privilege(
        'tongxingzhe_runtime',
        'app_data.management_report_capability_grants', 'SELECT'
      ) THEN
        RAISE EXCEPTION '0033 runtime received direct identity or grant access';
      END IF;
    END
    \$acl\$;
  " \
  >/dev/null
runtime_read_after_upgrade="$(
  docker exec "${container_name}" pg_dump "${runtime_read_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges \
    --restrict-key=3132313231323132313231323132313231323132313231323132313231323132
)"
if [[ "${runtime_read_before_upgrade}" != "${runtime_read_after_upgrade}" ]]; then
  echo '0033 升级改写了旧 channel 数据。' >&2
  exit 1
fi
runtime_read_result="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${runtime_read_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command='SET ROLE tongxingzhe_runtime' \
    --command="SELECT app_data.read_authorized_management_report_snapshot_v1(
      'https://upgrade-runtime-report.synthetic/auth/v1',
      '7cl-viewer',
      '00000000-0000-4000-8000-000000007c05',
      '${runtime_read_snapshot_id}'::uuid
    )::text" \
    --command='RESET ROLE'
)"
runtime_read_expected="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${runtime_read_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="
      SELECT jsonb_build_object(
        'access_contract_id', 'authorized_management_report_snapshot_read_v1',
        'access_event_id', access_row.access_event_id,
        'requested_snapshot_id', snapshot.snapshot_id,
        'resolved_snapshot_id', snapshot.snapshot_id,
        'result_status', 'completed',
        'reason_code', NULL,
        'protected_report', snapshot.protected_report
      )::text
      FROM app_private.management_report_snapshots AS snapshot
      JOIN app_private.management_report_snapshot_access_events AS access_row
        ON access_row.resolved_snapshot_id = snapshot.snapshot_id
      WHERE snapshot.snapshot_id = '${runtime_read_snapshot_id}'
        AND access_row.access_event_id <> '${runtime_read_old_audit_id}'"
)"
if [[ -z "${runtime_read_result}" ]] \
  || [[ "${runtime_read_result}" != "${runtime_read_expected}" ]]; then
  echo '0033 runtime 没有返回唯一旧 protected_report 的精确 completed envelope。' >&2
  exit 1
fi
if runtime_near_identity_error="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${runtime_read_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --set=VERBOSITY=verbose \
    --quiet --tuples-only --no-align \
    --command='SET ROLE tongxingzhe_runtime' \
    --command="SELECT app_data.read_authorized_management_report_snapshot_v1(
      'https://upgrade-runtime-report.synthetic/auth/v1',
      ' 7cl-viewer ',
      '00000000-0000-4000-8000-000000007c05',
      '${runtime_read_snapshot_id}'::uuid
    )" 2>&1
)"; then
  echo '0033 runtime 接受了不精确匹配的 external subject。' >&2
  exit 1
fi
if [[ "${runtime_near_identity_error}" != \
  *'42501: management report snapshot access forbidden'* ]]; then
  echo '0033 近似身份失败原因不是精确 identity 拒绝。' >&2
  printf '%s\n' "${runtime_near_identity_error}" >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${runtime_read_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$read\$
    DECLARE
      access_row app_private.management_report_snapshot_access_events%ROWTYPE;
      snapshot_row app_private.management_report_snapshots%ROWTYPE;
    BEGIN
      SELECT e.* INTO STRICT access_row
      FROM app_private.management_report_snapshot_access_events AS e
      WHERE e.access_event_id <> '${runtime_read_old_audit_id}';
      SELECT s.* INTO STRICT snapshot_row
      FROM app_private.management_report_snapshots AS s
      WHERE s.snapshot_id = '${runtime_read_snapshot_id}';
      IF (SELECT count(*)
          FROM app_private.management_report_snapshot_access_events) <> 2
        OR (SELECT count(*) FROM jsonb_object_keys(to_jsonb(access_row))) <> 17
        OR access_row.requested_by_app_user_id <>
          '00000000-0000-4000-8000-000000007c02'
        OR access_row.organization_workspace_id <>
          '00000000-0000-4000-8000-000000007c03'
        OR access_row.organization_membership_id <>
          '00000000-0000-4000-8000-000000007c07'
        OR access_row.project_membership_id <>
          '00000000-0000-4000-8000-000000007c09'
        OR access_row.capability_grant_id <>
          '00000000-0000-4000-8000-000000007c0b'
        OR access_row.capability_id <> 'view_anonymous_analytics'
        OR access_row.authorization_reference_at_utc <>
          access_row.accessed_at_utc
        OR access_row.project_id <>
          '00000000-0000-4000-8000-000000007c05'
        OR access_row.requested_snapshot_id <> snapshot_row.snapshot_id
        OR access_row.resolved_snapshot_id IS DISTINCT FROM
          snapshot_row.snapshot_id
        OR access_row.report_id IS DISTINCT FROM snapshot_row.report_id
        OR access_row.report_version IS DISTINCT FROM snapshot_row.report_version
        OR access_row.query_fingerprint IS DISTINCT FROM
          snapshot_row.query_fingerprint
        OR access_row.result_status <> 'completed'
        OR access_row.reason_code IS NOT NULL
        OR to_jsonb(access_row)::text ~*
          '\"(protected_report|cells|value_count|contributor|contact_id|reach_count|interest_level|raw_answer)\"[[:space:]]*:'
      THEN
        RAISE EXCEPTION '0033 runtime read or value-free access audit drift';
      END IF;
    END
    \$read\$;
  " \
  >/dev/null
runtime_read_history_after="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${runtime_read_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${runtime_read_history_sql}"
)"
runtime_read_counts_after="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${runtime_read_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${runtime_read_counts_sql}"
)"
runtime_read_business_after="$(
  docker exec "${container_name}" pg_dump "${runtime_read_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges \
    --exclude-table-data=app_private.management_report_snapshot_access_events \
    --restrict-key=3132313231323132313231323132313231323132313231323132313231323132
)"
if [[ "${runtime_read_history_before}" != "${runtime_read_history_after}" ]] \
  || [[ "${runtime_read_counts_before}" != "${runtime_read_counts_after}" ]] \
  || [[ "${runtime_read_business_before}" != "${runtime_read_business_after}" ]]; then
  echo '0033 runtime 读取改写了旧五行或审计之外的业务数据。' >&2
  exit 1
fi
runtime_read_after_access="$(
  docker exec "${container_name}" pg_dump "${runtime_read_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges \
    --restrict-key=3132313231323132313231323132313231323132313231323132313231323132
)"
runtime_read_baseline_replay="$(
  docker exec \
    --env DATABASE_URL="${runtime_read_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/runtime-read-baseline-migrations \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "$(printf '%s\n' "${runtime_read_baseline_replay}" \
  | awk '/^已验证 .*（无需重复执行）$/ { count++ } END { print count+0 }')" \
    -ne 32 ]] \
  || [[ "${runtime_read_baseline_replay}" == *'已执行 '* ]]; then
  echo '0001..0032 重复 migrations 没有全部命中 checksum skip。' >&2
  printf '%s\n' "${runtime_read_baseline_replay}" >&2
  exit 1
fi
printf '%s\n' "${runtime_read_baseline_replay}"
runtime_read_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${runtime_read_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/runtime-read-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${runtime_read_upgrade_replay}" != \
  *'已验证 0033_runtime_authorized_management_report_snapshot_read（无需重复执行）'* ]] \
  || [[ "${runtime_read_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0033 重复 migration 没有命中 checksum skip。' >&2
  printf '%s\n' "${runtime_read_upgrade_replay}" >&2
  exit 1
fi
printf '%s\n' "${runtime_read_upgrade_replay}"
runtime_read_after_replay="$(
  docker exec "${container_name}" pg_dump "${runtime_read_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges \
    --restrict-key=3132313231323132313231323132313231323132313231323132313231323132
)"
if [[ "${runtime_read_after_access}" != "${runtime_read_after_replay}" ]]; then
  echo '重复 0033 migration 改写了 runtime read 业务或审计数据。' >&2
  exit 1
fi
echo '0032→0033 旧 channel runtime 授权读取、单条新审计与 checksum 幂等：通过。'

echo '验证 0051→0052 旧 channel 快照经独立查看与导出授权仍可导出。'
docker exec "${container_name}" createdb -U postgres "${channel_export_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/channel-export-baseline-migrations \
      /tmp/channel-export-upgrade-only && \
   cp /workspace/backend/database/migrations/00{01..49}_*.sql \
      /workspace/backend/database/migrations/0051_*.sql \
      /tmp/channel-export-baseline-migrations/ && \
   test \"\$(find /tmp/channel-export-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 50 && \
   cp /workspace/backend/database/migrations/0052_*.sql \
      /tmp/channel-export-upgrade-only/ && \
   test \"\$(find /tmp/channel-export-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${channel_export_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/channel-export-baseline-migrations \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh >/dev/null
docker exec "${container_name}" psql \
  -U postgres -d "${channel_export_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --command="
    DO \$baseline\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 50
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0051_personal_relationship_stage_change_summary'
        OR to_regclass(
          'app_private.management_report_snapshot_export_events'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.export_authorized_management_report_snapshot_v1(uuid,uuid,uuid)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_data.export_authorized_management_report_snapshot_v1(text,text,uuid,uuid)'
        ) IS NOT NULL
      THEN
        RAISE EXCEPTION '0051 channel export upgrade baseline drift';
      END IF;
    END
    \$baseline\$;
  " >/dev/null
docker exec --workdir /workspace "${container_name}" psql \
  -U postgres -d "${channel_export_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --file /workspace/backend/database/fixtures/upgrade/0031_authorized_management_report_snapshot_read_live.sql \
  >/dev/null
docker exec --workdir /workspace "${container_name}" psql \
  -U postgres -d "${channel_export_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --file /workspace/backend/database/fixtures/upgrade/0051_management_report_snapshot_export_live.sql \
  >/dev/null
channel_export_snapshot_id="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${channel_export_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="SELECT released_snapshot_id
      FROM app_private.management_report_release_v2_attempts
      WHERE release_request_id =
        '00000000-0000-4000-8000-000000007c0c'"
)"
channel_export_old_read_id="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${channel_export_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="SELECT access_event_id
      FROM app_private.management_report_snapshot_access_events"
)"
channel_export_old_rows_sql="
  SELECT jsonb_build_object(
    'count', count(*),
    'rows', jsonb_agg(
      jsonb_build_object('kind', kind, 'id', id, 'row', row_data)
      ORDER BY kind, id
    )
  )::text
  FROM (
    SELECT 'snapshot'::text AS kind, snapshot_id AS id,
      to_jsonb(snapshot.*) AS row_data
    FROM app_private.management_report_snapshots AS snapshot
    UNION ALL
    SELECT 'v1_attempt', release_request_id, to_jsonb(attempt.*)
    FROM app_private.management_report_release_attempts AS attempt
    UNION ALL
    SELECT 'v2_attempt', release_request_id, to_jsonb(attempt.*)
    FROM app_private.management_report_release_v2_attempts AS attempt
    UNION ALL
    SELECT 'identity', external_identity_id, to_jsonb(identity_row.*)
    FROM app_data.external_identities AS identity_row
    WHERE external_identity_id =
      '00000000-0000-4000-8000-000000007c12'
    UNION ALL
    SELECT 'view_grant', capability_grant_id, to_jsonb(grant_row.*)
    FROM app_data.management_report_capability_grants AS grant_row
    WHERE capability_grant_id =
      '00000000-0000-4000-8000-000000007c0b'
    UNION ALL
    SELECT 'old_read', access_event_id, to_jsonb(access_row.*)
    FROM app_private.management_report_snapshot_access_events AS access_row
    WHERE access_event_id = '${channel_export_old_read_id}'
  ) AS old_rows"
channel_export_old_rows_before="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${channel_export_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${channel_export_old_rows_sql}"
)"
if [[ -z "${channel_export_snapshot_id}" ]] \
  || [[ -z "${channel_export_old_read_id}" ]] \
  || [[ "${channel_export_old_rows_before}" != *'"count": 6'* ]]; then
  echo '0051 旧 snapshot、v1/v2 attempt、identity、view grant、read audit 未满六行。' >&2
  exit 1
fi
channel_export_dump_key='3435343534353435343534353435343534353435343534353435343534353435'
channel_export_before_upgrade="$(
  docker exec "${container_name}" pg_dump "${channel_export_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges \
    --exclude-table-data=app_private.management_report_snapshot_export_events \
    --restrict-key="${channel_export_dump_key}"
)"
channel_export_business_before="$(
  docker exec "${container_name}" pg_dump "${channel_export_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges \
    --exclude-table-data=app_data.management_report_capability_grants \
    --exclude-table-data=app_private.management_report_snapshot_access_events \
    --exclude-table-data=app_private.management_report_snapshot_export_events \
    --restrict-key="${channel_export_dump_key}"
)"
docker exec \
  --env DATABASE_URL="${channel_export_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/channel-export-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh >/dev/null
docker exec --workdir /workspace "${container_name}" psql \
  -U postgres -d "${channel_export_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --file /workspace/backend/database/checks/verify_management_report_snapshot_export.sql \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres -d "${channel_export_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --command="
    DO \$empty\$
    BEGIN
      IF (SELECT count(*)
          FROM app_private.management_report_snapshot_export_events) <> 0
        OR (SELECT count(*)
            FROM app_data.management_report_capability_grants) <> 2
      THEN
        RAISE EXCEPTION '0052 upgrade changed old grants or seeded export audit';
      END IF;
      IF has_table_privilege(
          'tongxingzhe_runtime', 'app_data.app_users', 'SELECT'
        ) OR has_table_privilege(
          'tongxingzhe_runtime', 'app_data.external_identities', 'SELECT'
        ) OR has_table_privilege(
          'tongxingzhe_runtime', 'app_data.workspaces', 'SELECT'
        ) OR has_table_privilege(
          'tongxingzhe_runtime', 'app_data.projects', 'SELECT'
        ) OR has_table_privilege(
          'tongxingzhe_runtime', 'app_data.organization_memberships', 'SELECT'
        ) OR has_table_privilege(
          'tongxingzhe_runtime', 'app_data.project_memberships', 'SELECT'
        ) OR has_table_privilege(
          'tongxingzhe_runtime',
          'app_data.management_report_capability_grants', 'SELECT'
        ) OR has_table_privilege(
          'tongxingzhe_runtime',
          'app_private.management_report_snapshots', 'SELECT'
        ) OR has_table_privilege(
          'tongxingzhe_runtime',
          'app_private.management_report_release_v2_attempts', 'SELECT'
        ) OR has_table_privilege(
          'tongxingzhe_runtime',
          'app_private.management_report_snapshot_access_events', 'SELECT'
        ) OR has_table_privilege(
          'tongxingzhe_runtime',
          'app_private.management_report_snapshot_export_events', 'SELECT'
        ) THEN
        RAISE EXCEPTION '0052 runtime received direct identity or report data access';
      END IF;
    END
    \$empty\$;
  " >/dev/null
channel_export_after_upgrade="$(
  docker exec "${container_name}" pg_dump "${channel_export_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges \
    --exclude-table-data=app_private.management_report_snapshot_export_events \
    --restrict-key="${channel_export_dump_key}"
)"
channel_export_old_rows_after_upgrade="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${channel_export_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${channel_export_old_rows_sql}"
)"
if [[ "${channel_export_before_upgrade}" != "${channel_export_after_upgrade}" ]] \
  || [[ "${channel_export_old_rows_before}" != \
    "${channel_export_old_rows_after_upgrade}" ]]; then
  echo '0052 升级改写了旧 channel 数据或六行历史。' >&2
  exit 1
fi
channel_export_new_read="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${channel_export_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command='SET ROLE tongxingzhe_runtime' \
    --command="SELECT app_data.read_authorized_management_report_snapshot_v1(
      'https://upgrade-report-export.synthetic/auth/v1',
      '7cr-viewer',
      '00000000-0000-4000-8000-000000007c05',
      '${channel_export_snapshot_id}'::uuid
    )::text" \
    --command='RESET ROLE'
)"
channel_export_expected_read="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${channel_export_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="
      SELECT jsonb_build_object(
        'access_contract_id', 'authorized_management_report_snapshot_read_v1',
        'access_event_id', access_row.access_event_id,
        'requested_snapshot_id', snapshot.snapshot_id,
        'resolved_snapshot_id', snapshot.snapshot_id,
        'result_status', 'completed', 'reason_code', NULL,
        'protected_report', snapshot.protected_report
      )::text
      FROM app_private.management_report_snapshots AS snapshot
      JOIN app_private.management_report_snapshot_access_events AS access_row
        ON access_row.resolved_snapshot_id = snapshot.snapshot_id
      WHERE snapshot.snapshot_id = '${channel_export_snapshot_id}'
        AND access_row.access_event_id <> '${channel_export_old_read_id}'"
)"
if [[ -z "${channel_export_new_read}" ]] \
  || [[ "${channel_export_new_read}" != "${channel_export_expected_read}" ]]; then
  echo '0052 共享 resolver 未保留旧 view-only runtime 读取合同。' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${channel_export_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --command="
    INSERT INTO app_data.management_report_capability_grants (
      capability_grant_id, project_membership_id, capability_id, active_from_utc
    ) VALUES (
      '00000000-0000-4000-8000-000000007c13',
      '00000000-0000-4000-8000-000000007c09',
      'export_management_reports',
      transaction_timestamp() - interval '60 days'
    );
  " >/dev/null
channel_export_result="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${channel_export_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command='SET ROLE tongxingzhe_runtime' \
    --command="SELECT app_data.export_authorized_management_report_snapshot_v1(
      'https://upgrade-report-export.synthetic/auth/v1',
      '7cr-viewer',
      '00000000-0000-4000-8000-000000007c05',
      '${channel_export_snapshot_id}'::uuid
    )::text" \
    --command='RESET ROLE'
)"
channel_export_expected="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${channel_export_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="
      SELECT jsonb_build_object(
        'export_access_contract_id',
          'authorized_management_report_snapshot_export_v1',
        'export_event_id', event.export_event_id,
        'requested_snapshot_id', snapshot.snapshot_id,
        'resolved_snapshot_id', snapshot.snapshot_id,
        'result_status', 'completed', 'reason_code', NULL,
        'export_document', jsonb_build_object(
          'export_contract_id', 'management_report_snapshot_export_v1',
          'snapshot_id', snapshot.snapshot_id,
          'released_at_utc', to_char(
            snapshot.released_at_utc AT TIME ZONE 'UTC',
            'YYYY-MM-DD\"T\"HH24:MI:SS.MS\"Z\"'
          ),
          'report', snapshot.protected_report
        )
      )::text
      FROM app_private.management_report_snapshots AS snapshot
      JOIN app_private.management_report_snapshot_export_events AS event
        ON event.resolved_snapshot_id = snapshot.snapshot_id
      WHERE snapshot.snapshot_id = '${channel_export_snapshot_id}'"
)"
if [[ -z "${channel_export_result}" ]] \
  || [[ "${channel_export_result}" != "${channel_export_expected}" ]]; then
  echo '0052 runtime 未返回固定四键、旧 protected_report 的精确导出文档。' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${channel_export_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --command="
    DO \$verify\$
    DECLARE
      read_row app_private.management_report_snapshot_access_events%ROWTYPE;
      export_row app_private.management_report_snapshot_export_events%ROWTYPE;
    BEGIN
      SELECT * INTO STRICT read_row
      FROM app_private.management_report_snapshot_access_events
      WHERE access_event_id <> '${channel_export_old_read_id}';
      SELECT * INTO STRICT export_row
      FROM app_private.management_report_snapshot_export_events;
      IF (SELECT count(*)
          FROM app_private.management_report_snapshot_access_events) <> 2
        OR (SELECT count(*)
            FROM app_private.management_report_snapshot_export_events) <> 1
        OR (SELECT count(*)
            FROM app_data.management_report_capability_grants) <> 3
        OR (SELECT count(*)
            FROM app_data.management_report_capability_grants
            WHERE project_membership_id =
              '00000000-0000-4000-8000-000000007c09'
              AND capability_id IN (
                'view_anonymous_analytics', 'export_management_reports'
              )) <> 2
        OR read_row.capability_grant_id <>
          '00000000-0000-4000-8000-000000007c0b'
        OR read_row.capability_id <> 'view_anonymous_analytics'
        OR read_row.result_status <> 'completed'
        OR (SELECT count(*) FROM jsonb_object_keys(to_jsonb(export_row))) <> 16
        OR export_row.requested_by_app_user_id <>
          '00000000-0000-4000-8000-000000007c02'
        OR export_row.organization_workspace_id <>
          '00000000-0000-4000-8000-000000007c03'
        OR export_row.organization_membership_id <>
          '00000000-0000-4000-8000-000000007c07'
        OR export_row.project_membership_id <>
          '00000000-0000-4000-8000-000000007c09'
        OR export_row.view_capability_grant_id <>
          '00000000-0000-4000-8000-000000007c0b'
        OR export_row.export_capability_grant_id <>
          '00000000-0000-4000-8000-000000007c13'
        OR export_row.project_id <>
          '00000000-0000-4000-8000-000000007c05'
        OR export_row.requested_snapshot_id <> '${channel_export_snapshot_id}'
        OR export_row.resolved_snapshot_id IS DISTINCT FROM
          '${channel_export_snapshot_id}'::uuid
        OR export_row.export_access_contract_id <>
          'authorized_management_report_snapshot_export_v1'
        OR export_row.export_contract_id <>
          'management_report_snapshot_export_v1'
        OR export_row.export_version <> 1
        OR NOT isfinite(export_row.requested_at_utc)
        OR export_row.result_status <> 'completed'
        OR export_row.reason_code IS NOT NULL
        OR to_jsonb(export_row)::text ~*
          '\"(protected_report|export_document|cells|value_count|contributor|contact_id|reach_count|interest_level|raw_answer)\"[[:space:]]*:'
      THEN
        RAISE EXCEPTION '0052 dual-grant read/export audit contract drift';
      END IF;
    END
    \$verify\$;
  " >/dev/null
channel_export_old_rows_after="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${channel_export_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${channel_export_old_rows_sql}"
)"
channel_export_business_after="$(
  docker exec "${container_name}" pg_dump "${channel_export_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges \
    --exclude-table-data=app_data.management_report_capability_grants \
    --exclude-table-data=app_private.management_report_snapshot_access_events \
    --exclude-table-data=app_private.management_report_snapshot_export_events \
    --restrict-key="${channel_export_dump_key}"
)"
if [[ "${channel_export_old_rows_before}" != "${channel_export_old_rows_after}" ]] \
  || [[ "${channel_export_business_before}" != "${channel_export_business_after}" ]]; then
  echo '0052 导出改写了旧历史或预期 grant／audit 外的业务数据。' >&2
  exit 1
fi
channel_export_final_dump="$(
  docker exec "${container_name}" pg_dump "${channel_export_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges --restrict-key="${channel_export_dump_key}"
)"
channel_export_baseline_replay="$(
  docker exec --env DATABASE_URL="${channel_export_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/channel-export-baseline-migrations \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "$(printf '%s\n' "${channel_export_baseline_replay}" \
  | awk '/^已验证 .*（无需重复执行）$/ { count++ } END { print count+0 }')" \
    -ne 50 ]] \
  || [[ "${channel_export_baseline_replay}" == *'已执行 '* ]]; then
  echo '0001..0051 重放没有精确命中 50 个 checksum skip。' >&2
  printf '%s\n' "${channel_export_baseline_replay}" >&2
  exit 1
fi
channel_export_upgrade_replay="$(
  docker exec --env DATABASE_URL="${channel_export_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/channel-export-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${channel_export_upgrade_replay}" != \
  *'已验证 0052_management_report_snapshot_export（无需重复执行）'* ]] \
  || [[ "${channel_export_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0052 重放没有命中 checksum skip。' >&2
  printf '%s\n' "${channel_export_upgrade_replay}" >&2
  exit 1
fi
channel_export_replay_dump="$(
  docker exec "${container_name}" pg_dump "${channel_export_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges --restrict-key="${channel_export_dump_key}"
)"
if [[ "${channel_export_final_dump}" != "${channel_export_replay_dump}" ]]; then
  echo '0052 重放改写了最终业务或审计数据。' >&2
  exit 1
fi
echo '0051→0052 旧 channel 双授权导出、独立审计与 50+1 checksum 幂等：通过。'

echo '验证 0056→0057 旧 channel release UUID 精确回填到共享 claim ledger。'
docker exec "${container_name}" createdb -U postgres "${channel_claim_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/channel-claim-baseline-migrations \
      /tmp/channel-claim-upgrade-only && \
   cp /workspace/backend/database/migrations/00{01..49}_*.sql \
      /workspace/backend/database/migrations/00{51..56}_*.sql \
      /tmp/channel-claim-baseline-migrations/ && \
   test \"\$(find /tmp/channel-claim-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 55 && \
   cp /workspace/backend/database/migrations/0057_*.sql \
      /tmp/channel-claim-upgrade-only/"
docker exec --env DATABASE_URL="${channel_claim_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/channel-claim-baseline-migrations \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh >/dev/null
docker exec "${container_name}" psql \
  -U postgres -d "${channel_claim_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --command="
    DO \$baseline\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 55
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0056_management_current_city_report'
        OR to_regclass(
          'app_private.management_report_release_request_claims'
        ) IS NOT NULL
        OR to_regclass(
          'app_private.management_current_city_report_release_attempts'
        ) IS NOT NULL
      THEN
        RAISE EXCEPTION '0056 channel claim upgrade baseline drift';
      END IF;
    END
    \$baseline\$;
  " >/dev/null
docker exec --workdir /workspace "${container_name}" psql \
  -U postgres -d "${channel_claim_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --file /workspace/backend/database/fixtures/upgrade/0031_authorized_management_report_snapshot_read_live.sql \
  --file /workspace/backend/database/fixtures/upgrade/0056_management_channel_release_claims_live.sql \
  >/dev/null
channel_claim_old_rows_sql="
  SELECT jsonb_build_object(
    'count', count(*),
    'rows', jsonb_agg(
      jsonb_build_object('kind', kind, 'id', id, 'row', row_data)
      ORDER BY kind, id
    )
  )::text
  FROM (
    SELECT 'snapshot'::text AS kind, snapshot_id AS id,
      to_jsonb(snapshot.*) AS row_data
    FROM app_private.management_report_snapshots AS snapshot
    UNION ALL
    SELECT 'v1_attempt', release_request_id, to_jsonb(attempt.*)
    FROM app_private.management_report_release_attempts AS attempt
    UNION ALL
    SELECT 'v2_attempt', release_request_id, to_jsonb(attempt.*)
    FROM app_private.management_report_release_v2_attempts AS attempt
  ) AS old_rows
"
channel_claim_old_rows_before="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${channel_claim_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${channel_claim_old_rows_sql}"
)"
channel_claim_dump_key='5757575757575757575757575757575757575757575757575757575757575757'
channel_claim_business_before="$(
  docker exec "${container_name}" pg_dump "${channel_claim_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges \
    --exclude-table-data=app_private.management_report_release_request_claims \
    --exclude-table-data=app_private.management_current_city_report_release_attempts \
    --restrict-key="${channel_claim_dump_key}"
)"
docker exec --env DATABASE_URL="${channel_claim_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/channel-claim-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh >/dev/null
docker exec --workdir /workspace "${container_name}" psql \
  -U postgres -d "${channel_claim_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --file /workspace/backend/database/checks/verify_management_current_city_report_snapshot_lineage.sql \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres -d "${channel_claim_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --command="
    DO \$claim\$
    BEGIN
      IF (SELECT count(*) FROM app_private.management_report_release_request_claims) <> 2
        OR (SELECT count(*) FROM app_private.management_report_release_request_claims
            WHERE release_family_id = 'channel_management_report_snapshot_release') <> 2
        OR (SELECT count(*) FROM app_private.management_report_release_request_claims
            WHERE release_family_id = 'current_city_management_report_snapshot_release') <> 0
        OR EXISTS (
          SELECT release_request_id
          FROM app_private.management_report_release_request_claims
          EXCEPT
          SELECT release_request_id
          FROM (
            SELECT release_request_id
            FROM app_private.management_report_release_attempts
            UNION
            SELECT release_request_id
            FROM app_private.management_report_release_v2_attempts
          ) AS old_attempts
        )
        OR EXISTS (
          SELECT release_request_id
          FROM (
            SELECT release_request_id
            FROM app_private.management_report_release_attempts
            UNION
            SELECT release_request_id
            FROM app_private.management_report_release_v2_attempts
          ) AS old_attempts
          EXCEPT
          SELECT release_request_id
          FROM app_private.management_report_release_request_claims
        )
        OR NOT EXISTS (
          SELECT 1 FROM app_private.management_report_release_request_claims
          WHERE release_request_id = '00000000-0000-4000-8000-000000007c0c'
        )
        OR NOT EXISTS (
          SELECT 1 FROM app_private.management_report_release_request_claims
          WHERE release_request_id = '00000000-0000-4000-8000-000000007c57'
        )
      THEN
        RAISE EXCEPTION '0057 old channel request UUID backfill drift';
      END IF;
    END
    \$claim\$;
  " >/dev/null
channel_claim_old_rows_after="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${channel_claim_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${channel_claim_old_rows_sql}"
)"
channel_claim_business_after="$(
  docker exec "${container_name}" pg_dump "${channel_claim_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges \
    --exclude-table-data=app_private.management_report_release_request_claims \
    --exclude-table-data=app_private.management_current_city_report_release_attempts \
    --restrict-key="${channel_claim_dump_key}"
)"
if [[ "${channel_claim_old_rows_before}" != "${channel_claim_old_rows_after}" ]] \
  || [[ "${channel_claim_business_before}" != "${channel_claim_business_after}" ]]; then
  echo '0057 升级改写了旧四行 channel 历史或其他旧业务数据。' >&2
  exit 1
fi
channel_claim_final_dump="$(
  docker exec "${container_name}" pg_dump "${channel_claim_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges --restrict-key="${channel_claim_dump_key}"
)"
channel_claim_baseline_replay="$(
  docker exec --env DATABASE_URL="${channel_claim_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/channel-claim-baseline-migrations \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "$(printf '%s\n' "${channel_claim_baseline_replay}" \
  | awk '/^已验证 .*（无需重复执行）$/ { count++ } END { print count+0 }')" \
    -ne 55 ]] \
  || [[ "${channel_claim_baseline_replay}" == *'已执行 '* ]]; then
  echo '0001..0056 重放没有精确命中 55 个 checksum skip。' >&2
  printf '%s\n' "${channel_claim_baseline_replay}" >&2
  exit 1
fi
channel_claim_upgrade_replay="$(
  docker exec --env DATABASE_URL="${channel_claim_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/channel-claim-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${channel_claim_upgrade_replay}" != \
  *'已验证 0057_management_current_city_report_snapshot_lineage（无需重复执行）'* ]] \
  || [[ "${channel_claim_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0057 重放没有命中 checksum skip。' >&2
  printf '%s\n' "${channel_claim_upgrade_replay}" >&2
  exit 1
fi
channel_claim_replay_dump="$(
  docker exec "${container_name}" pg_dump "${channel_claim_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges --restrict-key="${channel_claim_dump_key}"
)"
if [[ "${channel_claim_final_dump}" != "${channel_claim_replay_dump}" ]]; then
  echo '0057 重放改写了旧历史或共享 claim ledger。' >&2
  exit 1
fi
echo '0056→0057 旧 channel 双 UUID 回填、旧数据不变与 55+1 checksum 幂等：通过。'

echo '验证 0034→0035 升级后旧 trusted-v2 channel 快照可由 runtime 目录读取。'
docker exec "${container_name}" createdb -U postgres \
  "${snapshot_directory_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/snapshot-directory-baseline-migrations \
      /tmp/snapshot-directory-upgrade-only && \
   cp /workspace/backend/database/migrations/00{01..34}_*.sql \
     /tmp/snapshot-directory-baseline-migrations/ && \
   test \"\$(find /tmp/snapshot-directory-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 34 && \
   cp /workspace/backend/database/migrations/0035_*.sql \
     /tmp/snapshot-directory-upgrade-only/ && \
   test \"\$(find /tmp/snapshot-directory-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${snapshot_directory_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/snapshot-directory-baseline-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres -d "${snapshot_directory_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$baseline\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 34
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0034_management_analysis_contexts'
        OR to_regclass(
          'app_private.management_report_snapshot_directory_access_events'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.validate_management_report_snapshot_directory_access_v1()'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.list_authorized_management_report_snapshots_v1(uuid,uuid)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_data.list_authorized_management_report_snapshots_v1(text,text,uuid)'
        ) IS NOT NULL
      THEN
        RAISE EXCEPTION '0034 snapshot directory upgrade baseline drift';
      END IF;
    END
    \$baseline\$;
  " \
  >/dev/null
docker exec --workdir /workspace "${container_name}" psql \
  -U postgres -d "${snapshot_directory_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --file /workspace/backend/database/fixtures/upgrade/0031_authorized_management_report_snapshot_read_live.sql \
  >/dev/null
docker exec --workdir /workspace "${container_name}" psql \
  -U postgres -d "${snapshot_directory_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --file /workspace/backend/database/fixtures/upgrade/0034_management_report_snapshot_directory_live.sql \
  >/dev/null
snapshot_directory_old_rows_sql="
  SELECT jsonb_build_object(
    'count', count(*),
    'rows', jsonb_agg(
      jsonb_build_object('kind', entity_kind, 'id', entity_id, 'row', entity_row)
      ORDER BY entity_kind, entity_id
    )
  )::text
  FROM (
    SELECT 'snapshot'::text AS entity_kind, snapshot_id AS entity_id,
      to_jsonb(snapshot.*) AS entity_row
    FROM app_private.management_report_snapshots AS snapshot
    UNION ALL
    SELECT 'v1_attempt', release_request_id, to_jsonb(attempt.*)
    FROM app_private.management_report_release_attempts AS attempt
    UNION ALL
    SELECT 'v2_attempt', release_request_id, to_jsonb(attempt.*)
    FROM app_private.management_report_release_v2_attempts AS attempt
    UNION ALL
    SELECT 'identity', external_identity_id, to_jsonb(identity_row.*)
    FROM app_data.external_identities AS identity_row
    WHERE external_identity_id =
      '00000000-0000-4000-8000-000000007c12'
    UNION ALL
    SELECT 'current_context', app_user_id, to_jsonb(context_row.*)
    FROM app_data.management_analysis_current_contexts AS context_row
    WHERE app_user_id = '00000000-0000-4000-8000-000000007c02'
  ) AS old_rows"
snapshot_directory_old_rows_before="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${snapshot_directory_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${snapshot_directory_old_rows_sql}"
)"
if [[ "${snapshot_directory_old_rows_before}" != *'"count": 5'* ]]; then
  echo '0034 旧 snapshot、v1/v2 attempt、identity、current context 未满五行。' >&2
  exit 1
fi
snapshot_directory_counts_sql="
  SELECT jsonb_build_object(
    'app_users', (SELECT count(*) FROM app_data.app_users),
    'workspaces', (SELECT count(*) FROM app_data.workspaces),
    'projects', (SELECT count(*) FROM app_data.projects),
    'organization_memberships',
      (SELECT count(*) FROM app_data.organization_memberships),
    'project_memberships',
      (SELECT count(*) FROM app_data.project_memberships),
    'capability_grants',
      (SELECT count(*) FROM app_data.management_report_capability_grants),
    'external_identities',
      (SELECT count(*) FROM app_data.external_identities),
    'contacts', (SELECT count(*) FROM app_data.contacts),
    'snapshots',
      (SELECT count(*) FROM app_private.management_report_snapshots),
    'v1_attempts',
      (SELECT count(*) FROM app_private.management_report_release_attempts),
    'v2_attempts',
      (SELECT count(*) FROM app_private.management_report_release_v2_attempts),
    'current_contexts',
      (SELECT count(*) FROM app_data.management_analysis_current_contexts)
  )::text"
snapshot_directory_counts_before="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${snapshot_directory_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${snapshot_directory_counts_sql}"
)"
snapshot_directory_dump_key='3435343534353435343534353435343534353435343534353435343534353435'
snapshot_directory_business_before="$(
  docker exec "${container_name}" pg_dump "${snapshot_directory_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges \
    --exclude-table-data=app_private.management_report_snapshot_directory_access_events \
    --restrict-key="${snapshot_directory_dump_key}"
)"
docker exec \
  --env DATABASE_URL="${snapshot_directory_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/snapshot-directory-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
docker exec --workdir /workspace "${container_name}" psql \
  -U postgres -d "${snapshot_directory_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --file /workspace/backend/database/checks/verify_management_report_snapshot_directory.sql \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres -d "${snapshot_directory_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$acl\$
    BEGIN
      IF (SELECT count(*) FROM
          app_private.management_report_snapshot_directory_access_events) <> 0
        OR has_table_privilege(
          'tongxingzhe_runtime', 'app_data.app_users', 'SELECT'
        ) OR has_table_privilege(
          'tongxingzhe_runtime', 'app_data.external_identities', 'SELECT'
        ) OR has_table_privilege(
          'tongxingzhe_runtime', 'app_data.workspaces', 'SELECT'
        ) OR has_table_privilege(
          'tongxingzhe_runtime', 'app_data.projects', 'SELECT'
        ) OR has_table_privilege(
          'tongxingzhe_runtime', 'app_data.organization_memberships', 'SELECT'
        ) OR has_table_privilege(
          'tongxingzhe_runtime', 'app_data.project_memberships', 'SELECT'
        ) OR has_table_privilege(
          'tongxingzhe_runtime',
          'app_data.management_report_capability_grants', 'SELECT'
        ) OR has_table_privilege(
          'tongxingzhe_runtime',
          'app_data.management_analysis_current_contexts', 'SELECT'
        ) THEN
        RAISE EXCEPTION '0035 directory initial audit or runtime ACL drift';
      END IF;
    END
    \$acl\$;
  " \
  >/dev/null
snapshot_directory_business_after_migration="$(
  docker exec "${container_name}" pg_dump "${snapshot_directory_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges \
    --exclude-table-data=app_private.management_report_snapshot_directory_access_events \
    --restrict-key="${snapshot_directory_dump_key}"
)"
if [[ "${snapshot_directory_business_before}" != \
  "${snapshot_directory_business_after_migration}" ]]; then
  echo '0035 migration 改写了旧 channel 业务数据。' >&2
  exit 1
fi
snapshot_directory_result="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${snapshot_directory_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command='SET ROLE tongxingzhe_runtime' \
    --command="SELECT app_data.list_authorized_management_report_snapshots_v1(
      'https://upgrade-directory.synthetic/auth/v1',
      '7cm-viewer',
      '00000000-0000-4000-8000-000000007c05'
    )::text" \
    --command='RESET ROLE'
)"
snapshot_directory_expected="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${snapshot_directory_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="
      SELECT jsonb_build_object(
        'access_contract_id',
          'authorized_management_report_snapshot_directory_v1',
        'access_event_id', audit.access_event_id,
        'project_id', snapshot.project_id,
        'snapshots', jsonb_build_array(jsonb_build_object(
          'snapshot_id', snapshot.snapshot_id,
          'report_id', snapshot.report_id,
          'report_version', snapshot.report_version,
          'reporting_time_zone', snapshot.reporting_time_zone,
          'data_cutoff_utc', to_char(
            snapshot.data_cutoff_utc AT TIME ZONE 'UTC',
            'YYYY-MM-DD\"T\"HH24:MI:SS.MS\"Z\"'
          ),
          'released_at_utc', to_char(
            snapshot.released_at_utc AT TIME ZONE 'UTC',
            'YYYY-MM-DD\"T\"HH24:MI:SS.MS\"Z\"'
          )
        ))
      )::text
      FROM app_private.management_report_snapshots AS snapshot
      JOIN app_private.management_report_release_v2_attempts AS attempt
        ON attempt.released_snapshot_id = snapshot.snapshot_id
      CROSS JOIN
        app_private.management_report_snapshot_directory_access_events AS audit
      WHERE attempt.release_request_id =
        '00000000-0000-4000-8000-000000007c0c'
        AND attempt.result_status = 'approved_baseline'"
)"
if [[ -z "${snapshot_directory_result}" ]] \
  || [[ "${snapshot_directory_result}" != "${snapshot_directory_expected}" ]]; then
  echo '0035 runtime directory 未返回旧 snapshot 的精确四字段响应和六字段目录项。' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${snapshot_directory_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$audit\$
    DECLARE
      audit app_private.management_report_snapshot_directory_access_events%ROWTYPE;
      context_row app_data.management_analysis_current_contexts%ROWTYPE;
    BEGIN
      IF (SELECT count(*) FROM
          app_private.management_report_snapshot_directory_access_events) <> 1
        OR (SELECT array_agg(column_name::text ORDER BY ordinal_position)
            FROM information_schema.columns
            WHERE table_schema = 'app_private'
              AND table_name =
                'management_report_snapshot_directory_access_events')
          IS DISTINCT FROM ARRAY[
            'access_event_id', 'requested_by_app_user_id',
            'organization_workspace_id', 'organization_membership_id',
            'project_membership_id', 'capability_grant_id', 'capability_id',
            'authorization_reference_at_utc', 'project_id', 'accessed_at_utc',
            'result_status', 'returned_snapshot_count'
          ]::text[]
      THEN
        RAISE EXCEPTION '0035 directory audit cardinality or value-free columns drift';
      END IF;
      SELECT * INTO STRICT audit
      FROM app_private.management_report_snapshot_directory_access_events;
      SELECT * INTO STRICT context_row
      FROM app_data.management_analysis_current_contexts
      WHERE app_user_id = '00000000-0000-4000-8000-000000007c02';
      IF audit.requested_by_app_user_id <> context_row.app_user_id
        OR audit.organization_workspace_id <>
          context_row.organization_workspace_id
        OR audit.organization_membership_id <>
          context_row.organization_membership_id
        OR audit.project_membership_id <> context_row.project_membership_id
        OR audit.capability_grant_id <> context_row.capability_grant_id
        OR audit.capability_id <> 'view_anonymous_analytics'
        OR audit.project_id <> context_row.project_id
        OR audit.authorization_reference_at_utc <> audit.accessed_at_utc
        OR audit.accessed_at_utc < context_row.selected_at_utc
        OR audit.result_status <> 'completed'
        OR audit.returned_snapshot_count <> 1
      THEN
        RAISE EXCEPTION '0035 directory audit authorization drift';
      END IF;
    END
    \$audit\$;
  " \
  >/dev/null
snapshot_directory_old_rows_after="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${snapshot_directory_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${snapshot_directory_old_rows_sql}"
)"
snapshot_directory_counts_after="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${snapshot_directory_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${snapshot_directory_counts_sql}"
)"
snapshot_directory_business_after_access="$(
  docker exec "${container_name}" pg_dump "${snapshot_directory_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges \
    --exclude-table-data=app_private.management_report_snapshot_directory_access_events \
    --restrict-key="${snapshot_directory_dump_key}"
)"
if [[ "${snapshot_directory_old_rows_before}" != \
  "${snapshot_directory_old_rows_after}" ]]; then
  echo '0035 directory read 改写了旧五行。' >&2
  exit 1
fi
if [[ "${snapshot_directory_counts_before}" != \
  "${snapshot_directory_counts_after}" ]]; then
  echo '0035 directory read 改写了旧表行数。' >&2
  exit 1
fi
if [[ "${snapshot_directory_business_before}" != \
  "${snapshot_directory_business_after_access}" ]]; then
  echo '0035 directory read 改写了审计之外的业务数据。' >&2
  exit 1
fi
snapshot_directory_after_access="$(
  docker exec "${container_name}" pg_dump "${snapshot_directory_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges \
    --restrict-key="${snapshot_directory_dump_key}"
)"
snapshot_directory_baseline_replay="$(
  docker exec \
    --env DATABASE_URL="${snapshot_directory_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/snapshot-directory-baseline-migrations \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "$(printf '%s\n' "${snapshot_directory_baseline_replay}" \
  | awk '/^已验证 .*（无需重复执行）$/ { count++ } END { print count+0 }')" \
    -ne 34 ]] \
  || [[ "${snapshot_directory_baseline_replay}" == *'已执行 '* ]]; then
  echo '0001..0034 重复 migrations 没有全部命中 checksum skip。' >&2
  printf '%s\n' "${snapshot_directory_baseline_replay}" >&2
  exit 1
fi
printf '%s\n' "${snapshot_directory_baseline_replay}"
snapshot_directory_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${snapshot_directory_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/snapshot-directory-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${snapshot_directory_upgrade_replay}" != \
  *'已验证 0035_management_report_snapshot_directory（无需重复执行）'* ]] \
  || [[ "${snapshot_directory_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0035 重复 migration 没有命中 checksum skip。' >&2
  printf '%s\n' "${snapshot_directory_upgrade_replay}" >&2
  exit 1
fi
printf '%s\n' "${snapshot_directory_upgrade_replay}"
snapshot_directory_after_replay="$(
  docker exec "${container_name}" pg_dump "${snapshot_directory_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges \
    --restrict-key="${snapshot_directory_dump_key}"
)"
if [[ "${snapshot_directory_after_access}" != \
  "${snapshot_directory_after_replay}" ]]; then
  echo '重复 0035 migration 改写了目录业务或审计数据。' >&2
  exit 1
fi
echo '0034→0035 旧 channel runtime 目录、单条 value-free 审计与 checksum 幂等：通过。'

echo '验证 0035→0036 升级后旧 trusted-v2 channel 发布可经 runtime 精确重放。'
docker exec "${container_name}" createdb -U postgres \
  "${runtime_release_replay_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/runtime-release-replay-baseline-migrations \
      /tmp/runtime-release-replay-upgrade-only && \
   cp /workspace/backend/database/migrations/00{01..35}_*.sql \
     /tmp/runtime-release-replay-baseline-migrations/ && \
   test \"\$(find /tmp/runtime-release-replay-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 35 && \
   cp /workspace/backend/database/migrations/0036_*.sql \
     /tmp/runtime-release-replay-upgrade-only/ && \
   test \"\$(find /tmp/runtime-release-replay-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec --env DATABASE_URL="${runtime_release_replay_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/runtime-release-replay-baseline-migrations \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh >/dev/null
docker exec "${container_name}" psql \
  -U postgres -d "${runtime_release_replay_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$baseline\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 35
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0035_management_report_snapshot_directory'
        OR to_regprocedure(
          'app_data.release_management_report_snapshot_v1(text,text,uuid,uuid)'
        ) IS NOT NULL
      THEN
        RAISE EXCEPTION '0035 runtime release replay baseline drift';
      END IF;
    END
    \$baseline\$;
  " >/dev/null
docker exec --workdir /workspace "${container_name}" psql \
  -U postgres -d "${runtime_release_replay_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --file /workspace/backend/database/fixtures/upgrade/0031_authorized_management_report_snapshot_read_live.sql \
  >/dev/null
docker exec --workdir /workspace "${container_name}" psql \
  -U postgres -d "${runtime_release_replay_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --file /workspace/backend/database/fixtures/upgrade/0035_runtime_trusted_management_report_release_replay_live.sql \
  >/dev/null
runtime_release_old_rows_sql="
  SELECT jsonb_build_object(
    'count', count(*),
    'rows', jsonb_agg(
      jsonb_build_object('kind', entity_kind, 'id', entity_id, 'row', entity_row)
      ORDER BY entity_kind, entity_id
    )
  )::text
  FROM (
    SELECT 'snapshot'::text AS entity_kind, snapshot_id AS entity_id,
      to_jsonb(snapshot.*) AS entity_row
    FROM app_private.management_report_snapshots AS snapshot
    UNION ALL
    SELECT 'v1_attempt', release_request_id, to_jsonb(attempt.*)
    FROM app_private.management_report_release_attempts AS attempt
    UNION ALL
    SELECT 'v2_attempt', release_request_id, to_jsonb(attempt.*)
    FROM app_private.management_report_release_v2_attempts AS attempt
    UNION ALL
    SELECT 'identity', external_identity_id, to_jsonb(identity_row.*)
    FROM app_data.external_identities AS identity_row
    WHERE external_identity_id = '00000000-0000-4000-8000-000000007c13'
  ) AS old_rows"
runtime_release_old_rows_before="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${runtime_release_replay_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${runtime_release_old_rows_sql}"
)"
if [[ "${runtime_release_old_rows_before}" != *'"count": 4'* ]]; then
  echo '0035 旧 snapshot、v1/v2 attempt 与 publisher identity 未满四行。' >&2
  exit 1
fi
runtime_release_receipt_before="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${runtime_release_replay_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="
      SELECT result_document::text
      FROM app_private.management_report_release_v2_attempts
      WHERE release_request_id =
        '00000000-0000-4000-8000-000000007c0c'"
)"
if [[ -z "${runtime_release_receipt_before}" ]]; then
  echo '0035 旧 14 字段 receipt 缺席。' >&2
  exit 1
fi
runtime_release_counts_sql="
  SELECT jsonb_build_object(
    'app_users', (SELECT count(*) FROM app_data.app_users),
    'workspaces', (SELECT count(*) FROM app_data.workspaces),
    'projects', (SELECT count(*) FROM app_data.projects),
    'external_identities', (SELECT count(*) FROM app_data.external_identities),
    'snapshots',
      (SELECT count(*) FROM app_private.management_report_snapshots),
    'v1_attempts',
      (SELECT count(*) FROM app_private.management_report_release_attempts),
    'v2_attempts',
      (SELECT count(*) FROM app_private.management_report_release_v2_attempts)
  )::text"
runtime_release_counts_before="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${runtime_release_replay_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${runtime_release_counts_sql}"
)"
runtime_release_dump_key='3636363636363636363636363636363636363636363636363636363636363636'
runtime_release_dump_before="$(
  docker exec "${container_name}" pg_dump "${runtime_release_replay_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges --restrict-key="${runtime_release_dump_key}"
)"
docker exec --env DATABASE_URL="${runtime_release_replay_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/runtime-release-replay-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${runtime_release_replay_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$acl\$
    DECLARE bridge pg_catalog.pg_proc%ROWTYPE;
    BEGIN
      SELECT * INTO STRICT bridge FROM pg_catalog.pg_proc
      WHERE oid =
        'app_data.release_management_report_snapshot_v1(text,text,uuid,uuid)'
          ::regprocedure;
      IF bridge.prosecdef IS NOT TRUE
        OR bridge.provolatile <> 'v'
        OR bridge.proconfig IS DISTINCT FROM
          ARRAY['search_path=pg_catalog']::text[]
        OR has_function_privilege(
          'public',
          'app_data.release_management_report_snapshot_v1(text,text,uuid,uuid)',
          'EXECUTE')
        OR NOT has_function_privilege(
          'tongxingzhe_runtime',
          'app_data.release_management_report_snapshot_v1(text,text,uuid,uuid)',
          'EXECUTE')
        OR has_schema_privilege('tongxingzhe_runtime', 'app_private', 'USAGE')
        OR has_function_privilege(
          'tongxingzhe_runtime',
          'app_private.release_management_report_snapshot_v2(uuid,uuid,uuid,text,integer)',
          'EXECUTE')
        OR has_table_privilege(
          'tongxingzhe_runtime', 'app_data.app_users', 'SELECT')
        OR has_table_privilege(
          'tongxingzhe_runtime', 'app_data.external_identities', 'SELECT')
        OR has_table_privilege(
          'tongxingzhe_runtime', 'app_data.workspaces', 'SELECT')
        OR has_table_privilege(
          'tongxingzhe_runtime', 'app_data.projects', 'SELECT')
        OR has_table_privilege(
          'tongxingzhe_runtime', 'app_data.organization_memberships', 'SELECT')
        OR has_table_privilege(
          'tongxingzhe_runtime', 'app_data.project_memberships', 'SELECT')
        OR has_table_privilege(
          'tongxingzhe_runtime',
          'app_data.management_report_capability_grants', 'SELECT')
        OR has_table_privilege(
          'tongxingzhe_runtime',
          'app_private.management_report_release_attempts', 'SELECT')
        OR has_table_privilege(
          'tongxingzhe_runtime',
          'app_private.management_report_release_v2_attempts', 'SELECT')
        OR has_table_privilege(
          'tongxingzhe_runtime',
          'app_private.management_report_snapshots', 'SELECT')
        OR has_table_privilege(
          'tongxingzhe_runtime', 'app_data.contacts', 'SELECT')
      THEN
        RAISE EXCEPTION '0036 runtime release bridge or ACL drift';
      END IF;
    END
    \$acl\$;
  " >/dev/null
runtime_release_dump_after_migration="$(
  docker exec "${container_name}" pg_dump "${runtime_release_replay_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges --restrict-key="${runtime_release_dump_key}"
)"
if [[ "${runtime_release_dump_before}" != \
  "${runtime_release_dump_after_migration}" ]]; then
  echo '0036 migration 改写了旧 channel 业务数据。' >&2
  exit 1
fi
runtime_release_replayed="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${runtime_release_replay_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command='SET ROLE tongxingzhe_runtime' \
    --command="SELECT app_data.release_management_report_snapshot_v1(
      'https://upgrade-release.synthetic/auth/v1',
      '7cn-publisher',
      '00000000-0000-4000-8000-000000007c0c',
      '00000000-0000-4000-8000-000000007c05'
    )::text" \
    --command='RESET ROLE'
)"
if [[ "${runtime_release_replayed}" != "${runtime_release_receipt_before}" ]] \
  || [[ "${runtime_release_replayed}" == *'protected_report'* ]] \
  || [[ "${runtime_release_replayed}" == *'"cells"'* ]] \
  || [[ "${runtime_release_replayed}" == *'"contact"'* ]] \
  || [[ "${runtime_release_replayed}" == *'"contributor"'* ]]; then
  echo '0036 runtime 未精确重放旧 14 字段 value-free receipt。' >&2
  exit 1
fi
if runtime_release_near_identity_error="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${runtime_release_replay_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --set=VERBOSITY=verbose \
    --command='SET ROLE tongxingzhe_runtime' \
    --command="SELECT app_data.release_management_report_snapshot_v1(
      'https://upgrade-release.synthetic/auth/v1',
      ' 7cn-publisher ',
      '00000000-0000-4000-8000-000000007c0c',
      '00000000-0000-4000-8000-000000007c05'
    )" 2>&1
)"; then
  echo '0036 runtime 接受了不精确匹配的 publisher subject。' >&2
  exit 1
fi
if [[ "${runtime_release_near_identity_error}" != \
  *'42501: management report release access forbidden'* ]]; then
  echo '0036 近似身份失败原因不是精确 identity 拒绝。' >&2
  printf '%s\n' "${runtime_release_near_identity_error}" >&2
  exit 1
fi
runtime_release_old_rows_after="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${runtime_release_replay_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${runtime_release_old_rows_sql}"
)"
runtime_release_counts_after="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${runtime_release_replay_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${runtime_release_counts_sql}"
)"
runtime_release_dump_after_replay="$(
  docker exec "${container_name}" pg_dump "${runtime_release_replay_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges --restrict-key="${runtime_release_dump_key}"
)"
if [[ "${runtime_release_old_rows_before}" != \
  "${runtime_release_old_rows_after}" ]] \
  || [[ "${runtime_release_counts_before}" != \
  "${runtime_release_counts_after}" ]] \
  || [[ "${runtime_release_dump_before}" != \
  "${runtime_release_dump_after_replay}" ]]; then
  echo '0036 runtime 重放或近似身份拒绝改写了旧历史、行数或业务 dump。' >&2
  exit 1
fi
runtime_release_baseline_replay="$(
  docker exec --env DATABASE_URL="${runtime_release_replay_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/runtime-release-replay-baseline-migrations \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "$(printf '%s\n' "${runtime_release_baseline_replay}" \
  | awk '/^已验证 .*（无需重复执行）$/ { count++ } END { print count+0 }')" \
    -ne 35 ]] \
  || [[ "${runtime_release_baseline_replay}" == *'已执行 '* ]]; then
  echo '0001..0035 重复 migrations 没有全部命中 checksum skip。' >&2
  printf '%s\n' "${runtime_release_baseline_replay}" >&2
  exit 1
fi
printf '%s\n' "${runtime_release_baseline_replay}"
runtime_release_upgrade_replay="$(
  docker exec --env DATABASE_URL="${runtime_release_replay_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/runtime-release-replay-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${runtime_release_upgrade_replay}" != \
  *'已验证 0036_runtime_trusted_management_report_release（无需重复执行）'* ]] \
  || [[ "${runtime_release_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0036 重复 migration 没有命中 checksum skip。' >&2
  printf '%s\n' "${runtime_release_upgrade_replay}" >&2
  exit 1
fi
printf '%s\n' "${runtime_release_upgrade_replay}"
runtime_release_dump_after_checksum="$(
  docker exec "${container_name}" pg_dump "${runtime_release_replay_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges --restrict-key="${runtime_release_dump_key}"
)"
if [[ "${runtime_release_dump_before}" != \
  "${runtime_release_dump_after_checksum}" ]]; then
  echo '重复 0036 migration 改写了旧 channel 发布数据。' >&2
  exit 1
fi
echo '0035→0036 旧 channel runtime 精确重放、业务不变与 checksum 幂等：通过。'

echo '验证 0040→0041 升级后旧个人接触可汇总兴趣序数。'
docker exec "${container_name}" createdb -U postgres \
  "${interest_ordinal_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/interest-ordinal-baseline-migrations \
      /tmp/interest-ordinal-upgrade-only && \
   cp /workspace/backend/database/migrations/00{01..40}_*.sql \
     /tmp/interest-ordinal-baseline-migrations/ && \
   test \"\$(find /tmp/interest-ordinal-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 40 && \
   cp /workspace/backend/database/migrations/0041_*.sql \
     /tmp/interest-ordinal-upgrade-only/ && \
   test \"\$(find /tmp/interest-ordinal-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec --env DATABASE_URL="${interest_ordinal_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/interest-ordinal-baseline-migrations \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh >/dev/null
docker exec "${container_name}" psql \
  -U postgres -d "${interest_ordinal_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$baseline\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 40
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0040_canonical_region_resolution_provenance'
        OR to_regprocedure(
          'app_data.read_personal_interest_ordinal_summary(uuid,uuid,uuid,timestamptz,timestamptz)'
        ) IS NOT NULL
      THEN
        RAISE EXCEPTION '0040 personal interest baseline drift';
      END IF;
    END
    \$baseline\$;
  " >/dev/null
docker exec --workdir /workspace "${container_name}" psql \
  -U postgres -d "${interest_ordinal_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --file /workspace/backend/database/fixtures/upgrade/0040_personal_interest_ordinal_summary_live.sql \
  >/dev/null
interest_ordinal_history_sql="
  SELECT jsonb_build_object(
    'count', count(*),
    'rows', jsonb_agg(jsonb_build_object(
      'kind', kind, 'id', entity_id, 'row', entity_row
    ) ORDER BY kind, entity_id)
  )::text
  FROM (
    SELECT 'contact'::text AS kind, contact_id AS entity_id,
      to_jsonb(contact_row.*) AS entity_row
    FROM app_data.contacts AS contact_row
    WHERE contact_id LIKE '7co-metric-contact-%'
    UNION ALL
    SELECT 'revision', contact_id || ':' || revision_number,
      to_jsonb(revision_row.*)
    FROM app_data.contact_revisions AS revision_row
    WHERE contact_id LIKE '7co-metric-contact-%'
    UNION ALL
    SELECT 'provenance', source_id::text, to_jsonb(provenance_row.*)
    FROM app_data.contact_location_provenance AS provenance_row
    WHERE contact_id LIKE '7co-metric-contact-%'
    UNION ALL
    SELECT 'command', command_id, to_jsonb(command_row.*)
    FROM app_data.processed_commands AS command_row
    WHERE command_id LIKE '7co-command-metric-contact-%'
  ) AS old_rows"
interest_ordinal_history_before="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${interest_ordinal_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${interest_ordinal_history_sql}"
)"
if [[ "${interest_ordinal_history_before}" != *'"count": 28'* ]]; then
  echo '0040 旧 contact、revision、provenance、command 未各满七行。' >&2
  exit 1
fi
interest_ordinal_counts_sql="
  SELECT jsonb_build_object(
    'contacts', (SELECT count(*) FROM app_data.contacts),
    'revisions', (SELECT count(*) FROM app_data.contact_revisions),
    'provenance', (SELECT count(*) FROM app_data.contact_location_provenance),
    'commands', (SELECT count(*) FROM app_data.processed_commands)
  )::text"
interest_ordinal_counts_before="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${interest_ordinal_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${interest_ordinal_counts_sql}"
)"
interest_ordinal_dump_key='4141414141414141414141414141414141414141414141414141414141414141'
interest_ordinal_dump_before="$(
  docker exec "${container_name}" pg_dump "${interest_ordinal_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges --restrict-key="${interest_ordinal_dump_key}"
)"
docker exec --env DATABASE_URL="${interest_ordinal_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/interest-ordinal-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${interest_ordinal_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --file /workspace/backend/database/checks/verify_personal_interest_ordinal_summary.sql \
  >/dev/null
interest_ordinal_dump_after_migration="$(
  docker exec "${container_name}" pg_dump "${interest_ordinal_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges --restrict-key="${interest_ordinal_dump_key}"
)"
if [[ "${interest_ordinal_dump_before}" != \
  "${interest_ordinal_dump_after_migration}" ]]; then
  echo '0041 migration 改写了旧个人接触业务数据。' >&2
  exit 1
fi
IFS='|' read -r interest_ordinal_user_id interest_ordinal_workspace_id \
  interest_ordinal_project_id <<< "$(
  docker exec "${container_name}" psql \
    -U postgres -d "${interest_ordinal_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="
      SELECT identity_row.app_user_id || '|' || workspace_row.workspace_id ||
        '|' || project_row.project_id
      FROM app_data.external_identities AS identity_row
      JOIN app_data.app_users AS app_user
        ON app_user.app_user_id = identity_row.app_user_id
       AND app_user.status = 'active'
      JOIN app_data.workspaces AS workspace_row
        ON workspace_row.personal_owner_app_user_id = identity_row.app_user_id
       AND workspace_row.workspace_kind = 'personal'
       AND workspace_row.deleted_at IS NULL
      JOIN app_data.projects AS project_row
        ON project_row.workspace_id = workspace_row.workspace_id
       AND project_row.is_personal_default
       AND project_row.status = 'active'
      WHERE identity_row.issuer =
          'https://synthetic-interest-upgrade.example/auth/v1'
        AND identity_row.subject = '7co-primary'"
)"
if [[ -z "${interest_ordinal_project_id}" ]]; then
  echo '0040 primary default 个人项目上下文缺席。' >&2
  exit 1
fi
interest_ordinal_odd="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${interest_ordinal_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command='SET ROLE tongxingzhe_runtime' \
    --command="SELECT concat_ws(',', contact_session_count,
      interest_0_count, interest_1_count, interest_2_count,
      interest_3_count, interest_4_count, median_level)
      FROM app_data.read_personal_interest_ordinal_summary(
        '${interest_ordinal_user_id}', '${interest_ordinal_workspace_id}',
        '${interest_ordinal_project_id}',
        '2030-01-08T00:00:00Z', '2030-01-15T00:00:00Z')"
)"
interest_ordinal_even="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${interest_ordinal_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command='SET ROLE tongxingzhe_runtime' \
    --command="SELECT concat_ws(',', contact_session_count,
      interest_0_count, interest_1_count, interest_2_count,
      interest_3_count, interest_4_count, median_level)
      FROM app_data.read_personal_interest_ordinal_summary(
        '${interest_ordinal_user_id}', '${interest_ordinal_workspace_id}',
        '${interest_ordinal_project_id}',
        '2030-01-09T00:00:00Z', '2030-01-13T00:00:00Z')"
)"
if [[ "${interest_ordinal_odd}" != '3,1,0,0,1,1,3' ]] \
  || [[ "${interest_ordinal_even}" != '2,1,0,0,1,0,0' ]]; then
  echo '0041 runtime 旧个人接触的 UTC 半开区间或下中位结果错误。' >&2
  exit 1
fi
interest_ordinal_history_after="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${interest_ordinal_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${interest_ordinal_history_sql}"
)"
interest_ordinal_counts_after="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${interest_ordinal_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${interest_ordinal_counts_sql}"
)"
interest_ordinal_dump_after_read="$(
  docker exec "${container_name}" pg_dump "${interest_ordinal_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges --restrict-key="${interest_ordinal_dump_key}"
)"
if [[ "${interest_ordinal_history_before}" != \
  "${interest_ordinal_history_after}" ]] \
  || [[ "${interest_ordinal_counts_before}" != \
  "${interest_ordinal_counts_after}" ]] \
  || [[ "${interest_ordinal_dump_before}" != \
  "${interest_ordinal_dump_after_read}" ]]; then
  echo '0041 runtime 读取改写了旧接触历史、行数或完整业务 dump。' >&2
  exit 1
fi
interest_ordinal_baseline_replay="$(
  docker exec --env DATABASE_URL="${interest_ordinal_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/interest-ordinal-baseline-migrations \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "$(printf '%s\n' "${interest_ordinal_baseline_replay}" \
  | awk '/^已验证 .*（无需重复执行）$/ { count++ } END { print count+0 }')" \
    -ne 40 ]] \
  || [[ "${interest_ordinal_baseline_replay}" == *'已执行 '* ]]; then
  echo '0001..0040 重复 migrations 没有全部命中 checksum skip。' >&2
  printf '%s\n' "${interest_ordinal_baseline_replay}" >&2
  exit 1
fi
interest_ordinal_upgrade_replay="$(
  docker exec --env DATABASE_URL="${interest_ordinal_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/interest-ordinal-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${interest_ordinal_upgrade_replay}" != \
  *'已验证 0041_personal_interest_ordinal_summary（无需重复执行）'* ]] \
  || [[ "${interest_ordinal_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0041 重复 migration 没有命中 checksum skip。' >&2
  printf '%s\n' "${interest_ordinal_upgrade_replay}" >&2
  exit 1
fi
interest_ordinal_dump_after_checksum="$(
  docker exec "${container_name}" pg_dump "${interest_ordinal_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges --restrict-key="${interest_ordinal_dump_key}"
)"
if [[ "${interest_ordinal_dump_before}" != \
  "${interest_ordinal_dump_after_checksum}" ]]; then
  echo '重复 0041 migration 改写了旧个人接触业务数据。' >&2
  exit 1
fi
echo '0040→0041 旧个人接触序数汇总、历史不变与 checksum 幂等：通过。'

echo '验证 0043→0044 旧 contact-target links 可汇总个人对象反应。'
docker exec "${container_name}" createdb -U postgres \
  "${target_response_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/target-response-baseline-migrations \
      /tmp/target-response-upgrade-only && \
   cp /workspace/backend/database/migrations/00{01..43}_*.sql \
     /tmp/target-response-baseline-migrations/ && \
   test \"\$(find /tmp/target-response-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 43 && \
   cp /workspace/backend/database/migrations/0044_*.sql \
     /tmp/target-response-upgrade-only/ && \
   test \"\$(find /tmp/target-response-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec --env DATABASE_URL="${target_response_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/target-response-baseline-migrations \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh >/dev/null
docker exec "${container_name}" psql \
  -U postgres -d "${target_response_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$baseline\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 43
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0043_personal_interest_subset_ratios'
        OR to_regprocedure(
          'app_data.read_personal_target_response_distribution(uuid,uuid,uuid,timestamptz,timestamptz)'
        ) IS NOT NULL
      THEN
        RAISE EXCEPTION '0043 target response baseline drift';
      END IF;
    END
    \$baseline\$;
  " >/dev/null
docker exec --workdir /workspace "${container_name}" psql \
  -U postgres -d "${target_response_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --file /workspace/backend/database/fixtures/upgrade/0043_personal_target_response_distribution_live.sql \
  >/dev/null
target_response_history_sql="
  SELECT jsonb_build_object(
    'count', count(*),
    'rows', jsonb_agg(jsonb_build_object(
      'kind', kind, 'id', entity_id, 'row', entity_row
    ) ORDER BY kind, entity_id)
  )::text
  FROM (
    SELECT 'contact'::text AS kind, contact_id AS entity_id,
      to_jsonb(contact_row.*) AS entity_row
    FROM app_data.contacts AS contact_row
    WHERE contact_id = '7cp-contact'
    UNION ALL
    SELECT 'revision', contact_id || ':' || revision_number,
      to_jsonb(revision_row.*)
    FROM app_data.contact_revisions AS revision_row
    WHERE contact_id = '7cp-contact'
    UNION ALL
    SELECT 'link', contact_id || ':' || revision_number || ':' ||
      promotion_target_id, to_jsonb(link_row.*)
    FROM app_data.contact_target_links AS link_row
    WHERE contact_id = '7cp-contact'
    UNION ALL
    SELECT 'target', promotion_target_id::text, to_jsonb(target_row.*)
    FROM app_data.promotion_targets AS target_row
    WHERE promotion_target_id IN (
      SELECT promotion_target_id FROM app_data.contact_target_links
      WHERE contact_id = '7cp-contact'
    )
    UNION ALL
    SELECT 'retention', event_id::text, to_jsonb(event_row.*)
    FROM app_data.promotion_target_retention_events AS event_row
    WHERE mutation_id = '7cp-target-four-anonymize'
  ) AS old_rows"
target_response_history_before="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${target_response_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${target_response_history_sql}"
)"
if [[ "${target_response_history_before}" != *'"count": 9'* ]]; then
  echo '0043 旧 contact、revision、三条 link、三个 target、retention 未齐。' >&2
  exit 1
fi
target_response_counts_sql="
  SELECT jsonb_build_object(
    'contacts', (SELECT count(*) FROM app_data.contacts),
    'revisions', (SELECT count(*) FROM app_data.contact_revisions),
    'links', (SELECT count(*) FROM app_data.contact_target_links),
    'targets', (SELECT count(*) FROM app_data.promotion_targets),
    'retention', (SELECT count(*) FROM app_data.promotion_target_retention_events)
  )::text"
target_response_counts_before="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${target_response_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${target_response_counts_sql}"
)"
target_response_dump_key='4343434343434343434343434343434343434343434343434343434343434343'
target_response_dump_before="$(
  docker exec "${container_name}" pg_dump "${target_response_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges --restrict-key="${target_response_dump_key}"
)"
docker exec --env DATABASE_URL="${target_response_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/target-response-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${target_response_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --file /workspace/backend/database/checks/verify_personal_target_response_distribution.sql \
  >/dev/null
target_response_dump_after_migration="$(
  docker exec "${container_name}" pg_dump "${target_response_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges --restrict-key="${target_response_dump_key}"
)"
if [[ "${target_response_dump_before}" != \
  "${target_response_dump_after_migration}" ]]; then
  echo '0044 migration 改写了旧 contact-target 业务数据。' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${target_response_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$acl\$
    BEGIN
      IF has_table_privilege('tongxingzhe_runtime', 'app_data.contacts', 'SELECT')
        OR has_table_privilege('tongxingzhe_runtime', 'app_data.contact_revisions', 'SELECT')
        OR has_table_privilege('tongxingzhe_runtime', 'app_data.contact_target_links', 'SELECT')
        OR has_table_privilege('tongxingzhe_runtime', 'app_data.promotion_targets', 'SELECT')
        OR has_table_privilege('tongxingzhe_runtime', 'app_data.promotion_target_assignments', 'SELECT')
        OR has_table_privilege('tongxingzhe_runtime', 'app_data.promotion_target_retention_events', 'SELECT')
        OR has_table_privilege('tongxingzhe_runtime', 'app_data.external_identities', 'SELECT')
      THEN
        RAISE EXCEPTION '0044 runtime has direct contact, link, target or PII SELECT';
      END IF;
    END
    \$acl\$;
  " >/dev/null
IFS='|' read -r target_response_user_id target_response_workspace_id \
  target_response_project_id <<< "$(
  docker exec "${container_name}" psql \
    -U postgres -d "${target_response_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="
      SELECT identity_row.app_user_id || '|' || workspace_row.workspace_id ||
        '|' || project_row.project_id
      FROM app_data.external_identities AS identity_row
      JOIN app_data.workspaces AS workspace_row
        ON workspace_row.personal_owner_app_user_id = identity_row.app_user_id
       AND workspace_row.workspace_kind = 'personal'
       AND workspace_row.deleted_at IS NULL
      JOIN app_data.projects AS project_row
        ON project_row.workspace_id = workspace_row.workspace_id
       AND project_row.is_personal_default AND project_row.status = 'active'
      WHERE identity_row.issuer =
          'https://synthetic-target-response-upgrade.example/auth/v1'
        AND identity_row.subject = '7cp-owner'"
)"
if [[ -z "${target_response_project_id}" ]]; then
  echo '0043 active personal context 缺席。' >&2
  exit 1
fi
target_response_distribution="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${target_response_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command='SET ROLE tongxingzhe_runtime' \
    --command="
      SELECT string_agg(
        response_level || ',' || numerator || ',' || denominator || ',' ||
          unanswered_count, ';' ORDER BY response_level)
      FROM app_data.read_personal_target_response_distribution(
        '${target_response_user_id}', '${target_response_workspace_id}',
        '${target_response_project_id}',
        '2030-02-01T00:00:00Z', '2030-02-02T00:00:00Z')"
)"
if [[ "${target_response_distribution}" != \
  '0,1,2,1;1,0,2,1;2,0,2,1;3,0,2,1;4,1,2,1' ]]; then
  echo '0044 runtime 旧对象关联的五档反应分布错误。' >&2
  exit 1
fi
target_response_history_after="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${target_response_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${target_response_history_sql}"
)"
target_response_counts_after="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${target_response_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${target_response_counts_sql}"
)"
target_response_dump_after_read="$(
  docker exec "${container_name}" pg_dump "${target_response_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges --restrict-key="${target_response_dump_key}"
)"
if [[ "${target_response_history_before}" != \
  "${target_response_history_after}" ]] \
  || [[ "${target_response_counts_before}" != \
  "${target_response_counts_after}" ]] \
  || [[ "${target_response_dump_before}" != \
  "${target_response_dump_after_read}" ]]; then
  echo '0044 runtime 读取改写了旧对象关联历史、行数或完整业务 dump。' >&2
  exit 1
fi
target_response_baseline_replay="$(
  docker exec --env DATABASE_URL="${target_response_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/target-response-baseline-migrations \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "$(printf '%s\n' "${target_response_baseline_replay}" \
  | awk '/^已验证 .*（无需重复执行）$/ { count++ } END { print count+0 }')" \
    -ne 43 ]] \
  || [[ "${target_response_baseline_replay}" == *'已执行 '* ]]; then
  echo '0001..0043 重复 migrations 没有全部命中 checksum skip。' >&2
  printf '%s\n' "${target_response_baseline_replay}" >&2
  exit 1
fi
target_response_upgrade_replay="$(
  docker exec --env DATABASE_URL="${target_response_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/target-response-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${target_response_upgrade_replay}" != \
  *'已验证 0044_personal_target_response_distribution（无需重复执行）'* ]] \
  || [[ "${target_response_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0044 重复 migration 没有命中 checksum skip。' >&2
  printf '%s\n' "${target_response_upgrade_replay}" >&2
  exit 1
fi
target_response_dump_after_checksum="$(
  docker exec "${container_name}" pg_dump "${target_response_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges --restrict-key="${target_response_dump_key}"
)"
if [[ "${target_response_dump_before}" != \
  "${target_response_dump_after_checksum}" ]]; then
  echo '重复 0044 migration 改写了旧对象关联业务数据。' >&2
  exit 1
fi
echo '0043→0044 旧对象反应、匿名化历史、业务不变与 checksum 幂等：通过。'

echo '验证 0048→0049 旧对象后续联系同意与项目启用可汇总。'
docker exec "${container_name}" createdb -U postgres \
  "${consent_ratio_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/consent-ratio-baseline-migrations \
      /tmp/consent-ratio-upgrade-only && \
   cp /workspace/backend/database/migrations/00{01..48}_*.sql \
     /tmp/consent-ratio-baseline-migrations/ && \
   test \"\$(find /tmp/consent-ratio-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 48 && \
   cp /workspace/backend/database/migrations/0049_*.sql \
     /tmp/consent-ratio-upgrade-only/ && \
   test \"\$(find /tmp/consent-ratio-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec --env DATABASE_URL="${consent_ratio_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/consent-ratio-baseline-migrations \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh >/dev/null
docker exec "${container_name}" psql \
  -U postgres -d "${consent_ratio_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$baseline\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 48
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0048_project_follow_up_consent_opt_in'
        OR to_regprocedure(
          'app_data.read_personal_follow_up_consent_ratio_v1(text,text,uuid,text,timestamptz,timestamptz)'
        ) IS NOT NULL
      THEN
        RAISE EXCEPTION '0048 consent ratio baseline drift';
      END IF;
    END
    \$baseline\$;
  " >/dev/null
docker exec --workdir /workspace "${container_name}" psql \
  -U postgres -d "${consent_ratio_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --file /workspace/backend/database/fixtures/upgrade/0048_personal_follow_up_consent_ratio_live.sql \
  >/dev/null
consent_ratio_history_sql="
  SELECT jsonb_build_object(
    'count', count(*),
    'rows', jsonb_agg(jsonb_build_object(
      'kind', kind, 'id', entity_id, 'row', entity_row
    ) ORDER BY kind, entity_id)
  )::text
  FROM (
    SELECT 'contact'::text AS kind, contact_id AS entity_id,
      to_jsonb(contact_row.*) AS entity_row
    FROM app_data.contacts AS contact_row
    WHERE contact_id = '7cq-contact'
    UNION ALL
    SELECT 'revision', contact_id || ':' || revision_number,
      to_jsonb(revision_row.*)
    FROM app_data.contact_revisions AS revision_row
    WHERE contact_id = '7cq-contact'
    UNION ALL
    SELECT 'link', contact_id || ':' || revision_number || ':' ||
      promotion_target_id, to_jsonb(link_row.*)
    FROM app_data.contact_target_links AS link_row
    WHERE contact_id = '7cq-contact'
    UNION ALL
    SELECT 'project', project_row.project_id::text,
      to_jsonb(project_row.*)
    FROM app_data.projects AS project_row
    JOIN app_data.contacts AS contact_row
      ON contact_row.project_id = project_row.project_id
    WHERE contact_row.contact_id = '7cq-contact'
    UNION ALL
    SELECT 'opt-in', version_row.project_id || ':' ||
      version_row.version_number, to_jsonb(version_row.*)
    FROM app_private.project_follow_up_consent_opt_in_versions AS version_row
    JOIN app_data.contacts AS contact_row
      ON contact_row.project_id = version_row.project_id
    WHERE contact_row.contact_id = '7cq-contact'
  ) AS old_rows"
consent_ratio_history_before="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${consent_ratio_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${consent_ratio_history_sql}"
)"
if [[ "${consent_ratio_history_before}" != *'"count": 7'* ]]; then
  echo '0048 旧 contact、revision、三条 link、project、opt-in 未齐。' >&2
  exit 1
fi
consent_ratio_counts_sql="
  SELECT jsonb_build_object(
    'contacts', (SELECT count(*) FROM app_data.contacts),
    'revisions', (SELECT count(*) FROM app_data.contact_revisions),
    'links', (SELECT count(*) FROM app_data.contact_target_links),
    'projects', (SELECT count(*) FROM app_data.projects),
    'opt_in_versions', (SELECT count(*) FROM
      app_private.project_follow_up_consent_opt_in_versions)
  )::text"
consent_ratio_counts_before="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${consent_ratio_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${consent_ratio_counts_sql}"
)"
consent_ratio_dump_key='4949494949494949494949494949494949494949494949494949494949494949'
consent_ratio_dump_before="$(
  docker exec "${container_name}" pg_dump "${consent_ratio_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges --restrict-key="${consent_ratio_dump_key}"
)"
docker exec --env DATABASE_URL="${consent_ratio_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/consent-ratio-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${consent_ratio_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --file /workspace/backend/database/checks/verify_personal_follow_up_consent_ratio.sql \
  >/dev/null
consent_ratio_dump_after_migration="$(
  docker exec "${container_name}" pg_dump "${consent_ratio_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges --restrict-key="${consent_ratio_dump_key}"
)"
if [[ "${consent_ratio_dump_before}" != \
  "${consent_ratio_dump_after_migration}" ]]; then
  echo '0049 migration 改写了旧同意或启用历史。' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${consent_ratio_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$acl\$
    BEGIN
      IF has_schema_privilege('tongxingzhe_runtime', 'app_private', 'USAGE')
        OR has_function_privilege('public',
          'app_data.read_personal_follow_up_consent_ratio_v1(text,text,uuid,text,timestamptz,timestamptz)',
          'EXECUTE')
        OR NOT has_function_privilege('tongxingzhe_runtime',
          'app_data.read_personal_follow_up_consent_ratio_v1(text,text,uuid,text,timestamptz,timestamptz)',
          'EXECUTE')
        OR has_table_privilege('tongxingzhe_runtime', 'app_data.contacts', 'SELECT')
        OR has_table_privilege('tongxingzhe_runtime', 'app_data.contact_revisions', 'SELECT')
        OR has_table_privilege('tongxingzhe_runtime', 'app_data.contact_target_links', 'SELECT')
        OR has_table_privilege('tongxingzhe_runtime', 'app_data.promotion_targets', 'SELECT')
        OR has_table_privilege('tongxingzhe_runtime', 'app_data.external_identities', 'SELECT')
        OR has_table_privilege('tongxingzhe_runtime',
          'app_private.project_follow_up_consent_opt_in_versions', 'SELECT')
      THEN
        RAISE EXCEPTION '0049 runtime has excess direct access or unsafe function ACL';
      END IF;
    END
    \$acl\$;
  " >/dev/null
consent_ratio_project_id="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${consent_ratio_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="
      SELECT contact_row.project_id
      FROM app_data.contacts AS contact_row
      JOIN app_data.external_identities AS identity_row
        ON identity_row.app_user_id = contact_row.app_user_id
      WHERE contact_row.contact_id = '7cq-contact'
        AND identity_row.issuer =
          'https://synthetic-consent-ratio-upgrade.example/auth/v1'
        AND identity_row.subject = '7cq-owner'"
)"
if [[ -z "${consent_ratio_project_id}" ]]; then
  echo '0048 旧个人项目身份缺席。' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${consent_ratio_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --quiet \
  --command="
    SET ROLE tongxingzhe_runtime;
    DO \$ratio\$
    DECLARE result jsonb;
    BEGIN
      result := app_data.read_personal_follow_up_consent_ratio_v1(
        'https://synthetic-consent-ratio-upgrade.example/auth/v1',
        '7cq-owner',
        '${consent_ratio_project_id}'::uuid,
        'follow_up_consent_ratio@1',
        '2026-08-01T00:00:00Z', '2026-08-02T00:00:00Z'
      );
      IF result->>'status' IS DISTINCT FROM 'ready'
        OR result->>'project_id' IS DISTINCT FROM '${consent_ratio_project_id}'
        OR result->'value'->>'yes_count' IS DISTINCT FROM '1'
        OR result->'value'->>'no_count' IS DISTINCT FROM '1'
        OR result->'value'->>'numerator' IS DISTINCT FROM '1'
        OR result->'value'->>'denominator' IS DISTINCT FROM '2'
        OR result->'value'->>'unanswered_count' IS DISTINCT FROM '1'
        OR result->'value'->>'unknown_count' IS DISTINCT FROM '0'
        OR result->'value'->>'percentage_basis_points' IS DISTINCT FROM '5000'
      THEN
        RAISE EXCEPTION '0049 old consent ratio differs: %', result;
      END IF;
      BEGIN
        PERFORM app_data.read_personal_follow_up_consent_ratio_v1(
          'https://synthetic-consent-ratio-upgrade.example/auth/v1',
          ' 7cq-owner ',
          '${consent_ratio_project_id}'::uuid,
          'follow_up_consent_ratio@1',
          '2026-08-01T00:00:00Z', '2026-08-02T00:00:00Z'
        );
        RAISE EXCEPTION '0049 accepted near identity';
      EXCEPTION WHEN SQLSTATE '42501' THEN NULL;
      END;
    END
    \$ratio\$;
  " >/dev/null
consent_ratio_history_after="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${consent_ratio_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${consent_ratio_history_sql}"
)"
consent_ratio_counts_after="$(
  docker exec "${container_name}" psql \
    -U postgres -d "${consent_ratio_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command="${consent_ratio_counts_sql}"
)"
consent_ratio_dump_after_read="$(
  docker exec "${container_name}" pg_dump "${consent_ratio_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges --restrict-key="${consent_ratio_dump_key}"
)"
if [[ "${consent_ratio_history_before}" != \
  "${consent_ratio_history_after}" ]] \
  || [[ "${consent_ratio_counts_before}" != \
  "${consent_ratio_counts_after}" ]] \
  || [[ "${consent_ratio_dump_before}" != \
  "${consent_ratio_dump_after_read}" ]]; then
  echo '0049 runtime 改写了旧接触、同意或启用历史。' >&2
  exit 1
fi
consent_ratio_baseline_replay="$(
  docker exec --env DATABASE_URL="${consent_ratio_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/consent-ratio-baseline-migrations \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "$(printf '%s\n' "${consent_ratio_baseline_replay}" \
  | awk '/^已验证 .*（无需重复执行）$/ { count++ } END { print count+0 }')" \
    -ne 48 ]] \
  || [[ "${consent_ratio_baseline_replay}" == *'已执行 '* ]]; then
  echo '0001..0048 重复 migrations 没有全部命中 checksum skip。' >&2
  printf '%s\n' "${consent_ratio_baseline_replay}" >&2
  exit 1
fi
consent_ratio_upgrade_replay="$(
  docker exec --env DATABASE_URL="${consent_ratio_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/consent-ratio-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${consent_ratio_upgrade_replay}" != \
  *'已验证 0049_personal_follow_up_consent_ratio（无需重复执行）'* ]] \
  || [[ "${consent_ratio_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0049 重复 migration 没有命中 checksum skip。' >&2
  printf '%s\n' "${consent_ratio_upgrade_replay}" >&2
  exit 1
fi
consent_ratio_dump_after_checksum="$(
  docker exec "${container_name}" pg_dump "${consent_ratio_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges --restrict-key="${consent_ratio_dump_key}"
)"
if [[ "${consent_ratio_dump_before}" != \
  "${consent_ratio_dump_after_checksum}" ]]; then
  echo '重复 0049 migration 改写了旧同意或启用历史。' >&2
  exit 1
fi
echo '0048→0049 旧同意占比、当前启用、业务不变与 checksum 幂等：通过。'

echo '验证 0066→0067 升级保留旧批准 channel 快照，并可登记替代。'
docker exec "${container_name}" createdb \
  -U postgres \
  "${channel_replacement_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/channel-replacement-baseline-migrations \
      /tmp/channel-replacement-upgrade-only && \
   find /workspace/backend/database/migrations \
     -maxdepth 1 -type f \
     \( -name '000[1-9]_*.sql' \
        -o -name '00[1-5][0-9]_*.sql' \
        -o -name '006[0-6]_*.sql' \) \
     -exec cp {} /tmp/channel-replacement-baseline-migrations/ \; && \
   test \"\$(find /tmp/channel-replacement-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 65 && \
   cp /workspace/backend/database/migrations/0067_*.sql \
     /tmp/channel-replacement-upgrade-only/ && \
   test \"\$(find /tmp/channel-replacement-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${channel_replacement_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/channel-replacement-baseline-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres \
  -d "${channel_replacement_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$baseline\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 65
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0066_management_original_region_report'
        OR to_regclass(
          'app_private.management_report_snapshot_replacements'
        ) IS NOT NULL
        OR EXISTS (
          SELECT 1
          FROM pg_catalog.pg_policies
          WHERE schemaname = 'app_private'
            AND tablename = 'management_report_snapshots'
            AND policyname =
              'management_report_snapshot_lifecycle_writer_read_scope'
        )
        OR to_regprocedure(
          'app_private.management_report_snapshot_has_trusted_channel_v2_provenance_v1(uuid,uuid)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.validate_management_report_snapshot_replacement_insert_v1()'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.declare_management_report_snapshot_replacement_v1(uuid,uuid,uuid,uuid,uuid,text)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.read_management_report_snapshot_lifecycle_v1(uuid,uuid)'
        ) IS NOT NULL
      THEN
        RAISE EXCEPTION '0066 channel replacement upgrade baseline drift';
      END IF;
    END
    \$baseline\$;
  " \
  >/dev/null
channel_replacement_release_receipts="$(
  docker exec \
    --workdir /workspace \
    "${container_name}" \
    psql \
    -U postgres \
    -d "${channel_replacement_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --file /workspace/backend/database/fixtures/upgrade/0066_management_report_snapshot_replacement_live.sql
)"
if [[ "$(printf '%s\n' "${channel_replacement_release_receipts}" \
  | awk '/^\{.*\}$/ { count++ } END { print count+0 }')" -ne 2 ]] \
  || [[ "${channel_replacement_release_receipts}" != \
    *'"result_status": "approved_baseline"'* ]] \
  || [[ "${channel_replacement_release_receipts}" != \
    *'"result_status": "approved"'* ]]; then
  echo '0066 旧 writer 没有返回两份 approved value-free release receipts。' >&2
  printf '%s\n' "${channel_replacement_release_receipts}" >&2
  exit 1
fi
channel_replacement_history_sql="
  SELECT jsonb_build_object(
    'count', count(*),
    'rows', jsonb_agg(
      jsonb_build_object('kind', entity_kind, 'id', entity_id, 'bytes', entity_bytes)
      ORDER BY entity_kind, entity_id
    )
  )::text
  FROM (
    SELECT 'snapshot'::text AS entity_kind, snapshot_id AS entity_id,
      to_jsonb(snapshot.*) AS entity_bytes
    FROM app_private.management_report_snapshots AS snapshot
    WHERE release_request_id IN (
      '66d90000-0000-4000-8000-000000000001',
      '66d90000-0000-4000-8000-000000000002'
    )
    UNION ALL
    SELECT 'v2_attempt', release_request_id, to_jsonb(attempt.*)
    FROM app_private.management_report_release_v2_attempts AS attempt
    WHERE release_request_id IN (
      '66d90000-0000-4000-8000-000000000001',
      '66d90000-0000-4000-8000-000000000002'
    )
    UNION ALL
    SELECT 'v1_attempt', release_request_id, to_jsonb(attempt.*)
    FROM app_private.management_report_release_attempts AS attempt
    WHERE release_request_id IN (
      '66d90000-0000-4000-8000-000000000001',
      '66d90000-0000-4000-8000-000000000002'
    )
    UNION ALL
    SELECT 'release_claim', release_request_id, to_jsonb(claim.*)
    FROM app_private.management_report_release_request_claims AS claim
    WHERE release_request_id IN (
      '66d90000-0000-4000-8000-000000000001',
      '66d90000-0000-4000-8000-000000000002'
    )
  ) AS history"
channel_replacement_history_before="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${channel_replacement_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="${channel_replacement_history_sql}"
)"
if [[ "${channel_replacement_history_before}" != *'"count": 8'* ]]; then
  echo '0066 历史 channel 快照、v2/v1 attempts 与 release claims 未满八行。' >&2
  exit 1
fi
channel_replacement_before_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${channel_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.management_report_snapshot_replacements \
    --restrict-key=6666666666666666666666666666666666666666666666666666666666666666
)"
docker exec \
  --env DATABASE_URL="${channel_replacement_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/channel-replacement-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
channel_replacement_after_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${channel_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.management_report_snapshot_replacements \
    --restrict-key=6666666666666666666666666666666666666666666666666666666666666666
)"
if [[ "${channel_replacement_before_upgrade}" != \
  "${channel_replacement_after_upgrade}" ]]; then
  echo '0067 升级改写了旧 channel 发布历史或其他业务数据。' >&2
  exit 1
fi
channel_replacement_history_after="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${channel_replacement_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="${channel_replacement_history_sql}"
)"
if [[ "${channel_replacement_history_before}" != \
  "${channel_replacement_history_after}" ]]; then
  echo '0067 升级改写了旧 channel 历史八行。' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres \
  -d "${channel_replacement_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$empty\$
    BEGIN
      IF (SELECT count(*)
          FROM app_private.management_report_snapshot_replacements) <> 0
      THEN
        RAISE EXCEPTION '0067 replacement table is not empty after upgrade';
      END IF;
    END
    \$empty\$;
  " \
  >/dev/null

channel_replacement_first_write="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${channel_replacement_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SET TIME ZONE 'UTC';
      CREATE TEMP TABLE channel_replacement_input AS
      SELECT
        (SELECT released_snapshot_id
         FROM app_private.management_report_release_v2_attempts
         WHERE release_request_id =
           '66d90000-0000-4000-8000-000000000001'::uuid)
          AS first_snapshot_id,
        (SELECT released_snapshot_id
         FROM app_private.management_report_release_v2_attempts
         WHERE release_request_id =
           '66d90000-0000-4000-8000-000000000002'::uuid)
          AS second_snapshot_id;
      CREATE TEMP TABLE channel_replacement_receipt (receipt jsonb NOT NULL);
      GRANT SELECT ON channel_replacement_input
        TO tongxingzhe_management_report_snapshot_lifecycle_writer;
      GRANT ALL ON channel_replacement_receipt
        TO tongxingzhe_management_report_snapshot_lifecycle_writer;
    " \
    --command="
      SET ROLE tongxingzhe_management_report_snapshot_lifecycle_writer;
      INSERT INTO channel_replacement_receipt
      SELECT app_private.declare_management_report_snapshot_replacement_v1(
        '66da0000-0000-4000-8000-000000000001',
        '66d10000-0000-4000-8000-000000000001',
        '66d30000-0000-4000-8000-000000000001',
        first_snapshot_id,
        second_snapshot_id,
        'late_accepted_data'
      )
      FROM channel_replacement_input;
      RESET ROLE;
      DO \$written\$
      DECLARE
        receipt jsonb := (SELECT r.receipt FROM channel_replacement_receipt AS r);
        replacement_row
          app_private.management_report_snapshot_replacements%ROWTYPE;
        first_lifecycle jsonb;
        second_lifecycle jsonb;
      BEGIN
        SELECT * INTO STRICT replacement_row
        FROM app_private.management_report_snapshot_replacements
        WHERE replacement_request_id =
          '66da0000-0000-4000-8000-000000000001'::uuid;
        first_lifecycle :=
          app_private.read_management_report_snapshot_lifecycle_v1(
            '66d30000-0000-4000-8000-000000000001',
            replacement_row.superseded_snapshot_id
          );
        second_lifecycle :=
          app_private.read_management_report_snapshot_lifecycle_v1(
            '66d30000-0000-4000-8000-000000000001',
            replacement_row.replacement_snapshot_id
          );
        IF (SELECT count(*) FROM channel_replacement_receipt) <> 1
          OR (SELECT count(*) FROM jsonb_object_keys(receipt)) <> 11
          OR NOT receipt ?& ARRAY[
            'replacement_contract_id', 'replacement_request_id',
            'project_id', 'release_lineage_id', 'report_id', 'report_version',
            'superseded_snapshot_id', 'replacement_snapshot_id',
            'replacement_reason_code', 'declared_at_utc', 'result_status'
          ]
          OR receipt->>'replacement_contract_id' IS DISTINCT FROM
            'channel_management_report_snapshot_replacement_v1'
          OR receipt->>'replacement_request_id' IS DISTINCT FROM
            '66da0000-0000-4000-8000-000000000001'
          OR receipt->>'project_id' IS DISTINCT FROM
            '66d30000-0000-4000-8000-000000000001'
          OR receipt->>'release_lineage_id' IS DISTINCT FROM
            'management-report:contact_sessions_by_channel_two_periods'
          OR receipt->>'report_id' IS DISTINCT FROM
            'contact_sessions_by_channel_two_periods'
          OR receipt->>'report_version' IS DISTINCT FROM '1'
          OR receipt->>'replacement_reason_code' IS DISTINCT FROM
            'late_accepted_data'
          OR receipt->>'result_status' IS DISTINCT FROM 'completed'
          OR receipt->>'superseded_snapshot_id' IS DISTINCT FROM (
            SELECT first_snapshot_id::text FROM channel_replacement_input
          )
          OR receipt->>'replacement_snapshot_id' IS DISTINCT FROM (
            SELECT second_snapshot_id::text FROM channel_replacement_input
          )
          OR receipt::text ~*
            '\\\"(protected_report|period_results|cells|value_count|contact_id|contributor|phone|email|raw_answer)\\\"[[:space:]]*:'
          OR replacement_row.requested_by_app_user_id IS DISTINCT FROM
            '66d10000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.organization_workspace_id IS DISTINCT FROM
            '66d20000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.organization_membership_id IS DISTINCT FROM
            '66d40000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.project_membership_id IS DISTINCT FROM
            '66d50000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.capability_grant_id IS DISTINCT FROM
            '66d60000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.capability_id IS DISTINCT FROM
            'release_management_reports'
          OR replacement_row.project_id::text IS DISTINCT FROM
            receipt->>'project_id'
          OR replacement_row.release_lineage_id IS DISTINCT FROM
            receipt->>'release_lineage_id'
          OR replacement_row.report_id IS DISTINCT FROM receipt->>'report_id'
          OR replacement_row.report_version::text IS DISTINCT FROM
            receipt->>'report_version'
          OR replacement_row.superseded_snapshot_id::text IS DISTINCT FROM
            receipt->>'superseded_snapshot_id'
          OR replacement_row.replacement_snapshot_id::text IS DISTINCT FROM
            receipt->>'replacement_snapshot_id'
          OR replacement_row.replacement_reason_code IS DISTINCT FROM
            receipt->>'replacement_reason_code'
          OR to_char(
            replacement_row.declared_at_utc AT TIME ZONE 'UTC',
            'YYYY-MM-DD\"T\"HH24:MI:SS.MS\"Z\"'
          ) IS DISTINCT FROM receipt->>'declared_at_utc'
          OR replacement_row.authorization_reference_at_utc IS DISTINCT FROM
            replacement_row.declared_at_utc
          OR NOT isfinite(replacement_row.declared_at_utc)
          OR replacement_row.result_document IS DISTINCT FROM receipt
          OR (SELECT count(*)
              FROM app_private.management_report_release_request_claims
              WHERE release_family_id =
                'channel_management_report_snapshot_release') <> 2
          OR (SELECT count(*)
              FROM app_private.management_report_release_request_claims
              WHERE release_request_id =
                '66da0000-0000-4000-8000-000000000001'::uuid) <> 0
          OR (SELECT count(*)
              FROM app_private.management_report_snapshot_replacements) <> 1
          OR (SELECT count(*) FROM jsonb_object_keys(first_lifecycle)) <> 5
          OR (SELECT count(*) FROM jsonb_object_keys(second_lifecycle)) <> 5
          OR NOT first_lifecycle ?& ARRAY[
            'lifecycle_contract_id', 'project_id', 'snapshot_id',
            'lifecycle_status', 'replacement_snapshot_id'
          ]
          OR NOT second_lifecycle ?& ARRAY[
            'lifecycle_contract_id', 'project_id', 'snapshot_id',
            'lifecycle_status', 'replacement_snapshot_id'
          ]
          OR first_lifecycle->>'lifecycle_contract_id' IS DISTINCT FROM
            'channel_management_report_snapshot_lifecycle_v1'
          OR second_lifecycle->>'lifecycle_contract_id' IS DISTINCT FROM
            first_lifecycle->>'lifecycle_contract_id'
          OR first_lifecycle->>'project_id' IS DISTINCT FROM
            '66d30000-0000-4000-8000-000000000001'
          OR second_lifecycle->>'project_id' IS DISTINCT FROM
            first_lifecycle->>'project_id'
          OR first_lifecycle->>'snapshot_id' IS DISTINCT FROM
            replacement_row.superseded_snapshot_id::text
          OR second_lifecycle->>'snapshot_id' IS DISTINCT FROM
            replacement_row.replacement_snapshot_id::text
          OR first_lifecycle->>'lifecycle_status' IS DISTINCT FROM 'superseded'
          OR first_lifecycle->>'replacement_snapshot_id' IS DISTINCT FROM
            replacement_row.replacement_snapshot_id::text
          OR second_lifecycle->>'lifecycle_status' IS DISTINCT FROM 'active'
          OR second_lifecycle->'replacement_snapshot_id' <> 'null'::jsonb
          OR (first_lifecycle::text || second_lifecycle::text) ~*
            '\\\"(protected_report|period_results|cells|value_count|contact_id|contributor|phone|email|raw_answer)\\\"[[:space:]]*:'
          OR (SELECT count(*) FROM app_private.management_report_snapshots) <> 2
          OR (SELECT count(*)
              FROM app_private.management_report_release_v2_attempts) <> 2
          OR (SELECT count(*)
              FROM app_private.management_report_release_attempts) <> 2
        THEN
          RAISE EXCEPTION '0067 channel replacement receipt drift';
        END IF;
      END
      \$written\$;
      SELECT receipt::text FROM channel_replacement_receipt;
    "
)"
if [[ "$(printf '%s\n' "${channel_replacement_first_write}" \
  | awk '/^\{.*\}$/ { count++ } END { print count+0 }')" -ne 1 ]] \
  || [[ "${channel_replacement_first_write}" != \
    *'"result_status": "completed"'* ]]; then
  echo '0067 replacement writer 没有返回唯一完整十一字段 receipt。' >&2
  printf '%s\n' "${channel_replacement_first_write}" >&2
  exit 1
fi
channel_replacement_history_after_write="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${channel_replacement_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="${channel_replacement_history_sql}"
)"
if [[ "${channel_replacement_history_before}" != \
  "${channel_replacement_history_after_write}" ]]; then
  echo '0067 replacement writer 改写了旧 channel 历史八行。' >&2
  exit 1
fi
channel_replacement_after_first_write="$(
  docker exec "${container_name}" pg_dump \
    "${channel_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=6666666666666666666666666666666666666666666666666666666666666666
)"
channel_replacement_exact_replay="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${channel_replacement_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      CREATE TEMP TABLE channel_replacement_replay_input AS
      SELECT
        (SELECT released_snapshot_id
         FROM app_private.management_report_release_v2_attempts
         WHERE release_request_id =
           '66d90000-0000-4000-8000-000000000001'::uuid)
          AS first_snapshot_id,
        (SELECT released_snapshot_id
         FROM app_private.management_report_release_v2_attempts
         WHERE release_request_id =
           '66d90000-0000-4000-8000-000000000002'::uuid)
          AS second_snapshot_id;
      GRANT SELECT ON channel_replacement_replay_input
        TO tongxingzhe_management_report_snapshot_lifecycle_writer;
      SET ROLE tongxingzhe_management_report_snapshot_lifecycle_writer;
      SELECT app_private.declare_management_report_snapshot_replacement_v1(
        '66da0000-0000-4000-8000-000000000001',
        '66d10000-0000-4000-8000-000000000001',
        '66d30000-0000-4000-8000-000000000001',
        first_snapshot_id,
        second_snapshot_id,
        'late_accepted_data'
      )::text
      FROM channel_replacement_replay_input;
      RESET ROLE;
    "
)"
if [[ "${channel_replacement_exact_replay}" != \
  "${channel_replacement_first_write}" ]]; then
  echo '0067 channel replacement exact replay 未返回原 receipt。' >&2
  exit 1
fi
channel_replacement_after_exact_replay="$(
  docker exec "${container_name}" pg_dump \
    "${channel_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=6666666666666666666666666666666666666666666666666666666666666666
)"
if [[ "${channel_replacement_after_first_write}" != \
  "${channel_replacement_after_exact_replay}" ]]; then
  echo '0067 channel replacement exact replay 改写了业务数据。' >&2
  exit 1
fi
channel_replacement_baseline_replay="$(
  docker exec \
    --env DATABASE_URL="${channel_replacement_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/channel-replacement-baseline-migrations \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh \
    2>&1
)"
channel_replacement_baseline_verified_count="$(
  printf '%s\n' "${channel_replacement_baseline_replay}" \
    | awk '/^已验证 .*（无需重复执行）$/ { count++ } END { print count+0 }'
)"
if [[ "${channel_replacement_baseline_verified_count}" -ne 65 ]] \
  || [[ "${channel_replacement_baseline_replay}" == *'已执行 '* ]]; then
  echo '0001..0066 重复 migrations 没有全部命中 checksum skip。' >&2
  printf '%s\n' "${channel_replacement_baseline_replay}" >&2
  exit 1
fi
printf '%s\n' "${channel_replacement_baseline_replay}"
channel_replacement_migration_replay="$(
  docker exec \
    --env DATABASE_URL="${channel_replacement_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/channel-replacement-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${channel_replacement_migration_replay}" != \
  *'已验证 0067_management_report_snapshot_replacements（无需重复执行）'* ]] \
  || [[ "${channel_replacement_migration_replay}" == *'已执行 '* ]]; then
  echo '0067 重复 migration 没有命中 checksum skip。' >&2
  printf '%s\n' "${channel_replacement_migration_replay}" >&2
  exit 1
fi
printf '%s\n' "${channel_replacement_migration_replay}"
channel_replacement_after_migration_replay="$(
  docker exec "${container_name}" pg_dump \
    "${channel_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=6666666666666666666666666666666666666666666666666666666666666666
)"
if [[ "${channel_replacement_after_exact_replay}" != \
  "${channel_replacement_after_migration_replay}" ]]; then
  echo '重复 0067 migration 改写 channel replacement 业务快照。' >&2
  exit 1
fi
echo '0066→0067 旧 channel 快照替代、exact replay 与 checksum 幂等：通过。'

echo '验证 0071→0072 升级保留旧批准 original-region 快照，并可登记替代。'
docker exec "${container_name}" createdb \
  -U postgres \
  "${original_region_replacement_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/original-region-replacement-baseline-migrations \
      /tmp/original-region-replacement-upgrade-only && \
   find /workspace/backend/database/migrations \
     -maxdepth 1 -type f \
     \( -name '000[1-9]_*.sql' \
        -o -name '00[1-6][0-9]_*.sql' \
        -o -name '007[01]_*.sql' \) \
     -exec cp {} /tmp/original-region-replacement-baseline-migrations/ \; && \
   test \"\$(find /tmp/original-region-replacement-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 70 && \
   cp /workspace/backend/database/migrations/0072_*.sql \
     /tmp/original-region-replacement-upgrade-only/ && \
   test \"\$(find /tmp/original-region-replacement-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${original_region_replacement_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/original-region-replacement-baseline-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres \
  -d "${original_region_replacement_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$baseline\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 70
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM
            '0071_authorized_management_original_region_report_snapshot_directory'
        OR to_regclass(
          'app_private.management_original_region_report_snapshot_replacements'
        ) IS NOT NULL
        OR EXISTS (
          SELECT 1
          FROM pg_catalog.pg_policies
          WHERE schemaname = 'app_private'
            AND tablename = 'management_report_snapshots'
            AND policyname =
              'management_original_region_snapshot_replacement_read_scope'
        )
        OR to_regprocedure(
          'app_private.original_region_snapshot_replacement_provenance_v1(uuid,uuid)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.management_original_region_snapshot_has_trusted_provenance_v1(uuid,uuid)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.validate_management_original_region_snapshot_replacement_v1()'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.declare_management_original_region_snapshot_replacement_v1(uuid,uuid,uuid,uuid,uuid,text)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.read_management_original_region_report_snapshot_lifecycle_v1(uuid,uuid)'
        ) IS NOT NULL
        OR EXISTS (
          SELECT 1
          FROM pg_catalog.pg_constraint AS constraint_row
          WHERE constraint_row.conrelid =
            'app_private.management_report_release_request_claims'::regclass
            AND constraint_row.contype = 'c'
            AND pg_catalog.pg_get_constraintdef(constraint_row.oid) LIKE
              '%original_region_management_report_snapshot_replacement%'
        )
      THEN
        RAISE EXCEPTION '0071 original-region replacement upgrade baseline drift';
      END IF;
    END
    \$baseline\$;
  " \
  >/dev/null
original_region_replacement_release_receipts="$(
  docker exec \
    --workdir /workspace \
    "${container_name}" \
    psql \
    -U postgres \
    -d "${original_region_replacement_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --file /workspace/backend/database/fixtures/upgrade/0071_management_original_region_report_snapshot_replacement_live.sql
)"
if [[ "$(printf '%s\n' "${original_region_replacement_release_receipts}" \
  | awk '/^\{.*\}$/ { count++ } END { print count+0 }')" -ne 2 ]] \
  || [[ "${original_region_replacement_release_receipts}" != \
    *'"result_status": "approved_baseline"'* ]] \
  || [[ "${original_region_replacement_release_receipts}" != \
    *'"result_status": "approved"'* ]]; then
  echo '0071 旧 writer 没有返回两份 approved value-free release receipts。' >&2
  printf '%s\n' "${original_region_replacement_release_receipts}" >&2
  exit 1
fi
original_region_replacement_before_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${original_region_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.management_original_region_report_snapshot_replacements \
    --restrict-key=7171717171717171717171717171717171717171717171717171717171717171
)"
docker exec \
  --env DATABASE_URL="${original_region_replacement_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/original-region-replacement-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
original_region_replacement_after_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${original_region_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.management_original_region_report_snapshot_replacements \
    --restrict-key=7171717171717171717171717171717171717171717171717171717171717171
)"
if [[ "${original_region_replacement_before_upgrade}" != \
  "${original_region_replacement_after_upgrade}" ]]; then
  echo '0072 升级改写了旧 original-region 发布历史或其他业务数据。' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres \
  -d "${original_region_replacement_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$empty\$
    BEGIN
      IF (SELECT count(*)
          FROM app_private.management_original_region_report_snapshot_replacements) <> 0
      THEN
        RAISE EXCEPTION '0072 replacement table is not empty after upgrade';
      END IF;
    END
    \$empty\$;
  " \
  >/dev/null
original_region_replacement_first_write="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${original_region_replacement_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SET TIME ZONE 'UTC';
      CREATE TEMP TABLE original_region_replacement_input AS
      SELECT
        (SELECT released_snapshot_id
         FROM app_private.management_original_region_report_release_attempts
         WHERE release_request_id =
           '71d90000-0000-4000-8000-000000000001'::uuid)
          AS first_snapshot_id,
        (SELECT released_snapshot_id
         FROM app_private.management_original_region_report_release_attempts
         WHERE release_request_id =
           '71d90000-0000-4000-8000-000000000002'::uuid)
          AS second_snapshot_id;
      CREATE TEMP TABLE original_region_replacement_history_bytes AS
      SELECT 'snapshot'::text AS entity_kind,
        snapshot_id AS entity_id,
        to_jsonb(snapshot.*) AS entity_bytes
      FROM app_private.management_report_snapshots AS snapshot
      WHERE snapshot_id IN (
        SELECT first_snapshot_id FROM original_region_replacement_input
        UNION ALL
        SELECT second_snapshot_id FROM original_region_replacement_input
      )
      UNION ALL
      SELECT 'attempt', release_request_id, to_jsonb(attempt.*)
      FROM app_private.management_original_region_report_release_attempts
        AS attempt
      WHERE release_request_id IN (
        '71d90000-0000-4000-8000-000000000001',
        '71d90000-0000-4000-8000-000000000002'
      )
      UNION ALL
      SELECT 'claim', release_request_id, to_jsonb(claim.*)
      FROM app_private.management_report_release_request_claims AS claim
      WHERE release_request_id IN (
        '71d90000-0000-4000-8000-000000000001',
        '71d90000-0000-4000-8000-000000000002'
      );
      CREATE TEMP TABLE original_region_replacement_receipt (receipt jsonb NOT NULL);
      GRANT SELECT ON original_region_replacement_input
        TO tongxingzhe_management_report_snapshot_lifecycle_writer;
      GRANT ALL ON original_region_replacement_receipt
        TO tongxingzhe_management_report_snapshot_lifecycle_writer;
    " \
    --command="
      SET ROLE tongxingzhe_management_report_snapshot_lifecycle_writer;
      INSERT INTO original_region_replacement_receipt
      SELECT app_private.declare_management_original_region_snapshot_replacement_v1(
        '71da0000-0000-4000-8000-000000000001',
        '71d10000-0000-4000-8000-000000000001',
        '71d30000-0000-4000-8000-000000000001',
        first_snapshot_id,
        second_snapshot_id,
        'late_accepted_data'
      )
      FROM original_region_replacement_input;
      RESET ROLE;
      DO \$written\$
      DECLARE
        receipt jsonb := (
          SELECT original_region_replacement_receipt.receipt
          FROM original_region_replacement_receipt
        );
        replacement_row
          app_private.management_original_region_report_snapshot_replacements%ROWTYPE;
        first_lifecycle jsonb;
        second_lifecycle jsonb;
      BEGIN
        SELECT * INTO STRICT replacement_row
        FROM app_private.management_original_region_report_snapshot_replacements
        WHERE replacement_request_id =
          '71da0000-0000-4000-8000-000000000001'::uuid;
        first_lifecycle :=
          app_private.read_management_original_region_report_snapshot_lifecycle_v1(
            '71d30000-0000-4000-8000-000000000001',
            replacement_row.superseded_snapshot_id
          );
        second_lifecycle :=
          app_private.read_management_original_region_report_snapshot_lifecycle_v1(
            '71d30000-0000-4000-8000-000000000001',
            replacement_row.replacement_snapshot_id
          );

        IF (SELECT count(*) FROM original_region_replacement_receipt) <> 1
          OR receipt - ARRAY[
            'replacement_contract_id', 'replacement_request_id',
            'project_id', 'release_lineage_id', 'report_id', 'report_version',
            'superseded_snapshot_id', 'replacement_snapshot_id',
            'replacement_reason_code', 'declared_at_utc', 'result_status'
          ] <> '{}'::jsonb
          OR NOT receipt ?& ARRAY[
            'replacement_contract_id', 'replacement_request_id',
            'project_id', 'release_lineage_id', 'report_id', 'report_version',
            'superseded_snapshot_id', 'replacement_snapshot_id',
            'replacement_reason_code', 'declared_at_utc', 'result_status'
          ]
          OR receipt->>'replacement_contract_id' IS DISTINCT FROM
            'original_region_management_report_snapshot_replacement_v1'
          OR receipt->>'replacement_request_id' IS DISTINCT FROM
            '71da0000-0000-4000-8000-000000000001'
          OR receipt->>'project_id' IS DISTINCT FROM
            '71d30000-0000-4000-8000-000000000001'
          OR receipt->>'release_lineage_id' IS DISTINCT FROM
            'management-original-region-report:contact_sessions_by_original_region_two_periods'
          OR receipt->>'report_id' IS DISTINCT FROM
            'contact_sessions_by_original_region_two_periods'
          OR receipt->>'report_version' IS DISTINCT FROM '1'
          OR receipt->>'replacement_reason_code' IS DISTINCT FROM
            'late_accepted_data'
          OR receipt->>'result_status' IS DISTINCT FROM 'completed'
          OR receipt->>'superseded_snapshot_id' IS DISTINCT FROM (
            SELECT first_snapshot_id::text FROM original_region_replacement_input
          )
          OR receipt->>'replacement_snapshot_id' IS DISTINCT FROM (
            SELECT second_snapshot_id::text FROM original_region_replacement_input
          )
          OR receipt::text ~*
            '\"(protected_report|period_results|cells|value_count|contact_id|contributor|phone|email|raw_answer)\"[[:space:]]*:'
          OR replacement_row.requested_by_app_user_id IS DISTINCT FROM
            '71d10000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.organization_workspace_id IS DISTINCT FROM
            '71d20000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.organization_membership_id IS DISTINCT FROM
            '71d40000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.project_membership_id IS DISTINCT FROM
            '71d50000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.capability_grant_id IS DISTINCT FROM
            '71d60000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.capability_id IS DISTINCT FROM
            'release_management_reports'
          OR replacement_row.project_id::text IS DISTINCT FROM
            receipt->>'project_id'
          OR replacement_row.release_lineage_id IS DISTINCT FROM
            receipt->>'release_lineage_id'
          OR replacement_row.report_id IS DISTINCT FROM receipt->>'report_id'
          OR replacement_row.report_version::text IS DISTINCT FROM
            receipt->>'report_version'
          OR replacement_row.superseded_snapshot_id::text IS DISTINCT FROM
            receipt->>'superseded_snapshot_id'
          OR replacement_row.replacement_snapshot_id::text IS DISTINCT FROM
            receipt->>'replacement_snapshot_id'
          OR replacement_row.replacement_reason_code IS DISTINCT FROM
            receipt->>'replacement_reason_code'
          OR to_char(
            replacement_row.declared_at_utc AT TIME ZONE 'UTC',
            'YYYY-MM-DD\"T\"HH24:MI:SS.MS\"Z\"'
          ) IS DISTINCT FROM receipt->>'declared_at_utc'
          OR replacement_row.authorization_reference_at_utc IS DISTINCT FROM
            replacement_row.declared_at_utc
          OR NOT isfinite(replacement_row.declared_at_utc)
          OR replacement_row.result_document IS DISTINCT FROM receipt
          OR (SELECT count(*)
              FROM app_private.management_report_release_request_claims
              WHERE release_request_id =
                  '71da0000-0000-4000-8000-000000000001'::uuid
                AND release_family_id =
                  'original_region_management_report_snapshot_replacement') <> 1
          OR (SELECT count(*)
              FROM app_private.management_original_region_report_snapshot_replacements) <> 1
          OR first_lifecycle - ARRAY[
            'lifecycle_contract_id', 'project_id', 'snapshot_id',
            'lifecycle_status', 'replacement_snapshot_id'
          ] <> '{}'::jsonb
          OR second_lifecycle - ARRAY[
            'lifecycle_contract_id', 'project_id', 'snapshot_id',
            'lifecycle_status', 'replacement_snapshot_id'
          ] <> '{}'::jsonb
          OR NOT first_lifecycle ?& ARRAY[
            'lifecycle_contract_id', 'project_id', 'snapshot_id',
            'lifecycle_status', 'replacement_snapshot_id'
          ]
          OR NOT second_lifecycle ?& ARRAY[
            'lifecycle_contract_id', 'project_id', 'snapshot_id',
            'lifecycle_status', 'replacement_snapshot_id'
          ]
          OR first_lifecycle->>'lifecycle_contract_id' IS DISTINCT FROM
            'original_region_management_report_snapshot_lifecycle_v1'
          OR second_lifecycle->>'lifecycle_contract_id' IS DISTINCT FROM
            first_lifecycle->>'lifecycle_contract_id'
          OR first_lifecycle->>'project_id' IS DISTINCT FROM
            '71d30000-0000-4000-8000-000000000001'
          OR second_lifecycle->>'project_id' IS DISTINCT FROM
            first_lifecycle->>'project_id'
          OR first_lifecycle->>'snapshot_id' IS DISTINCT FROM
            replacement_row.superseded_snapshot_id::text
          OR second_lifecycle->>'snapshot_id' IS DISTINCT FROM
            replacement_row.replacement_snapshot_id::text
          OR first_lifecycle->>'lifecycle_status' IS DISTINCT FROM 'superseded'
          OR first_lifecycle->>'replacement_snapshot_id' IS DISTINCT FROM
            replacement_row.replacement_snapshot_id::text
          OR second_lifecycle->>'lifecycle_status' IS DISTINCT FROM 'active'
          OR second_lifecycle->'replacement_snapshot_id' <> 'null'::jsonb
          OR (first_lifecycle::text || second_lifecycle::text) ~*
            '\"(protected_report|period_results|cells|value_count|contact_id|contributor|phone|email|raw_answer)\"[[:space:]]*:'
          OR (SELECT count(*) FROM app_private.management_report_snapshots) <> 2
          OR (SELECT count(*)
              FROM app_private.management_original_region_report_release_attempts) <> 2
          OR (SELECT count(*) FROM original_region_replacement_history_bytes) <> 6
          OR EXISTS (
            SELECT 1
            FROM original_region_replacement_history_bytes AS saved
            LEFT JOIN LATERAL (
              SELECT to_jsonb(snapshot.*) AS current_bytes
              FROM app_private.management_report_snapshots AS snapshot
              WHERE saved.entity_kind = 'snapshot'
                AND snapshot.snapshot_id = saved.entity_id
              UNION ALL
              SELECT to_jsonb(attempt.*)
              FROM app_private.management_original_region_report_release_attempts
                AS attempt
              WHERE saved.entity_kind = 'attempt'
                AND attempt.release_request_id = saved.entity_id
              UNION ALL
              SELECT to_jsonb(claim.*)
              FROM app_private.management_report_release_request_claims AS claim
              WHERE saved.entity_kind = 'claim'
                AND claim.release_request_id = saved.entity_id
            ) AS current_row ON true
            WHERE current_row.current_bytes IS DISTINCT FROM saved.entity_bytes
          )
        THEN
          RAISE EXCEPTION '0072 original-region replacement receipt drift';
        END IF;
      END
      \$written\$;
      SELECT receipt::text FROM original_region_replacement_receipt;
    "
)"
if [[ "$(printf '%s\n' "${original_region_replacement_first_write}" \
  | awk '/^\{.*\}$/ { count++ } END { print count+0 }')" -ne 1 ]] \
  || [[ "${original_region_replacement_first_write}" != \
    *'"result_status": "completed"'* ]]; then
  echo '0072 replacement writer 没有返回唯一完整十一字段 receipt。' >&2
  printf '%s\n' "${original_region_replacement_first_write}" >&2
  exit 1
fi
original_region_replacement_after_first_write="$(
  docker exec "${container_name}" pg_dump \
    "${original_region_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7171717171717171717171717171717171717171717171717171717171717171
)"
original_region_replacement_exact_replay="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${original_region_replacement_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      CREATE TEMP TABLE original_region_replacement_replay_input AS
      SELECT
        (SELECT released_snapshot_id
         FROM app_private.management_original_region_report_release_attempts
         WHERE release_request_id =
           '71d90000-0000-4000-8000-000000000001'::uuid)
          AS first_snapshot_id,
        (SELECT released_snapshot_id
         FROM app_private.management_original_region_report_release_attempts
         WHERE release_request_id =
           '71d90000-0000-4000-8000-000000000002'::uuid)
          AS second_snapshot_id;
      GRANT SELECT ON original_region_replacement_replay_input
        TO tongxingzhe_management_report_snapshot_lifecycle_writer;
      SET ROLE tongxingzhe_management_report_snapshot_lifecycle_writer;
      SELECT app_private.declare_management_original_region_snapshot_replacement_v1(
        '71da0000-0000-4000-8000-000000000001',
        '71d10000-0000-4000-8000-000000000001',
        '71d30000-0000-4000-8000-000000000001',
        first_snapshot_id,
        second_snapshot_id,
        'late_accepted_data'
      )::text
      FROM original_region_replacement_replay_input;
      RESET ROLE;
    "
)"
if [[ "${original_region_replacement_exact_replay}" != \
  "${original_region_replacement_first_write}" ]]; then
  echo '0072 original-region replacement exact replay 未返回原 receipt。' >&2
  exit 1
fi
original_region_replacement_after_exact_replay="$(
  docker exec "${container_name}" pg_dump \
    "${original_region_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7171717171717171717171717171717171717171717171717171717171717171
)"
if [[ "${original_region_replacement_after_first_write}" != \
  "${original_region_replacement_after_exact_replay}" ]]; then
  echo '0072 original-region replacement exact replay 改写了业务数据。' >&2
  exit 1
fi
original_region_replacement_baseline_replay="$(
  docker exec \
    --env DATABASE_URL="${original_region_replacement_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/original-region-replacement-baseline-migrations \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh \
    2>&1
)"
original_region_replacement_baseline_verified_count="$(
  printf '%s\n' "${original_region_replacement_baseline_replay}" \
    | awk '/^已验证 .*（无需重复执行）$/ { count++ } END { print count+0 }'
)"
if [[ "${original_region_replacement_baseline_verified_count}" -ne 70 ]] \
  || [[ "${original_region_replacement_baseline_replay}" == *'已执行 '* ]]; then
  echo '0001..0071 重复 migrations 没有全部命中 checksum skip。' >&2
  printf '%s\n' "${original_region_replacement_baseline_replay}" >&2
  exit 1
fi
printf '%s\n' "${original_region_replacement_baseline_replay}"
original_region_replacement_migration_replay="$(
  docker exec \
    --env DATABASE_URL="${original_region_replacement_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/original-region-replacement-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${original_region_replacement_migration_replay}" != \
  *'已验证 0072_management_original_region_report_snapshot_replacements（无需重复执行）'* ]] \
  || [[ "${original_region_replacement_migration_replay}" == *'已执行 '* ]]; then
  echo '0072 重复 migration 没有命中 checksum skip。' >&2
  printf '%s\n' "${original_region_replacement_migration_replay}" >&2
  exit 1
fi
printf '%s\n' "${original_region_replacement_migration_replay}"
original_region_replacement_after_migration_replay="$(
  docker exec "${container_name}" pg_dump \
    "${original_region_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7171717171717171717171717171717171717171717171717171717171717171
)"
if [[ "${original_region_replacement_after_exact_replay}" != \
  "${original_region_replacement_after_migration_replay}" ]]; then
  echo '重复 0072 migration 改写 original-region replacement 业务快照。' >&2
  exit 1
fi
echo '0071→0072 旧 original-region 快照替代、exact replay 与 checksum 幂等：通过。'

echo '验证 0079→0080 升级保留旧批准 current-city 快照，并可登记替代。'
docker exec "${container_name}" createdb \
  -U postgres \
  "${current_city_replacement_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/current-city-replacement-baseline-migrations \
      /tmp/current-city-replacement-upgrade-only && \
   find /workspace/backend/database/migrations \
     -maxdepth 1 -type f \
     \( -name '000[1-9]_*.sql' \
        -o -name '00[1-7][0-9]_*.sql' \) \
     -exec cp {} /tmp/current-city-replacement-baseline-migrations/ \; && \
   test \"\$(find /tmp/current-city-replacement-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 78 && \
   cp /workspace/backend/database/migrations/0080_*.sql \
     /tmp/current-city-replacement-upgrade-only/ && \
   test \"\$(find /tmp/current-city-replacement-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${current_city_replacement_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/current-city-replacement-baseline-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres \
  -d "${current_city_replacement_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$baseline\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 78
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM
            '0079_runtime_authorized_management_follow_up_consent_ratio_snapshot_directory'
        OR to_regclass(
          'app_private.management_current_city_report_snapshot_replacements'
        ) IS NOT NULL
        OR EXISTS (
          SELECT 1
          FROM pg_catalog.pg_policies
          WHERE schemaname = 'app_private'
            AND tablename = 'management_report_snapshots'
            AND policyname =
              'management_current_city_snapshot_replacement_read_scope'
        )
        OR to_regprocedure(
          'app_private.current_city_snapshot_replacement_provenance_v1(uuid,uuid)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.management_current_city_snapshot_has_trusted_provenance_v1(uuid,uuid)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.validate_management_current_city_snapshot_replacement_v1()'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.declare_management_current_city_snapshot_replacement_v1(uuid,uuid,uuid,uuid,uuid,text)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.read_management_current_city_report_snapshot_lifecycle_v1(uuid,uuid)'
        ) IS NOT NULL
        OR EXISTS (
          SELECT 1
          FROM pg_catalog.pg_constraint AS constraint_row
          WHERE constraint_row.conrelid =
            'app_private.management_report_release_request_claims'::regclass
            AND constraint_row.contype = 'c'
            AND pg_catalog.pg_get_constraintdef(constraint_row.oid) LIKE
              '%current_city_management_report_snapshot_replacement%'
        )
      THEN
        RAISE EXCEPTION '0079 current-city replacement upgrade baseline drift';
      END IF;
    END
    \$baseline\$;
  " \
  >/dev/null
current_city_replacement_release_receipts="$(
  docker exec \
    --workdir /workspace \
    "${container_name}" \
    psql \
    -U postgres \
    -d "${current_city_replacement_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --file /workspace/backend/database/fixtures/upgrade/0079_management_current_city_report_snapshot_replacement_live.sql
)"
if [[ "$(printf '%s\n' "${current_city_replacement_release_receipts}" \
  | awk '/^\{.*\}$/ { count++ } END { print count+0 }')" -ne 2 ]] \
  || [[ "${current_city_replacement_release_receipts}" != \
    *'"result_status": "approved_baseline"'* ]] \
  || [[ "${current_city_replacement_release_receipts}" != \
    *'"result_status": "approved"'* ]]; then
  echo '0079 旧 writer 没有返回两份 approved value-free release receipts。' >&2
  printf '%s\n' "${current_city_replacement_release_receipts}" >&2
  exit 1
fi
current_city_replacement_before_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${current_city_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.management_current_city_report_snapshot_replacements \
    --restrict-key=7979797979797979797979797979797979797979797979797979797979797979
)"
docker exec \
  --env DATABASE_URL="${current_city_replacement_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/current-city-replacement-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
current_city_replacement_after_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${current_city_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.management_current_city_report_snapshot_replacements \
    --restrict-key=7979797979797979797979797979797979797979797979797979797979797979
)"
if [[ "${current_city_replacement_before_upgrade}" != \
  "${current_city_replacement_after_upgrade}" ]]; then
  echo '0080 升级改写了旧 current-city 发布历史或其他业务数据。' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres \
  -d "${current_city_replacement_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$empty\$
    BEGIN
      IF (SELECT count(*)
          FROM app_private.management_current_city_report_snapshot_replacements) <> 0
      THEN
        RAISE EXCEPTION '0080 replacement table is not empty after upgrade';
      END IF;
    END
    \$empty\$;
  " \
  >/dev/null
current_city_replacement_first_write="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${current_city_replacement_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SET TIME ZONE 'UTC';
      CREATE TEMP TABLE current_city_replacement_input AS
      SELECT
        (SELECT released_snapshot_id
         FROM app_private.management_current_city_report_release_attempts
         WHERE release_request_id =
           '79d90000-0000-4000-8000-000000000001'::uuid)
          AS first_snapshot_id,
        (SELECT released_snapshot_id
         FROM app_private.management_current_city_report_release_attempts
         WHERE release_request_id =
           '79d90000-0000-4000-8000-000000000002'::uuid)
          AS second_snapshot_id;
      CREATE TEMP TABLE current_city_replacement_history_bytes AS
      SELECT 'snapshot'::text AS entity_kind,
        snapshot_id AS entity_id,
        to_jsonb(snapshot.*) AS entity_bytes
      FROM app_private.management_report_snapshots AS snapshot
      WHERE snapshot_id IN (
        SELECT first_snapshot_id FROM current_city_replacement_input
        UNION ALL
        SELECT second_snapshot_id FROM current_city_replacement_input
      )
      UNION ALL
      SELECT 'attempt', release_request_id, to_jsonb(attempt.*)
      FROM app_private.management_current_city_report_release_attempts
        AS attempt
      WHERE release_request_id IN (
        '79d90000-0000-4000-8000-000000000001',
        '79d90000-0000-4000-8000-000000000002'
      )
      UNION ALL
      SELECT 'claim', release_request_id, to_jsonb(claim.*)
      FROM app_private.management_report_release_request_claims AS claim
      WHERE release_request_id IN (
        '79d90000-0000-4000-8000-000000000001',
        '79d90000-0000-4000-8000-000000000002'
      );
      CREATE TEMP TABLE current_city_replacement_receipt (receipt jsonb NOT NULL);
      GRANT SELECT ON current_city_replacement_input
        TO tongxingzhe_management_report_snapshot_lifecycle_writer;
      GRANT ALL ON current_city_replacement_receipt
        TO tongxingzhe_management_report_snapshot_lifecycle_writer;
    " \
    --command="
      SET ROLE tongxingzhe_management_report_snapshot_lifecycle_writer;
      INSERT INTO current_city_replacement_receipt
      SELECT app_private.declare_management_current_city_snapshot_replacement_v1(
        '79da0000-0000-4000-8000-000000000001',
        '79d10000-0000-4000-8000-000000000001',
        '79d30000-0000-4000-8000-000000000001',
        first_snapshot_id,
        second_snapshot_id,
        'late_accepted_data'
      )
      FROM current_city_replacement_input;
      RESET ROLE;
      DO \$written\$
      DECLARE
        receipt jsonb := (
          SELECT current_city_replacement_receipt.receipt
          FROM current_city_replacement_receipt
        );
        replacement_row
          app_private.management_current_city_report_snapshot_replacements%ROWTYPE;
        first_lifecycle jsonb;
        second_lifecycle jsonb;
      BEGIN
        SELECT * INTO STRICT replacement_row
        FROM app_private.management_current_city_report_snapshot_replacements
        WHERE replacement_request_id =
          '79da0000-0000-4000-8000-000000000001'::uuid;
        first_lifecycle :=
          app_private.read_management_current_city_report_snapshot_lifecycle_v1(
            '79d30000-0000-4000-8000-000000000001',
            replacement_row.superseded_snapshot_id
          );
        second_lifecycle :=
          app_private.read_management_current_city_report_snapshot_lifecycle_v1(
            '79d30000-0000-4000-8000-000000000001',
            replacement_row.replacement_snapshot_id
          );

        IF (SELECT count(*) FROM current_city_replacement_receipt) <> 1
          OR receipt - ARRAY[
            'replacement_contract_id', 'replacement_request_id',
            'project_id', 'release_lineage_id', 'report_id', 'report_version',
            'superseded_snapshot_id', 'replacement_snapshot_id',
            'replacement_reason_code', 'declared_at_utc', 'result_status'
          ] <> '{}'::jsonb
          OR NOT receipt ?& ARRAY[
            'replacement_contract_id', 'replacement_request_id',
            'project_id', 'release_lineage_id', 'report_id', 'report_version',
            'superseded_snapshot_id', 'replacement_snapshot_id',
            'replacement_reason_code', 'declared_at_utc', 'result_status'
          ]
          OR receipt->>'replacement_contract_id' IS DISTINCT FROM
            'current_city_management_report_snapshot_replacement_v1'
          OR receipt->>'replacement_request_id' IS DISTINCT FROM
            '79da0000-0000-4000-8000-000000000001'
          OR receipt->>'project_id' IS DISTINCT FROM
            '79d30000-0000-4000-8000-000000000001'
          OR receipt->>'release_lineage_id' IS DISTINCT FROM
            'management-region-report:contact_sessions_by_current_city_two_periods'
          OR receipt->>'report_id' IS DISTINCT FROM
            'contact_sessions_by_current_city_two_periods'
          OR receipt->>'report_version' IS DISTINCT FROM '1'
          OR receipt->>'replacement_reason_code' IS DISTINCT FROM
            'late_accepted_data'
          OR receipt->>'result_status' IS DISTINCT FROM 'completed'
          OR receipt->>'superseded_snapshot_id' IS DISTINCT FROM (
            SELECT first_snapshot_id::text FROM current_city_replacement_input
          )
          OR receipt->>'replacement_snapshot_id' IS DISTINCT FROM (
            SELECT second_snapshot_id::text FROM current_city_replacement_input
          )
          OR receipt::text ~*
            '\"(protected_report|period_results|cells|value_count|contact_id|contributor|phone|email|raw_answer)\"[[:space:]]*:'
          OR replacement_row.requested_by_app_user_id IS DISTINCT FROM
            '79d10000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.organization_workspace_id IS DISTINCT FROM
            '79d20000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.organization_membership_id IS DISTINCT FROM
            '79d40000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.project_membership_id IS DISTINCT FROM
            '79d50000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.capability_grant_id IS DISTINCT FROM
            '79d60000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.capability_id IS DISTINCT FROM
            'release_management_reports'
          OR replacement_row.project_id::text IS DISTINCT FROM
            receipt->>'project_id'
          OR replacement_row.release_lineage_id IS DISTINCT FROM
            receipt->>'release_lineage_id'
          OR replacement_row.report_id IS DISTINCT FROM receipt->>'report_id'
          OR replacement_row.report_version::text IS DISTINCT FROM
            receipt->>'report_version'
          OR replacement_row.superseded_snapshot_id::text IS DISTINCT FROM
            receipt->>'superseded_snapshot_id'
          OR replacement_row.replacement_snapshot_id::text IS DISTINCT FROM
            receipt->>'replacement_snapshot_id'
          OR replacement_row.replacement_reason_code IS DISTINCT FROM
            receipt->>'replacement_reason_code'
          OR to_char(
            replacement_row.declared_at_utc AT TIME ZONE 'UTC',
            'YYYY-MM-DD\"T\"HH24:MI:SS.MS\"Z\"'
          ) IS DISTINCT FROM receipt->>'declared_at_utc'
          OR replacement_row.authorization_reference_at_utc IS DISTINCT FROM
            replacement_row.declared_at_utc
          OR NOT isfinite(replacement_row.declared_at_utc)
          OR replacement_row.result_document IS DISTINCT FROM receipt
          OR (SELECT count(*)
              FROM app_private.management_report_release_request_claims
              WHERE release_request_id =
                  '79da0000-0000-4000-8000-000000000001'::uuid
                AND release_family_id =
                  'current_city_management_report_snapshot_replacement') <> 1
          OR (SELECT count(*)
              FROM app_private.management_current_city_report_snapshot_replacements) <> 1
          OR first_lifecycle - ARRAY[
            'lifecycle_contract_id', 'project_id', 'snapshot_id',
            'lifecycle_status', 'replacement_snapshot_id'
          ] <> '{}'::jsonb
          OR second_lifecycle - ARRAY[
            'lifecycle_contract_id', 'project_id', 'snapshot_id',
            'lifecycle_status', 'replacement_snapshot_id'
          ] <> '{}'::jsonb
          OR NOT first_lifecycle ?& ARRAY[
            'lifecycle_contract_id', 'project_id', 'snapshot_id',
            'lifecycle_status', 'replacement_snapshot_id'
          ]
          OR NOT second_lifecycle ?& ARRAY[
            'lifecycle_contract_id', 'project_id', 'snapshot_id',
            'lifecycle_status', 'replacement_snapshot_id'
          ]
          OR first_lifecycle->>'lifecycle_contract_id' IS DISTINCT FROM
            'current_city_management_report_snapshot_lifecycle_v1'
          OR second_lifecycle->>'lifecycle_contract_id' IS DISTINCT FROM
            first_lifecycle->>'lifecycle_contract_id'
          OR first_lifecycle->>'project_id' IS DISTINCT FROM
            '79d30000-0000-4000-8000-000000000001'
          OR second_lifecycle->>'project_id' IS DISTINCT FROM
            first_lifecycle->>'project_id'
          OR first_lifecycle->>'snapshot_id' IS DISTINCT FROM
            replacement_row.superseded_snapshot_id::text
          OR second_lifecycle->>'snapshot_id' IS DISTINCT FROM
            replacement_row.replacement_snapshot_id::text
          OR first_lifecycle->>'lifecycle_status' IS DISTINCT FROM 'superseded'
          OR first_lifecycle->>'replacement_snapshot_id' IS DISTINCT FROM
            replacement_row.replacement_snapshot_id::text
          OR second_lifecycle->>'lifecycle_status' IS DISTINCT FROM 'active'
          OR second_lifecycle->'replacement_snapshot_id' <> 'null'::jsonb
          OR (first_lifecycle::text || second_lifecycle::text) ~*
            '\"(protected_report|period_results|cells|value_count|contact_id|contributor|phone|email|raw_answer)\"[[:space:]]*:'
          OR (SELECT count(*) FROM app_private.management_report_snapshots) <> 2
          OR (SELECT count(*)
              FROM app_private.management_current_city_report_release_attempts) <> 2
          OR (SELECT count(*) FROM current_city_replacement_history_bytes) <> 6
          OR EXISTS (
            SELECT 1
            FROM current_city_replacement_history_bytes AS saved
            LEFT JOIN LATERAL (
              SELECT to_jsonb(snapshot.*) AS current_bytes
              FROM app_private.management_report_snapshots AS snapshot
              WHERE saved.entity_kind = 'snapshot'
                AND snapshot.snapshot_id = saved.entity_id
              UNION ALL
              SELECT to_jsonb(attempt.*)
              FROM app_private.management_current_city_report_release_attempts
                AS attempt
              WHERE saved.entity_kind = 'attempt'
                AND attempt.release_request_id = saved.entity_id
              UNION ALL
              SELECT to_jsonb(claim.*)
              FROM app_private.management_report_release_request_claims AS claim
              WHERE saved.entity_kind = 'claim'
                AND claim.release_request_id = saved.entity_id
            ) AS current_row ON true
            WHERE current_row.current_bytes IS DISTINCT FROM saved.entity_bytes
          )
        THEN
          RAISE EXCEPTION '0080 current-city replacement receipt drift';
        END IF;
      END
      \$written\$;
      SELECT receipt::text FROM current_city_replacement_receipt;
    "
)"
if [[ "$(printf '%s\n' "${current_city_replacement_first_write}" \
  | awk '/^\{.*\}$/ { count++ } END { print count+0 }')" -ne 1 ]] \
  || [[ "${current_city_replacement_first_write}" != \
    *'"result_status": "completed"'* ]]; then
  echo '0080 replacement writer 没有返回唯一完整十一字段 receipt。' >&2
  printf '%s\n' "${current_city_replacement_first_write}" >&2
  exit 1
fi
current_city_replacement_after_first_write="$(
  docker exec "${container_name}" pg_dump \
    "${current_city_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7979797979797979797979797979797979797979797979797979797979797979
)"
current_city_replacement_exact_replay="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${current_city_replacement_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      CREATE TEMP TABLE current_city_replacement_replay_input AS
      SELECT
        (SELECT released_snapshot_id
         FROM app_private.management_current_city_report_release_attempts
         WHERE release_request_id =
           '79d90000-0000-4000-8000-000000000001'::uuid)
          AS first_snapshot_id,
        (SELECT released_snapshot_id
         FROM app_private.management_current_city_report_release_attempts
         WHERE release_request_id =
           '79d90000-0000-4000-8000-000000000002'::uuid)
          AS second_snapshot_id;
      GRANT SELECT ON current_city_replacement_replay_input
        TO tongxingzhe_management_report_snapshot_lifecycle_writer;
      SET ROLE tongxingzhe_management_report_snapshot_lifecycle_writer;
      SELECT app_private.declare_management_current_city_snapshot_replacement_v1(
        '79da0000-0000-4000-8000-000000000001',
        '79d10000-0000-4000-8000-000000000001',
        '79d30000-0000-4000-8000-000000000001',
        first_snapshot_id,
        second_snapshot_id,
        'late_accepted_data'
      )::text
      FROM current_city_replacement_replay_input;
      RESET ROLE;
    "
)"
if [[ "${current_city_replacement_exact_replay}" != \
  "${current_city_replacement_first_write}" ]]; then
  echo '0080 current-city replacement exact replay 未返回原 receipt。' >&2
  exit 1
fi
current_city_replacement_after_exact_replay="$(
  docker exec "${container_name}" pg_dump \
    "${current_city_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7979797979797979797979797979797979797979797979797979797979797979
)"
if [[ "${current_city_replacement_after_first_write}" != \
  "${current_city_replacement_after_exact_replay}" ]]; then
  echo '0080 current-city replacement exact replay 改写了业务数据。' >&2
  exit 1
fi
current_city_replacement_baseline_replay="$(
  docker exec \
    --env DATABASE_URL="${current_city_replacement_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/current-city-replacement-baseline-migrations \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh \
    2>&1
)"
current_city_replacement_baseline_verified_count="$(
  printf '%s\n' "${current_city_replacement_baseline_replay}" \
    | awk '/^已验证 .*（无需重复执行）$/ { count++ } END { print count+0 }'
)"
if [[ "${current_city_replacement_baseline_verified_count}" -ne 78 ]] \
  || [[ "${current_city_replacement_baseline_replay}" == *'已执行 '* ]]; then
  echo '0001..0079 重复 migrations 没有全部命中 checksum skip。' >&2
  printf '%s\n' "${current_city_replacement_baseline_replay}" >&2
  exit 1
fi
printf '%s\n' "${current_city_replacement_baseline_replay}"
current_city_replacement_migration_replay="$(
  docker exec \
    --env DATABASE_URL="${current_city_replacement_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/current-city-replacement-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${current_city_replacement_migration_replay}" != \
  *'已验证 0080_management_current_city_report_snapshot_replacements（无需重复执行）'* ]] \
  || [[ "${current_city_replacement_migration_replay}" == *'已执行 '* ]]; then
  echo '0080 重复 migration 没有命中 checksum skip。' >&2
  printf '%s\n' "${current_city_replacement_migration_replay}" >&2
  exit 1
fi
printf '%s\n' "${current_city_replacement_migration_replay}"
current_city_replacement_after_migration_replay="$(
  docker exec "${container_name}" pg_dump \
    "${current_city_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7979797979797979797979797979797979797979797979797979797979797979
)"
if [[ "${current_city_replacement_after_exact_replay}" != \
  "${current_city_replacement_after_migration_replay}" ]]; then
  echo '重复 0080 migration 改写 current-city replacement 业务快照。' >&2
  exit 1
fi
echo '0079→0080 旧 current-city 快照替代、exact replay 与 checksum 幂等：通过。'


echo '验证 0081→0082 升级保留旧批准 interest 快照，并可登记替代。'
docker exec "${container_name}" createdb \
  -U postgres \
  "${interest_replacement_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/interest-replacement-baseline-migrations \
      /tmp/interest-replacement-upgrade-only && \
   find /workspace/backend/database/migrations \
     -maxdepth 1 -type f \
     \( -name '000[1-9]_*.sql' \
        -o -name '00[1-7][0-9]_*.sql' \
        -o -name '008[0-1]_*.sql' \) \
     -exec cp {} /tmp/interest-replacement-baseline-migrations/ \; && \
   test \"\$(find /tmp/interest-replacement-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 80 && \
   cp /workspace/backend/database/migrations/0082_*.sql \
     /tmp/interest-replacement-upgrade-only/ && \
   test \"\$(find /tmp/interest-replacement-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${interest_replacement_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/interest-replacement-baseline-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres \
  -d "${interest_replacement_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$baseline\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 80
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM
            '0081_authorized_management_deidentified_location_anomaly_read'
        OR to_regclass(
          'app_private.management_interest_report_snapshot_replacements'
        ) IS NOT NULL
        OR EXISTS (
          SELECT 1
          FROM pg_catalog.pg_policies
          WHERE schemaname = 'app_private'
            AND tablename = 'management_report_snapshots'
            AND policyname =
              'management_interest_snapshot_replacement_read_scope'
        )
        OR to_regprocedure(
          'app_private.interest_snapshot_replacement_provenance_v1(uuid,uuid)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.management_interest_snapshot_has_trusted_provenance_v1(uuid,uuid)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.validate_management_interest_snapshot_replacement_v1()'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.declare_management_interest_snapshot_replacement_v1(uuid,uuid,uuid,uuid,uuid,text)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.read_management_interest_report_snapshot_lifecycle_v1(uuid,uuid)'
        ) IS NOT NULL
        OR EXISTS (
          SELECT 1
          FROM pg_catalog.pg_constraint AS constraint_row
          WHERE constraint_row.conrelid =
            'app_private.management_report_release_request_claims'::regclass
            AND constraint_row.contype = 'c'
            AND pg_catalog.pg_get_constraintdef(constraint_row.oid) LIKE
              '%interest_management_report_snapshot_replacement%'
        )
      THEN
        RAISE EXCEPTION '0081 interest replacement upgrade baseline drift';
      END IF;
    END
    \$baseline\$;
  " \
  >/dev/null
interest_replacement_release_receipts="$(
  docker exec \
    --workdir /workspace \
    "${container_name}" \
    psql \
    -U postgres \
    -d "${interest_replacement_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --file /workspace/backend/database/fixtures/upgrade/0081_management_interest_report_snapshot_replacement_live.sql
)"
if [[ "$(printf '%s\n' "${interest_replacement_release_receipts}" \
  | awk '/^\{.*\}$/ { count++ } END { print count+0 }')" -ne 2 ]] \
  || [[ "${interest_replacement_release_receipts}" != \
    *'"result_status": "approved_baseline"'* ]] \
  || [[ "${interest_replacement_release_receipts}" != \
    *'"result_status": "approved"'* ]]; then
  echo '0081 旧 writer 没有返回两份 approved value-free release receipts。' >&2
  printf '%s\n' "${interest_replacement_release_receipts}" >&2
  exit 1
fi
interest_replacement_before_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${interest_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.management_interest_report_snapshot_replacements \
    --restrict-key=8181818181818181818181818181818181818181818181818181818181818181
)"
docker exec \
  --env DATABASE_URL="${interest_replacement_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/interest-replacement-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
interest_replacement_after_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${interest_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.management_interest_report_snapshot_replacements \
    --restrict-key=8181818181818181818181818181818181818181818181818181818181818181
)"
if [[ "${interest_replacement_before_upgrade}" != \
  "${interest_replacement_after_upgrade}" ]]; then
  echo '0082 升级改写了旧 interest 发布历史或其他业务数据。' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres \
  -d "${interest_replacement_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$empty\$
    BEGIN
      IF (SELECT count(*)
          FROM app_private.management_interest_report_snapshot_replacements) <> 0
      THEN
        RAISE EXCEPTION '0082 replacement table is not empty after upgrade';
      END IF;
    END
    \$empty\$;
  " \
  >/dev/null
interest_replacement_first_write="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${interest_replacement_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SET TIME ZONE 'UTC';
      CREATE TEMP TABLE interest_replacement_input AS
      SELECT
        (SELECT released_snapshot_id
         FROM app_private.management_interest_report_release_attempts
         WHERE release_request_id =
           '81d90000-0000-4000-8000-000000000001'::uuid)
          AS first_snapshot_id,
        (SELECT released_snapshot_id
         FROM app_private.management_interest_report_release_attempts
         WHERE release_request_id =
           '81d90000-0000-4000-8000-000000000002'::uuid)
          AS second_snapshot_id;
      CREATE TEMP TABLE interest_replacement_history_bytes AS
      SELECT 'snapshot'::text AS entity_kind,
        snapshot_id AS entity_id,
        to_jsonb(snapshot.*) AS entity_bytes
      FROM app_private.management_report_snapshots AS snapshot
      WHERE snapshot_id IN (
        SELECT first_snapshot_id FROM interest_replacement_input
        UNION ALL
        SELECT second_snapshot_id FROM interest_replacement_input
      )
      UNION ALL
      SELECT 'attempt', release_request_id, to_jsonb(attempt.*)
      FROM app_private.management_interest_report_release_attempts
        AS attempt
      WHERE release_request_id IN (
        '81d90000-0000-4000-8000-000000000001',
        '81d90000-0000-4000-8000-000000000002'
      )
      UNION ALL
      SELECT 'claim', release_request_id, to_jsonb(claim.*)
      FROM app_private.management_report_release_request_claims AS claim
      WHERE release_request_id IN (
        '81d90000-0000-4000-8000-000000000001',
        '81d90000-0000-4000-8000-000000000002'
      );
      CREATE TEMP TABLE interest_replacement_receipt (receipt jsonb NOT NULL);
      GRANT SELECT ON interest_replacement_input
        TO tongxingzhe_management_report_snapshot_lifecycle_writer;
      GRANT ALL ON interest_replacement_receipt
        TO tongxingzhe_management_report_snapshot_lifecycle_writer;
    " \
    --command="
      SET ROLE tongxingzhe_management_report_snapshot_lifecycle_writer;
      INSERT INTO interest_replacement_receipt
      SELECT app_private.declare_management_interest_snapshot_replacement_v1(
        '81da0000-0000-4000-8000-000000000001',
        '81d10000-0000-4000-8000-000000000001',
        '81d30000-0000-4000-8000-000000000001',
        first_snapshot_id,
        second_snapshot_id,
        'late_accepted_data'
      )
      FROM interest_replacement_input;
      RESET ROLE;
      DO \$written\$
      DECLARE
        receipt jsonb := (
          SELECT interest_replacement_receipt.receipt
          FROM interest_replacement_receipt
        );
        replacement_row
          app_private.management_interest_report_snapshot_replacements%ROWTYPE;
        first_lifecycle jsonb;
        second_lifecycle jsonb;
      BEGIN
        SELECT * INTO STRICT replacement_row
        FROM app_private.management_interest_report_snapshot_replacements
        WHERE replacement_request_id =
          '81da0000-0000-4000-8000-000000000001'::uuid;
        first_lifecycle :=
          app_private.read_management_interest_report_snapshot_lifecycle_v1(
            '81d30000-0000-4000-8000-000000000001',
            replacement_row.superseded_snapshot_id
          );
        second_lifecycle :=
          app_private.read_management_interest_report_snapshot_lifecycle_v1(
            '81d30000-0000-4000-8000-000000000001',
            replacement_row.replacement_snapshot_id
          );

        IF (SELECT count(*) FROM interest_replacement_receipt) <> 1
          OR receipt - ARRAY[
            'replacement_contract_id', 'replacement_request_id',
            'project_id', 'release_lineage_id', 'report_id', 'report_version',
            'superseded_snapshot_id', 'replacement_snapshot_id',
            'replacement_reason_code', 'declared_at_utc', 'result_status'
          ] <> '{}'::jsonb
          OR NOT receipt ?& ARRAY[
            'replacement_contract_id', 'replacement_request_id',
            'project_id', 'release_lineage_id', 'report_id', 'report_version',
            'superseded_snapshot_id', 'replacement_snapshot_id',
            'replacement_reason_code', 'declared_at_utc', 'result_status'
          ]
          OR receipt->>'replacement_contract_id' IS DISTINCT FROM
            'interest_management_report_snapshot_replacement_v1'
          OR receipt->>'replacement_request_id' IS DISTINCT FROM
            '81da0000-0000-4000-8000-000000000001'
          OR receipt->>'project_id' IS DISTINCT FROM
            '81d30000-0000-4000-8000-000000000001'
          OR receipt->>'release_lineage_id' IS DISTINCT FROM
            'management-interest-report:contact_sessions_by_interest_level_two_periods'
          OR receipt->>'report_id' IS DISTINCT FROM
            'contact_sessions_by_interest_level_two_periods'
          OR receipt->>'report_version' IS DISTINCT FROM '1'
          OR receipt->>'replacement_reason_code' IS DISTINCT FROM
            'late_accepted_data'
          OR receipt->>'result_status' IS DISTINCT FROM 'completed'
          OR receipt->>'superseded_snapshot_id' IS DISTINCT FROM (
            SELECT first_snapshot_id::text FROM interest_replacement_input
          )
          OR receipt->>'replacement_snapshot_id' IS DISTINCT FROM (
            SELECT second_snapshot_id::text FROM interest_replacement_input
          )
          OR receipt::text ~*
            '\"(protected_report|period_results|ratio|coverage|contact_id|promotion_target_id|contributor|phone|email|raw_answer)\"[[:space:]]*:'
          OR replacement_row.requested_by_app_user_id IS DISTINCT FROM
            '81d10000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.organization_workspace_id IS DISTINCT FROM
            '81d20000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.organization_membership_id IS DISTINCT FROM
            '81d40000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.project_membership_id IS DISTINCT FROM
            '81d50000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.capability_grant_id IS DISTINCT FROM
            '81d60000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.capability_id IS DISTINCT FROM
            'release_management_reports'
          OR replacement_row.project_id::text IS DISTINCT FROM
            receipt->>'project_id'
          OR replacement_row.release_lineage_id IS DISTINCT FROM
            receipt->>'release_lineage_id'
          OR replacement_row.report_id IS DISTINCT FROM receipt->>'report_id'
          OR replacement_row.report_version::text IS DISTINCT FROM
            receipt->>'report_version'
          OR replacement_row.superseded_snapshot_id::text IS DISTINCT FROM
            receipt->>'superseded_snapshot_id'
          OR replacement_row.replacement_snapshot_id::text IS DISTINCT FROM
            receipt->>'replacement_snapshot_id'
          OR replacement_row.replacement_reason_code IS DISTINCT FROM
            receipt->>'replacement_reason_code'
          OR to_char(
            replacement_row.declared_at_utc AT TIME ZONE 'UTC',
            'YYYY-MM-DD\"T\"HH24:MI:SS.MS\"Z\"'
          ) IS DISTINCT FROM receipt->>'declared_at_utc'
          OR replacement_row.authorization_reference_at_utc IS DISTINCT FROM
            replacement_row.declared_at_utc
          OR NOT isfinite(replacement_row.declared_at_utc)
          OR replacement_row.result_document IS DISTINCT FROM receipt
          OR (SELECT count(*)
              FROM app_private.management_report_release_request_claims
              WHERE release_request_id =
                  '81da0000-0000-4000-8000-000000000001'::uuid
                AND release_family_id =
                  'interest_management_report_snapshot_replacement') <> 1
          OR (SELECT count(*)
              FROM app_private.management_interest_report_snapshot_replacements) <> 1
          OR first_lifecycle - ARRAY[
            'lifecycle_contract_id', 'project_id', 'snapshot_id',
            'lifecycle_status', 'replacement_snapshot_id'
          ] <> '{}'::jsonb
          OR second_lifecycle - ARRAY[
            'lifecycle_contract_id', 'project_id', 'snapshot_id',
            'lifecycle_status', 'replacement_snapshot_id'
          ] <> '{}'::jsonb
          OR NOT first_lifecycle ?& ARRAY[
            'lifecycle_contract_id', 'project_id', 'snapshot_id',
            'lifecycle_status', 'replacement_snapshot_id'
          ]
          OR NOT second_lifecycle ?& ARRAY[
            'lifecycle_contract_id', 'project_id', 'snapshot_id',
            'lifecycle_status', 'replacement_snapshot_id'
          ]
          OR first_lifecycle->>'lifecycle_contract_id' IS DISTINCT FROM
            'interest_management_report_snapshot_lifecycle_v1'
          OR second_lifecycle->>'lifecycle_contract_id' IS DISTINCT FROM
            first_lifecycle->>'lifecycle_contract_id'
          OR first_lifecycle->>'project_id' IS DISTINCT FROM
            '81d30000-0000-4000-8000-000000000001'
          OR second_lifecycle->>'project_id' IS DISTINCT FROM
            first_lifecycle->>'project_id'
          OR first_lifecycle->>'snapshot_id' IS DISTINCT FROM
            replacement_row.superseded_snapshot_id::text
          OR second_lifecycle->>'snapshot_id' IS DISTINCT FROM
            replacement_row.replacement_snapshot_id::text
          OR first_lifecycle->>'lifecycle_status' IS DISTINCT FROM 'superseded'
          OR first_lifecycle->>'replacement_snapshot_id' IS DISTINCT FROM
            replacement_row.replacement_snapshot_id::text
          OR second_lifecycle->>'lifecycle_status' IS DISTINCT FROM 'active'
          OR second_lifecycle->'replacement_snapshot_id' <> 'null'::jsonb
          OR (first_lifecycle::text || second_lifecycle::text) ~*
            '\"(protected_report|period_results|ratio|coverage|contact_id|promotion_target_id|contributor|phone|email|raw_answer)\"[[:space:]]*:'
          OR (SELECT count(*) FROM app_private.management_report_snapshots) <> 2
          OR (SELECT count(*)
              FROM app_private.management_interest_report_release_attempts) <> 2
          OR (SELECT count(*) FROM interest_replacement_history_bytes) <> 6
          OR EXISTS (
            SELECT 1
            FROM interest_replacement_history_bytes AS saved
            LEFT JOIN LATERAL (
              SELECT to_jsonb(snapshot.*) AS current_bytes
              FROM app_private.management_report_snapshots AS snapshot
              WHERE saved.entity_kind = 'snapshot'
                AND snapshot.snapshot_id = saved.entity_id
              UNION ALL
              SELECT to_jsonb(attempt.*)
              FROM app_private.management_interest_report_release_attempts
                AS attempt
              WHERE saved.entity_kind = 'attempt'
                AND attempt.release_request_id = saved.entity_id
              UNION ALL
              SELECT to_jsonb(claim.*)
              FROM app_private.management_report_release_request_claims AS claim
              WHERE saved.entity_kind = 'claim'
                AND claim.release_request_id = saved.entity_id
            ) AS current_row ON true
            WHERE current_row.current_bytes IS DISTINCT FROM saved.entity_bytes
          )
        THEN
          RAISE EXCEPTION '0082 interest replacement receipt drift';
        END IF;
      END
      \$written\$;
      SELECT receipt::text FROM interest_replacement_receipt;
    "
)"
if [[ "$(printf '%s\n' "${interest_replacement_first_write}" \
  | awk '/^\{.*\}$/ { count++ } END { print count+0 }')" -ne 1 ]] \
  || [[ "${interest_replacement_first_write}" != \
    *'"result_status": "completed"'* ]]; then
  echo '0082 replacement writer 没有返回唯一完整十一字段 receipt。' >&2
  printf '%s\n' "${interest_replacement_first_write}" >&2
  exit 1
fi
interest_replacement_after_first_write="$(
  docker exec "${container_name}" pg_dump \
    "${interest_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=8181818181818181818181818181818181818181818181818181818181818181
)"
interest_replacement_exact_replay="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${interest_replacement_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      CREATE TEMP TABLE interest_replacement_replay_input AS
      SELECT
        (SELECT released_snapshot_id
         FROM app_private.management_interest_report_release_attempts
         WHERE release_request_id =
           '81d90000-0000-4000-8000-000000000001'::uuid)
          AS first_snapshot_id,
        (SELECT released_snapshot_id
         FROM app_private.management_interest_report_release_attempts
         WHERE release_request_id =
           '81d90000-0000-4000-8000-000000000002'::uuid)
          AS second_snapshot_id;
      GRANT SELECT ON interest_replacement_replay_input
        TO tongxingzhe_management_report_snapshot_lifecycle_writer;
      SET ROLE tongxingzhe_management_report_snapshot_lifecycle_writer;
      SELECT app_private.declare_management_interest_snapshot_replacement_v1(
        '81da0000-0000-4000-8000-000000000001',
        '81d10000-0000-4000-8000-000000000001',
        '81d30000-0000-4000-8000-000000000001',
        first_snapshot_id,
        second_snapshot_id,
        'late_accepted_data'
      )::text
      FROM interest_replacement_replay_input;
      RESET ROLE;
    "
)"
if [[ "${interest_replacement_exact_replay}" != \
  "${interest_replacement_first_write}" ]]; then
  echo '0082 interest replacement exact replay 未返回原 receipt。' >&2
  exit 1
fi
interest_replacement_after_exact_replay="$(
  docker exec "${container_name}" pg_dump \
    "${interest_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=8181818181818181818181818181818181818181818181818181818181818181
)"
if [[ "${interest_replacement_after_first_write}" != \
  "${interest_replacement_after_exact_replay}" ]]; then
  echo '0082 interest replacement exact replay 改写了业务数据。' >&2
  exit 1
fi
interest_replacement_baseline_replay="$(
  docker exec \
    --env DATABASE_URL="${interest_replacement_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/interest-replacement-baseline-migrations \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh \
    2>&1
)"
interest_replacement_baseline_verified_count="$(
  printf '%s\n' "${interest_replacement_baseline_replay}" \
    | awk '/^已验证 .*（无需重复执行）$/ { count++ } END { print count+0 }'
)"
if [[ "${interest_replacement_baseline_verified_count}" -ne 80 ]] \
  || [[ "${interest_replacement_baseline_replay}" == *'已执行 '* ]]; then
  echo '0001..0081 重复 migrations 没有全部命中 checksum skip。' >&2
  printf '%s\n' "${interest_replacement_baseline_replay}" >&2
  exit 1
fi
printf '%s\n' "${interest_replacement_baseline_replay}"
interest_replacement_migration_replay="$(
  docker exec \
    --env DATABASE_URL="${interest_replacement_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/interest-replacement-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${interest_replacement_migration_replay}" != \
  *'已验证 0082_management_interest_report_snapshot_replacements（无需重复执行）'* ]] \
  || [[ "${interest_replacement_migration_replay}" == *'已执行 '* ]]; then
  echo '0082 重复 migration 没有命中 checksum skip。' >&2
  printf '%s\n' "${interest_replacement_migration_replay}" >&2
  exit 1
fi
printf '%s\n' "${interest_replacement_migration_replay}"
interest_replacement_after_migration_replay="$(
  docker exec "${container_name}" pg_dump \
    "${interest_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=8181818181818181818181818181818181818181818181818181818181818181
)"
if [[ "${interest_replacement_after_exact_replay}" != \
  "${interest_replacement_after_migration_replay}" ]]; then
  echo '重复 0082 migration 改写 interest replacement 业务快照。' >&2
  exit 1
fi
echo '0081→0082 旧 interest 快照替代、exact replay 与 checksum 幂等：通过。'

echo '验证 0082→0083 升级保留旧批准同意占比快照，并可在停用后登记替代。'
docker exec "${container_name}" createdb \
  -U postgres \
  "${consent_replacement_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/consent-replacement-baseline-migrations \
      /tmp/consent-replacement-upgrade-only && \
   find /workspace/backend/database/migrations \
     -maxdepth 1 -type f \
     \( -name '000[1-9]_*.sql' \
        -o -name '00[1-7][0-9]_*.sql' \
        -o -name '008[0-2]_*.sql' \) \
     -exec cp {} /tmp/consent-replacement-baseline-migrations/ \; && \
   test \"\$(find /tmp/consent-replacement-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 81 && \
   cp /workspace/backend/database/migrations/0083_*.sql \
     /tmp/consent-replacement-upgrade-only/ && \
   test \"\$(find /tmp/consent-replacement-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${consent_replacement_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/consent-replacement-baseline-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres \
  -d "${consent_replacement_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$baseline\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 81
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM
            '0082_management_interest_report_snapshot_replacements'
        OR to_regclass(
          'app_private.management_follow_up_consent_ratio_report_snapshot_replacements'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.follow_up_consent_ratio_snapshot_replacement_provenance_v1(uuid,uuid)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.management_follow_up_consent_snapshot_has_trusted_provenance_v1(uuid,uuid)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.validate_management_follow_up_consent_snapshot_replacement_v1()'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.declare_management_follow_up_consent_snapshot_replacement_v1(uuid,uuid,uuid,uuid,uuid,text)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.read_management_follow_up_consent_snapshot_lifecycle_v1(uuid,uuid)'
        ) IS NOT NULL
      THEN
        RAISE EXCEPTION '0082 consent replacement upgrade baseline drift';
      END IF;
    END
    \$baseline\$;
  " \
  >/dev/null
consent_replacement_release_receipts="$(
  docker exec \
    --workdir /workspace \
    "${container_name}" \
    psql \
    -U postgres \
    -d "${consent_replacement_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --file /workspace/backend/database/fixtures/upgrade/0082_management_follow_up_consent_ratio_snapshot_replacement_live.sql
)"
if [[ "$(printf '%s\n' "${consent_replacement_release_receipts}" \
  | awk '/^\{.*\}$/ { count++ } END { print count+0 }')" -ne 2 ]] \
  || [[ "${consent_replacement_release_receipts}" != \
    *'"result_status": "approved_baseline"'* ]] \
  || [[ "${consent_replacement_release_receipts}" != \
    *'"result_status": "approved"'* ]]; then
  echo '0082 旧 writer 没有返回两份 approved value-free release receipts。' >&2
  printf '%s\n' "${consent_replacement_release_receipts}" >&2
  exit 1
fi
consent_replacement_before_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${consent_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.management_follow_up_consent_ratio_report_snapshot_replacements \
    --restrict-key=8282828282828282828282828282828282828282828282828282828282828282
)"
docker exec \
  --env DATABASE_URL="${consent_replacement_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/consent-replacement-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
consent_replacement_after_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${consent_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.management_follow_up_consent_ratio_report_snapshot_replacements \
    --restrict-key=8282828282828282828282828282828282828282828282828282828282828282
)"
if [[ "${consent_replacement_before_upgrade}" != \
  "${consent_replacement_after_upgrade}" ]]; then
  echo '0083 升级改写了旧 consent-ratio 发布历史或其他业务数据。' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres \
  -d "${consent_replacement_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$empty\$
    BEGIN
      IF (SELECT count(*)
          FROM app_private.management_follow_up_consent_ratio_report_snapshot_replacements) <> 0
      THEN
        RAISE EXCEPTION '0083 replacement table is not empty after upgrade';
      END IF;
    END
    \$empty\$;
  " \
  >/dev/null
consent_replacement_first_write="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${consent_replacement_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SET TIME ZONE 'UTC';
      CREATE TEMP TABLE consent_replacement_input AS
      SELECT
        (SELECT released_snapshot_id
         FROM app_private.management_follow_up_consent_report_release_attempts
         WHERE release_request_id =
           '82d90000-0000-4000-8000-000000000001'::uuid)
          AS first_snapshot_id,
        (SELECT released_snapshot_id
         FROM app_private.management_follow_up_consent_report_release_attempts
         WHERE release_request_id =
           '82d90000-0000-4000-8000-000000000002'::uuid)
          AS second_snapshot_id;
      CREATE TEMP TABLE consent_replacement_history_bytes AS
      SELECT 'snapshot'::text AS entity_kind,
        snapshot_id AS entity_id,
        to_jsonb(snapshot.*) AS entity_bytes
      FROM app_private.management_report_snapshots AS snapshot
      WHERE snapshot_id IN (
        SELECT first_snapshot_id FROM consent_replacement_input
        UNION ALL
        SELECT second_snapshot_id FROM consent_replacement_input
      )
      UNION ALL
      SELECT 'attempt', release_request_id, to_jsonb(attempt.*)
      FROM app_private.management_follow_up_consent_report_release_attempts
        AS attempt
      WHERE release_request_id IN (
        '82d90000-0000-4000-8000-000000000001',
        '82d90000-0000-4000-8000-000000000002'
      )
      UNION ALL
      SELECT 'claim', release_request_id, to_jsonb(claim.*)
      FROM app_private.management_report_release_request_claims AS claim
      WHERE release_request_id IN (
        '82d90000-0000-4000-8000-000000000001',
        '82d90000-0000-4000-8000-000000000002'
      );
      CREATE TEMP TABLE consent_replacement_receipt (receipt jsonb NOT NULL);
      GRANT SELECT ON consent_replacement_input
        TO tongxingzhe_management_report_snapshot_lifecycle_writer;
      GRANT ALL ON consent_replacement_receipt
        TO tongxingzhe_management_report_snapshot_lifecycle_writer;
    " \
    --command="
      SET ROLE tongxingzhe_management_report_snapshot_lifecycle_writer;
      INSERT INTO consent_replacement_receipt
      SELECT app_private.declare_management_follow_up_consent_snapshot_replacement_v1(
        '82da0000-0000-4000-8000-000000000001',
        '82d10000-0000-4000-8000-000000000001',
        '82d30000-0000-4000-8000-000000000001',
        first_snapshot_id,
        second_snapshot_id,
        'late_accepted_data'
      )
      FROM consent_replacement_input;
      RESET ROLE;
      DO \$written\$
      DECLARE
        receipt jsonb := (
          SELECT consent_replacement_receipt.receipt
          FROM consent_replacement_receipt
        );
        replacement_row
          app_private.management_follow_up_consent_ratio_report_snapshot_replacements%ROWTYPE;
        first_lifecycle jsonb;
        second_lifecycle jsonb;
      BEGIN
        SELECT * INTO STRICT replacement_row
        FROM app_private.management_follow_up_consent_ratio_report_snapshot_replacements
        WHERE replacement_request_id =
          '82da0000-0000-4000-8000-000000000001'::uuid;
        first_lifecycle :=
          app_private.read_management_follow_up_consent_snapshot_lifecycle_v1(
            '82d30000-0000-4000-8000-000000000001',
            replacement_row.superseded_snapshot_id
          );
        second_lifecycle :=
          app_private.read_management_follow_up_consent_snapshot_lifecycle_v1(
            '82d30000-0000-4000-8000-000000000001',
            replacement_row.replacement_snapshot_id
          );

        IF (SELECT count(*) FROM consent_replacement_receipt) <> 1
          OR receipt - ARRAY[
            'replacement_contract_id', 'replacement_request_id',
            'project_id', 'release_lineage_id', 'report_id', 'report_version',
            'superseded_snapshot_id', 'replacement_snapshot_id',
            'replacement_reason_code', 'declared_at_utc', 'result_status'
          ] <> '{}'::jsonb
          OR NOT receipt ?& ARRAY[
            'replacement_contract_id', 'replacement_request_id',
            'project_id', 'release_lineage_id', 'report_id', 'report_version',
            'superseded_snapshot_id', 'replacement_snapshot_id',
            'replacement_reason_code', 'declared_at_utc', 'result_status'
          ]
          OR receipt->>'replacement_contract_id' IS DISTINCT FROM
            'follow_up_consent_ratio_management_report_snapshot_replacement_v1'
          OR receipt->>'replacement_request_id' IS DISTINCT FROM
            '82da0000-0000-4000-8000-000000000001'
          OR receipt->>'project_id' IS DISTINCT FROM
            '82d30000-0000-4000-8000-000000000001'
          OR receipt->>'release_lineage_id' IS DISTINCT FROM
            'management-follow-up-consent-ratio-report:contact_target_follow_up_consent_ratio_two_periods'
          OR receipt->>'report_id' IS DISTINCT FROM
            'contact_target_follow_up_consent_ratio_two_periods'
          OR receipt->>'report_version' IS DISTINCT FROM '1'
          OR receipt->>'replacement_reason_code' IS DISTINCT FROM
            'late_accepted_data'
          OR receipt->>'result_status' IS DISTINCT FROM 'completed'
          OR receipt->>'superseded_snapshot_id' IS DISTINCT FROM (
            SELECT first_snapshot_id::text FROM consent_replacement_input
          )
          OR receipt->>'replacement_snapshot_id' IS DISTINCT FROM (
            SELECT second_snapshot_id::text FROM consent_replacement_input
          )
          OR receipt::text ~*
            '\"(protected_report|period_results|ratio|coverage|contact_id|promotion_target_id|contributor|phone|email|raw_answer)\"[[:space:]]*:'
          OR replacement_row.requested_by_app_user_id IS DISTINCT FROM
            '82d10000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.organization_workspace_id IS DISTINCT FROM
            '82d20000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.organization_membership_id IS DISTINCT FROM
            '82d40000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.project_membership_id IS DISTINCT FROM
            '82d50000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.capability_grant_id IS DISTINCT FROM
            '82d60000-0000-4000-8000-000000000001'::uuid
          OR replacement_row.capability_id IS DISTINCT FROM
            'release_management_reports'
          OR replacement_row.project_id::text IS DISTINCT FROM
            receipt->>'project_id'
          OR replacement_row.release_lineage_id IS DISTINCT FROM
            receipt->>'release_lineage_id'
          OR replacement_row.report_id IS DISTINCT FROM receipt->>'report_id'
          OR replacement_row.report_version::text IS DISTINCT FROM
            receipt->>'report_version'
          OR replacement_row.superseded_snapshot_id::text IS DISTINCT FROM
            receipt->>'superseded_snapshot_id'
          OR replacement_row.replacement_snapshot_id::text IS DISTINCT FROM
            receipt->>'replacement_snapshot_id'
          OR replacement_row.replacement_reason_code IS DISTINCT FROM
            receipt->>'replacement_reason_code'
          OR to_char(
            replacement_row.declared_at_utc AT TIME ZONE 'UTC',
            'YYYY-MM-DD\"T\"HH24:MI:SS.MS\"Z\"'
          ) IS DISTINCT FROM receipt->>'declared_at_utc'
          OR replacement_row.authorization_reference_at_utc IS DISTINCT FROM
            replacement_row.declared_at_utc
          OR NOT isfinite(replacement_row.declared_at_utc)
          OR replacement_row.result_document IS DISTINCT FROM receipt
          OR (SELECT count(*)
              FROM app_private.management_report_release_request_claims
              WHERE release_request_id =
                  '82da0000-0000-4000-8000-000000000001'::uuid
                AND release_family_id =
                  'follow_up_consent_ratio_management_report_snapshot_replacement') <> 1
          OR (SELECT count(*)
              FROM app_private.management_follow_up_consent_ratio_report_snapshot_replacements) <> 1
          OR first_lifecycle - ARRAY[
            'lifecycle_contract_id', 'project_id', 'snapshot_id',
            'lifecycle_status', 'replacement_snapshot_id'
          ] <> '{}'::jsonb
          OR second_lifecycle - ARRAY[
            'lifecycle_contract_id', 'project_id', 'snapshot_id',
            'lifecycle_status', 'replacement_snapshot_id'
          ] <> '{}'::jsonb
          OR NOT first_lifecycle ?& ARRAY[
            'lifecycle_contract_id', 'project_id', 'snapshot_id',
            'lifecycle_status', 'replacement_snapshot_id'
          ]
          OR NOT second_lifecycle ?& ARRAY[
            'lifecycle_contract_id', 'project_id', 'snapshot_id',
            'lifecycle_status', 'replacement_snapshot_id'
          ]
          OR first_lifecycle->>'lifecycle_contract_id' IS DISTINCT FROM
            'follow_up_consent_ratio_management_report_snapshot_lifecycle_v1'
          OR second_lifecycle->>'lifecycle_contract_id' IS DISTINCT FROM
            first_lifecycle->>'lifecycle_contract_id'
          OR first_lifecycle->>'project_id' IS DISTINCT FROM
            '82d30000-0000-4000-8000-000000000001'
          OR second_lifecycle->>'project_id' IS DISTINCT FROM
            first_lifecycle->>'project_id'
          OR first_lifecycle->>'snapshot_id' IS DISTINCT FROM
            replacement_row.superseded_snapshot_id::text
          OR second_lifecycle->>'snapshot_id' IS DISTINCT FROM
            replacement_row.replacement_snapshot_id::text
          OR first_lifecycle->>'lifecycle_status' IS DISTINCT FROM 'superseded'
          OR first_lifecycle->>'replacement_snapshot_id' IS DISTINCT FROM
            replacement_row.replacement_snapshot_id::text
          OR second_lifecycle->>'lifecycle_status' IS DISTINCT FROM 'active'
          OR second_lifecycle->'replacement_snapshot_id' <> 'null'::jsonb
          OR (first_lifecycle::text || second_lifecycle::text) ~*
            '\"(protected_report|period_results|ratio|coverage|contact_id|promotion_target_id|contributor|phone|email|raw_answer)\"[[:space:]]*:'
          OR (SELECT count(*) FROM app_private.management_report_snapshots) <> 2
          OR (SELECT count(*)
              FROM app_private.management_follow_up_consent_report_release_attempts) <> 2
          OR (SELECT count(*) FROM consent_replacement_history_bytes) <> 6
          OR EXISTS (
            SELECT 1
            FROM consent_replacement_history_bytes AS saved
            LEFT JOIN LATERAL (
              SELECT to_jsonb(snapshot.*) AS current_bytes
              FROM app_private.management_report_snapshots AS snapshot
              WHERE saved.entity_kind = 'snapshot'
                AND snapshot.snapshot_id = saved.entity_id
              UNION ALL
              SELECT to_jsonb(attempt.*)
              FROM app_private.management_follow_up_consent_report_release_attempts
                AS attempt
              WHERE saved.entity_kind = 'attempt'
                AND attempt.release_request_id = saved.entity_id
              UNION ALL
              SELECT to_jsonb(claim.*)
              FROM app_private.management_report_release_request_claims AS claim
              WHERE saved.entity_kind = 'claim'
                AND claim.release_request_id = saved.entity_id
            ) AS current_row ON true
            WHERE current_row.current_bytes IS DISTINCT FROM saved.entity_bytes
          )
        THEN
          RAISE EXCEPTION '0083 consent replacement receipt drift';
        END IF;
      END
      \$written\$;
      SELECT receipt::text FROM consent_replacement_receipt;
    "
)"
if [[ "$(printf '%s\n' "${consent_replacement_first_write}" \
  | awk '/^\{.*\}$/ { count++ } END { print count+0 }')" -ne 1 ]] \
  || [[ "${consent_replacement_first_write}" != \
    *'"result_status": "completed"'* ]]; then
  echo '0083 replacement writer 没有返回唯一完整十一字段 receipt。' >&2
  printf '%s\n' "${consent_replacement_first_write}" >&2
  exit 1
fi
consent_replacement_after_first_write="$(
  docker exec "${container_name}" pg_dump \
    "${consent_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=8282828282828282828282828282828282828282828282828282828282828282
)"
consent_replacement_exact_replay="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${consent_replacement_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      CREATE TEMP TABLE consent_replacement_replay_input AS
      SELECT
        (SELECT released_snapshot_id
         FROM app_private.management_follow_up_consent_report_release_attempts
         WHERE release_request_id =
           '82d90000-0000-4000-8000-000000000001'::uuid)
          AS first_snapshot_id,
        (SELECT released_snapshot_id
         FROM app_private.management_follow_up_consent_report_release_attempts
         WHERE release_request_id =
           '82d90000-0000-4000-8000-000000000002'::uuid)
          AS second_snapshot_id;
      GRANT SELECT ON consent_replacement_replay_input
        TO tongxingzhe_management_report_snapshot_lifecycle_writer;
      SET ROLE tongxingzhe_management_report_snapshot_lifecycle_writer;
      SELECT app_private.declare_management_follow_up_consent_snapshot_replacement_v1(
        '82da0000-0000-4000-8000-000000000001',
        '82d10000-0000-4000-8000-000000000001',
        '82d30000-0000-4000-8000-000000000001',
        first_snapshot_id,
        second_snapshot_id,
        'late_accepted_data'
      )::text
      FROM consent_replacement_replay_input;
      RESET ROLE;
    "
)"
if [[ "${consent_replacement_exact_replay}" != \
  "${consent_replacement_first_write}" ]]; then
  echo '0083 consent replacement exact replay 未返回原 receipt。' >&2
  exit 1
fi
consent_replacement_after_exact_replay="$(
  docker exec "${container_name}" pg_dump \
    "${consent_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=8282828282828282828282828282828282828282828282828282828282828282
)"
if [[ "${consent_replacement_after_first_write}" != \
  "${consent_replacement_after_exact_replay}" ]]; then
  echo '0083 consent replacement exact replay 改写了业务数据。' >&2
  exit 1
fi
consent_replacement_baseline_replay="$(
  docker exec \
    --env DATABASE_URL="${consent_replacement_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/consent-replacement-baseline-migrations \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh \
    2>&1
)"
consent_replacement_baseline_verified_count="$(
  printf '%s\n' "${consent_replacement_baseline_replay}" \
    | awk '/^已验证 .*（无需重复执行）$/ { count++ } END { print count+0 }'
)"
if [[ "${consent_replacement_baseline_verified_count}" -ne 81 ]] \
  || [[ "${consent_replacement_baseline_replay}" == *'已执行 '* ]]; then
  echo '0001..0082 重复 migrations 没有全部命中 checksum skip。' >&2
  printf '%s\n' "${consent_replacement_baseline_replay}" >&2
  exit 1
fi
printf '%s\n' "${consent_replacement_baseline_replay}"
consent_replacement_migration_replay="$(
  docker exec \
    --env DATABASE_URL="${consent_replacement_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/consent-replacement-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${consent_replacement_migration_replay}" != \
  *'已验证 0083_management_follow_up_consent_ratio_snapshot_replacements（无需重复执行）'* ]] \
  || [[ "${consent_replacement_migration_replay}" == *'已执行 '* ]]; then
  echo '0083 重复 migration 没有命中 checksum skip。' >&2
  printf '%s\n' "${consent_replacement_migration_replay}" >&2
  exit 1
fi
printf '%s\n' "${consent_replacement_migration_replay}"
consent_replacement_after_migration_replay="$(
  docker exec "${container_name}" pg_dump \
    "${consent_replacement_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=8282828282828282828282828282828282828282828282828282828282828282
)"
if [[ "${consent_replacement_after_exact_replay}" != \
  "${consent_replacement_after_migration_replay}" ]]; then
  echo '重复 0083 migration 改写 consent replacement 业务快照。' >&2
  exit 1
fi
echo '0082→0083 旧快照、停用后替代、exact replay 与 checksum 幂等：通过。'

echo '验证 0085 拒绝无 owner 历史组织，并完整回滚 migration。'
docker exec "${container_name}" createdb \
  -U postgres \
  "${ownerless_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "source_migration_count=\"\$(find /workspace/backend/database/migrations \
     -maxdepth 1 -type f \
     \( -name '000[1-9]_*.sql' \
        -o -name '00[1-7][0-9]_*.sql' \
        -o -name '008[0-4]_*.sql' \) \
     | wc -l | tr -d ' ')\" && \
   mkdir /tmp/ownerless-upgrade-migrations && \
   find /workspace/backend/database/migrations \
     -maxdepth 1 -type f \
     \( -name '000[1-9]_*.sql' \
        -o -name '00[1-7][0-9]_*.sql' \
        -o -name '008[0-4]_*.sql' \) \
     -exec cp {} /tmp/ownerless-upgrade-migrations/ \; && \
   test \"\$(find /tmp/ownerless-upgrade-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" \
     -eq \"\${source_migration_count}\" && \
   test -f /tmp/ownerless-upgrade-migrations/0084_*.sql"
docker exec \
  --env DATABASE_URL="${ownerless_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/ownerless-upgrade-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres \
  -d "${ownerless_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    SET TIME ZONE 'UTC';
    INSERT INTO app_data.app_users (app_user_id, status)
    VALUES ('00000000-0085-0000-0000-000000000901'::uuid, 'active');
    INSERT INTO app_data.workspaces (
      workspace_id,
      workspace_kind,
      display_name,
      personal_owner_app_user_id,
      deleted_at
    ) VALUES (
      '00000000-0085-1000-0000-000000000901'::uuid,
      'organization',
      '0085 ownerless upgrade organization',
      NULL,
      NULL
    );
    INSERT INTO app_data.organization_memberships (
      organization_membership_id,
      organization_workspace_id,
      app_user_id,
      active_from_utc,
      inactive_from_utc
    ) VALUES (
      '00000000-0085-1100-0000-000000000901'::uuid,
      '00000000-0085-1000-0000-000000000901'::uuid,
      '00000000-0085-0000-0000-000000000901'::uuid,
      clock_timestamp() - interval '1 hour',
      NULL
    );
  " \
  >/dev/null
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/ownerless-upgrade-only && \
   cp /workspace/backend/database/migrations/0085_*.sql \
     /tmp/ownerless-upgrade-only/ && \
   test \"\$(find /tmp/ownerless-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
ownerless_upgrade_output=''
ownerless_upgrade_status=0
ownerless_upgrade_output="$(
  docker exec \
    --env DATABASE_URL="${ownerless_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/ownerless-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh \
    2>&1
)" || ownerless_upgrade_status=$?
if [[ "${ownerless_upgrade_status}" -eq 0 ]] \
  || [[ "${ownerless_upgrade_output}" != *'organization must retain an active owner'* ]]
then
  echo '0085 无 owner 升级没有按预期失败，或缺少固定错误 message。' >&2
  printf '%s\n' "${ownerless_upgrade_output}" >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres \
  -d "${ownerless_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$check\$
    DECLARE
      trigger_count integer;
      function_count integer;
    BEGIN
      IF EXISTS (
        SELECT 1
        FROM app_migrations.schema_migrations
        WHERE version = '0085_organization_owner_invariant'
      ) THEN
        RAISE EXCEPTION '0085 migration record survived failed upgrade';
      END IF;

      SELECT count(*)
      INTO function_count
      FROM (
        VALUES
          (to_regprocedure(
            'app_private.lock_organization_governance_v1(uuid)'
          )),
          (to_regprocedure(
            'app_private.lock_organization_governance_for_mutation_v1()'
          )),
          (to_regprocedure(
            'app_private.require_organization_active_owner_v1(uuid)'
          )),
          (to_regprocedure(
            'app_private.enforce_organization_active_owner_v1()'
          ))
      ) AS expected_functions(function_identity)
      WHERE function_identity IS NOT NULL;
      IF function_count <> 0 THEN
        RAISE EXCEPTION
          '0085 functions survived failed upgrade: %', function_count;
      END IF;

      SELECT count(*)
      INTO trigger_count
      FROM pg_catalog.pg_trigger AS trigger_row
      JOIN pg_catalog.pg_class AS relation_row
        ON relation_row.oid = trigger_row.tgrelid
      JOIN pg_catalog.pg_namespace AS namespace_row
        ON namespace_row.oid = relation_row.relnamespace
      WHERE namespace_row.nspname = 'app_data'
        AND trigger_row.tgname IN (
          'workspaces_governance_fence',
          'organization_memberships_governance_fence',
          'organization_owner_assignments_governance_fence',
          'app_users_governance_fence',
          'workspaces_active_owner_invariant',
          'organization_memberships_active_owner_invariant',
          'organization_owner_assignments_active_owner_invariant',
          'app_users_active_owner_invariant'
        );
      IF trigger_count <> 0 THEN
        RAISE EXCEPTION
          '0085 triggers survived failed upgrade: %', trigger_count;
      END IF;
    END
    \$check\$;
  " \
  >/dev/null
echo '0085 无 owner 升级失败且事务完整回滚：通过。'

echo '验证 0085→0086 升级后旧组织可交接负责人。'
docker exec "${container_name}" createdb \
  -U postgres \
  "${owner_transfer_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/owner-transfer-baseline-migrations \
      /tmp/owner-transfer-upgrade-only && \
   find /workspace/backend/database/migrations \
     -maxdepth 1 -type f \
     \( -name '000[1-9]_*.sql' \
        -o -name '00[1-7][0-9]_*.sql' \
        -o -name '008[0-5]_*.sql' \) \
     -exec cp {} /tmp/owner-transfer-baseline-migrations/ \; && \
   test \"\$(find /tmp/owner-transfer-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 84 && \
   cp /workspace/backend/database/migrations/0086_*.sql \
     /tmp/owner-transfer-upgrade-only/ && \
   test \"\$(find /tmp/owner-transfer-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${owner_transfer_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/owner-transfer-baseline-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres \
  -d "${owner_transfer_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$baseline\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 84
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0085_organization_owner_invariant'
        OR to_regclass(
          'app_private.organization_owner_transfer_request_claims'
        ) IS NOT NULL
        OR to_regclass(
          'app_private.organization_owner_transfer_request_tombstones'
        ) IS NOT NULL
        OR to_regclass(
          'app_private.organization_owner_transfer_audit_events'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.protect_organization_owner_transfer_request_claim_v1()'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.protect_organization_owner_transfer_request_tombstone_v1()'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.protect_organization_owner_transfer_audit_event_v1()'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.transfer_organization_owner_v1(uuid,uuid,uuid,uuid)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_data.transfer_organization_owner_for_identity_v1(text,text,uuid,uuid,uuid)'
        ) IS NOT NULL
      THEN
        RAISE EXCEPTION '0085 owner-transfer upgrade baseline drift';
      END IF;
    END
    \$baseline\$;
  " \
  >/dev/null
owner_transfer_creation_receipt="$(
  docker exec \
    --workdir /workspace \
    "${container_name}" \
    psql \
    -U postgres \
    -d "${owner_transfer_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --file /workspace/backend/database/fixtures/upgrade/0085_organization_owner_transfer_live.sql
)"
if [[ "${owner_transfer_creation_receipt}" != organization-creation:v1\|* ]] \
  || [[ "$(printf '%s\n' "${owner_transfer_creation_receipt}" \
    | awk -F '|' 'NF == 5 { count++ } END { print count+0 }')" -ne 1 ]]; then
  echo '0085 旧 writer 没有返回单行完整五字段 creation receipt。' >&2
  exit 1
fi
owner_transfer_before_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${owner_transfer_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.organization_owner_transfer_request_claims \
    --exclude-table-data=app_private.organization_owner_transfer_request_tombstones \
    --exclude-table-data=app_private.organization_owner_transfer_audit_events \
    --restrict-key=8585858585858585858585858585858585858585858585858585858585858585
)"
docker exec \
  --env DATABASE_URL="${owner_transfer_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/owner-transfer-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
owner_transfer_after_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${owner_transfer_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.organization_owner_transfer_request_claims \
    --exclude-table-data=app_private.organization_owner_transfer_request_tombstones \
    --exclude-table-data=app_private.organization_owner_transfer_audit_events \
    --restrict-key=8585858585858585858585858585858585858585858585858585858585858585
)"
if [[ "${owner_transfer_before_upgrade}" != \
  "${owner_transfer_after_upgrade}" ]]; then
  echo '0086 升级改变了旧组织、owner 或其他业务数据。' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres \
  -d "${owner_transfer_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$empty\$
    BEGIN
      IF (SELECT count(*)
          FROM app_private.organization_owner_transfer_request_claims) <> 0
        OR (SELECT count(*)
            FROM app_private.organization_owner_transfer_request_tombstones) <> 0
        OR (SELECT count(*)
            FROM app_private.organization_owner_transfer_audit_events) <> 0
      THEN
        RAISE EXCEPTION '0086 owner-transfer tables are not empty after upgrade';
      END IF;
    END
    \$empty\$;
  " \
  >/dev/null
owner_transfer_first_write="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${owner_transfer_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SET TIME ZONE 'UTC';
      CREATE TEMP TABLE owner_transfer_receipt (
        owner_transfer_contract_id text,
        organization_workspace_id uuid,
        previous_owner_assignment_id uuid,
        organization_owner_assignment_id uuid,
        effective_at_utc timestamptz
      );
      CREATE TEMP TABLE owner_transfer_input AS
      SELECT organization_workspace_id,
        '00000000-0085-3000-0000-000000000502'::uuid
          AS target_organization_membership_id
      FROM app_private.organization_creation_request_claims
      WHERE request_id =
        '00000000-0085-5000-0000-000000000501'::uuid;
      GRANT ALL ON owner_transfer_receipt TO tongxingzhe_runtime;
      GRANT SELECT ON owner_transfer_input TO tongxingzhe_runtime;
    " \
    --command="
      CREATE TEMP TABLE owner_transfer_clock_bounds AS
      SELECT clock_timestamp() AS observed_before,
        NULL::timestamptz AS observed_after;
    " \
    --command="
      SET ROLE tongxingzhe_runtime;
      INSERT INTO owner_transfer_receipt
      SELECT *
      FROM app_data.transfer_organization_owner_for_identity_v1(
        'https://synthetic-owner-transfer-upgrade.example/auth/v1',
        'owner',
        '00000000-0086-6000-0000-000000000501',
        (SELECT organization_workspace_id FROM owner_transfer_input),
        (SELECT target_organization_membership_id FROM owner_transfer_input)
      );
      RESET ROLE;
      UPDATE owner_transfer_clock_bounds
      SET observed_after = clock_timestamp();
      TABLE owner_transfer_receipt;
      DO \$written\$
      DECLARE
        receipt owner_transfer_receipt%ROWTYPE;
        bounds owner_transfer_clock_bounds%ROWTYPE;
        creation app_private.organization_creation_request_claims%ROWTYPE;
        transfer app_private.organization_owner_transfer_request_claims%ROWTYPE;
      BEGIN
        SELECT * INTO STRICT receipt FROM owner_transfer_receipt;
        SELECT * INTO STRICT bounds FROM owner_transfer_clock_bounds;
        SELECT * INTO STRICT creation
        FROM app_private.organization_creation_request_claims
        WHERE request_id =
          '00000000-0085-5000-0000-000000000501'::uuid;
        SELECT * INTO STRICT transfer
        FROM app_private.organization_owner_transfer_request_claims
        WHERE request_id =
          '00000000-0086-6000-0000-000000000501'::uuid;

        IF (SELECT count(*) FROM owner_transfer_receipt) <> 1
          OR receipt.owner_transfer_contract_id IS DISTINCT FROM
            'organization-owner-transfer:v1'
          OR receipt.organization_workspace_id IS DISTINCT FROM
            creation.organization_workspace_id
          OR receipt.previous_owner_assignment_id IS DISTINCT FROM
            creation.organization_owner_assignment_id
          OR receipt.organization_owner_assignment_id IS NULL
          OR receipt.organization_owner_assignment_id =
            receipt.previous_owner_assignment_id
          OR receipt.effective_at_utc IS NULL
          OR NOT isfinite(receipt.effective_at_utc)
          OR receipt.effective_at_utc < bounds.observed_before
          OR receipt.effective_at_utc > bounds.observed_after
          OR transfer.actor_app_user_id IS DISTINCT FROM
            '00000000-0085-0000-0000-000000000501'::uuid
          OR transfer.organization_workspace_id IS DISTINCT FROM
            receipt.organization_workspace_id
          OR transfer.target_organization_membership_id IS DISTINCT FROM
            '00000000-0085-3000-0000-000000000502'::uuid
          OR transfer.previous_owner_assignment_id IS DISTINCT FROM
            receipt.previous_owner_assignment_id
          OR transfer.organization_owner_assignment_id IS DISTINCT FROM
            receipt.organization_owner_assignment_id
          OR transfer.effective_at_utc IS DISTINCT FROM
            receipt.effective_at_utc
          OR (SELECT count(*)
              FROM app_private.organization_owner_transfer_request_claims) <> 1
          OR (SELECT count(*)
              FROM app_private.organization_owner_transfer_request_tombstones) <> 0
          OR (SELECT count(*)
              FROM app_private.organization_owner_transfer_audit_events) <> 1
          OR (SELECT count(*)
              FROM app_private.organization_owner_transfer_audit_events
              WHERE owner_transfer_contract_id =
                  receipt.owner_transfer_contract_id
                AND request_id =
                  '00000000-0086-6000-0000-000000000501'::uuid
                AND organization_workspace_id =
                  receipt.organization_workspace_id
                AND previous_owner_assignment_id =
                  receipt.previous_owner_assignment_id
                AND organization_owner_assignment_id =
                  receipt.organization_owner_assignment_id
                AND effective_at_utc = receipt.effective_at_utc) <> 1
          OR (SELECT count(*)
              FROM app_data.organization_owner_assignments
              WHERE organization_owner_assignment_id =
                  receipt.previous_owner_assignment_id
                AND organization_membership_id =
                  creation.organization_membership_id
                AND active_from_utc = creation.created_at_utc
                AND inactive_from_utc = receipt.effective_at_utc) <> 1
          OR (SELECT count(*)
              FROM app_data.organization_owner_assignments
              WHERE organization_owner_assignment_id =
                  receipt.organization_owner_assignment_id
                AND organization_membership_id =
                  '00000000-0085-3000-0000-000000000502'::uuid
                AND active_from_utc = receipt.effective_at_utc
                AND inactive_from_utc IS NULL) <> 1
          OR (SELECT count(*)
              FROM app_data.organization_owner_assignments) <> 2
          OR (SELECT count(*)
              FROM app_data.organization_owner_assignments
              WHERE inactive_from_utc IS NULL) <> 1
          OR EXISTS (
            SELECT 1
            FROM app_data.organization_owner_assignments
            WHERE organization_membership_id =
                creation.organization_membership_id
              AND inactive_from_utc IS NULL
          )
          OR (SELECT count(*)
              FROM app_data.organization_memberships
              WHERE organization_workspace_id =
                  receipt.organization_workspace_id
                AND inactive_from_utc IS NULL) <> 2
          OR (SELECT count(*) FROM app_data.organization_memberships) <> 2
          OR (SELECT count(*)
              FROM app_private.organization_creation_request_claims) <> 1
          OR (SELECT count(*)
              FROM app_private.organization_creation_audit_events) <> 1
          OR (SELECT count(*) FROM app_data.projects) <> 0
          OR (SELECT count(*) FROM app_data.project_memberships) <> 0
          OR (SELECT count(*)
              FROM app_data.management_report_capability_grants) <> 0
          OR (SELECT count(*)
              FROM app_data.promotion_target_assignments) <> 0
        THEN
          RAISE EXCEPTION '0086 owner-transfer receipt drift';
        END IF;
      END
      \$written\$;
    "
)"
if [[ "${owner_transfer_first_write}" != organization-owner-transfer:v1\|* ]] \
  || [[ "$(printf '%s\n' "${owner_transfer_first_write}" \
    | awk -F '|' 'NF == 5 { count++ } END { print count+0 }')" -ne 1 ]]; then
  echo '0086 owner-transfer writer 没有返回单行完整五字段 receipt。' >&2
  exit 1
fi
owner_transfer_after_first_write="$(
  docker exec "${container_name}" pg_dump \
    "${owner_transfer_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=8585858585858585858585858585858585858585858585858585858585858585
)"
owner_transfer_exact_replay="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${owner_transfer_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SET TIME ZONE 'UTC';
      CREATE TEMP TABLE owner_transfer_replay_input AS
      SELECT organization_workspace_id
      FROM app_private.organization_creation_request_claims
      WHERE request_id =
        '00000000-0085-5000-0000-000000000501'::uuid;
      GRANT SELECT ON owner_transfer_replay_input TO tongxingzhe_runtime;
    " \
    --command="
      SET ROLE tongxingzhe_runtime;
      SELECT *
      FROM app_data.transfer_organization_owner_for_identity_v1(
        'https://synthetic-owner-transfer-upgrade.example/auth/v1',
        'owner',
        '00000000-0086-6000-0000-000000000501',
        (SELECT organization_workspace_id
         FROM owner_transfer_replay_input),
        '00000000-0085-3000-0000-000000000502'
      );
      RESET ROLE;
    "
)"
if [[ "${owner_transfer_exact_replay}" != \
  "${owner_transfer_first_write}" ]]; then
  echo '原 actor 失去 owner 身份后 exact replay 未返回原 receipt。' >&2
  exit 1
fi
owner_transfer_after_exact_replay="$(
  docker exec "${container_name}" pg_dump \
    "${owner_transfer_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=8585858585858585858585858585858585858585858585858585858585858585
)"
if [[ "${owner_transfer_after_first_write}" != \
  "${owner_transfer_after_exact_replay}" ]]; then
  echo '0086 owner-transfer exact replay 改变了业务数据。' >&2
  exit 1
fi
owner_transfer_baseline_replay="$(
  docker exec \
    --env DATABASE_URL="${owner_transfer_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/owner-transfer-baseline-migrations \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh \
    2>&1
)"
owner_transfer_baseline_verified_count="$(
  printf '%s\n' "${owner_transfer_baseline_replay}" \
    | awk '/^已验证 .*（无需重复执行）$/ { count++ } END { print count+0 }'
)"
if [[ "${owner_transfer_baseline_verified_count}" -ne 84 ]] \
  || [[ "${owner_transfer_baseline_replay}" == *'已执行 '* ]]; then
  echo '0001..0085 重复 migrations 没有全部命中 checksum skip。' >&2
  printf '%s\n' "${owner_transfer_baseline_replay}" >&2
  exit 1
fi
printf '%s\n' "${owner_transfer_baseline_replay}"
owner_transfer_migration_replay="$(
  docker exec \
    --env DATABASE_URL="${owner_transfer_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/owner-transfer-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${owner_transfer_migration_replay}" != \
  *'已验证 0086_organization_owner_transfer（无需重复执行）'* ]] \
  || [[ "${owner_transfer_migration_replay}" == *'已执行 '* ]]; then
  echo '0086 重复 migration 没有命中 checksum skip。' >&2
  printf '%s\n' "${owner_transfer_migration_replay}" >&2
  exit 1
fi
printf '%s\n' "${owner_transfer_migration_replay}"
owner_transfer_after_migration_replay="$(
  docker exec "${container_name}" pg_dump \
    "${owner_transfer_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=8585858585858585858585858585858585858585858585858585858585858585
)"
if [[ "${owner_transfer_after_exact_replay}" != \
  "${owner_transfer_after_migration_replay}" ]]; then
  echo '重复 0086 migration 改变 owner-transfer 业务快照。' >&2
  exit 1
fi
echo '0085→0086 旧组织、五字段 owner-transfer、exact replay 与 checksum 幂等：通过。'

echo '验证 0086→0087 升级后旧组织可签发并接受定向邀请。'
docker exec "${container_name}" createdb \
  -U postgres \
  "${directed_invitation_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/directed-invitation-baseline-migrations \
      /tmp/directed-invitation-upgrade-only && \
   find /workspace/backend/database/migrations \
     -maxdepth 1 -type f \
     \( -name '000[1-9]_*.sql' \
        -o -name '00[1-7][0-9]_*.sql' \
        -o -name '008[0-6]_*.sql' \) \
     -exec cp {} /tmp/directed-invitation-baseline-migrations/ \; && \
   test \"\$(find /tmp/directed-invitation-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 85 && \
   cp /workspace/backend/database/migrations/0087_*.sql \
     /tmp/directed-invitation-upgrade-only/ && \
   test \"\$(find /tmp/directed-invitation-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${directed_invitation_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/directed-invitation-baseline-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres \
  -d "${directed_invitation_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$baseline\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 85
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0086_organization_owner_transfer'
        OR to_regclass(
          'app_private.organization_directed_account_invitation_request_claims'
        ) IS NOT NULL
        OR to_regclass(
          'app_private.organization_directed_account_invitation_request_tombstones'
        ) IS NOT NULL
        OR to_regclass(
          'app_private.organization_directed_account_invitation_audit_events'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.protect_organization_directed_invitation_claim_v1()'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.protect_organization_directed_invitation_tombstone_v1()'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.protect_organization_directed_invitation_audit_event_v1()'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.create_organization_directed_account_invitation_v1(uuid,uuid,uuid,uuid)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.accept_organization_directed_account_invitation_v1(uuid,uuid)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_data.create_organization_directed_account_invitation_for_identity_v1(text,text,uuid,uuid,uuid)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_data.accept_organization_directed_account_invitation_for_identity_v1(text,text,uuid)'
        ) IS NOT NULL
      THEN
        RAISE EXCEPTION '0086 directed-invitation upgrade baseline drift';
      END IF;
    END
    \$baseline\$;
  " \
  >/dev/null
directed_invitation_creation_receipt="$(
  docker exec \
    --workdir /workspace \
    "${container_name}" \
    psql \
    -U postgres \
    -d "${directed_invitation_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --file /workspace/backend/database/fixtures/upgrade/0086_organization_directed_account_invitation_live.sql
)"
if [[ "${directed_invitation_creation_receipt}" != organization-creation:v1\|* ]] \
  || [[ "$(printf '%s\n' "${directed_invitation_creation_receipt}" \
    | awk -F '|' 'NF == 5 { count++ } END { print count+0 }')" -ne 1 ]]; then
  echo '0086 旧 writer 没有返回单行完整五字段 creation receipt。' >&2
  exit 1
fi
directed_invitation_before_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${directed_invitation_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.organization_directed_account_invitation_request_claims \
    --exclude-table-data=app_private.organization_directed_account_invitation_request_tombstones \
    --exclude-table-data=app_private.organization_directed_account_invitation_audit_events \
    --restrict-key=8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d
)"
docker exec \
  --env DATABASE_URL="${directed_invitation_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/directed-invitation-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
directed_invitation_after_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${directed_invitation_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.organization_directed_account_invitation_request_claims \
    --exclude-table-data=app_private.organization_directed_account_invitation_request_tombstones \
    --exclude-table-data=app_private.organization_directed_account_invitation_audit_events \
    --restrict-key=8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d
)"
if [[ "${directed_invitation_before_upgrade}" != \
  "${directed_invitation_after_upgrade}" ]]; then
  echo '0087 升级改变了旧组织、owner 或其他业务数据。' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres \
  -d "${directed_invitation_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$empty\$
    BEGIN
      IF (SELECT count(*)
          FROM app_private.organization_directed_account_invitation_request_claims)
            <> 0
        OR (SELECT count(*)
            FROM app_private.organization_directed_account_invitation_request_tombstones)
              <> 0
        OR (SELECT count(*)
            FROM app_private.organization_directed_account_invitation_audit_events)
              <> 0
      THEN
        RAISE EXCEPTION '0087 directed-invitation tables are not empty after upgrade';
      END IF;
    END
    \$empty\$;
  " \
  >/dev/null
directed_invitation_first_write="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${directed_invitation_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SET TIME ZONE 'UTC';
      CREATE TEMP TABLE directed_invitation_create_receipt (
        organization_invitation_contract_id text,
        invitation_id uuid,
        organization_workspace_id uuid,
        issued_at_utc timestamptz,
        expires_at_utc timestamptz
      );
      CREATE TEMP TABLE directed_invitation_accept_receipt (
        organization_invitation_contract_id text,
        invitation_id uuid,
        organization_workspace_id uuid,
        organization_membership_id uuid,
        accepted_at_utc timestamptz
      );
      CREATE TEMP TABLE directed_invitation_clock_bounds AS
      SELECT clock_timestamp() AS observed_before,
        NULL::timestamptz AS observed_after;
      CREATE TEMP TABLE directed_invitation_input AS
      SELECT organization_workspace_id
      FROM app_private.organization_creation_request_claims
      WHERE request_id =
        '00000000-0086-5000-0000-000000000601'::uuid;
      GRANT ALL ON directed_invitation_create_receipt,
        directed_invitation_accept_receipt TO tongxingzhe_runtime;
      GRANT SELECT ON directed_invitation_input TO tongxingzhe_runtime;
    " \
    --command="
      SET ROLE tongxingzhe_runtime;
      INSERT INTO directed_invitation_create_receipt
      SELECT *
      FROM app_data.create_organization_directed_account_invitation_for_identity_v1(
        'https://synthetic-directed-invitation-upgrade.example/auth/v1',
        'owner',
        '00000000-0087-6000-0000-000000000601',
        (SELECT organization_workspace_id FROM directed_invitation_input),
        '00000000-0086-0000-0000-000000000602'
      );
      RESET ROLE;
      UPDATE directed_invitation_clock_bounds
      SET observed_after = clock_timestamp();
      SET ROLE tongxingzhe_runtime;
      INSERT INTO directed_invitation_accept_receipt
      SELECT *
      FROM app_data.accept_organization_directed_account_invitation_for_identity_v1(
        'https://synthetic-directed-invitation-upgrade.example/auth/v1',
        'target',
        '00000000-0087-6000-0000-000000000601'
      );
      RESET ROLE;
      TABLE directed_invitation_create_receipt;
      TABLE directed_invitation_accept_receipt;
      DO \$written\$
      DECLARE
        created directed_invitation_create_receipt%ROWTYPE;
        accepted directed_invitation_accept_receipt%ROWTYPE;
        bounds directed_invitation_clock_bounds%ROWTYPE;
        creation app_private.organization_creation_request_claims%ROWTYPE;
        invitation
          app_private.organization_directed_account_invitation_request_claims%ROWTYPE;
      BEGIN
        SELECT * INTO STRICT created FROM directed_invitation_create_receipt;
        SELECT * INTO STRICT accepted FROM directed_invitation_accept_receipt;
        SELECT * INTO STRICT bounds FROM directed_invitation_clock_bounds;
        SELECT * INTO STRICT creation
        FROM app_private.organization_creation_request_claims
        WHERE request_id =
          '00000000-0086-5000-0000-000000000601'::uuid;
        SELECT * INTO STRICT invitation
        FROM app_private.organization_directed_account_invitation_request_claims
        WHERE invitation_id = created.invitation_id;

        IF (SELECT count(*) FROM directed_invitation_create_receipt) <> 1
          OR (SELECT count(*) FROM directed_invitation_accept_receipt) <> 1
          OR created.organization_invitation_contract_id IS DISTINCT FROM
            'organization-directed-account-invitation:v1'
          OR created.invitation_id IS DISTINCT FROM
            '00000000-0087-6000-0000-000000000601'::uuid
          OR created.organization_workspace_id IS DISTINCT FROM
            creation.organization_workspace_id
          OR created.issued_at_utc IS NULL
          OR NOT isfinite(created.issued_at_utc)
          OR created.issued_at_utc < bounds.observed_before
          OR created.issued_at_utc > bounds.observed_after
          OR created.expires_at_utc IS DISTINCT FROM
            created.issued_at_utc + interval '168 hours'
          OR ROW(
            accepted.organization_invitation_contract_id,
            accepted.invitation_id,
            accepted.organization_workspace_id
          ) IS DISTINCT FROM ROW(
            created.organization_invitation_contract_id,
            created.invitation_id,
            created.organization_workspace_id
          )
          OR accepted.organization_membership_id IS NULL
          OR accepted.accepted_at_utc IS NULL
          OR NOT isfinite(accepted.accepted_at_utc)
          OR invitation.organization_workspace_id IS DISTINCT FROM
            created.organization_workspace_id
          OR invitation.inviter_app_user_id IS DISTINCT FROM
            '00000000-0086-0000-0000-000000000601'::uuid
          OR invitation.target_app_user_id IS DISTINCT FROM
            '00000000-0086-0000-0000-000000000602'::uuid
          OR invitation.issued_at_utc IS DISTINCT FROM created.issued_at_utc
          OR invitation.expires_at_utc IS DISTINCT FROM created.expires_at_utc
          OR invitation.accepted_at_utc IS DISTINCT FROM
            accepted.accepted_at_utc
          OR invitation.accepted_organization_membership_id IS DISTINCT FROM
            accepted.organization_membership_id
          OR (SELECT count(*)
              FROM app_private.organization_directed_account_invitation_request_claims)
            <> 1
          OR (SELECT count(*)
              FROM app_private.organization_directed_account_invitation_request_tombstones)
            <> 0
          OR (SELECT count(*)
              FROM app_private.organization_directed_account_invitation_audit_events)
            <> 2
          OR (SELECT count(*)
              FROM app_private.organization_directed_account_invitation_audit_events
              WHERE organization_invitation_contract_id =
                  created.organization_invitation_contract_id
                AND invitation_id = created.invitation_id
                AND organization_workspace_id =
                  created.organization_workspace_id
                AND event_kind = 'invitation_issued'
                AND organization_membership_id IS NULL
                AND occurred_at_utc = created.issued_at_utc) <> 1
          OR (SELECT count(*)
              FROM app_private.organization_directed_account_invitation_audit_events
              WHERE organization_invitation_contract_id =
                  accepted.organization_invitation_contract_id
                AND invitation_id = accepted.invitation_id
                AND organization_workspace_id =
                  accepted.organization_workspace_id
                AND event_kind = 'invitation_accepted'
                AND organization_membership_id =
                  accepted.organization_membership_id
                AND occurred_at_utc = accepted.accepted_at_utc) <> 1
          OR (SELECT count(*)
              FROM app_data.organization_memberships
              WHERE organization_membership_id =
                  accepted.organization_membership_id
                AND organization_workspace_id =
                  accepted.organization_workspace_id
                AND app_user_id =
                  '00000000-0086-0000-0000-000000000602'::uuid
                AND active_from_utc = accepted.accepted_at_utc
                AND inactive_from_utc IS NULL) <> 1
          OR (SELECT count(*) FROM app_data.organization_memberships) <> 2
          OR (SELECT count(*)
              FROM app_data.organization_owner_assignments AS assignment
              JOIN app_data.organization_memberships AS membership
                ON membership.organization_membership_id =
                  assignment.organization_membership_id
              WHERE assignment.organization_owner_assignment_id =
                  creation.organization_owner_assignment_id
                AND assignment.organization_membership_id =
                  creation.organization_membership_id
                AND assignment.active_from_utc = creation.created_at_utc
                AND assignment.inactive_from_utc IS NULL
                AND membership.organization_membership_id =
                  creation.organization_membership_id
                AND membership.organization_workspace_id =
                  created.organization_workspace_id
                AND membership.app_user_id = creation.actor_app_user_id
                AND membership.active_from_utc = creation.created_at_utc
                AND membership.inactive_from_utc IS NULL) <> 1
          OR (SELECT count(*)
              FROM app_data.organization_owner_assignments) <> 1
          OR (SELECT count(*)
              FROM app_private.organization_creation_request_claims) <> 1
          OR (SELECT count(*)
              FROM app_private.organization_creation_audit_events) <> 1
          OR (SELECT count(*) FROM app_data.projects) <> 0
          OR (SELECT count(*) FROM app_data.project_memberships) <> 0
          OR (SELECT count(*)
              FROM app_data.management_report_capability_grants) <> 0
          OR (SELECT count(*)
              FROM app_data.promotion_target_assignments) <> 0
        THEN
          RAISE EXCEPTION '0087 directed-invitation receipt drift';
        END IF;
      END
      \$written\$;
    "
)"
if [[ "$(printf '%s\n' "${directed_invitation_first_write}" \
    | awk -F '|' 'NF == 5 { count++ } END { print count+0 }')" -ne 2 ]]; then
  echo '0087 runtime writers 没有各返回一行完整五字段 receipt。' >&2
  exit 1
fi
directed_invitation_create_receipt="$(
  printf '%s\n' "${directed_invitation_first_write}" | sed -n '1p'
)"
directed_invitation_accept_receipt="$(
  printf '%s\n' "${directed_invitation_first_write}" | sed -n '2p'
)"
directed_invitation_after_first_write="$(
  docker exec "${container_name}" pg_dump \
    "${directed_invitation_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d
)"
directed_invitation_replay="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${directed_invitation_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SET TIME ZONE 'UTC';
      CREATE TEMP TABLE directed_invitation_replay_input AS
      SELECT organization_workspace_id
      FROM app_private.organization_creation_request_claims
      WHERE request_id =
        '00000000-0086-5000-0000-000000000601'::uuid;
      GRANT SELECT ON directed_invitation_replay_input TO tongxingzhe_runtime;
      SET ROLE tongxingzhe_runtime;
      SELECT *
      FROM app_data.accept_organization_directed_account_invitation_for_identity_v1(
        'https://synthetic-directed-invitation-upgrade.example/auth/v1',
        'target',
        '00000000-0087-6000-0000-000000000601'
      );
      SELECT *
      FROM app_data.create_organization_directed_account_invitation_for_identity_v1(
        'https://synthetic-directed-invitation-upgrade.example/auth/v1',
        'owner',
        '00000000-0087-6000-0000-000000000601',
        (SELECT organization_workspace_id
         FROM directed_invitation_replay_input),
        '00000000-0086-0000-0000-000000000602'
      );
      RESET ROLE;
    "
)"
if [[ "$(printf '%s\n' "${directed_invitation_replay}" | sed -n '1p')" != \
  "${directed_invitation_accept_receipt}" ]] \
  || [[ "$(printf '%s\n' "${directed_invitation_replay}" | sed -n '2p')" != \
    "${directed_invitation_create_receipt}" ]]; then
  echo '0087 accept/create 反序 exact replay 没有返回原五字段 receipts。' >&2
  exit 1
fi
directed_invitation_after_exact_replay="$(
  docker exec "${container_name}" pg_dump \
    "${directed_invitation_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d
)"
if [[ "${directed_invitation_after_first_write}" != \
  "${directed_invitation_after_exact_replay}" ]]; then
  echo '0087 反序 exact replay 改变了 invitation 或其他业务数据。' >&2
  exit 1
fi
directed_invitation_baseline_replay="$(
  docker exec \
    --env DATABASE_URL="${directed_invitation_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/directed-invitation-baseline-migrations \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
directed_invitation_baseline_verified_count="$(
  printf '%s\n' "${directed_invitation_baseline_replay}" \
    | awk '/^已验证 .*（无需重复执行）$/ { count++ } END { print count+0 }'
)"
if [[ "${directed_invitation_baseline_verified_count}" -ne 85 ]] \
  || [[ "${directed_invitation_baseline_replay}" == *'已执行 '* ]]; then
  echo '0001..0086 重复 migrations 没有全部命中 checksum skip。' >&2
  printf '%s\n' "${directed_invitation_baseline_replay}" >&2
  exit 1
fi
printf '%s\n' "${directed_invitation_baseline_replay}"
directed_invitation_migration_replay="$(
  docker exec \
    --env DATABASE_URL="${directed_invitation_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/directed-invitation-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${directed_invitation_migration_replay}" != \
  *'已验证 0087_organization_directed_account_invitation（无需重复执行）'* ]] \
  || [[ "${directed_invitation_migration_replay}" == *'已执行 '* ]]; then
  echo '0087 重复 migration 没有命中 checksum skip。' >&2
  printf '%s\n' "${directed_invitation_migration_replay}" >&2
  exit 1
fi
printf '%s\n' "${directed_invitation_migration_replay}"
directed_invitation_after_migration_replay="$(
  docker exec "${container_name}" pg_dump \
    "${directed_invitation_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d8d
)"
if [[ "${directed_invitation_after_exact_replay}" != \
  "${directed_invitation_after_migration_replay}" ]]; then
  echo '重复 0087 migration 改变 directed invitation 业务快照。' >&2
  exit 1
fi
echo '0086→0087 旧组织、五字段 create/accept、反序 exact replay 与 checksum 幂等：通过。'

echo '验证 0087→0088 保留原 0086 writer 已提交的 owner-transfer claim。'
docker exec "${container_name}" createdb \
  -U postgres \
  "${owner_authorization_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/owner-authorization-baseline-migrations \
      /tmp/owner-authorization-upgrade-only && \
   find /workspace/backend/database/migrations \
     -maxdepth 1 -type f \
     \( -name '000[1-9]_*.sql' \
        -o -name '00[1-7][0-9]_*.sql' \
        -o -name '008[0-7]_*.sql' \) \
     -exec cp {} /tmp/owner-authorization-baseline-migrations/ \; && \
   test \"\$(find /tmp/owner-authorization-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 86 && \
   cp /workspace/backend/database/migrations/0088_*.sql \
     /tmp/owner-authorization-upgrade-only/ && \
   test \"\$(find /tmp/owner-authorization-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${owner_authorization_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/owner-authorization-baseline-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
owner_authorization_function_before="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${owner_authorization_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      DO \$baseline\$
      DECLARE
        definition text;
      BEGIN
        SELECT pg_get_functiondef(
          'app_private.transfer_organization_owner_v1(uuid,uuid,uuid,uuid)'::regprocedure
        ) INTO STRICT definition;
        IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 86
          OR (SELECT max(version) FROM app_migrations.schema_migrations)
            IS DISTINCT FROM '0087_organization_directed_account_invitation'
          OR position('authorization_time' IN definition) > 0
          OR regexp_count(definition, '@>[[:space:]]*effective_time') <> 4
        THEN
          RAISE EXCEPTION '0087 owner authorization upgrade baseline drift';
        END IF;
      END
      \$baseline\$;
      SELECT jsonb_build_object(
        'oid', procedure_row.oid::text,
        'owner', pg_get_userbyid(procedure_row.proowner),
        'acl', procedure_row.proacl::text
      )
      FROM pg_catalog.pg_proc AS procedure_row
      WHERE procedure_row.oid =
        'app_private.transfer_organization_owner_v1(uuid,uuid,uuid,uuid)'::regprocedure;
    "
)"
owner_authorization_legacy_receipt="$(
  docker exec \
    --workdir /workspace \
    "${container_name}" \
    psql \
    -U postgres \
    -d "${owner_authorization_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --file /workspace/backend/database/fixtures/upgrade/0087_organization_owner_transfer_claim.sql
)"
if [[ "${owner_authorization_legacy_receipt}" != \
  organization-owner-transfer:v1\|* ]] \
  || [[ "$(printf '%s\n' "${owner_authorization_legacy_receipt}" \
    | awk -F '|' 'NF == 5 { count++ } END { print count+0 }')" -ne 1 ]]; then
  echo '0087 原 0086 writer 没有返回单行完整五字段 receipt。' >&2
  exit 1
fi
owner_authorization_workspace_id="$(
  printf '%s\n' "${owner_authorization_legacy_receipt}" | awk -F '|' '{ print $2 }'
)"
owner_authorization_before_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${owner_authorization_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d
)"
docker exec \
  --env DATABASE_URL="${owner_authorization_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/owner-authorization-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
owner_authorization_function_after="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${owner_authorization_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      DO \$upgrade\$
      DECLARE
        definition text;
      BEGIN
        SELECT pg_get_functiondef(
          'app_private.transfer_organization_owner_v1(uuid,uuid,uuid,uuid)'::regprocedure
        ) INTO STRICT definition;
        IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 87
          OR (SELECT max(version) FROM app_migrations.schema_migrations)
            IS DISTINCT FROM '0088_organization_owner_transfer_authorization_time'
          OR regexp_count(
            definition,
            'authorization_time[[:space:]]*:[=][[:space:]]*clock_timestamp[[:space:]]*[(][)]'
          ) <> 1
          OR regexp_count(definition, '@>[[:space:]]*authorization_time') <> 4
          OR regexp_count(definition, '@>[[:space:]]*effective_time') <> 0
        THEN
          RAISE EXCEPTION '0088 owner authorization upgrade drift';
        END IF;
      END
      \$upgrade\$;
      SELECT jsonb_build_object(
        'oid', procedure_row.oid::text,
        'owner', pg_get_userbyid(procedure_row.proowner),
        'acl', procedure_row.proacl::text
      )
      FROM pg_catalog.pg_proc AS procedure_row
      WHERE procedure_row.oid =
        'app_private.transfer_organization_owner_v1(uuid,uuid,uuid,uuid)'::regprocedure;
    "
)"
if [[ -z "${owner_authorization_function_before}" ]] \
  || [[ "${owner_authorization_function_before}" != \
    "${owner_authorization_function_after}" ]]; then
  echo '0088 没有保留 private owner-transfer writer 的 OID、owner 或 ACL。' >&2
  exit 1
fi
owner_authorization_after_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${owner_authorization_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d
)"
if [[ "${owner_authorization_before_upgrade}" != \
  "${owner_authorization_after_upgrade}" ]]; then
  echo '0088 升级改变旧 owner-transfer claim 或其他业务数据。' >&2
  exit 1
fi
owner_authorization_replayed_receipt="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${owner_authorization_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SET TIME ZONE 'UTC';
      SET ROLE tongxingzhe_runtime;
      SELECT *
      FROM app_data.transfer_organization_owner_for_identity_v1(
        'https://synthetic-owner-authorization-upgrade.example/auth/v1',
        'original-actor',
        '00000000-0087-6000-0000-000000000702',
        '${owner_authorization_workspace_id}',
        '00000000-0087-3000-0000-000000000702'
      );
      RESET ROLE;
    "
)"
if [[ "${owner_authorization_legacy_receipt}" != \
  "${owner_authorization_replayed_receipt}" ]]; then
  echo '0088 升级后旧 owner-transfer request 的 exact replay 改变原 receipt。' >&2
  exit 1
fi
owner_authorization_after_replay="$(
  docker exec "${container_name}" pg_dump \
    "${owner_authorization_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d
)"
if [[ "${owner_authorization_after_upgrade}" != \
  "${owner_authorization_after_replay}" ]]; then
  echo '0088 exact replay 改变 owner、membership、claim、audit 或其他业务行。' >&2
  exit 1
fi
owner_authorization_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${owner_authorization_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/owner-authorization-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${owner_authorization_upgrade_replay}" != \
  *'已验证 0088_organization_owner_transfer_authorization_time（无需重复执行）'* ]] \
  || [[ "${owner_authorization_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0088 重复 migration 没有命中 checksum skip。' >&2
  printf '%s\n' "${owner_authorization_upgrade_replay}" >&2
  exit 1
fi
owner_authorization_after_migration_replay="$(
  docker exec "${container_name}" pg_dump \
    "${owner_authorization_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d5d
)"
if [[ "${owner_authorization_after_replay}" != \
  "${owner_authorization_after_migration_replay}" ]]; then
  echo '重复 0088 migration 改变 owner-transfer 业务快照。' >&2
  exit 1
fi
echo '0087→0088 旧 claim、函数身份、完整 receipt、exact replay、checksum 幂等与业务数据不变：通过。'

echo '验证 0088→0089 旧 projectless organization 可由新 directory reader 读取。'
docker exec "${container_name}" createdb \
  -U postgres \
  "${organization_directory_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/organization-directory-upgrade-baseline-migrations \
      /tmp/organization-directory-upgrade-only && \
   find /workspace/backend/database/migrations \
     -maxdepth 1 -type f \
     \( -name '000[1-9]_*.sql' \
        -o -name '00[1-7][0-9]_*.sql' \
        -o -name '008[0-8]_*.sql' \) \
     -exec cp {} /tmp/organization-directory-upgrade-baseline-migrations/ \; && \
   test \"\$(find /tmp/organization-directory-upgrade-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 87 && \
   cp /workspace/backend/database/migrations/0089_*.sql \
     /tmp/organization-directory-upgrade-only/ && \
   test \"\$(find /tmp/organization-directory-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${organization_directory_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/organization-directory-upgrade-baseline-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
organization_directory_upgrade_legacy_receipt="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${organization_directory_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --file /workspace/backend/database/fixtures/upgrade/0088_organization_directory_live.sql
)"
if [[ "${organization_directory_upgrade_legacy_receipt}" != \
  organization-creation:v1\|* ]] \
  || [[ "$(printf '%s\n' "${organization_directory_upgrade_legacy_receipt}" \
    | awk -F '|' 'NF == 5 { count++ } END { print count+0 }')" -ne 1 ]]; then
  echo '0088 旧 writer 没有返回单行完整五字段 creation receipt。' >&2
  exit 1
fi
organization_directory_upgrade_workspace_id="$(
  printf '%s\n' "${organization_directory_upgrade_legacy_receipt}" \
    | awk -F '|' '{ print $2 }'
)"
organization_directory_upgrade_before="$(
  docker exec "${container_name}" pg_dump \
    "${organization_directory_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
docker exec \
  --env DATABASE_URL="${organization_directory_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/organization-directory-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
organization_directory_upgrade_after_migration="$(
  docker exec "${container_name}" pg_dump \
    "${organization_directory_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
if [[ "${organization_directory_upgrade_before}" != \
  "${organization_directory_upgrade_after_migration}" ]]; then
  echo '0089 升级改变了 0088 已有 organization 或其他业务数据。' >&2
  exit 1
fi
organization_directory_upgrade_result="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${organization_directory_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SET TIME ZONE 'UTC';
      SET ROLE tongxingzhe_runtime;
      SELECT *
      FROM app_data.list_organizations_for_identity_v1(
        'https://synthetic-organization-directory-upgrade.example/auth/v1',
        'owner'
      );
      RESET ROLE;
    "
)"
if [[ "${organization_directory_upgrade_result}" != \
  "${organization_directory_upgrade_workspace_id}|0088 Directory upgrade organization" ]] \
  || [[ "$(printf '%s\n' "${organization_directory_upgrade_result}" \
    | awk -F '|' 'NF == 2 { count++ } END { print count+0 }')" -ne 1 ]]; then
  echo '0089 directory 没有返回旧 organization 的单行两字段结果。' >&2
  exit 1
fi
organization_directory_upgrade_after_reader="$(
  docker exec "${container_name}" pg_dump \
    "${organization_directory_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
if [[ "${organization_directory_upgrade_after_migration}" != \
  "${organization_directory_upgrade_after_reader}" ]]; then
  echo '0089 directory read 改变了 organization、membership、owner 或其他业务数据。' >&2
  exit 1
fi
organization_directory_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${organization_directory_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/organization-directory-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${organization_directory_upgrade_replay}" != \
  *'已验证 0089_organization_directory（无需重复执行）'* ]] \
  || [[ "${organization_directory_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0089 重复 migration 没有命中 checksum skip。' >&2
  printf '%s\n' "${organization_directory_upgrade_replay}" >&2
  exit 1
fi
printf '%s\n' "${organization_directory_upgrade_replay}"
organization_directory_upgrade_after_replay="$(
  docker exec "${container_name}" pg_dump \
    "${organization_directory_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
if [[ "${organization_directory_upgrade_after_reader}" != \
  "${organization_directory_upgrade_after_replay}" ]]; then
  echo '重复 0089 migration 改变 organization directory 业务快照。' >&2
  exit 1
fi
echo '0088→0089 旧 organization、两字段 directory、checksum 幂等与业务数据不变：通过。'

echo '验证 0089→0090 旧邀请普通成员可由新 self-leave writer 退出。'
docker exec "${container_name}" createdb \
  -U postgres \
  "${membership_leave_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/membership-leave-upgrade-baseline-migrations \
      /tmp/membership-leave-upgrade-only && \
   find /workspace/backend/database/migrations \
     -maxdepth 1 -type f \
     \( -name '000[1-9]_*.sql' \
        -o -name '00[1-8][0-9]_*.sql' \) \
     -exec cp {} /tmp/membership-leave-upgrade-baseline-migrations/ \; && \
   test \"\$(find /tmp/membership-leave-upgrade-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 88 && \
   cp /workspace/backend/database/migrations/0090_*.sql \
     /tmp/membership-leave-upgrade-only/ && \
   test \"\$(find /tmp/membership-leave-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${membership_leave_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/membership-leave-upgrade-baseline-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
membership_leave_upgrade_accept_receipt="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${membership_leave_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --file /workspace/backend/database/fixtures/upgrade/0089_organization_membership_self_leave_live.sql
)"
if [[ "${membership_leave_upgrade_accept_receipt}" != \
  organization-directed-account-invitation:v1\|00000000-0089-6000-0000-000000000901\|* ]] \
  || [[ "$(printf '%s\n' "${membership_leave_upgrade_accept_receipt}" \
    | awk -F '|' 'NF == 5 { count++ } END { print count+0 }')" -ne 1 ]]; then
  echo '0089 旧 invitation accept writer 没有返回单行完整五字段 receipt。' >&2
  exit 1
fi
membership_leave_upgrade_workspace_id="$(
  printf '%s\n' "${membership_leave_upgrade_accept_receipt}" \
    | awk -F '|' '{ print $3 }'
)"
membership_leave_upgrade_membership_id="$(
  printf '%s\n' "${membership_leave_upgrade_accept_receipt}" \
    | awk -F '|' '{ print $4 }'
)"
membership_leave_upgrade_before="$(
  docker exec "${container_name}" pg_dump \
    "${membership_leave_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.organization_membership_self_leave_request_claims \
    --exclude-table-data=app_private.organization_membership_self_leave_request_tombstones \
    --exclude-table-data=app_private.organization_membership_self_leave_audit_events \
    --restrict-key=3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c
)"
docker exec \
  --env DATABASE_URL="${membership_leave_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/membership-leave-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
membership_leave_upgrade_after_migration="$(
  docker exec "${container_name}" pg_dump \
    "${membership_leave_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.organization_membership_self_leave_request_claims \
    --exclude-table-data=app_private.organization_membership_self_leave_request_tombstones \
    --exclude-table-data=app_private.organization_membership_self_leave_audit_events \
    --restrict-key=3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c
)"
if [[ "${membership_leave_upgrade_before}" != \
  "${membership_leave_upgrade_after_migration}" ]]; then
  echo '0090 升级改变了 0089 已有 organization、invitation 或 membership。' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres \
  -d "${membership_leave_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --quiet \
  --command="
    DO \$empty\$
    BEGIN
      IF (SELECT count(*)
          FROM app_private.organization_membership_self_leave_request_claims)
          <> 0
        OR (SELECT count(*)
            FROM app_private.organization_membership_self_leave_request_tombstones)
          <> 0
        OR (SELECT count(*)
            FROM app_private.organization_membership_self_leave_audit_events)
          <> 0
      THEN
        RAISE EXCEPTION '0090 self-leave tables are not empty after upgrade';
      END IF;
    END
    \$empty\$;
  " \
  >/dev/null
membership_leave_upgrade_receipt="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${membership_leave_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SET TIME ZONE 'UTC';
      SET ROLE tongxingzhe_runtime;
      SELECT *
      FROM app_data.leave_organization_membership_for_identity_v1(
        'https://synthetic-membership-leave-upgrade.example/auth/v1',
        'target',
        '00000000-0089-7000-0000-000000000901',
        '${membership_leave_upgrade_workspace_id}'
      );
      RESET ROLE;
    "
)"
if [[ "${membership_leave_upgrade_receipt}" != \
  "organization-membership-self-leave:v1|${membership_leave_upgrade_workspace_id}|${membership_leave_upgrade_membership_id}|"* ]] \
  || [[ "$(printf '%s\n' "${membership_leave_upgrade_receipt}" \
    | awk -F '|' 'NF == 4 { count++ } END { print count+0 }')" -ne 1 ]]; then
  echo '0090 self-leave bridge 没有返回旧 membership 的单行四字段 receipt。' >&2
  exit 1
fi
membership_leave_upgrade_effective_at_utc="$(
  printf '%s\n' "${membership_leave_upgrade_receipt}" \
    | awk -F '|' '{ print $4 }'
)"
docker exec "${container_name}" psql \
  -U postgres \
  -d "${membership_leave_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --quiet \
  --command="
    DO \$left\$
    DECLARE
      leave_claim
        app_private.organization_membership_self_leave_request_claims%ROWTYPE;
      invitation_claim
        app_private.organization_directed_account_invitation_request_claims%ROWTYPE;
      creation_claim app_private.organization_creation_request_claims%ROWTYPE;
    BEGIN
      SELECT * INTO STRICT leave_claim
      FROM app_private.organization_membership_self_leave_request_claims
      WHERE request_id = '00000000-0089-7000-0000-000000000901'::uuid;
      SELECT * INTO STRICT invitation_claim
      FROM app_private.organization_directed_account_invitation_request_claims
      WHERE invitation_id = '00000000-0089-6000-0000-000000000901'::uuid;
      SELECT * INTO STRICT creation_claim
      FROM app_private.organization_creation_request_claims
      WHERE request_id = '00000000-0089-5000-0000-000000000901'::uuid;

      IF leave_claim.actor_app_user_id IS DISTINCT FROM
          '00000000-0089-0000-0000-000000000902'::uuid
        OR leave_claim.organization_workspace_id IS DISTINCT FROM
          '${membership_leave_upgrade_workspace_id}'::uuid
        OR leave_claim.organization_membership_id IS DISTINCT FROM
          '${membership_leave_upgrade_membership_id}'::uuid
        OR leave_claim.effective_at_utc IS DISTINCT FROM
          '${membership_leave_upgrade_effective_at_utc}'::timestamptz
        OR NOT EXISTS (
          SELECT 1
          FROM app_data.organization_memberships AS membership
          WHERE membership.organization_membership_id =
              leave_claim.organization_membership_id
            AND membership.organization_workspace_id =
              leave_claim.organization_workspace_id
            AND membership.app_user_id = leave_claim.actor_app_user_id
            AND membership.active_from_utc = invitation_claim.accepted_at_utc
            AND membership.inactive_from_utc = leave_claim.effective_at_utc
        )
        OR (SELECT count(*)
            FROM app_private.organization_membership_self_leave_request_claims)
          <> 1
        OR (SELECT count(*)
            FROM app_private.organization_membership_self_leave_request_tombstones)
          <> 0
        OR (SELECT count(*)
            FROM app_private.organization_membership_self_leave_audit_events)
          <> 1
        OR (SELECT count(*)
            FROM app_private.organization_membership_self_leave_audit_events
            WHERE membership_self_leave_contract_id =
                'organization-membership-self-leave:v1'
              AND request_id = leave_claim.request_id
              AND organization_workspace_id =
                leave_claim.organization_workspace_id
              AND organization_membership_id =
                leave_claim.organization_membership_id
              AND effective_at_utc = leave_claim.effective_at_utc) <> 1
        OR invitation_claim.inviter_app_user_id IS DISTINCT FROM
          '00000000-0089-0000-0000-000000000901'::uuid
        OR invitation_claim.target_app_user_id IS DISTINCT FROM
          '00000000-0089-0000-0000-000000000902'::uuid
        OR invitation_claim.organization_workspace_id IS DISTINCT FROM
          leave_claim.organization_workspace_id
        OR invitation_claim.accepted_organization_membership_id IS DISTINCT FROM
          leave_claim.organization_membership_id
        OR invitation_claim.accepted_at_utc IS NULL
        OR (SELECT count(*)
            FROM app_private.organization_directed_account_invitation_request_claims)
          <> 1
        OR (SELECT count(*)
            FROM app_private.organization_directed_account_invitation_request_tombstones)
          <> 0
        OR (SELECT count(*)
            FROM app_private.organization_directed_account_invitation_audit_events)
          <> 2
        OR (SELECT count(*)
            FROM app_private.organization_directed_account_invitation_audit_events
            WHERE invitation_id = invitation_claim.invitation_id
              AND event_kind = 'invitation_issued'
              AND organization_membership_id IS NULL
              AND occurred_at_utc = invitation_claim.issued_at_utc) <> 1
        OR (SELECT count(*)
            FROM app_private.organization_directed_account_invitation_audit_events
            WHERE invitation_id = invitation_claim.invitation_id
              AND event_kind = 'invitation_accepted'
              AND organization_membership_id =
                invitation_claim.accepted_organization_membership_id
              AND occurred_at_utc = invitation_claim.accepted_at_utc) <> 1
        OR (SELECT count(*)
            FROM app_data.organization_memberships
            WHERE organization_workspace_id =
              leave_claim.organization_workspace_id) <> 2
        OR NOT EXISTS (
          SELECT 1
          FROM app_data.organization_memberships AS owner_membership
          WHERE owner_membership.organization_membership_id =
              creation_claim.organization_membership_id
            AND owner_membership.organization_workspace_id =
              leave_claim.organization_workspace_id
            AND owner_membership.app_user_id =
              '00000000-0089-0000-0000-000000000901'::uuid
            AND owner_membership.active_from_utc = creation_claim.created_at_utc
            AND owner_membership.inactive_from_utc IS NULL
        )
        OR NOT EXISTS (
          SELECT 1
          FROM app_data.organization_owner_assignments AS owner_assignment
          WHERE owner_assignment.organization_owner_assignment_id =
              creation_claim.organization_owner_assignment_id
            AND owner_assignment.organization_membership_id =
              creation_claim.organization_membership_id
            AND owner_assignment.active_from_utc = creation_claim.created_at_utc
            AND owner_assignment.inactive_from_utc IS NULL
        )
        OR (SELECT count(*)
            FROM app_data.organization_owner_assignments AS owner_assignment
            JOIN app_data.organization_memberships AS owner_membership
              ON owner_membership.organization_membership_id =
                owner_assignment.organization_membership_id
            WHERE owner_membership.organization_workspace_id =
              leave_claim.organization_workspace_id) <> 1
        OR EXISTS (
          SELECT 1
          FROM app_data.organization_owner_assignments AS owner_assignment
          WHERE owner_assignment.organization_membership_id =
            leave_claim.organization_membership_id
        )
        OR EXISTS (
          SELECT 1
          FROM app_data.project_memberships AS project_membership
          WHERE project_membership.organization_membership_id =
            leave_claim.organization_membership_id
        )
        OR EXISTS (
          SELECT 1
          FROM app_data.management_report_capability_grants AS capability
          JOIN app_data.project_memberships AS project_membership
            ON project_membership.project_membership_id =
              capability.project_membership_id
          WHERE project_membership.organization_membership_id =
            leave_claim.organization_membership_id
        )
        OR EXISTS (
          SELECT 1
          FROM app_data.promotion_target_assignments AS assignment
          JOIN app_data.promotion_targets AS target
            ON target.promotion_target_id = assignment.promotion_target_id
          WHERE assignment.app_user_id = leave_claim.actor_app_user_id
            AND target.workspace_id = leave_claim.organization_workspace_id
        )
      THEN
        RAISE EXCEPTION '0089→0090 membership self-leave drift';
      END IF;
    END
    \$left\$;
  " \
  >/dev/null
membership_leave_upgrade_after_first_write="$(
  docker exec "${container_name}" pg_dump \
    "${membership_leave_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c
)"
membership_leave_upgrade_replayed_receipt="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${membership_leave_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SET TIME ZONE 'UTC';
      SET ROLE tongxingzhe_runtime;
      SELECT *
      FROM app_data.leave_organization_membership_for_identity_v1(
        'https://synthetic-membership-leave-upgrade.example/auth/v1',
        'target',
        '00000000-0089-7000-0000-000000000901',
        '${membership_leave_upgrade_workspace_id}'
      );
      RESET ROLE;
    "
)"
if [[ "${membership_leave_upgrade_receipt}" != \
  "${membership_leave_upgrade_replayed_receipt}" ]]; then
  echo '0090 self-leave exact replay 改变原四字段 receipt。' >&2
  exit 1
fi
membership_leave_upgrade_after_exact_replay="$(
  docker exec "${container_name}" pg_dump \
    "${membership_leave_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c
)"
if [[ "${membership_leave_upgrade_after_first_write}" != \
  "${membership_leave_upgrade_after_exact_replay}" ]]; then
  echo '0090 self-leave exact replay 改变 membership、claim 或 audit。' >&2
  exit 1
fi
membership_leave_upgrade_migration_replay="$(
  docker exec \
    --env DATABASE_URL="${membership_leave_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/membership-leave-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${membership_leave_upgrade_migration_replay}" != \
  *'已验证 0090_organization_membership_self_leave（无需重复执行）'* ]] \
  || [[ "${membership_leave_upgrade_migration_replay}" == *'已执行 '* ]]; then
  echo '0090 重复 migration 没有命中 checksum skip。' >&2
  printf '%s\n' "${membership_leave_upgrade_migration_replay}" >&2
  exit 1
fi
printf '%s\n' "${membership_leave_upgrade_migration_replay}"
membership_leave_upgrade_after_migration_replay="$(
  docker exec "${container_name}" pg_dump \
    "${membership_leave_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c3c
)"
if [[ "${membership_leave_upgrade_after_exact_replay}" != \
  "${membership_leave_upgrade_after_migration_replay}" ]]; then
  echo '重复 0090 migration 改变 membership self-leave 业务快照。' >&2
  exit 1
fi
echo '0089→0090 旧邀请成员、四字段 self-leave、exact replay、checksum 幂等与业务数据不变：通过。'

echo '验证 0090→0091 旧 directed invitation 可由新 preview reader 读取。'
docker exec "${container_name}" createdb \
  -U postgres \
  "${invitation_preview_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/invitation-preview-upgrade-baseline-migrations \
      /tmp/invitation-preview-upgrade-only && \
   find /workspace/backend/database/migrations \
     -maxdepth 1 -type f \
     \( -name '000[1-9]_*.sql' \
        -o -name '00[1-8][0-9]_*.sql' \
        -o -name '0090_*.sql' \) \
     -exec cp {} /tmp/invitation-preview-upgrade-baseline-migrations/ \; && \
   test \"\$(find /tmp/invitation-preview-upgrade-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 89 && \
   cp /workspace/backend/database/migrations/0091_*.sql \
     /tmp/invitation-preview-upgrade-only/ && \
   test \"\$(find /tmp/invitation-preview-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${invitation_preview_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/invitation-preview-upgrade-baseline-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
invitation_preview_upgrade_legacy_receipt="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${invitation_preview_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --file /workspace/backend/database/fixtures/upgrade/0090_organization_directed_account_invitation_live.sql
)"
if [[ "${invitation_preview_upgrade_legacy_receipt}" != \
  organization-directed-account-invitation:v1\|00000000-0090-6000-0000-000000000801\|00000000-0090-2000-0000-000000000801\|* ]] \
  || [[ "$(printf '%s\n' "${invitation_preview_upgrade_legacy_receipt}" \
    | awk -F '|' 'NF == 5 { count++ } END { print count+0 }')" -ne 1 ]]; then
  echo '0090 旧 writer 没有返回单行完整五字段 invitation receipt。' >&2
  exit 1
fi
invitation_preview_upgrade_claim_receipt="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${invitation_preview_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SET TIME ZONE 'UTC';
      SELECT
        'organization-directed-account-invitation:v1',
        invitation_id,
        organization_workspace_id,
        issued_at_utc,
        expires_at_utc
      FROM app_private.organization_directed_account_invitation_request_claims;
    "
)"
if [[ "${invitation_preview_upgrade_legacy_receipt}" != \
  "${invitation_preview_upgrade_claim_receipt}" ]]; then
  echo '0090 旧 writer 的 receipt 与 invitation claim 不一致。' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres \
  -d "${invitation_preview_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$legacy\$
    DECLARE
      claim
        app_private.organization_directed_account_invitation_request_claims%ROWTYPE;
    BEGIN
      SELECT * INTO STRICT claim
      FROM app_private.organization_directed_account_invitation_request_claims
      WHERE invitation_id =
        '00000000-0090-6000-0000-000000000801'::uuid;

      IF claim.organization_workspace_id IS DISTINCT FROM
          '00000000-0090-2000-0000-000000000801'::uuid
        OR claim.inviter_app_user_id IS DISTINCT FROM
          '00000000-0090-0000-0000-000000000801'::uuid
        OR claim.target_app_user_id IS DISTINCT FROM
          '00000000-0090-0000-0000-000000000802'::uuid
        OR claim.expires_at_utc IS DISTINCT FROM
          claim.issued_at_utc + interval '168 hours'
        OR claim.accepted_at_utc IS NOT NULL
        OR claim.accepted_organization_membership_id IS NOT NULL
        OR (SELECT count(*)
            FROM app_private.organization_directed_account_invitation_request_claims) <> 1
        OR (SELECT count(*)
            FROM app_private.organization_directed_account_invitation_request_tombstones) <> 0
        OR (SELECT count(*)
            FROM app_private.organization_directed_account_invitation_audit_events) <> 1
        OR (SELECT count(*)
            FROM app_private.organization_directed_account_invitation_audit_events
            WHERE organization_invitation_contract_id =
                'organization-directed-account-invitation:v1'
              AND invitation_id = claim.invitation_id
              AND organization_workspace_id = claim.organization_workspace_id
              AND event_kind = 'invitation_issued'
              AND organization_membership_id IS NULL
              AND occurred_at_utc = claim.issued_at_utc) <> 1
        OR EXISTS (
          SELECT 1
          FROM app_data.organization_memberships
          WHERE organization_workspace_id = claim.organization_workspace_id
            AND app_user_id = claim.target_app_user_id
        )
      THEN
        RAISE EXCEPTION '0090 legacy invitation drift';
      END IF;
    END
    \$legacy\$;
  " \
  >/dev/null
invitation_preview_upgrade_before="$(
  docker exec "${container_name}" pg_dump \
    "${invitation_preview_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e
)"
docker exec \
  --env DATABASE_URL="${invitation_preview_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/invitation-preview-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
invitation_preview_upgrade_after_migration="$(
  docker exec "${container_name}" pg_dump \
    "${invitation_preview_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e
)"
if [[ "${invitation_preview_upgrade_before}" != \
  "${invitation_preview_upgrade_after_migration}" ]]; then
  echo '0091 升级改变了 0090 已有 invitation 或其他业务数据。' >&2
  exit 1
fi
invitation_preview_upgrade_expires_at="$(
  printf '%s\n' "${invitation_preview_upgrade_legacy_receipt}" \
    | awk -F '|' '{ print $5 }'
)"
invitation_preview_upgrade_result="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${invitation_preview_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SET TIME ZONE 'UTC';
      SET ROLE tongxingzhe_runtime;
      SELECT *
      FROM app_data.preview_organization_directed_invitation_for_identity_v1(
        'https://synthetic-invitation-preview-upgrade.example/auth/v1',
        'target',
        '00000000-0090-6000-0000-000000000801'
      );
      RESET ROLE;
    "
)"
if [[ "${invitation_preview_upgrade_result}" != \
  "organization-directed-account-invitation-preview:v1|00000000-0090-6000-0000-000000000801| 0090 Original invitation organization |${invitation_preview_upgrade_expires_at}" ]] \
  || [[ "$(printf '%s\n' "${invitation_preview_upgrade_result}" \
    | awk -F '|' 'NF == 4 { count++ } END { print count+0 }')" -ne 1 ]]; then
  echo '0091 preview 没有返回与旧 invitation 一致的单行四字段结果。' >&2
  exit 1
fi
invitation_preview_upgrade_after_preview="$(
  docker exec "${container_name}" pg_dump \
    "${invitation_preview_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e
)"
if [[ "${invitation_preview_upgrade_after_migration}" != \
  "${invitation_preview_upgrade_after_preview}" ]]; then
  echo '0091 preview 改变了 claim、tombstone、audit、membership 或其他业务数据。' >&2
  exit 1
fi
invitation_preview_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${invitation_preview_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/invitation-preview-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${invitation_preview_upgrade_replay}" != \
  *'已验证 0091_organization_directed_account_invitation_preview（无需重复执行）'* ]] \
  || [[ "${invitation_preview_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0091 重复 migration 没有命中 checksum skip。' >&2
  printf '%s\n' "${invitation_preview_upgrade_replay}" >&2
  exit 1
fi
printf '%s\n' "${invitation_preview_upgrade_replay}"
invitation_preview_upgrade_after_replay="$(
  docker exec "${container_name}" pg_dump \
    "${invitation_preview_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e
)"
if [[ "${invitation_preview_upgrade_after_preview}" != \
  "${invitation_preview_upgrade_after_replay}" ]]; then
  echo '重复 0091 migration 改变 invitation preview 业务快照。' >&2
  exit 1
fi
echo '0090→0091 旧 invitation、四字段 preview、checksum 幂等与业务数据不变：通过。'

echo '验证 0091→0092 升级后旧组织可创建并预览分享链接。'
docker exec "${container_name}" createdb \
  -U postgres \
  "${shareable_link_creation_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/shareable-link-creation-baseline-migrations \
      /tmp/shareable-link-creation-upgrade-only && \
   find /workspace/backend/database/migrations \
     -maxdepth 1 -type f \
     \( -name '000[1-9]_*.sql' \
        -o -name '00[1-8][0-9]_*.sql' \
        -o -name '009[0-1]_*.sql' \) \
     -exec cp {} /tmp/shareable-link-creation-baseline-migrations/ \; && \
   test \"\$(find /tmp/shareable-link-creation-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 90 && \
   cp /workspace/backend/database/migrations/0092_*.sql \
     /tmp/shareable-link-creation-upgrade-only/ && \
   test \"\$(find /tmp/shareable-link-creation-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${shareable_link_creation_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/shareable-link-creation-baseline-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres \
  -d "${shareable_link_creation_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$baseline\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 90
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM
            '0091_organization_directed_account_invitation_preview'
        OR to_regclass(
          'app_private.organization_shareable_join_link_request_claims'
        ) IS NOT NULL
        OR to_regclass(
          'app_private.organization_shareable_join_link_request_tombstones'
        ) IS NOT NULL
        OR to_regclass(
          'app_private.organization_shareable_join_link_audit_events'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.protect_organization_shareable_join_link_claim_v1()'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.protect_organization_shareable_join_link_tombstone_v1()'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.protect_organization_shareable_join_link_audit_event_v1()'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.create_organization_shareable_join_link_v1(uuid,uuid,uuid)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_data.create_organization_shareable_join_link_for_identity_v1(text,text,uuid,uuid)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_data.preview_organization_shareable_join_link_for_identity_v1(text,text,uuid)'
        ) IS NOT NULL
      THEN
        RAISE EXCEPTION '0091 shareable-link creation upgrade baseline drift';
      END IF;
    END
    \$baseline\$;
  " \
  >/dev/null
shareable_link_creation_receipt="$(
  docker exec \
    --workdir /workspace \
    "${container_name}" \
    psql \
    -U postgres \
    -d "${shareable_link_creation_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --file /workspace/backend/database/fixtures/upgrade/0091_organization_shareable_join_link_creation.sql
)"
if [[ "${shareable_link_creation_receipt}" != organization-creation:v1\|* ]] \
  || [[ "$(printf '%s\n' "${shareable_link_creation_receipt}" \
    | awk -F '|' 'NF == 5 { count++ } END { print count+0 }')" -ne 1 ]]; then
  echo '0091 旧 writer 没有返回单行完整五字段 creation receipt。' >&2
  exit 1
fi
shareable_link_creation_before_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${shareable_link_creation_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.organization_shareable_join_link_request_claims \
    --exclude-table-data=app_private.organization_shareable_join_link_request_tombstones \
    --exclude-table-data=app_private.organization_shareable_join_link_audit_events \
    --restrict-key=7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c
)"
docker exec \
  --env DATABASE_URL="${shareable_link_creation_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/shareable-link-creation-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
shareable_link_creation_after_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${shareable_link_creation_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.organization_shareable_join_link_request_claims \
    --exclude-table-data=app_private.organization_shareable_join_link_request_tombstones \
    --exclude-table-data=app_private.organization_shareable_join_link_audit_events \
    --restrict-key=7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c
)"
if [[ "${shareable_link_creation_before_upgrade}" != \
  "${shareable_link_creation_after_upgrade}" ]]; then
  echo '0092 升级改变了旧组织、owner 或其他业务数据。' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres \
  -d "${shareable_link_creation_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$empty\$
    BEGIN
      IF (SELECT count(*)
          FROM app_private.organization_shareable_join_link_request_claims)
            <> 0
        OR (SELECT count(*)
            FROM app_private.organization_shareable_join_link_request_tombstones)
              <> 0
        OR (SELECT count(*)
            FROM app_private.organization_shareable_join_link_audit_events)
              <> 0
      THEN
        RAISE EXCEPTION '0092 link tables are not empty after upgrade';
      END IF;
    END
    \$empty\$;
  " \
  >/dev/null
shareable_link_receipt="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${shareable_link_creation_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SET TIME ZONE 'UTC';
      CREATE TEMP TABLE shareable_link_receipt (
        organization_shareable_join_link_contract_id text,
        link_id uuid,
        organization_workspace_id uuid,
        issued_at_utc timestamptz,
        expires_at_utc timestamptz
      );
      CREATE TEMP TABLE shareable_link_clock_bounds AS
      SELECT clock_timestamp() AS observed_before,
        NULL::timestamptz AS observed_after;
      CREATE TEMP TABLE shareable_link_creation_input AS
      SELECT organization_workspace_id
      FROM app_private.organization_creation_request_claims
      WHERE request_id = '00000000-0091-5000-0000-000000000901'::uuid;
      GRANT ALL ON shareable_link_receipt TO tongxingzhe_runtime;
      GRANT SELECT ON shareable_link_creation_input TO tongxingzhe_runtime;
      SET ROLE tongxingzhe_runtime;
      INSERT INTO shareable_link_receipt
      SELECT *
      FROM app_data.create_organization_shareable_join_link_for_identity_v1(
        'https://synthetic-shareable-link-upgrade.example/auth/v1',
        'owner',
        '00000000-0092-6000-0000-000000000901',
        (SELECT organization_workspace_id
         FROM shareable_link_creation_input)
      );
      RESET ROLE;
      UPDATE shareable_link_clock_bounds
      SET observed_after = clock_timestamp();
      TABLE shareable_link_receipt;
      DO \$created\$
      DECLARE
        receipt shareable_link_receipt%ROWTYPE;
        bounds shareable_link_clock_bounds%ROWTYPE;
        creation app_private.organization_creation_request_claims%ROWTYPE;
      BEGIN
        SELECT * INTO STRICT receipt FROM shareable_link_receipt;
        SELECT * INTO STRICT bounds FROM shareable_link_clock_bounds;
        SELECT * INTO STRICT creation
        FROM app_private.organization_creation_request_claims
        WHERE request_id =
          '00000000-0091-5000-0000-000000000901'::uuid;

        IF (SELECT count(*) FROM shareable_link_receipt) <> 1
          OR receipt.organization_shareable_join_link_contract_id
            IS DISTINCT FROM 'organization-shareable-join-link:v1'
          OR receipt.link_id IS DISTINCT FROM
            '00000000-0092-6000-0000-000000000901'::uuid
          OR receipt.organization_workspace_id IS DISTINCT FROM
            creation.organization_workspace_id
          OR receipt.issued_at_utc IS NULL
          OR NOT isfinite(receipt.issued_at_utc)
          OR receipt.issued_at_utc < bounds.observed_before
          OR receipt.issued_at_utc > bounds.observed_after
          OR receipt.expires_at_utc IS DISTINCT FROM
            receipt.issued_at_utc + interval '168 hours'
          OR (SELECT count(*)
              FROM app_private.organization_shareable_join_link_request_claims
              WHERE link_id = receipt.link_id
                AND organization_workspace_id =
                  receipt.organization_workspace_id
                AND creator_app_user_id =
                  '00000000-0091-0000-0000-000000000901'::uuid
                AND issued_at_utc = receipt.issued_at_utc
                AND expires_at_utc = receipt.expires_at_utc) <> 1
          OR (SELECT count(*)
              FROM app_private.organization_shareable_join_link_audit_events
              WHERE organization_shareable_join_link_audit_event_id
                  IS NOT NULL
                AND organization_shareable_join_link_contract_id =
                  receipt.organization_shareable_join_link_contract_id
                AND link_id = receipt.link_id
                AND organization_workspace_id =
                  receipt.organization_workspace_id
                AND event_kind = 'link_created'
                AND issued_at_utc = receipt.issued_at_utc
                AND expires_at_utc = receipt.expires_at_utc) <> 1
          OR (SELECT count(*)
              FROM app_private.organization_shareable_join_link_request_claims)
            <> 1
          OR (SELECT count(*)
              FROM app_private.organization_shareable_join_link_request_tombstones)
            <> 0
          OR (SELECT count(*)
              FROM app_private.organization_shareable_join_link_audit_events)
            <> 1
          OR (SELECT count(*) FROM app_data.organization_memberships) <> 1
          OR (SELECT count(*)
              FROM app_data.organization_owner_assignments) <> 1
          OR (SELECT count(*) FROM app_data.projects) <> 0
          OR (SELECT count(*) FROM app_data.project_memberships) <> 0
          OR (SELECT count(*)
              FROM app_data.management_report_capability_grants) <> 0
          OR (SELECT count(*)
              FROM app_data.promotion_target_assignments) <> 0
        THEN
          RAISE EXCEPTION '0092 shareable-link receipt drift';
        END IF;
      END
      \$created\$;
    "
)"
if [[ "${shareable_link_receipt}" != \
  organization-shareable-join-link:v1\|00000000-0092-6000-0000-000000000901\|* ]] \
  || [[ "$(printf '%s\n' "${shareable_link_receipt}" \
    | awk -F '|' 'NF == 5 { count++ } END { print count+0 }')" -ne 1 ]]; then
  echo '0092 runtime writer 没有返回单行完整五字段 link receipt。' >&2
  exit 1
fi
shareable_link_legacy_after_create="$(
  docker exec "${container_name}" pg_dump \
    "${shareable_link_creation_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.organization_shareable_join_link_request_claims \
    --exclude-table-data=app_private.organization_shareable_join_link_request_tombstones \
    --exclude-table-data=app_private.organization_shareable_join_link_audit_events \
    --restrict-key=7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c
)"
if [[ "${shareable_link_creation_after_upgrade}" != \
  "${shareable_link_legacy_after_create}" ]]; then
  echo '0092 link create 改变了旧组织、owner 或其他既有业务数据。' >&2
  exit 1
fi
shareable_link_expires_at="$(
  printf '%s\n' "${shareable_link_receipt}" | awk -F '|' '{ print $5 }'
)"
shareable_link_after_create="$(
  docker exec "${container_name}" pg_dump \
    "${shareable_link_creation_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c
)"
shareable_link_preview="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${shareable_link_creation_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SET TIME ZONE 'UTC';
      SET ROLE tongxingzhe_runtime;
      SELECT *
      FROM app_data.preview_organization_shareable_join_link_for_identity_v1(
        'https://synthetic-shareable-link-upgrade.example/auth/v1',
        'owner',
        '00000000-0092-6000-0000-000000000901'
      );
      RESET ROLE;
    "
)"
if [[ "${shareable_link_preview}" != \
  "organization-shareable-join-link-preview:v1|00000000-0092-6000-0000-000000000901|0091 Shareable link upgrade organization|${shareable_link_expires_at}" ]] \
  || [[ "$(printf '%s\n' "${shareable_link_preview}" \
    | awk -F '|' 'NF == 4 { count++ } END { print count+0 }')" -ne 1 ]]; then
  echo '0092 preview 没有返回原组织名称与 link expiry 的单行四字段结果。' >&2
  exit 1
fi
shareable_link_after_preview="$(
  docker exec "${container_name}" pg_dump \
    "${shareable_link_creation_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c
)"
if [[ "${shareable_link_after_create}" != \
  "${shareable_link_after_preview}" ]]; then
  echo '0092 preview 改变了分享链接或其他业务数据。' >&2
  exit 1
fi
shareable_link_replay="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${shareable_link_creation_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SET TIME ZONE 'UTC';
      CREATE TEMP TABLE shareable_link_replay_input AS
      SELECT organization_workspace_id
      FROM app_private.organization_creation_request_claims
      WHERE request_id =
        '00000000-0091-5000-0000-000000000901'::uuid;
      GRANT SELECT ON shareable_link_replay_input TO tongxingzhe_runtime;
      SET ROLE tongxingzhe_runtime;
      SELECT *
      FROM app_data.create_organization_shareable_join_link_for_identity_v1(
        'https://synthetic-shareable-link-upgrade.example/auth/v1',
        'owner',
        '00000000-0092-6000-0000-000000000901',
        (SELECT organization_workspace_id
         FROM shareable_link_replay_input)
      );
      RESET ROLE;
    "
)"
if [[ "${shareable_link_receipt}" != "${shareable_link_replay}" ]]; then
  echo '0092 exact replay 没有返回原五字段 link receipt。' >&2
  exit 1
fi
shareable_link_after_exact_replay="$(
  docker exec "${container_name}" pg_dump \
    "${shareable_link_creation_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c
)"
if [[ "${shareable_link_after_preview}" != \
  "${shareable_link_after_exact_replay}" ]]; then
  echo '0092 exact replay 改变了分享链接或其他业务数据。' >&2
  exit 1
fi
shareable_link_migration_replay="$(
  docker exec \
    --env DATABASE_URL="${shareable_link_creation_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/shareable-link-creation-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${shareable_link_migration_replay}" != \
  *'已验证 0092_organization_shareable_join_link（无需重复执行）'* ]] \
  || [[ "${shareable_link_migration_replay}" == *'已执行 '* ]]; then
  echo '0092 重复 migration 没有命中 checksum skip。' >&2
  printf '%s\n' "${shareable_link_migration_replay}" >&2
  exit 1
fi
printf '%s\n' "${shareable_link_migration_replay}"
shareable_link_after_migration_replay="$(
  docker exec "${container_name}" pg_dump \
    "${shareable_link_creation_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c7c
)"
if [[ "${shareable_link_after_exact_replay}" != \
  "${shareable_link_after_migration_replay}" ]]; then
  echo '重复 0092 migration 改变分享链接业务快照。' >&2
  exit 1
fi
echo '0091→0092 旧组织、五字段 create、四字段 preview、exact replay 与 checksum 幂等：通过。'

echo '验证 0092→0093 保留旧 link，并可通过新 submit writer 提交申请。'
docker exec "${container_name}" createdb \
  -U postgres \
  "${link_submit_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/link-submit-upgrade-baseline-migrations \
      /tmp/link-submit-upgrade-only && \
   find /workspace/backend/database/migrations \
     -maxdepth 1 -type f \
     \( -name '000[1-9]_*.sql' \
        -o -name '00[1-8][0-9]_*.sql' \
        -o -name '009[0-2]_*.sql' \) \
     -exec cp {} /tmp/link-submit-upgrade-baseline-migrations/ \; && \
   test \"\$(find /tmp/link-submit-upgrade-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 91 && \
   cp /workspace/backend/database/migrations/0093_*.sql \
     /tmp/link-submit-upgrade-only/ && \
   test \"\$(find /tmp/link-submit-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${link_submit_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/link-submit-upgrade-baseline-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
link_submit_upgrade_link_receipt="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${link_submit_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --file /workspace/backend/database/fixtures/upgrade/0092_organization_shareable_join_link_live.sql
)"
if [[ "${link_submit_upgrade_link_receipt}" != \
  organization-shareable-join-link:v1\|00000000-0092-6000-0000-000000000701\|00000000-0092-2000-0000-000000000701\|* ]] \
  || [[ "$(printf '%s\n' "${link_submit_upgrade_link_receipt}" \
    | awk -F '|' 'NF == 5 { count++ } END { print count+0 }')" -ne 1 ]]; then
  echo '0092 runtime writer 没有返回单行完整五字段 link receipt。' >&2
  exit 1
fi
link_submit_upgrade_link_state_before="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${link_submit_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SELECT jsonb_build_object(
        'claim', (
          SELECT jsonb_build_object(
            'link_id', link_id,
            'organization_workspace_id', organization_workspace_id,
            'creator_app_user_id', creator_app_user_id,
            'issued_at_utc', issued_at_utc,
            'expires_at_utc', expires_at_utc
          )
          FROM app_private.organization_shareable_join_link_request_claims
          WHERE link_id = '00000000-0092-6000-0000-000000000701'
        ),
        'audit', (
          SELECT jsonb_agg(to_jsonb(audit_row))
          FROM app_private.organization_shareable_join_link_audit_events AS audit_row
          WHERE link_id = '00000000-0092-6000-0000-000000000701'
        )
      )
      WHERE (SELECT count(*)
             FROM app_private.organization_shareable_join_link_request_claims
             WHERE link_id = '00000000-0092-6000-0000-000000000701') = 1
        AND (SELECT count(*)
             FROM app_private.organization_shareable_join_link_audit_events
             WHERE link_id = '00000000-0092-6000-0000-000000000701'
               AND event_kind = 'link_created') = 1;
    "
)"
if [[ -z "${link_submit_upgrade_link_state_before}" ]]; then
  echo '0092 live link 的 claim 或唯一 link_created audit 缺失。' >&2
  exit 1
fi
link_submit_upgrade_relationship_counts_before="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${link_submit_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SELECT concat_ws('|',
        (SELECT count(*) FROM app_data.organization_memberships),
        (SELECT count(*) FROM app_data.organization_owner_assignments),
        (SELECT count(*) FROM app_data.project_memberships),
        (SELECT count(*) FROM app_data.management_report_capability_grants)
      );
    "
)"
if [[ "${link_submit_upgrade_relationship_counts_before}" != '1|1|0|0' ]]; then
  echo '0092 link-submit 基线关系计数漂移。' >&2
  exit 1
fi
link_submit_upgrade_before_migration="$(
  docker exec "${container_name}" pg_dump \
    "${link_submit_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --exclude-table=app_private.organization_shareable_join_application_request_claims \
    --exclude-table=app_private.organization_shareable_join_application_request_tombstones \
    --exclude-table=app_private.organization_shareable_join_application_audit_events \
    --no-owner \
    --no-privileges \
    --restrict-key=6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a
)"
docker exec \
  --env DATABASE_URL="${link_submit_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/link-submit-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
link_submit_upgrade_after_migration="$(
  docker exec "${container_name}" pg_dump \
    "${link_submit_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --exclude-table=app_private.organization_shareable_join_application_request_claims \
    --exclude-table=app_private.organization_shareable_join_application_request_tombstones \
    --exclude-table=app_private.organization_shareable_join_application_audit_events \
    --no-owner \
    --no-privileges \
    --restrict-key=6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a
)"
if [[ "${link_submit_upgrade_before_migration}" != \
  "${link_submit_upgrade_after_migration}" ]]; then
  echo '0093 升级改变了 0092 已有业务表。' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres \
  -d "${link_submit_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$empty\$
    BEGIN
      IF (SELECT count(*)
          FROM app_private.organization_shareable_join_application_request_claims) <> 0
        OR (SELECT count(*)
            FROM app_private.organization_shareable_join_application_request_tombstones) <> 0
        OR (SELECT count(*)
            FROM app_private.organization_shareable_join_application_audit_events) <> 0
      THEN
        RAISE EXCEPTION '0093 upgrade did not create empty application tables';
      END IF;
    END
    \$empty\$;
  " \
  >/dev/null
link_submit_upgrade_link_state_after="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${link_submit_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SELECT jsonb_build_object(
        'claim', (
          SELECT jsonb_build_object(
            'link_id', link_id,
            'organization_workspace_id', organization_workspace_id,
            'creator_app_user_id', creator_app_user_id,
            'issued_at_utc', issued_at_utc,
            'expires_at_utc', expires_at_utc
          )
          FROM app_private.organization_shareable_join_link_request_claims
          WHERE link_id = '00000000-0092-6000-0000-000000000701'
        ),
        'audit', (
          SELECT jsonb_agg(to_jsonb(audit_row))
          FROM app_private.organization_shareable_join_link_audit_events AS audit_row
          WHERE link_id = '00000000-0092-6000-0000-000000000701'
        )
      );
    "
)"
if [[ "${link_submit_upgrade_link_state_before}" != \
  "${link_submit_upgrade_link_state_after}" ]]; then
  echo '0093 升级改变了旧 link claim 或 link_created audit 字段。' >&2
  exit 1
fi
link_submit_upgrade_replayed_link_receipt="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${link_submit_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SET ROLE tongxingzhe_runtime;
      SELECT *
      FROM app_data.create_organization_shareable_join_link_for_identity_v1(
        'https://synthetic-link-submit-upgrade.example/auth/v1',
        'owner',
        '00000000-0092-6000-0000-000000000701',
        '00000000-0092-2000-0000-000000000701'
      );
      RESET ROLE;
    "
)"
if [[ "${link_submit_upgrade_link_receipt}" != \
  "${link_submit_upgrade_replayed_link_receipt}" ]]; then
  echo '0093 升级后旧 link replay 改变原五字段 receipt。' >&2
  exit 1
fi
link_submit_upgrade_application_receipt="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${link_submit_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      CREATE TEMP TABLE link_submit_upgrade_application_receipt (
        organization_shareable_join_application_contract_id text,
        application_id uuid,
        link_id uuid,
        organization_workspace_id uuid,
        submitted_at_utc timestamptz,
        expires_at_utc timestamptz
      );
      CREATE TEMP TABLE link_submit_upgrade_clock_bounds AS
      SELECT clock_timestamp() AS observed_before,
        NULL::timestamptz AS observed_after;
      GRANT ALL ON link_submit_upgrade_application_receipt
        TO tongxingzhe_runtime;
      SET ROLE tongxingzhe_runtime;
      INSERT INTO link_submit_upgrade_application_receipt
      SELECT *
      FROM app_data.submit_organization_shareable_join_application_for_identity_v1(
        'https://synthetic-link-submit-upgrade.example/auth/v1',
        'applicant',
        '00000000-0092-5000-0000-000000000702',
        '00000000-0092-6000-0000-000000000701'
      );
      RESET ROLE;
      UPDATE link_submit_upgrade_clock_bounds
      SET observed_after = clock_timestamp();
      TABLE link_submit_upgrade_application_receipt;
      DO \$submitted\$
      DECLARE
        receipt link_submit_upgrade_application_receipt%ROWTYPE;
        claim
          app_private.organization_shareable_join_application_request_claims%ROWTYPE;
        bounds link_submit_upgrade_clock_bounds%ROWTYPE;
      BEGIN
        SELECT * INTO STRICT receipt
        FROM link_submit_upgrade_application_receipt;
        SELECT * INTO STRICT claim
        FROM app_private.organization_shareable_join_application_request_claims
        WHERE application_id =
          '00000000-0092-5000-0000-000000000702'::uuid;
        SELECT * INTO STRICT bounds FROM link_submit_upgrade_clock_bounds;

        IF receipt.organization_shareable_join_application_contract_id
              IS DISTINCT FROM 'organization-shareable-join-application:v1'
          OR receipt.application_id IS DISTINCT FROM
            '00000000-0092-5000-0000-000000000702'::uuid
          OR receipt.link_id IS DISTINCT FROM
            '00000000-0092-6000-0000-000000000701'::uuid
          OR receipt.organization_workspace_id IS DISTINCT FROM
            '00000000-0092-2000-0000-000000000701'::uuid
          OR receipt.submitted_at_utc IS NULL
          OR receipt.expires_at_utc IS NULL
          OR receipt.submitted_at_utc < bounds.observed_before
          OR receipt.submitted_at_utc > bounds.observed_after
          OR receipt.expires_at_utc IS DISTINCT FROM
            receipt.submitted_at_utc + interval '168 hours'
          OR claim.link_id IS DISTINCT FROM receipt.link_id
          OR claim.organization_workspace_id IS DISTINCT FROM
            receipt.organization_workspace_id
          OR claim.applicant_app_user_id IS DISTINCT FROM
            '00000000-0092-0000-0000-000000000702'::uuid
          OR claim.submitted_at_utc IS DISTINCT FROM receipt.submitted_at_utc
          OR claim.expires_at_utc IS DISTINCT FROM receipt.expires_at_utc
          OR claim.approved_at_utc IS NOT NULL
          OR claim.approved_organization_membership_id IS NOT NULL
          OR (SELECT count(*)
              FROM app_private.organization_shareable_join_application_request_claims) <> 1
          OR (SELECT count(*)
              FROM app_private.organization_shareable_join_application_request_tombstones) <> 0
          OR (SELECT count(*)
              FROM app_private.organization_shareable_join_application_audit_events) <> 1
          OR (SELECT count(*)
              FROM app_private.organization_shareable_join_application_audit_events
              WHERE organization_shareable_join_application_contract_id =
                  'organization-shareable-join-application:v1'
                AND application_id = receipt.application_id
                AND link_id = receipt.link_id
                AND organization_workspace_id =
                  receipt.organization_workspace_id
                AND event_kind = 'application_submitted'
                AND organization_membership_id IS NULL
                AND occurred_at_utc = receipt.submitted_at_utc) <> 1
        THEN
          RAISE EXCEPTION '0092→0093 application submit drift';
        END IF;
      END
      \$submitted\$;
    "
)"
if [[ "${link_submit_upgrade_application_receipt}" != \
  organization-shareable-join-application:v1\|00000000-0092-5000-0000-000000000702\|00000000-0092-6000-0000-000000000701\|00000000-0092-2000-0000-000000000701\|* ]] \
  || [[ "$(printf '%s\n' "${link_submit_upgrade_application_receipt}" \
    | awk -F '|' 'NF == 6 { count++ } END { print count+0 }')" -ne 1 ]]; then
  echo '0093 runtime bridge 没有返回单行完整六字段 receipt。' >&2
  exit 1
fi
link_submit_upgrade_relationship_counts_after="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${link_submit_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SELECT concat_ws('|',
        (SELECT count(*) FROM app_data.organization_memberships),
        (SELECT count(*) FROM app_data.organization_owner_assignments),
        (SELECT count(*) FROM app_data.project_memberships),
        (SELECT count(*) FROM app_data.management_report_capability_grants)
      );
    "
)"
if [[ "${link_submit_upgrade_relationship_counts_before}" != \
  "${link_submit_upgrade_relationship_counts_after}" ]]; then
  echo '0093 submit 改变了 organization/owner/project membership 或 capability 数量。' >&2
  exit 1
fi
link_submit_upgrade_after_first_write="$(
  docker exec "${container_name}" pg_dump \
    "${link_submit_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a
)"
link_submit_upgrade_replayed_application_receipt="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${link_submit_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SET ROLE tongxingzhe_runtime;
      SELECT *
      FROM app_data.submit_organization_shareable_join_application_for_identity_v1(
        'https://synthetic-link-submit-upgrade.example/auth/v1',
        'applicant',
        '00000000-0092-5000-0000-000000000702',
        '00000000-0092-6000-0000-000000000701'
      );
      RESET ROLE;
    "
)"
if [[ "${link_submit_upgrade_application_receipt}" != \
  "${link_submit_upgrade_replayed_application_receipt}" ]]; then
  echo '0093 exact replay 改变原六字段 receipt。' >&2
  exit 1
fi
link_submit_upgrade_after_exact_replay="$(
  docker exec "${container_name}" pg_dump \
    "${link_submit_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a
)"
if [[ "${link_submit_upgrade_after_first_write}" != \
  "${link_submit_upgrade_after_exact_replay}" ]]; then
  echo '0093 exact replay 增加 claim 或 audit。' >&2
  exit 1
fi
link_submit_upgrade_migration_replay="$(
  docker exec \
    --env DATABASE_URL="${link_submit_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/link-submit-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${link_submit_upgrade_migration_replay}" != \
  *'已验证 0093_organization_shareable_join_application_submit（无需重复执行）'* ]] \
  || [[ "${link_submit_upgrade_migration_replay}" == *'已执行 '* ]]; then
  echo '0093 重复 migration 没有命中 checksum skip。' >&2
  printf '%s\n' "${link_submit_upgrade_migration_replay}" >&2
  exit 1
fi
printf '%s\n' "${link_submit_upgrade_migration_replay}"
link_submit_upgrade_after_migration_replay="$(
  docker exec "${container_name}" pg_dump \
    "${link_submit_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a
)"
if [[ "${link_submit_upgrade_after_exact_replay}" != \
  "${link_submit_upgrade_after_migration_replay}" ]]; then
  echo '重复 0093 migration 改变申请提交后的业务快照。' >&2
  exit 1
fi
echo '0092→0093 旧 link、submit receipt、关系计数、exact replay、checksum 幂等与业务数据不变：通过。'

echo '验证 0093→0094 升级后可批准旧 writer 已提交的待审申请。'
docker exec "${container_name}" createdb \
  -U postgres \
  "${application_approval_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/application-approval-baseline-migrations \
      /tmp/application-approval-upgrade-only && \
   find /workspace/backend/database/migrations \
     -maxdepth 1 -type f \
     \( -name '000[1-9]_*.sql' \
        -o -name '00[1-8][0-9]_*.sql' \
        -o -name '009[0-3]_*.sql' \) \
     -exec cp {} /tmp/application-approval-baseline-migrations/ \; && \
   test \"\$(find /tmp/application-approval-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 92 && \
   cp /workspace/backend/database/migrations/0094_*.sql \
     /tmp/application-approval-upgrade-only/ && \
   test \"\$(find /tmp/application-approval-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${application_approval_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/application-approval-baseline-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres \
  -d "${application_approval_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$baseline\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 92
        OR (SELECT max(left(version, 4)) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0093'
        OR to_regprocedure(
          'app_private.approve_organization_shareable_join_application_v1(uuid,uuid,uuid)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_data.approve_organization_shareable_join_application_for_identity_v1(text,text,uuid,uuid)'
        ) IS NOT NULL
      THEN
        RAISE EXCEPTION '0093 application approval upgrade baseline drift';
      END IF;
    END
    \$baseline\$;
  " \
  >/dev/null
docker exec \
  --workdir /workspace \
  "${container_name}" \
  psql \
  -U postgres \
  -d "${application_approval_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --file /workspace/backend/database/fixtures/upgrade/0093_organization_shareable_join_application_pending.sql \
  >/dev/null
application_approval_original_claim="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${application_approval_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SELECT jsonb_build_object(
        'link_id', link_id::text,
        'applicant_app_user_id', applicant_app_user_id::text,
        'submitted_at_utc', to_char(
          submitted_at_utc AT TIME ZONE 'UTC',
          'YYYY-MM-DD\"T\"HH24:MI:SS.US\"Z\"'
        ),
        'expires_at_utc', to_char(
          expires_at_utc AT TIME ZONE 'UTC',
          'YYYY-MM-DD\"T\"HH24:MI:SS.US\"Z\"'
        )
      )
      FROM app_private.organization_shareable_join_application_request_claims
      WHERE application_id =
        '00000000-0093-5000-0000-000000000001'::uuid
        AND approved_at_utc IS NULL
        AND approved_organization_membership_id IS NULL;
    "
)"
if [[ -z "${application_approval_original_claim}" ]]; then
  echo '0093 writer 没有提交待审批 application。' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres \
  -d "${application_approval_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$pending\$
    BEGIN
      IF (SELECT count(*)
          FROM app_data.organization_memberships
          WHERE organization_workspace_id =
            '00000000-0093-2000-0000-000000000001'::uuid) <> 1
        OR (SELECT count(*)
            FROM app_data.organization_owner_assignments) <> 1
        OR (SELECT count(*) FROM app_data.project_memberships) <> 0
        OR (SELECT count(*)
            FROM app_data.management_report_capability_grants) <> 0
        OR (SELECT count(*)
            FROM app_private.organization_shareable_join_application_audit_events
            WHERE application_id =
              '00000000-0093-5000-0000-000000000001'::uuid
              AND event_kind = 'application_submitted'
              AND organization_membership_id IS NULL) <> 1
      THEN
        RAISE EXCEPTION '0093 pending application baseline data drift';
      END IF;
    END
    \$pending\$;
  " \
  >/dev/null
application_approval_before_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${application_approval_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c
)"
docker exec \
  --env DATABASE_URL="${application_approval_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/application-approval-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
application_approval_after_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${application_approval_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c
)"
if [[ "${application_approval_before_upgrade}" != \
  "${application_approval_after_upgrade}" ]]; then
  echo '0094 升级改变旧 application 或其他 app_data／app_private 业务数据。' >&2
  exit 1
fi
application_approval_receipt="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${application_approval_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      CREATE TEMP TABLE application_approval_receipt (
        organization_shareable_join_application_contract_id text,
        application_id uuid,
        organization_workspace_id uuid,
        organization_membership_id uuid,
        approved_at_utc timestamptz
      );
      GRANT ALL ON application_approval_receipt TO tongxingzhe_runtime;
      SET ROLE tongxingzhe_runtime;
      INSERT INTO application_approval_receipt
      SELECT *
      FROM app_data.approve_organization_shareable_join_application_for_identity_v1(
        'https://synthetic-0093.example/auth/v1',
        'owner',
        '00000000-0093-5000-0000-000000000001',
        '00000000-0093-2000-0000-000000000001'
      );
      RESET ROLE;
      TABLE application_approval_receipt;
      DO \$approved\$
      DECLARE
        receipt application_approval_receipt%ROWTYPE;
        claim
          app_private.organization_shareable_join_application_request_claims%ROWTYPE;
      BEGIN
        SELECT * INTO STRICT receipt FROM application_approval_receipt;
        SELECT * INTO STRICT claim
        FROM app_private.organization_shareable_join_application_request_claims
        WHERE application_id =
          '00000000-0093-5000-0000-000000000001'::uuid;

        IF receipt.organization_shareable_join_application_contract_id
              IS DISTINCT FROM 'organization-shareable-join-application:v1'
          OR receipt.application_id IS DISTINCT FROM
            '00000000-0093-5000-0000-000000000001'::uuid
          OR receipt.organization_workspace_id IS DISTINCT FROM
            '00000000-0093-2000-0000-000000000001'::uuid
          OR receipt.organization_membership_id IS NULL
          OR receipt.approved_at_utc IS NULL
          OR jsonb_build_object(
            'link_id', claim.link_id::text,
            'applicant_app_user_id', claim.applicant_app_user_id::text,
            'submitted_at_utc', to_char(
              claim.submitted_at_utc AT TIME ZONE 'UTC',
              'YYYY-MM-DD\"T\"HH24:MI:SS.US\"Z\"'
            ),
            'expires_at_utc', to_char(
              claim.expires_at_utc AT TIME ZONE 'UTC',
              'YYYY-MM-DD\"T\"HH24:MI:SS.US\"Z\"'
            )
          ) IS DISTINCT FROM '${application_approval_original_claim}'::jsonb
          OR claim.approved_organization_membership_id IS DISTINCT FROM
            receipt.organization_membership_id
          OR claim.approved_at_utc IS DISTINCT FROM receipt.approved_at_utc
          OR (SELECT count(*)
              FROM app_data.organization_memberships
              WHERE organization_workspace_id = receipt.organization_workspace_id)
            <> 2
          OR NOT EXISTS (
            SELECT 1
            FROM app_data.organization_memberships AS membership
            WHERE membership.organization_membership_id =
                receipt.organization_membership_id
              AND membership.organization_workspace_id =
                receipt.organization_workspace_id
              AND membership.app_user_id =
                '00000000-0093-0000-0000-000000000002'::uuid
              AND membership.active_from_utc = receipt.approved_at_utc
              AND membership.inactive_from_utc IS NULL
          )
          OR (SELECT count(*)
              FROM app_data.organization_owner_assignments) <> 1
          OR (SELECT count(*) FROM app_data.project_memberships) <> 0
          OR (SELECT count(*)
              FROM app_data.management_report_capability_grants) <> 0
          OR (SELECT count(*)
              FROM app_private.organization_shareable_join_application_audit_events
              WHERE application_id = receipt.application_id) <> 2
          OR (SELECT count(*)
              FROM app_private.organization_shareable_join_application_audit_events
              WHERE application_id = receipt.application_id
                AND event_kind = 'application_submitted'
                AND link_id = claim.link_id
                AND organization_workspace_id =
                  claim.organization_workspace_id
                AND organization_membership_id IS NULL
                AND occurred_at_utc = claim.submitted_at_utc) <> 1
          OR (SELECT count(*)
              FROM app_private.organization_shareable_join_application_audit_events
              WHERE application_id = receipt.application_id
                AND event_kind = 'application_approved'
                AND link_id = claim.link_id
                AND organization_workspace_id =
                  claim.organization_workspace_id
                AND organization_membership_id =
                  receipt.organization_membership_id
                AND occurred_at_utc = receipt.approved_at_utc) <> 1
        THEN
          RAISE EXCEPTION '0093→0094 legacy application approval drift';
        END IF;
      END
      \$approved\$;
    "
)"
if [[ "${application_approval_receipt}" != \
  organization-shareable-join-application:v1\|* ]] \
  || [[ "$(printf '%s\n' "${application_approval_receipt}" \
    | awk -F '|' 'NF == 5 { count++ } END { print count+0 }')" -ne 1 ]]; then
  echo '0094 runtime bridge 没有返回单行完整五字段 receipt。' >&2
  exit 1
fi
application_approval_after_first_write="$(
  docker exec "${container_name}" pg_dump \
    "${application_approval_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c
)"
application_approval_replayed_receipt="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${application_approval_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      SET ROLE tongxingzhe_runtime;
      SELECT *
      FROM app_data.approve_organization_shareable_join_application_for_identity_v1(
        'https://synthetic-0093.example/auth/v1',
        'owner',
        '00000000-0093-5000-0000-000000000001',
        '00000000-0093-2000-0000-000000000001'
      );
      RESET ROLE;
    "
)"
if [[ "${application_approval_receipt}" != \
  "${application_approval_replayed_receipt}" ]]; then
  echo '0094 升级后旧 application 的 exact replay 改变原五字段 receipt。' >&2
  exit 1
fi
application_approval_after_exact_replay="$(
  docker exec "${container_name}" pg_dump \
    "${application_approval_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c
)"
if [[ "${application_approval_after_first_write}" != \
  "${application_approval_after_exact_replay}" ]]; then
  echo '0094 exact replay 增加 membership 或 audit。' >&2
  exit 1
fi
application_approval_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${application_approval_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/application-approval-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${application_approval_upgrade_replay}" != \
  *'已验证 0094_organization_shareable_join_application_approval（无需重复执行）'* ]] \
  || [[ "${application_approval_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0094 重复 migration 没有命中 checksum skip。' >&2
  printf '%s\n' "${application_approval_upgrade_replay}" >&2
  exit 1
fi
printf '%s\n' "${application_approval_upgrade_replay}"
application_approval_after_migration_replay="$(
  docker exec "${container_name}" pg_dump \
    "${application_approval_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c8c
)"
if [[ "${application_approval_after_exact_replay}" != \
  "${application_approval_after_migration_replay}" ]]; then
  echo '重复 0094 migration 改变已批准 application 的业务快照。' >&2
  exit 1
fi
echo '0093→0094 旧申请批准、单一 membership、完整 receipt、exact replay、checksum 幂等与业务数据不变：通过。'

echo '验证 0094→0095 保留旧 writer 的已提交 organization-creation claim。'
docker exec "${container_name}" createdb -U postgres tongxingzhe_creation_claim_upgrade
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/creation-claim-baseline-migrations /tmp/creation-claim-upgrade-only && \
   find /workspace/backend/database/migrations -maxdepth 1 -type f \
     \( -name '000[1-9]_*.sql' -o -name '00[1-8][0-9]_*.sql' -o -name '009[0-4]_*.sql' \) \
     -exec cp {} /tmp/creation-claim-baseline-migrations/ \; && \
   test \"\$(find /tmp/creation-claim-baseline-migrations -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 93 && \
   cp /workspace/backend/database/migrations/0095_*.sql /tmp/creation-claim-upgrade-only/ && \
   test \"\$(find /tmp/creation-claim-upgrade-only -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL=postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_creation_claim_upgrade \
  --env MIGRATION_DIR=/tmp/creation-claim-baseline-migrations \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh >/dev/null
creation_claim_legacy_receipt="$(
  docker exec "${container_name}" psql -U postgres -d tongxingzhe_creation_claim_upgrade \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --file /workspace/backend/database/fixtures/upgrade/0094_organization_creation_claim.sql
)"
if [[ "${creation_claim_legacy_receipt}" != organization-creation:v1\|* ]] \
  || [[ "$(printf '%s\n' "${creation_claim_legacy_receipt}" | awk -F '|' 'NF == 5 { count++ } END { print count+0 }')" -ne 1 ]]; then
  echo '0094 旧 writer 没有返回单行完整五字段 receipt。' >&2
  exit 1
fi
creation_claim_before_upgrade="$(
  docker exec "${container_name}" pg_dump \
    postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_creation_claim_upgrade \
    --data-only --schema=app_data --schema=app_private --no-owner --no-privileges \
    --exclude-table-data=app_private.organization_creation_request_tombstones \
    --restrict-key=6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a
)"
docker exec \
  --env DATABASE_URL=postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_creation_claim_upgrade \
  --env MIGRATION_DIR=/tmp/creation-claim-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
creation_claim_after_upgrade="$(
  docker exec "${container_name}" pg_dump \
    postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_creation_claim_upgrade \
    --data-only --schema=app_data --schema=app_private --no-owner --no-privileges \
    --exclude-table-data=app_private.organization_creation_request_tombstones \
    --restrict-key=6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a
)"
if [[ "${creation_claim_before_upgrade}" != "${creation_claim_after_upgrade}" ]]; then
  echo '0095 升级改变旧 claim 或其他 app_data／app_private 业务数据。' >&2
  exit 1
fi
creation_claim_replayed_receipt="$(
  docker exec "${container_name}" psql -U postgres -d tongxingzhe_creation_claim_upgrade \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --file /workspace/backend/database/fixtures/upgrade/0094_organization_creation_claim.sql
)"
if [[ "${creation_claim_legacy_receipt}" != "${creation_claim_replayed_receipt}" ]]; then
  echo '0095 升级后旧 organization-creation request 的 exact replay 改变原五字段 receipt。' >&2
  exit 1
fi
creation_claim_after_exact_replay="$(
  docker exec "${container_name}" pg_dump \
    postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_creation_claim_upgrade \
    --data-only --schema=app_data --schema=app_private --no-owner --no-privileges \
    --exclude-table-data=app_private.organization_creation_request_tombstones \
    --restrict-key=6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a
)"
if [[ "${creation_claim_after_upgrade}" != "${creation_claim_after_exact_replay}" ]]; then
  echo '0095 exact replay 改变 organization-creation 业务行。' >&2
  exit 1
fi
creation_claim_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL=postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_creation_claim_upgrade \
    --env MIGRATION_DIR=/tmp/creation-claim-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${creation_claim_upgrade_replay}" != *'已验证 0095_organization_creation_request_tombstone（无需重复执行）'* ]] \
  || [[ "${creation_claim_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0095 重复 migration 没有命中 checksum skip。' >&2
  printf '%s\n' "${creation_claim_upgrade_replay}" >&2
  exit 1
fi
creation_claim_after_replay="$(
  docker exec "${container_name}" pg_dump \
    postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_creation_claim_upgrade \
    --data-only --schema=app_data --schema=app_private --no-owner --no-privileges \
    --exclude-table-data=app_private.organization_creation_request_tombstones \
    --restrict-key=6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a6a
)"
if [[ "${creation_claim_after_exact_replay}" != "${creation_claim_after_replay}" ]]; then
  echo '重复 migration 改变 organization-creation 业务行。' >&2
  exit 1
fi
if [[ "$(
  docker exec "${container_name}" psql -U postgres -d tongxingzhe_creation_claim_upgrade \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --command 'SELECT count(*) FROM app_private.organization_creation_request_tombstones'
)" -ne 0 ]]; then
  echo '0095 升级或 exact replay 意外写入 organization-creation tombstone。' >&2
  exit 1
fi
echo '0094→0095 旧 claim、完整 receipt、exact replay、checksum 幂等与业务数据不变：通过。'

echo '验证 0095→0096 升级后可将旧批准成员安排进组织项目。'
docker exec "${container_name}" createdb \
  -U postgres \
  "${project_assignment_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/project-assignment-baseline-migrations \
      /tmp/project-assignment-upgrade-only && \
   find /workspace/backend/database/migrations \
     -maxdepth 1 -type f \
     \( -name '000[1-9]_*.sql' \
        -o -name '00[1-8][0-9]_*.sql' \
        -o -name '009[0-5]_*.sql' \) \
     -exec cp {} /tmp/project-assignment-baseline-migrations/ \; && \
   test \"\$(find /tmp/project-assignment-baseline-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 94 && \
   cp /workspace/backend/database/migrations/0096_*.sql \
     /tmp/project-assignment-upgrade-only/ && \
   test \"\$(find /tmp/project-assignment-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${project_assignment_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/project-assignment-baseline-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres \
  -d "${project_assignment_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$baseline\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 94
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0095_organization_creation_request_tombstone'
        OR to_regclass(
          'app_private.organization_project_membership_assignment_request_claims'
        ) IS NOT NULL
        OR to_regclass(
          'app_private.organization_project_membership_assignment_request_tombstones'
        ) IS NOT NULL
        OR to_regclass(
          'app_private.organization_project_membership_assignment_audit_events'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.assign_organization_project_member_v1(uuid,uuid,uuid,uuid,uuid)'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.protect_organization_project_membership_assignment_claim_v1()'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.protect_organization_project_membership_assignment_terminal_v1()'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_data.assign_organization_project_member_for_identity_v1(text,text,uuid,uuid,uuid,uuid)'
        ) IS NOT NULL
      THEN
        RAISE EXCEPTION '0095 project assignment upgrade baseline drift';
      END IF;
    END
    \$baseline\$;
  " \
  >/dev/null
project_assignment_approval_receipt="$(
  docker exec \
    --workdir /workspace \
    "${container_name}" \
    psql \
    -U postgres \
    -d "${project_assignment_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --file /workspace/backend/database/fixtures/upgrade/0095_organization_project_membership_assignment_live.sql
)"
if [[ "${project_assignment_approval_receipt}" != \
  organization-shareable-join-application:v1\|* ]] \
  || [[ "$(printf '%s\n' "${project_assignment_approval_receipt}" \
    | awk -F '|' 'NF == 5 { count++ } END { print count+0 }')" -ne 1 ]]; then
  echo '0095 旧 writer 链没有返回单行完整五字段 approval receipt。' >&2
  exit 1
fi
project_assignment_before_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${project_assignment_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.organization_project_membership_assignment_request_claims \
    --exclude-table-data=app_private.organization_project_membership_assignment_request_tombstones \
    --exclude-table-data=app_private.organization_project_membership_assignment_audit_events \
    --restrict-key=9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d
)"
docker exec \
  --env DATABASE_URL="${project_assignment_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/project-assignment-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
project_assignment_after_upgrade="$(
  docker exec "${container_name}" pg_dump \
    "${project_assignment_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_private.organization_project_membership_assignment_request_claims \
    --exclude-table-data=app_private.organization_project_membership_assignment_request_tombstones \
    --exclude-table-data=app_private.organization_project_membership_assignment_audit_events \
    --restrict-key=9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d
)"
if [[ "${project_assignment_before_upgrade}" != \
  "${project_assignment_after_upgrade}" ]]; then
  echo '0096 升级改变旧批准、membership 或其他业务数据。' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres \
  -d "${project_assignment_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$empty\$
    BEGIN
      IF (SELECT count(*)
          FROM app_private.organization_project_membership_assignment_request_claims)
            <> 0
        OR (SELECT count(*)
            FROM app_private.organization_project_membership_assignment_request_tombstones)
              <> 0
        OR (SELECT count(*)
            FROM app_private.organization_project_membership_assignment_audit_events)
              <> 0
      THEN
        RAISE EXCEPTION '0096 assignment tables are not empty after upgrade';
      END IF;
    END
    \$empty\$;
  " \
  >/dev/null
project_assignment_legacy_before_write="$(
  docker exec "${container_name}" pg_dump \
    "${project_assignment_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_data.project_memberships \
    --exclude-table-data=app_private.organization_project_membership_assignment_request_claims \
    --exclude-table-data=app_private.organization_project_membership_assignment_request_tombstones \
    --exclude-table-data=app_private.organization_project_membership_assignment_audit_events \
    --restrict-key=9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d
)"
project_assignment_receipt="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${project_assignment_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      CREATE TEMP TABLE project_assignment_receipt (
        project_membership_assignment_contract_id text,
        organization_workspace_id uuid,
        project_id uuid,
        organization_membership_id uuid,
        project_membership_id uuid,
        active_from_utc timestamptz,
        inactive_from_utc timestamptz
      );
      CREATE TEMP TABLE project_assignment_input AS
      SELECT
        organization_workspace_id,
        approved_organization_membership_id AS organization_membership_id
      FROM app_private.organization_shareable_join_application_request_claims
      WHERE application_id =
        '00000000-0095-7000-0000-000000000901'::uuid;
      GRANT ALL ON project_assignment_receipt TO tongxingzhe_runtime;
      GRANT SELECT ON project_assignment_input TO tongxingzhe_runtime;
      SET ROLE tongxingzhe_runtime;
      INSERT INTO project_assignment_receipt
      SELECT *
      FROM app_data.assign_organization_project_member_for_identity_v1(
        'https://synthetic-project-assignment-upgrade.example/auth/v1',
        'owner',
        '00000000-0096-9000-0000-000000000901',
        (
          SELECT organization_workspace_id
          FROM project_assignment_input
        ),
        '00000000-0095-8000-0000-000000000901',
        (
          SELECT organization_membership_id
          FROM project_assignment_input
        )
      );
      RESET ROLE;
      TABLE project_assignment_receipt;
      DO \$assigned\$
      DECLARE
        receipt project_assignment_receipt%ROWTYPE;
        approval
          app_private.organization_shareable_join_application_request_claims%ROWTYPE;
        creation app_private.organization_creation_request_claims%ROWTYPE;
      BEGIN
        SELECT * INTO STRICT receipt FROM project_assignment_receipt;
        SELECT * INTO STRICT approval
        FROM app_private.organization_shareable_join_application_request_claims
        WHERE application_id =
          '00000000-0095-7000-0000-000000000901'::uuid;
        SELECT * INTO STRICT creation
        FROM app_private.organization_creation_request_claims
        WHERE request_id = '00000000-0095-5000-0000-000000000901'::uuid;

        IF (SELECT count(*) FROM project_assignment_receipt) <> 1
          OR receipt.project_membership_assignment_contract_id
            IS DISTINCT FROM 'organization-project-membership-assignment:v1'
          OR receipt.organization_workspace_id IS DISTINCT FROM
            approval.organization_workspace_id
          OR receipt.project_id IS DISTINCT FROM
            '00000000-0095-8000-0000-000000000901'::uuid
          OR receipt.organization_membership_id IS DISTINCT FROM
            approval.approved_organization_membership_id
          OR receipt.project_membership_id IS NULL
          OR receipt.active_from_utc IS NULL
          OR receipt.inactive_from_utc IS NOT NULL
          OR NOT EXISTS (
            SELECT 1
            FROM app_data.project_memberships AS child
            WHERE child.project_membership_id = receipt.project_membership_id
              AND child.organization_membership_id =
                receipt.organization_membership_id
              AND child.project_id = receipt.project_id
              AND child.active_from_utc = receipt.active_from_utc
              AND child.inactive_from_utc IS NOT DISTINCT FROM
                receipt.inactive_from_utc
          )
          OR NOT EXISTS (
            SELECT 1
            FROM app_private.organization_project_membership_assignment_request_claims
              AS claim
            WHERE claim.request_id =
                '00000000-0096-9000-0000-000000000901'::uuid
              AND claim.actor_app_user_id =
                '00000000-0095-0000-0000-000000000901'::uuid
              AND claim.organization_workspace_id =
                receipt.organization_workspace_id
              AND claim.project_id = receipt.project_id
              AND claim.organization_membership_id =
                receipt.organization_membership_id
              AND claim.project_membership_id = receipt.project_membership_id
              AND claim.active_from_utc = receipt.active_from_utc
              AND claim.inactive_from_utc IS NOT DISTINCT FROM
                receipt.inactive_from_utc
          )
          OR NOT EXISTS (
            SELECT 1
            FROM app_private.organization_project_membership_assignment_audit_events
              AS audit
            WHERE audit.project_membership_assignment_audit_event_id IS NOT NULL
              AND audit.project_membership_assignment_contract_id =
                receipt.project_membership_assignment_contract_id
              AND audit.request_id =
                '00000000-0096-9000-0000-000000000901'::uuid
              AND audit.organization_workspace_id =
                receipt.organization_workspace_id
              AND audit.project_id = receipt.project_id
              AND audit.project_membership_id = receipt.project_membership_id
              AND audit.active_from_utc = receipt.active_from_utc
              AND audit.inactive_from_utc IS NOT DISTINCT FROM
                receipt.inactive_from_utc
          )
          OR (SELECT count(*)
              FROM app_private.organization_project_membership_assignment_request_claims)
            <> 1
          OR (SELECT count(*)
              FROM app_private.organization_project_membership_assignment_request_tombstones)
            <> 0
          OR (SELECT count(*)
              FROM app_private.organization_project_membership_assignment_audit_events)
            <> 1
          OR NOT EXISTS (
            SELECT 1
            FROM app_data.organization_memberships AS membership
            WHERE membership.organization_membership_id =
                approval.approved_organization_membership_id
              AND membership.organization_workspace_id =
                approval.organization_workspace_id
              AND membership.app_user_id =
                '00000000-0095-0000-0000-000000000902'::uuid
              AND membership.active_from_utc = approval.approved_at_utc
              AND membership.inactive_from_utc IS NULL
          )
          OR NOT EXISTS (
            SELECT 1
            FROM app_data.organization_memberships AS membership
            JOIN app_data.organization_owner_assignments AS owner
              ON owner.organization_membership_id =
                membership.organization_membership_id
            WHERE membership.organization_membership_id =
                creation.organization_membership_id
              AND membership.organization_workspace_id =
                creation.organization_workspace_id
              AND membership.app_user_id =
                '00000000-0095-0000-0000-000000000901'::uuid
              AND membership.active_from_utc = creation.created_at_utc
              AND membership.inactive_from_utc IS NULL
              AND owner.organization_owner_assignment_id =
                creation.organization_owner_assignment_id
              AND owner.active_from_utc = creation.created_at_utc
              AND owner.inactive_from_utc IS NULL
          )
          OR (SELECT count(*) FROM app_data.organization_owner_assignments) <> 1
          OR (SELECT count(*)
              FROM app_data.organization_memberships
              WHERE organization_workspace_id = receipt.organization_workspace_id)
            <> 2
          OR (SELECT count(*) FROM app_data.project_memberships) <> 1
          OR (SELECT count(*)
              FROM app_data.management_report_capability_grants) <> 0
          OR (SELECT count(*) FROM app_data.promotion_target_assignments) <> 0
        THEN
          RAISE EXCEPTION '0095→0096 project membership assignment drift';
        END IF;
      END
      \$assigned\$;
    "
)"
if [[ "${project_assignment_receipt}" != \
  organization-project-membership-assignment:v1\|* ]] \
  || [[ "$(printf '%s\n' "${project_assignment_receipt}" \
    | awk -F '|' 'NF == 7 { count++ } END { print count+0 }')" -ne 1 ]]; then
  echo '0096 runtime bridge 没有返回单行完整七字段 receipt。' >&2
  exit 1
fi
project_assignment_legacy_after_write="$(
  docker exec "${container_name}" pg_dump \
    "${project_assignment_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --exclude-table-data=app_data.project_memberships \
    --exclude-table-data=app_private.organization_project_membership_assignment_request_claims \
    --exclude-table-data=app_private.organization_project_membership_assignment_request_tombstones \
    --exclude-table-data=app_private.organization_project_membership_assignment_audit_events \
    --restrict-key=9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d
)"
if [[ "${project_assignment_legacy_before_write}" != \
  "${project_assignment_legacy_after_write}" ]]; then
  echo '0096 assignment 改变旧 link、application、membership 或 owner lineage。' >&2
  exit 1
fi
project_assignment_after_first_write="$(
  docker exec "${container_name}" pg_dump \
    "${project_assignment_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d
)"
project_assignment_replayed_receipt="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${project_assignment_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --quiet \
    --tuples-only \
    --no-align \
    --command="
      CREATE TEMP TABLE project_assignment_input AS
      SELECT
        organization_workspace_id,
        approved_organization_membership_id AS organization_membership_id
      FROM app_private.organization_shareable_join_application_request_claims
      WHERE application_id =
        '00000000-0095-7000-0000-000000000901'::uuid;
      GRANT SELECT ON project_assignment_input TO tongxingzhe_runtime;
      SET ROLE tongxingzhe_runtime;
      SELECT *
      FROM app_data.assign_organization_project_member_for_identity_v1(
        'https://synthetic-project-assignment-upgrade.example/auth/v1',
        'owner',
        '00000000-0096-9000-0000-000000000901',
        (
          SELECT organization_workspace_id
          FROM project_assignment_input
        ),
        '00000000-0095-8000-0000-000000000901',
        (
          SELECT organization_membership_id
          FROM project_assignment_input
        )
      );
      RESET ROLE;
    "
)"
if [[ "${project_assignment_receipt}" != \
  "${project_assignment_replayed_receipt}" ]]; then
  echo '0096 exact replay 改变原七字段 assignment receipt。' >&2
  exit 1
fi
project_assignment_after_exact_replay="$(
  docker exec "${container_name}" pg_dump \
    "${project_assignment_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d
)"
if [[ "${project_assignment_after_first_write}" != \
  "${project_assignment_after_exact_replay}" ]]; then
  echo '0096 exact replay 增加 project membership、claim 或 audit。' >&2
  exit 1
fi
project_assignment_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${project_assignment_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/project-assignment-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${project_assignment_upgrade_replay}" != \
  *'已验证 0096_organization_project_membership_assignment（无需重复执行）'* ]] \
  || [[ "${project_assignment_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0096 重复 migration 没有命中 checksum skip。' >&2
  printf '%s\n' "${project_assignment_upgrade_replay}" >&2
  exit 1
fi
printf '%s\n' "${project_assignment_upgrade_replay}"
project_assignment_after_migration_replay="$(
  docker exec "${container_name}" pg_dump \
    "${project_assignment_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d9d
)"
if [[ "${project_assignment_after_exact_replay}" != \
  "${project_assignment_after_migration_replay}" ]]; then
  echo '重复 0096 migration 改变 assignment 最终业务快照。' >&2
  exit 1
fi
echo '0095→0096 旧批准成员、七字段 assignment、exact replay、checksum 幂等与业务数据不变：通过。'

echo '验证 0096→0097／0098 保留旧 writer 的已提交 owner-transfer claim。'
docker exec "${container_name}" createdb -U postgres tongxingzhe_owner_claim_upgrade
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/owner-claim-baseline-migrations /tmp/owner-claim-upgrade-only && \
   find /workspace/backend/database/migrations -maxdepth 1 -type f \
     \( -name '000[1-9]_*.sql' -o -name '00[1-8][0-9]_*.sql' -o -name '009[0-6]_*.sql' \) \
     -exec cp {} /tmp/owner-claim-baseline-migrations/ \; && \
   test \"\$(find /tmp/owner-claim-baseline-migrations -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 95 && \
   cp /workspace/backend/database/migrations/009[78]_*.sql /tmp/owner-claim-upgrade-only/ && \
   test \"\$(find /tmp/owner-claim-upgrade-only -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 2"
docker exec \
  --env DATABASE_URL=postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_owner_claim_upgrade \
  --env MIGRATION_DIR=/tmp/owner-claim-baseline-migrations \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh >/dev/null
owner_claim_legacy_receipt="$(
  docker exec "${container_name}" psql -U postgres -d tongxingzhe_owner_claim_upgrade \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --file /workspace/backend/database/fixtures/upgrade/0096_organization_owner_transfer_claim.sql
)"
if [[ "${owner_claim_legacy_receipt}" != organization-owner-transfer:v1\|* ]] \
  || [[ "$(printf '%s\n' "${owner_claim_legacy_receipt}" | awk -F '|' 'NF == 5 { count++ } END { print count+0 }')" -ne 1 ]]; then
  echo '0096 旧 writer 没有返回单行完整五字段 receipt。' >&2
  exit 1
fi
owner_claim_before_upgrade="$(
  docker exec "${container_name}" pg_dump \
    postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_owner_claim_upgrade \
    --data-only --schema=app_data --schema=app_private --no-owner --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
docker exec \
  --env DATABASE_URL=postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_owner_claim_upgrade \
  --env MIGRATION_DIR=/tmp/owner-claim-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
owner_claim_after_upgrade="$(
  docker exec "${container_name}" pg_dump \
    postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_owner_claim_upgrade \
    --data-only --schema=app_data --schema=app_private --no-owner --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
if [[ "${owner_claim_before_upgrade}" != "${owner_claim_after_upgrade}" ]]; then
  echo '0097／0098 升级改变旧 claim 或其他 app_data／app_private 业务数据。' >&2
  exit 1
fi
docker exec "${container_name}" psql -U postgres -d tongxingzhe_owner_claim_upgrade \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file /workspace/backend/database/fixtures/upgrade/0098_organization_owner_transfer_end_relationships.sql >/dev/null
owner_claim_before_replay="$(
  docker exec "${container_name}" pg_dump \
    postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_owner_claim_upgrade \
    --data-only --schema=app_data --schema=app_private --no-owner --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
owner_claim_replayed_receipt="$(
  docker exec "${container_name}" psql -U postgres -d tongxingzhe_owner_claim_upgrade \
    --no-psqlrc --set=ON_ERROR_STOP=1 --quiet --tuples-only --no-align \
    --file /workspace/backend/database/fixtures/upgrade/0098_organization_owner_transfer_legacy_replay.sql
)"
if [[ "${owner_claim_legacy_receipt}" != "${owner_claim_replayed_receipt}" ]]; then
  echo '0097／0098 旧 request 的 historical replay 改变原五字段 receipt。' >&2
  exit 1
fi
docker exec \
  --env DATABASE_URL=postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_owner_claim_upgrade \
  --env MIGRATION_DIR=/tmp/owner-claim-baseline-migrations \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh >/dev/null
docker exec \
  --env DATABASE_URL=postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_owner_claim_upgrade \
  --env MIGRATION_DIR=/tmp/owner-claim-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
owner_claim_after_replay="$(
  docker exec "${container_name}" pg_dump \
    postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_owner_claim_upgrade \
    --data-only --schema=app_data --schema=app_private --no-owner --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
if [[ "${owner_claim_before_replay}" != "${owner_claim_after_replay}" ]]; then
  echo '历史 replay 或重复 migration 改变 owner／membership／claim／audit 等业务行。' >&2
  exit 1
fi
echo '0096→0097／0098 旧 claim、完整 receipt、结束关系后的 replay、checksum 幂等与业务数据不变：通过。'

echo '验证 0098→0099 在真实 0093 待审批记录上只新增 reader。'
docker exec "${container_name}" createdb \
  -U postgres \
  "${directory_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/application-directory-upgrade-migrations && \
   find /workspace/backend/database/migrations \
     -maxdepth 1 -type f \
     \( -name '000[1-9]_*.sql' \
        -o -name '00[1-8][0-9]_*.sql' \
        -o -name '009[0-8]_*.sql' \) \
     -exec cp {} /tmp/application-directory-upgrade-migrations/ \; && \
   test \"\$(find /tmp/application-directory-upgrade-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 97"
docker exec \
  --env DATABASE_URL="${directory_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/application-directory-upgrade-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres \
  -d "${directory_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$baseline\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 97
        OR (SELECT max(left(version, 4)) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0098'
        OR to_regprocedure(
          'app_data.list_org_join_applications_for_identity_v1(text,text,uuid)'
        ) IS NOT NULL
      THEN
        RAISE EXCEPTION '0098 directory upgrade baseline drift';
      END IF;
    END
    \$baseline\$;
  " \
  >/dev/null
docker exec \
  --workdir /workspace \
  "${container_name}" \
  psql \
  -U postgres \
  -d "${directory_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --file /workspace/backend/database/fixtures/upgrade/0093_organization_shareable_join_application_pending.sql \
  >/dev/null
directory_upgrade_original_item="$(
  docker exec "${container_name}" psql \
    -U postgres \
    -d "${directory_upgrade_database}" \
    --no-psqlrc \
    --set=ON_ERROR_STOP=1 \
    --tuples-only \
    --no-align \
    --command="
      SELECT jsonb_build_object(
        'application_id', application_id::text,
        'link_id', link_id::text,
        'submitted_at_utc', to_char(submitted_at_utc AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS.US\"Z\"'),
        'expires_at_utc', to_char(expires_at_utc AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS.US\"Z\"')
      )
      FROM app_private.organization_shareable_join_application_request_claims
      WHERE application_id = '00000000-0093-5000-0000-000000000001'
        AND approved_at_utc IS NULL
        AND approved_organization_membership_id IS NULL;
    "
)"
if [[ -z "${directory_upgrade_original_item}" ]]; then
  echo '0093 writer did not commit the old pending application.' >&2
  exit 1
fi
directory_upgrade_before="$(
  docker exec "${container_name}" pg_dump \
    "${directory_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/application-directory-upgrade-only && \
   cp /workspace/backend/database/migrations/0099_*.sql \
     /tmp/application-directory-upgrade-only/ && \
   test \"\$(find /tmp/application-directory-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${directory_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/application-directory-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
directory_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${directory_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/application-directory-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${directory_upgrade_replay}" != *'已验证 0099_organization_shareable_join_application_directory（无需重复执行）'* ]] \
  || [[ "${directory_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0099 directory migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${directory_upgrade_replay}" >&2
  exit 1
fi
printf '%s\n' "${directory_upgrade_replay}"
docker exec "${container_name}" psql \
  -U postgres \
  -d "${directory_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    SET ROLE tongxingzhe_runtime;
    DO \$upgrade\$
    DECLARE
      receipt record;
      item jsonb;
      actual_state text;
      actual_message text;
    BEGIN
      SELECT * INTO STRICT receipt
      FROM app_data.list_org_join_applications_for_identity_v1(
        'https://synthetic-0093.example/auth/v1',
        'owner',
        '00000000-0093-2000-0000-000000000001'
      );
      IF receipt.organization_shareable_join_application_directory_contract_id
          IS DISTINCT FROM 'organization-shareable-join-application-directory:v1'
        OR receipt.organization_workspace_id IS DISTINCT FROM
          '00000000-0093-2000-0000-000000000001'::uuid
        OR receipt.observed_at_utc IS NULL
        OR jsonb_array_length(receipt.applications) <> 1
      THEN
        RAISE EXCEPTION '0098→0099 old pending application directory metadata drift';
      END IF;
      item := receipt.applications->0;
      IF item IS DISTINCT FROM '${directory_upgrade_original_item}'::jsonb
      THEN
        RAISE EXCEPTION '0098→0099 old pending application item drift';
      END IF;

      BEGIN
        PERFORM *
        FROM app_data.list_org_join_applications_for_identity_v1(
          'https://synthetic-0093.example/auth/v1',
          'pending-applicant',
          '00000000-0093-2000-0000-000000000001'
        );
        RAISE EXCEPTION '0099 non-owner directory read was accepted';
      EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS
          actual_state = RETURNED_SQLSTATE,
          actual_message = MESSAGE_TEXT;
        IF actual_state IS DISTINCT FROM '42501'
          OR actual_message IS DISTINCT FROM
            'organization shareable join application directory forbidden'
        THEN
          RAISE EXCEPTION '0099 non-owner directory read drift: % / %',
            actual_state, actual_message;
        END IF;
      END;
    END
    \$upgrade\$;
    RESET ROLE;
  " \
  >/dev/null
directory_upgrade_after="$(
  docker exec "${container_name}" pg_dump \
    "${directory_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
if [[ "${directory_upgrade_before}" != "${directory_upgrade_after}" ]]; then
  echo '0098→0099 directory migration changed app_data/app_private business data.' >&2
  exit 1
fi
echo '0098→0099 旧 0093 待审批记录可读、授权与业务数据不变、checksum 幂等：通过。'

echo '验证 0099→0100 旧组织可申请、恢复并开启新删除周期。'
docker exec "${container_name}" createdb \
  -U postgres \
  "${organization_deletion_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/organization-deletion-upgrade-migrations && \
   find /workspace/backend/database/migrations \
     -maxdepth 1 -type f \
     \( -name '000[1-9]_*.sql' -o -name '00[1-9][0-9]_*.sql' \) \
     -exec cp {} /tmp/organization-deletion-upgrade-migrations/ \; && \
   test \"\$(find /tmp/organization-deletion-upgrade-migrations \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 98"
docker exec \
  --env DATABASE_URL="${organization_deletion_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/organization-deletion-upgrade-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres \
  -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$baseline\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 98
        OR (SELECT max(left(version, 4))
            FROM app_migrations.schema_migrations) IS DISTINCT FROM '0099'
        OR to_regclass(
          'app_private.organization_deletion_current'
        ) IS NOT NULL
        OR to_regprocedure(
          'app_private.request_organization_deletion_v1(uuid,uuid,uuid)'
        ) IS NOT NULL
      THEN
        RAISE EXCEPTION '0099 organization deletion upgrade baseline drift';
      END IF;
    END
    \$baseline\$;
  " \
  >/dev/null
docker exec \
  --workdir /workspace \
  "${container_name}" \
  psql \
  -U postgres \
  -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --file /workspace/backend/database/fixtures/upgrade/0099_organization_deletion_recovery_live.sql \
  >/dev/null
organization_deletion_upgrade_before="$(
  docker exec "${container_name}" pg_dump \
    "${organization_deletion_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --exclude-table='app_private.organization_deletion_*' \
    --no-owner \
    --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/organization-deletion-upgrade-only && \
   cp /workspace/backend/database/migrations/0100_*.sql \
     /tmp/organization-deletion-upgrade-only/ && \
   test \"\$(find /tmp/organization-deletion-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${organization_deletion_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/organization-deletion-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres \
  -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$upgrade\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 99
        OR (SELECT max(left(version, 4))
            FROM app_migrations.schema_migrations) IS DISTINCT FROM '0100'
        OR (SELECT count(*)
            FROM app_private.organization_deletion_current) <> 0
        OR (SELECT count(*)
            FROM app_private.organization_deletion_request_claims) <> 0
        OR (SELECT count(*)
            FROM app_private.organization_deletion_restore_claims) <> 0
        OR (SELECT count(*)
            FROM app_private.organization_deletion_audit_events) <> 0
      THEN
        RAISE EXCEPTION '0099→0100 migration metadata drift';
      END IF;
    END
    \$upgrade\$;
  " \
  >/dev/null
organization_deletion_upgrade_after="$(
  docker exec "${container_name}" pg_dump \
    "${organization_deletion_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --exclude-table='app_private.organization_deletion_*' \
    --no-owner \
    --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
if [[ "${organization_deletion_upgrade_before}" != \
  "${organization_deletion_upgrade_after}" ]]; then
  echo '0100 migration changed existing organization business rows.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres \
  -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$lifecycle\$
    DECLARE
      lifecycle_workspace_id uuid;
      deletion_receipt record;
      restoration_receipt record;
      second_deletion_receipt record;
    BEGIN
      SELECT project.workspace_id INTO STRICT lifecycle_workspace_id
      FROM app_data.projects AS project
      WHERE project.project_id =
        '00000000-0100-6000-8000-000000000901'::uuid;

      SELECT * INTO STRICT deletion_receipt
      FROM app_private.request_organization_deletion_v1(
        '00000000-0100-0000-8000-000000000901'::uuid,
        '00000000-0100-4000-8000-000000000901'::uuid,
        lifecycle_workspace_id
      );
      SELECT * INTO STRICT restoration_receipt
      FROM app_private.restore_organization_v1(
        '00000000-0100-0000-8000-000000000902'::uuid,
        '00000000-0100-5000-8000-000000000901'::uuid,
        lifecycle_workspace_id,
        deletion_receipt.deletion_request_id
      );
      SELECT * INTO STRICT second_deletion_receipt
      FROM app_private.request_organization_deletion_v1(
        '00000000-0100-0000-8000-000000000902'::uuid,
        '00000000-0100-4000-8000-000000000902'::uuid,
        lifecycle_workspace_id
      );

      IF deletion_receipt.organization_deletion_contract_id
          IS DISTINCT FROM 'organization-deletion-request:v1'
        OR restoration_receipt.organization_deletion_restore_contract_id
          IS DISTINCT FROM 'organization-deletion-restore:v1'
        OR restoration_receipt.deletion_request_id IS DISTINCT FROM
          deletion_receipt.deletion_request_id
        OR second_deletion_receipt.deletion_request_id IS NOT DISTINCT FROM
          deletion_receipt.deletion_request_id
        OR (SELECT deleted_at FROM app_data.workspaces
            WHERE app_data.workspaces.workspace_id = lifecycle_workspace_id)
          IS DISTINCT FROM second_deletion_receipt.effective_at_utc
        OR (SELECT count(*)
            FROM app_data.organization_owner_assignments AS assignment
            JOIN app_data.organization_memberships AS membership
              USING (organization_membership_id)
            WHERE membership.organization_workspace_id = lifecycle_workspace_id
              AND assignment.inactive_from_utc IS NULL) <> 2
        OR (SELECT count(*) FROM app_data.projects
            WHERE project_id = '00000000-0100-6000-8000-000000000901'::uuid
              AND workspace_id = lifecycle_workspace_id) <> 1
      THEN
        RAISE EXCEPTION '0099→0100 deletion lifecycle drift';
      END IF;
    END
    \$lifecycle\$;
  " \
  >/dev/null
organization_deletion_before_replay="$(
  docker exec "${container_name}" pg_dump \
    "${organization_deletion_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
organization_deletion_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${organization_deletion_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/organization-deletion-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${organization_deletion_upgrade_replay}" != \
    *'已验证 0100_organization_deletion_recovery_core（无需重复执行）'* ]] \
  || [[ "${organization_deletion_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0100 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${organization_deletion_upgrade_replay}" >&2
  exit 1
fi
printf '%s\n' "${organization_deletion_upgrade_replay}"
organization_deletion_after_replay="$(
  docker exec "${container_name}" pg_dump \
    "${organization_deletion_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
if [[ "${organization_deletion_before_replay}" != \
  "${organization_deletion_after_replay}" ]]; then
  echo '0100 checksum replay changed organization lifecycle rows.' >&2
  exit 1
fi
echo '0099→0100 旧组织删除、跨 owner 恢复、新周期与 98+1 checksum：通过。'

echo '验证 0100 对来源不明的旧组织 deleted_at 失败关闭。'
docker exec "${container_name}" createdb \
  -U postgres \
  "${organization_deletion_preflight_database}"
docker exec \
  --env DATABASE_URL="${organization_deletion_preflight_url}" \
  --env MIGRATION_DIR=/tmp/organization-deletion-upgrade-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
docker exec \
  --workdir /workspace \
  "${container_name}" \
  psql \
  -U postgres \
  -d "${organization_deletion_preflight_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --file /workspace/backend/database/fixtures/upgrade/0099_organization_deletion_recovery_live.sql \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres \
  -d "${organization_deletion_preflight_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    UPDATE app_data.workspaces AS workspace
    SET deleted_at = clock_timestamp()
    FROM app_data.projects AS project
    WHERE project.project_id =
      '00000000-0100-6000-8000-000000000901'::uuid
      AND workspace.workspace_id = project.workspace_id;
  " \
  >/dev/null
if organization_deletion_preflight_output="$(
  docker exec \
    --env DATABASE_URL="${organization_deletion_preflight_url}" \
    --env MIGRATION_DIR=/tmp/organization-deletion-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh 2>&1
)"; then
  echo '0100 migration accepted an organization with unknown deletion provenance.' >&2
  exit 1
fi
if [[ "${organization_deletion_preflight_output}" != \
  *'organization deletion lifecycle provenance unavailable'* ]]; then
  echo '0100 deletion provenance preflight returned an unexpected error.' >&2
  printf '%s\n' "${organization_deletion_preflight_output}" >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres \
  -d "${organization_deletion_preflight_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$preflight\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 98
        OR to_regclass(
          'app_private.organization_deletion_current'
        ) IS NOT NULL
      THEN
        RAISE EXCEPTION '0100 deletion provenance preflight was not atomic';
      END IF;
    END
    \$preflight\$;
  " \
  >/dev/null
echo '0100 来源不明 deleted_at 预检失败且未留下对象：通过。'

echo '验证 0100→0101 组织删除恢复目录升级、无数据写入及 checksum 重放。'
docker exec "${container_name}" bash -lc \
  "mkdir -p /tmp/organization-deletion-directory-upgrade-only && \
   cp /workspace/backend/database/migrations/0101_organization_deletion_recovery_directory.sql \
     /tmp/organization-deletion-directory-upgrade-only/"
organization_directory_upgrade_before="$(
  docker exec "${container_name}" pg_dump \
    "${organization_deletion_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --exclude-table='app_private.organization_deletion_*' \
    --no-owner \
    --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
organization_directory_upgrade_lifecycle_before="$(
  docker exec "${container_name}" pg_dump \
    "${organization_deletion_upgrade_url}" \
    --data-only \
    --table='app_private.organization_deletion_*' \
    --no-owner \
    --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
docker exec \
  --env DATABASE_URL="${organization_deletion_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/organization-deletion-directory-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres \
  -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$directory_upgrade\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations
          WHERE version='0101_organization_deletion_recovery_directory') <> 1
        OR to_regprocedure(
          'app_data.list_organization_deletion_recovery_for_identity_v1(text,text)'
        ) IS NULL
        OR (SELECT count(*) FROM app_private.organization_deletion_current) <> 1
      THEN RAISE EXCEPTION '0100→0101 upgrade lost lifecycle state or omitted directory'; END IF;
    END
    \$directory_upgrade\$;
  " \
  >/dev/null
organization_directory_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${organization_deletion_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/organization-deletion-directory-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${organization_directory_upgrade_replay}" != \
    *'已验证 0101_organization_deletion_recovery_directory（无需重复执行）'* ]] \
  || [[ "${organization_directory_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0101 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${organization_directory_upgrade_replay}" >&2
  exit 1
fi
organization_directory_upgrade_after="$(
  docker exec "${container_name}" pg_dump \
    "${organization_deletion_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --exclude-table='app_private.organization_deletion_*' \
    --no-owner \
    --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
organization_directory_upgrade_lifecycle_after="$(
  docker exec "${container_name}" pg_dump \
    "${organization_deletion_upgrade_url}" \
    --data-only \
    --table='app_private.organization_deletion_*' \
    --no-owner \
    --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
if [[ "${organization_directory_upgrade_before}" != \
    "${organization_directory_upgrade_after}" \
  || "${organization_directory_upgrade_lifecycle_before}" != \
    "${organization_directory_upgrade_lifecycle_after}" ]]; then
  echo '0101 migration or checksum replay changed existing business or lifecycle rows.' >&2
  exit 1
fi
printf '%s\n' "${organization_directory_upgrade_replay}"
echo '0100→0101 live lifecycle rows, no-op checksum replay：通过。'

echo '验证 0101→0102 报告写入 fence 升级、pending 失败关闭与 checksum 重放。'
docker exec "${container_name}" bash -lc \
  "mkdir -p /tmp/organization-report-write-fence-upgrade-only && \
   cp /workspace/backend/database/migrations/0102_organization_report_write_fence.sql \
     /tmp/organization-report-write-fence-upgrade-only/"
organization_write_fence_upgrade_before="$(
  docker exec "${container_name}" pg_dump \
    "${organization_deletion_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
docker exec \
  --env DATABASE_URL="${organization_deletion_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/organization-report-write-fence-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres \
  -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$report_write_fence_upgrade\$
    DECLARE actual_state text; actual_message text;
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 101
        OR (SELECT max(left(version, 4))
            FROM app_migrations.schema_migrations) IS DISTINCT FROM '0102'
        OR (SELECT count(*) FROM app_private.organization_deletion_current) <> 1
        OR (SELECT count(*) FROM pg_trigger
            WHERE tgname = 'a_org_report_write_fence'
              AND NOT tgisinternal) <> 14
      THEN RAISE EXCEPTION '0101→0102 migration metadata or lifecycle drift'; END IF;

      BEGIN
        INSERT INTO app_private.management_report_release_attempts(project_id)
        VALUES ('00000000-0100-6000-8000-000000000901'::uuid);
      EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS actual_state = RETURNED_SQLSTATE,
          actual_message = MESSAGE_TEXT;
      END;
      IF actual_state IS DISTINCT FROM '55000'
        OR actual_message IS DISTINCT FROM
          'organization report write unavailable'
      THEN
        RAISE EXCEPTION '0101→0102 pending write did not fail closed: % / %',
          actual_state, actual_message;
      END IF;
    END
    \$report_write_fence_upgrade\$;
  " \
  >/dev/null
organization_write_fence_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${organization_deletion_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/organization-report-write-fence-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${organization_write_fence_upgrade_replay}" != \
    *'已验证 0102_organization_report_write_fence（无需重复执行）'* ]] \
  || [[ "${organization_write_fence_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0102 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${organization_write_fence_upgrade_replay}" >&2
  exit 1
fi
organization_write_fence_upgrade_after="$(
  docker exec "${container_name}" pg_dump \
    "${organization_deletion_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
if [[ "${organization_write_fence_upgrade_before}" != \
    "${organization_write_fence_upgrade_after}" ]]; then
  echo '0102 migration or checksum replay changed existing business or lifecycle rows.' >&2
  exit 1
fi
printf '%s\n' "${organization_write_fence_upgrade_replay}"
echo '0101→0102 live lifecycle rows, pending fail-closed write, no-op checksum replay：通过。'

echo '验证 0102→0103 恢复期报告读取升级、无数据写入及 checksum 重放。'
docker exec "${container_name}" bash -lc \
  "mkdir -p /tmp/organization-report-recovery-read-upgrade-only && \
   cp /workspace/backend/database/migrations/0103_organization_report_recovery_read.sql \
     /tmp/organization-report-recovery-read-upgrade-only/"
organization_report_read_upgrade_before="$(
  docker exec "${container_name}" pg_dump \
    "${organization_deletion_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
docker exec \
  --env DATABASE_URL="${organization_deletion_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/organization-report-recovery-read-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres \
  -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$report_read_upgrade\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 102
        OR to_regprocedure(
          'app_private.resolve_management_report_recovery_read_authorization_v1(uuid,uuid,text,timestamptz)'
        ) IS NULL
        OR (SELECT count(*) FROM app_private.organization_deletion_current) <> 1
      THEN RAISE EXCEPTION '0102→0103 migration metadata or lifecycle drift'; END IF;
    END
    \$report_read_upgrade\$;
  " \
  >/dev/null
organization_report_read_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${organization_deletion_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/organization-report-recovery-read-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${organization_report_read_upgrade_replay}" != \
    *'已验证 0103_organization_report_recovery_read（无需重复执行）'* ]] \
  || [[ "${organization_report_read_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0103 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${organization_report_read_upgrade_replay}" >&2
  exit 1
fi
organization_report_read_upgrade_after="$(
  docker exec "${container_name}" pg_dump \
    "${organization_deletion_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
if [[ "${organization_report_read_upgrade_before}" != \
    "${organization_report_read_upgrade_after}" ]]; then
  echo '0103 migration or checksum replay changed existing business or lifecycle rows.' >&2
  exit 1
fi
printf '%s\n' "${organization_report_read_upgrade_replay}"
echo '0102→0103 live lifecycle rows, no-op checksum replay：通过。'

echo '验证 0103→0104 组织删除 identity bridge 升级、无数据写入及 checksum 重放。'
docker exec "${container_name}" bash -lc \
  "mkdir -p /tmp/organization-deletion-identity-bridges-upgrade-only && \
   cp /workspace/backend/database/migrations/0104_organization_deletion_identity_bridges.sql \
     /tmp/organization-deletion-identity-bridges-upgrade-only/"
organization_identity_bridges_upgrade_before="$(
  docker exec "${container_name}" pg_dump \
    "${organization_deletion_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
docker exec \
  --env DATABASE_URL="${organization_deletion_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/organization-deletion-identity-bridges-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres \
  -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$identity_bridges_upgrade\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 103
        OR to_regprocedure(
          'app_data.request_organization_deletion_for_identity_v1(text,text,uuid,uuid)'
        ) IS NULL
        OR to_regprocedure(
          'app_data.restore_organization_for_identity_v1(text,text,uuid,uuid,uuid)'
        ) IS NULL
        OR (SELECT count(*) FROM app_private.organization_deletion_current) <> 1
      THEN RAISE EXCEPTION '0103→0104 migration metadata or lifecycle drift'; END IF;
    END
    \$identity_bridges_upgrade\$;
  " \
  >/dev/null
organization_identity_bridges_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${organization_deletion_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/organization-deletion-identity-bridges-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${organization_identity_bridges_upgrade_replay}" != \
    *'已验证 0104_organization_deletion_identity_bridges（无需重复执行）'* ]] \
  || [[ "${organization_identity_bridges_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0104 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${organization_identity_bridges_upgrade_replay}" >&2
  exit 1
fi
organization_identity_bridges_upgrade_after="$(
  docker exec "${container_name}" pg_dump \
    "${organization_deletion_upgrade_url}" \
    --data-only \
    --schema=app_data \
    --schema=app_private \
    --no-owner \
    --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
if [[ "${organization_identity_bridges_upgrade_before}" != \
    "${organization_identity_bridges_upgrade_after}" ]]; then
  echo '0104 migration or checksum replay changed existing business or lifecycle rows.' >&2
  exit 1
fi
printf '%s\n' "${organization_identity_bridges_upgrade_replay}"
echo '0103→0104 live lifecycle rows, no-op checksum replay：通过。'

echo '验证 0104→0105 组织删除 purge_due 原语升级、数据保留及 checksum 重放。'
docker exec "${container_name}" psql \
  -U postgres -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$restored_upgrade_row\$
    DECLARE created_row record; deletion_row record; restoration_row record;
    BEGIN
      SELECT * INTO STRICT created_row
      FROM app_private.create_organization_v1(
        '00000000-0100-0000-8000-000000000901',
        '00000000-0105-1000-8000-000000000901',
        '0104 to 0105 restored attempt');
      SELECT * INTO STRICT deletion_row
      FROM app_private.request_organization_deletion_v1(
        '00000000-0100-0000-8000-000000000901',
        '00000000-0105-4000-8000-000000000901',
        created_row.organization_workspace_id);
      SELECT * INTO STRICT restoration_row
      FROM app_private.restore_organization_v1(
        '00000000-0100-0000-8000-000000000901',
        '00000000-0105-5000-8000-000000000901',
        created_row.organization_workspace_id,
        deletion_row.deletion_request_id);
      IF restoration_row.deletion_request_id IS DISTINCT FROM
          deletion_row.deletion_request_id
        OR (SELECT status FROM app_private.organization_deletion_current
            WHERE organization_workspace_id = created_row.organization_workspace_id)
          IS DISTINCT FROM 'restored'
      THEN RAISE EXCEPTION '0104→0105 restored upgrade row setup drift'; END IF;
    END
    \$restored_upgrade_row\$;
  " >/dev/null
docker exec "${container_name}" bash -lc \
  "mkdir -p /tmp/organization-deletion-purge-due-upgrade-only && \
   cp /workspace/backend/database/migrations/0105_organization_deletion_purge_due.sql \
     /tmp/organization-deletion-purge-due-upgrade-only/"
organization_purge_due_upgrade_before="$(
  docker exec "${container_name}" pg_dump \
    "${organization_deletion_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
docker exec \
  --env DATABASE_URL="${organization_deletion_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/organization-deletion-purge-due-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$purge_due_upgrade\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 104
        OR (SELECT max(left(version, 4)) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0105'
        OR to_regprocedure(
          'app_private.mark_organization_deletion_purge_due_v1(uuid)'
        ) IS NULL
        OR (SELECT count(*) FROM app_private.organization_deletion_current) <> 2
        OR (SELECT count(*) FROM app_private.organization_deletion_current
            WHERE status = 'deletion_pending') <> 1
        OR (SELECT count(*) FROM app_private.organization_deletion_current
            WHERE status = 'restored') <> 1
      THEN RAISE EXCEPTION '0104→0105 migration metadata or lifecycle drift'; END IF;
    END
    \$purge_due_upgrade\$;
  " >/dev/null
organization_purge_due_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${organization_deletion_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/organization-deletion-purge-due-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${organization_purge_due_upgrade_replay}" != \
    *'已验证 0105_organization_deletion_purge_due（无需重复执行）'* ]] \
  || [[ "${organization_purge_due_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0105 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${organization_purge_due_upgrade_replay}" >&2
  exit 1
fi
organization_purge_due_upgrade_after="$(
  docker exec "${container_name}" pg_dump \
    "${organization_deletion_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
if [[ "${organization_purge_due_upgrade_before}" != \
    "${organization_purge_due_upgrade_after}" ]]; then
  echo '0105 migration or checksum replay changed existing business or lifecycle rows.' >&2
  exit 1
fi
printf '%s\n' "${organization_purge_due_upgrade_replay}"
echo '0104→0105 live lifecycle rows, no-op checksum replay：通过。'

echo '验证 0105→0106 owner 删除入口资格升级、数据保留及 checksum 重放。'
docker exec "${container_name}" psql \
  -U postgres -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$eligibility_baseline\$
    BEGIN
      IF (SELECT max(left(version, 4)) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0105'
        OR to_regprocedure(
          'app_data.list_organization_deletion_eligible_for_identity_v1(text,text)'
        ) IS NOT NULL
      THEN RAISE EXCEPTION '0106 eligibility upgrade requires the 0105 baseline'; END IF;
    END
    \$eligibility_baseline\$;
  " >/dev/null
docker exec "${container_name}" bash -lc \
  "mkdir -p /tmp/organization-deletion-eligibility-upgrade-only && \
   cp /workspace/backend/database/migrations/0106_organization_deletion_eligibility.sql \
     /tmp/organization-deletion-eligibility-upgrade-only/"
organization_eligibility_upgrade_before="$(
  docker exec "${container_name}" pg_dump \
    "${organization_deletion_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
docker exec \
  --env DATABASE_URL="${organization_deletion_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/organization-deletion-eligibility-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$eligibility_upgrade\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 105
        OR (SELECT max(left(version, 4)) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0106'
        OR to_regprocedure(
          'app_data.list_organization_deletion_eligible_for_identity_v1(text,text)'
        ) IS NULL
        OR (SELECT count(*) FROM app_private.organization_deletion_current) <> 2
        OR (SELECT count(*) FROM app_private.organization_deletion_current
            WHERE status = 'deletion_pending') <> 1
        OR (SELECT count(*) FROM app_private.organization_deletion_current
            WHERE status = 'restored') <> 1
      THEN RAISE EXCEPTION '0105→0106 migration metadata or lifecycle drift'; END IF;
    END
    \$eligibility_upgrade\$;
  " >/dev/null
docker exec "${container_name}" psql \
  -U postgres -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file /workspace/backend/database/checks/verify_organization_deletion_eligibility.sql \
  --file /workspace/backend/database/fixtures/0106_organization_deletion_eligibility.sql
organization_eligibility_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${organization_deletion_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/organization-deletion-eligibility-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${organization_eligibility_upgrade_replay}" != \
    *'已验证 0106_organization_deletion_eligibility（无需重复执行）'* ]] \
  || [[ "${organization_eligibility_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0106 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${organization_eligibility_upgrade_replay}" >&2
  exit 1
fi
organization_eligibility_upgrade_after="$(
  docker exec "${container_name}" pg_dump \
    "${organization_deletion_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
if [[ "${organization_eligibility_upgrade_before}" != \
    "${organization_eligibility_upgrade_after}" ]]; then
  echo '0106 migration or checksum replay changed existing business or lifecycle rows.' >&2
  exit 1
fi
printf '%s\n' "${organization_eligibility_upgrade_replay}"
echo '0105→0106 live lifecycle rows, no-op checksum replay：通过。'

echo '验证 0106→0107 管理报告 request 锁序升级、数据保留及 checksum 重放。'
docker exec "${container_name}" psql \
  -U postgres -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$request_lock_order_baseline\$
    BEGIN
      IF (SELECT max(left(version, 4)) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0106'
        OR (SELECT count(*) FROM app_migrations.schema_migrations) <> 105
      THEN RAISE EXCEPTION '0107 lock-order upgrade requires the 0106 baseline'; END IF;
    END
    \$request_lock_order_baseline\$;
  " >/dev/null
docker exec "${container_name}" bash -lc \
  "mkdir -p /tmp/management-report-request-lock-order-upgrade-only && \
   cp /workspace/backend/database/migrations/0107_management_report_request_lock_order.sql \
     /tmp/management-report-request-lock-order-upgrade-only/"
report_request_lock_order_upgrade_before="$(
  docker exec "${container_name}" pg_dump \
    "${organization_deletion_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
docker exec \
  --env DATABASE_URL="${organization_deletion_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/management-report-request-lock-order-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$request_lock_order_upgrade\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 106
        OR (SELECT max(left(version, 4)) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0107'
        OR (SELECT count(*) FROM app_private.organization_deletion_current) <> 2
        OR (SELECT count(*) FROM app_private.organization_deletion_current
            WHERE status = 'deletion_pending') <> 1
        OR (SELECT count(*) FROM app_private.organization_deletion_current
            WHERE status = 'restored') <> 1
      THEN RAISE EXCEPTION '0106→0107 migration metadata or lifecycle drift'; END IF;
    END
    \$request_lock_order_upgrade\$;
  " >/dev/null
docker exec "${container_name}" psql \
  -U postgres -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file /workspace/backend/database/checks/verify_management_report_request_lock_order.sql \
  --file /workspace/backend/database/fixtures/0107_management_report_request_lock_order.sql
report_request_lock_order_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${organization_deletion_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/management-report-request-lock-order-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${report_request_lock_order_upgrade_replay}" != \
    *'已验证 0107_management_report_request_lock_order（无需重复执行）'* ]] \
  || [[ "${report_request_lock_order_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0107 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${report_request_lock_order_upgrade_replay}" >&2
  exit 1
fi
report_request_lock_order_upgrade_after="$(
  docker exec "${container_name}" pg_dump \
    "${organization_deletion_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --no-owner --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
if [[ "${report_request_lock_order_upgrade_before}" != \
    "${report_request_lock_order_upgrade_after}" ]]; then
  echo '0107 migration or checksum replay changed existing business or lifecycle rows.' >&2
  exit 1
fi
printf '%s\n' "${report_request_lock_order_upgrade_replay}"
echo '0106→0107 live lifecycle rows, no-op checksum replay：通过。'

echo '验证 0107→0108 组织清除基础升级、数据保留及 checksum 重放。'
docker exec "${container_name}" psql \
  -U postgres -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$purge_foundation_baseline\$
    BEGIN
      IF (SELECT max(left(version, 4)) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0107'
        OR (SELECT count(*) FROM app_migrations.schema_migrations) <> 106
      THEN RAISE EXCEPTION '0108 purge foundation upgrade requires the 0107 baseline'; END IF;
    END
    \$purge_foundation_baseline\$;
  " >/dev/null
docker exec "${container_name}" bash -lc \
  "mkdir -p /tmp/organization-purge-foundation-upgrade-only && \
   cp /workspace/backend/database/migrations/0108_organization_purge_foundation.sql \
     /tmp/organization-purge-foundation-upgrade-only/"
organization_purge_foundation_upgrade_before="$(
  docker exec "${container_name}" pg_dump \
    "${organization_deletion_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --exclude-table=app_private.organization_purge_request_tombstones \
    --exclude-table=app_private.organization_purge_delete_authorizations \
    --no-owner --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
docker exec \
  --env DATABASE_URL="${organization_deletion_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/organization-purge-foundation-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$purge_foundation_upgrade\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 107
        OR (SELECT max(left(version, 4)) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0108'
        OR (SELECT count(*) FROM app_private.organization_deletion_current) <> 2
        OR (SELECT count(*) FROM app_private.organization_deletion_current
            WHERE status = 'deletion_pending') <> 1
        OR (SELECT count(*) FROM app_private.organization_deletion_current
            WHERE status = 'restored') <> 1
      THEN RAISE EXCEPTION '0107→0108 migration metadata or lifecycle drift'; END IF;
    END
    \$purge_foundation_upgrade\$;
  " >/dev/null
docker exec "${container_name}" psql \
  -U postgres -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file /workspace/backend/database/checks/verify_organization_purge_foundation.sql \
  --file /workspace/backend/database/fixtures/0108_organization_purge_foundation.sql
docker exec "${container_name}" psql -X -v ON_ERROR_STOP=1 \
  -U postgres -d "${organization_deletion_upgrade_database}" \
  -c "DO \$empty_0108\$ BEGIN
    IF EXISTS (SELECT 1 FROM app_private.organization_purge_request_tombstones)
      OR EXISTS (SELECT 1 FROM app_private.organization_purge_delete_authorizations)
    THEN RAISE EXCEPTION '0108 upgrade/rollback fixture left purge rows'; END IF;
  END \$empty_0108\$;"
organization_purge_foundation_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${organization_deletion_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/organization-purge-foundation-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${organization_purge_foundation_upgrade_replay}" != \
    *'已验证 0108_organization_purge_foundation（无需重复执行）'* ]] \
  || [[ "${organization_purge_foundation_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0108 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${organization_purge_foundation_upgrade_replay}" >&2
  exit 1
fi
organization_purge_foundation_upgrade_after="$(
  docker exec "${container_name}" pg_dump \
    "${organization_deletion_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private \
    --exclude-table=app_private.organization_purge_request_tombstones \
    --exclude-table=app_private.organization_purge_delete_authorizations \
    --no-owner --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
if [[ "${organization_purge_foundation_upgrade_before}" != \
    "${organization_purge_foundation_upgrade_after}" ]]; then
  echo '0108 migration or checksum replay changed existing business or lifecycle rows.' >&2
  exit 1
fi
printf '%s\n' "${organization_purge_foundation_upgrade_replay}"
echo '0107→0108 live lifecycle rows, no-op checksum replay：通过。'

echo '验证 0108→0109 既有丰富组织图、数据保留、checksum 与终结清除。'
docker exec "${container_name}" psql -U postgres -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --command="
    DO \$baseline\$ BEGIN
      IF (SELECT max(left(version,4)) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0108'
        OR (SELECT count(*) FROM app_migrations.schema_migrations)<>107 THEN
        RAISE EXCEPTION '0109 upgrade requires exact 0108 baseline'; END IF;
    END \$baseline\$;" \
  --command='BEGIN;' \
  --file=/workspace/backend/database/fixtures/shared/organization_purge_finalizer_seed.sql \
  --command="CREATE TABLE public.fixture_0109_upgrade_preserved AS TABLE fixture_0109_preserved;
    CREATE TABLE public.fixture_0109_upgrade_root AS
      SELECT organization_workspace_id,(SELECT deletion_request_id FROM fixture_0109_cycle) AS cycle
      FROM fixture_0109_org; COMMIT;"
docker exec "${container_name}" bash -lc \
  'mkdir -p /tmp/organization-purge-finalizer-upgrade-only && cp /workspace/backend/database/migrations/0109_organization_purge_finalizer.sql /tmp/organization-purge-finalizer-upgrade-only/'
organization_purge_finalizer_upgrade_before="$(
  docker exec "${container_name}" pg_dump "${organization_deletion_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private --no-owner --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
docker exec --env DATABASE_URL="${organization_deletion_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/organization-purge-finalizer-upgrade-only "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql -U postgres -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_organization_purge_finalizer.sql \
  --command="DO \$metadata\$ BEGIN
    IF (SELECT max(left(version,4)) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0109'
      OR (SELECT count(*) FROM app_migrations.schema_migrations)<>108 THEN
      RAISE EXCEPTION '0108→0109 migration metadata drift'; END IF;
    END \$metadata\$;"
organization_purge_finalizer_upgrade_replay="$(
  docker exec --env DATABASE_URL="${organization_deletion_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/organization-purge-finalizer-upgrade-only "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${organization_purge_finalizer_upgrade_replay}" != \
    *'已验证 0109_organization_purge_finalizer（无需重复执行）'* ]] \
  || [[ "${organization_purge_finalizer_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0109 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${organization_purge_finalizer_upgrade_replay}" >&2
  exit 1
fi
organization_purge_finalizer_upgrade_after="$(
  docker exec "${container_name}" pg_dump "${organization_deletion_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private --no-owner --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
if [[ "${organization_purge_finalizer_upgrade_before}" != "${organization_purge_finalizer_upgrade_after}" ]]; then
  echo '0109 migration or checksum replay changed existing rich business/lifecycle rows.' >&2
  exit 1
fi
docker exec "${container_name}" psql -U postgres -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --command="BEGIN;
    CREATE TEMP TABLE fixture_0109_upgrade_completed AS
      SELECT receipt.* FROM public.fixture_0109_upgrade_root root,
      LATERAL app_private.finalize_organization_purge_v1(root.organization_workspace_id,root.cycle) receipt;
    DO \$upgrade_purge\$
    DECLARE checked_relation text; actual_rows jsonb; expected_rows jsonb;
    BEGIN
      IF (SELECT count(*) FROM fixture_0109_upgrade_completed)<>1
        OR EXISTS (SELECT 1 FROM app_private.organization_purge_delete_authorizations)
        OR EXISTS (SELECT 1 FROM app_private.organization_deletion_current a JOIN public.fixture_0109_upgrade_root r
          ON a.organization_workspace_id=r.organization_workspace_id)
        OR (SELECT count(DISTINCT claim_family) FROM app_private.organization_purge_request_tombstones)<>21
        OR EXISTS (SELECT 1 FROM fixture_0109_upgrade_completed completed CROSS JOIN public.fixture_0109_upgrade_root root
          CROSS JOIN LATERAL app_private.finalize_organization_purge_v1(root.organization_workspace_id,root.cycle) retry
          WHERE to_jsonb(completed) IS DISTINCT FROM to_jsonb(retry)) THEN
        RAISE EXCEPTION '0109 upgraded graph completion/retry/auth drift'; END IF;
      FOR checked_relation IN SELECT format('%I.%I',n.nspname,c.relname) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
        WHERE n.nspname IN ('app_data','app_private') AND c.relkind='r' AND c.relname NOT LIKE '%request_tombstones' LOOP
        EXECUTE format('SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),''[]''::jsonb) FROM %s t',checked_relation) INTO actual_rows;
        SELECT coalesce(jsonb_agg(row_data ORDER BY row_data::text),'[]'::jsonb) INTO expected_rows
          FROM public.fixture_0109_upgrade_preserved WHERE relation_name=checked_relation;
        IF actual_rows IS DISTINCT FROM expected_rows THEN RAISE EXCEPTION '0109 upgraded purge changed control or left payload in %',checked_relation; END IF;
      END LOOP;
    END \$upgrade_purge\$;
    COMMIT;"
printf '%s\n' "${organization_purge_finalizer_upgrade_replay}"
echo '0108→0109 committed rich graph preserved, atomic finalizer, no-op checksum replay：通过。'

echo '验证 0109→0110 旧 original-region 报表及 receipt 不变、hex UUID 真实 release 与 checksum 重放。'
docker exec "${container_name}" psql -U postgres -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --set=original_region_project_id=00000110-0000-4000-8000-000000000001 \
  --command="DO \$baseline\$ BEGIN
    IF (SELECT max(left(version,4)) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0109'
      OR (SELECT count(*) FROM app_migrations.schema_migrations)<>108 THEN
      RAISE EXCEPTION '0110 upgrade requires exact 0109 baseline'; END IF;
    END \$baseline\$;" \
  --command='BEGIN;' \
  --file=/workspace/backend/database/fixtures/shared/original_region_report_project_uuid_seed.sql \
  --command='CREATE TABLE public.fixture_0110_upgrade_receipt AS
    SELECT context.app_user_id,context.project_id,context.release_request_id,receipt.receipt
    FROM fixture_0110_context context CROSS JOIN fixture_0110_receipt receipt; COMMIT;'
docker exec "${container_name}" bash -lc \
  'mkdir -p /tmp/original-region-report-project-uuid-upgrade-only && cp /workspace/backend/database/migrations/0110_original_region_report_project_uuid.sql /tmp/original-region-report-project-uuid-upgrade-only/'
original_region_project_uuid_upgrade_before="$(
  docker exec "${container_name}" pg_dump "${organization_deletion_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private --no-owner --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
docker exec --env DATABASE_URL="${organization_deletion_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/original-region-report-project-uuid-upgrade-only "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql -U postgres -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/0110_original_region_report_project_uuid.sql \
  --command="DO \$metadata\$ BEGIN
    IF (SELECT max(left(version,4)) FROM app_migrations.schema_migrations) IS DISTINCT FROM '0110'
      OR (SELECT count(*) FROM app_migrations.schema_migrations)<>109 THEN
      RAISE EXCEPTION '0109→0110 migration metadata drift'; END IF;
    END \$metadata\$;"
original_region_project_uuid_upgrade_replay="$(
  docker exec --env DATABASE_URL="${organization_deletion_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/original-region-report-project-uuid-upgrade-only "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${original_region_project_uuid_upgrade_replay}" != \
    *'已验证 0110_original_region_report_project_uuid（无需重复执行）'* ]] \
  || [[ "${original_region_project_uuid_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0110 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${original_region_project_uuid_upgrade_replay}" >&2
  exit 1
fi
docker exec "${container_name}" psql -U postgres -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 --command="DO \$legacy_receipt\$ BEGIN
    IF (SELECT count(*) FROM public.fixture_0110_upgrade_receipt)<>1
      OR EXISTS (SELECT 1 FROM public.fixture_0110_upgrade_receipt saved
        WHERE app_private.release_management_original_region_report_snapshot_v1(
          saved.release_request_id,saved.app_user_id,saved.project_id,
          'contact_sessions_by_original_region_two_periods',1) IS DISTINCT FROM saved.receipt)
      THEN RAISE EXCEPTION '0110 changed legacy original-region release receipt'; END IF;
    END \$legacy_receipt\$;"
original_region_project_uuid_upgrade_after="$(
  docker exec "${container_name}" pg_dump "${organization_deletion_upgrade_url}" \
    --data-only --schema=app_data --schema=app_private --no-owner --no-privileges \
    --restrict-key=7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b7b
)"
if [[ "${original_region_project_uuid_upgrade_before}" != "${original_region_project_uuid_upgrade_after}" ]]; then
  echo '0110 migration, fixture or checksum replay changed existing business/report/receipt rows.' >&2
  exit 1
fi
docker exec "${container_name}" psql -U postgres -d "${organization_deletion_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --set=original_region_project_id=f2458ab8-c322-4abc-8def-74bd3f9b34c0 \
  --command='BEGIN;' \
  --file=/workspace/backend/database/fixtures/shared/original_region_report_project_uuid_seed.sql \
  --command='ROLLBACK;'
printf '%s\n' "${original_region_project_uuid_upgrade_replay}"
echo '0109→0110 committed report/receipt preserved, hex UUID release/replay, no-op checksum replay：通过。'

echo '验证 0112→0113 既有 import/export、函数身份与对象资料不变。'
docker exec "${container_name}" createdb \
  -U postgres \
  "${personal_target_pair_upgrade_database}"
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/personal-target-pair-upgrade-baseline && \
   find /workspace/backend/database/migrations \
     -maxdepth 1 -type f \
     \( -name '000[1-9]_*.sql' -o -name '00[1-9][0-9]_*.sql' \
        -o -name '010[0-9]_*.sql' -o -name '011[0-2]_*.sql' \) \
     -exec cp {} /tmp/personal-target-pair-upgrade-baseline/ \; && \
   test \"\$(find /tmp/personal-target-pair-upgrade-baseline \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 111"
docker exec \
  --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-target-pair-upgrade-baseline \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$baseline\$
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 111
        OR (SELECT max(left(version, 4))
            FROM app_migrations.schema_migrations) IS DISTINCT FROM '0112'
        OR to_regclass(
          'app_private.personal_target_pair_preview_receipts'
        ) IS NOT NULL
        OR EXISTS (
          SELECT 1
          FROM pg_catalog.pg_attribute AS attribute_row
          WHERE attribute_row.attrelid = 'app_data.promotion_targets'::regclass
            AND attribute_row.attname = 'profile_revision'
            AND NOT attribute_row.attisdropped
        )
      THEN
        RAISE EXCEPTION '0112 personal target pair upgrade baseline drift';
      END IF;
    END
    \$baseline\$;
  " \
  --file=/workspace/backend/database/fixtures/upgrade/0112_personal_target_pair_preview_live.sql \
  >/dev/null
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/personal-target-pair-upgrade-only && \
   cp /workspace/backend/database/migrations/0113_personal_target_pair_preview.sql \
     /tmp/personal-target-pair-upgrade-only/ && \
   test \"\$(find /tmp/personal-target-pair-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-target-pair-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_pair_preview.sql \
  --command="
    DO \$upgrade\$
    DECLARE
      current_target jsonb;
      current_assignments jsonb;
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 112
        OR (SELECT max(left(version, 4))
            FROM app_migrations.schema_migrations) IS DISTINCT FROM '0113'
        OR EXISTS (
          SELECT 1
          FROM public.fixture_0113_upgrade_catalog AS saved
          LEFT JOIN pg_catalog.pg_proc AS current_function
            ON current_function.oid = saved.function_oid
          WHERE current_function.oid IS NULL
            OR current_function.oid::regprocedure::text <> saved.function_name
            OR current_function.proowner <> saved.function_owner
            OR current_function.proacl IS DISTINCT FROM saved.function_acl
            OR pg_catalog.pg_get_function_result(current_function.oid)
              IS DISTINCT FROM saved.function_result
        )
        OR NOT EXISTS (
          SELECT 1
          FROM public.fixture_0113_upgrade_capabilities AS saved
          CROSS JOIN LATERAL app_data.list_personal_project_contexts(
            'https://synthetic-0113-upgrade.example.test', 'owner'
          ) AS current_context
          WHERE current_context.is_current
            AND current_context.capabilities @> saved.capabilities
            AND cardinality(current_context.capabilities) =
              cardinality(saved.capabilities) + 1
            AND 'manage_assigned_target_merges' =
              ANY(current_context.capabilities)
        )
        OR (SELECT count(*)
            FROM app_private.personal_target_pair_preview_receipts) <> 0
        OR (SELECT count(*)
            FROM app_private.personal_target_pair_preview_audit_events) <> 0
      THEN
        RAISE EXCEPTION '0112→0113 catalog, capability or metadata drift';
      END IF;

      SELECT to_jsonb(target_row) - 'profile_revision'
      INTO STRICT current_target
      FROM app_data.promotion_targets AS target_row
      JOIN public.fixture_0113_upgrade_state AS saved
        ON saved.promotion_target_id = target_row.promotion_target_id
      WHERE target_row.profile_revision = 1;
      SELECT jsonb_agg(to_jsonb(assignment_row)
        ORDER BY assignment_row.assignment_id)
      INTO STRICT current_assignments
      FROM app_data.promotion_target_assignments AS assignment_row
      JOIN public.fixture_0113_upgrade_state AS saved
        ON saved.promotion_target_id = assignment_row.promotion_target_id;
      IF current_target IS DISTINCT FROM (
          SELECT target_document FROM public.fixture_0113_upgrade_state
        )
        OR current_assignments IS DISTINCT FROM (
          SELECT assignment_documents FROM public.fixture_0113_upgrade_state
        )
        OR (SELECT count(*)
            FROM app_private.personal_target_csv_import_previews) <>
          (SELECT import_preview_count
           FROM public.fixture_0113_upgrade_state)
        OR (SELECT count(*)
            FROM app_private.personal_target_csv_import_request_claims) <>
          (SELECT import_claim_count
           FROM public.fixture_0113_upgrade_state)
        OR (SELECT count(*)
            FROM app_private.personal_target_csv_import_audit_events) <>
          (SELECT import_audit_count
           FROM public.fixture_0113_upgrade_state)
        OR (SELECT count(*)
            FROM app_private.personal_target_pii_export_events) <>
          (SELECT export_audit_count
           FROM public.fixture_0113_upgrade_state)
      THEN
        RAISE EXCEPTION '0113 changed existing target/import/export state';
      END IF;
    END
    \$upgrade\$;

    BEGIN;
    CREATE TEMP TABLE fixture_0113_after_context ON COMMIT DROP AS
    SELECT project_id FROM public.fixture_0113_upgrade_context;
    GRANT SELECT ON fixture_0113_after_context TO tongxingzhe_runtime;
    SET LOCAL ROLE tongxingzhe_runtime;
    CREATE TEMP TABLE fixture_0113_after_input ON COMMIT DROP AS
    SELECT jsonb_build_array(jsonb_build_object(
      'target_type', 'person',
      'display_name', '0113 upgraded import target',
      'phone', '+1 312 555 0114',
      'email', 'upgrade-0113-after@example.test'
    )) AS rows;
    CREATE TEMP TABLE fixture_0113_after_preview ON COMMIT DROP AS
    SELECT preview.*
    FROM fixture_0113_after_input AS input_row
    CROSS JOIN LATERAL app_data.preview_personal_target_csv_import_v1(
      'https://synthetic-0113-upgrade.example.test',
      'owner',
      (SELECT project_id FROM fixture_0113_after_context),
      input_row.rows
    ) AS preview;
    CREATE TEMP TABLE fixture_0113_after_confirm ON COMMIT DROP AS
    SELECT confirmed.*
    FROM fixture_0113_after_input AS input_row
    CROSS JOIN fixture_0113_after_preview AS preview_row
    CROSS JOIN LATERAL app_data.confirm_personal_target_csv_import_v1(
      'https://synthetic-0113-upgrade.example.test',
      'owner',
      (SELECT project_id FROM fixture_0113_after_context),
      preview_row.preview_id,
      '00000000-0113-4000-8000-000000000002'::uuid,
      input_row.rows,
      '[\"create\"]'::jsonb
    ) AS confirmed;
    CREATE TEMP TABLE fixture_0113_after_export ON COMMIT DROP AS
    SELECT convert_from(
      app_data.prepare_personal_target_pii_export_v1(
        'https://synthetic-0113-upgrade.example.test',
        'owner',
        (SELECT project_id FROM fixture_0113_after_context),
        clock_timestamp() - interval '1 minute'
      ),
      'UTF8'
    )::jsonb AS document;
    DO \$old_apis\$
    BEGIN
      IF NOT EXISTS (
        SELECT 1 FROM fixture_0113_after_confirm
        WHERE outcome = 'confirmed'
          AND row_count = 1
          AND created_count = 1
      ) OR NOT EXISTS (
        SELECT 1 FROM fixture_0113_after_export
        WHERE jsonb_array_length(document->'targets') = 2
          AND EXISTS (
            SELECT 1 FROM jsonb_array_elements(document->'targets') AS target
            WHERE target->>'display_name' = '0112 baseline imported target'
          )
          AND EXISTS (
            SELECT 1 FROM jsonb_array_elements(document->'targets') AS target
            WHERE target->>'display_name' = '0113 upgraded import target'
          )
      ) THEN
        RAISE EXCEPTION '0113 broke 0111 import or 0112 export behavior';
      END IF;
    END
    \$old_apis\$;
    ROLLBACK;
  " \
  >/dev/null
personal_target_pair_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-target-pair-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_target_pair_upgrade_replay}" != \
    *'已验证 0113_personal_target_pair_preview（无需重复执行）'* ]] \
  || [[ "${personal_target_pair_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0113 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${personal_target_pair_upgrade_replay}" >&2
  exit 1
fi
printf '%s\n' "${personal_target_pair_upgrade_replay}"
echo '0112→0113 import/export、函数身份、既有资料与 checksum 幂等：通过。'

echo '验证 0113→0114 既有 receipt、contact/项目关系事实、函数身份与 import/export 不变。'
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0113_personal_target_merge_generation_fence_live.sql \
  >/dev/null
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/personal-target-merge-generation-upgrade-only && \
   cp /workspace/backend/database/migrations/0114_personal_target_merge_generation_fence.sql \
     /tmp/personal-target-merge-generation-upgrade-only/ && \
   test \"\$(find /tmp/personal-target-merge-generation-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-target-merge-generation-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_merge_generation_fence.sql \
  --command="
    DO \$upgrade\$
    DECLARE
      current_contact_link jsonb;
      current_relationship jsonb;
      current_revisions jsonb;
      current_receipts jsonb;
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 113
        OR (SELECT max(left(version, 4))
            FROM app_migrations.schema_migrations) IS DISTINCT FROM '0114'
        OR EXISTS (
          SELECT 1
          FROM public.fixture_0114_upgrade_catalog AS saved
          LEFT JOIN pg_catalog.pg_proc AS current_function
            ON current_function.oid = saved.function_oid
          WHERE current_function.oid IS NULL
            OR current_function.oid::regprocedure::text <> saved.function_name
            OR current_function.proowner <> saved.function_owner
            OR current_function.proacl IS DISTINCT FROM saved.function_acl
            OR pg_catalog.pg_get_function_result(current_function.oid)
              IS DISTINCT FROM saved.function_result
        )
        OR EXISTS (
          SELECT 1
          FROM public.fixture_0113_upgrade_catalog AS saved
          LEFT JOIN pg_catalog.pg_proc AS current_function
            ON current_function.oid = saved.function_oid
          WHERE current_function.oid IS NULL
            OR current_function.oid::regprocedure::text <> saved.function_name
            OR current_function.proowner <> saved.function_owner
            OR current_function.proacl IS DISTINCT FROM saved.function_acl
            OR pg_catalog.pg_get_function_result(current_function.oid)
              IS DISTINCT FROM saved.function_result
        )
        OR (SELECT count(*)
            FROM app_private.personal_target_merge_generations_v1) <> 0
        OR (SELECT count(*)
            FROM app_private.personal_target_merge_generation_members_v1) <> 0
        OR (SELECT count(*)
            FROM app_private.personal_target_merge_active_members_v1) <> 0
        OR EXISTS (
          SELECT 1 FROM app_data.contact_target_links
          WHERE merge_generation_id IS NOT NULL
        )
        OR EXISTS (
          SELECT 1 FROM app_data.promotion_target_project_relationships
          WHERE merge_generation_id IS NOT NULL
        )
        OR EXISTS (
          SELECT 1 FROM app_data.promotion_target_relationship_revisions
          WHERE merge_generation_id IS NOT NULL
        )
      THEN
        RAISE EXCEPTION '0113→0114 catalog, metadata or backfill drift';
      END IF;

      SELECT to_jsonb(link_row) - 'merge_generation_id'
      INTO STRICT current_contact_link
      FROM app_data.contact_target_links AS link_row
      JOIN public.fixture_0114_upgrade_state AS saved
        ON saved.first_target_id = link_row.promotion_target_id
      WHERE link_row.contact_id = 'contact-0114-upgrade-preexisting'
        AND link_row.revision_number = 1;
      SELECT to_jsonb(relationship_row) - 'merge_generation_id'
      INTO STRICT current_relationship
      FROM app_data.promotion_target_project_relationships AS relationship_row
      JOIN public.fixture_0114_upgrade_state AS saved
        ON saved.first_target_id = relationship_row.promotion_target_id
      JOIN public.fixture_0113_upgrade_context AS context_row
        ON context_row.project_id = relationship_row.project_id;
      SELECT jsonb_agg(
        to_jsonb(revision_row) - 'merge_generation_id'
        ORDER BY revision_row.revision_number
      )
      INTO STRICT current_revisions
      FROM app_data.promotion_target_relationship_revisions AS revision_row
      JOIN public.fixture_0114_upgrade_state AS saved
        ON saved.first_target_id = revision_row.promotion_target_id
      JOIN public.fixture_0113_upgrade_context AS context_row
        ON context_row.project_id = revision_row.project_id;
      SELECT jsonb_agg(to_jsonb(receipt) ORDER BY receipt.preview_id)
      INTO STRICT current_receipts
      FROM app_private.personal_target_pair_preview_receipts AS receipt;

      IF current_contact_link IS DISTINCT FROM (
          SELECT contact_link_document FROM public.fixture_0114_upgrade_state
        )
        OR current_relationship IS DISTINCT FROM (
          SELECT relationship_document FROM public.fixture_0114_upgrade_state
        )
        OR current_revisions IS DISTINCT FROM (
          SELECT revision_documents FROM public.fixture_0114_upgrade_state
        )
        OR current_receipts IS DISTINCT FROM (
          SELECT receipt_documents FROM public.fixture_0114_upgrade_state
        )
      THEN
        RAISE EXCEPTION '0114 changed existing receipt/contact/relationship facts';
      END IF;
    END
    \$upgrade\$;

    BEGIN;
    DO \$preview_contracts\$
    DECLARE
      deleted_count integer;
    BEGIN
      IF (
        SELECT count(*)
        FROM public.fixture_0114_upgrade_state AS saved
        CROSS JOIN LATERAL
          app_private.validate_personal_target_pair_preview_v1(
            (SELECT app_user_id FROM public.fixture_0113_upgrade_context),
            (SELECT project_id FROM public.fixture_0113_upgrade_context),
            saved.live_preview_id,
            clock_timestamp()
          )
      ) <> 1 THEN
        RAISE EXCEPTION '0114 changed the existing preview validator';
      END IF;
      deleted_count :=
        app_private.cleanup_personal_target_pair_preview_receipts_v1();
      IF deleted_count <> 1
        OR EXISTS (
          SELECT 1
          FROM app_private.personal_target_pair_preview_receipts
          WHERE preview_id =
            '00000000-0114-4000-8000-0000000000e1'::uuid
        )
        OR NOT EXISTS (
          SELECT 1
          FROM app_private.personal_target_pair_preview_receipts AS receipt
          JOIN public.fixture_0114_upgrade_state AS saved
            ON saved.live_preview_id = receipt.preview_id
        )
      THEN
        RAISE EXCEPTION '0114 changed preview cleanup behavior';
      END IF;
    END
    \$preview_contracts\$;
    ROLLBACK;

    BEGIN;
    CREATE TEMP TABLE fixture_0114_after_context ON COMMIT DROP AS
    SELECT project_id FROM public.fixture_0113_upgrade_context;
    GRANT SELECT ON fixture_0114_after_context TO tongxingzhe_runtime;
    SET LOCAL ROLE tongxingzhe_runtime;
    CREATE TEMP TABLE fixture_0114_after_input ON COMMIT DROP AS
    SELECT jsonb_build_array(jsonb_build_object(
      'target_type', 'person',
      'display_name', '0114 upgraded import target',
      'phone', '+1 312 555 0115',
      'email', 'upgrade-0114-after@example.test'
    )) AS rows;
    CREATE TEMP TABLE fixture_0114_after_preview ON COMMIT DROP AS
    SELECT preview.*
    FROM fixture_0114_after_input AS input_row
    CROSS JOIN LATERAL app_data.preview_personal_target_csv_import_v1(
      'https://synthetic-0113-upgrade.example.test',
      'owner',
      (SELECT project_id FROM fixture_0114_after_context),
      input_row.rows
    ) AS preview;
    CREATE TEMP TABLE fixture_0114_after_confirm ON COMMIT DROP AS
    SELECT confirmed.*
    FROM fixture_0114_after_input AS input_row
    CROSS JOIN fixture_0114_after_preview AS preview_row
    CROSS JOIN LATERAL app_data.confirm_personal_target_csv_import_v1(
      'https://synthetic-0113-upgrade.example.test',
      'owner',
      (SELECT project_id FROM fixture_0114_after_context),
      preview_row.preview_id,
      '00000000-0114-4000-8000-000000000003'::uuid,
      input_row.rows,
      '[\"create\"]'::jsonb
    ) AS confirmed;
    CREATE TEMP TABLE fixture_0114_after_export ON COMMIT DROP AS
    SELECT convert_from(
      app_data.prepare_personal_target_pii_export_v1(
        'https://synthetic-0113-upgrade.example.test',
        'owner',
        (SELECT project_id FROM fixture_0114_after_context),
        clock_timestamp() - interval '1 minute'
      ),
      'UTF8'
    )::jsonb AS document;
    DO \$old_apis\$
    BEGIN
      IF NOT EXISTS (
        SELECT 1 FROM fixture_0114_after_confirm
        WHERE outcome = 'confirmed'
          AND row_count = 1
          AND created_count = 1
      ) OR NOT EXISTS (
        SELECT 1 FROM fixture_0114_after_export
        WHERE jsonb_array_length(document->'targets') = 3
          AND EXISTS (
            SELECT 1 FROM jsonb_array_elements(document->'targets') AS target
            WHERE target->>'display_name' = '0112 baseline imported target'
          )
          AND EXISTS (
            SELECT 1 FROM jsonb_array_elements(document->'targets') AS target
            WHERE target->>'display_name' =
              '0113 merge generation upgrade peer'
          )
          AND EXISTS (
            SELECT 1 FROM jsonb_array_elements(document->'targets') AS target
            WHERE target->>'display_name' = '0114 upgraded import target'
          )
      ) THEN
        RAISE EXCEPTION '0114 broke 0111 import or 0112 export behavior';
      END IF;
    END
    \$old_apis\$;
    ROLLBACK;
  " \
  >/dev/null
personal_target_merge_generation_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-target-merge-generation-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_target_merge_generation_upgrade_replay}" != \
    *'已验证 0114_personal_target_merge_generation_fence（无需重复执行）'* ]] \
  || [[ "${personal_target_merge_generation_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0114 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${personal_target_merge_generation_upgrade_replay}" >&2
  exit 1
fi
printf '%s\n' "${personal_target_merge_generation_upgrade_replay}"
echo '0113→0114 receipt、事实、函数身份、import/export 与 checksum 幂等：通过。'

echo '验证 0114→0115 既有个人—机构关系、revision 与 retention 历史升级。'
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0114_person_institution_merge_generation_live.sql \
  >/dev/null
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/personal-target-institution-upgrade-only && \\
   cp /workspace/backend/database/migrations/0115_person_institution_merge_generation_fence.sql \\
     /tmp/personal-target-institution-upgrade-only/ && \\
   test \"\$(find /tmp/personal-target-institution-upgrade-only \\
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-target-institution-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_person_institution_merge_generation_fence.sql
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$upgrade\$
    DECLARE
      current_relationship jsonb;
      current_revisions jsonb;
      current_retention jsonb;
    BEGIN
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 114
        OR (SELECT max(left(version, 4)) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0115'
        OR EXISTS (
          SELECT 1
          FROM public.fixture_0115_upgrade_catalog AS saved
          LEFT JOIN pg_catalog.pg_proc AS current_function
            ON current_function.oid = saved.function_oid
          WHERE current_function.oid IS NULL
            OR current_function.oid::regprocedure::text <> saved.function_name
            OR current_function.proowner <> saved.function_owner
            OR current_function.proacl IS DISTINCT FROM saved.function_acl
            OR pg_catalog.pg_get_function_result(current_function.oid)
              IS DISTINCT FROM saved.function_result
        )
        OR EXISTS (
          SELECT 1 FROM app_data.promotion_target_institution_relationships
          WHERE person_merge_generation_id IS NOT NULL
             OR institution_merge_generation_id IS NOT NULL
        )
        OR EXISTS (
          SELECT 1 FROM app_data.promotion_target_institution_relation_revisions
          WHERE person_merge_generation_id IS NOT NULL
             OR institution_merge_generation_id IS NOT NULL
        )
      THEN
        RAISE EXCEPTION '0114→0115 catalog, binding or backfill drift';
      END IF;

      SELECT to_jsonb(row_value) - 'person_merge_generation_id'
        - 'institution_merge_generation_id'
      INTO STRICT current_relationship
      FROM app_data.promotion_target_institution_relationships AS row_value
      JOIN public.fixture_0115_upgrade_state AS saved USING (relationship_id);
      SELECT jsonb_agg(to_jsonb(row_value) - 'person_merge_generation_id'
        - 'institution_merge_generation_id' ORDER BY row_value.revision_number)
      INTO STRICT current_revisions
      FROM app_data.promotion_target_institution_relation_revisions AS row_value
      JOIN public.fixture_0115_upgrade_state AS saved USING (relationship_id);
      SELECT jsonb_agg(to_jsonb(row_value)
        ORDER BY row_value.occurred_at, row_value.event_id)
      INTO STRICT current_retention
      FROM app_data.promotion_target_retention_events AS row_value
      JOIN public.fixture_0115_upgrade_state AS saved
        ON saved.institution_target_id = row_value.promotion_target_id;
      IF current_relationship IS DISTINCT FROM (
          SELECT relationship_document FROM public.fixture_0115_upgrade_state
        ) OR current_revisions IS DISTINCT FROM (
          SELECT revision_documents FROM public.fixture_0115_upgrade_state
        ) OR current_retention IS DISTINCT FROM (
          SELECT retention_documents FROM public.fixture_0115_upgrade_state
        ) THEN
        RAISE EXCEPTION '0115 changed preexisting relationship or retention history';
      END IF;
    END
    \$upgrade\$;
  " \
  >/dev/null
personal_target_institution_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-target-institution-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_target_institution_upgrade_replay}" != \
    *'已验证 0115_person_institution_merge_generation_fence（无需重复执行）'* ]] \
  || [[ "${personal_target_institution_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0115 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${personal_target_institution_upgrade_replay}" >&2
  exit 1
fi
printf '%s\n' "${personal_target_institution_upgrade_replay}"
echo '0114→0115 live relation/revision/retention preservation and checksum replay: passed.'

echo '验证 0115→0116 既有 target、关系、retention history、policy 与函数身份不变。'
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0115_retention_merge_generation_fence_live.sql \
  >/dev/null
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/retention-merge-generation-upgrade-only && \\
   cp /workspace/backend/database/migrations/0116_retention_merge_generation_fence.sql \\
     /tmp/retention-merge-generation-upgrade-only/ && \\
   test \"\$(find /tmp/retention-merge-generation-upgrade-only \\
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/retention-merge-generation-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_retention_merge_generation_fence.sql
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$upgrade\$
    DECLARE
      saved public.fixture_0116_upgrade_state%ROWTYPE;
      current_target jsonb;
      current_relationship jsonb;
      current_revisions jsonb;
      current_retention jsonb;
      current_policy jsonb;
      current_due timestamptz;
    BEGIN
      SELECT * INTO STRICT saved FROM public.fixture_0116_upgrade_state;
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 115
        OR (SELECT max(left(version, 4)) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0116'
        OR EXISTS (
          SELECT 1
          FROM public.fixture_0116_upgrade_catalog AS expected
          LEFT JOIN pg_catalog.pg_proc AS current_function
            ON current_function.oid = expected.function_oid
          WHERE current_function.oid IS NULL
            OR current_function.oid::regprocedure::text <> expected.function_name
            OR current_function.proowner <> expected.function_owner
            OR current_function.proacl IS DISTINCT FROM expected.function_acl
            OR pg_catalog.pg_get_function_result(current_function.oid)
              IS DISTINCT FROM expected.function_result
        )
      THEN
        RAISE EXCEPTION '0115→0116 migration metadata or function identity drift';
      END IF;

      SELECT to_jsonb(row_value) INTO STRICT current_target
      FROM app_data.promotion_targets AS row_value
      WHERE row_value.promotion_target_id = saved.institution_target_id;
      SELECT to_jsonb(row_value) INTO STRICT current_relationship
      FROM app_data.promotion_target_institution_relationships AS row_value
      WHERE row_value.relationship_id = saved.relationship_id;
      SELECT jsonb_agg(to_jsonb(row_value) ORDER BY row_value.revision_number)
        INTO STRICT current_revisions
      FROM app_data.promotion_target_institution_relation_revisions AS row_value
      WHERE row_value.relationship_id = saved.relationship_id;
      SELECT jsonb_agg(to_jsonb(row_value)
        ORDER BY row_value.occurred_at, row_value.event_id)
        INTO STRICT current_retention
      FROM app_data.promotion_target_retention_events AS row_value
      WHERE row_value.promotion_target_id = saved.institution_target_id;
      SELECT to_jsonb(row_value) INTO STRICT current_policy
      FROM app_data.promotion_target_retention_policies AS row_value
      WHERE row_value.workspace_id = saved.workspace_id;
      SELECT app_data.promotion_target_review_due_at(
        saved.institution_target_id
      ) INTO STRICT current_due;

      IF current_target IS DISTINCT FROM saved.target_document
        OR current_relationship IS DISTINCT FROM saved.relationship_document
        OR current_revisions IS DISTINCT FROM saved.revision_documents
        OR current_retention IS DISTINCT FROM saved.retention_documents
        OR current_policy IS DISTINCT FROM saved.policy_document
        OR current_due IS DISTINCT FROM saved.current_review_due_at
      THEN
        RAISE EXCEPTION '0116 changed existing target, relationship or retention state';
      END IF;
    END
    \$upgrade\$;
  " \
  >/dev/null
retention_merge_generation_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/retention-merge-generation-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${retention_merge_generation_upgrade_replay}" != \
    *'已验证 0116_retention_merge_generation_fence（无需重复执行）'* ]] \
  || [[ "${retention_merge_generation_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0116 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${retention_merge_generation_upgrade_replay}" >&2
  exit 1
fi
printf '%s\n' "${retention_merge_generation_upgrade_replay}"
echo '0115→0116 live target/relation/retention/policy preservation and checksum replay: passed.'

echo '验证 0116→0117 既有 preview、generation、关系、retention 与旧函数身份不变。'
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0116_personal_target_merge_receipt_consumption_live.sql \
  >/dev/null
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/personal-target-merge-receipt-upgrade-only && \\
   cp /workspace/backend/database/migrations/0117_personal_target_merge_receipt_consumption.sql \\
     /tmp/personal-target-merge-receipt-upgrade-only/ && \\
   test \"\$(find /tmp/personal-target-merge-receipt-upgrade-only \\
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-target-merge-receipt-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_merge_receipt_consumption.sql
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$upgrade\$
    DECLARE
      saved public.fixture_0117_upgrade_state%ROWTYPE;
    BEGIN
      SELECT * INTO STRICT saved FROM public.fixture_0117_upgrade_state;
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 116
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0117_personal_target_merge_receipt_consumption'
        OR EXISTS (
          SELECT 1
          FROM public.fixture_0117_upgrade_catalog AS expected
          LEFT JOIN pg_catalog.pg_proc AS current_function
            ON current_function.oid = expected.function_oid
          WHERE current_function.oid IS NULL
            OR current_function.oid::regprocedure::text <> expected.function_name
            OR current_function.proowner <> expected.function_owner
            OR current_function.proacl IS DISTINCT FROM expected.function_acl
            OR current_function.prosecdef IS DISTINCT FROM expected.security_definer
            OR current_function.provolatile IS DISTINCT FROM expected.volatility
            OR current_function.proconfig IS DISTINCT FROM expected.function_config
            OR pg_catalog.pg_get_function_result(current_function.oid)
              IS DISTINCT FROM expected.function_result
        )
        OR (SELECT jsonb_agg(to_jsonb(row_value) ORDER BY row_value.preview_id)
            FROM app_private.personal_target_pair_preview_receipts AS row_value)
          IS DISTINCT FROM saved.preview_receipts
        OR (SELECT jsonb_agg(to_jsonb(row_value) ORDER BY row_value.generation_id)
            FROM app_private.personal_target_merge_generations_v1 AS row_value)
          IS DISTINCT FROM saved.generations
        OR (SELECT jsonb_agg(to_jsonb(row_value)
              ORDER BY row_value.generation_id, row_value.promotion_target_id)
            FROM app_private.personal_target_merge_generation_members_v1 AS row_value)
          IS DISTINCT FROM saved.generation_members
        OR (SELECT jsonb_agg(to_jsonb(row_value)
              ORDER BY row_value.promotion_target_id)
            FROM app_private.personal_target_merge_active_members_v1 AS row_value)
          IS DISTINCT FROM saved.active_members
        OR (SELECT jsonb_agg(to_jsonb(row_value)
              ORDER BY row_value.promotion_target_id)
            FROM app_data.promotion_targets AS row_value)
          IS DISTINCT FROM saved.targets
        OR (SELECT jsonb_agg(to_jsonb(row_value)
              ORDER BY row_value.contact_id, row_value.revision_number,
                row_value.promotion_target_id)
            FROM app_data.contact_target_links AS row_value)
          IS DISTINCT FROM saved.contact_links
        OR (SELECT jsonb_agg(to_jsonb(row_value)
              ORDER BY row_value.promotion_target_id, row_value.project_id)
            FROM app_data.promotion_target_project_relationships AS row_value)
          IS DISTINCT FROM saved.project_relationships
        OR (SELECT jsonb_agg(to_jsonb(row_value)
              ORDER BY row_value.promotion_target_id, row_value.project_id,
                row_value.revision_number)
            FROM app_data.promotion_target_relationship_revisions AS row_value)
          IS DISTINCT FROM saved.project_relationship_revisions
        OR (SELECT jsonb_agg(to_jsonb(row_value)
              ORDER BY row_value.promotion_target_id, row_value.event_id)
            FROM app_data.promotion_target_retention_events AS row_value)
          IS DISTINCT FROM saved.retention_events
        OR (SELECT jsonb_agg(to_jsonb(row_value) ORDER BY row_value.workspace_id)
            FROM app_data.promotion_target_retention_policies AS row_value)
          IS DISTINCT FROM saved.retention_policies
      THEN
        RAISE EXCEPTION '0116→0117 migration changed existing data or function identity';
      END IF;
    END
    \$upgrade\$;
  " \
  >/dev/null
personal_target_merge_receipt_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-target-merge-receipt-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_target_merge_receipt_upgrade_replay}" != \
    *'已验证 0117_personal_target_merge_receipt_consumption（无需重复执行）'* ]] \
  || [[ "${personal_target_merge_receipt_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0117 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${personal_target_merge_receipt_upgrade_replay}" >&2
  exit 1
fi
printf '%s\n' "${personal_target_merge_receipt_upgrade_replay}"
echo '0116→0117 live data/function preservation and checksum replay: passed.'

echo '验证 0117→0118 保留既有 target、assignment、retention、preview、generation 与 activation。'
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0117_personal_target_assignment_end_live.sql \
  >/dev/null
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/personal-target-assignment-end-upgrade-only && \\
   cp /workspace/backend/database/migrations/0118_personal_target_assignment_end.sql \\
     /tmp/personal-target-assignment-end-upgrade-only/ && \\
   test \"\$(find /tmp/personal-target-assignment-end-upgrade-only \\
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-target-assignment-end-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_assignment_end.sql
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$upgrade\$
    DECLARE
      saved public.fixture_0118_upgrade_state%ROWTYPE;
    BEGIN
      SELECT * INTO STRICT saved FROM public.fixture_0118_upgrade_state;
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 117
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0118_personal_target_assignment_end'
        OR (SELECT jsonb_agg(to_jsonb(row_value)
              ORDER BY row_value.promotion_target_id)
            FROM app_data.promotion_targets AS row_value)
          IS DISTINCT FROM saved.targets
        OR (SELECT jsonb_agg(to_jsonb(row_value)
              ORDER BY row_value.assignment_id)
            FROM app_data.promotion_target_assignments AS row_value)
          IS DISTINCT FROM saved.assignments
        OR (SELECT jsonb_agg(to_jsonb(row_value)
              ORDER BY row_value.promotion_target_id, row_value.event_id)
            FROM app_data.promotion_target_retention_events AS row_value)
          IS DISTINCT FROM saved.retention_events
        OR (SELECT jsonb_agg(to_jsonb(row_value)
              ORDER BY row_value.workspace_id)
            FROM app_data.promotion_target_retention_policies AS row_value)
          IS DISTINCT FROM saved.retention_policies
        OR (SELECT jsonb_agg(to_jsonb(row_value) ORDER BY row_value.preview_id)
            FROM app_private.personal_target_pair_preview_receipts AS row_value)
          IS DISTINCT FROM saved.preview_receipts
        OR (SELECT jsonb_agg(to_jsonb(row_value)
              ORDER BY row_value.generation_id)
            FROM app_private.personal_target_merge_generations_v1 AS row_value)
          IS DISTINCT FROM saved.generations
        OR (SELECT jsonb_agg(to_jsonb(row_value)
              ORDER BY row_value.generation_id, row_value.promotion_target_id)
            FROM app_private.personal_target_merge_generation_members_v1 AS row_value)
          IS DISTINCT FROM saved.generation_members
        OR (SELECT jsonb_agg(to_jsonb(row_value)
              ORDER BY row_value.promotion_target_id)
            FROM app_private.personal_target_merge_active_members_v1 AS row_value)
          IS DISTINCT FROM saved.active_members
        OR (SELECT jsonb_agg(to_jsonb(row_value)
              ORDER BY row_value.actor_app_user_id, row_value.request_id)
            FROM app_private.personal_target_merge_activation_requests_v1 AS row_value)
          IS DISTINCT FROM saved.activation_requests
        OR (SELECT jsonb_agg(to_jsonb(row_value)
              ORDER BY row_value.actor_app_user_id, row_value.request_id)
            FROM app_private.personal_target_merge_activation_audit_v1 AS row_value)
          IS DISTINCT FROM saved.activation_audit
      THEN
        RAISE EXCEPTION '0117→0118 migration changed existing target or merge state';
      END IF;
    END
    \$upgrade\$;
  " \
  >/dev/null
personal_target_assignment_end_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-target-assignment-end-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_target_assignment_end_upgrade_replay}" != \
    *'已验证 0118_personal_target_assignment_end（无需重复执行）'* ]] \
  || [[ "${personal_target_assignment_end_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0118 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${personal_target_assignment_end_upgrade_replay}" >&2
  exit 1
fi
printf '%s\n' "${personal_target_assignment_end_upgrade_replay}"
echo '0117→0118 target/assignment/retention/preview/generation/activation preservation and checksum replay: passed.'

echo '验证 0118→0119 保留五类来源事实、assignment、retention、preview 与 merge history。'
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0118_personal_target_known_source_merge_end_live.sql \
  >/dev/null
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/personal-target-known-source-end-upgrade-only && \\
   cp /workspace/backend/database/migrations/0119_personal_target_known_source_merge_end.sql \\
     /tmp/personal-target-known-source-end-upgrade-only/ && \\
   test \"\$(find /tmp/personal-target-known-source-end-upgrade-only \\
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-target-known-source-end-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_known_source_merge_end.sql
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$upgrade\$
    DECLARE
      saved public.fixture_0119_upgrade_state%ROWTYPE;
      generation_row app_private.personal_target_merge_generations_v1%ROWTYPE;
      manifest record;
      ended_at_value timestamptz;
      current_project_id uuid;
    BEGIN
      SELECT * INTO STRICT saved FROM public.fixture_0119_upgrade_state;
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 118
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0119_personal_target_known_source_merge_end'
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY promotion_target_id)
            FROM app_data.promotion_targets r) IS DISTINCT FROM saved.targets
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY assignment_id)
            FROM app_data.promotion_target_assignments r) IS DISTINCT FROM saved.assignments
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY promotion_target_id,event_id)
            FROM app_data.promotion_target_retention_events r) IS DISTINCT FROM saved.retention_events
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY workspace_id)
            FROM app_data.promotion_target_retention_policies r) IS DISTINCT FROM saved.retention_policies
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY contact_id)
            FROM app_data.contacts r) IS DISTINCT FROM saved.contacts
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY contact_id,revision_number)
            FROM app_data.contact_revisions r) IS DISTINCT FROM saved.contact_revisions
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY contact_id,revision_number,promotion_target_id)
            FROM app_data.contact_target_links r) IS DISTINCT FROM saved.contact_links
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY promotion_target_id,project_id)
            FROM app_data.promotion_target_project_relationships r) IS DISTINCT FROM saved.project_relationships
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY promotion_target_id,project_id,revision_number)
            FROM app_data.promotion_target_relationship_revisions r) IS DISTINCT FROM saved.relationship_revisions
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY relationship_id)
            FROM app_data.promotion_target_institution_relationships r) IS DISTINCT FROM saved.institution_relationships
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY relationship_id,revision_number)
            FROM app_data.promotion_target_institution_relation_revisions r) IS DISTINCT FROM saved.institution_relation_revisions
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY preview_id)
            FROM app_private.personal_target_pair_preview_receipts r) IS DISTINCT FROM saved.preview_receipts
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY generation_id)
            FROM app_private.personal_target_merge_generations_v1 r) IS DISTINCT FROM saved.generations
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY generation_id,promotion_target_id)
            FROM app_private.personal_target_merge_generation_members_v1 r) IS DISTINCT FROM saved.generation_members
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY promotion_target_id)
            FROM app_private.personal_target_merge_active_members_v1 r) IS DISTINCT FROM saved.active_members
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY actor_app_user_id,request_id)
            FROM app_private.personal_target_merge_activation_requests_v1 r) IS DISTINCT FROM saved.activation_requests
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY actor_app_user_id,request_id)
            FROM app_private.personal_target_merge_activation_audit_v1 r) IS DISTINCT FROM saved.activation_audit
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY assignment_id)
            FROM app_private.personal_target_assignment_end_events_v1 r) IS DISTINCT FROM saved.assignment_end_events
        OR EXISTS (SELECT 1 FROM app_private.personal_target_merge_end_events_v1)
      THEN
        RAISE EXCEPTION '0118→0119 migration changed existing facts or merge state';
      END IF;

      SELECT generation.* INTO STRICT generation_row
      FROM app_private.personal_target_merge_generations_v1 AS generation
      JOIN app_private.personal_target_merge_active_members_v1 AS member
        USING (generation_id)
      WHERE member.promotion_target_id = '7eea0000-0000-4000-8000-000000000001';
      SELECT * INTO STRICT manifest
      FROM app_private.personal_target_merge_known_source_manifest_v1(generation_row.generation_id);
      SELECT project_id INTO STRICT current_project_id
      FROM app_data.user_current_projects
      WHERE app_user_id = generation_row.created_by_app_user_id;
      IF manifest.fact_count <> 8 THEN
        RAISE EXCEPTION '0119 upgrade manifest lost an original-source fact class';
      END IF;
      ended_at_value := app_private.end_known_source_personal_target_merge_generation_v1(
        generation_row.created_by_app_user_id, generation_row.workspace_id,
        current_project_id, '7eea0000-0000-4000-8000-000000000022',
        generation_row.generation_id, manifest.fact_fingerprint
      );
      IF NOT isfinite(ended_at_value)
        OR EXISTS (SELECT 1 FROM app_private.personal_target_merge_active_members_v1
          WHERE generation_id = generation_row.generation_id)
        OR NOT EXISTS (SELECT 1 FROM app_private.personal_target_merge_end_events_v1
          WHERE generation_id = generation_row.generation_id
            AND fact_count = 8 AND target_count = 2 AND ended_at_utc = ended_at_value)
      THEN
        RAISE EXCEPTION '0119 upgrade generation did not end atomically';
      END IF;
    END
    \$upgrade\$;
  " \
  >/dev/null
personal_target_known_source_end_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-target-known-source-end-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_target_known_source_end_upgrade_replay}" != \
    *'已验证 0119_personal_target_known_source_merge_end（无需重复执行）'* ]] \
  || [[ "${personal_target_known_source_end_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0119 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${personal_target_known_source_end_upgrade_replay}" >&2
  exit 1
fi
printf '%s\n' "${personal_target_known_source_end_upgrade_replay}"
echo '0118→0119 five-source facts/history preservation, known-source end and checksum replay: passed.'

echo '验证 0119→0120 保留普通 end receipt、五类来源事实及旧函数身份。'
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0119_personal_target_known_source_merge_expiry_live.sql \
  >/dev/null
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/personal-target-known-source-expiry-upgrade-only && \\
   cp /workspace/backend/database/migrations/0120_personal_target_known_source_merge_expiry.sql \\
     /tmp/personal-target-known-source-expiry-upgrade-only/ && \\
   test \"\$(find /tmp/personal-target-known-source-expiry-upgrade-only \\
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-target-known-source-expiry-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_known_source_merge_expiry.sql
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$upgrade\$
    DECLARE
      saved public.fixture_0120_upgrade_state%ROWTYPE;
      expired_at_value timestamptz;
    BEGIN
      SELECT * INTO STRICT saved FROM public.fixture_0120_upgrade_state;
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 119
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0120_personal_target_known_source_merge_expiry'
        OR NOT EXISTS (SELECT 1 FROM pg_proc p
          WHERE p.oid = saved.end_function_oid
            AND p.proowner = saved.end_function_owner
            AND p.proacl IS NOT DISTINCT FROM saved.end_function_acl
            AND p.proconfig IS NOT DISTINCT FROM saved.end_function_config)
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY promotion_target_id)
            FROM app_data.promotion_targets r) IS DISTINCT FROM saved.targets
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY assignment_id)
            FROM app_data.promotion_target_assignments r) IS DISTINCT FROM saved.assignments
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY promotion_target_id,event_id)
            FROM app_data.promotion_target_retention_events r) IS DISTINCT FROM saved.retention_events
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY workspace_id)
            FROM app_data.promotion_target_retention_policies r) IS DISTINCT FROM saved.retention_policies
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY contact_id)
            FROM app_data.contacts r) IS DISTINCT FROM saved.contacts
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY contact_id,revision_number)
            FROM app_data.contact_revisions r) IS DISTINCT FROM saved.contact_revisions
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY contact_id,revision_number,promotion_target_id)
            FROM app_data.contact_target_links r) IS DISTINCT FROM saved.contact_links
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY promotion_target_id,project_id)
            FROM app_data.promotion_target_project_relationships r) IS DISTINCT FROM saved.project_relationships
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY promotion_target_id,project_id,revision_number)
            FROM app_data.promotion_target_relationship_revisions r) IS DISTINCT FROM saved.relationship_revisions
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY relationship_id)
            FROM app_data.promotion_target_institution_relationships r) IS DISTINCT FROM saved.institution_relationships
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY relationship_id,revision_number)
            FROM app_data.promotion_target_institution_relation_revisions r) IS DISTINCT FROM saved.institution_relation_revisions
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY preview_id)
            FROM app_private.personal_target_pair_preview_receipts r) IS DISTINCT FROM saved.preview_receipts
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY generation_id)
            FROM app_private.personal_target_merge_generations_v1 r) IS DISTINCT FROM saved.generations
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY generation_id,promotion_target_id)
            FROM app_private.personal_target_merge_generation_members_v1 r) IS DISTINCT FROM saved.generation_members
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY promotion_target_id)
            FROM app_private.personal_target_merge_active_members_v1 r) IS DISTINCT FROM saved.active_members
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY actor_app_user_id,request_id)
            FROM app_private.personal_target_merge_activation_requests_v1 r) IS DISTINCT FROM saved.activation_requests
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY actor_app_user_id,request_id)
            FROM app_private.personal_target_merge_activation_audit_v1 r) IS DISTINCT FROM saved.activation_audit
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY assignment_id)
            FROM app_private.personal_target_assignment_end_events_v1 r) IS DISTINCT FROM saved.assignment_end_events
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY generation_id)
            FROM app_private.personal_target_merge_end_events_v1 r) IS DISTINCT FROM saved.end_events
      THEN
        RAISE EXCEPTION '0119→0120 migration changed existing facts, receipt or function identity';
      END IF;

      IF app_private.end_known_source_personal_target_merge_generation_v1(
          saved.app_user_id,saved.workspace_id,saved.project_id,saved.ordinary_end_request_id,
          saved.ordinary_end_generation_id,saved.ordinary_end_fingerprint)
        IS DISTINCT FROM saved.ordinary_end_at_utc
      THEN
        RAISE EXCEPTION '0120 changed historical known-source end replay';
      END IF;

      UPDATE app_data.promotion_targets
      SET created_at = clock_timestamp() - interval '2 years'
      WHERE promotion_target_id = '7efa0000-0000-4000-8000-000000000001';
      expired_at_value := app_private.expire_known_source_personal_target_merge_generation_v1(
        saved.app_user_id,saved.workspace_id,saved.project_id,
        '7efa0000-0000-4000-8000-000000000032',saved.active_generation_id
      );
      IF (SELECT count(*) FROM app_data.promotion_targets
          WHERE promotion_target_id IN ('7efa0000-0000-4000-8000-000000000001',
            '7efa0000-0000-4000-8000-000000000002')
            AND status = 'anonymized' AND phone IS NULL AND email IS NULL
            AND anonymized_at = expired_at_value
            AND anonymization_reason = 'retention_expired') <> 2
        OR EXISTS (SELECT 1 FROM app_private.personal_target_merge_active_members_v1
          WHERE generation_id = saved.active_generation_id)
        OR NOT EXISTS (SELECT 1 FROM app_private.personal_target_merge_end_events_v1
          WHERE generation_id = saved.active_generation_id
            AND operation = 'personal_target_known_source_merge_expire'
            AND reason = 'retention_expired' AND target_count = 2
            AND fact_count = 8 AND ended_at_utc = expired_at_value)
        OR (SELECT count(*) FROM app_data.promotion_target_retention_events
          WHERE mutation_id IN (
            'merge-expired:7efa0000-0000-4000-8000-000000000032:7efa0000-0000-4000-8000-000000000001',
            'merge-expired:7efa0000-0000-4000-8000-000000000032:7efa0000-0000-4000-8000-000000000002')
            AND event_type = 'anonymized' AND reason = 'retention_expired'
            AND occurred_at = expired_at_value) <> 2
      THEN
        RAISE EXCEPTION '0120 upgrade did not atomically expire both original members';
      END IF;
    END
    \$upgrade\$;
  " \
  >/dev/null
personal_target_known_source_expiry_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-target-known-source-expiry-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_target_known_source_expiry_upgrade_replay}" != \
    *'已验证 0120_personal_target_known_source_merge_expiry（无需重复执行）'* ]] \
  || [[ "${personal_target_known_source_expiry_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0120 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${personal_target_known_source_expiry_upgrade_replay}" >&2
  exit 1
fi
printf '%s\n' "${personal_target_known_source_expiry_upgrade_replay}"
echo '0119→0120 facts/receipt/function preservation, atomic pair expiry and checksum replay: passed.'

echo '验证 0120→0121 保留来源事实、普通 end/expiry receipt 及旧 read/export 函数。'
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0120_personal_target_known_source_merge_projection_live.sql \
  >/dev/null
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/personal-target-known-source-projection-upgrade-only && \\
   cp /workspace/backend/database/migrations/0121_personal_target_known_source_merge_projection.sql \\
     /tmp/personal-target-known-source-projection-upgrade-only/ && \\
   test \"\$(find /tmp/personal-target-known-source-projection-upgrade-only \\
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-target-known-source-projection-upgrade-only \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_known_source_merge_projection.sql
docker exec "${container_name}" psql \
  -U postgres \
  -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc \
  --set=ON_ERROR_STOP=1 \
  --command="
    DO \$upgrade\$
    DECLARE
      saved public.fixture_0121_upgrade_state%ROWTYPE;
      projection jsonb;
      ended_generation uuid;
    BEGIN
      SELECT * INTO STRICT saved FROM public.fixture_0121_upgrade_state;
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> 120
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0121_personal_target_known_source_merge_projection'
        OR NOT EXISTS (SELECT 1 FROM pg_proc p
          WHERE p.oid = saved.end_function_oid
            AND p.proowner = saved.end_function_owner
            AND p.proacl IS NOT DISTINCT FROM saved.end_function_acl
            AND p.proconfig IS NOT DISTINCT FROM saved.end_function_config)
        OR (SELECT jsonb_agg(jsonb_build_object('oid',f.oid,'signature',f.oid::regprocedure::text,
              'owner',f.proowner,'acl',f.proacl,'config',f.proconfig,'source',f.prosrc) ORDER BY f.oid)
            FROM pg_proc f WHERE f.oid IN (
              'app_data.promotion_target_document(uuid)'::regprocedure,
              'app_data.promotion_target_relationship_document(uuid,uuid,boolean)'::regprocedure,
              'app_data.promotion_target_institution_relation_document(uuid)'::regprocedure,
              'app_data.list_assigned_promotion_targets(uuid,uuid,uuid)'::regprocedure,
              'app_data.list_assigned_target_institution_relationships(uuid,uuid,uuid)'::regprocedure,
              'app_private.prepare_personal_target_pii_export_v1(uuid,uuid,timestamp with time zone)'::regprocedure,
              'app_data.prepare_personal_target_pii_export_v1(text,text,uuid,timestamp with time zone)'::regprocedure
            )) IS DISTINCT FROM saved.function_catalog
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY promotion_target_id)
            FROM app_data.promotion_targets r) IS DISTINCT FROM saved.targets
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY assignment_id)
            FROM app_data.promotion_target_assignments r) IS DISTINCT FROM saved.assignments
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY promotion_target_id,event_id)
            FROM app_data.promotion_target_retention_events r) IS DISTINCT FROM saved.retention_events
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY workspace_id)
            FROM app_data.promotion_target_retention_policies r) IS DISTINCT FROM saved.retention_policies
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY contact_id)
            FROM app_data.contacts r) IS DISTINCT FROM saved.contacts
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY contact_id,revision_number)
            FROM app_data.contact_revisions r) IS DISTINCT FROM saved.contact_revisions
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY contact_id,revision_number,promotion_target_id)
            FROM app_data.contact_target_links r) IS DISTINCT FROM saved.contact_links
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY promotion_target_id,project_id)
            FROM app_data.promotion_target_project_relationships r) IS DISTINCT FROM saved.project_relationships
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY promotion_target_id,project_id,revision_number)
            FROM app_data.promotion_target_relationship_revisions r) IS DISTINCT FROM saved.relationship_revisions
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY relationship_id)
            FROM app_data.promotion_target_institution_relationships r) IS DISTINCT FROM saved.institution_relationships
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY relationship_id,revision_number)
            FROM app_data.promotion_target_institution_relation_revisions r) IS DISTINCT FROM saved.institution_relation_revisions
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY preview_id)
            FROM app_private.personal_target_pair_preview_receipts r) IS DISTINCT FROM saved.preview_receipts
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY generation_id)
            FROM app_private.personal_target_merge_generations_v1 r) IS DISTINCT FROM saved.generations
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY generation_id,promotion_target_id)
            FROM app_private.personal_target_merge_generation_members_v1 r) IS DISTINCT FROM saved.generation_members
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY promotion_target_id)
            FROM app_private.personal_target_merge_active_members_v1 r) IS DISTINCT FROM saved.active_members
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY actor_app_user_id,request_id)
            FROM app_private.personal_target_merge_activation_requests_v1 r) IS DISTINCT FROM saved.activation_requests
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY actor_app_user_id,request_id)
            FROM app_private.personal_target_merge_activation_audit_v1 r) IS DISTINCT FROM saved.activation_audit
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY assignment_id)
            FROM app_private.personal_target_assignment_end_events_v1 r) IS DISTINCT FROM saved.assignment_end_events
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY generation_id)
            FROM app_private.personal_target_merge_end_events_v1 r) IS DISTINCT FROM saved.end_events
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY export_event_id)
            FROM app_private.personal_target_pii_export_events r) IS DISTINCT FROM saved.pii_export_events
        OR (SELECT jsonb_agg(to_jsonb(r) ORDER BY project_id,stage)
            FROM app_data.promotion_target_stage_aliases r) IS DISTINCT FROM saved.stage_aliases
      THEN
        RAISE EXCEPTION '0120→0121 migration changed existing facts, receipts or read/export functions';
      END IF;

      projection := app_private.read_known_source_personal_target_merge_projection_v1(
        saved.app_user_id,saved.workspace_id,saved.project_id,saved.active_generation_id
      );
      IF projection->>'generation_id' IS DISTINCT FROM saved.active_generation_id::text
        OR projection->>'display_name' IS DISTINCT FROM '0120 upgrade active source B'
        OR projection->>'display_name_source_target_id' IS DISTINCT FROM '7e7a0000-0000-4000-8000-000000000002'
        OR projection->>'phone_source_target_id' IS DISTINCT FROM '7e7a0000-0000-4000-8000-000000000002'
        OR jsonb_array_length(projection->'sources') <> 2
        OR jsonb_array_length(projection->'sources'->0->'contact_links') <> 1
        OR jsonb_array_length(projection->'sources'->1->'contact_links') <> 1
        OR jsonb_array_length(projection->'sources'->0->'institution_relationships') <> 1
        OR jsonb_array_length(projection->'sources'->1->'institution_relationships') <> 0
      THEN
        RAISE EXCEPTION '0121 upgrade did not project selected profiles and current original-source facts';
      END IF;
      FOREACH ended_generation IN ARRAY ARRAY[saved.ordinary_end_generation_id,saved.expiry_generation_id] LOOP
        BEGIN
          PERFORM app_private.read_known_source_personal_target_merge_projection_v1(
            saved.app_user_id,saved.workspace_id,saved.project_id,ended_generation
          );
          RAISE EXCEPTION '0121 upgrade projected a terminal generation';
        EXCEPTION WHEN insufficient_privilege THEN NULL;
        END;
      END LOOP;
    END
    \$upgrade\$;
  " \
  >/dev/null
personal_target_known_source_projection_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-target-known-source-projection-upgrade-only \
    "${container_name}" \
    bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_target_known_source_projection_upgrade_replay}" != \
    *'已验证 0121_personal_target_known_source_merge_projection（无需重复执行）'* ]] \
  || [[ "${personal_target_known_source_projection_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0121 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${personal_target_known_source_projection_upgrade_replay}" >&2
  exit 1
fi
printf '%s\n' "${personal_target_known_source_projection_upgrade_replay}"
echo '0120→0121 facts/receipts/read-export preservation, source projection and checksum replay: passed.'

echo '验证 0121→0122 保留旧只读投影，并原子审计授权读取的两个来源。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0121_personal_target_authorized_known_source_merge_projection_live.sql \
  >/dev/null
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/personal-target-authorized-projection-upgrade-only && \\
   cp /workspace/backend/database/migrations/0122_personal_target_authorized_known_source_merge_projection.sql \\
     /tmp/personal-target-authorized-projection-upgrade-only/ && \\
   test \"\$(find /tmp/personal-target-authorized-projection-upgrade-only \\
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-target-authorized-projection-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_authorized_known_source_merge_projection.sql
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$upgrade\$
    DECLARE
      saved public.fixture_0122_upgrade_state%ROWTYPE;
      projection jsonb;
      terminal_generation uuid;
    BEGIN
      SELECT * INTO STRICT saved FROM public.fixture_0122_upgrade_state;
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> saved.migration_count + 1
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0122_personal_target_authorized_known_source_merge_projection'
        OR public.fixture_0122_business_state(saved.workspace_id) IS DISTINCT FROM saved.business_state
        OR public.fixture_0122_function_catalog() IS DISTINCT FROM saved.function_catalog
        OR (SELECT count(*) FROM app_data.promotion_target_access_events WHERE workspace_id = saved.workspace_id)
          <> saved.access_event_count
      THEN RAISE EXCEPTION '0121→0122 migration changed business facts, audits or existing functions'; END IF;

      projection := app_private.read_authorized_known_source_personal_merge_projection_v1(
        saved.trusted_issuer,saved.trusted_subject,saved.project_id,saved.active_generation_id);
      IF projection IS DISTINCT FROM saved.projection_document
        OR (SELECT count(*) FROM app_data.promotion_target_access_events WHERE workspace_id = saved.workspace_id)
          <> saved.access_event_count + 2
        OR public.fixture_0122_business_state(saved.workspace_id) IS DISTINCT FROM saved.business_state
      THEN RAISE EXCEPTION '0122 upgraded reader must preserve projection and only append two source audits'; END IF;

      BEGIN
        PERFORM app_private.read_authorized_known_source_personal_merge_projection_v1(
          saved.unknown_issuer,saved.unknown_subject,saved.project_id,saved.active_generation_id);
        RAISE EXCEPTION '0122 upgraded reader accepted an unknown exact identity';
      EXCEPTION WHEN insufficient_privilege THEN NULL;
      END;
      FOREACH terminal_generation IN ARRAY ARRAY[saved.ordinary_end_generation_id,saved.expiry_generation_id] LOOP
        BEGIN
          PERFORM app_private.read_authorized_known_source_personal_merge_projection_v1(
            saved.trusted_issuer,saved.trusted_subject,saved.project_id,terminal_generation);
          RAISE EXCEPTION '0122 upgraded reader returned a terminal generation';
        EXCEPTION WHEN insufficient_privilege THEN NULL;
        END;
      END LOOP;
      IF public.fixture_0122_business_state(saved.workspace_id) IS DISTINCT FROM saved.business_state
        OR public.fixture_0122_function_catalog() IS DISTINCT FROM saved.function_catalog
        OR EXISTS (SELECT 1 FROM app_data.external_identities
          WHERE issuer = saved.unknown_issuer AND subject = saved.unknown_subject)
        OR (SELECT count(*) FROM app_data.external_identities WHERE issuer = saved.trusted_issuer)
          <> saved.identity_count
        OR (SELECT count(*) FROM app_data.app_users WHERE app_user_id = saved.app_user_id)
          <> saved.app_user_count
        OR (SELECT count(*) FROM app_data.workspaces WHERE personal_owner_app_user_id = saved.app_user_id)
          <> saved.workspace_count
        OR (SELECT count(*) FROM app_data.user_current_projects WHERE app_user_id = saved.app_user_id)
          <> saved.current_project_count
        OR (SELECT count(*) FROM app_data.promotion_target_access_events WHERE workspace_id = saved.workspace_id)
          <> saved.access_event_count + 2
      THEN RAISE EXCEPTION '0122 rejected reads changed audits or bootstrapped identity/context'; END IF;
    END
    \$upgrade\$;
  " >/dev/null
personal_target_authorized_projection_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-target-authorized-projection-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_target_authorized_projection_upgrade_replay}" != \
    *'已验证 0122_personal_target_authorized_known_source_merge_projection（无需重复执行）'* ]] \
  || [[ "${personal_target_authorized_projection_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0122 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${personal_target_authorized_projection_upgrade_replay}" >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="DO \$replay\$ BEGIN
    IF (SELECT count(*) FROM app_data.promotion_target_access_events event
        JOIN public.fixture_0122_upgrade_state saved ON saved.workspace_id = event.workspace_id)
      <> (SELECT access_event_count + 2 FROM public.fixture_0122_upgrade_state)
    THEN RAISE EXCEPTION '0122 migration replay appended access audits'; END IF;
  END \$replay\$;" >/dev/null
printf '%s\n' "${personal_target_authorized_projection_upgrade_replay}"
echo '0121→0122 identity/projection/audit preservation and checksum replay: passed.'

echo '验证 0122→0123 保留私有核心与历史，并开放受控的 runtime 只读桥。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0122_personal_target_merge_projection_read_api_live.sql \
  >/dev/null
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/personal-target-projection-read-api-upgrade-only && \\
   cp /workspace/backend/database/migrations/0123_personal_target_merge_projection_read_api.sql \\
     /tmp/personal-target-projection-read-api-upgrade-only/ && \\
   test \"\$(find /tmp/personal-target-projection-read-api-upgrade-only \\
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-target-projection-read-api-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_merge_projection_read_api.sql
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$upgrade\$
    DECLARE
      saved public.fixture_0123_upgrade_state%ROWTYPE;
      context_document jsonb;
      projection jsonb;
      terminal_generation uuid;
    BEGIN
      SELECT * INTO STRICT saved FROM public.fixture_0123_upgrade_state;
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> saved.migration_count + 1
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0123_personal_target_merge_projection_read_api'
        OR public.fixture_0123_business_state(saved.workspace_id) IS DISTINCT FROM saved.business_state
        OR public.fixture_0123_function_catalog() IS DISTINCT FROM saved.function_catalog
        OR (SELECT count(*) FROM app_data.promotion_target_access_events WHERE workspace_id = saved.workspace_id)
          <> saved.access_event_count
      THEN RAISE EXCEPTION '0122→0123 migration changed private core, facts, audits or existing functions'; END IF;

      context_document := app_data.read_personal_merge_projection_context_v1(
        saved.trusted_issuer,saved.trusted_subject,saved.project_id);
      IF context_document IS DISTINCT FROM jsonb_build_object(
          'app_user_id',saved.app_user_id,'workspace_id',saved.workspace_id,
          'workspace_kind','personal','project_id',saved.project_id,
          'capabilities',jsonb_build_array('view_assigned_target_pii','manage_assigned_target_merges'))
        OR public.fixture_0123_business_state(saved.workspace_id) IS DISTINCT FROM saved.business_state
        OR (SELECT count(*) FROM app_data.promotion_target_access_events WHERE workspace_id = saved.workspace_id)
          <> saved.access_event_count
      THEN RAISE EXCEPTION '0123 upgraded context reader changed state or eligibility contract'; END IF;

      projection := app_data.read_personal_known_source_merge_projection_v1(
        saved.trusted_issuer,saved.trusted_subject,saved.project_id,saved.active_generation_id);
      IF projection IS DISTINCT FROM saved.projection_document
        OR (SELECT count(*) FROM app_data.promotion_target_access_events WHERE workspace_id = saved.workspace_id)
          <> saved.access_event_count + 2
        OR public.fixture_0123_business_state(saved.workspace_id) IS DISTINCT FROM saved.business_state
      THEN RAISE EXCEPTION '0123 upgraded bridge must preserve projection and append two source audits'; END IF;

      BEGIN
        PERFORM app_data.read_personal_merge_projection_context_v1(saved.unknown_issuer,saved.unknown_subject,saved.project_id);
        RAISE EXCEPTION '0123 upgraded context reader accepted an unknown exact identity';
      EXCEPTION WHEN insufficient_privilege THEN NULL;
      END;
      BEGIN
        PERFORM app_data.read_personal_known_source_merge_projection_v1(
          saved.unknown_issuer,saved.unknown_subject,saved.project_id,saved.active_generation_id);
        RAISE EXCEPTION '0123 upgraded bridge accepted an unknown exact identity';
      EXCEPTION WHEN insufficient_privilege THEN NULL;
      END;
      FOREACH terminal_generation IN ARRAY ARRAY[saved.ordinary_end_generation_id,saved.expiry_generation_id] LOOP
        BEGIN
          PERFORM app_data.read_personal_known_source_merge_projection_v1(
            saved.trusted_issuer,saved.trusted_subject,saved.project_id,terminal_generation);
          RAISE EXCEPTION '0123 upgraded bridge returned a terminal generation';
        EXCEPTION WHEN insufficient_privilege THEN NULL;
        END;
      END LOOP;
      IF public.fixture_0123_business_state(saved.workspace_id) IS DISTINCT FROM saved.business_state
        OR public.fixture_0123_function_catalog() IS DISTINCT FROM saved.function_catalog
        OR EXISTS (SELECT 1 FROM app_data.external_identities
          WHERE issuer = saved.unknown_issuer AND subject = saved.unknown_subject)
        OR (SELECT count(*) FROM app_data.external_identities WHERE issuer = saved.trusted_issuer) <> saved.identity_count
        OR (SELECT count(*) FROM app_data.app_users WHERE app_user_id = saved.app_user_id) <> saved.app_user_count
        OR (SELECT count(*) FROM app_data.workspaces WHERE personal_owner_app_user_id = saved.app_user_id) <> saved.workspace_count
        OR (SELECT count(*) FROM app_data.user_current_projects WHERE app_user_id = saved.app_user_id) <> saved.current_project_count
        OR (SELECT count(*) FROM app_data.promotion_target_access_events WHERE workspace_id = saved.workspace_id)
          <> saved.access_event_count + 2
      THEN RAISE EXCEPTION '0123 rejected reads changed audits or bootstrapped identity/context'; END IF;
    END
    \$upgrade\$;
  " >/dev/null
personal_target_projection_read_api_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-target-projection-read-api-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_target_projection_read_api_upgrade_replay}" != \
    *'已验证 0123_personal_target_merge_projection_read_api（无需重复执行）'* ]] \
  || [[ "${personal_target_projection_read_api_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0123 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${personal_target_projection_read_api_upgrade_replay}" >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="DO \$replay\$ BEGIN
    IF (SELECT count(*) FROM app_data.promotion_target_access_events event
        JOIN public.fixture_0123_upgrade_state saved ON saved.workspace_id = event.workspace_id)
      <> (SELECT access_event_count + 2 FROM public.fixture_0123_upgrade_state)
    THEN RAISE EXCEPTION '0123 migration replay appended access audits'; END IF;
  END \$replay\$;" >/dev/null
printf '%s\n' "${personal_target_projection_read_api_upgrade_replay}"
echo '0122→0123 private-core/history preservation, runtime read bridges and checksum replay: passed.'

echo '验证 0123→0124 保留历史 metadata 指纹、私有确认与在线读取合同。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0123_personal_target_merge_split_plan_live.sql \
  >/dev/null
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/personal-target-merge-split-plan-upgrade-only && \\
   cp /workspace/backend/database/migrations/0124_personal_target_merge_split_plan.sql \\
     /tmp/personal-target-merge-split-plan-upgrade-only/ && \\
   test \"\$(find /tmp/personal-target-merge-split-plan-upgrade-only \\
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-target-merge-split-plan-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_merge_split_plan.sql \
  --file=/workspace/backend/database/checks/verify_personal_target_known_source_merge_end.sql \
  --file=/workspace/backend/database/checks/verify_personal_target_known_source_merge_expiry.sql \
  --file=/workspace/backend/database/checks/verify_personal_target_merge_projection_read_api.sql
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$upgrade\$
    DECLARE
      saved public.fixture_0124_upgrade_state%ROWTYPE;
      requested_generation uuid;
      plan jsonb;
      old_manifest jsonb;
    BEGIN
      SELECT * INTO STRICT saved FROM public.fixture_0124_upgrade_state;
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> saved.migration_count + 1
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0124_personal_target_merge_split_plan'
        OR public.fixture_0124_business_state(saved.workspace_id) IS DISTINCT FROM saved.business_state
        OR public.fixture_0124_function_catalog() IS DISTINCT FROM saved.function_catalog
        OR public.fixture_0124_manifests(saved.workspace_id) IS DISTINCT FROM saved.manifests
        OR (SELECT count(*) FROM app_data.promotion_target_access_events WHERE workspace_id = saved.workspace_id)
          <> saved.access_event_count
      THEN RAISE EXCEPTION '0123→0124 changed facts, audit, original manifest bytes or protected function identity'; END IF;

      FOREACH requested_generation IN ARRAY ARRAY[saved.active_generation_id,saved.v1_generation_id] LOOP
        plan := app_private.read_known_source_personal_merge_split_plan_v1(
          saved.app_user_id,saved.workspace_id,saved.project_id,requested_generation);
        SELECT value INTO STRICT old_manifest FROM jsonb_array_elements(saved.manifests)
          WHERE value->>'generation_id' = requested_generation::text;
        IF plan->>'fact_fingerprint' IS DISTINCT FROM old_manifest->>'fact_fingerprint'
          OR plan->'fact_count' IS DISTINCT FROM old_manifest->'fact_count'
          OR jsonb_array_length(plan->'facts') <> (plan->>'fact_count')::bigint
          OR plan->>'workspace_id' IS DISTINCT FROM saved.workspace_id::text
          OR plan->>'project_id' IS DISTINCT FROM saved.project_id::text
          OR plan->>'generation_id' IS DISTINCT FROM requested_generation::text
        THEN RAISE EXCEPTION '0124 upgraded v1/v2 preflight drifted from original manifest'; END IF;
      END LOOP;
      FOREACH requested_generation IN ARRAY ARRAY[saved.ordinary_end_generation_id,saved.expiry_generation_id] LOOP
        BEGIN
          PERFORM app_private.read_known_source_personal_merge_split_plan_v1(
            saved.app_user_id,saved.workspace_id,saved.project_id,requested_generation);
          RAISE EXCEPTION '0124 preflight accepted a terminal generation';
        EXCEPTION WHEN insufficient_privilege THEN NULL;
        END;
      END LOOP;
      IF public.fixture_0124_business_state(saved.workspace_id) IS DISTINCT FROM saved.business_state
        OR (SELECT count(*) FROM app_data.promotion_target_access_events WHERE workspace_id = saved.workspace_id)
          <> saved.access_event_count
      THEN RAISE EXCEPTION '0124 upgraded preflight left writes'; END IF;

      IF app_private.end_known_source_personal_target_merge_generation_v1(
          saved.app_user_id,saved.workspace_id,saved.project_id,saved.ordinary_end_request_id,
          saved.ordinary_end_generation_id,saved.ordinary_end_fingerprint) IS DISTINCT FROM saved.ordinary_end_at_utc
        OR app_private.expire_known_source_personal_target_merge_generation_v1(
          saved.app_user_id,saved.workspace_id,saved.project_id,saved.expiry_request_id,
          saved.expiry_generation_id) IS DISTINCT FROM saved.expiry_at_utc
        OR public.fixture_0124_business_state(saved.workspace_id) IS DISTINCT FROM saved.business_state
      THEN RAISE EXCEPTION '0124 changed historical end/expiry replay'; END IF;

      IF app_data.read_personal_merge_projection_context_v1(
          saved.trusted_issuer,saved.trusted_subject,saved.project_id) IS DISTINCT FROM saved.context_document
        OR app_data.read_personal_known_source_merge_projection_v1(
          saved.trusted_issuer,saved.trusted_subject,saved.project_id,saved.active_generation_id)
          IS DISTINCT FROM saved.projection_document
      THEN RAISE EXCEPTION '0124 changed the existing read API result'; END IF;
      BEGIN
        PERFORM app_data.read_personal_merge_projection_context_v1(saved.unknown_issuer,saved.unknown_subject,saved.project_id);
        RAISE EXCEPTION '0124 upgrade accepted an unknown identity';
      EXCEPTION WHEN insufficient_privilege THEN NULL;
      END;
      BEGIN
        PERFORM app_data.read_personal_known_source_merge_projection_v1(
          saved.unknown_issuer,saved.unknown_subject,saved.project_id,saved.active_generation_id);
        RAISE EXCEPTION '0124 upgraded read API accepted an unknown identity';
      EXCEPTION WHEN insufficient_privilege THEN NULL;
      END;
      IF public.fixture_0124_business_state(saved.workspace_id) IS DISTINCT FROM saved.business_state
        OR public.fixture_0124_function_catalog() IS DISTINCT FROM saved.function_catalog
        OR public.fixture_0124_manifests(saved.workspace_id) IS DISTINCT FROM saved.manifests
        OR (SELECT count(*) FROM app_data.external_identities WHERE issuer = saved.trusted_issuer) <> saved.identity_count
        OR EXISTS (SELECT 1 FROM app_data.external_identities
          WHERE issuer = saved.unknown_issuer AND subject = saved.unknown_subject)
        OR (SELECT count(*) FROM app_data.promotion_target_access_events WHERE workspace_id = saved.workspace_id)
          <> saved.access_event_count + 2
      THEN RAISE EXCEPTION '0124 upgrade changed old facts, replay, identity or two-source audit behavior'; END IF;
    END
    \$upgrade\$;
  " >/dev/null
personal_target_split_plan_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-target-merge-split-plan-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_target_split_plan_upgrade_replay}" != \
    *'已验证 0124_personal_target_merge_split_plan（无需重复执行）'* ]] \
  || [[ "${personal_target_split_plan_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0124 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${personal_target_split_plan_upgrade_replay}" >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="DO \$replay\$ DECLARE saved public.fixture_0124_upgrade_state%ROWTYPE; BEGIN
    SELECT * INTO STRICT saved FROM public.fixture_0124_upgrade_state;
    IF public.fixture_0124_business_state(saved.workspace_id) IS DISTINCT FROM saved.business_state
      OR public.fixture_0124_function_catalog() IS DISTINCT FROM saved.function_catalog
      OR public.fixture_0124_manifests(saved.workspace_id) IS DISTINCT FROM saved.manifests
      OR (SELECT count(*) FROM app_data.promotion_target_access_events WHERE workspace_id = saved.workspace_id)
        <> saved.access_event_count + 2
    THEN RAISE EXCEPTION '0124 migration checksum replay changed state'; END IF;
  END \$replay\$;" >/dev/null
printf '%s\n' "${personal_target_split_plan_upgrade_replay}"
echo '0123→0124 original manifests, v1/v2 preflight, read API, end/expiry replay and checksum replay: passed.'

echo '验证 0124→0125 原 plan、在线审计读取与私有确认重放。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0124_personal_target_authorized_merge_split_plan_live.sql \
  >/dev/null
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/personal-target-authorized-split-plan-upgrade-only && \\
   cp /workspace/backend/database/migrations/0125_personal_target_authorized_merge_split_plan.sql \\
     /tmp/personal-target-authorized-split-plan-upgrade-only/ && \\
   test \"\$(find /tmp/personal-target-authorized-split-plan-upgrade-only \\
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-target-authorized-split-plan-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_authorized_merge_split_plan.sql \
  --file=/workspace/backend/database/checks/verify_personal_target_merge_split_plan.sql
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$upgrade\$
    DECLARE
      saved public.fixture_0125_upgrade_state%ROWTYPE;
      requested_generation uuid;
      plan jsonb;
      expected_plan jsonb;
    BEGIN
      SELECT * INTO STRICT saved FROM public.fixture_0125_upgrade_state;
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> saved.migration_count + 1
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0125_personal_target_authorized_merge_split_plan'
        OR public.fixture_0125_business_state(saved.workspace_id) IS DISTINCT FROM saved.business_state
        OR public.fixture_0125_function_catalog() IS DISTINCT FROM saved.function_catalog
        OR public.fixture_0125_manifests(saved.workspace_id) IS DISTINCT FROM saved.manifests
        OR (SELECT count(*) FROM app_data.promotion_target_access_events WHERE workspace_id = saved.workspace_id)
          <> saved.access_event_count
      THEN RAISE EXCEPTION '0124→0125 changed old facts, audit, plan/catalog definitions or permissions'; END IF;
      FOREACH requested_generation IN ARRAY ARRAY[saved.active_generation_id,saved.v1_generation_id] LOOP
        expected_plan := CASE WHEN requested_generation = saved.active_generation_id
          THEN saved.split_plan_document ELSE saved.v1_split_plan_document END;
        IF app_private.read_known_source_personal_merge_split_plan_v1(
          saved.app_user_id,saved.workspace_id,saved.project_id,requested_generation) IS DISTINCT FROM expected_plan
        THEN RAISE EXCEPTION '0125 changed the original unaudited v1/v2 plan'; END IF;
        SET LOCAL ROLE tongxingzhe_runtime;
        plan := app_data.read_personal_known_source_merge_split_plan_v1(
          saved.trusted_issuer,saved.trusted_subject,saved.project_id,requested_generation);
        RESET ROLE;
        IF plan IS DISTINCT FROM expected_plan THEN RAISE EXCEPTION '0125 audited bridge changed the original plan'; END IF;
      END LOOP;
      IF (SELECT count(*) FROM app_data.promotion_target_access_events WHERE workspace_id = saved.workspace_id)
        <> saved.access_event_count + 4 THEN RAISE EXCEPTION '0125 v1/v2 reads must append two member audits each'; END IF;
      FOREACH requested_generation IN ARRAY ARRAY[saved.ordinary_end_generation_id,saved.expiry_generation_id] LOOP
        BEGIN
          SET LOCAL ROLE tongxingzhe_runtime;
          PERFORM app_data.read_personal_known_source_merge_split_plan_v1(
            saved.trusted_issuer,saved.trusted_subject,saved.project_id,requested_generation);
          RAISE EXCEPTION '0125 upgraded bridge accepted a terminal generation';
        EXCEPTION WHEN insufficient_privilege THEN NULL;
        END;
        RESET ROLE;
      END LOOP;
      BEGIN
        SET LOCAL ROLE tongxingzhe_runtime;
        PERFORM app_data.read_personal_known_source_merge_split_plan_v1(
          saved.unknown_issuer,saved.unknown_subject,saved.project_id,saved.active_generation_id);
        RAISE EXCEPTION '0125 upgraded bridge accepted an unknown identity';
      EXCEPTION WHEN insufficient_privilege THEN NULL;
      END;
      RESET ROLE;
      IF app_private.end_known_source_personal_target_merge_generation_v1(
          saved.app_user_id,saved.workspace_id,saved.project_id,saved.ordinary_end_request_id,
          saved.ordinary_end_generation_id,saved.ordinary_end_fingerprint) IS DISTINCT FROM saved.ordinary_end_at_utc
        OR app_private.expire_known_source_personal_target_merge_generation_v1(
          saved.app_user_id,saved.workspace_id,saved.project_id,saved.expiry_request_id,
          saved.expiry_generation_id) IS DISTINCT FROM saved.expiry_at_utc
        OR app_data.read_personal_merge_projection_context_v1(
          saved.trusted_issuer,saved.trusted_subject,saved.project_id) IS DISTINCT FROM saved.context_document
        OR app_data.read_personal_known_source_merge_projection_v1(
          saved.trusted_issuer,saved.trusted_subject,saved.project_id,saved.active_generation_id)
          IS DISTINCT FROM saved.projection_document
      THEN RAISE EXCEPTION '0125 changed end/expiry replay or existing projection read API'; END IF;
      IF public.fixture_0125_business_state(saved.workspace_id) IS DISTINCT FROM saved.business_state
        OR public.fixture_0125_function_catalog() IS DISTINCT FROM saved.function_catalog
        OR public.fixture_0125_manifests(saved.workspace_id) IS DISTINCT FROM saved.manifests
        OR (SELECT count(*) FROM app_data.external_identities WHERE issuer = saved.trusted_issuer) <> saved.identity_count
        OR EXISTS (SELECT 1 FROM app_data.external_identities
          WHERE issuer = saved.unknown_issuer AND subject = saved.unknown_subject)
        OR (SELECT count(*) FROM app_data.promotion_target_access_events WHERE workspace_id = saved.workspace_id)
          <> saved.access_event_count + 6
      THEN RAISE EXCEPTION '0125 upgrade changed business/context/history or audit count'; END IF;
    END
    \$upgrade\$;
  " >/dev/null
personal_target_authorized_split_plan_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-target-authorized-split-plan-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_target_authorized_split_plan_upgrade_replay}" != \
    *'已验证 0125_personal_target_authorized_merge_split_plan（无需重复执行）'* ]] \
  || [[ "${personal_target_authorized_split_plan_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0125 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${personal_target_authorized_split_plan_upgrade_replay}" >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="DO \$replay\$ DECLARE saved public.fixture_0125_upgrade_state%ROWTYPE; BEGIN
    SELECT * INTO STRICT saved FROM public.fixture_0125_upgrade_state;
    IF public.fixture_0125_business_state(saved.workspace_id) IS DISTINCT FROM saved.business_state
      OR public.fixture_0125_function_catalog() IS DISTINCT FROM saved.function_catalog
      OR public.fixture_0125_manifests(saved.workspace_id) IS DISTINCT FROM saved.manifests
      OR (SELECT count(*) FROM app_data.promotion_target_access_events WHERE workspace_id = saved.workspace_id)
        <> saved.access_event_count + 6
    THEN RAISE EXCEPTION '0125 migration checksum replay changed state or audit'; END IF;
  END \$replay\$;" >/dev/null
printf '%s\n' "${personal_target_authorized_split_plan_upgrade_replay}"
echo '0124→0125 original plans/functions, runtime member audits, terminal replay and checksum replay: passed.'

echo '验证 0125→0126 目录、既有读取合同与私有确认重放。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0125_personal_target_merge_directory_live.sql \
  >/dev/null
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/personal-target-merge-directory-upgrade-only && \\
   cp /workspace/backend/database/migrations/0126_personal_target_merge_directory.sql \\
     /tmp/personal-target-merge-directory-upgrade-only/ && \\
   test \"\$(find /tmp/personal-target-merge-directory-upgrade-only \\
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec \
  --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-target-merge-directory-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_merge_directory.sql \
  --file=/workspace/backend/database/checks/verify_personal_target_merge_split_plan.sql
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="
    DO \$upgrade\$
    DECLARE
      saved public.fixture_0126_upgrade_state%ROWTYPE;
      requested_generation uuid;
      plan jsonb;
      expected_plan jsonb;
      directory jsonb;
    BEGIN
      SELECT * INTO STRICT saved FROM public.fixture_0126_upgrade_state;
      IF (SELECT count(*) FROM app_migrations.schema_migrations) <> saved.migration_count + 1
        OR (SELECT max(version) FROM app_migrations.schema_migrations)
          IS DISTINCT FROM '0126_personal_target_merge_directory'
        OR public.fixture_0126_business_state(saved.workspace_id) IS DISTINCT FROM saved.business_state
        OR public.fixture_0126_function_catalog() IS DISTINCT FROM saved.function_catalog
        OR public.fixture_0126_manifests(saved.workspace_id) IS DISTINCT FROM saved.manifests
        OR (SELECT count(*) FROM app_data.promotion_target_access_events WHERE workspace_id = saved.workspace_id)
          <> saved.access_event_count
      THEN RAISE EXCEPTION '0125→0126 changed old facts, audit, plan/catalog definitions or permissions'; END IF;
      SET LOCAL ROLE tongxingzhe_runtime;
      directory := app_data.read_personal_merge_directory_v1(saved.trusted_issuer,saved.trusted_subject,saved.project_id,NULL);
      RESET ROLE;
      IF directory IS DISTINCT FROM jsonb_build_object(
        'workspace_id',saved.workspace_id,'project_id',saved.project_id,'next_cursor',NULL,
        'items',jsonb_build_array(jsonb_build_object('generation_id',saved.active_generation_id,
          'target_type',saved.projection_document->>'target_type',
          'retained_target_id',saved.projection_document->>'retained_target_id',
          'member_target_ids',saved.split_plan_document->'member_target_ids',
          'review_due_at_utc',saved.split_plan_document->>'review_due_at_utc')))
      THEN RAISE EXCEPTION '0126 upgraded directory must show only the eligible v2 generation'; END IF;
      SET LOCAL ROLE tongxingzhe_runtime;
      directory := app_data.read_personal_merge_directory_v1(saved.trusted_issuer,saved.trusted_subject,saved.project_id,saved.active_generation_id);
      RESET ROLE;
      IF directory->'items' IS DISTINCT FROM '[]'::jsonb OR directory->'next_cursor' IS DISTINCT FROM 'null'::jsonb
      THEN RAISE EXCEPTION '0126 upgraded keyset boundary must return an empty last page'; END IF;
      BEGIN
        SET LOCAL ROLE tongxingzhe_runtime;
        PERFORM app_data.read_personal_merge_directory_v1(saved.unknown_issuer,saved.unknown_subject,saved.project_id,NULL);
        RAISE EXCEPTION '0126 upgraded directory accepted an unknown identity';
      EXCEPTION WHEN insufficient_privilege THEN NULL;
      END;
      RESET ROLE;
      FOREACH requested_generation IN ARRAY ARRAY[saved.active_generation_id,saved.v1_generation_id] LOOP
        expected_plan := CASE WHEN requested_generation = saved.active_generation_id
          THEN saved.split_plan_document ELSE saved.v1_split_plan_document END;
        IF app_private.read_known_source_personal_merge_split_plan_v1(
          saved.app_user_id,saved.workspace_id,saved.project_id,requested_generation) IS DISTINCT FROM expected_plan
        THEN RAISE EXCEPTION '0126 changed the original unaudited v1/v2 plan'; END IF;
        SET LOCAL ROLE tongxingzhe_runtime;
        plan := app_data.read_personal_known_source_merge_split_plan_v1(
          saved.trusted_issuer,saved.trusted_subject,saved.project_id,requested_generation);
        RESET ROLE;
        IF plan IS DISTINCT FROM expected_plan THEN RAISE EXCEPTION '0126 audited bridge changed the original plan'; END IF;
      END LOOP;
      IF (SELECT count(*) FROM app_data.promotion_target_access_events WHERE workspace_id = saved.workspace_id)
        <> saved.access_event_count + 6 THEN RAISE EXCEPTION '0126 directory plus old v1/v2 reads must append two member audits each'; END IF;
      FOREACH requested_generation IN ARRAY ARRAY[saved.ordinary_end_generation_id,saved.expiry_generation_id] LOOP
        BEGIN
          SET LOCAL ROLE tongxingzhe_runtime;
          PERFORM app_data.read_personal_known_source_merge_split_plan_v1(
            saved.trusted_issuer,saved.trusted_subject,saved.project_id,requested_generation);
          RAISE EXCEPTION '0126 upgraded bridge accepted a terminal generation';
        EXCEPTION WHEN insufficient_privilege THEN NULL;
        END;
        RESET ROLE;
      END LOOP;
      BEGIN
        SET LOCAL ROLE tongxingzhe_runtime;
        PERFORM app_data.read_personal_known_source_merge_split_plan_v1(
          saved.unknown_issuer,saved.unknown_subject,saved.project_id,saved.active_generation_id);
        RAISE EXCEPTION '0126 upgraded bridge accepted an unknown identity';
      EXCEPTION WHEN insufficient_privilege THEN NULL;
      END;
      RESET ROLE;
      IF app_private.end_known_source_personal_target_merge_generation_v1(
          saved.app_user_id,saved.workspace_id,saved.project_id,saved.ordinary_end_request_id,
          saved.ordinary_end_generation_id,saved.ordinary_end_fingerprint) IS DISTINCT FROM saved.ordinary_end_at_utc
        OR app_private.expire_known_source_personal_target_merge_generation_v1(
          saved.app_user_id,saved.workspace_id,saved.project_id,saved.expiry_request_id,
          saved.expiry_generation_id) IS DISTINCT FROM saved.expiry_at_utc
        OR app_data.read_personal_merge_projection_context_v1(
          saved.trusted_issuer,saved.trusted_subject,saved.project_id) IS DISTINCT FROM saved.context_document
        OR app_data.read_personal_known_source_merge_projection_v1(
          saved.trusted_issuer,saved.trusted_subject,saved.project_id,saved.active_generation_id)
          IS DISTINCT FROM saved.projection_document
      THEN RAISE EXCEPTION '0126 changed end/expiry replay or existing projection read API'; END IF;
      IF public.fixture_0126_business_state(saved.workspace_id) IS DISTINCT FROM saved.business_state
        OR public.fixture_0126_function_catalog() IS DISTINCT FROM saved.function_catalog
        OR public.fixture_0126_manifests(saved.workspace_id) IS DISTINCT FROM saved.manifests
        OR (SELECT count(*) FROM app_data.external_identities WHERE issuer = saved.trusted_issuer) <> saved.identity_count
        OR EXISTS (SELECT 1 FROM app_data.external_identities
          WHERE issuer = saved.unknown_issuer AND subject = saved.unknown_subject)
        OR (SELECT count(*) FROM app_data.promotion_target_access_events WHERE workspace_id = saved.workspace_id)
          <> saved.access_event_count + 8
      THEN RAISE EXCEPTION '0126 upgrade changed business/context/history or audit count'; END IF;
    END
    \$upgrade\$;
  " >/dev/null
personal_target_merge_directory_upgrade_replay="$(
  docker exec \
    --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-target-merge-directory-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_target_merge_directory_upgrade_replay}" != \
    *'已验证 0126_personal_target_merge_directory（无需重复执行）'* ]] \
  || [[ "${personal_target_merge_directory_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0126 migration did not skip its checksum-verified replay.' >&2
  printf '%s\n' "${personal_target_merge_directory_upgrade_replay}" >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command="DO \$replay\$ DECLARE saved public.fixture_0126_upgrade_state%ROWTYPE; BEGIN
    SELECT * INTO STRICT saved FROM public.fixture_0126_upgrade_state;
    IF public.fixture_0126_business_state(saved.workspace_id) IS DISTINCT FROM saved.business_state
      OR public.fixture_0126_function_catalog() IS DISTINCT FROM saved.function_catalog
      OR public.fixture_0126_manifests(saved.workspace_id) IS DISTINCT FROM saved.manifests
      OR (SELECT count(*) FROM app_data.promotion_target_access_events WHERE workspace_id = saved.workspace_id)
        <> saved.access_event_count + 8
    THEN RAISE EXCEPTION '0126 migration checksum replay changed state or audit'; END IF;
  END \$replay\$;" >/dev/null
printf '%s\n' "${personal_target_merge_directory_upgrade_replay}"
echo '0125→0126 directory, original read contracts/functions, member audits, terminal replay and checksum replay: passed.'

echo '验证 0126→0127 旧函数与读取合同、pending staging 和终结重放。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0126_personal_merge_unassigned_contacts_live.sql >/dev/null
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/personal-merge-unassigned-contacts-upgrade-only && \
   cp /workspace/backend/database/migrations/0127_personal_merge_unassigned_contacts.sql \
     /tmp/personal-merge-unassigned-contacts-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-merge-unassigned-contacts-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_merge_unassigned_contacts.sql
docker exec -i "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 >/dev/null <<'SQL'
BEGIN;
DO $upgrade$
DECLARE saved public.fixture_0127_upgrade_state%ROWTYPE; document jsonb; pending uuid; before_end jsonb;
BEGIN
  SELECT * INTO STRICT saved FROM public.fixture_0127_upgrade_state;
  IF (SELECT count(*) FROM app_migrations.schema_migrations) <> saved.migration_count + 1
    OR (SELECT max(version) FROM app_migrations.schema_migrations) <> '0127_personal_merge_unassigned_contacts'
    OR public.fixture_0127_business_state(saved.workspace_id) IS DISTINCT FROM saved.business_state
    OR public.fixture_0127_function_catalog() IS DISTINCT FROM saved.function_catalog
    OR public.fixture_0127_manifests(saved.workspace_id) IS DISTINCT FROM saved.manifests
    OR (SELECT count(*) FROM app_data.promotion_target_access_events WHERE workspace_id = saved.workspace_id) <> saved.access_event_count
  THEN RAISE EXCEPTION '0127 upgrade changed existing functions, permissions, facts or audit'; END IF;
  IF app_private.read_known_source_personal_target_merge_projection_v1(
      saved.app_user_id,saved.workspace_id,saved.project_id,saved.active_generation_id) IS DISTINCT FROM saved.projection_document
    OR app_private.read_known_source_personal_merge_split_plan_v1(
      saved.app_user_id,saved.workspace_id,saved.project_id,saved.active_generation_id) IS DISTINCT FROM saved.split_plan_document
    OR app_private.read_known_source_personal_merge_split_plan_v1(
      saved.app_user_id,saved.workspace_id,saved.project_id,saved.v1_generation_id) IS DISTINCT FROM saved.v1_split_plan_document
    OR app_data.read_personal_merge_projection_context_v1(saved.trusted_issuer,saved.trusted_subject,saved.project_id)
      IS DISTINCT FROM saved.context_document
    OR app_private.end_known_source_personal_target_merge_generation_v1(
      saved.app_user_id,saved.workspace_id,saved.project_id,saved.ordinary_end_request_id,
      saved.ordinary_end_generation_id,saved.ordinary_end_fingerprint) IS DISTINCT FROM saved.ordinary_end_at_utc
    OR app_private.expire_known_source_personal_target_merge_generation_v1(
      saved.app_user_id,saved.workspace_id,saved.project_id,saved.expiry_request_id,
      saved.expiry_generation_id) IS DISTINCT FROM saved.expiry_at_utc
  THEN RAISE EXCEPTION '0127 upgrade changed old plans/context or terminal replay'; END IF;
  SET LOCAL ROLE tongxingzhe_runtime;
  document := app_data.read_personal_merge_directory_v1(saved.trusted_issuer,saved.trusted_subject,saved.project_id,NULL);
  RESET ROLE;
  IF document IS DISTINCT FROM saved.directory_document THEN RAISE EXCEPTION '0127 changed the directory wire'; END IF;
  SET LOCAL ROLE tongxingzhe_runtime;
  document := app_data.read_personal_known_source_merge_projection_v1(
    saved.trusted_issuer,saved.trusted_subject,saved.project_id,saved.active_generation_id);
  RESET ROLE;
  IF document IS DISTINCT FROM saved.projection_document THEN RAISE EXCEPTION '0127 changed projection wire'; END IF;
  SET LOCAL ROLE tongxingzhe_runtime;
  document := app_data.read_personal_known_source_merge_split_plan_v1(
    saved.trusted_issuer,saved.trusted_subject,saved.project_id,saved.active_generation_id);
  RESET ROLE;
  IF document IS DISTINCT FROM saved.split_plan_document THEN RAISE EXCEPTION '0127 changed split-plan wire'; END IF;
  SET LOCAL ROLE tongxingzhe_runtime;
  document := app_data.read_personal_known_source_merge_split_plan_v1(
    saved.trusted_issuer,saved.trusted_subject,saved.project_id,saved.v1_generation_id);
  RESET ROLE;
  IF document IS DISTINCT FROM saved.v1_split_plan_document
    OR (SELECT count(*) FROM app_data.promotion_target_access_events WHERE workspace_id = saved.workspace_id) <> saved.access_event_count + 8
  THEN RAISE EXCEPTION '0127 changed old v1 wire or controlled read audits'; END IF;
  document := app_private.read_personal_merge_unassigned_contact_plan_v1(
    saved.app_user_id,saved.workspace_id,saved.project_id,saved.active_generation_id);
  IF document->'known_source_plan' IS DISTINCT FROM saved.split_plan_document
    OR document->'pending_contacts' IS DISTINCT FROM '[]'::jsonb OR document->>'pending_count' <> '0'
  THEN RAISE EXCEPTION '0127 inferred pending facts from existing links or NULL binding'; END IF;
  pending := app_private.stage_unassigned_personal_merge_contact_v1(
    saved.app_user_id,saved.workspace_id,saved.project_id,'7f278000-0000-4000-8000-000000000099',
    saved.active_generation_id,'0126-upgrade-projection-contact',2,NULL,'unknown',false,true);
  IF app_private.stage_unassigned_personal_merge_contact_v1(
      saved.app_user_id,saved.workspace_id,saved.project_id,'7f278000-0000-4000-8000-000000000099',
      saved.active_generation_id,'0126-upgrade-projection-contact',2,NULL,'unknown',false,true) IS DISTINCT FROM pending
    OR public.fixture_0127_manifests(saved.workspace_id) IS DISTINCT FROM saved.manifests
    OR public.fixture_0127_function_catalog() IS DISTINCT FROM saved.function_catalog
  THEN RAISE EXCEPTION '0127 staging replay changed known facts or legacy functions'; END IF;
  before_end := public.fixture_0127_business_state(saved.workspace_id);
  BEGIN
    PERFORM app_private.end_known_source_personal_target_merge_generation_v1(
      saved.app_user_id,saved.workspace_id,saved.project_id,'7f278000-0000-4000-8000-000000000098',
      saved.active_generation_id,saved.split_plan_document->>'fact_fingerprint');
    RAISE EXCEPTION '0127 old end bypassed pending facts';
  EXCEPTION WHEN SQLSTATE '55000' THEN NULL;
  END;
  IF public.fixture_0127_business_state(saved.workspace_id) IS DISTINCT FROM before_end
  THEN RAISE EXCEPTION '0127 rejected old end left writes'; END IF;
END
$upgrade$;
ROLLBACK;
SQL
personal_merge_unassigned_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-merge-unassigned-contacts-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_merge_unassigned_upgrade_replay}" != \
    *'已验证 0127_personal_merge_unassigned_contacts（无需重复执行）'* ]] \
  || [[ "${personal_merge_unassigned_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0127 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec -i "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 >/dev/null <<'SQL'
DO $replay$
DECLARE saved public.fixture_0127_upgrade_state%ROWTYPE;
BEGIN
  SELECT * INTO STRICT saved FROM public.fixture_0127_upgrade_state;
  IF public.fixture_0127_business_state(saved.workspace_id) IS DISTINCT FROM saved.business_state
    OR public.fixture_0127_function_catalog() IS DISTINCT FROM saved.function_catalog
    OR public.fixture_0127_manifests(saved.workspace_id) IS DISTINCT FROM saved.manifests
    OR (SELECT count(*) FROM app_data.promotion_target_access_events WHERE workspace_id = saved.workspace_id) <> saved.access_event_count
    OR EXISTS (SELECT 1 FROM app_private.personal_merge_unassigned_contact_requests_v1 WHERE workspace_id = saved.workspace_id)
    OR EXISTS (SELECT 1 FROM app_data.external_identities WHERE issuer = saved.unknown_issuer AND subject = saved.unknown_subject)
  THEN RAISE EXCEPTION '0127 checksum replay changed legacy state or retained rolled-back pending facts'; END IF;
END
$replay$;
SQL
printf '%s\n' "${personal_merge_unassigned_upgrade_replay}"
echo '0126→0127 legacy function/OID/ACL, facts/read wires, staging/end guard, terminal replay and checksum replay: passed.'

echo '验证 0127→0128 旧函数/OID/ACL、pending 确认与真实 revision 回执。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0127_personal_merge_unassigned_contact_confirmation_live.sql >/dev/null
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/personal-merge-contact-confirmation-upgrade-only && \
   cp /workspace/backend/database/migrations/0128_personal_merge_unassigned_contact_confirmation.sql \
     /tmp/personal-merge-contact-confirmation-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-merge-contact-confirmation-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_merge_unassigned_contact_confirmation.sql \
  --command='BEGIN; SELECT public.fixture_0128_assert_upgrade(); ROLLBACK;' >/dev/null
personal_merge_confirmation_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-merge-contact-confirmation-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_merge_confirmation_upgrade_replay}" != \
    *'已验证 0128_personal_merge_unassigned_contact_confirmation（无需重复执行）'* ]] \
  || [[ "${personal_merge_confirmation_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0128 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command='BEGIN; SELECT public.fixture_0128_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${personal_merge_confirmation_upgrade_replay}"
echo '0127→0128 legacy pg_proc/OID/ACL, pending application, original history and checksum replay: passed.'

echo '验证 0128→0129 完整旧函数/OID/ACL、只读候选计划与 checksum replay。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0128_personal_merge_contact_resolution_plan_live.sql >/dev/null
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/personal-merge-contact-resolution-upgrade-only && \
   cp /workspace/backend/database/migrations/0129_personal_merge_contact_resolution_plan.sql \
     /tmp/personal-merge-contact-resolution-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-merge-contact-resolution-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_merge_contact_resolution_plan.sql \
  --command='BEGIN; SELECT public.fixture_0129_assert_upgrade(); ROLLBACK;' >/dev/null
personal_merge_resolution_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-merge-contact-resolution-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_merge_resolution_upgrade_replay}" != \
    *'已验证 0129_personal_merge_contact_resolution_plan（无需重复执行）'* ]] \
  || [[ "${personal_merge_resolution_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0129 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command='BEGIN; SELECT public.fixture_0129_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${personal_merge_resolution_upgrade_replay}"
echo '0128→0129 complete legacy pg_proc/OID/ACL, original data, readonly plan and checksum replay: passed.'

echo '验证 0129→0130 历史应用、明确当前选择与 checksum replay。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0129_personal_merge_contact_resolution_confirmation_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-merge-contact-resolution-confirmation-upgrade-only && \\
   cp /workspace/backend/database/migrations/0130_personal_merge_contact_resolution_confirmation.sql \\
     /tmp/personal-merge-contact-resolution-confirmation-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-merge-contact-resolution-confirmation-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_merge_contact_resolution_confirmation.sql \
  --command='BEGIN; SELECT public.fixture_0130_assert_upgrade(); ROLLBACK;' >/dev/null
personal_merge_resolution_confirmation_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-merge-contact-resolution-confirmation-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_merge_resolution_confirmation_upgrade_replay}" != \
    *'已验证 0130_personal_merge_contact_resolution_confirmation（无需重复执行）'* ]] \
  || [[ "${personal_merge_resolution_confirmation_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0130 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command='BEGIN; SELECT public.fixture_0130_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${personal_merge_resolution_confirmation_upgrade_replay}"
echo '0129→0130 legacy functions/OID/ACL, historical facts, explicit current choice and checksum replay: passed.'

echo '验证 0130→0131 expiry dispatch live upgrade、私有对象合同与 checksum replay。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0130_personal_target_expiry_dispatch_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-target-expiry-dispatch-upgrade-only && \\
   cp /workspace/backend/database/migrations/0131_personal_target_expiry_dispatch.sql \\
     /tmp/personal-target-expiry-dispatch-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-target-expiry-dispatch-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_expiry_dispatch.sql \
  --command='BEGIN; SELECT public.fixture_0130_expiry_assert_upgrade(); ROLLBACK;' >/dev/null
personal_target_expiry_dispatch_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-target-expiry-dispatch-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_target_expiry_dispatch_upgrade_replay}" != \
    *'已验证 0131_personal_target_expiry_dispatch（无需重复执行）'* ]] \
  || [[ "${personal_target_expiry_dispatch_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0131 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command='BEGIN; SELECT public.fixture_0130_expiry_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${personal_target_expiry_dispatch_upgrade_replay}"
echo '0130→0131 frozen legacy catalog/state, expiry batch and checksum replay: passed.'

echo '验证 0131→0132 private confirmation isolation upgrade 与 checksum replay。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0131_personal_merge_contact_resolution_isolation_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-merge-contact-resolution-isolation-upgrade-only && \\
   cp /workspace/backend/database/migrations/0132_personal_merge_contact_resolution_isolation.sql \\
     /tmp/personal-merge-contact-resolution-isolation-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-merge-contact-resolution-isolation-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_merge_contact_resolution_isolation.sql \
  --command='BEGIN; SELECT public.fixture_0131_resolution_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
personal_merge_contact_resolution_isolation_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-merge-contact-resolution-isolation-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_merge_contact_resolution_isolation_upgrade_replay}" != \
    *'已验证 0132_personal_merge_contact_resolution_isolation（无需重复执行）'* ]] \
  || [[ "${personal_merge_contact_resolution_isolation_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0132 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command='BEGIN; SELECT public.fixture_0131_resolution_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${personal_merge_contact_resolution_isolation_upgrade_replay}"
echo '0131→0132 legacy confirmation metadata/OID, isolated guard and checksum replay: passed.'

echo '验证 0132→0133 account deletion live upgrade、未知 pending 预检与 checksum replay。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0132_account_deletion_recovery_core_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/account-deletion-recovery-upgrade-only && \\
   cp /workspace/backend/database/migrations/0133_account_deletion_recovery_core.sql \\
     /tmp/account-deletion-recovery-upgrade-only/"
account_deletion_preflight_database='tongxingzhe_account_deletion_preflight'
account_deletion_preflight_url="postgresql://postgres:postgres@127.0.0.1:5432/${account_deletion_preflight_database}"
docker exec "${container_name}" createdb -U postgres \
  --template="${personal_target_pair_upgrade_database}" "${account_deletion_preflight_database}"
docker exec -i "${container_name}" psql \
  -U postgres -d "${account_deletion_preflight_database}" --no-psqlrc --set=ON_ERROR_STOP=1 >/dev/null <<'SQL'
UPDATE app_data.app_users SET status = 'deletion_pending'
WHERE app_user_id = (SELECT app_user_id FROM public.fixture_0132_account_context WHERE fixture_status = 'active');
CREATE TABLE public.fixture_0132_account_preflight_state AS
SELECT public.fixture_0132_account_business_state() AS business_state,
  public.fixture_0132_account_function_catalog() AS function_catalog,
  public.fixture_0132_account_relation_catalog() AS relation_catalog,
  (SELECT count(*) FROM pg_proc WHERE pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace)) AS function_count,
  (SELECT count(*) FROM pg_class WHERE relnamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace)) AS relation_count,
  (SELECT jsonb_agg(to_jsonb(m) ORDER BY version) FROM app_migrations.schema_migrations m) AS migrations;
DO $baseline$
BEGIN
  IF (SELECT count(*) FROM app_data.app_users WHERE status = 'deletion_pending') <> 1
    OR (SELECT max(version) FROM app_migrations.schema_migrations) <> '0132_personal_merge_contact_resolution_isolation'
  THEN RAISE EXCEPTION '0133 provenance preflight requires a real 0132 pending account'; END IF;
END $baseline$;
SQL
if account_deletion_preflight_output="$(
  docker exec --env DATABASE_URL="${account_deletion_preflight_url}" \
    --env MIGRATION_DIR=/tmp/account-deletion-recovery-upgrade-only \
    "${container_name}" bash -c \
    'psql() { command psql --set=VERBOSITY=verbose "$@"; }; export -f psql; bash /workspace/tool/postgres_migrate.sh' 2>&1
)"; then
  echo '0133 migration accepted an account without deletion lifecycle provenance.' >&2
  exit 1
fi
if [[ "${account_deletion_preflight_output}" != \
    *'55000: account deletion lifecycle provenance unavailable'* ]]; then
  echo '0133 account deletion provenance preflight returned an unexpected error.' >&2
  printf '%s\n' "${account_deletion_preflight_output}" >&2
  exit 1
fi
docker exec -i "${container_name}" psql \
  -U postgres -d "${account_deletion_preflight_database}" --no-psqlrc --set=ON_ERROR_STOP=1 >/dev/null <<'SQL'
DO $preflight$
DECLARE saved public.fixture_0132_account_preflight_state%ROWTYPE;
BEGIN
  SELECT * INTO STRICT saved FROM public.fixture_0132_account_preflight_state;
  IF public.fixture_0132_account_business_state() IS DISTINCT FROM saved.business_state
    OR public.fixture_0132_account_function_catalog() IS DISTINCT FROM saved.function_catalog
    OR public.fixture_0132_account_relation_catalog() IS DISTINCT FROM saved.relation_catalog
    OR (SELECT count(*) FROM pg_proc WHERE pronamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace)) <> saved.function_count
    OR (SELECT count(*) FROM pg_class WHERE relnamespace IN ('app_data'::regnamespace, 'app_private'::regnamespace)) <> saved.relation_count
    OR (SELECT jsonb_agg(to_jsonb(m) ORDER BY version) FROM app_migrations.schema_migrations m) IS DISTINCT FROM saved.migrations
    OR to_regclass('app_private.account_deletion_current') IS NOT NULL
    OR to_regclass('app_private.account_deletion_request_claims') IS NOT NULL
    OR to_regclass('app_private.account_deletion_restore_claims') IS NOT NULL
    OR to_regclass('app_private.account_deletion_audit_events') IS NOT NULL
    OR to_regprocedure('app_private.protect_account_deletion_claim_v1()') IS NOT NULL
    OR to_regprocedure('app_private.request_account_deletion_v1(uuid,uuid)') IS NOT NULL
    OR to_regprocedure('app_private.restore_account_v1(uuid,uuid,uuid)') IS NOT NULL
  THEN RAISE EXCEPTION '0133 failed provenance preflight changed old rows, catalogs or migration receipts'; END IF;
END $preflight$;
UPDATE app_data.app_users SET status = 'active'
WHERE app_user_id = (SELECT app_user_id FROM public.fixture_0132_account_context WHERE fixture_status = 'active');
SQL
docker exec --env DATABASE_URL="${account_deletion_preflight_url}" \
  --env MIGRATION_DIR=/tmp/account-deletion-recovery-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh >/dev/null
docker exec "${container_name}" psql \
  -U postgres -d "${account_deletion_preflight_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_account_deletion_recovery_core.sql \
  --command='BEGIN; SELECT public.fixture_0132_account_assert_upgrade(); ROLLBACK;' >/dev/null
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/account-deletion-recovery-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_account_deletion_recovery_core.sql \
  --command='BEGIN; SELECT public.fixture_0132_account_assert_upgrade(); ROLLBACK;' >/dev/null
account_deletion_recovery_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/account-deletion-recovery-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${account_deletion_recovery_upgrade_replay}" != \
    *'已验证 0133_account_deletion_recovery_core（无需重复执行）'* ]] \
  || [[ "${account_deletion_recovery_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0133 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command='BEGIN; SELECT public.fixture_0132_account_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${account_deletion_recovery_upgrade_replay}"
echo '0132→0133 old data/OID/owner/ACL/definitions, request/restore, atomic provenance failure and checksum replay: passed.'

echo '验证 0133→0134 personal history contribution live upgrade 与精确 purge 扩展。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0133_personal_history_contribution_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-history-contribution-upgrade-only && \\
   cp /workspace/backend/database/migrations/0134_personal_history_contribution.sql \\
     /tmp/personal-history-contribution-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-history-contribution-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_history_contribution.sql \
  --command='BEGIN; SELECT public.fixture_0133_history_assert_upgrade(); ROLLBACK;' >/dev/null
personal_history_contribution_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-history-contribution-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_history_contribution_upgrade_replay}" != \
    *'已验证 0134_personal_history_contribution（无需重复执行）'* ]] \
  || [[ "${personal_history_contribution_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0134 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command='BEGIN; SELECT public.fixture_0133_history_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${personal_history_contribution_upgrade_replay}"
echo '0133→0134 old facts/OID/owner/ACL, exact purge deltas, preview/confirm/replay and checksum replay: passed.'

echo '验证 0134→0135 account contribution unlink live upgrade 与旧事实保留。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0134_account_history_contribution_unlink_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/account-history-contribution-unlink-upgrade-only && \\
   cp /workspace/backend/database/migrations/0135_account_history_contribution_unlink.sql \\
     /tmp/account-history-contribution-unlink-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/account-history-contribution-unlink-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_account_history_contribution_unlink.sql \
  --command='BEGIN; SELECT public.fixture_0134_unlink_assert_upgrade(); ROLLBACK;' >/dev/null
account_history_contribution_unlink_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/account-history-contribution-unlink-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${account_history_contribution_unlink_upgrade_replay}" != \
    *'已验证 0135_account_history_contribution_unlink（无需重复执行）'* ]] \
  || [[ "${account_history_contribution_unlink_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0135 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command='BEGIN; SELECT public.fixture_0134_unlink_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${account_history_contribution_unlink_upgrade_replay}"
echo '0134→0135 frozen old rows/OID/owner/ACL/definitions, unlink-only provenance, exact replay and checksum replay: passed.'

echo '验证 0135→0136 pending project relationship live upgrade、旧事实与到期清除。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0135_personal_merge_unassigned_project_relationships_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-merge-unassigned-project-relationships-upgrade-only && \\
   cp /workspace/backend/database/migrations/0136_personal_merge_unassigned_project_relationships.sql \\
     /tmp/personal-merge-unassigned-project-relationships-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-merge-unassigned-project-relationships-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_merge_unassigned_project_relationships.sql \
  --command='BEGIN; SELECT public.fixture_0135_project_assert_upgrade(); ROLLBACK;' >/dev/null
personal_merge_unassigned_project_relationships_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-merge-unassigned-project-relationships-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_merge_unassigned_project_relationships_upgrade_replay}" != \
    *'已验证 0136_personal_merge_unassigned_project_relationships（无需重复执行）'* ]] \
  || [[ "${personal_merge_unassigned_project_relationships_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0136 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command='BEGIN; SELECT public.fixture_0135_project_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${personal_merge_unassigned_project_relationships_upgrade_replay}"
echo '0135→0136 old data/OID/owner/ACL/definitions, stage/replay, metadata, blocked split, expiry and checksum replay: passed.'

echo '验证 0136→0137 project relationship resolution plan live upgrade 与 READ ONLY。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0136_personal_merge_project_relationship_resolution_plan_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-merge-project-relationship-resolution-plan-upgrade-only && \\
   cp /workspace/backend/database/migrations/0137_personal_merge_project_relationship_resolution_plan.sql \\
     /tmp/personal-merge-project-relationship-resolution-plan-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-merge-project-relationship-resolution-plan-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_merge_project_relationship_resolution_plan.sql \
  --command='BEGIN READ ONLY; SELECT public.fixture_0136_resolution_assert_upgrade(); ROLLBACK;' >/dev/null
personal_merge_project_relationship_resolution_plan_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-merge-project-relationship-resolution-plan-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_merge_project_relationship_resolution_plan_upgrade_replay}" != \
    *'已验证 0137_personal_merge_project_relationship_resolution_plan（无需重复执行）'* ]] \
  || [[ "${personal_merge_project_relationship_resolution_plan_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0137 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command='BEGIN READ ONLY; SELECT public.fixture_0136_resolution_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${personal_merge_project_relationship_resolution_plan_upgrade_replay}"
echo '0136→0137 old rows/catalog, canonical complete metadata, conflicts, stale selectors, READ ONLY and checksum replay: passed.'

echo '验证 0137→0138 existing project relationship confirmation live upgrade。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0137_personal_merge_project_relationship_resolution_confirmation_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-merge-project-relationship-resolution-confirmation-upgrade-only && \\
   cp /workspace/backend/database/migrations/0138_personal_merge_project_relationship_resolution_confirmation.sql \\
     /tmp/personal-merge-project-relationship-resolution-confirmation-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-merge-project-relationship-resolution-confirmation-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_merge_project_relationship_resolution_confirmation.sql \
  --command='BEGIN; SELECT public.fixture_0137_confirmation_assert_upgrade(); ROLLBACK;' >/dev/null
personal_merge_project_relationship_resolution_confirmation_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-merge-project-relationship-resolution-confirmation-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_merge_project_relationship_resolution_confirmation_upgrade_replay}" != \
    *'已验证 0138_personal_merge_project_relationship_resolution_confirmation（无需重复执行）'* ]] \
  || [[ "${personal_merge_project_relationship_resolution_confirmation_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0138 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command='BEGIN; SELECT public.fixture_0137_confirmation_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${personal_merge_project_relationship_resolution_confirmation_upgrade_replay}"
echo '0137→0138 old rows/catalog, exact guard deltas, raw histories, explicit current, end/payload and checksum replay: passed.'

echo '验证 0138→0139 other relationship reason redaction live upgrade。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0138_other_relationship_reason_redaction_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/other-relationship-reason-redaction-upgrade-only && \\
   cp /workspace/backend/database/migrations/0139_other_relationship_reason_redaction.sql \\
     /tmp/other-relationship-reason-redaction-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/other-relationship-reason-redaction-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_other_relationship_reason_redaction.sql \
  --command='BEGIN; SELECT public.fixture_0138_redaction_assert_upgrade(); ROLLBACK;' >/dev/null
other_relationship_reason_redaction_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/other-relationship-reason-redaction-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${other_relationship_reason_redaction_upgrade_replay}" != \
    *'已验证 0139_other_relationship_reason_redaction（无需重复执行）'* ]] \
  || [[ "${other_relationship_reason_redaction_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0139 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command='BEGIN; SELECT public.fixture_0138_redaction_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${other_relationship_reason_redaction_upgrade_replay}"
echo '0138→0139 old rows/catalog, exact SET clause, ordinary/confirmed other redaction, unrelated facts and checksum replay: passed.'

echo '验证 0139→0140 explicit project entry relationship resolution live upgrade。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0139_explicit_project_entry_relationship_resolution_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/explicit-project-entry-relationship-resolution-upgrade-only && \\
   cp /workspace/backend/database/migrations/0140_explicit_project_entry_relationship_resolution.sql \\
     /tmp/explicit-project-entry-relationship-resolution-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/explicit-project-entry-relationship-resolution-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_explicit_project_entry_relationship_resolution.sql \
  --command='BEGIN; SELECT public.fixture_0139_entry_assert_upgrade(); ROLLBACK;' >/dev/null
explicit_project_entry_relationship_resolution_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/explicit-project-entry-relationship-resolution-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${explicit_project_entry_relationship_resolution_upgrade_replay}" != \
    *'已验证 0140_explicit_project_entry_relationship_resolution（无需重复执行）'* ]] \
  || [[ "${explicit_project_entry_relationship_resolution_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0140 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command='BEGIN; SELECT public.fixture_0139_entry_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${explicit_project_entry_relationship_resolution_upgrade_replay}"
echo '0139→0140 old rows/catalog, explicit stage-zero entry, raw histories, no contact/consent, exact replay and checksum: passed.'

echo '验证 0140→0141 personal merge mixed resolution plan live upgrade 与 READ ONLY。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0140_personal_merge_mixed_resolution_plan_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-merge-mixed-resolution-plan-upgrade-only && \\
   cp /workspace/backend/database/migrations/0141_personal_merge_mixed_resolution_plan.sql \\
     /tmp/personal-merge-mixed-resolution-plan-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-merge-mixed-resolution-plan-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_merge_mixed_resolution_plan.sql \
  --command='BEGIN READ ONLY; SELECT public.fixture_0140_mixed_assert_upgrade(); ROLLBACK;' >/dev/null
personal_merge_mixed_resolution_plan_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-merge-mixed-resolution-plan-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_merge_mixed_resolution_plan_upgrade_replay}" != \
    *'已验证 0141_personal_merge_mixed_resolution_plan（无需重复执行）'* ]] \
  || [[ "${personal_merge_mixed_resolution_plan_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0141 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command='BEGIN READ ONLY; SELECT public.fixture_0140_mixed_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${personal_merge_mixed_resolution_plan_upgrade_replay}"
echo '0140→0141 old rows/catalog, exact same-command standalone metadata, mixed digest, canonical replay and READ ONLY: passed.'

echo '验证 0141→0142 personal merge mixed resolution confirmation live upgrade。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0141_personal_merge_mixed_resolution_confirmation_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-merge-mixed-resolution-confirmation-upgrade-only && \\
   cp /workspace/backend/database/migrations/0142_personal_merge_mixed_resolution_confirmation.sql \\
     /tmp/personal-merge-mixed-resolution-confirmation-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-merge-mixed-resolution-confirmation-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_merge_mixed_resolution_confirmation.sql \
  --command='BEGIN; SELECT public.fixture_0141_confirm_assert_upgrade(); ROLLBACK;' >/dev/null
personal_merge_mixed_resolution_confirmation_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-merge-mixed-resolution-confirmation-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_merge_mixed_resolution_confirmation_upgrade_replay}" != \
    *'已验证 0142_personal_merge_mixed_resolution_confirmation（无需重复执行）'* ]] \
  || [[ "${personal_merge_mixed_resolution_confirmation_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0142 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command='BEGIN; SELECT public.fixture_0141_confirm_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${personal_merge_mixed_resolution_confirmation_upgrade_replay}"
echo '0141→0142 exact old catalog deltas, shared final manifest/end, original histories/nonpair links, replay and checksum: passed.'

echo '验证 0142→0143 personal merge mixed explicit project entry live upgrade。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0142_personal_merge_mixed_project_entry_confirmation_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-merge-mixed-project-entry-confirmation-upgrade-only && \\
   cp /workspace/backend/database/migrations/0143_personal_merge_mixed_project_entry_confirmation.sql \\
     /tmp/personal-merge-mixed-project-entry-confirmation-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-merge-mixed-project-entry-confirmation-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
# The complete FK inventory includes 0143; historical transitions keep their own checks.
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_merge_mixed_project_entry_confirmation.sql \
  --file=/workspace/backend/database/checks/verify_organization_purge_dependency_inventory.sql \
  --command='BEGIN; SELECT public.fixture_0142_entry_assert_upgrade(); ROLLBACK;' >/dev/null
personal_merge_mixed_project_entry_confirmation_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-merge-mixed-project-entry-confirmation-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_merge_mixed_project_entry_confirmation_upgrade_replay}" != \
    *'已验证 0143_personal_merge_mixed_project_entry_confirmation（无需重复执行）'* ]] \
  || [[ "${personal_merge_mixed_project_entry_confirmation_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0143 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command='BEGIN; SELECT public.fixture_0142_entry_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${personal_merge_mixed_project_entry_confirmation_upgrade_replay}"
echo '0142→0143 exact initializer extraction, genuine stage-zero entry, mixed final manifest/end, history, replay and checksum: passed.'

echo '验证 0143→0144 private single-contact confirmation isolation upgrade 与 checksum replay。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0143_personal_merge_unassigned_contact_confirmation_isolation_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-merge-unassigned-contact-confirmation-isolation-upgrade-only && \\
   cp /workspace/backend/database/migrations/0144_personal_merge_unassigned_contact_confirmation_isolation.sql \\
     /tmp/personal-merge-unassigned-contact-confirmation-isolation-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-merge-unassigned-contact-confirmation-isolation-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_merge_unassigned_contact_confirmation_isolation.sql \
  --command='BEGIN; SELECT public.fixture_0143_contact_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
personal_merge_unassigned_contact_confirmation_isolation_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-merge-unassigned-contact-confirmation-isolation-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_merge_unassigned_contact_confirmation_isolation_upgrade_replay}" != \
    *'已验证 0144_personal_merge_unassigned_contact_confirmation_isolation（无需重复执行）'* ]] \
  || [[ "${personal_merge_unassigned_contact_confirmation_isolation_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0144 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command='BEGIN; SELECT public.fixture_0143_contact_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${personal_merge_unassigned_contact_confirmation_isolation_upgrade_replay}"
echo '0143→0144 complete legacy state/catalog, exact isolation guard, original terminal receipt and checksum replay: passed.'

echo '验证 0144→0145 private known-source terminal isolation upgrade 与 checksum replay。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0144_personal_target_known_source_terminal_isolation_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-target-known-source-terminal-isolation-upgrade-only && \\
   cp /workspace/backend/database/migrations/0145_personal_target_known_source_terminal_isolation.sql \\
     /tmp/personal-target-known-source-terminal-isolation-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-target-known-source-terminal-isolation-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_known_source_terminal_isolation.sql \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0144_known_source_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
known_source_terminal_isolation_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-target-known-source-terminal-isolation-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${known_source_terminal_isolation_upgrade_replay}" != \
    *'已验证 0145_personal_target_known_source_terminal_isolation（无需重复执行）'* ]] \
  || [[ "${known_source_terminal_isolation_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0145 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0144_known_source_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${known_source_terminal_isolation_upgrade_replay}"
echo '0144→0145 complete legacy state/catalog, exact isolation guards, original end and expiry receipts and checksum replay: passed.'

echo '验证 0145→0146 private merge activation isolation upgrade 与 checksum replay。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0145_personal_target_merge_activation_isolation_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-target-merge-activation-isolation-upgrade-only && \\
   cp /workspace/backend/database/migrations/0146_personal_target_merge_activation_isolation.sql \\
     /tmp/personal-target-merge-activation-isolation-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-target-merge-activation-isolation-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_merge_activation_isolation.sql \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0145_activation_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
activation_isolation_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-target-merge-activation-isolation-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${activation_isolation_upgrade_replay}" != \
    *'已验证 0146_personal_target_merge_activation_isolation（无需重复执行）'* ]] \
  || [[ "${activation_isolation_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0146 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0145_activation_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${activation_isolation_upgrade_replay}"
echo '0145→0146 complete legacy state/catalog, exact isolation guard, original activation generation and checksum replay: passed.'

echo '验证 0146→0147 private assignment end isolation upgrade 与 checksum replay。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0146_personal_target_assignment_end_isolation_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-target-assignment-end-isolation-upgrade-only && \\
   cp /workspace/backend/database/migrations/0147_personal_target_assignment_end_isolation.sql \\
     /tmp/personal-target-assignment-end-isolation-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-target-assignment-end-isolation-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_assignment_end_isolation.sql \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0146_assignment_end_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
assignment_end_isolation_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-target-assignment-end-isolation-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${assignment_end_isolation_upgrade_replay}" != \
    *'已验证 0147_personal_target_assignment_end_isolation（无需重复执行）'* ]] \
  || [[ "${assignment_end_isolation_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0147 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0146_assignment_end_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${assignment_end_isolation_upgrade_replay}"
echo '0146→0147 complete legacy state/catalog, exact isolation guard, original assignment end receipt and checksum replay: passed.'

echo '验证 0147→0148 private legacy merge activation isolation upgrade 与 checksum replay。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0147_personal_target_merge_legacy_activation_isolation_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-target-merge-legacy-activation-isolation-upgrade-only && \\
   cp /workspace/backend/database/migrations/0148_personal_target_merge_legacy_activation_isolation.sql \\
     /tmp/personal-target-merge-legacy-activation-isolation-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-target-merge-legacy-activation-isolation-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_merge_legacy_activation_isolation.sql \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0147_legacy_activation_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
legacy_activation_isolation_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-target-merge-legacy-activation-isolation-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${legacy_activation_isolation_upgrade_replay}" != \
    *'已验证 0148_personal_target_merge_legacy_activation_isolation（无需重复执行）'* ]] \
  || [[ "${legacy_activation_isolation_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0148 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0147_legacy_activation_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${legacy_activation_isolation_upgrade_replay}"
echo '0147→0148 complete legacy state/catalog, exact isolation guard, original generation and preview receipt, and checksum replay: passed.'

echo '验证 0148→0149 private pair preview isolation upgrade 与 checksum replay。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0148_personal_target_pair_preview_isolation_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-target-pair-preview-isolation-upgrade-only && \\
   cp /workspace/backend/database/migrations/0149_personal_target_pair_preview_isolation.sql \\
     /tmp/personal-target-pair-preview-isolation-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-target-pair-preview-isolation-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_pair_preview_isolation.sql \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0148_pair_preview_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
pair_preview_isolation_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-target-pair-preview-isolation-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${pair_preview_isolation_upgrade_replay}" != \
    *'已验证 0149_personal_target_pair_preview_isolation（无需重复执行）'* ]] \
  || [[ "${pair_preview_isolation_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0149 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_pair_preview_isolation.sql \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0148_pair_preview_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${pair_preview_isolation_upgrade_replay}"
echo '0148→0149 complete legacy state/catalog, exact isolation guard, original preview receipt and rows, and checksum replay: passed.'

echo '验证 0149→0150 private unassigned contact stage isolation upgrade 与 checksum replay。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0149_personal_merge_unassigned_contact_stage_isolation_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-merge-unassigned-contact-stage-isolation-upgrade-only && \\
   cp /workspace/backend/database/migrations/0150_personal_merge_unassigned_contact_stage_isolation.sql \\
     /tmp/personal-merge-unassigned-contact-stage-isolation-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-merge-unassigned-contact-stage-isolation-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_merge_unassigned_contact_stage_isolation.sql \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0149_contact_stage_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
contact_stage_isolation_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-merge-unassigned-contact-stage-isolation-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${contact_stage_isolation_upgrade_replay}" != \
    *'已验证 0150_personal_merge_unassigned_contact_stage_isolation（无需重复执行）'* ]] \
  || [[ "${contact_stage_isolation_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0150 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_merge_unassigned_contact_stage_isolation.sql \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0149_contact_stage_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${contact_stage_isolation_upgrade_replay}"
echo '0149→0150 complete legacy state/catalog, exact isolation guard, original pending header and payload, and checksum replay: passed.'

echo '验证 0150→0151 private authorized projection isolation upgrade 与 checksum replay。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0150_personal_target_authorized_projection_isolation_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-target-authorized-projection-isolation-upgrade-only && \\
   cp /workspace/backend/database/migrations/0151_personal_target_authorized_projection_isolation.sql \\
     /tmp/personal-target-authorized-projection-isolation-upgrade-only/ && \\
   test \"\$(find /tmp/personal-target-authorized-projection-isolation-upgrade-only \\
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-target-authorized-projection-isolation-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_authorized_projection_isolation.sql \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0150_authorized_projection_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
authorized_projection_isolation_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-target-authorized-projection-isolation-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${authorized_projection_isolation_upgrade_replay}" != \
    *'已验证 0151_personal_target_authorized_projection_isolation（无需重复执行）'* ]] \
  || [[ "${authorized_projection_isolation_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0151 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_authorized_projection_isolation.sql \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0150_authorized_projection_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${authorized_projection_isolation_upgrade_replay}"
echo '0150→0151 complete state/catalog, exact isolation guard, original projection document/generation/audits, and checksum replay: passed.'

echo '验证 0151→0152 private audited merge metadata isolation upgrade 与 checksum replay。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0151_personal_target_audited_merge_metadata_isolation_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-target-audited-merge-metadata-isolation-upgrade-only && \\
   cp /workspace/backend/database/migrations/0152_personal_target_audited_merge_metadata_isolation.sql \\
     /tmp/personal-target-audited-merge-metadata-isolation-upgrade-only/ && \\
   test \"\$(find /tmp/personal-target-audited-merge-metadata-isolation-upgrade-only \\
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-target-audited-merge-metadata-isolation-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_audited_merge_metadata_isolation.sql \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0151_audited_metadata_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
audited_merge_metadata_isolation_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-target-audited-merge-metadata-isolation-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${audited_merge_metadata_isolation_upgrade_replay}" != \
    *'已验证 0152_personal_target_audited_merge_metadata_isolation（无需重复执行）'* ]] \
  || [[ "${audited_merge_metadata_isolation_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0152 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_audited_merge_metadata_isolation.sql \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0151_audited_metadata_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${audited_merge_metadata_isolation_upgrade_replay}"
echo '0151→0152 complete state/catalog, exact split-plan/directory guards, original documents/generation/receipt/audits, and checksum replay: passed.'

echo '验证 0152→0153 retention UTC calendar upgrade 与历史续期回执。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0152_promotion_target_retention_calendar_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/promotion-target-retention-calendar-upgrade-only && \\
   cp /workspace/backend/database/migrations/0153_promotion_target_retention_calendar.sql \\
     /tmp/promotion-target-retention-calendar-upgrade-only/ && \\
   test \"\$(find /tmp/promotion-target-retention-calendar-upgrade-only \\
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/promotion-target-retention-calendar-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_promotion_target_retention_calendar.sql \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0152_retention_calendar_assert_upgrade(); ROLLBACK;' >/dev/null
retention_calendar_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/promotion-target-retention-calendar-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${retention_calendar_upgrade_replay}" != \
    *'已验证 0153_promotion_target_retention_calendar（无需重复执行）'* ]] \
  || [[ "${retention_calendar_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0153 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_promotion_target_retention_calendar.sql \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0152_retention_calendar_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${retention_calendar_upgrade_replay}"
echo '0152→0153 UTC calendar, complete state/catalog, original non-UTC renewal receipt, and checksum replay: passed.'

echo '验证 0153→0154 follow-up consent opt-in precision upgrade 与历史回执。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0153_management_follow_up_consent_opt_in_precision_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/management-follow-up-consent-opt-in-precision-upgrade-only && \\
   cp /workspace/backend/database/migrations/0154_management_follow_up_consent_opt_in_precision.sql \\
     /tmp/management-follow-up-consent-opt-in-precision-upgrade-only/ && \\
   test \"\$(find /tmp/management-follow-up-consent-opt-in-precision-upgrade-only \\
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/management-follow-up-consent-opt-in-precision-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_management_follow_up_consent_opt_in_precision.sql \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0153_opt_in_precision_assert_upgrade(); ROLLBACK;' >/dev/null
opt_in_precision_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/management-follow-up-consent-opt-in-precision-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${opt_in_precision_upgrade_replay}" != \
    *'已验证 0154_management_follow_up_consent_opt_in_precision（无需重复执行）'* ]] \
  || [[ "${opt_in_precision_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0154 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_management_follow_up_consent_opt_in_precision.sql \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0153_opt_in_precision_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${opt_in_precision_upgrade_replay}"
echo '0153→0154 exact authorization timestamp, complete state/catalog, original opt-in receipt, and checksum replay: passed.'

echo '验证 0154→0155 follow-up consent opt-in isolation upgrade 与历史回执。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0154_management_follow_up_consent_opt_in_isolation_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/management-follow-up-consent-opt-in-isolation-upgrade-only && \\
   cp /workspace/backend/database/migrations/0155_management_follow_up_consent_opt_in_isolation.sql \\
     /tmp/management-follow-up-consent-opt-in-isolation-upgrade-only/ && \\
   test \"\$(find /tmp/management-follow-up-consent-opt-in-isolation-upgrade-only \\
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/management-follow-up-consent-opt-in-isolation-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_management_follow_up_consent_opt_in_isolation.sql \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0154_opt_in_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
opt_in_isolation_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/management-follow-up-consent-opt-in-isolation-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${opt_in_isolation_upgrade_replay}" != \
    *'已验证 0155_management_follow_up_consent_opt_in_isolation（无需重复执行）'* ]] \
  || [[ "${opt_in_isolation_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0155 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_management_follow_up_consent_opt_in_isolation.sql \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0154_opt_in_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${opt_in_isolation_upgrade_replay}"
echo '0154→0155 exact isolation guard, complete state/catalog, original opt-in receipt, and checksum replay: passed.'

echo '验证 0155→0156 follow-up consent opt-in read isolation upgrade 与历史回执。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0155_management_follow_up_consent_opt_in_read_isolation_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/management-follow-up-consent-opt-in-read-isolation-upgrade-only && \\
   cp /workspace/backend/database/migrations/0156_management_follow_up_consent_opt_in_read_isolation.sql \\
     /tmp/management-follow-up-consent-opt-in-read-isolation-upgrade-only/ && \\
   test \"\$(find /tmp/management-follow-up-consent-opt-in-read-isolation-upgrade-only \\
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/management-follow-up-consent-opt-in-read-isolation-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_management_follow_up_consent_opt_in_read_isolation.sql \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0155_opt_in_read_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
opt_in_read_isolation_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/management-follow-up-consent-opt-in-read-isolation-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${opt_in_read_isolation_upgrade_replay}" != \
    *'已验证 0156_management_follow_up_consent_opt_in_read_isolation（无需重复执行）'* ]] \
  || [[ "${opt_in_read_isolation_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0156 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_management_follow_up_consent_opt_in_read_isolation.sql \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN ISOLATION LEVEL READ COMMITTED READ ONLY; SELECT public.fixture_0155_opt_in_read_isolation_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${opt_in_read_isolation_upgrade_replay}"
echo '0155→0156 exact isolation guard, complete state/catalog, original opt-in receipt, and checksum replay: passed.'

echo '验证 0156→0157 duplicate contact whitespace upgrade 与原始导入回执。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0156_personal_target_duplicate_contact_whitespace_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/duplicate-contact-whitespace-upgrade-only && \\
   cp /workspace/backend/database/migrations/0157_personal_target_duplicate_contact_whitespace.sql \\
     /tmp/duplicate-contact-whitespace-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/duplicate-contact-whitespace-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_duplicate_contact_whitespace.sql \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN; SELECT public.fixture_0156_duplicate_assert_upgrade(); ROLLBACK;' >/dev/null
duplicate_whitespace_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/duplicate-contact-whitespace-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${duplicate_whitespace_upgrade_replay}" != \
    *'已验证 0157_personal_target_duplicate_contact_whitespace（无需重复执行）'* ]] \
  || [[ "${duplicate_whitespace_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0157 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN; SELECT public.fixture_0156_duplicate_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${duplicate_whitespace_upgrade_replay}"
echo '0156→0157 duplicate comparisons, complete state/catalog, raw import replay, pending preview staleness, and checksum replay: passed.'

echo '验证 0157→0158 CSV whitespace normalization upgrade 与版本绑定回执。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0157_personal_target_csv_import_whitespace_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/csv-import-whitespace-upgrade-only && \\
   cp /workspace/backend/database/migrations/0158_personal_target_csv_import_whitespace.sql \\
     /tmp/csv-import-whitespace-upgrade-only/ && \\
   test \"\$(find /tmp/csv-import-whitespace-upgrade-only \\
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/csv-import-whitespace-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/checks/verify_personal_target_csv_import_whitespace.sql \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN; SELECT public.fixture_0157_csv_whitespace_assert_upgrade(); ROLLBACK;' >/dev/null
csv_whitespace_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/csv-import-whitespace-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${csv_whitespace_upgrade_replay}" != \
    *'已验证 0158_personal_target_csv_import_whitespace（无需重复执行）'* ]] \
  || [[ "${csv_whitespace_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0158 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN; SELECT public.fixture_0157_csv_whitespace_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${csv_whitespace_upgrade_replay}"
echo '0157→0158 versioned field normalization, old business state/catalog, original import replay, legacy pending behavior, and checksum replay: passed.'

echo '验证 0158→0159 pending relationship Unicode text upgrade 与原始回执。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0158_personal_merge_project_relationship_unicode_text_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/pending-relationship-unicode-text-upgrade-only && \\
   cp /workspace/backend/database/migrations/0159_personal_merge_project_relationship_unicode_text.sql \\
     /tmp/pending-relationship-unicode-text-upgrade-only/ && \\
   test \"\$(find /tmp/pending-relationship-unicode-text-upgrade-only \\
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/pending-relationship-unicode-text-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN; SELECT public.fixture_0158_unicode_text_assert_upgrade(); ROLLBACK;' >/dev/null
pending_unicode_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/pending-relationship-unicode-text-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${pending_unicode_upgrade_replay}" != \
    *'已验证 0159_personal_merge_project_relationship_unicode_text（无需重复执行）'* ]] \
  || [[ "${pending_unicode_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0159 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN; SELECT public.fixture_0158_unicode_text_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${pending_unicode_upgrade_replay}"
echo '0158→0159 first-request text validation, complete state/catalog, legacy raw receipt replay, original drift errors, and checksum replay: passed.'

echo '验证 0159→0160 bounded contact child commands upgrade、长 pending 和旧 v1 回执。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0159_personal_merge_bounded_child_commands_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-merge-bounded-child-commands-upgrade-only && \\
   cp /workspace/backend/database/migrations/0160_personal_merge_bounded_child_commands.sql \\
     /tmp/personal-merge-bounded-child-commands-upgrade-only/ && \\
   test \"\$(find /tmp/personal-merge-bounded-child-commands-upgrade-only \\
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-merge-bounded-child-commands-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --set=fixture_0160_definitions_only=true \
  --file=/workspace/backend/database/fixtures/0160_personal_merge_bounded_child_commands.sql \
  --command='BEGIN; SELECT public.fixture_0159_bounded_assert_upgrade(); ROLLBACK;' >/dev/null
bounded_child_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-merge-bounded-child-commands-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${bounded_child_upgrade_replay}" != \
    *'已验证 0160_personal_merge_bounded_child_commands（无需重复执行）'* ]] \
  || [[ "${bounded_child_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0160 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --set=fixture_0160_definitions_only=true \
  --file=/workspace/backend/database/fixtures/0160_personal_merge_bounded_child_commands.sql \
  --command='BEGIN; SELECT public.fixture_0159_bounded_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${bounded_child_upgrade_replay}"
echo '0159→0160 four-entry long pending confirmation, immutable old state/catalog, completed v1 exact replay, and checksum replay: passed.'

echo '验证 0160→0161 exact contact metadata keys upgrade、长 pending 和旧完成回执。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0160_personal_merge_contact_metadata_keys_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-merge-contact-metadata-keys-upgrade-only && \\
   cp /workspace/backend/database/migrations/0161_personal_merge_contact_metadata_keys.sql \\
     /tmp/personal-merge-contact-metadata-keys-upgrade-only/ && \\
   test \"\$(find /tmp/personal-merge-contact-metadata-keys-upgrade-only \\
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-merge-contact-metadata-keys-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --set=fixture_0161_definitions_only=true \
  --file=/workspace/backend/database/fixtures/0161_personal_merge_contact_metadata_keys.sql \
  --command='BEGIN; SELECT public.fixture_0160_metadata_assert_upgrade(); ROLLBACK;' >/dev/null
contact_metadata_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-merge-contact-metadata-keys-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${contact_metadata_upgrade_replay}" != \
    *'已验证 0161_personal_merge_contact_metadata_keys（无需重复执行）'* ]] \
  || [[ "${contact_metadata_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0161 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --set=fixture_0161_definitions_only=true \
  --file=/workspace/backend/database/fixtures/0161_personal_merge_contact_metadata_keys.sql \
  --command='BEGIN; SELECT public.fixture_0160_metadata_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${contact_metadata_upgrade_replay}"
echo '0160→0161 four-entry metadata keys, original fields/catalog, completed exact replay, and checksum replay: passed.'

echo '验证 0161→0162 personal plan midnight fold upgrade、旧计划和版本回执。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0161_personal_action_plan_midnight_fold_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-action-plan-midnight-fold-upgrade-only && \\
   cp /workspace/backend/database/migrations/0162_personal_action_plan_midnight_fold.sql \\
     /tmp/personal-action-plan-midnight-fold-upgrade-only/ && \\
   test \"\$(find /tmp/personal-action-plan-midnight-fold-upgrade-only \\
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-action-plan-midnight-fold-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN; SELECT public.fixture_0161_midnight_assert_upgrade(); ROLLBACK;' >/dev/null
plan_midnight_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-action-plan-midnight-fold-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${plan_midnight_upgrade_replay}" != \
    *'已验证 0162_personal_action_plan_midnight_fold（无需重复执行）'* ]] \
  || [[ "${plan_midnight_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0162 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN; SELECT public.fixture_0161_midnight_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${plan_midnight_upgrade_replay}"
echo '0161→0162 normal and anomalous old plans, corrected derived boundaries, immutable rows/catalog, and checksum replay: passed.'

echo '验证 0162→0163 personal plan skipped-date upgrade、旧 pending 和派生周期。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0162_personal_action_plan_skipped_date_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-action-plan-skipped-date-upgrade-only && \
   cp /workspace/backend/database/migrations/0163_personal_action_plan_skipped_date.sql \
     /tmp/personal-action-plan-skipped-date-upgrade-only/ && \
   test \"\$(find /tmp/personal-action-plan-skipped-date-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-action-plan-skipped-date-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN; SELECT public.fixture_0162_skipped_assert_upgrade(); ROLLBACK;' >/dev/null
plan_skipped_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-action-plan-skipped-date-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${plan_skipped_upgrade_replay}" != \
    *'已验证 0163_personal_action_plan_skipped_date（无需重复执行）'* ]] \
  || [[ "${plan_skipped_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0163 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN; SELECT public.fixture_0162_skipped_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${plan_skipped_upgrade_replay}"
echo '0162→0163 skipped-date boundaries, unchanged old pending/rows/catalog, derived replay, and checksum replay: passed.'

echo '验证 0163→0164 冻结报告在真实旧镜像升级后保持可读。'
bash "${script_dir}/verify_management_report_frozen_periods_upgrade.sh" "${container_name}"

echo '验证 0164→0165 consent report canonical UUID upgrade、旧回执和待发布文档。'
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/consent-project-uuid-baseline164-only && \
   cp /workspace/backend/database/migrations/0164_management_report_frozen_periods.sql \
     /tmp/consent-project-uuid-baseline164-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/consent-project-uuid-baseline164-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0164_management_consent_project_uuid_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/consent-project-uuid165-upgrade-only && \
   cp /workspace/backend/database/migrations/0165_management_consent_project_uuid.sql \
     /tmp/consent-project-uuid165-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/consent-project-uuid165-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --set=fixture_0165_definitions_only=true \
  --file=/workspace/backend/database/fixtures/0165_management_consent_project_uuid.sql \
  --command='BEGIN; SELECT public.fixture_0164_consent_uuid_assert_upgrade(); ROLLBACK;' >/dev/null
consent_uuid_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/consent-project-uuid165-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${consent_uuid_upgrade_replay}" != \
    *'已验证 0165_management_consent_project_uuid（无需重复执行）'* ]] \
  || [[ "${consent_uuid_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0165 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --set=fixture_0165_definitions_only=true \
  --file=/workspace/backend/database/fixtures/0165_management_consent_project_uuid.sql \
  --command='BEGIN; SELECT public.fixture_0164_consent_uuid_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${consent_uuid_upgrade_replay}"
echo '0164→0165 canonical UUID publication, old rows/receipts/catalog, and checksum replay: passed.'

echo '验证 0165→0166 渠道周界 upgrade、旧发布快照读取与重放。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0165_management_channel_week_v2_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/channel-week-0166-upgrade-only &&
   cp /workspace/backend/database/migrations/0166_management_channel_week_v2.sql \
     /tmp/channel-week-0166-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/channel-week-0166-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN; SELECT public.fixture_0165_channel_week_assert_upgrade(); ROLLBACK;' >/dev/null
channel_week_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/channel-week-0166-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${channel_week_upgrade_replay}" != \
    *'已验证 0166_management_channel_week_v2（无需重复执行）'* ]] \
  || [[ "${channel_week_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0166 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN; SELECT public.fixture_0165_channel_week_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${channel_week_upgrade_replay}"
echo '0165→0166 channel week calculation, old publication/read/replay and checksum: passed.'

echo '验证 0166→0167 兴趣周界 upgrade、旧发布快照读取与重放。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0166_management_interest_week_v2_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/interest-week-0167-upgrade-only &&
   cp /workspace/backend/database/migrations/0167_management_interest_week_v2.sql \
     /tmp/interest-week-0167-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/interest-week-0167-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN; SELECT public.fixture_0166_interest_week_assert_upgrade(); ROLLBACK;' >/dev/null
interest_week_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/interest-week-0167-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${interest_week_upgrade_replay}" != \
    *'已验证 0167_management_interest_week_v2（无需重复执行）'* ]] \
  || [[ "${interest_week_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0167 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN; SELECT public.fixture_0166_interest_week_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${interest_week_upgrade_replay}"
echo '0166→0167 interest week calculation, old publication/read/replay and checksum: passed.'

echo '验证 0167→0168 地区周界 upgrade、原来源和旧发布快照。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0167_management_region_weeks_v2_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/region-weeks-0168-upgrade-only &&
   cp /workspace/backend/database/migrations/0168_management_region_weeks_v2.sql \
     /tmp/region-weeks-0168-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/region-weeks-0168-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --set=fixture_0164_definitions_only=true \
  --file=/workspace/backend/database/fixtures/0164_management_report_frozen_periods.sql \
  --command='BEGIN; SELECT public.fixture_0167_region_week_assert_upgrade(); ROLLBACK;' >/dev/null
region_weeks_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/region-weeks-0168-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${region_weeks_upgrade_replay}" != \
    *'已验证 0168_management_region_weeks_v2（无需重复执行）'* ]] \
  || [[ "${region_weeks_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0168 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --set=fixture_0164_definitions_only=true \
  --file=/workspace/backend/database/fixtures/0164_management_report_frozen_periods.sql \
  --command='BEGIN; SELECT public.fixture_0167_region_week_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${region_weeks_upgrade_replay}"
echo '0167→0168 original and current region calculations, old publication/read/replay and checksum: passed.'

echo '验证 0168→0169 同意占比周界 upgrade、旧计算和发布回执。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/upgrade/0168_management_consent_week_v2_live.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/consent-week-0169-upgrade-only &&
   cp /workspace/backend/database/migrations/0169_management_consent_week_v2.sql \
     /tmp/consent-week-0169-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/consent-week-0169-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN; SELECT public.fixture_0168_consent_week_assert_upgrade(); ROLLBACK;' >/dev/null
consent_week_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/consent-week-0169-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${consent_week_upgrade_replay}" != \
    *'已验证 0169_management_consent_week_v2（无需重复执行）'* ]] \
  || [[ "${consent_week_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0169 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/database_state.sql \
  --command='BEGIN; SELECT public.fixture_0168_consent_week_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${consent_week_upgrade_replay}"
echo '0168→0169 consent calculation, old publication/read/replay and checksum: passed.'
echo '验证 0169→0170 渠道周界发布存储 upgrade、旧 v1 快照读取与重放。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/management_channel_week_v2_release_upgrade_seed.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/channel-week-release-0170-upgrade-only && \
   cp /workspace/backend/database/migrations/0170_management_channel_week_v2_release.sql \
     /tmp/channel-week-release-0170-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/channel-week-release-0170-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/management_channel_week_v2_release_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0169_channel_week_release_assert_upgrade(); ROLLBACK;' >/dev/null
channel_week_release_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/channel-week-release-0170-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${channel_week_release_upgrade_replay}" != \
    *'已验证 0170_management_channel_week_v2_release（无需重复执行）'* ]] \
  || [[ "${channel_week_release_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0170 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/management_channel_week_v2_release_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0169_channel_week_release_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${channel_week_release_upgrade_replay}"
echo '0169→0170 channel v2 storage, legacy v1 publication/read/replay and checksum: passed.'
echo '验证 0170→0171 兴趣周界发布存储 upgrade、旧 v1 快照读取与重放。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/management_interest_week_v2_release_upgrade_seed.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/interest-week-release-0171-upgrade-only && \
   cp /workspace/backend/database/migrations/0171_management_interest_week_v2_release.sql \
     /tmp/interest-week-release-0171-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/interest-week-release-0171-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/management_interest_week_v2_release_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0170_interest_week_release_assert_upgrade(); ROLLBACK;' >/dev/null
interest_week_release_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/interest-week-release-0171-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${interest_week_release_upgrade_replay}" != \
    *'已验证 0171_management_interest_week_v2_release（无需重复执行）'* ]] \
  || [[ "${interest_week_release_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0171 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/management_interest_week_v2_release_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0170_interest_week_release_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${interest_week_release_upgrade_replay}"
echo '0170→0171 interest v2 storage, legacy v1 publication/read/replay and checksum: passed.'
echo '验证 0171→0172 原区域周界发布存储 upgrade、旧 v1 快照读取与重放。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/management_original_region_week_v2_release_upgrade_seed.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/original-region-week-release-0172-upgrade-only && \
   cp /workspace/backend/database/migrations/0172_management_original_region_week_v2_release.sql \
     /tmp/original-region-week-release-0172-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/original-region-week-release-0172-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/management_original_region_week_v2_release_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0171_original_region_week_release_assert_upgrade(); ROLLBACK;' >/dev/null
original_region_week_release_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/original-region-week-release-0172-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${original_region_week_release_upgrade_replay}" != \
    *'已验证 0172_management_original_region_week_v2_release（无需重复执行）'* ]] \
  || [[ "${original_region_week_release_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0172 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/management_original_region_week_v2_release_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0171_original_region_week_release_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${original_region_week_release_upgrade_replay}"
echo '0171→0172 original-region v2 storage, legacy v1 publication/read/replay and checksum: passed.'
echo '验证 0172→0173 当前城市周界发布存储 upgrade、旧 v1 快照读取与重放。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/management_current_city_week_v2_release_upgrade_seed.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/current-city-week-release-0173-upgrade-only && \
   cp /workspace/backend/database/migrations/0173_management_current_city_week_v2_release.sql \
     /tmp/current-city-week-release-0173-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/current-city-week-release-0173-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/management_current_city_week_v2_release_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0172_current_city_week_release_assert_upgrade(); ROLLBACK;' >/dev/null
current_city_week_release_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/current-city-week-release-0173-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${current_city_week_release_upgrade_replay}" != \
    *'已验证 0173_management_current_city_week_v2_release（无需重复执行）'* ]] \
  || [[ "${current_city_week_release_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0173 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/management_current_city_week_v2_release_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0172_current_city_week_release_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${current_city_week_release_upgrade_replay}"
echo '0172→0173 current-city v2 storage, legacy v1 publication/read/replay and checksum: passed.'
echo '验证 0173→0174 同意占比周界发布存储 upgrade、旧 v1 快照读取与重放。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/management_consent_week_v2_release_upgrade_seed.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/consent-week-release-0174-upgrade-only && \
   cp /workspace/backend/database/migrations/0174_management_consent_week_v2_release.sql \
     /tmp/consent-week-release-0174-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/consent-week-release-0174-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/management_consent_week_v2_release_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0173_consent_week_release_assert_upgrade(); ROLLBACK;' >/dev/null
consent_week_release_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/consent-week-release-0174-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${consent_week_release_upgrade_replay}" != \
    *'已验证 0174_management_consent_week_v2_release（无需重复执行）'* ]] \
  || [[ "${consent_week_release_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0174 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/management_consent_week_v2_release_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0173_consent_week_release_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${consent_week_release_upgrade_replay}"
echo '0173→0174 consent v2 storage, legacy v1 publication/read/replay and checksum: passed.'

echo '验证 0174→0175 personal plan Toronto midnight-gap upgrade、旧计划和请求重放。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/personal_plan_midnight_gap_upgrade_seed.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-plan-midnight-gap-upgrade-only && \
   cp /workspace/backend/database/migrations/0175_personal_action_plan_midnight_gap.sql \
     /tmp/personal-plan-midnight-gap-upgrade-only/ && \
   test \"\$(find /tmp/personal-plan-midnight-gap-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-plan-midnight-gap-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/personal_plan_midnight_gap_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0174_personal_plan_gap_assert_upgrade(); ROLLBACK;' >/dev/null
personal_plan_gap_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-plan-midnight-gap-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_plan_gap_upgrade_replay}" != \
    *'已验证 0175_personal_action_plan_midnight_gap（无需重复执行）'* ]] \
  || [[ "${personal_plan_gap_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0175 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/personal_plan_midnight_gap_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0174_personal_plan_gap_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${personal_plan_gap_upgrade_replay}"
echo '0174→0175 normal and failed old plan scenarios, preserved effective times, repaired derived calendar, exact replay, unchanged rows/catalog, and checksum replay: passed.'

echo '验证 0175→0176 reporting time zone Toronto midnight-gap upgrade、旧排程和精确回执。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/reporting_time_zone_gap_upgrade_seed.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/reporting-time-zone-gap-upgrade-only && \
   cp /workspace/backend/database/migrations/0176_project_reporting_time_zone_midnight_gap.sql \
     /tmp/reporting-time-zone-gap-upgrade-only/ && \
   test \"\$(find /tmp/reporting-time-zone-gap-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/reporting-time-zone-gap-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/reporting_time_zone_gap_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0175_reporting_zone_gap_assert_upgrade(); ROLLBACK;' >/dev/null
reporting_zone_gap_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/reporting-time-zone-gap-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${reporting_zone_gap_upgrade_replay}" != \
    *'已验证 0176_project_reporting_time_zone_midnight_gap（无需重复执行）'* ]] \
  || [[ "${reporting_zone_gap_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0176 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/reporting_time_zone_gap_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0175_reporting_zone_gap_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${reporting_zone_gap_upgrade_replay}"
echo '0175→0176 old approved schedule/read/replay, new adjusted boundary, unchanged rows/catalog and checksum replay: passed.'

echo '验证 0176→0177 personal plan/reminder UTC JSON upgrade、旧行和精确重放。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/personal_plan_document_utc_upgrade_seed.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/personal-plan-document-utc-upgrade-only && \
   cp /workspace/backend/database/migrations/0177_personal_action_plan_document_utc.sql \
     /tmp/personal-plan-document-utc-upgrade-only/ && \
   test \"\$(find /tmp/personal-plan-document-utc-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/personal-plan-document-utc-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/personal_plan_document_utc_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0176_personal_plan_document_utc_assert_upgrade(); ROLLBACK;' >/dev/null
personal_plan_document_utc_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/personal-plan-document-utc-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${personal_plan_document_utc_upgrade_replay}" != \
    *'已验证 0177_personal_action_plan_document_utc（无需重复执行）'* ]] \
  || [[ "${personal_plan_document_utc_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0177 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/personal_plan_document_utc_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0176_personal_plan_document_utc_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${personal_plan_document_utc_upgrade_replay}"
echo '0176→0177 plan/reminder UTC read and replay, preserved microseconds/catalog and checksum replay: passed.'

echo '验证 0177→0178 integer questionnaire range upgrade on its 0177 baseline clone.'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/questionnaire_integer_range_upgrade_seed.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/questionnaire-integer-range-upgrade-only && \
   cp /workspace/backend/database/migrations/0178_questionnaire_integer_publication_range.sql \
     /tmp/questionnaire-integer-range-upgrade-only/ && \
   test \"\$(find /tmp/questionnaire-integer-range-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/questionnaire-integer-range-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/questionnaire_integer_range_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0177_questionnaire_integer_range_assert_upgrade(); ROLLBACK;' >/dev/null
questionnaire_integer_range_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/questionnaire-integer-range-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${questionnaire_integer_range_upgrade_replay}" != \
    *'已验证 0178_questionnaire_integer_publication_range（无需重复执行）'* ]] \
  || [[ "${questionnaire_integer_range_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0178 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/questionnaire_integer_range_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0177_questionnaire_integer_range_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${questionnaire_integer_range_upgrade_replay}"
echo '0177→0178 impossible integer range rejection, corrected draft publication, old publication replay and checksum replay: passed.'

echo '验证 0178→0179 questionnaire publication note upgrade, old null-note replay and checksum replay.'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/questionnaire_publication_note_upgrade_seed.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/questionnaire-publication-note-upgrade-only && \
   cp /workspace/backend/database/migrations/0179_questionnaire_publication_note_required.sql \
     /tmp/questionnaire-publication-note-upgrade-only/ && \
   test \"\$(find /tmp/questionnaire-publication-note-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/questionnaire-publication-note-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/questionnaire_publication_note_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0178_questionnaire_publication_note_assert_upgrade(); ROLLBACK;' >/dev/null
questionnaire_publication_note_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/questionnaire-publication-note-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${questionnaire_publication_note_upgrade_replay}" != \
    *'已验证 0179_questionnaire_publication_note_required（无需重复执行）'* ]] \
  || [[ "${questionnaire_publication_note_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0179 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/questionnaire_publication_note_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0178_questionnaire_publication_note_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${questionnaire_publication_note_upgrade_replay}"
echo '0178→0179 new null-note rejection without writes, old publication/read/replay and checksum replay: passed.'

echo '验证 0179→0180 reporting time zone read microsecond precision, legacy receipt and checksum replay.'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/reporting_zone_read_precision_upgrade_seed.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/reporting-zone-read-precision-upgrade-only && \
   cp /workspace/backend/database/migrations/0180_project_reporting_time_zone_read_precision.sql \
     /tmp/reporting-zone-read-precision-upgrade-only/ && \
   test \"\$(find /tmp/reporting-zone-read-precision-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/reporting-zone-read-precision-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/reporting_zone_read_precision_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0179_reporting_zone_read_precision_assert_upgrade(); ROLLBACK;' >/dev/null
reporting_zone_read_precision_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/reporting-zone-read-precision-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${reporting_zone_read_precision_upgrade_replay}" != \
    *'已验证 0180_project_reporting_time_zone_read_precision（无需重复执行）'* ]] \
  || [[ "${reporting_zone_read_precision_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0180 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/reporting_zone_read_precision_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0179_reporting_zone_read_precision_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${reporting_zone_read_precision_upgrade_replay}"
echo '0179→0180 exact reference/effective/request read precision, legacy write replay and checksum replay: passed.'

echo '验证 0180→0181 questionnaire publication question ID upgrade, old definition/replay and checksum replay.'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/questionnaire_publication_question_ids_upgrade_seed.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/questionnaire-publication-question-ids-upgrade-only && \
   cp /workspace/backend/database/migrations/0181_questionnaire_publication_question_ids.sql \
     /tmp/questionnaire-publication-question-ids-upgrade-only/ && \
   test \"\$(find /tmp/questionnaire-publication-question-ids-upgrade-only \
     -maxdepth 1 -type f -name '*.sql' | wc -l | tr -d ' ')\" -eq 1"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/questionnaire-publication-question-ids-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/questionnaire_publication_question_ids_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0180_questionnaire_question_ids_assert_upgrade(); ROLLBACK;' >/dev/null
questionnaire_publication_question_ids_upgrade_replay="$(
  docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
    --env MIGRATION_DIR=/tmp/questionnaire-publication-question-ids-upgrade-only \
    "${container_name}" bash /workspace/tool/postgres_migrate.sh
)"
if [[ "${questionnaire_publication_question_ids_upgrade_replay}" != \
    *'已验证 0181_questionnaire_publication_question_ids（无需重复执行）'* ]] \
  || [[ "${questionnaire_publication_question_ids_upgrade_replay}" == *'已执行 '* ]]; then
  echo '0181 migration did not skip its checksum-verified replay.' >&2
  exit 1
fi
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/questionnaire_publication_question_ids_upgrade_assert.sql \
  --command='BEGIN; SELECT public.fixture_0180_questionnaire_question_ids_assert_upgrade(); ROLLBACK;' >/dev/null
printf '%s\n' "${questionnaire_publication_question_ids_upgrade_replay}"
echo '0180→0181 new spaced question ID rejection without writes, old definition/replay and checksum replay: passed.'

echo '验证 0181→0182 report calendar v2 cutoff precision, archived report/receipt and checksum replay.'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/management_report_week_v2_cutoff_upgrade_seed.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/report-week-v2-cutoff-upgrade-only && \
   cp /workspace/backend/database/migrations/0182_management_report_week_v2_cutoff_precision.sql \
     /tmp/report-week-v2-cutoff-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/report-week-v2-cutoff-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
for report_cutoff_upgrade_pass in first checksum; do
  if [[ "${report_cutoff_upgrade_pass}" == checksum ]]; then
    report_cutoff_upgrade_replay="$(
      docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
        --env MIGRATION_DIR=/tmp/report-week-v2-cutoff-upgrade-only \
        "${container_name}" bash /workspace/tool/postgres_migrate.sh
    )"
    if [[ "${report_cutoff_upgrade_replay}" != \
      *'已验证 0182_management_report_week_v2_cutoff_precision（无需重复执行）'* ]] \
      || [[ "${report_cutoff_upgrade_replay}" == *'已执行 '* ]]; then
      echo '0182 migration did not skip its checksum-verified replay.' >&2
      exit 1
    fi
    printf '%s\n' "${report_cutoff_upgrade_replay}"
  fi
  docker exec "${container_name}" psql \
    -U postgres -d "${personal_target_pair_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 \
    --file=/workspace/backend/database/fixtures/shared/management_report_week_v2_cutoff_upgrade_assert.sql \
    --command='BEGIN; SELECT public.fixture_0181_management_report_week_v2_cutoff_assert_upgrade(); ROLLBACK;' >/dev/null
done
echo '0181→0182 exact calendar v2 cutoffs, archived channel report/receipt and checksum replay: passed.'

echo '验证 0182→0183 questionnaire answer values, old draft receipts and checksum replay.'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/questionnaire_answer_value_upgrade_seed.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/questionnaire-answer-value-upgrade-only && \
   cp /workspace/backend/database/migrations/0183_questionnaire_answer_value_required.sql \
     /tmp/questionnaire-answer-value-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/questionnaire-answer-value-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
for answer_value_upgrade_pass in first checksum; do
  if [[ "${answer_value_upgrade_pass}" == checksum ]]; then
    answer_value_upgrade_replay="$(
      docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
        --env MIGRATION_DIR=/tmp/questionnaire-answer-value-upgrade-only \
        "${container_name}" bash /workspace/tool/postgres_migrate.sh
    )"
    if [[ "${answer_value_upgrade_replay}" != \
      *'已验证 0183_questionnaire_answer_value_required（无需重复执行）'* ]] \
      || [[ "${answer_value_upgrade_replay}" == *'已执行 '* ]]; then
      echo '0183 migration did not skip its checksum-verified replay.' >&2
      exit 1
    fi
    printf '%s\n' "${answer_value_upgrade_replay}"
  fi
  docker exec "${container_name}" psql \
    -U postgres -d "${personal_target_pair_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 \
    --file=/workspace/backend/database/fixtures/shared/questionnaire_answer_value_upgrade_assert.sql \
    --command='BEGIN; SELECT public.fixture_0182_questionnaire_answer_value_assert_upgrade(); ROLLBACK;' >/dev/null
done
echo '0182→0183 missing answer values rejected, old facts/publication/command receipts and checksum replay: passed.'

echo '验证 0183→0184 questionnaire answer states, old draft receipts and checksum replay.'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/questionnaire_answer_state_upgrade_seed.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/questionnaire-answer-state-upgrade-only && \
   cp /workspace/backend/database/migrations/0184_questionnaire_answer_state_required.sql \
     /tmp/questionnaire-answer-state-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/questionnaire-answer-state-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
for answer_state_upgrade_pass in first checksum; do
  if [[ "${answer_state_upgrade_pass}" == checksum ]]; then
    answer_state_upgrade_replay="$(
      docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
        --env MIGRATION_DIR=/tmp/questionnaire-answer-state-upgrade-only \
        "${container_name}" bash /workspace/tool/postgres_migrate.sh
    )"
    if [[ "${answer_state_upgrade_replay}" != \
      *'已验证 0184_questionnaire_answer_state_required（无需重复执行）'* ]] \
      || [[ "${answer_state_upgrade_replay}" == *'已执行 '* ]]; then
      echo '0184 migration did not skip its checksum-verified replay.' >&2
      exit 1
    fi
    printf '%s\n' "${answer_state_upgrade_replay}"
  fi
  docker exec "${container_name}" psql \
    -U postgres -d "${personal_target_pair_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 \
    --file=/workspace/backend/database/fixtures/shared/questionnaire_answer_state_upgrade_assert.sql \
    --command='BEGIN; SELECT public.fixture_0183_questionnaire_answer_state_assert_upgrade(); ROLLBACK;' >/dev/null
done
echo '0183→0184 missing/null answer states rejected, old facts/publication/draft receipts and checksum replay: passed.'

echo '验证 0184→0185 首次发布的预期 revision、历史回执和 checksum 重跑。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file=/workspace/backend/database/fixtures/shared/questionnaire_publication_expected_revision_upgrade_seed.sql >/dev/null
docker exec "${container_name}" sh -ceu \
  "mkdir /tmp/questionnaire-publication-expected-revision-upgrade-only && \
   cp /workspace/backend/database/migrations/0185_questionnaire_publication_expected_revision.sql \
     /tmp/questionnaire-publication-expected-revision-upgrade-only/"
docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
  --env MIGRATION_DIR=/tmp/questionnaire-publication-expected-revision-upgrade-only \
  "${container_name}" bash /workspace/tool/postgres_migrate.sh
for publication_revision_upgrade_pass in first checksum; do
  if [[ "${publication_revision_upgrade_pass}" == checksum ]]; then
    publication_revision_upgrade_replay="$(
      docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
        --env MIGRATION_DIR=/tmp/questionnaire-publication-expected-revision-upgrade-only \
        "${container_name}" bash /workspace/tool/postgres_migrate.sh
    )"
    if [[ "${publication_revision_upgrade_replay}" != \
      *'已验证 0185_questionnaire_publication_expected_revision（无需重复执行）'* ]] \
      || [[ "${publication_revision_upgrade_replay}" == *'已执行 '* ]]; then
      echo '0185 migration did not skip its checksum-verified replay.' >&2
      exit 1
    fi
    printf '%s\n' "${publication_revision_upgrade_replay}"
  fi
  docker exec "${container_name}" psql \
    -U postgres -d "${personal_target_pair_upgrade_database}" \
    --no-psqlrc --set=ON_ERROR_STOP=1 \
    --file=/workspace/backend/database/fixtures/shared/questionnaire_publication_expected_revision_upgrade_assert.sql \
    --command='BEGIN; SELECT public.fixture_0184_questionnaire_revision_assert_upgrade(); ROLLBACK;' >/dev/null
done
echo '0184→0185 questionnaire publication revision, historical receipt and checksum replay: passed.'

run_questionnaire_publication_upgrade() {
  local questionnaire_baseline=$1
  local questionnaire_migration=$2
  local questionnaire_migration_dir questionnaire_upgrade_pass questionnaire_upgrade_output
  echo "验证 ${questionnaire_baseline%%_*}→${questionnaire_migration%%_*} 保留历史问卷、发布回执和 checksum 重跑。"
  docker exec "${container_name}" psql \
    -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
    --set="questionnaire_baseline=${questionnaire_baseline}" \
    --file=/workspace/backend/database/fixtures/shared/questionnaire_publication_option_ids_upgrade_seed.sql >/dev/null
  questionnaire_migration_dir="/tmp/questionnaire-id-${questionnaire_migration%%_*}"
  docker exec "${container_name}" mkdir "${questionnaire_migration_dir}"
  docker exec "${container_name}" cp "/workspace/backend/database/migrations/${questionnaire_migration}.sql" \
    "${questionnaire_migration_dir}/"
  for questionnaire_upgrade_pass in first checksum; do
    questionnaire_upgrade_output="$(
      docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
        --env MIGRATION_DIR="${questionnaire_migration_dir}" \
        "${container_name}" bash /workspace/tool/postgres_migrate.sh
    )"
    printf '%s\n' "${questionnaire_upgrade_output}"
    if [[ "${questionnaire_upgrade_pass}" == checksum && (
      "${questionnaire_upgrade_output}" != *"已验证 ${questionnaire_migration}（无需重复执行）"* \
      || "${questionnaire_upgrade_output}" == *'已执行 '*
    ) ]]; then
      echo "${questionnaire_migration} did not skip its checksum-verified replay." >&2
      exit 1
    fi
    docker exec "${container_name}" psql \
      -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
      --set="questionnaire_baseline=${questionnaire_baseline}" --set="questionnaire_migration=${questionnaire_migration}" \
      --file=/workspace/backend/database/fixtures/shared/questionnaire_publication_option_ids_upgrade_assert.sql >/dev/null
    docker exec "${container_name}" psql \
      -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
      --file="/workspace/backend/database/fixtures/${questionnaire_migration}.sql" >/dev/null
  done
  echo "${questionnaire_baseline%%_*}→${questionnaire_migration%%_*} questionnaire publication, historical receipt and checksum replay: passed."
}

questionnaire_baseline='0185_questionnaire_publication_expected_revision'
for questionnaire_migration in \
  0186_questionnaire_publication_option_ids \
  0187_questionnaire_publication_id_whitespace \
  0188_questionnaire_publication_display_text; do
  run_questionnaire_publication_upgrade "${questionnaire_baseline}" "${questionnaire_migration}"
  questionnaire_baseline="${questionnaire_migration}"
done

echo '验证 0188→0189 保留历史文本答案、草稿、回执和 checksum 重跑。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --set=seed_0188_text_answer_history=1 \
  --file=/workspace/backend/database/fixtures/0189_questionnaire_text_answer_whitespace.sql >/dev/null
docker exec "${container_name}" mkdir /tmp/questionnaire-text-answer-upgrade
docker exec "${container_name}" cp /workspace/backend/database/migrations/0189_questionnaire_text_answer_whitespace.sql \
  /tmp/questionnaire-text-answer-upgrade/
for text_answer_pass in first checksum; do
  text_answer_output="$(
    docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
      --env MIGRATION_DIR=/tmp/questionnaire-text-answer-upgrade \
      "${container_name}" bash /workspace/tool/postgres_migrate.sh
  )"
  printf '%s\n' "${text_answer_output}"
  if [[ "${text_answer_pass}" == checksum && (
    "${text_answer_output}" != *'已验证 0189_questionnaire_text_answer_whitespace（无需重复执行）'* \
    || "${text_answer_output}" == *'已执行 '*
  ) ]]; then
    echo '0189 migration did not skip its checksum-verified replay.' >&2
    exit 1
  fi
  docker exec "${container_name}" psql \
    -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
    --file=/workspace/backend/database/fixtures/shared/questionnaire_text_answer_whitespace_upgrade.sql >/dev/null
  docker exec "${container_name}" psql \
    -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
    --file=/workspace/backend/database/fixtures/0189_questionnaire_text_answer_whitespace.sql >/dev/null
done
echo '0188→0189 questionnaire text answers, historical receipt and checksum replay: passed.'

echo '验证 0189→0190 出版说明与历史回执。'
run_questionnaire_publication_upgrade 0189_questionnaire_text_answer_whitespace \
  0190_questionnaire_publication_note_whitespace
run_questionnaire_publication_upgrade 0190_questionnaire_publication_note_whitespace \
  0191_questionnaire_number_unit_whitespace

echo '验证 0191→0192 保留历史接触修订原因、回执和 checksum 重跑。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --set=seed_0191_reason_history=1 \
  --file=/workspace/backend/database/fixtures/0192_contact_revision_reason_whitespace.sql >/dev/null
docker exec "${container_name}" mkdir /tmp/contact-revision-reason-upgrade
docker exec "${container_name}" cp /workspace/backend/database/migrations/0192_contact_revision_reason_whitespace.sql \
  /tmp/contact-revision-reason-upgrade/
for revision_reason_pass in first checksum; do
  revision_reason_output="$(
    docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
      --env MIGRATION_DIR=/tmp/contact-revision-reason-upgrade \
      "${container_name}" bash /workspace/tool/postgres_migrate.sh
  )"
  printf '%s\n' "${revision_reason_output}"
  if [[ "${revision_reason_pass}" == checksum && (
    "${revision_reason_output}" != *'已验证 0192_contact_revision_reason_whitespace（无需重复执行）'* \
    || "${revision_reason_output}" == *'已执行 '*
  ) ]]; then
    echo '0192 migration did not skip its checksum-verified replay.' >&2
    exit 1
  fi
  docker exec "${container_name}" psql \
    -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
    --file=/workspace/backend/database/fixtures/shared/contact_revision_reason_whitespace_upgrade.sql >/dev/null
  docker exec "${container_name}" psql \
    -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
    --file=/workspace/backend/database/fixtures/0192_contact_revision_reason_whitespace.sql >/dev/null
done
echo '0191→0192 contact revision reasons, historical receipt and checksum replay: passed.'

echo '验证 0192→0193 保留历史渠道说明、回执和 checksum 重跑。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --set=seed_0192_channel_history=1 \
  --file=/workspace/backend/database/fixtures/0193_contact_channel_detail_whitespace.sql >/dev/null
docker exec "${container_name}" mkdir /tmp/contact-channel-detail-upgrade
docker exec "${container_name}" cp /workspace/backend/database/migrations/0193_contact_channel_detail_whitespace.sql \
  /tmp/contact-channel-detail-upgrade/
for channel_detail_pass in first checksum; do
  channel_detail_output="$(
    docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
      --env MIGRATION_DIR=/tmp/contact-channel-detail-upgrade \
      "${container_name}" bash /workspace/tool/postgres_migrate.sh
  )"
  printf '%s\n' "${channel_detail_output}"
  if [[ "${channel_detail_pass}" == checksum && (
    "${channel_detail_output}" != *'已验证 0193_contact_channel_detail_whitespace（无需重复执行）'* \
    || "${channel_detail_output}" == *'已执行 '*
  ) ]]; then
    echo '0193 migration did not skip its checksum-verified replay.' >&2
    exit 1
  fi
  docker exec "${container_name}" psql \
    -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
    --file=/workspace/backend/database/fixtures/shared/contact_channel_detail_whitespace_upgrade.sql >/dev/null
  docker exec "${container_name}" psql \
    -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
    --file=/workspace/backend/database/fixtures/0193_contact_channel_detail_whitespace.sql >/dev/null
done
echo '0192→0193 contact channel details, historical receipt and checksum replay: passed.'

echo '验证 0193→0194 保留接触时间历史和回执，并按时刻比较更正。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --set=seed_0193_time_history=1 \
  --file=/workspace/backend/database/fixtures/0194_contact_revision_time_equivalence.sql >/dev/null
docker exec "${container_name}" mkdir /tmp/contact-revision-time-upgrade
docker exec "${container_name}" cp /workspace/backend/database/migrations/0194_contact_revision_time_equivalence.sql \
  /tmp/contact-revision-time-upgrade/
for revision_time_pass in first checksum; do
  revision_time_output="$(
    docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
      --env MIGRATION_DIR=/tmp/contact-revision-time-upgrade \
      "${container_name}" bash /workspace/tool/postgres_migrate.sh
  )"
  printf '%s\n' "${revision_time_output}"
  if [[ "${revision_time_pass}" == checksum && (
    "${revision_time_output}" != *'已验证 0194_contact_revision_time_equivalence（无需重复执行）'* \
    || "${revision_time_output}" == *'已执行 '*
  ) ]]; then
    echo '0194 migration did not skip its checksum-verified replay.' >&2
    exit 1
  fi
  docker exec "${container_name}" psql \
    -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
    --set=check_0193_time_history=1 \
    --file=/workspace/backend/database/fixtures/0194_contact_revision_time_equivalence.sql >/dev/null
done
echo '0193→0194 contact time equivalence, historical receipts and checksum replay: passed.'

echo '验证 0194→0195 保留多选原顺序和回执，并按选项集合比较更正。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --set=seed_0194_choice_history=1 \
  --file=/workspace/backend/database/fixtures/0195_contact_revision_multichoice_equivalence.sql >/dev/null
docker exec "${container_name}" mkdir /tmp/contact-revision-choice-upgrade
docker exec "${container_name}" cp /workspace/backend/database/migrations/0195_contact_revision_multichoice_equivalence.sql \
  /tmp/contact-revision-choice-upgrade/
for revision_choice_pass in first checksum; do
  revision_choice_output="$(
    docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
      --env MIGRATION_DIR=/tmp/contact-revision-choice-upgrade \
      "${container_name}" bash /workspace/tool/postgres_migrate.sh
  )"
  printf '%s\n' "${revision_choice_output}"
  if [[ "${revision_choice_pass}" == checksum && (
    "${revision_choice_output}" != *'已验证 0195_contact_revision_multichoice_equivalence（无需重复执行）'* \
    || "${revision_choice_output}" == *'已执行 '*
  ) ]]; then
    echo '0195 migration did not skip its checksum-verified replay.' >&2
    exit 1
  fi
  docker exec "${container_name}" psql \
    -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
    --set=check_0194_choice_history=1 \
    --file=/workspace/backend/database/fixtures/0195_contact_revision_multichoice_equivalence.sql >/dev/null
done
echo '0194→0195 contact multi-choice equivalence, historical receipts and checksum replay: passed.'

echo '验证 0195→0196 保留旧快照和回执，区分缺省可选字段和真实值变更。'
docker exec "${container_name}" psql \
  -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --set=seed_0195_optional_history=1 \
  --file=/workspace/backend/database/fixtures/0196_contact_revision_optional_fields.sql >/dev/null
docker exec "${container_name}" mkdir /tmp/contact-revision-optional-upgrade
docker exec "${container_name}" cp /workspace/backend/database/migrations/0196_contact_revision_optional_fields.sql \
  /tmp/contact-revision-optional-upgrade/
for revision_optional_pass in first checksum; do
  revision_optional_output="$(
    docker exec --env DATABASE_URL="${personal_target_pair_upgrade_url}" \
      --env MIGRATION_DIR=/tmp/contact-revision-optional-upgrade \
      "${container_name}" bash /workspace/tool/postgres_migrate.sh
  )"
  printf '%s\n' "${revision_optional_output}"
  if [[ "${revision_optional_pass}" == checksum && (
    "${revision_optional_output}" != *'已验证 0196_contact_revision_optional_fields（无需重复执行）'* \
    || "${revision_optional_output}" == *'已执行 '*
  ) ]]; then
    echo '0196 migration did not skip its checksum-verified replay.' >&2
    exit 1
  fi
  docker exec "${container_name}" psql \
    -U postgres -d "${personal_target_pair_upgrade_database}" --no-psqlrc --set=ON_ERROR_STOP=1 \
    --set=check_0195_optional_history=1 \
    --file=/workspace/backend/database/fixtures/0196_contact_revision_optional_fields.sql >/dev/null
done
echo '0195→0196 contact optional fields, historical receipts and checksum replay: passed.'

echo '第一次执行 migration：从空库建立全部 schema。'
run_migrations

echo '第二次执行 migration：验证历史 checksum，禁止重复执行。'
run_migrations

echo '验证 schema、函数与最小权限。'
run_sql_files \
  "${container_name}" \
  "${test_database}" \
  "${repository_root}/backend/database/checks" \
  '/workspace/backend/database/checks' \
  'verify_*.sql' \
  'check'

echo '运行可回滚 synthetic fixture。'
run_sql_files \
  "${container_name}" \
  "${test_database}" \
  "${repository_root}/backend/database/fixtures" \
  '/workspace/backend/database/fixtures' \
  '[0-9][0-9][0-9][0-9]_*.sql' \
  'fixture'

echo '验证 fresh schema 上 hex project UUID 的真实 original-region release 与 exact replay。'
docker exec "${container_name}" psql -U postgres -d "${test_database}" \
  --no-psqlrc --set=ON_ERROR_STOP=1 \
  --set=original_region_project_id=f2458ab8-c322-4abc-8def-74bd3f9b34c0 \
  --command='BEGIN;' \
  --file=/workspace/backend/database/fixtures/shared/original_region_report_project_uuid_seed.sql \
  --command='ROLLBACK;'

echo "用真实 Backend adapter 对账 PostgreSQL（${backend_image}）。"
docker run \
  --rm \
  --network "container:${container_name}" \
  --mount "type=bind,src=${repository_root},dst=/source,readonly" \
  --mount 'type=volume,dst=/work' \
  --workdir /work \
  --env DATABASE_URL="${database_url}" \
  --env CURRENT_CITY_RUNTIME_FIXTURE=/source/backend/database/fixtures/0059_runtime_authorized_management_current_city_report_snapshot_read.sql \
  --env INTEREST_RUNTIME_FIXTURE=/source/backend/database/fixtures/0064_runtime_authorized_management_interest_report_snapshot_read.sql \
  --env ORIGINAL_REGION_RUNTIME_FIXTURE=/source/backend/database/fixtures/0070_runtime_authorized_management_original_region_report_snapshot_read.sql \
  --env FOLLOW_UP_CONSENT_RATIO_RUNTIME_FIXTURE=/source/backend/database/fixtures/0077_runtime_authorized_management_follow_up_consent_ratio_snapshot_read.sql \
  --env INTEREST_DIRECTORY_FIXTURE=/source/backend/database/fixtures/0065_authorized_management_interest_report_snapshot_directory.sql \
  --env ORIGINAL_REGION_DIRECTORY_FIXTURE=/source/backend/database/fixtures/0071_authorized_management_original_region_report_snapshot_directory.sql \
  --env FOLLOW_UP_CONSENT_RATIO_DIRECTORY_FIXTURE=/source/backend/database/fixtures/0079_runtime_authorized_management_follow_up_consent_ratio_snapshot_directory.sql \
  --env ORGANIZATION_CREATION_FIXTURE=/source/backend/database/fixtures/0084_organization_creation.sql \
  --env OWNER_TRANSFER_FIXTURE=/source/backend/database/fixtures/0086_organization_owner_transfer.sql \
  --env ORGANIZATION_DIRECTED_ACCOUNT_INVITATION_FIXTURE=/source/backend/database/fixtures/0087_organization_directed_account_invitation.sql \
  --env ORGANIZATION_DIRECTORY_FIXTURE=/source/backend/database/fixtures/0089_organization_directory.sql \
  --env ORGANIZATION_DELETION_RECOVERY_DIRECTORY_FIXTURE=/source/backend/database/fixtures/0101_organization_deletion_recovery_directory.sql \
  --env ORGANIZATION_MEMBERSHIP_SELF_LEAVE_FIXTURE=/source/backend/database/fixtures/0090_organization_membership_self_leave.sql \
  --env ORGANIZATION_SHAREABLE_JOIN_LINK_FIXTURE=/source/backend/database/fixtures/0092_organization_shareable_join_link.sql \
  --env ORGANIZATION_SHAREABLE_JOIN_APPLICATION_SUBMIT_FIXTURE=/source/backend/database/fixtures/0093_organization_shareable_join_application_submit.sql \
  --env ORGANIZATION_SHAREABLE_JOIN_APPLICATION_APPROVAL_FIXTURE=/source/backend/database/fixtures/0094_organization_shareable_join_application_approval.sql \
  --env ORGANIZATION_SHAREABLE_JOIN_APPLICATION_DIRECTORY_FIXTURE=/source/backend/database/fixtures/0099_organization_shareable_join_application_directory.sql \
  --env ORGANIZATION_PROJECT_MEMBERSHIP_ASSIGNMENT_FIXTURE=/source/backend/database/fixtures/0096_organization_project_membership_assignment.sql \
  --env ORGANIZATION_DELETION_IDENTITY_BRIDGES_FIXTURE=/source/backend/database/fixtures/0104_organization_deletion_identity_bridges.sql \
  "${backend_image}" \
  bash -lc \
    'mkdir -p backend/server backend/database/fixtures &&
     cp /source/backend/server/package.json \
        /source/backend/server/package-lock.json \
        /source/backend/server/tsconfig.json \
        backend/server/ &&
     cp -R /source/backend/server/src /source/backend/server/test \
        backend/server/ &&
     cp -R /source/backend/database/fixtures/shared \
        backend/database/fixtures/ &&
     cd backend/server &&
     npm ci --ignore-scripts &&
     npm run build &&
     node --enable-source-maps --test \
       dist/test/contact-location-evidence.integration.js \
       dist/test/organization-creation.integration.js \
       dist/test/organization-directory.integration.js \
       dist/test/organization-deletion-recovery-directory.integration.js \
       dist/test/organization-directed-account-invitations.integration.js \
       dist/test/organization-membership-self-leave.integration.js \
       dist/test/organization-shareable-join-links.integration.js \
       dist/test/organization-shareable-join-applications.integration.js \
       dist/test/organization-shareable-join-application-directory.integration.js \
       dist/test/organization-owner-transfer.integration.js \
       dist/test/organization-project-membership-assignment.integration.js \
       dist/test/organization-project-membership-assignment-http.integration.js \
       dist/test/organization-deletion-lifecycle.integration.js \
       dist/test/organization-join-project-assignment-http.integration.js \
       dist/test/personal-current-relationship-stage.integration.js \
       dist/test/personal-relationship-stage-change-summary.integration.js \
       dist/test/personal-follow-up-consent-ratio.integration.js \
       dist/test/personal-follow-up-consent-opt-in.integration.js \
       dist/test/personal-target-csv-import.integration.js \
       dist/test/personal-target-pii-export.integration.js \
       dist/test/personal-target-merge-projection.integration.js \
       dist/test/management-current-city-report-snapshots.integration.js \
       dist/test/management-current-city-report-snapshot-directory.integration.js \
       dist/test/management-interest-report-snapshots.integration.js \
       dist/test/management-interest-report-snapshot-directory.integration.js \
       dist/test/management-original-region-report-snapshots.integration.js \
       dist/test/management-original-region-report-snapshot-directory.integration.js \
       dist/test/management-follow-up-consent-ratio-report-snapshots.integration.js \
       dist/test/management-follow-up-consent-ratio-snapshot-directory.integration.js'

echo '用独立数据库会话验证并发不变量。'
# Concurrency scripts commit their synthetic rows, and the later pg_dump keeps
# them. Fixture files run again after restore, so concurrency and rollback
# fixtures must use non-overlapping synthetic primary-key namespaces.
while IFS= read -r concurrency_script; do
  tool_file="$(basename "${concurrency_script}")"
  docker exec \
    --env DATABASE_URL="${database_url}" \
    "${container_name}" \
    bash "/workspace/tool/${tool_file}"
done < <(
  find "${repository_root}/tool" \
    -maxdepth 1 \
    -type f \
    -name 'verify_*_concurrency.sh' \
    -print \
    | LC_ALL=C sort
)

echo '确认 migration runner 会拒绝被改写的历史文件。'
docker exec "${container_name}" bash -lc \
  "mkdir /tmp/edited-migrations && \
   cp /workspace/backend/database/migrations/*.sql /tmp/edited-migrations/ && \
   printf '\n-- synthetic checksum drift\n' >> \
     /tmp/edited-migrations/0001_bootstrap.sql"
if docker exec \
  --env DATABASE_URL="${database_url}" \
  --env MIGRATION_DIR=/tmp/edited-migrations \
  "${container_name}" \
  bash /workspace/tool/postgres_migrate.sh \
  >/dev/null 2>&1; then
  echo 'migration runner 错误接受了被修改的历史文件。' >&2
  exit 1
fi
echo 'checksum 漂移已按预期被拒绝。'

echo '导出 schema，恢复到没有源 cluster roles 的独立 PostgreSQL 容器。'
docker exec "${container_name}" pg_dump \
  "${database_url}" \
  --format=custom \
  --schema=app_data \
  --schema=app_private \
  --schema=app_migrations \
  --file=/tmp/tongxingzhe.dump
restore_temporary_directory="$(mktemp -d)"
docker cp \
  "${container_name}:/tmp/tongxingzhe.dump" \
  "${restore_temporary_directory}/tongxingzhe.dump"
docker run \
  --detach \
  --rm \
  --name "${restore_container_name}" \
  --env POSTGRES_USER=postgres \
  --env POSTGRES_PASSWORD=postgres \
  --env POSTGRES_DB="${restore_database}" \
  --health-cmd="pg_isready -U postgres -d ${restore_database}" \
  --health-interval=1s \
  --health-timeout=5s \
  --health-retries=30 \
  "${postgres_image}" >/dev/null
restore_container_started=1
restore_health_status='starting'
for _ in $(seq 1 45); do
  restore_health_status="$(
    docker container inspect \
      --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}starting{{end}}' \
      "${restore_container_name}"
  )"
  if [[ "${restore_health_status}" == 'healthy' ]]; then
    break
  fi
  if [[ "${restore_health_status}" == 'unhealthy' ]]; then
    echo '恢复 PostgreSQL 容器健康检查失败。' >&2
    docker logs "${restore_container_name}" >&2
    exit 1
  fi
  sleep 1
done
if [[ "${restore_health_status}" != 'healthy' ]]; then
  echo '等待恢复 PostgreSQL 容器就绪超时。' >&2
  docker logs "${restore_container_name}" >&2
  exit 1
fi
docker exec "${restore_container_name}" mkdir -p /workspace/backend /workspace/tool
docker cp \
  "${repository_root}/backend/database" \
  "${restore_container_name}:/workspace/backend/database"
docker cp \
  "${repository_root}/tool/postgres_prepare_restore_roles.sh" \
  "${restore_container_name}:/workspace/tool/postgres_prepare_restore_roles.sh"
docker cp \
  "${restore_temporary_directory}/tongxingzhe.dump" \
  "${restore_container_name}:/tmp/tongxingzhe.dump"
docker exec \
  --env DATABASE_URL="postgresql://postgres:postgres@127.0.0.1:5432/${restore_database}" \
  "${restore_container_name}" \
  bash /workspace/tool/postgres_prepare_restore_roles.sh
docker exec "${restore_container_name}" pg_restore \
  --username=postgres \
  --dbname="${restore_database}" \
  --exit-on-error \
  /tmp/tongxingzhe.dump

run_sql_files \
  "${restore_container_name}" \
  "${restore_database}" \
  "${repository_root}/backend/database/checks" \
  '/workspace/backend/database/checks' \
  'verify_*.sql' \
  'restore check'
run_sql_files \
  "${restore_container_name}" \
  "${restore_database}" \
  "${repository_root}/backend/database/fixtures" \
  '/workspace/backend/database/fixtures' \
  '[0-9][0-9][0-9][0-9]_*.sql' \
  'restore fixture'

echo 'PostgreSQL Docker 测试全部通过。'

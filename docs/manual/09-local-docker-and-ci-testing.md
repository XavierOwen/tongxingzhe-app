# 第 9 章：在本机、Docker 与 CI 中运行测试

## 1. 这一章解决什么

本章是测试操作入口。它说明测试在哪里运行、每条命令证明什么，以及失败后先检查哪里。

读者不需要有 Docker 使用经验。仓库提供一个脚本来建立临时 PostgreSQL、运行测试和删除容器。脚本不连接 production，也不要求本机安装 `psql`。

测试为什么要分层，以及 Red-Green、回归测试和真实设备证据的含义，见[第 2 章](02-testing-and-change-workflow.md)。本章只处理准备环境和执行命令。

## 2. 先建立运行模型

本项目的测试分布在三个运行位置：

```text
开发电脑
├── Flutter 与 Dart：格式、静态分析、SQLite、Widget、同步和工具测试
├── Node.js：Backend TypeScript 检查和 HTTP／命令合同测试
└── Docker daemon
    ├── 源 PostgreSQL 16 容器：空库重建、权限、fixture、Backend 对账、并发和 dump
    ├── Node 24 容器：编译并运行真实 Backend→PostgreSQL adapter 对账
    └── 恢复 PostgreSQL 16 容器：预置 cluster roles 后恢复和复验

GitHub Actions
├── 重复 Flutter、Backend 和 PostgreSQL 检查
└── 分别在 Linux、macOS 和 Windows runner 构建六个平台；Linux 另运行隔离的无 keyring GTK 探针
```

Flutter 的设备数据库是 Drift／SQLite。它随 `flutter test` 在测试进程中运行。PostgreSQL 是 Backend 的共享事务数据库。两者不是同一个数据库，也不能用一边的测试代替另一边。

Linux 的额外检查复用现有 platform job，不增加长期 runner。真实 GTK UI 复制的 JSON 必须证明缺少 Secret Service 时敏感存储保持禁用，且本轮 Documents 未生成数据库。它不使用 fake-store，也不验证可用 keyring 的成功路径；隔离方法和验收边界见[第 8 章](08-promotion-target-directory-and-pii.md#用模拟器预检离线-pii)。

### 2.1 Docker 中的三个基本名词

| 名词 | 含义 | 本项目中的例子 |
| --- | --- | --- |
| image（镜像） | 建立容器的只读模板 | `postgres:16`、`node:24-bookworm` |
| container（容器） | 从镜像启动的隔离进程和文件系统 | 源 PostgreSQL、Node 24 一次性容器和 `-restore` PostgreSQL |
| database（数据库） | PostgreSQL 进程中的一个逻辑数据库 | `tongxingzhe_test` |

删除两个临时 PostgreSQL 容器及其匿名 volume 会删除其中的测试数据库。Node 24 容器也会在命令结束后删除。这是预期行为。测试只使用 synthetic 数据；脚本不配置命名持久 volume，也不公开 PostgreSQL 端口。PostgreSQL 镜像会为数据目录自动创建匿名 volume。

### 2.2 PostgreSQL 容器与 Supabase 本地栈不是同一项

本章的自动 Docker 套件启动 `postgres:16`，并用一次性 `node:24-bookworm` 容器执行 Backend→PostgreSQL 对账。它验证 migration、SQL 权限、fixture、Backend bridge、并发和备份恢复，不启动 Supabase Auth、Mailpit 或其他 Supabase 服务。

普通 Flutter、Widget 和管理报告客户端改动不需要本地 Supabase 栈。只有改动或验证 Supabase 登录接线、注册确认邮件、密码恢复、会话回调、本地 Auth／JWKS 或 Mailpit 时，才需要 Supabase CLI 的本地 Docker 栈。当前仓库尚未把这套环境接入自动 runner；具体状态和替代验证见 [Supabase Auth 六平台 Spike](../spikes/supabase-auth-six-platform.md)。

若没有实际运行本地 Supabase 或隔离 staging，不得把 fake 身份测试、PostgreSQL Docker 通过或 App build 写成“Supabase 认证集成已通过”。这些证据只能分别证明客户端状态、数据库合同或平台可编译。

## 3. 第一次准备开发电脑

所有命令都从仓库根目录运行。先确认当前目录：

```bash
pwd
git status -sb
```

### 3.1 安装工具

本地工具版本应尽量接近 [CI 配置](../../.github/workflows/ci.yml)：

- Flutter `3.44.2`，Dart 随 Flutter 提供；
- Node.js `24` 和 npm；
- Git；
- Docker Desktop，或 Linux 上的 Docker Engine。

Docker 的系统安装步骤见 [Docker 官方安装入口](https://docs.docker.com/get-started/get-docker/)。Linux 使用者若要免 `sudo` 运行 Docker，应先阅读 [Docker 官方 Linux 安装后说明](https://docs.docker.com/engine/install/linux-postinstall/)。把用户加入 `docker` group 等同授予较高的本机权限，不应在共享机器上盲目执行。

### 3.2 验证工具可用

```bash
flutter --version
dart --version
node --version
npm --version
docker version
docker info
```

`docker version` 应同时显示 Client 和 Server。若 `docker info` 报 daemon 不可用，请先启动 Docker Desktop 或 Docker Engine。

### 3.3 安装仓库依赖

```bash
flutter pub get
npm --prefix backend/server ci
```

`npm ci` 按 lockfile 安装 Backend 依赖。依赖变化不明确时，不要用 `npm install` 顺手改写 lockfile。

## 4. 日常完整检查

普通 Flutter 或文档改动先执行这组命令：

```bash
dart format --output=none --set-exit-if-changed \
  lib test integration_test test_driver tool
dart analyze
flutter test --no-pub
dart run tool/check_production_boundary.dart
dart run tool/check_markdown_links.dart
```

Backend 发生变化时再执行：

```bash
npm --prefix backend/server run check
npm --prefix backend/server test
```

PostgreSQL migration、bridge、索引、授权、fixture 或 Backend store 发生变化时，再执行 Docker 数据库套件：

```bash
./tool/run_postgres_tests_in_docker.sh
```

`--no-pub` 表示测试使用已经解析的 Flutter 依赖。首次检出仓库或 `pubspec.lock` 变化后，应先运行 `flutter pub get`。

### Android release 的网络权限与插件生成（Issue #399）

Android main manifest 必须声明 normal `INTERNET` permission；debug／profile 的声明不会进入 release。它允许既有 HTTPS identity／Backend transport 使用网络，不增加 dangerous permission、权限弹窗或 cleartext policy。`test/tool/android_release_network_permission_test.dart` 检查 main 声明，删除该声明实际 RED、补回后 GREEN。

检查正式 main entry 的 release 编译与 APK 权限：

```bash
flutter build apk --release
"$ANDROID_SDK_ROOT/build-tools/36.0.0/aapt" dump permissions \
  build/app/outputs/flutter-apk/app-release.apk
```

aapt 路径须按本机 build-tools 版本调整；权限输出应包含 `android.permission.INTERNET`。不要用 debug APK 代替 release permission 证据。

本地 Flutter 3.44.2 在先跑 tests／独立 pub get 后执行 `build apk --release --no-pub`，可能复用含 integration_test 的非 release Java registrant。Gradle release classpath 排除该 dev plugin，导致 `IntegrationTestPlugin` 找不到。
SDK code 明确显示 `--no-pub` 也跳过 release tooling 重生成。正常 `flutter build apk --release` 实际恢复成功，不需改 Java、SDK、依赖、接受 license 或清 host cache。

本次新 release APK 经 aapt 确认有 INTERNET，但仍用仓库既有 Android Debug signing。编译、permission 和本地回归不是上架签名、真实 Auth、网络服务可用性或生产部署证明。CI Android job 当前编译 debug；精确 head 的九项绿灯不能替代上述本地 release 核验。

## 5. 怎样选择较小的目标测试

开发时先运行最接近改动的测试。目标测试通过后，提交前仍要运行完整检查。

| 改动范围 | 先运行 | 提交前增加 |
| --- | --- | --- |
| 一个 Dart 模块 | 对应的单个 `*_test.dart` | `dart analyze` 和全部 Flutter tests |
| Widget 或页面流程 | 对应 Widget test | 全部 Flutter tests |
| Drift schema 或 migration | 本地 migration test | Drift 生成文件比较和全部 Flutter tests |
| Backend TypeScript | Backend check 和相关 test | 全部 Backend tests |
| PostgreSQL | Docker 数据库套件 | PR 上的 PostgreSQL CI |
| Markdown | Markdown 链接检查 | 相关代码测试和 CI |
| 平台工程 | 当前平台 build | PR 上的六平台 build |

只运行一个 Flutter 测试文件：

```bash
flutter test --no-pub test/features/contact_revision/contact_revision_screen_test.dart
```

只运行 Drift 升级测试：

```bash
flutter test --no-pub test/data/local_database_migration_test.dart
```

只运行一个已编译的 Backend 测试文件：

```bash
npm --prefix backend/server run build
node --test backend/server/dist/test/sync-command.test.js
```

### 5.1 验证七十二小时离线对象资料

这项功能同时改动 Flutter、设备安全存储接缝和 Backend 响应。开发时可先运行以下目标测试：

```bash
flutter test --no-pub test/privacy
flutter test --no-pub test/app_session/app_session_test.dart
flutter test --no-pub test/targets/offline_promotion_target_gateway_test.dart
flutter test --no-pub \
  test/features/targets/promotion_target_directory_page_test.dart

npm --prefix backend/server run build
node --test backend/server/dist/test/promotion-targets.test.js
```

`test/privacy` 使用可控 fake 模拟安全存储成功、损坏、删除失败和并发。它也检查普通 Drift 锁不含对象 PII。这证明业务合同，但不证明某个平台的 Keychain、Credential Store 或 keyring 已在真实设备运行。

只修改七十二小时离线缓存时，目标开发循环不需要启动 Docker。若改动资料保留、匿名化、对象分配或服务端关系，必须运行第 6 节的 Docker 套件。

真实平台验收必须在目标设备上启动正式 App。启动探针需要完成写入、精确读回和删除，随后还要验证联网取得对象、结束进程、断网重启、只读显示、到期锁定与重新联网。只完成 `flutter build` 或上述 fake 测试时，应把平台结果写成 `build only` 或 `runtime pending`。

若单个测试通过而完整测试失败，应按完整测试的失败处理。单个测试只能缩短开发反馈时间。

### 5.2 验证资料保留与匿名化

这项功能同时改动 Flutter、Backend、PostgreSQL migration、权限和独立会话并发脚本。先运行快速测试：

```bash
flutter test --no-pub \
  test/targets/http_promotion_target_gateway_test.dart \
  test/targets/offline_promotion_target_gateway_test.dart \
  test/features/targets/promotion_target_directory_page_test.dart

npm --prefix backend/server run build
node --test backend/server/dist/test/promotion-targets.test.js
```

随后必须运行完整 Docker 套件：

```bash
./tool/run_postgres_tests_in_docker.sh
```

不要只在已有数据库上执行 `0020` fixture。完整脚本还会从空库应用 migration、检查 runtime 最小权限、启动两个独立会话争用同一对象、制造 checksum 漂移，并在恢复库重跑全部 check 和 fixture。第一次使用 Docker 时，继续按第 6.1 至 6.4 节操作；不需要先安装 PostgreSQL 或学习容器网络。

### 5.3 验证私人周计划

私人周计划同时包含 Widget、HTTP 合同、Backend trusted context 和 PostgreSQL 周期计算。开发时先运行短反馈测试：

```bash
flutter test --no-pub \
  test/plans/drift_personal_planning_cache_test.dart \
  test/features/plans/personal_action_plan_panel_test.dart \
  test/plans/http_personal_action_plan_gateway_test.dart

npm --prefix backend/server run build
node --test backend/server/dist/test/personal-action-plans.test.js
```

只运行这些测试不能证明时区边界和数据库权限。随后运行：

```bash
./tool/run_postgres_tests_in_docker.sh
```

看到 `fixture：0021_personal_action_plans.sql` 表示脚本正在检查私人计划。该 fixture 会验证美国夏令时切换周只有 167 小时、后续设置在下一周期生效、边界采用半开区间、mutation 可安全重放，以及另一位用户不能读取计划。Docker 脚本还会在恢复库再次运行相同 fixture。

### 5.4 验证 Flutter 管理报告浏览

管理报告浏览页只消费已经交付的管理项目、快照目录和单份读取端点。开发页面或 HTTP adapter 时，先运行：

```bash
flutter test --no-pub \
  test/management_reports/http_management_report_gateway_test.dart \
  test/features/management_reports/management_report_browser_view_model_test.dart \
  test/features/management_reports/management_report_browser_test.dart \
  test/app/app_dependencies_test.dart \
  test/app/tongxingzhe_app_test.dart
```

这组测试不需要启动 Docker。它用可控响应检查 Bearer token、`401` 单次刷新、严格报告合同、项目切换、迟到响应、320 px、200% 字号、键盘焦点和屏幕阅读器语义。

如果改动只在 Flutter 层，提交前运行第 4 节的完整 Flutter 检查即可。若同时改动 6M、6N、6L 的 Backend store、PostgreSQL bridge、权限、访问审计或 fixture，则还必须运行：

```bash
./tool/run_postgres_tests_in_docker.sh
```

只修改 6AI 的 Flutter 导出读取时，再加入导出 gateway 测试：

```bash
flutter test --no-pub \
  test/management_reports/http_management_report_export_gateway_test.dart \
  test/management_reports/http_management_report_gateway_test.dart
```

这组测试使用内存 HTTP 响应和 canonical UTF-8 golden bytes，不会在电脑上创建报告文件，也不需要
Docker。通过表示 Flutter 能严格验证服务端响应；它不表示浏览器已下载、原生平台已保存、系统分享
可用或用户已经打开文件。后续平台交付必须分别运行对应 adapter、平台 build 和必要的运行时验收。

只修改 6AJ 的 Web 下载 delivery 或两阶段 UI 时，运行：

```bash
flutter test --no-pub \
  test/management_reports/management_report_export_delivery_test.dart \
  test/features/management_reports/management_report_browser_view_model_test.dart \
  test/features/management_reports/management_report_browser_test.dart \
  test/l10n/app_strings_test.dart
flutter test --no-pub --platform chrome \
  test/management_reports/management_report_export_delivery_web_test.dart
flutter build web --release
```

这些命令不需要 Docker。第一条在内存中检查准备、下载请求、重试、迟到响应、非 Web unavailable、
双语文案和辅助功能；它不会在电脑上创建文件。第二条在 Headless Chrome 中拦截真实 Blob 和临时链接，
对账 bytes、MIME、文件名、链接移除和 object URL 延后回收，并把浏览器版本写入测试日志。测试会阻止
默认保存动作，因此只证明浏览器收到了正确的下载请求，不证明文件已保存。第三条编译真正的 Web
adapter，能发现条件导入或浏览器 API 的编译错误，但不会自动点击下载。

2026-08-14 的本地证据使用 `HeadlessChrome/150.0.0.0`：测试捕获文件名
`management-report.json`、MIME `application/json; charset=utf-8` 和 bytes
`[0, 1, 2, 127, 128, 255]`，并确认临时链接已移除、object URL 在 click 后回收。这个证据没有执行
浏览器保存动作，也不能替代其他浏览器或五个原生平台的验收。若要声称某个浏览器实际生成了文件，
还要在该浏览器中完成保存后的文件对账，并另行记录浏览器版本、文件名、MIME 和 bytes。

只修改 Slice 6AK 的规范区域跨版本映射合同时，不需要 Flutter、浏览器或真机。第一次使用 Docker 时，
确认 Docker Desktop 已启动，然后从仓库根目录运行：

```bash
./tool/run_postgres_tests_in_docker.sh
```

脚本会自动发现 0053 migration、结构与权限 check、可回滚 fixture 和确定性并发脚本；随后还会导出
测试数据库，在第二个 PostgreSQL 16 容器恢复并重复 check 与 fixture。看到
`0053_canonical_region_version_mappings`、`verify_canonical_region_version_mappings.sql` 和
`verify_canonical_region_version_mapping_concurrency.sh` 均执行成功，才表示这张数据库合同已通过。

这套测试不连接 production，不需要 Supabase 账号，也不使用真实区域或接触资料。通过只证明 synthetic
已发布树、精确内容指纹、幂等、冲突拒绝、追加不可变和最小权限；它不证明现实区域对应关系正确，
也不表示 production current 区域报告、HTTP、Flutter 或六平台运行时已经交付。完整原理和单项命令见
[第 11 章](11-management-metrics-and-privacy.md#slice-6ak-如何固定跨版本区域映射证据)。

只修改 Slice 6AL 的私有管理区域归属 resolver 时，不需要 Flutter、浏览器、Supabase 账号或真机。第一次
使用 Docker 时，确认 Docker Desktop 已启动，然后从仓库根目录运行：

```bash
./tool/run_postgres_tests_in_docker.sh
```

脚本会自动发现 0054 migration、结构与权限 check、synthetic fixture 和 dump／restore。通过必须同时
证明 reader role 的最小权限、`original` 与显式 `current` 目标树、坐标唯一／零命中／歧义状态、6AK
region-only mapping、`not_reportable` 和无敏感输出。脚本通过不表示报告截止点已经选定，也不表示生产区域
报告、完整网格、互补隐藏、授权、HTTP、Flutter 或真机运行时已经交付。

0054 使用无登录、无成员的 `tongxingzhe_region_attribution_reader` 作为 resolver owner。schema dump 不
包含 PostgreSQL cluster roles；恢复库会先由 `tool/postgres_prepare_restore_roles.sh` 幂等创建该 reader，
再恢复函数 owner 和权限。这样可以发现只在源数据库角色存在时才暴露的 owner／ACL 错误。

如果只需要在已经运行的测试库检查 0054，先运行 migration，再按以下顺序执行：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_management_region_attribution.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0054_management_region_attribution.sql
```

这些命令只使用 synthetic 来源、树、边界、坐标和指纹。它们不读取 current selection，不选择报告截止点，
也不连接 production。手工通过只能证明当前 SQL 合同和权限矩阵，不证明维护者外部证据、真实区域等价或
生产区域报告已经验收。

第一次使用 Docker 时，从第 6.1 节开始操作。Docker 套件证明数据库授权、最小访问审计、撤权并发和恢复后合同；Flutter synthetic 测试证明客户端状态与显示规则。两类证据不能互相替代。

只修改 Slice 6AM 的报告截止区域目标树上下文时，不需要 Flutter、Backend、浏览器、Supabase 账号或真机。
第一次使用 Docker 时，先启动 Docker Desktop，再从仓库根目录运行：

```bash
./tool/run_postgres_tests_in_docker.sh
```

脚本会自动运行 0055 migration、结构与权限 check、synthetic fixture、checksum、并发脚本和 dump／restore。
它验证历史 selection 是否按可信 cutoff 固定、migration baseline 的观察下界、publication 与 resolver 的共享
事务锁、reader 最小权限和恢复库 owner／ACL。看到 `0055_management_report_region_target_context`、
`verify_management_report_region_target_context.sql`、`verify_management_report_region_target_context_concurrency.sh`
均通过，才表示本切片的数据库证据齐全。通过不表示生产区域报告、区域聚合、6AL 以外的客户端入口或真实区域
维护审核已经完成。完整原理见[管理指标与隐私章节](11-management-metrics-and-privacy.md#slice-6am-按报告截止点固定区域目标树上下文)。

如果只检查已经运行的测试库，先确认 `DATABASE_URL` 指向专用 synthetic 数据库，再按顺序执行：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_management_report_region_target_context.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0055_management_report_region_target_context.sql
./tool/verify_management_report_region_target_context_concurrency.sh
```

这些命令只使用 synthetic selection history 和已发布树。手工通过表示当前 resolver 的返回合同、权限和锁语义
成立，不表示真实报告已经生成。并发脚本会提交自己的测试行，普通 fixture 会回滚；不要把测试库当作生产库。

只修改 Slice 6AN 的私有 current 城市报告合同时，也使用同一个 Docker 入口：

```bash
./tool/run_postgres_tests_in_docker.sh
```

不需要先创建容器、数据库或 PostgreSQL 用户。runner 会自动发现 0056 migration、check、fixture 和
`verify_management_current_city_report_concurrency.sh`，并在恢复库重复 check 与 fixture。6AN 新增的无登录
reader role 也由恢复准备脚本建立；若忘记这一步，源容器可能通过，但跨 cluster restore 会因 owner 不存在而失败。

只在已有专用测试库调试 6AN 时，按顺序运行：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_management_current_city_report.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0056_management_current_city_report.sql
./tool/verify_management_current_city_report_concurrency.sh
```

check 检查固定定义、函数形状、最小列权限和旧渠道发布隔离；fixture 检查两期完整城市网格、归属状态、三项
primary 阈值和互补隐藏；并发脚本检查区域树 publication 和报告执行的两种锁顺序。三者不能互相替代。
通过仍只表示 DB-only synthetic 合同成立，不表示生产快照、HTTP、Flutter、导出、真实区域或外部事实攻击已验收。

### 6AO：验证 current 城市报告快照与发布 lineage

6AO 在 6AN 候选之上增加私有的受保护快照和独立区域发布 lineage。它复用通用不可变 snapshot storage，
但不复用渠道 v2 的 provenance、16 格校验、读取、目录或导出。数据库会重新验证 `release_management_reports`，
派生可信项目报告时区 revision、`data_cutoff_utc` 和 6AM target context；target tuple、时区 revision、定义、
期间或网格上下文漂移时失败关闭。

validator／pair comparison 固定 report、metric、dimension、view、granularity、
query fingerprint、privacy、source scope、期间、watermark、target context 和完整 cells；unavailable、额外字段、
错误 identity、错误 tuple、缺失／重复／乱序网格和期间错误都失败关闭。被阻断的尝试只保存不含 protected document、
cells、来源、贡献者、隐藏前值和 PII 的最小 evidence。

首次成功发布建立唯一 baseline，后续成功发布链接前一 snapshot。相同 request 和固定上下文精确幂等，不新增
snapshot 或 attempt。same／earlier cutoff、无共享期间、共享值／隐私变化和其他上下文漂移都返回稳定 blocked reason。
snapshot 与 attempt 只追加，不能 UPDATE 或 DELETE。runtime、`PUBLIC` 和区域维护身份不能执行发布、读取区域
provenance 或直接写区域表。retention 和 warehouse 不属于本 Slice。

零基础读者可以把 Docker 理解成一次性测试环境：它会启动隔离的 PostgreSQL 容器，运行迁移和 synthetic 数据，
结束后清理容器，不会修改生产数据库。先安装并启动 Docker Desktop，再从仓库根目录运行：

```bash
./tool/run_postgres_tests_in_docker.sh
```

runner 会在源库自动发现 0057 migration、结构与权限 check、fixture 和
`verify_management_current_city_report_snapshot_lineage_concurrency.sh`，并验证 migration checksum。dump／restore 后，
恢复库只重跑 check 和 fixture。成功证据应同时覆盖：有效和无效 6AN 文档、首个唯一 baseline、前一 snapshot 链接、精确幂等、
same／earlier cutoff、无共享期间、共享期间／城市值变化、target tuple／时区 revision 漂移失败关闭、
`release_management_reports` 重检、通用快照存储复用、独立区域 attempt／provenance、value-free blocked attempt、
snapshot／attempt 不可改删、角色读写边界，以及旧渠道 v2/read/directory/export 继续拒绝区域文档。
最后一项由 runner 自动重跑既有 trusted release、authorized read、directory 和 export 的 check／fixture 证明，
不是由 0057 fixture 单独替代旧合同测试。

如果只调试已经运行的专用测试库，不要把命令指向 production，按以下顺序运行：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_management_current_city_report_snapshot_lineage.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0057_management_current_city_report_snapshot_lineage.sql
./tool/verify_management_current_city_report_snapshot_lineage_concurrency.sh
```

check、fixture 和并发脚本不能互相替代。通过只表示 DB-only synthetic 快照和 lineage 合同成立，不表示 HTTP、
Flutter、UI、读取、目录、导出、retention、warehouse、真实区域证据、生产调度或外部事实攻击已经验收。

### 6AW：验证管理兴趣报告快照与独立发布 lineage

6AW 在 6AV 的十格 count-only 兴趣合同之上增加私有的不可变快照和独立 release lineage。它复用通用 snapshot
storage，但不复用 channel 的 16 格 claim／provenance，也不复用 current-city 的区域 provenance。validator 固定
`previous/current × interest_level 0..4` 十格、6AV 的报告定义和隐私状态；`displayed` 只能是受保护整数，
`suppressed` 必须是 JSON `null`。

对没有用过 Docker 的读者，Docker 可以理解成一次性测试环境：它启动一个隔离的 PostgreSQL 容器，向容器内运行
migration 和 synthetic fixture，结束后删除容器。它不会连接 production，也不会把 fixture 写入真实项目。第一次运行：

1. 安装 Docker Desktop 并打开它。等待 Docker Engine 完全启动。
2. 打开 Terminal，进入同行者 APP 的仓库根目录：

   ```bash
   cd "$(git rev-parse --show-toplevel)"
   ```

   如果提示当前目录不是 Git 仓库，先用 `cd` 进入你 pull 下来的项目目录。
3. 确认 Docker 同时有 Client 和 Server：

   ```bash
   docker version
   ```

   只有 Client 没有 Server 时，Docker Desktop 仍未就绪；不要继续运行数据库测试。
4. 从仓库根目录运行完整套件：

   ```bash
   ./tool/run_postgres_tests_in_docker.sh
   ```

runner 会在源库按完整 migration 顺序运行，并自动发现 0062 的兴趣 snapshot lineage 结构／权限 check、synthetic fixture 和并发脚本，再验证
checksum。dump／restore 后，恢复库只重跑 check 和 fixture。预期证据包括：合法与拒绝的 6AV 文档、唯一 baseline、相同 request 的精确
幂等、稳定滚动和 `previous_snapshot_id`、same／earlier cutoff、无共享期间、共享期间内的兴趣格值／隐私变化、定义／period definition／boundary／网格／
query／privacy／source／时区 revision 漂移的稳定 blocked reason、value-free blocked attempt、通用 snapshot storage
复用、独立 request claim／provenance、snapshot／attempt／claim 不可改删和最小 ACL。runner 还应证明旧 channel、
current-city 与 6AV 合同没有回归。成功时命令退出码为 `0`；不要只看某一行输出而忽略末尾的 exit code。

如果已有专用 PostgreSQL 测试库，也可以单独调试。先确认地址是本机测试库，不是 production：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_management_interest_report_snapshot_lineage.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0062_management_interest_report_snapshot_lineage.sql
./tool/verify_management_interest_report_snapshot_lineage_concurrency.sh
```

check、fixture 和并发脚本不能互相替代。已有测试库含有旧数据时，应建立新的专用库或重新运行一次性 Docker 容器，
不要删除 production 数据，也不要把 synthetic fixture 当作业务数据。

常见问题：

- `Cannot connect to the Docker daemon`：打开 Docker Desktop，等待 Engine 就绪，再运行 `docker version`。
- `psql: command not found`：本机没有 PostgreSQL 客户端，使用 Docker runner，不要改用 production 连接。
- checksum 失败：不要编辑已执行的 migration；保留输出并改用干净测试容器核对。
- fixture 或 check 失败：保留首次失败输出，先检查 migration 顺序、分支和数据库地址，不要为了通过而降低隐私条件。
- Docker 下载超时或磁盘不足：检查网络、Docker Desktop 磁盘空间和容器状态。

这些检查只证明 DB-only synthetic 快照、claim／provenance 隔离、lineage 不变量、并发行为和 ACL 在当前 PostgreSQL
实现中成立。它们不证明 Backend HTTP、runtime bridge、Flutter、Drift、读取、目录、导出、生产发布调度、真实账号、
Apple／Android／iOS／macOS／Windows／Linux／Web 真人平台运行或真机证据，也不构成形式化不可重识别保证。

### 6AX：验证授权兴趣快照读取

6AX 只在 private PostgreSQL 中读取一份明确指定的 6AW 兴趣快照。它重新验证
`view_anonymous_analytics`，检查 0062 interest request claim、approved release attempt、空 `reason_codes` 和完整
snapshot lineage（包括 `source_change_sequence` source watermark），再运行 6AV interest document validator。它不增加 runtime bridge、HTTP、目录、Flutter、导出或真人平台
验收。

第一次使用 Docker 时：

1. 打开 Docker Desktop，等待 Docker Engine 完成启动。
2. 打开 Terminal，进入仓库根目录：

   ```bash
   cd "$(git rev-parse --show-toplevel)"
   ```

3. 确认 Docker 同时显示 Client 和 Server：

   ```bash
   docker version
   ```

4. 运行完整 PostgreSQL 套件：

   ```bash
   ./tool/run_postgres_tests_in_docker.sh
   ```

runner 按文件名自动发现 0063 migration、private read check、synthetic fixture 和
`verify_authorized_management_interest_report_snapshot_read_concurrency.sh`。它还执行 checksum、dump／restore，并在没有源
cluster roles 的恢复库只重跑 check 和 fixture，不重新执行 migration。恢复库不重跑并发脚本，因为并发脚本会提交 synthetic 行；重跑它会把
同一批并发写入再次导入恢复库。

通过时应同时看到以下证据：

- 合法读取和重复读取保持完整的 `previous/current × interest_level 0..4` 十格；
- unknown／cross-project 返回 `not_found`，没有正文；
- same-project channel、current-city、legacy、blocked 或缺失／漂移 provenance 返回 `untrusted_provenance`，没有正文；
- active、撤权、过期、release-only 和无项目成员请求失败关闭且不写 audit；
- audit 不含 `protected_report`、cells、`value_count`、贡献者、contact、来源或 PII，且 UPDATE／DELETE 被拒绝；
- read-first 与 revoke-first 并发结果符合授权锁；旧 channel、current-city、6AV 和 6AW 检查继续通过。

如果只调试已有专用 PostgreSQL 测试库，先确认它不是 production。并发脚本会提交固定 `6d*` synthetic 行；每次运行请使用
新建的空测试库，重复运行前先重建该测试库，否则固定主键会按预期冲突。

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_authorized_management_interest_report_snapshot_read.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0063_authorized_management_interest_report_snapshot_read.sql
./tool/verify_authorized_management_interest_report_snapshot_read_concurrency.sh
```

这些命令只使用 synthetic 数据。check、fixture 和并发脚本不能互相替代。Docker 通过只证明当前 PostgreSQL 的 private
authorization、interest provenance、失败关闭、value-free audit、并发和 ACL；它不证明 runtime、HTTP、Flutter、导出、生产
发布、真实账号、六平台运行或形式化不可重识别保证。

### 6AY：验证管理兴趣快照 runtime bridge

6AY 把 0063 private read 接到 Backend runtime。它不增加 HTTP route。调用方必须已经得到 Backend 验证的 external `issuer + subject`，
并提供显式 project UUID 和 snapshot UUID。

bridge 只用 exact `issuer + subject` 匹配现有且 active 的 identity。它不 trim、bootstrap、创建账号、读取 `SessionContext` 或接受内部用户、
capability、时区、截止点、期间、筛选和 SQL。bridge 使用 `SECURITY DEFINER` 和 `search_path = pg_catalog`，只调用
`app_private.read_authorized_management_interest_report_snapshot_v1(uuid, uuid, uuid)`。runtime 只有 bridge `EXECUTE`，没有
`app_private` schema usage，也不能读取用户、identity、snapshot、provenance 或 audit 表。

Backend adapter 只执行一次固定参数化 SQL。strict parser 检查 0063 的固定 root keys、状态、reason code、project／snapshot 绑定和 6AX 十格
protected report。它只接受固定 cell 顺序、合法 count 和 `suppressed = null`，拒绝额外字段、PII、其他 report family 和错误 project。它只把
`42501` 映射为 typed `forbidden`。HTTP status mapping 不属于本切片。

没有用过 Docker 时，先把它看成一次性测试环境。Docker Desktop 提供 Docker Engine。runner 启动隔离的 PostgreSQL 和 Node 容器，使用
synthetic 数据运行测试，最后删除容器。它不连接 production。

1. 打开 Docker Desktop，等待 Engine 完成启动。
2. 在仓库根目录运行：

   ```bash
   ./tool/run_postgres_tests_in_docker.sh
   ```

runner 自动发现 0064 migration、check 和 fixture，并显式运行第八条 Backend integration：
`management-interest-report-snapshots.integration.ts`。它还运行 0063 read/revoke 并发、checksum 和 dump／restore。
恢复库只重跑 check 和 fixture，不重新执行 migration，也不重跑会提交 synthetic 行的并发脚本。

如果只调试专用测试库，先确认 `DATABASE_URL` 不是 production。并发脚本会提交 synthetic 行，所以每次运行都使用新的空库：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_runtime_authorized_management_interest_report_snapshot_read.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0064_runtime_authorized_management_interest_report_snapshot_read.sql
cd backend/server
npm ci --ignore-scripts
npm run build
DATABASE_URL="$DATABASE_URL" \
INTEREST_RUNTIME_FIXTURE=../../backend/database/fixtures/0064_runtime_authorized_management_interest_report_snapshot_read.sql \
node dist/test/management-interest-report-snapshots.integration.js
```

fixture 证明数据库 identity、project／snapshot、0063 状态和 runtime ACL。integration 证明真实 Node adapter 的一次 bridge 调用和 strict JSON
对账。通过只证明 DB-only runtime bridge 合同，不证明 HTTP、Flutter、目录、导出、生产身份提供方、真实账号或六平台运行时。

### 6AZ：验证管理兴趣快照 HTTP 读取

6AZ 只把 6AY store 接到一个固定的只读 HTTP GET：

```text
GET /v1/projects/:projectId/management-interest-report-snapshots/:snapshotId
```

handler 先验证 Bearer token，再检查两个 UUID、query、GET body 和 store。认证失败时，其他输入即使无效，也先返回 `401`。认证通过后，
handler 只调用 6AY store，不使用 `SessionContext`、通用 reader、current-city reader、private schema 或客户端 SQL。

成功响应保留 6AX protected report，并返回 `access_event_id` 和 `snapshot_id`。`403`、`404`、`409` 和 `503` 使用固定错误 code；`404` 和
`409` 可以带不含报告值的 `access_event_id`。所有响应使用 JSON 和 `Cache-Control: no-store`。HTTP 层不重新执行 6AX／6AY 授权，
也不修改报告数据。

#### 为什么 6AZ 不新增数据库测试

6AY 已经验证 PostgreSQL bridge、ACL、parser、审计、并发、checksum 和 restore。6AZ 只增加 HTTP handler、route 和 production composition。
它使用已有的 6AY store 接口，不增加 migration、check、fixture 或新的数据库状态。因此，HTTP 测试可以用 synthetic identity 和 fake store
独立运行，避免重复建立数据库合同。

没有用过 Docker 时，仍可以运行完整套件。Docker 是一次性测试环境：runner 启动隔离的 PostgreSQL 和 Node 容器，使用 synthetic 数据，
完成后删除容器。它不连接 production。

1. 打开 Docker Desktop，等待 Docker Engine 就绪。
2. 在仓库根目录运行：

   ```bash
   ./tool/run_postgres_tests_in_docker.sh
   ```

CI 仍运行既有 6AY PostgreSQL suite。它继续自动发现 0064 migration、check 和 fixture，运行 interest runtime integration、既有并发、checksum
和 dump／restore。6AZ 不会让 runner 多出一个数据库步骤。

如果只修改 6AZ HTTP 文件，最小验证集是不启动 Docker 的 Backend 检查和测试：

```bash
cd backend/server
npm ci --ignore-scripts
npm run check
npm test
```

这些命令证明认证顺序、固定 route、wire mapping、错误脱敏、Promise gate 和 `no-store`。Docker 证据仍只证明既有 DB-only 6AY 合同，
不证明 Flutter、导出、缓存、离线、生产身份、真实账号或真人平台运行时。

### 6BA：验证管理兴趣快照 metadata-only 目录

6BA 为 6AW interest snapshot 增加独立的 metadata-only directory。它不复用 0035 channel directory 或 0060 current-city directory。
数据库重新验证 `view_anonymous_analytics`，只列出 approved interest provenance。目录最多返回 20 项，按
`data_cutoff_utc`、`released_at_utc` 和 `snapshot_id` 降序排列。第一项只是排序结果，不表示 current、latest、最新有效或未被取代。

目录的固定 HTTP 入口是：

```text
GET /v1/projects/:projectId/management-interest-report-snapshots
```

目录响应只含 `access_event_id`、`project_id` 和 metadata-only `snapshots`。每项只含 snapshot ID、固定 report ID／version、报告时区、
data cutoff 和发布时间。响应不含报告格、suppressed 前值、来源、贡献者或 PII。数据库目录 audit 也不保存 snapshot ID 或 metadata。

#### 用 Docker 运行完整测试

如果没有使用过 Docker，可以把它理解成一次性测试环境。Docker Desktop 提供 Docker Engine。测试 runner 启动隔离的 PostgreSQL 和 Node
容器，使用 synthetic 数据运行 migration、check、fixture、integration 和并发测试，然后删除容器。它不连接 production，也不会修改 production
数据。

1. 打开 Docker Desktop，等待 Engine 完成启动。
2. 在仓库根目录确认当前目录：

   ```bash
   cd "$(git rev-parse --show-toplevel)"
   ```

3. 确认 Docker 同时显示 Client 和 Server：

   ```bash
   docker version
   ```

4. 运行完整套件：

   ```bash
   ./tool/run_postgres_tests_in_docker.sh
   ```

runner 会按 migration 文件名发现 0065 migration、directory check 和 fixture，并运行独立的 interest directory concurrency script、Backend
directory integration、checksum 和 dump／restore。恢复库只重跑 check 和 fixture，不重新执行 migration，也不重跑会提交 synthetic 行的并发脚本。
6BA 的 integration 必须读取自己的 interest directory fixture，不能读取 current-city integration 使用的
`CURRENT_CITY_RUNTIME_FIXTURE`。

#### 只调试专用 PostgreSQL 测试库

先确认 `DATABASE_URL` 不是 production。并发脚本会提交 synthetic 行，所以每次运行都使用新的空测试库。重复运行前先重建测试库，否则固定
主键冲突是预期结果。

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_authorized_management_interest_report_snapshot_directory.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0065_authorized_management_interest_report_snapshot_directory.sql
./tool/verify_authorized_management_interest_report_snapshot_directory_concurrency.sh
```

这些步骤分别检查 function signature、owner、`SECURITY DEFINER`、固定 search path、最小 ACL、approved interest provenance、撤权、跨项目、
空目录、20 项上限、稳定排序、value-free audit、audit 不可变和 runtime 不能直接调用 private function。check、fixture 和并发脚本不能互相
替代。

#### Backend directory integration 和 HTTP 测试

Backend adapter integration 应在自己的 transaction 中建立 synthetic identity、项目和快照，结束时回滚。它必须严格解析固定 root/item keys，
拒绝额外字段、重复项、乱序项、非法时间戳和超过 20 项。若单独运行编译后的 integration，使用该测试声明的 interest directory fixture 变量，
不要传入 current-city fixture。

从 `backend/server` 运行无数据库的 Backend 测试：

```bash
cd backend/server
npm ci --ignore-scripts
npm run check
npm test
```

测试覆盖认证先于 project UUID、query、GET body 和 store，固定 collection route、400／403／503 映射、错误脱敏、Promise gate、strict
metadata parser 和 `no-store`。这些测试证明 HTTP 和 adapter 合同。Docker 测试证明 PostgreSQL 合同；两者都不证明 Flutter、导出、缓存、离线、
生产身份、真实账号或六平台运行时。

管理报告发布端点同时改动 Backend 和 PostgreSQL bridge。开发时先运行：

```bash
npm --prefix backend/server run build
node --test backend/server/dist/test/management-report-release.test.js

./tool/run_postgres_tests_in_docker.sh
```

Backend 测试检查认证优先、精确 JSON、稳定错误和单 statement store；Docker 套件检查真实身份映射、固定报告、发布能力、幂等、撤权／时区并发以及 dump／restore。两者都不证明生产成员已经获得发布能力，也不等同于运行了自动发布调度。

只读离线计划缓存复用现有 `db_app_settings`，没有修改 Drift schema，因此不需要生成新的 Drift snapshot。`drift_personal_planning_cache_test.dart` 在测试进程的内存 SQLite 中检查 scope 隔离、远端空值、损坏缓存、仅网络故障回退，以及 `401/403` 后清除。只修改这层缓存时不需要启动 Docker；改动 Backend 或 PostgreSQL 周期函数时仍必须运行 Docker 套件。

### 6BE：验证渠道管理报告快照 replacement ledger

6BE 只在 private PostgreSQL 中登记已有 6J trusted-v2 渠道快照之间的直接 replacement 关系。它不生成新快照，不修改快照内容，也不改变目录、授权读取、HTTP、导出或 Flutter。
两份快照必须属于同一项目、report、version、query fingerprint、reporting time zone 和 release lineage。新快照的 cutoff 和发布时间必须晚于旧快照。
登记原因只允许 `late_accepted_data`、`contact_revision` 和 `contact_void`。分析定义修正和跨版本取代留给后续独立合同。
登记会在等待请求、项目和 lineage 锁后重新确认 `release_management_reports` 与 trusted-v2 provenance。

生命周期查询对可信渠道快照只返回快照 ID、`active`／`superseded` 状态和直接 replacement ID；未知或不可信来源返回 value-free `not_found`。
它不返回报告正文、cells、隐藏前值、来源、贡献者、地点、授权关系或 PII。
每份旧快照最多一个直接 replacement，每份新快照最多一个 predecessor。关系可以向前形成链，但不能自链接、循环或分叉。关系和最小审计追加不可变，不能 UPDATE 或 DELETE。
该切片不处理物理删除、tombstone、恢复期或 retention。current-city、interest 和 original-region 快照不复用本合同。

#### 第一次用 Docker 运行 6BE

Docker 是一次性测试环境。runner 会启动隔离的 PostgreSQL 和 Node 容器，使用 synthetic 数据，结束后清理容器。它不连接 production，也不会修改真实项目。

1. 打开 Docker Desktop，等待 Docker Engine 完成启动。
2. 在 Terminal 中进入仓库根目录：

   ```bash
   cd "$(git rev-parse --show-toplevel)"
   ```

3. 确认 Docker 同时有 Client 和 Server：

   ```bash
   docker version
   ```

   如果只显示 Client，没有 Server，先启动 Docker Desktop 或 Docker Engine。
4. 运行完整套件：

   ```bash
   ./tool/run_postgres_tests_in_docker.sh
   ```

runner 会按 migration 顺序发现 0067 migration、structural check、fixture 和 replacement concurrency script。
它还会运行 checksum、dump／restore，并在恢复库只重跑 check 和 fixture，不重新执行 migration。恢复库不重跑并发脚本，因为并发脚本会提交 synthetic 行。

成功输出应覆盖：两份合法同项目 channel trusted-v2 快照、三项登记原因 allowlist、链式 replacement、`active`／`superseded` 查询、同 request 精确幂等、载荷漂移、
跨项目和跨 report family 拒绝、legacy／blocked／未知 provenance、stale head、自链接、分叉、循环、倒序时间、旧快照字节不变、value-free 结果、
追加不可变、最小 ACL、竞争登记和撤权锁顺序。命令退出码必须为 `0`。

6BE 的三个并发 holder 通过 FIFO 保持事务，只有观察到指定 PostgreSQL 会话在精确 advisory key 上等待后才提交。轮询间隔不是授权窗口，不用固定 sleep 猜测先后；失败时关闭 FIFO 并停止本次客户端及包装器子进程。

Issue #389 的受控复现把 revoke-first waiter 启动延迟 4 秒：旧 3 秒 holder 提前提交并使检查误报，新脚本仍先观察等待再提交。最终 forbidden 和零 replacement 不变量不变；这证明测试调度修复，不是生产授权故障或权限改动。

#### 只调试专用 PostgreSQL 测试库

先确认 `DATABASE_URL` 指向专用测试库，不要指向 production。并发脚本会写入 synthetic 行，因此每次运行使用新的空测试库。

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_management_report_snapshot_replacements.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0067_management_report_snapshot_replacements.sql
./tool/verify_management_report_snapshot_replacements_concurrency.sh
```

check、fixture 和并发脚本不能互相替代。不要为了通过测试降低 provenance、授权、链或隐私条件。
Docker 通过只证明当前 PostgreSQL 中的 replacement ledger、授权锁、value-free 结果、不可变约束和 ACL。
它不证明新报告已经生成，不证明目录、读取、HTTP、导出、Flutter、生产身份、删除或 retention，也不证明 Android、iOS、macOS、Windows、Linux 或 Web 真人平台运行时。

### 6BN：验证原始区域快照更正版取代 lineage

6BN 与 6BE 使用不同的 replacement 合同。6BN 只登记两份已经通过 6BG 的 original-region approved snapshot 之间的直接 replacement，不生成新
snapshot，也不复用 6BE 的渠道 replacement ledger。两份快照必须属于同一 project、report／version、query fingerprint、privacy、source scope、
报告时区 revision、期间、release lineage 和精确的 `source_tree_version + source_content_fingerprint`。新快照的 cutoff 和发布时间都必须更晚。replacement
在管理报告共享的 value-free request UUID ledger 中使用独立 family claim；它与 release 共用 request lock，因此同一 UUID 无论先用于哪一方都不能被另一方复用。

登记原因只允许 `late_accepted_data`、`contact_revision` 和 `contact_void`。关系和最小 audit 追加且不可变；每份旧快照最多有一个直接 replacement，
每份新快照最多有一个 predecessor。请求与 lineage 锁取得后，数据库会再次确认发布记录和 provenance。相同 request UUID 与 canonical payload 精确幂等，
载荷漂移失败关闭。生命周期结果只返回 snapshot ID、`active`／`superseded` 和直接 replacement ID，不返回报告格、source、贡献者、地点、隐藏前值或 PII。

本切片只证明 DB-only、value-free 的关系合同。它不处理 current-city、interest 或其他 report family，不做分析定义／跨版本更正，不生成 snapshot，
也不增加 runtime、HTTP、Flutter、目录、导出、缓存、离线、分享、删除、tombstone、retention、备份清除、parent／overlap、warehouse 或真人平台验收。

#### 第一次运行 Docker

没有用过 Docker 也可以按以下步骤操作。Docker Desktop 提供一个临时 PostgreSQL 测试环境；runner 使用 synthetic 数据，不连接 production，结束时清理容器。

1. 打开 Docker Desktop，等待 Docker Engine 显示正在运行。
2. 打开 Terminal，进入仓库根目录：

   ```bash
   cd "$(git rev-parse --show-toplevel)"
   ```

3. 确认 Docker 同时有 Client 和 Server：

   ```bash
   docker version
   ```

   如果只显示 Client，没有 Server，先启动 Docker Desktop，再重复此命令。
4. 运行完整 PostgreSQL 测试：

   ```bash
   ./tool/run_postgres_tests_in_docker.sh
   ```

runner 会按 migration 顺序发现 0072 migration、structural check、rollback fixture 和 replacement concurrency script，然后运行 checksum 与 dump／restore。
恢复库只重跑 check 和 fixture，不重新执行 migration；不会重跑会提交 synthetic 行的并发脚本。完整通过只表示 synthetic PostgreSQL 的 6BN 合同通过。

成功输出应覆盖合法同项目 original-region 快照、独立 replacement family claim、release／replacement UUID 双向互斥、专用 provenance、同 source-tree tuple、后续 cutoff／发布时间、原因 allowlist、
`active`／`superseded` 生命周期、精确幂等、载荷漂移、跨项目／跨 family／legacy／blocked／drift、时间倒序、自链接、分叉、循环、stale head、
旧快照不变、value-free 结果、锁后授权、最小 ACL、并发、checksum 和 restore。命令退出码必须为 `0`。

#### 只调试 6BN

并发脚本会提交 synthetic 行。先确认 `DATABASE_URL` 指向专用测试库，不要指向 production；若要重复运行，请使用新的空测试库。

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_management_original_region_report_snapshot_replacements.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0072_management_original_region_report_snapshot_replacements.sql
./tool/verify_management_original_region_report_snapshot_replacements_concurrency.sh
```

check、fixture 和并发脚本不能互相替代。Docker 通过不证明新 snapshot 已生成，不证明目录、runtime、HTTP、Flutter、导出、缓存、离线、删除、retention、
生产身份或 Android、iOS、macOS、Windows、Linux、Web 真人平台运行时。

### 6CB：验证 current-city 快照更正版取代 lineage

6CB 只登记两份已经通过 0057 的 current-city approved snapshot。它不生成 snapshot，也不复用渠道或 original-region replacement 表。两份快照必须同 project、report／version、query／privacy／source scope、报告时区 revision、期间、release lineage 和完整 target context；新 snapshot 的 cutoff／发布时间更晚，source watermark 不回退。

0080 在共享的 value-free request UUID ledger 中增加独立 current-city replacement family。release 与 replacement 共用 request lock，因此同一 UUID 无论先由哪一方使用，另一方都失败关闭。既有 lifecycle writer 通过专用 provenance seam 核对 0057 approved attempt，不直接读取 attempt ledger。

原因只允许 `late_accepted_data`、`contact_revision` 和 `contact_void`。关系和最小 audit 追加不可变；每份旧快照最多一个直接 replacement，每份新快照最多一个 predecessor。锁后撤权、载荷漂移、跨项目／family、target context 漂移、倒序、自链接、分叉、循环和 stale head 都失败关闭。生命周期只返回 snapshot ID、`active`／`superseded` 和直接 replacement ID。

#### 第一次运行 Docker

1. 打开 Docker Desktop，等待 Docker Engine 显示正在运行。
2. 在仓库根目录确认 Docker Client 和 Server 都可用：

   ```bash
   docker version
   ```

3. 运行完整 PostgreSQL 测试：

   ```bash
   ./tool/run_postgres_tests_in_docker.sh
   ```

runner 自动发现 0080 migration、structural check、rollback fixture 和 current-city replacement concurrency script。它随后验证 migration checksum，并把数据库 dump 到独立 cluster 做 restore。恢复库只重跑全部 check 和 numbered fixture（包括 rollback fixture），不重新执行 migration；不会重跑会提交 synthetic 行的并发脚本。

成功输出应覆盖 approved provenance、完整 target context、release／replacement UUID 双向互斥、active／superseded、精确幂等、稳定负例、锁后撤权、竞争 replacement、最小 ACL、checksum 和 restore。命令退出码必须是 `0`。

#### 只调试 6CB

并发脚本会提交 synthetic 行。先确认 `DATABASE_URL` 指向新的专用测试库，不要指向 production：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_management_current_city_report_snapshot_replacements.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0080_management_current_city_report_snapshot_replacements.sql
./tool/verify_management_current_city_report_snapshot_replacements_concurrency.sh
```

check、fixture 和 concurrency 不能互相替代。Docker 通过只证明 synthetic PostgreSQL 中的 replacement relation、provenance、授权锁、不可变性和 ACL；不证明新 snapshot 已生成，也不证明跨版本更正、runtime、HTTP、Flutter、目录、导出、删除、retention、生产身份或真人平台。

### 6CC：验证项目范围的去身份化地点异常读取

6CC 是 PostgreSQL 内部只读合同。它只把 active contact 当前 accepted revision 的两类地点来源列为异常：

- `pending_resolution + pending_coordinates`：有坐标，但还没有可信区域；
- `unknown + legacy_incomplete`：历史证据不足，坐标未知。

读取者必须具有独立 `view_deidentified_anomalies` capability。目录只显示 opaque ID 和最小 metadata，不显示坐标；用户明确选择一项后，详情才可显示
pending 异常的最小坐标。legacy 异常的 coordinates 始终为 `null`。组织 owner、项目管理员、分析查看或区域维护身份都不会自动获得该能力。

#### 第一次使用 Docker

Docker Desktop 会在本机启动一个隔离的 Linux 容器。这里的 PostgreSQL 只装 synthetic 测试数据，不连接 production，也不会修改真实账号或联系人。

1. 打开 Docker Desktop，等待 Docker Engine 显示正在运行。
2. 在仓库根目录确认 Client 和 Server 都可用：

   ```bash
   docker version
   ```

3. 运行完整 PostgreSQL 套件：

   ```bash
   ./tool/run_postgres_tests_in_docker.sh
   ```

runner 会依次应用 migration，运行所有 structural checks、rollback fixtures、Backend integration 和 concurrency scripts，再检查 migration checksum。
最后，它把数据库 dump 到新的 PostgreSQL cluster，只重跑全部 check 和 numbered fixture（包括 rollback fixture），证明 restore 后的角色、函数、RLS 与 ACL 仍成立；恢复库不重新执行 migration。
恢复库不重跑会提交 synthetic 行的并发脚本。

6CC 的成功证据应包括：两种精确异常 tuple、submitted／corrected current revision、20 项上限、稳定排序、目录无坐标、pending 最小坐标详情、legacy null
coordinates、unknown／cross-project／stale 等价 `not_found`、其他角色拒绝、目录／详情和撤权的双向锁顺序、value-free audit、mapping 不可改删、最小列 ACL、
checksum 和 dump／restore。完整命令退出码必须为 `0`。

#### 只调试 6CC

以下并发脚本会提交 synthetic 行。请先新建专用测试库，并再次确认 `DATABASE_URL` 不指向 production：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_authorized_management_deidentified_anomaly_read.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0081_authorized_management_deidentified_location_anomaly_read.sql
./tool/verify_authorized_management_deidentified_anomaly_read_concurrency.sh
```

structural check 证明数据库对象、owner、函数属性与 ACL；rollback fixture 证明正负例、最小输出和审计；concurrency 证明读取与撤权按照同一锁顺序线性化。
三者不能互相替代。Docker 通过不证明真实异常已存在，也不证明 correction、runtime、Backend、HTTP、Flutter、地图、导出、组织清除、生产身份、真实 PII
清除或 Android、iOS、macOS、Windows、Linux、Web 真人平台运行时。

### 6CD：验证 interest 快照 replacement lineage

0082 只登记两份 0062 interest approved snapshot 的直接 replacement。旧、新 snapshot 保持不变。共享 request ledger 使用独立 interest replacement family；release 与 replacement 共用 request lock。生命周期只返回 `active`／`superseded` 和直接 replacement ID。

从仓库根目录运行完整套件：

```bash
./tool/run_postgres_tests_in_docker.sh
```

只调试 6CD 时，先新建专用测试库，并确认 `DATABASE_URL` 不指向 production：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_management_interest_report_snapshot_replacements.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0082_management_interest_report_snapshot_replacements.sql
./tool/verify_management_interest_report_snapshot_replacements_concurrency.sh
```

check、fixture 和 concurrency 不能互相替代。完整 runner 还验证 migration checksum 和独立 dump／restore。通过只证明 synthetic DB-only interest replacement、provenance、授权锁、不可变性和 ACL；不证明 snapshot 生成、生产身份、runtime、HTTP、Flutter、目录、导出或真人平台。

### 6CE：验证后续联系同意占比快照 replacement lineage

0083 只登记两份已经通过 0075 的
`contact_target_follow_up_consent_ratio_two_periods@1` approved snapshot（`approved_baseline` 或 `approved`）之间的直接 replacement。它不生成或改写 snapshot，不改变 0074 candidate 或 0075 release。两份快照必须保持同一 project、报告定义、隐私与来源范围、报告时区 revision、期间和 release lineage；新快照的 cutoff 与发布时间必须更晚，source watermark 不得回退。

replacement 只能通过 0075 专用 provenance seam 核对 approved attempt，不能直接读取 attempt ledger，也不读取当前 6BO opt-in。停用 opt-in 不会阻止既有 approved snapshot 的合格更正登记。数据库仍须在锁后重新确认 `release_management_reports`、membership、active project、项目状态、0075 provenance 和 protected-document validator。

replacement 使用独立 consent-ratio family。replacement lineage lock 与 release lineage lock 分开。

不同 request UUID 的普通 release 和 replacement 不互相串行，只有同一 UUID 的共享 request claim 互斥。原因只允许 `late_accepted_data`、`contact_revision` 和 `contact_void`。关系和最小 audit 追加不可变，每份旧快照最多一个直接 replacement，每份新快照最多一个 predecessor。载荷漂移、跨 project／family、same／earlier cutoff、自链接、分叉、循环和 stale head 失败关闭。

#### 第一次运行 Docker

1. 打开 Docker Desktop，等待 Docker Engine 显示正在运行。
2. 从仓库根目录确认 Docker：
   ```bash
   docker version
   ```
3. 运行完整 PostgreSQL 套件：
   ```bash
   ./tool/run_postgres_tests_in_docker.sh
   ```
4. 确认输出包含 0083 migration、6CE structural check、rollback fixture、replacement concurrency、checksum、restore check 和 restore fixture，退出码为 `0`。

#### 只调试 6CE

并发脚本会提交 synthetic 行。先新建专用测试库，并确认 `DATABASE_URL` 不指向 production：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_management_follow_up_consent_ratio_snapshot_replacements.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0083_management_follow_up_consent_ratio_snapshot_replacements.sql
./tool/verify_management_follow_up_consent_ratio_snapshot_replacements_concurrency.sh
```

check 证明 migration、函数、保护文档、两个 lineage lock namespace 和 ACL 结构。fixture 证明 approved provenance、当前 opt-in 不参与更正、停用后既有 snapshot 仍可登记、value-free lifecycle 和失败关闭。并发脚本证明 replacement／revoke 锁顺序、竞争 replacement，以及 replacement／release 的同 UUID 互斥。三者不能互相替代。

完整 runner 还验证 migration checksum 和独立 dump／restore。恢复库只重跑 check 和 fixture，不重新执行 migration，也不重跑会提交 synthetic 行的并发脚本。通过只证明 synthetic DB-only consent-ratio replacement、0075 provenance、授权锁、不可变性和 ACL；不证明 snapshot 生成、runtime、HTTP、Flutter、目录、导出、缓存、删除、retention、生产身份或真人平台运行时。

### 6BO：验证组织项目后续联系同意占比 opt-in 配置

6BO 只验证组织项目的配置生命周期。它不执行后续联系同意比例候选。个人项目的 0048 配置表与组织配置表必须分开。

配置 caller 是可信内部 `app_user_id`。数据库必须重新确认活动账号、组织／项目 membership、项目状态和 `release_management_reports` capability。
`view_anonymous_analytics` 不能修改配置。每次等待 request、项目配置或授权锁后，数据库都必须再次授权。项目 status 变更触发器与 configure 共享 project lock，
因此 archive↔configure 线性化；0030 resolver 不替代归档锁。

版本记录 `enabled`、预期版本、版本号、request UUID、授权 provenance 和数据库时间。历史不可 UPDATE／DELETE。相同 request UUID 的相同 payload 精确幂等。
载荷漂移、过期版本、撤权和并发双写失败关闭。未配置和停用返回 `not_enabled`，不返回 `0 / 0` 或覆盖数。

#### 第一次运行 Docker

1. 打开 Docker Desktop，等待 Docker Engine 显示正在运行。
2. 从仓库根目录确认 Docker：
   ```bash
   docker version
   ```
3. 运行完整 PostgreSQL 套件：
   ```bash
   ./tool/run_postgres_tests_in_docker.sh
   ```
4. 确认输出包含 0073 migration、6BO check、6BO fixture、6BO concurrency、checksum、restore check 和 restore fixture，并确认退出码为 `0`。

#### 只调试 6BO

并发脚本会提交 synthetic 行。先确认 `DATABASE_URL` 指向专用测试库，不要指向 production。实现 6BO 后运行：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_management_follow_up_consent_opt_in.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0073_management_follow_up_consent_opt_in.sql
./tool/verify_management_follow_up_consent_opt_in_concurrency.sh
```

check 观察 migration、函数和 ACL 结构。fixture 调用正式函数并验证组织／个人隔离、授权、版本、幂等、停用和 value-free 结果。并发脚本用两个 PostgreSQL
会话验证配置双写与撤权锁。dump／restore 后，恢复库只重跑 check 和 fixture，不重新执行 migration，也不重跑会提交 synthetic 行的并发脚本。

这组证据只证明 synthetic PostgreSQL 的 opt-in 配置合同。它不证明后续联系同意比例已经计算，不证明报告隐私抑制、runtime、HTTP、Flutter、缓存、离线、
删除、retention、生产身份或 Android、iOS、macOS、Windows、Linux、Web 真人平台运行时。

### 6BP：验证组织项目后续联系同意占比候选

6BP 的 0074 migration 生成 private release-candidate。它只供未来 release workflow 使用，不生成 snapshot 或正式报告。
候选固定 `contact_target_follow_up_consent_ratio_two_periods@1`、`follow_up_consent_ratio@1` 和 `contact_target_link`。
候选使用两个相邻且已经结束的完整 ISO 周。数据库在读取 link 前重新确认组织／项目 membership、项目状态、`release_management_reports` capability 和 6BO opt-in。

`yes` 是分子，`yes + no` 是分母。`unknown` 计入 unanswered，`refused` 与 `not_applicable` 是独立 coverage cell。
yes、no 和每个 coverage cell 都必须满足 `N >= 10`、至少三位 contributor、贡献者不超过该 cell 总数一半。
只有 yes/no 都通过保护时才返回比例数值。任何未通过保护的值都返回 `suppressed` 和 `null`。未配置或停用时，executor 在读取 link 前返回 `not_enabled`，不返回 report、ratio 或 coverage。
`not_enabled` 表示没有当前 opt-in；`suppressed` 表示已启用但该值没有通过保护。两者都不表示零。

#### 第一次运行 Docker

1. 打开 Docker Desktop，等待 Docker Engine 显示正在运行。
2. 从仓库根目录确认 Docker：
   ```bash
   docker version
   ```
3. 运行完整 PostgreSQL 套件：
   ```bash
   ./tool/run_postgres_tests_in_docker.sh
   ```
4. 确认输出包含 0074 migration、6BP check、6BP fixture、6BP concurrency、checksum、restore check 和 restore fixture，并确认退出码为 `0`。

runner 会在源库建立专用 closed role，再运行 migration、structural check、rollback fixture、并发脚本和 checksum 检查。dump／restore 阶段先准备独立 cluster roles，
再用 `pg_restore` 重建恢复库，并只重跑 check 和 fixture。恢复库不重新执行 migration，也不重跑会提交 synthetic 行的并发脚本；同一 PostgreSQL cluster 的已有角色不能替代这项恢复验证。

#### 只调试 6BP

并发脚本会提交 synthetic 行。先确认 `DATABASE_URL` 指向专用测试库，不要指向 production。运行：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_management_follow_up_consent_ratio.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0074_management_follow_up_consent_ratio.sql
./tool/verify_management_follow_up_consent_ratio_concurrency.sh
```

check 验证 contract、`SECURITY DEFINER`、固定 search path、专用 role 和最小 ACL。fixture 验证统计单位、候选集排除、yes/no 成对保护、coverage 独立保护、`not_enabled`／`suppressed` 和 value-free 输出。
并发脚本验证 candidate 与 disable、capability revoke、membership revoke、project archive 的锁线性化。

这些命令只证明 synthetic PostgreSQL 的 private candidate 合同。它们不证明 snapshot、release、authorized read、runtime、HTTP、Backend、Flutter、Drift、UI、导出、缓存、离线、生产身份或
Android、iOS、macOS、Windows、Linux、Web 真人平台运行时，也不构成形式化不可重识别保证。

### 6BQ：验证后续联系同意占比快照发布

6BQ 的 0075 migration 把 6BP 已保护的 completed candidate 固定为不可变 snapshot。它不开放读取。专用 release writer、attempt、request claim family 和 RLS policy 把该 lineage 与渠道、区域和兴趣报告分开。

发布事务重新确认 `release_management_reports`、membership、项目状态、报告时区 revision 和 6BO opt-in，再调用 0074 executor。数据库从 `change_feed` 取得 source watermark。调用方不能提交 candidate JSON、cutoff、时区或 watermark。首份 completed candidate 建立 baseline；后续成功发布链接 predecessor。`not_enabled` 不创建 snapshot；blocked attempt 不保存 ratio、coverage 或其他候选内容。

#### 从零开始运行 Docker

1. 打开 Docker Desktop，等待 Docker Engine 运行。
2. 在仓库根目录运行 `docker version`，确认 client 和 server 都有输出。
3. 运行完整套件：
   ```bash
   ./tool/run_postgres_tests_in_docker.sh
   ```
4. 确认输出包含 0075 migration、6BQ check、6BQ fixture、6BQ concurrency、checksum、restore check 和 restore fixture，且退出码是 `0`。

runner 自动建立一次性 PostgreSQL 16 容器。fixture 在 transaction 结束时回滚；并发脚本使用另一组 synthetic UUID 并提交，以观察真实的会话竞争。dump／restore 阶段先准备 closed roles，再通过 `pg_restore` 重建独立恢复库。恢复库只重跑 check 和 fixture，不重新执行 migration，也不重跑并发脚本。

#### 只调试 6BQ

以下命令会修改指定数据库。先确认它是可以丢弃的测试库，不是 production：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_management_follow_up_consent_ratio_snapshot_lineage.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0075_management_follow_up_consent_ratio_snapshot_lineage.sql
./tool/verify_management_follow_up_consent_ratio_snapshot_lineage_concurrency.sh
```

check 观察函数、owner、RLS 和 ACL。fixture 验证 validator、baseline、successor、幂等、blocked 和不可变性。并发脚本验证同 request、同 lineage，以及 release 与停用、撤权、归档的锁顺序。这些 synthetic DB-only 证据不证明 authorized read、runtime、HTTP、Backend、Flutter、生产身份或六平台真人运行时。

### 6BR：验证后续联系同意占比快照授权读取

6BR 的 0076 migration 只读取一份明确指定的 6BQ snapshot。调用方提供内部用户、project UUID 和 snapshot UUID；数据库重新检查 `view_anonymous_analytics`，再复核 0075 claim、approved attempt、snapshot、时区 revision、cutoff、previous pointer 和 source watermark。它不会重新计算 ratio，也不会恢复 suppressed 值。

读取成功返回既有 protected report。unknown 或 cross-project UUID 返回 `not_found`；同项目但 provenance 不可信的 snapshot 返回 `untrusted_provenance`。两种失败均不返回正文。每次已授权调用写入不含 report、ratio、coverage、contact、target、contributor、原始回答或 PII 的 value-free audit。

#### 从零开始运行 Docker

1. 打开 Docker Desktop，等待 Docker Engine 运行。
2. 在仓库根目录运行 `docker version`。client 和 server 都有输出才表示 Docker 可以执行容器。
3. 运行完整套件：
   ```bash
   ./tool/run_postgres_tests_in_docker.sh
   ```
4. 确认输出包含 0076 migration、6BR check、6BR fixture、6BR concurrency、checksum、restore check 和 restore fixture，且退出码是 `0`。

runner 自动建立一次性 PostgreSQL 16 容器。fixture 在 transaction 结束时回滚；并发脚本使用独立 synthetic UUID 并提交，以观察真实的 read／revoke 竞争。dump／restore 阶段先准备既有 closed roles，再通过 `pg_restore` 重建恢复库。恢复库只重跑 check 和 fixture，不重新执行 migration，也不重跑会提交行的并发脚本。

#### 只调试 6BR

以下命令会修改指定数据库。先确认它是可丢弃的测试库，不是 production：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_authorized_management_follow_up_consent_ratio_snapshot_read.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0076_authorized_management_follow_up_consent_ratio_snapshot_read.sql
./tool/verify_authorized_management_follow_up_consent_ratio_snapshot_read_concurrency.sh
```

check 观察函数、owner、固定 search path 和 ACL。fixture 验证合法 baseline／successor、重复读取、`not_found`、`untrusted_provenance`、再次 validator、授权负例、value-free audit 和不可变性。并发脚本验证 read-first 与 revoke-first 的锁线性化。

这些 synthetic DB-only 证据只证明本地 PostgreSQL 合同。它们不证明 runtime identity bridge、HTTP、Backend、目录、Flutter、导出、生产身份或 Android、iOS、macOS、Windows、Linux、Web 真人平台运行时，也不构成形式化不可重识别保证。

### 6BS：验证后续联系同意占比快照 runtime bridge

6BS 把 0076 private read 接到 Backend runtime。调用方必须先由 Backend 验证 external identity，再把 exact `issuer + subject`、显式 project UUID 和 snapshot UUID 交给 0077 bridge。bridge 不 trim identity、不创建账号，也不自动选择 snapshot。

runtime 只有 bridge `EXECUTE`。授权、0075 provenance、6BQ validator、撤权锁和 value-free audit 仍由 0076 负责。Backend adapter 只执行一次固定参数化 SQL，并 strict parse 固定 consent-ratio report；它不能重算 ratio 或恢复 suppressed 值。

#### 从零开始运行 6BS

1. 打开 Docker Desktop，等待 Docker Engine 运行。
2. 在仓库根目录运行 `docker version`。client 和 server 都有输出后再继续。
3. 运行 Backend 合同测试：
   ```bash
   cd backend/server
   npm ci --ignore-scripts
   npm run check
   npm test
   cd ../..
   ```
4. 运行完整 PostgreSQL 套件：
   ```bash
   ./tool/run_postgres_tests_in_docker.sh
   ```
5. 确认输出包含 0077 migration、6BS check、6BS fixture、新 Backend integration、0076 read／revoke concurrency、checksum、restore check 和 restore fixture，且退出码为 `0`。

runner 自动建立一次性 PostgreSQL 16 容器。0077 fixture 在 transaction 结束时回滚。0076 并发脚本使用独立 namespace 并提交，用于验证 private read 与撤权的真实锁顺序。dump／restore 阶段先准备既有 roles，再通过 `pg_restore` 重建恢复库；恢复库只重跑 check 和 fixture，不重新执行 migration，也不重跑并发脚本。

#### 只调试 6BS

以下命令会修改指定数据库。先确认它是可丢弃的测试库：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_runtime_authorized_management_follow_up_consent_ratio_snapshot_read.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0077_runtime_authorized_management_follow_up_consent_ratio_snapshot_read.sql
```

check 验证函数签名、owner、固定 search path、exact identity body 和最小 ACL。
fixture 验证 active／unknown／inactive／release-only identity、空白变体、`completed`／`not_found`／`untrusted_provenance`、重复 value-free audit 和 runtime 直接访问拒绝。
Backend unit 验证一次 SQL、strict parser、PII 拒绝和只映射 SQLSTATE `42501`。PostgreSQL integration 以真实 runtime role 调用 bridge。

这些 synthetic 证据只证明 6BS runtime bridge 与 Backend adapter；6BS 当时不包含 HTTP，后续 6BT 单独提供 HTTP 证据。它们不证明 Flutter、生产 identity provider、
真实账号或 Android、iOS、macOS、Windows、Linux、Web 真人平台运行时，也不构成形式化不可重识别保证。

### 6BT：验证后续联系同意占比快照 HTTP 读取

6BT 只把 6BS 的专用 store 接到固定的 HTTP 详情路径：

```text
GET /v1/projects/:projectId/management-follow-up-consent-ratio-report-snapshots/:snapshotId
```

这里的“先认证”是安全顺序要求。固定 path 命中后，handler 先解析并验证 Bearer identity；只有认证成功后，才检查两个 UUID、query、GET body 的
非零 `Content-Length`／`Transfer-Encoding` 声明和 6BS 专用 store。没有 token 或 token 无效时，即使 UUID、query、body 或 store 有问题，也先返回
`401 unauthenticated`。认证通过后，handler 只把 verified `issuer + subject`、显式 project UUID 和 snapshot UUID 传给
`PostgresManagementFollowUpConsentRatioReportSnapshotStore`，并等待 store Promise 完成后再写响应。

GET 不接受 query 参数或 body。成功响应固定只有 `access_event_id`、`snapshot_id` 和 `report` 三个字段；`report` 保留 6BR／6BS 已保护的
consent-ratio report，HTTP 层不重算 ratio、不恢复 `suppressed` 值，也不修改 snapshot。

错误 code 固定为：

| HTTP 状态 | code |
| --- | --- |
| `401` | `unauthenticated` |
| `400` | `invalid_management_follow_up_consent_ratio_report_snapshot_request` |
| `403` | `management_follow_up_consent_ratio_report_snapshot_forbidden` |
| `404` | `management_follow_up_consent_ratio_report_snapshot_not_found` |
| `409` | `management_follow_up_consent_ratio_report_snapshot_untrusted` |
| `503` | `management_follow_up_consent_ratio_report_snapshot_unavailable` |

`404`／`409` 可以带 6BS store 返回的 value-free `access_event_id`，但错误不得包含报告格、授权关系、external subject、数据库消息、SQL、栈或
PII。所有成功和错误响应都使用 `Content-Type: application/json; charset=utf-8` 与 `Cache-Control: no-store`。

#### 第一次用 Docker 的读者要知道什么

6BT 的 HTTP、route 和 composition 测试不需要 Docker。Docker 是另一个隔离的测试环境：它启动临时 PostgreSQL 和 Node 容器，使用 synthetic
数据，完成后删除容器；它不会连接 production。若电脑上没有 Docker，请先安装并打开 Docker Desktop，等待 Docker Engine 显示运行。只验证
HTTP 时，从仓库根目录运行：

```bash
cd backend/server
npm ci --ignore-scripts
npm run check
npm test
```

这些测试使用 synthetic identity 和 fake store，覆盖固定 method／path、认证先于 malformed UUID／query／GET body／store、三字段 success wire、
`401`／`400`／`403`／`404`／`409`／`503`、错误脱敏、Promise gate 和 `no-store`。不需要真实账号或 JWT provider。

6BT 不增加 migration、database check、fixture、PostgreSQL integration 或并发脚本。若要连同既有 6BS 数据库合同一起检查，回到仓库根目录运行：

```bash
cd ../..
./tool/run_postgres_tests_in_docker.sh
```

Docker runner 仍验证 0077 bridge、0076 reader、授权、provenance、strict parser、audit、并发、checksum 和 restore；它不替代 6BT HTTP 测试。
这些 synthetic HTTP 和 Docker 结果不证明 production identity、已部署端点、Flutter、真实账号或 Android、iOS、macOS、Windows、Linux、Web 真人平台运行时。

### 6BU：验证后续联系同意占比快照目录

6BU 是 SQL-only 合同。0078 migration 为一个显式 project 增加 private directory 函数：

```text
app_private.list_authorized_management_follow_up_consent_snapshots_v1(uuid, uuid)
```

函数每次调用重新确认 active user、组织／项目 membership、active project 和 `view_anonymous_analytics`。目录读取与授权撤回沿既有 lock order，避免撤权竞态绕过授权。
它只接受 0075 consent-ratio family 的 `approved_baseline`／`approved` exact provenance；foreign project、foreign family、legacy、blocked、missing 或 drifted provenance
必须失败关闭或被排除。

成功结果的 root envelope 固定为 `access_contract_id`、`access_event_id`、`project_id` 和 `snapshots` 四项。
`snapshots` 最多 20 项，每项只有 `snapshot_id`、`report_id`、`report_version`、`reporting_time_zone`、`data_cutoff_utc` 和 `released_at_utc`。
数据库按 `data_cutoff_utc DESC`、`released_at_utc DESC`、`snapshot_id DESC` 排序。第一项只是排序结果，不表示 current、latest 或未被取代。没有合格快照的已授权
project 返回空数组，并写数量为 0 的成功 audit。

目录 audit 使用专用追加式、不可变、value-free 结构，只记录授权和访问 metadata。它不记录 snapshot ID、报告内容、period、ratio、coverage、source、contributor、
target、contact 或 PII。`PUBLIC`、runtime、普通 app role 和其他 report reader／writer 不能执行 private function 或读取 audit。

#### 从零开始运行 6BU

1. 打开 Docker Desktop，等待 Docker Engine 显示运行。
2. 在仓库根目录运行 `docker version`。Client 和 Server 都有输出后再继续。
3. 运行完整 PostgreSQL 套件：

   ```bash
   ./tool/run_postgres_tests_in_docker.sh
   ```

4. 确认输出包含 0078 migration、structural check、rollback fixture、directory／revoke concurrency、checksum、restore check 和 restore fixture，且退出码为 `0`。

runner 自动建立一次性 PostgreSQL 16 容器。源库执行 0078 migration、check、fixture 和并发脚本；fixture 在 transaction 结束时回滚，并发脚本使用独立 committed namespace。
恢复阶段先准备缺失的 PostgreSQL roles，再使用 dump 重建独立恢复库。恢复库重跑 check 和 fixture，不重跑会提交 synthetic 行的并发脚本。

这些测试只使用 synthetic 数据。通过结果只证明 PostgreSQL 的 provenance、授权、目录上限与排序、value-free audit、锁顺序、ACL、checksum 和恢复合同。
它不证明 runtime identity、Backend、HTTP、Flutter、部署服务、production data、缓存、离线或 Android、iOS、macOS、Windows、Linux、Web 真人平台运行时。
前序 6BS／6BT 已定义 runtime、Backend 和 HTTP；6BU 不修改这些边界。

#### 只调试 6BU

以下命令会修改指定数据库。先确认它是可丢弃的测试库，不是 production：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_authorized_management_follow_up_consent_ratio_snapshot_directory.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0078_authorized_management_follow_up_consent_ratio_snapshot_directory.sql
./tool/verify_authorized_management_follow_up_consent_ratio_snapshot_directory_concurrency.sh
```

check 验证 canonical function、owner、固定 search path、`SECURITY DEFINER`、最小 ACL 和无 `PUBLIC` execute。fixture 验证 20 项上限、固定排序、baseline／successor、
空目录、重复读取、exact provenance、负例、zero-count audit、value-free audit 和不可变性。并发脚本验证 directory-first 与 revoke-first 的线性化。

### 6BV：验证后续联系同意占比快照目录 runtime bridge

6BV 在 6BU 的 0078 private directory 之上增加 0079 `app_data` exact-identity bridge 和独立 Backend directory store。bridge 接收 Backend 已验证的 exact external
`issuer + subject` 与显式 project UUID，只映射已有且 active 的 identity，再调用：

```text
app_private.list_authorized_management_follow_up_consent_snapshots_v1(uuid, uuid)
```

bridge 不 trim、不 bootstrap、不创建 identity，也不接受内部用户 ID、capability、时区、截止点、筛选或 SQL。它使用 `SECURITY DEFINER`、`VOLATILE` 和固定
`search_path = pg_catalog`。`tongxingzhe_runtime` 只有 bridge `EXECUTE`，没有 `app_private` schema usage，也不能直接读取 identity、snapshot、attempt、claim、directory
或 audit 表。0078 仍负责 active user、membership、project、`view_anonymous_analytics`、0075 provenance、撤权锁、排序和 value-free audit。

Backend store 只执行一条固定参数化 SQL：

```sql
SELECT app_data.list_authorized_management_follow_up_consent_snapshots_v1(
  $1::text, $2::text, $3::uuid
) AS directory_result
```

strict parser 只接受四项 root envelope：`access_contract_id`、`access_event_id`、`project_id` 和 `snapshots`。每项只接受六项 metadata：`snapshot_id`、
`report_id`、`report_version`、`reporting_time_zone`、`data_cutoff_utc` 和 `released_at_utc`。它检查 project 绑定、合法 UUID、规范 UTC 时间、最多 20 项、无重复和
固定 `data_cutoff_utc`／`released_at_utc`／`snapshot_id` 降序。额外或缺失字段、错误 contract、非 consent-ratio report、无效值和乱序结果失败关闭。只有 SQLSTATE
`42501` 映射为 typed `forbidden`，其他数据库或 parser 错误保持 unavailable。

#### 从零开始运行 6BV

1. 启动 Docker Desktop，等待 Docker Engine 显示运行。
2. 在仓库根目录运行 `docker version`。Client 和 Server 都有输出后再继续。
3. 运行完整套件：

   ```bash
   ./tool/run_postgres_tests_in_docker.sh
   ```

4. 确认输出包含 0079 migration、structural check、rollback fixture、6BV Backend integration、checksum、restore check 和 restore fixture，且退出码为 `0`。

runner 自动发现 0079 migration、check 和 fixture。它在 Node 24 容器中运行 6BV integration，并继续执行 0078 directory／revoke concurrency。恢复阶段先准备缺失的
PostgreSQL roles，再重跑 check 和 fixture；不重跑会提交 synthetic 行的并发脚本。

#### 只调试 6BV

以下命令会修改指定数据库。先确认它是可丢弃的测试库，不是 production：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_runtime_authorized_management_follow_up_consent_ratio_snapshot_directory.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0079_runtime_authorized_management_follow_up_consent_ratio_snapshot_directory.sql
cd backend/server
npm ci --ignore-scripts
npm run check
npm test
cd ../..
```

Backend 测试覆盖固定 query、参数传递、空目录、重复读取、严格 parser、重复／超限／乱序、错误 contract、project 绑定和只映射 `42501`。这些命令只证明 synthetic
0079 bridge、0078 delegation、Backend adapter、parser 和 ACL。它们不证明 HTTP、Flutter、Drift、导出、缓存、离线、部署服务、production identity 或 Android、iOS、
macOS、Windows、Linux、Web 真人平台运行时。

### 6BW：验证后续联系同意占比快照目录 HTTP 集合入口

6BW 在 6BV 的 runtime bridge 和 Backend directory store 之上增加一个固定的 HTTP collection route：

```text
GET /v1/projects/:projectId/management-follow-up-consent-ratio-report-snapshots
```

它不是详情 route。客户端先调用 collection route 得到 metadata，再明确选择 snapshot 交给 6BT 的详情 route。collection route 的第一项只是固定排序的第一项，
不表示 current、latest 或未被取代。route 不接受 query 参数，也不接受 GET body。非零 `Content-Length` 或 `Transfer-Encoding` 声明都算 body。

#### 请求和响应合同

固定 path 命中后，Backend 先验证 Bearer identity，再检查 project UUID、query、GET body 和 `PostgresManagementFollowUpConsentRatioSnapshotDirectoryStore`。
没有 token 或 token 无效时始终返回 `401 unauthenticated`，不会先检查 malformed UUID、query、body 或 store。认证成功后，handler 只传 verified identity 和显式
project UUID 给 dedicated store，并等待 store Promise 完成后再写响应。

成功 `200` 的根对象只有三个字段：`access_event_id`、`project_id` 和 `snapshots`。每个 item 只有六个字段：`snapshot_id`、`report_id`、`report_version`、
`reporting_time_zone`、`data_cutoff_utc` 和 `released_at_utc`。授权项目没有可列出的快照时仍返回 `200` 和空数组。

| 情况 | HTTP 结果 |
| --- | --- |
| token 缺失或验证失败 | `401 unauthenticated` |
| project UUID、query 或 GET body 无效 | `400 invalid_management_follow_up_consent_ratio_snapshot_directory_request` |
| 6BV directory authorization forbidden | `403 management_follow_up_consent_ratio_snapshot_directory_forbidden` |
| verifier、store、parser、数据库或未知错误 | `503 management_follow_up_consent_ratio_snapshot_directory_unavailable` |

collection 业务结果没有详情读取的 `404` 或 `409`。单份 snapshot 的 unknown、cross-project、filtered 或不可信状态不在 collection response 中产生详情错误；其他 method 或未匹配
path 仍可由通用 server 返回 `404`。
所有状态使用 `Content-Type: application/json; charset=utf-8` 和 `Cache-Control: no-store`。错误响应不包含数据库消息、SQL、stack、external subject、
授权关系、report、period、ratio、coverage、source、contributor、target、contact 或 PII。

#### 从零开始运行 6BW

1. 第一次使用 Docker 时，启动 Docker Desktop。等待 Docker Engine 显示运行。
2. 从仓库根目录确认 Docker Client 和 Server 都可用：

   ```bash
   docker version
   ```

3. 运行 Backend 的 unit、route 和 production composition 测试：

   ```bash
   cd backend/server
   npm ci --ignore-scripts
   npm run check
   npm test
   cd ../..
   ```

4. 运行完整 PostgreSQL Docker 套件作为前序合同回归：

   ```bash
   ./tool/run_postgres_tests_in_docker.sh
   ```

6BW 不新增 PostgreSQL migration、check、fixture、integration 或并发脚本。Docker runner 因此不会出现新的 6BW 数据库步骤；它仍会自动发现并验证 6BV 的
0079 bridge、0078 directory、既有并发、checksum 和 dump／restore。恢复阶段不会为 6BW 重跑任何数据库文件。

#### 测试证明什么

Backend 测试覆盖固定 GET path、错误 method、认证先于 UUID／query／GET body／store、body 声明、空目录、三字段 success wire、专用 store、verified identity 和
 project 传递、单次调用、Promise gate、`401`／`400`／`403`／`503`、无业务 `404`／`409`、wrong method 的通用 `404`、错误脱敏和所有状态的 `no-store`。production composition 测试还确认不调用
`SessionContext`、generic 或 detail store，也不让 HTTP 层执行 `app_private` 或客户端 SQL。

这些 synthetic HTTP 测试证明 Backend transport contract 和 production wiring。它们不证明 PostgreSQL 授权、Flutter、Drift、缓存、离线、导出、部署服务、production
identity、真实账号或 Android、iOS、macOS、Windows、Linux、Web 真人平台运行时。

### 6BX：验证后续联系同意占比 Flutter typed gateway

6BX 只增加 Flutter 的 typed gateway。它在 Dart 测试进程中用 fake `IdentitySession` 和内存 `MockClient` 模拟 6BW collection 与 6BT detail。
运行这些测试不需要 Android Studio、模拟器、手机或 Docker。

collection 使用：

```text
GET /v1/projects/:projectId/management-follow-up-consent-ratio-report-snapshots
```

detail 使用：

```text
GET /v1/projects/:projectId/management-follow-up-consent-ratio-report-snapshots/:snapshotId
```

两个请求都只发送 GET。它们不发送 query 或 body。调用方必须提供 canonical project UUID；detail 还必须提供目录中明确选择的 snapshot UUID。
gateway 不自动选择第一项，也不把第一项称为 current 或 latest。

Dart 类型不接收 DB-only directory 的 `access_contract_id`。目录 root 只有 `access_event_id`、`project_id` 和 `snapshots`，每项只有六个 metadata 字段，
最多 20 项。详情 root 只有 `access_event_id`、`snapshot_id` 和 `report`。parser 会检查 project／snapshot／summary 绑定、两个完整期间、ratio、
coverage 顺序、`suppressed = null`、安全整数、固定 key 集合、无重复和服务端排序。额外字段、PII 形状、隐藏值或错误算术会失败关闭。

gateway 每次从 `IdentitySession` 取得 Bearer token。第一次收到 `401` 时强制刷新并只重试一次。成功响应必须是 JSON，并带 `Cache-Control: no-store`。
identity、HTTP、timeout、network、响应头、parser 和 closed 错误都转换为稳定 typed failure。结果只在内存中保存；`close` 释放 HTTP client。

固定 HTTP 状态映射为：`400 → invalidRequest`、`401 → unauthorized`、`403 → forbidden`、`404 → notFound`、`409 → untrusted`、`503 → serviceUnavailable`。
其他非成功状态进入 `serverRejected`。失败结果不携带响应正文、数据库消息、授权详情或 PII。

#### 从零开始运行 6BX

在仓库根目录执行：

```bash
flutter pub get
dart analyze
flutter test --no-pub test/management_reports/http_follow_up_consent_ratio_report_gateway_test.dart
flutter test --no-pub
```

focused 测试验证两个 path、Bearer、一次 `401` 刷新、JSON／`no-store`、strict directory／detail parser、空目录、20 项边界、固定排序、详情数学、
coverage、`suppressed = null`、安全整数、错误映射、不可修改集合和 `close`。全量 Flutter 测试用于检查既有 Dart 行为是否回归。

6BX 不新增 PostgreSQL migration、fixture、check 或 Docker 数据库步骤。若要回归 6BW、6BV 及更早的数据库合同，仍可在仓库根目录运行：

```bash
./tool/run_postgres_tests_in_docker.sh
```

该 Docker 命令不执行 6BX Dart 测试，也不证明 6BT／6BW 的 deployed HTTP、Backend authorization、生产身份、UI、离线、导出或 Android、iOS、macOS、
Windows、Linux、Web 真人平台运行时。Flutter focused 测试同样不提供这些证据。

### 6BY：验证 typed gateway 的 AppDependencies 装配和生命周期

6BY 只检查 App 的 composition root 和资源所有权。它不增加 PostgreSQL migration、check、fixture、HTTP、Backend 或 Docker 测试步骤。
没有用过 Flutter 测试的读者可以把 focused test 理解为只运行两个相关文件；它使用 fake identity、fake gateway 和 fake 数据库，不访问网络。

`AppDependencies` 有一个可选的
`followUpConsentRatioReportGatewayBuilder`。生产 factory 配置它，测试可以注入 fake builder。启动流程打开 `IdentitySession` 后，把同一个实例传给
builder。builder 返回的 gateway 会出现在 `AppStartupReady.followUpConsentRatioReportGateway` 中。

没有 builder 时，启动使用 `DeferredFollowUpConsentRatioReportGateway`。这个对象返回 `notConfigured`，不会建立网络请求。个人同意占比 gateway 和其他
管理报告 gateway 仍使用各自的 builder，不能互相替代。

如果 gateway 已建立而后续启动步骤失败，`AppDependencies.start()` 的清理路径必须关闭它一次。移除 `TongxingzheApp` 时，widget lifecycle 再关闭 ready
gateway 一次；重复关闭必须安全。6BY 不把该 gateway 传给 `_ReadyApp`、`ProductionHomeShell`、ViewModel、widget、导航或 UI。后续 UI slice 才能决定如何消费它。

#### 从零开始运行 6BY

在仓库根目录执行：

```bash
flutter pub get
dart format --output=none --set-exit-if-changed \
  lib/app/app_dependencies.dart \
  lib/app/tongxingzhe_app.dart \
  test/app/app_dependencies_test.dart \
  test/app/tongxingzhe_app_test.dart
dart analyze
flutter test --no-pub \
  test/app/app_dependencies_test.dart \
  test/app/tongxingzhe_app_test.dart
flutter test --no-pub
```

focused tests 必须观察 `AppDependencies.start()` 和 `TongxingzheApp` 的生命周期。它们至少检查同一 `IdentitySession`、ready 实例、deferred 无网络、后续启动失败
清理、widget dispose、既有 gateway 隔离和单次 close。全量测试用于检查其他 Dart 行为没有回归。

这些测试只证明 Flutter composition 和本地资源所有权。它们不证明 gateway 的 HTTP 请求、strict parser、Backend authorization、PostgreSQL、部署端点、真实身份、
UI 消费、缓存、离线、导出或 Android、iOS、macOS、Windows、Linux、Web 真人平台运行时。需要回归前序数据库合同时，仍可运行：

```bash
./tool/run_postgres_tests_in_docker.sh
```

Docker runner 只回归既有 PostgreSQL、runtime bridge 和 Backend 合同，不会把 6BY 的 fake lifecycle 测试写成数据库或生产证据。

### 6BF：理解管理报告删除与保留边界

6BF 是产品和测试合同，不是数据库清理功能。没有用过 Docker 的读者先记住：Docker runner 会在一次性容器中验证当前仓库已有的 PostgreSQL 行为。
本切片没有新增 migration、check、fixture 或并发脚本，所以重新运行 Docker 不能证明管理报告已经删除。

五个容易混淆的动作有不同结果：

- 授权撤回立即阻止该成员读取、发布和导出，但不删除报告。
- 账号删除期满后，组织报告继续保留；自然人归属改为不可反查的“已删除成员”。
- 更正版取代只登记新旧快照的 lineage，旧快照仍存在。
- 组织删除申请后的三十天是只读恢复期。仍获授权的成员可以读取已有报告，但不能发布、登记 replacement 或导出。
- 组织删除期满后，未来 Slice 7 删除全部 report family 和含业务内容的依赖，只保留最小组织删除审计。

管理报告没有按创建时间计算的独立 TTL。三十天是组织或账号删除的恢复期，不是报告年龄。组织在期限内恢复时，既有报告保持原状，
系统不写 tombstone 或清除资格。

清除失败时必须失败关闭。组织和报告保持不可访问，不能因为一部分表已处理就返回成功。logical tombstone 只能证明读取门禁，
purge eligibility 只能证明可以开始清理；两者都不能证明报告正文或 PII 已从底层存储清除。

备份也有独立边界。Docker 的 dump／restore 检查验证 schema、角色和 synthetic fixture 可以恢复。它不验证 production 备份期限或灾备副本清除。
真实恢复副本必须先重放已完成的组织删除事实，再对外提供服务，防止已删除组织的数据复活。

本切片的本地检查只需要文档命令：

```bash
git diff --check
dart run tool/check_markdown_links.dart
```

如果同时修改了数据库行为，仍要另外运行完整套件：

```bash
./tool/run_postgres_tests_in_docker.sh
```

看到 Docker 成功只能记录“既有 PostgreSQL 合同仍通过”。不能记录 logical gate、物理清除、production 备份清除或真人平台删除已经通过。
未来 Slice 7 的实现必须分别验证恢复期、按时恢复、重复请求、账号删除、全部 report family、replacement 链、失败重试、最小删除审计和恢复副本。

### 6BG：验证原始区域报告 snapshot/release lineage

6BG 在 6BD 的 original-region 报告候选之上增加不可变 snapshot 和独立发布 lineage。它不是读取功能，也不是删除功能。
6BD executor 负责生成一次受保护候选；6BG 负责在数据库内确认发布能力、固定报告时区 revision、source tree tuple、cutoff 和 source watermark，
再保存 baseline 或后续 successor。channel、current-city 和 interest 使用自己的 release family，不能把它们的 snapshot 或 request UUID 当作 6BG 的来源。

6BG 的 blocked attempt 只保存固定原因和最小 lineage metadata。它不能保存候选报告、cells、隐藏前值、来源、contact、contributor、区域名称、坐标或 PII。
因此，查询 attempt 表时看不到“被拒绝候选的报告值”是预期行为。这个 slice 也不增加 authorized read、runtime bridge、HTTP、Flutter、目录、导出、
缓存、离线、同步、parent／overlap 下钻、任意历史 `as-of`、replacement、删除或 retention。

#### 第一次用 Docker 运行 6BG

Docker 是一次性测试环境。runner 会建立隔离的 PostgreSQL 和 Node 容器，使用 synthetic 数据，完成后删除容器。它不连接 production，也不会修改真实项目。

从仓库根目录运行完整套件：

```bash
cd "$(git rev-parse --show-toplevel)"
./tool/run_postgres_tests_in_docker.sh
```

runner 会自动发现 0068 migration、structural check、fixture 和 original-region snapshot lineage concurrency script。它会先从空库运行 migration，
然后运行 check、可回滚 fixture、并发脚本、checksum drift 检查和 dump／restore。restore 流程先运行
`tool/postgres_prepare_restore_roles.sh`，因为 PostgreSQL schema dump 不包含 cluster roles；新的 original-region snapshot release writer
必须在恢复 cluster 中重新建立，并保持 `NOLOGIN`、无成员和最小 ACL。

恢复库只重跑 check 和 fixture，不重新执行 migration，也不重跑并发脚本。并发脚本会提交 synthetic 行，若在恢复库再次运行，会把源库已经保存的测试行与新 fixture 混在一起。
fixture 和并发脚本必须使用互不重复的 `6bg*` 与 `6bgc*` 命名空间，断言按 workspace、project 和 release lineage 过滤。

成功输出只能记录以下层级：0068 migration 已应用；structural check、rollback fixture 和 concurrency 已通过；checksum 未漂移；dump／restore 后 restore role、check 和 fixture 通过。
这些结果证明 synthetic PostgreSQL 的 snapshot/release、授权、request claim、lineage、幂等、并发、不可变性、value-free blocked attempt 和 ACL 合同。
它们不证明报告已可读取，不证明 runtime、HTTP、Flutter、导出、生产身份、组织删除、物理清除、生产备份或六平台真人运行时已经完成。

#### 只调试 6BG 专用 PostgreSQL 测试库

先确认 `DATABASE_URL` 指向新的专用测试库，不要指向 production。并发脚本会提交 synthetic 行，所以每次从空库开始：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_management_original_region_report_snapshot_lineage.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0068_management_original_region_report_snapshot_lineage.sql
./tool/verify_management_original_region_report_snapshot_lineage_concurrency.sh
```

check、fixture 和并发脚本不能互相替代。它们应分别检查固定 original document validator、专用 writer role／RLS、request claim family、baseline、后续 cutoff、
previous／compared snapshot、source tree tuple、source watermark、授权仍有效时的幂等、blocked value-free 结果、竞争 successor、撤权锁顺序和 direct mutation rejection。
若只运行 check 和 fixture，没有并发证据；若只运行并发脚本，也没有完整的 restore 或结构证据。

### 6BH：验证授权原始区域快照读取

6BH 只在 private PostgreSQL 中读取一份明确指定的 6BG snapshot。调用方提供内部用户、project UUID 和 snapshot UUID；数据库重新检查
`view_anonymous_analytics`，再核对 0068 original-region request claim、approved attempt、snapshot、报告时区 revision、cutoff、previous pointer、
source watermark 和 source tree tuple。返回前再次运行 6BD validator。它不会重算区域归属，也不会自动选择 latest。

结果分三类：

- `completed`：provenance 完整可信，返回既有 protected report；
- `not_found`：snapshot 未知或属于其他项目，不返回正文，也不暴露其他项目是否存在该 ID；
- `untrusted_provenance`：snapshot 在同一项目存在，但属于其他 report family、legacy、blocked，或 provenance 缺失／漂移，不返回正文。

每次已授权尝试都会写一条原始区域专用、不可变、value-free audit。audit 不保存 `protected_report`、cells、隐藏前值、来源记录、contact、
contributor、区域名称、坐标或 PII。`untrusted_provenance` audit 的 source tree tuple 和 watermark 固定为 `NULL`。未授权、撤权、过期、
只有发布能力、无项目成员或 inactive project 会在写 audit 前失败。

#### 第一次用 Docker 运行 6BH

先启动 Docker Desktop。你不需要手工安装 PostgreSQL、创建数据库或准备账号。runner 使用 synthetic 数据建立临时 PostgreSQL 和 Node 容器，
完成后自动删除；它不连接 production，也不会修改真实项目。从仓库根目录运行：

```bash
cd "$(git rev-parse --show-toplevel)"
./tool/run_postgres_tests_in_docker.sh
```

runner 会自动发现 0069 migration、structural check、rollback fixture 和 read／revoke concurrency script。之后它检查历史 migration checksum，
把源库 dump 恢复到没有源 cluster state 的独立 PostgreSQL，再在恢复库只重跑 check 和 fixture，不重新执行 migration。恢复库不重跑并发脚本，因为并发脚本
会提交 synthetic 行；重复提交会混淆恢复证据。fixture 使用 `6bh*`；并发脚本的文本键使用 `6bhc*`，UUID 使用独立且符合十六进制格式的 `6fc*` namespace。

成功输出只能说明：0069 已应用；结构、行为、撤权顺序和最小 ACL 在 synthetic PostgreSQL 中通过；历史 migration 未漂移；dump／restore 后合同仍成立。
它不能证明 runtime bridge、HTTP、Flutter、目录、导出、production identity、删除、备份清除或真人平台运行时已经完成。

#### 只调试 6BH 专用 PostgreSQL 测试库

先确认 `DATABASE_URL` 指向新的专用测试库，绝不能指向 production。并发脚本会提交 synthetic 行，所以重复执行前应重建空库：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_authorized_management_original_region_report_snapshot_read.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0069_authorized_management_original_region_report_snapshot_read.sql
./tool/verify_authorized_management_original_region_report_snapshot_read_concurrency.sh
```

check 证明对象形状、owner、`SECURITY DEFINER`、固定 search path 和 ACL。fixture 证明合法／不可信／未知结果、再次 validator、value-free audit 和不可变性。
并发脚本用两个独立数据库会话证明 read-first 与 revoke-first 的锁顺序。三者不能互相替代，完整 Docker 还负责 checksum 与 restore。

### 6BI：验证原始区域快照 runtime bridge

6BI 把 6BH 的 0069 private read 接到 Backend runtime。它只接受 Backend 已验证的 exact external `issuer + subject`、显式 project UUID 和 snapshot UUID。
它不接受内部用户 ID、capability、`SessionContext`、时区、截止点、source tree tuple、筛选或 SQL。0070 bridge 只调用 0069 private function，runtime
只有 bridge `EXECUTE`。

Backend adapter 只执行一次固定参数化 SQL。strict parser 检查固定 envelope、请求和解析出的 snapshot、状态、reason code、项目绑定，以及
original-region report 的 17 个固定 keys。`completed` 还必须有 selected source tree tuple、两个完整期间、连续 `cell_order`、安全整数和
`suppressed = null`。parser 拒绝额外字段、其他 report family、城市名称、坐标、来源记录、贡献者、contact 和 PII。它只把 SQLSTATE `42501` 映射为
typed `forbidden`。`not_found` 和 `untrusted_provenance` 不含报告正文。

#### 第一次用 Docker 运行 6BI

Docker 是一次性测试环境。Docker Desktop 提供 Docker Engine。runner 启动隔离的 PostgreSQL 和 Node 容器，使用 synthetic 数据运行测试，完成后删除容器。
它不连接 production，也不会修改真实项目。

1. 打开 Docker Desktop，等待 Engine 完成启动。
2. 在仓库根目录运行：

   ```bash
   cd "$(git rev-parse --show-toplevel)"
   ./tool/run_postgres_tests_in_docker.sh
   ```

runner 在源库自动发现 0070 migration、structural check 和 rollback fixture，并显式运行原始区域 runtime integration。它还运行 0069 read／revoke 并发并验证 checksum。
dump／restore 前先准备 restore roles；恢复后只重跑 check 和 fixture，不重新执行 migration，也不重跑会提交 synthetic 行的并发脚本。

成功输出只能说明 0070 bridge、Backend adapter、strict parser 和 ACL 在 synthetic PostgreSQL 中通过。0069 的 read／revoke 并发仍是 private read 的证据。
这些结果不证明 HTTP、Flutter、目录、导出、生产 identity provider、真实账号或六平台真人运行时。

#### 只调试 6BI 专用 PostgreSQL 测试库

只有 Docker runner 已能工作，或需要定位单项失败时，才使用专用测试库。先确认 `DATABASE_URL` 指向新的空测试库，绝不能指向 production：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_runtime_authorized_management_original_region_report_snapshot_read.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0070_runtime_authorized_management_original_region_report_snapshot_read.sql
```

然后运行 Backend 的静态检查和测试：

```bash
cd backend/server
npm ci --ignore-scripts
npm run check
npm test
```

这些命令使用 synthetic identity 和 snapshot，不需要真实账号。check、fixture、Backend test 和 Docker suite 不能互相替代。0070 没有新的提交型并发脚本，
因为 0069 已覆盖 read／revoke 锁顺序。通过只证明 DB-only bridge、adapter parser 和最小 ACL。

### 6BJ：验证原始区域快照 HTTP 读取

6BJ 把 6BI 的专用 store 接到一个固定的 HTTP GET：

```text
GET /v1/projects/:projectId/management-original-region-report-snapshots/:snapshotId
```

这里的“先认证”是一个安全顺序要求。handler 先解析并验证 Bearer identity；只有认证成功后，才检查两个 UUID、query、GET body 的
`Content-Length`／`Transfer-Encoding` 声明和专用 store。没有 token 或 token 无效时，即使 path、query、body 或 store 不合法，也先返回
`401 unauthenticated`。认证通过后，handler 只把 verified identity、显式 project UUID 和 snapshot UUID 传给 6BI
`ManagementOriginalRegionReportSnapshotStore`，并等待 store Promise 完成后再写响应。

成功响应固定只有三个字段：

```json
{
  "access_event_id": "…",
  "snapshot_id": "…",
  "report": {}
}
```

错误 code 固定为：`400 invalid_management_original_region_report_snapshot_request`、`403 management_original_region_report_snapshot_forbidden`、
`404 management_original_region_report_snapshot_not_found`、`409 management_original_region_report_snapshot_untrusted` 和
`503 management_original_region_report_snapshot_unavailable`。认证错误使用 `401 unauthenticated`；`404`／`409` 可以带 value-free
`access_event_id`。所有成功和错误响应都使用 JSON 与 `Cache-Control: no-store`，不返回数据库消息、SQL、栈、external subject、授权关系、报告格、来源、贡献者、区域名称、坐标或 PII。

HTTP 层不调用 generic、current-city 或 interest store，不使用 `SessionContext`、`app_private` 或客户端 SQL。production composition 只注入
6BI 的 Postgres store。6BJ 没有新的 migration、database check、fixture、PostgreSQL integration 或并发脚本。

#### 第一次用 Docker 的读者要知道什么

本节的 HTTP 测试不需要 Docker。Docker 是另一个隔离的测试环境：它启动临时 PostgreSQL 和 Node 容器，使用 synthetic 数据，完成后删除容器；它不会连接 production。若电脑上没有 Docker，请先安装并打开 Docker Desktop，等待 Docker Engine 显示运行。

只验证 6BJ HTTP 时，从仓库根目录运行：

```bash
cd backend/server
npm ci --ignore-scripts
npm run check
npm test
```

这些命令使用 synthetic identity 和 fake store，检查固定 method／path、认证先于 malformed UUID／query／GET body／store、所有状态映射、错误脱敏、
Promise gate、production composition 和 `no-store`。不需要真实账号、真实 JWT provider 或数据库。

若要连同既有数据库合同一起检查，回到仓库根目录运行：

```bash
cd ../..
./tool/run_postgres_tests_in_docker.sh
```

runner 会自动运行既有 0069／0070 migration、check、fixture、integration、checksum 和 dump／restore。6BJ 不新增 Docker 数据库步骤，也不让 Docker
结果替代 HTTP 测试。完整通过只能证明 synthetic PostgreSQL 的 private read、runtime bridge、parser 和 ACL；它不证明 6BJ HTTP、Flutter、导出、缓存、离线、production identity 或六平台真人运行时。

### 6BK：验证原始区域快照 metadata-only 目录

6BK 为 6BG original-region snapshot 增加专用目录。目录只返回选择 6BJ 详情所需的最小 metadata，最多 20 项，并按 cutoff、release time 和 snapshot ID
固定降序。第一项不表示 current、latest 或未被取代。数据库每次重新检查 identity、项目成员和 `view_anonymous_analytics`，再复核 original-region
release provenance。其他报告族、legacy、blocked、跨项目或漂移快照不会进入目录。

#### 第一次运行 Docker

Docker 在这里是一台临时测试电脑。脚本会下载 PostgreSQL 16 镜像，启动隔离容器，从 `0001` 运行到当前 migration 目录的最高版本，执行当前仓库的
checks、fixtures、并发和 Backend integration，再导出并恢复数据库。脚本结束后会删除容器。它不连接 production，也不会修改 production 数据。

1. 安装并打开 Docker Desktop。
2. 等待 Docker Desktop 显示 Engine 正在运行。
3. 打开终端，进入仓库根目录。
4. 运行：

```bash
./tool/run_postgres_tests_in_docker.sh
```

第一次运行通常较慢，因为 Docker 要下载镜像。以后只要镜像仍在本机，启动会更快。脚本成功时会完成 migration checksum、并发、Backend integration 和
dump／restore；失败时先读最后一个带 `check:`、`fixture:`、`concurrency:` 或 `Backend integration:` 的名称，这就是最小调试入口。

runner 自动发现 0071 migration、structural check 和 rollback fixture。它显式运行 original-region directory integration，并自动发现独立并发脚本。
fixture 使用 rollback 数据；并发脚本使用另一组已提交 synthetic ID。dump 会保留并发行，所以恢复库只重跑 check 和 fixture，不重新执行 migration，也不重跑并发脚本。

#### 只调试 6BK

若已有专用本地 PostgreSQL 测试库，先确认它不是 production，再运行：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_authorized_management_original_region_report_snapshot_directory.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0071_authorized_management_original_region_report_snapshot_directory.sql
./tool/verify_authorized_management_original_region_report_snapshot_directory_concurrency.sh
```

再运行 Backend 检查：

```bash
cd backend/server
npm ci --ignore-scripts
npm run check
npm test
```

SQL fixture 覆盖可信 20／21 项、空目录、其他报告族、provenance 漂移、未知或停用 identity、撤权、value-free audit 和最小 ACL。并发脚本验证读取先取得
授权锁和撤权先取得授权锁。Backend 测试覆盖 strict parser、固定 HTTP collection route、认证顺序、Promise gate、错误脱敏、JSON、`no-store` 和
production wiring。

这些结果只证明 synthetic PostgreSQL、runtime bridge 和 Backend HTTP 合同。它们不证明 Flutter 已消费目录，不证明导出、缓存、离线或 production
identity，也不证明 Android、iOS、macOS、Windows、Linux 或 Web 真人环境已经运行。

### 6BL：验证 Flutter original-region typed gateway

6BL 不增加数据库 migration 或 Backend route。它在 Dart 测试进程中用 fake `IdentitySession` 和内存 `MockClient` 模拟 6BK 目录与 6BJ 详情响应。
运行这些测试不需要 Android Studio、模拟器、手机或 Docker。

第一次运行时，在仓库根目录依次执行：

```bash
flutter pub get
dart analyze
flutter test --no-pub test/management_reports/http_original_region_report_gateway_test.dart
```

`flutter pub get` 下载 Dart 依赖。`dart analyze` 检查类型和静态错误。最后一条命令只运行 6BL 的 focused 测试。它会检查两个固定 GET path、Bearer、一次
`401` 刷新、JSON／`no-store`、三字段目录和详情 root、六字段摘要、20 项上限、固定排序、17-key report、source tree tuple、两期城市网格、隐私状态和
稳定失败。测试不会连接真实 Backend，也不会写 Drift、缓存或文件。

focused 测试通过后，再运行完整 Flutter 回归：

```bash
flutter test --no-pub
```

若需要确认 6BJ／6BK 的既有数据库和 Backend 合同没有回归，再运行：

```bash
./tool/run_postgres_tests_in_docker.sh
```

Docker 在本切片中仅用于重跑当前仓库全部已提交的数据库与 Backend integration 合同；6BL 本身不新增数据库步骤。它不会测试 6BL 的 Dart parser；
focused Flutter 测试也不会证明数据库授权、provenance、audit 或 ACL。两组测试分别证明不同边界。任何通过结果都不证明 UI、离线、导出、production
identity 或六平台真人运行时。

### 5.5 验证同步提醒和逐设备通知开关

提醒测试分四层。第一次接触项目时，可以按以下顺序运行：

```bash
flutter test --no-pub \
  test/app/private_session_data_guard_test.dart \
  test/plans/drift_personal_planning_cache_test.dart \
  test/reminders/http_personal_action_reminder_gateway_test.dart \
  test/reminders/drift_device_reminder_preference_store_test.dart \
  test/reminders/reminder_schedule_math_test.dart \
  test/features/reminders/personal_action_reminder_panel_test.dart

npm --prefix backend/server run build
node --test backend/server/dist/test/personal-action-reminders.test.js

./tool/run_postgres_tests_in_docker.sh
```

第一条命令不启动手机模拟器。它在测试进程中检查：新设备默认关闭、权限拒绝不写假成功、详细内容必须预览确认、旧版设置降级为通用通知、登出后取消私人提醒、不同项目通知不互相覆盖、旅行后按新设备时区计算，以及 Web／Linux／Windows 的明确降级。第二组命令检查 Backend 只使用可信当前上下文，客户端不能伪造用户、项目或设备字段。

最后一条命令才启动 Docker。没有用过 Docker 也不需要先创建数据库：脚本会下载 PostgreSQL 16 镜像、启动临时容器、从 `0001` 运行到当前最高 migration、执行全部 check 和 fixture、导出并恢复数据库，然后删除容器。看到以下两行表示提醒数据库合同正在执行：

```text
check：verify_personal_action_reminders.sql
fixture：0022_personal_action_reminders.sql
```

`0022` fixture 会创建、读取、清除和重放提醒，并验证越界分钟、旧 revision 和跨用户读取都被拒绝。它不测试手机锁屏。系统权限弹窗、App 被终止后的实际触发、旅行换时区和 Android 厂商后台限制仍需真机测试。

### 5.6 验证系统通知送达与旅行时区

系统通知真机测试不使用 Docker。Docker 容器运行 PostgreSQL，不能模拟 Android、iOS 或 macOS 的通知中心、设备时区和 App 终止状态。

仓库提供独立探针。它不连接 Backend，也不需要测试账号：

```bash
flutter devices
git status --short
git rev-parse --short HEAD
flutter run \
  -t tool/reminder_delivery_probe.dart \
  -d <device-id> \
  --dart-define=REMINDER_PROBE_COMMIT=<commit>
```

先取得设备 ID，并确认 `git status --short` 没有输出。随后取得 commit，再替换命令中的尖括号内容。探针拒绝缺失或无效的 commit。它只使用通用通知文案，分别记录安排、通知仍活跃的观察和用户交互，不把点击时间称为实际送达时间。

完整的权限、前台、后台、终止和旅行测试步骤见[提醒送达与旅行时区真机 Spike](../spikes/reminder-delivery-and-travel-time-zone.md)。没有真机时保留 `pending`，不能用 build 或单元测试替代。

### 5.7 验证个人阶段变更汇总读取

Slice 6AE-1 改动 Backend HTTP、PostgreSQL bridge、索引和测试。Slice 6AE-2 在不增加 Drift 或
离线历史同步的前提下增加 Flutter typed gateway 和个人页面。先运行无数据库的 Backend 检查：

```bash
npm --prefix backend/server run check
npm --prefix backend/server test
```

这些测试必须覆盖 Bearer 验证先于 query shape、重复／额外 query、UTC `Z` 规范化、GET body、
`Cache-Control: no-store`、稳定的 `401`／`400`／`403`／`503`，以及成功 envelope 的 exact keys、
安全整数、不变量和零 PII。Store 必须只把可信 issuer／subject 和期间交给 bridge，不能接受
客户端 actor、workspace 或 project。

然后运行真实 PostgreSQL 套件：

```bash
./tool/run_postgres_tests_in_docker.sh
```

完整套件会从空库应用 `0051_personal_relationship_stage_change_summary.sql`，运行
`verify_personal_relationship_stage_change_summary.sql` 和 `0050_personal_relationship_stage_change_events.sql`，
再在 Node 24 容器中运行阶段变更 adapter integration。检查必须证明 runtime 只有 bridge `EXECUTE`、
`PUBLIC` 无执行权、`search_path` 固定、关闭顺序扫描后的 `EXPLAIN` 能使用 actor／project／
changed-at 部分索引，且
重复 revision 失败关闭。integration 必须对账 `5` 个事件、`4` 个不同关系、`3` 个上升、`2` 个下降
和空期间四个零。SQL fixture 另证实已结束 assignment 和匿名化对象的此前合格事件仍计入；函数
定义检查必须确认没有 target status、assignment 或 lifecycle 过滤，且 lifecycle-only／note-only
不计入。该 `EXPLAIN` 是索引可用性的结构检查，不预测生产数据分布下的成本计划；生产仍要执行
正常 `ANALYZE` 并监测查询计划。

Docker runner 还会执行已注册的并发脚本、checksum 检查和 dump／restore。0051 check 证明当前项目
指针锁先于 snapshot aggregate。只能在看到 Node integration、恢复库 check 和最后的总成功标志后，记录为 Backend→PostgreSQL 通过。这个
结果不代表生产 Supabase 身份、真实用户资料或任何 Flutter／真机功能已验收。

Flutter 测试不在 Docker 中运行。它们使用本机 Flutter SDK，验证 typed gateway、页面状态、
scope 隔离和可访问性；Docker 仍只负责真实 PostgreSQL 与 Backend adapter 边界。从仓库根目录运行：

```bash
flutter test --no-pub test/features/contact_metrics/relationship_stage_change_summary_test.dart
flutter test --no-pub test/features/contact_metrics/http_relationship_stage_change_summary_gateway_test.dart
flutter test --no-pub test/features/contact_metrics/relationship_stage_change_summary_panel_test.dart
flutter test --no-pub test/app/app_dependencies_test.dart test/app/tongxingzhe_app_test.dart
```

第一组检查四个计数、UTC 期间和可信时刻不变量。第二组检查请求只有 `from_utc`／`until_utc`、
Bearer 更新、HTTP 错误分类和 exact-key 解析。第三组检查 loading、成功、全零、失败、重试、
项目／期间变化、同步完成、项目设置返回、App 恢复、迟到响应、320 px、200% 字号、键盘路径和
屏幕阅读器语义。最后一组确认正式
composition root 注入并关闭 gateway，且只有 personal workspace 发起读取。

若 Flutter 测试通过但 Docker 失败，只能说明客户端合同内部一致，不能说明它与真实 PostgreSQL
bridge 对账成功。反过来，Docker 通过也不能代替 Flutter 页面和可访问性测试。两组都通过后，
才可以记录本地客户端合同与 Backend→PostgreSQL 分层证据齐全；它不是 Flutter→实际 Backend 的
端到端验收。生产 Supabase 身份和真机结果仍须单独验证。

## 6. Docker PostgreSQL 套件怎样运行

### 6.1 最短用法

先启动 Docker，再从仓库根目录执行：

```bash
./tool/run_postgres_tests_in_docker.sh
```

脚本默认使用 `postgres:16` 和 `node:24-bookworm`。首次运行时，Docker 会下载这两个镜像；Node 阶段还会从 npm registry 下载 `backend/server/package-lock.json` 指定的依赖。后续运行会复用本机镜像，但每个一次性 Node 容器仍会重新运行 `npm ci`，除非你在 Docker 环境外另行配置 npm cache。

Node 24 容器使用与 PostgreSQL 容器相同的 network namespace。它通过临时 `DATABASE_URL` 访问 `tongxingzhe_test`。脚本把 Backend 源码和共享 fixture 从只读仓库挂载复制到一个临时 work volume，再运行 `npm ci --ignore-scripts` 和编译。这个做法也适用于没有 `node_modules` 或 `dist` 的全新 checkout。Node 阶段不公开端口，也不连接 production。

### 6.2 脚本按什么顺序工作

脚本执行以下步骤：

1. 确认 Docker CLI 和 daemon 可用；
2. 建立名称含当前进程号的临时 PostgreSQL 容器；
3. 等待 PostgreSQL 健康检查通过；
4. 把数据库目录和全部正式并发脚本复制到容器；
5. 在独立数据库运行真实旧版本 fixture 升级阶段；
6. 从空库执行全部 migration，再执行一次 checksum 重放；
7. 运行全部 schema／权限 check 和可回滚 synthetic fixture；
8. 建立一次性的 Node 24 容器，编译 Backend，执行正式 runner 明确列出的全部 PostgreSQL adapter integration 入口；
9. 按文件名运行全部正式并发脚本，用独立数据库会话检查锁、撤权和唯一性合同；
10. 修改 migration 的临时副本，确认 runner 拒绝 checksum 漂移；
11. 执行 `pg_dump`，启动没有源 cluster roles 的第二个 PostgreSQL 容器；
12. 用 `postgres_prepare_restore_roles.sh` 建立 archive 所需的无登录角色，恢复后再运行全部 check 和 fixture；
13. 成功后删除两个 PostgreSQL 容器、Node 容器、临时 work volume 和本机临时 dump。

这组步骤同时验证新安装、重复部署、Backend→PostgreSQL 结果分类、并发、最小权限和备份恢复。多数 fixture 使用 `BEGIN` 与 `ROLLBACK`；跨事务时间验证可合法提交随机 synthetic setup／handoff，由临时库清理。并发脚本也会提交 synthetic 行，这些行会随 dump 进入恢复库；它们不是 production 数据。

Node 阶段按[正式 runner](../../tool/run_postgres_tests_in_docker.sh)中的必选入口编译并运行，不按历史文档数量推断覆盖。
当前包含地点来源、组织治理及项目安排、个人关系阶段／同意和匿名管理报告读取。开关测试用
runtime role 验证未配置、启用、幂等重放、冲突、停用和回滚；比例测试再对账 `not_enabled` 与
启用后的 `ready 0 / 0`；阶段变更 integration 对账 `5 / 4 / 3 / 2` 和空期间，SQL fixture 与独立
并发脚本分别覆盖匿名化历史和当前项目锁。
如果入口缺失、编译失败或真实 Backend 到 PostgreSQL 的任一断言失败，脚本会在这一步停止；设置
`KEEP_POSTGRES_TEST_CONTAINER=1` 后，PostgreSQL 容器会保留供检查。不能把前面的 SQL 通过单独
记为 Backend 集成通过。

#### 6.2.1 真实旧负责人交接 claim 升级（Issue #420，MANUAL-099）

新建库先应用全部 migrations 再运行0097 fixture，只证明当前 writer 的首次交接和历史重试；当前schema的dump／restore也不等于旧成功claim升级。7BN在同一临时容器的独立库建立真实0001至0096，使用当时有效的runtime writer，分事务提交组织创建和成功交接。原五字段receipt及完整app_data／app_private业务快照随后保留供比较。

该旧库仅应用0097和0098，升级本身不改变业务行。再合法交接给后继所有者，结束原actor和target的组织成员关系；原actor账号和后继关系仍active。原actor重放原request时，五字段receipt必须逐字段相同，不能重新要求已结束的首次执行资格或重写owner、membership、claim、audit等事实。重复baseline及upgrade migrations验证checksum后跳过，完整业务快照仍相同。

直接运行现有完整runner即可。快照使用pg_dump固定测试nonce与Bash内建字符串比较，不要求Linux宿主安装shasum。通过时先看到旧claim升级标志，最后还须看到完整套件通过、独立恢复与清理；合成Docker／CI不证明生产升级、生产Auth或六平台真人验收。

#### 6.2.2 真实旧待审批记录升级（Issue #418，MANUAL-098）

7BM在另一个独立库只应用0001至0098，核对97个版本、最大0098，以及0099 reader尚不存在。旧runtime writer真正提交分享link和pending application；另一个postgres会话从已提交旧行捕获application/link UUID及submitted/expiry的UTC六位小数原值，再只应用0099。

新runtime reader必须让合法owner读到与原四字段jsonb完全相同的item，非owner收到精确42501 Forbidden。仅检查日期格式或两时间相差168小时不足以证明旧时间没有一起漂移；读取结果必须与升级前实际存储值比较。捕获预期值的测试postgres权限不会转授runtime，新reader仍没有底表权限。

第二次0099部署必须验证checksum并跳过。升级、重跑及两种reader调用之后，完整app_data/app_private data-only dump字符串必须不变；固定测试nonce使比较稳定，不要求宿主shasum。运行现有完整runner，在新安装、全部既有检查／并发、checksum漂移拒绝和独立恢复一起通过后才交付。该合成旧记录升级证明不等于生产升级、生产Auth或真人验收。

#### 6.2.3 真实旧组织创建 claim 升级（Issue #436，MANUAL-103）

7BU在独立库只应用0001至0094，并确认0095尚未执行。旧runtime writer提交一次组织创建，保留原五字段receipt及既有app_data／app_private业务快照；随后只应用0095。

0095可以增加空的创建请求tombstone表并替换私有writer，但不能回填或改写旧workspace、membership、owner assignment、claim或audit。原active actor使用相同request和canonical payload时，必须逐字段返回原receipt。精确replay不能创建第二个组织或增加相关业务行。

第二次0095部署必须验证checksum并跳过。快照比较排除升级新建的空tombstone表，并单独确认该表没有记录；升级、精确replay和checksum重跑后，其余业务数据必须不变。直接运行完整runner，在空库重建、既有检查／并发、checksum漂移拒绝和独立恢复一起通过后才交付。该合成旧记录升级证明不等于生产升级或生产Auth。

#### 6.2.4 真实旧待审批申请批准升级（Issue #437，MANUAL-104）

7BV在独立库只应用0001至0093，并确认0094 approval bridge尚不存在。既有upgrade fixture通过真实0092 link writer和0093 submit writer提交分享链接与待审批申请；随后只应用0094。升级本身不能改变既有app_data／app_private业务行。

当前组织所有者通过runtime bridge批准原application。五字段receipt必须引用原application与organization，并返回新普通成员关系及数据库批准时间。claim的link、applicant、submitted和expires保持原值；新增membership指向原applicant，其active时间与approved claim和approved audit相同。批准不能增加owner assignment、project membership或capability grant。

同一申请的exact replay必须逐字段返回原receipt，且不增加membership或audit。第二次0094部署验证checksum并跳过，已批准业务快照仍不变。直接运行完整runner，在空库重建、既有检查／并发、checksum漂移拒绝和独立恢复一起通过后才交付。该合成升级证明不等于生产升级或生产Auth。

#### 6.2.5 真实旧分享链接提交升级（Issue #439，MANUAL-105）

7BW在独立库只应用0001至0092，并确认0093 application表和submit bridge尚不存在。旧runtime writer提交一个live分享链接，保留五字段receipt、claim及唯一created audit；随后只应用0093。升级必须保留原link lineage，新增的application表在提交前保持为空。

active non-member applicant通过旧link提交固定application UUID。六字段receipt中的application和link UUID必须各自保留，organization沿用原link。application使用数据库提交时间，并建立独立的submitted加168小时期限；approval字段保持为空。唯一submitted audit保留contract、application、link、workspace和提交时间，不引用membership。

提交与exact replay不能新增organization membership、owner assignment、project membership或capability grant。同一application和link的exact replay逐字段返回原receipt，且不增加claim或audit。第二次0093部署验证checksum并跳过，业务快照仍不变。完整runner还须通过空库重建、既有检查／并发、checksum漂移拒绝和独立恢复。该合成升级证明不等于生产升级或生产Auth。

#### 6.2.6 真实旧 0086 负责人交接 claim 升级（Issue #441，MANUAL-106）

7BX在独立库只应用0001至0087，并核对86个版本及原0086 private writer。upgrade fixture使用真实0084 runtime writer创建组织，再由原0086 runtime writer提交负责人交接。它保存原五字段receipt，并确认旧owner结束、新owner开始、claim和唯一audit使用同一交接时间。

runner保存private function的OID、owner、ACL和完整app_data／app_private业务快照，再只应用0088。0088必须保留函数身份，把首次执行的当前授权时间改为锁后`clock_timestamp()`，并保持旧业务行不变。原actor此时已失去owner身份；只要账号仍active，同request、workspace和target的exact replay必须逐字段返回原receipt，且不能新增owner assignment、claim、audit或其他业务行。

第二次0088部署必须验证checksum并跳过，业务快照仍不变。7BX证明原0086 writer的claim可以穿过0088替换；7BN另行证明0088时代的claim可以穿过0097／0098。直接运行完整runner，在空库重建、既有检查／并发、checksum漂移拒绝和独立恢复一起通过后才交付。该合成升级证明不等于生产升级或生产Auth。

#### 6.2.7 真实旧定向邀请预览升级（Issue #443，MANUAL-107）

7BY在独立库只应用0001至0090，并核对89个版本及0091 preview reader不存在。upgrade fixture建立owner与target的最小前置事实。

旧0087 runtime writer随后签发pending定向邀请。五字段receipt必须与claim的invitation、workspace、签发时间和168小时expiry一致。claim、tombstone、invitation_issued audit总数固定为1／0／1，target仍无组织membership。

runner只应用0091。升级不能改写旧invitation或其他app_data／app_private业务行。绑定target通过runtime调用新reader后，四字段preview必须返回固定contract、原invitation UUID、组织原名和与旧claim相同的expiry。

preview后的完整业务快照必须与调用前相同。第二次0091部署验证checksum并跳过，快照仍不变。现有0091 fixture继续覆盖wrong target、过期、恢复期、ACL和时间边界；7BY只补充真实旧writer记录的分阶段升级证据。该合成证据不等于生产升级或生产Auth。

#### 6.2.8 真实旧组织目录升级（Issue #446，MANUAL-108）

7BZ在独立库只应用0001至0088，并核对87个版本及0089目录reader不存在。upgrade fixture通过真实0084 runtime writer创建projectless组织。writer把带首尾空格的输入保存为canonical组织名。五字段receipt必须与workspace、active owner membership和assignment一致，且不得建立project membership或capability。

runner只应用0089。升级不能改写旧组织或其他app_data／app_private业务行。原actor通过runtime调用新目录reader时，单行两字段结果必须返回旧workspace UUID和writer保存的canonical组织名。reader不返回owner、project或capability，也不能新增或改写业务行。

目录读取后的完整业务快照必须与升级后相同。第二次0089部署验证checksum并跳过，快照仍不变。现有0089 fixture继续覆盖目录排序、资格边界、拒绝和ACL；7BZ只补真实旧writer记录的分阶段升级证据。该合成证据不等于生产升级或生产Auth。

#### 6.2.9 真实旧邀请成员自助退出升级（Issue #448，MANUAL-109）

7CA在独立库只应用0001至0089，并核对88个版本和最大版本0089。此时0090的三张self-leave表和两个writer尚不存在。

upgrade fixture用真实0084 runtime writer创建组织，再用真实0087 runtime create／accept writers让target成为普通成员。它保存唯一五字段accept receipt，并核对claim、issued／accepted audit和active membership。

target没有owner assignment、project membership、capability grant或对象分配。

runner随后只应用0090。比较旧业务快照时排除0090新增的三张self-leave表，并单独确认三张表仍为空；其余app_data／app_private事实必须逐字不变。target以固定request UUID调用runtime bridge后，单行四字段receipt必须返回固定contract、原workspace、旧accept receipt的membership UUID和数据库effective time。

该membership的inactive time、self-leave claim和唯一audit共用receipt effective time。claim／tombstone／audit总数固定为1／0／1。

旧invitation claim与issued／accepted audit保持不变。owner membership与assignment仍active。organization membership不增行，project、capability和对象分配仍为零。

同request exact replay必须逐字段返回原四字段receipt，且不增加或改写业务行。第二次0090部署验证checksum并跳过，最终快照仍不变。现有0090 fixture继续覆盖当前schema负例、ACL和并发；7CA只补真实旧writer记录的分阶段升级证据。该合成证据不等于生产升级或生产Auth。

#### 6.2.10 真实旧批准成员项目安排升级（Issue #450，MANUAL-110）

7CB在独立库只应用0001至0095。runner核对精确94个migration和最大版本0095。此时0096的三张assignment表、private writer和runtime bridge均不存在。

upgrade fixture先调用0084组织创建writer和0092 link创建writer。它再调用0093 application提交writer和0094批准runtime writer。

这条路径建立owner和已批准普通成员，并保存唯一五字段approval receipt。link、submitted／approved audit、普通membership和owner lineage必须与receipt一致。

仓库没有组织项目创建writer。fixture因此只直接建立一个active organization project，不借此声称项目创建路径已覆盖。升级前的project membership、capability grant和promotion-target assignment均为零。

runner只应用0096。排除三张新表后，升级前后的app_data／app_private数据快照必须逐字不变。runner还单独确认三张新表为空。

owner用固定request UUID调用runtime bridge。唯一七字段receipt返回固定contract、原workspace／project和旧approval membership。它也返回新child membership、数据库active time和空inactive time。

child、claim和唯一audit的相关字段必须与receipt一致。claim／tombstone／audit总数为1／0／1。

旧link、application、approval、organization membership和owner assignment保持不变。capability和promotion-target assignment仍为零。同request exact replay逐字段返回原receipt且不改数据。第二次0096部署必须命中checksum skip，最终快照仍不变。

现有0096 fixture继续覆盖负例、ACL、隔离级别、恢复期和并发矩阵。7CB不重复这些检查。该合成Docker／CI证据不等于生产升级或真实Auth。

#### 6.2.11 真实旧组织分享链接创建升级（Issue #452，MANUAL-111）

7CC在独立库只应用0001至0091。runner核对精确90个migration和最大版本0091。此时0092的三张link表、三个保护函数、private create writer及runtime create／preview bridges均不存在。

upgrade fixture用真实0084 runtime writer创建组织。输入名称含首尾空格；五字段creation receipt必须与canonical workspace、active owner membership／assignment、creation claim和唯一audit逐字段一致。项目、project membership、capability grant和promotion-target assignment均为零。

runner只应用0092。排除三张新表后，升级前后的app_data／app_private数据快照必须逐字不变。三张新表在升级后均为空。

原owner用固定link UUID调用runtime create bridge。唯一五字段receipt必须返回固定contract、原workspace、位于调用墙钟边界内的有限数据库issued time，以及精确晚168小时的expiry。claim和唯一`link_created` audit逐字段与receipt一致；claim／tombstone／audit总数为1／0／1。

同一active identity调用preview bridge。唯一四字段结果必须返回固定preview contract、原link UUID、旧组织的canonical名称和首次create的expiry。preview不得写入数据。

旧organization membership和owner assignment保持精确1／1。项目、project membership、capability和全历史promotion-target assignment仍为零。同link exact replay逐字段返回原create receipt且不改数据。第二次0092部署必须命中checksum skip，最终快照仍不变。

现有0092 fixture继续覆盖当前schema负例、ACL、恢复期和并发矩阵。7CC不重复这些检查。该合成Docker／CI证据不等于生产升级或真实Auth。

#### 6.2.12 真实旧组织定向邀请升级（Issue #453，MANUAL-112）

7CD在独立库只应用0001至0086。runner核对精确85个migration和最大版本0086。此时0087的三张定向邀请表、三个保护函数、两个private writers及两个runtime bridges均不存在。

upgrade fixture用真实0084 runtime writer创建组织。输入名称含首尾空格；五字段creation receipt必须与canonical workspace、active owner membership／assignment、creation claim和唯一audit逐字段一致。target只建立active app user与external identity，不预建业务membership。项目、project membership、capability grant和promotion-target assignment均为零。

runner只应用0087。排除三张新表后，升级前后的app_data／app_private数据快照必须逐字不变。三张新表在升级后均为空。

原owner用固定invitation UUID调用runtime create bridge。唯一五字段receipt必须返回固定contract、原workspace、位于调用墙钟边界内的有限数据库issued time，以及精确晚168小时的expiry。target再调用runtime accept bridge；唯一五字段receipt必须返回同一contract／invitation／workspace、新普通membership和数据库accepted time。

claim的owner、target、workspace、issued／expiry、accepted time和accepted membership必须与两张receipts一致。`invitation_issued`与`invitation_accepted`两条audit分别绑定相同字段；claim／tombstone／audit总数为1／0／2。组织membership总数为2，active current owner仍为1，creation claim／audit保持1／1。项目、project membership、capability和全历史promotion-target assignment仍为零。

接受后先重放accept、再由owner重放create。两次exact replay必须逐字段返回原receipts，且不增加或改写业务行。第二次0087部署必须命中checksum skip，最终快照仍不变。

现有0087 fixture继续覆盖当前schema的wrong-target、过期、恢复期、ACL、unlink和并发矩阵。7CD不重复这些检查。该合成Docker／CI证据不等于生产升级或真实Auth。

#### 6.2.13 真实旧组织负责人交接升级（Issue #456，MANUAL-113）

7CE在独立库只应用0001至0085。runner核对精确84个migration和最大版本0085。此时0086的三张owner-transfer表和五个相关函数均不存在。

upgrade fixture用真实0084 runtime writer创建组织。五字段creation receipt必须与canonical workspace、actor active membership、原owner assignment、creation claim和唯一audit逐字段一致。

0085基线没有成员准入writer。fixture因此只为ORG-009的active same-organization target前置条件，直接建立一个固定target organization membership。它不需要target external identity，也不代表生产准入、Auth、HTTP、邀请或批准证据。升级前membership总数为2，owner assignment总数和current owner均为1，target不是owner。项目、project membership、capability grant和全历史promotion-target assignment均为零。

runner只应用0086。排除三张新表后，升级前后的app_data／app_private数据快照必须逐字不变；三张新表也必须保持0／0／0。

原owner用固定request、workspace和target membership调用runtime bridge。唯一五字段receipt必须返回固定contract、原workspace、旧owner assignment、新owner assignment和有限数据库effective time。时间下界在调用前的独立已提交数据库事务中取得，避免用同一transaction timestamp建立错误边界。

claim和唯一audit必须与receipt逐字段对齐；claim／tombstone／audit总数为1／0／1。旧0084 owner assignment必须是receipt返回的previous assignment，并精确结束于effective time。新assignment绑定target membership，在同一effective time开始且保持active。assignment总数为2，current owner总数为1，两个organization memberships保持active。creation claim和audit保持1／1，项目和授权事实仍为零。

原actor已不再是owner，但相同request的exact replay必须逐字段返回原receipt，且完整业务快照不变。重复0001至0085部署必须精确命中84个checksum skip，不得出现新执行；重复0086也只允许checksum skip，最终快照保持不变。

现有0086 fixture继续覆盖当前schema负例、ACL、恢复期、不可变性和并发；#441已覆盖0087→0088 writer替换。7CE不重复这些检查。该合成Docker／CI证据不等于生产升级或真实Auth。

#### 6.2.14 真实旧同意占比快照替代升级（Issue #458，MANUAL-114）

7CF在独立库只应用0001至0082。runner核对精确81个migration和最大版本0082。此时0083的consent-ratio replacement表与provenance、trust、validation、replacement和lifecycle五个函数均不存在。

upgrade fixture只直接建立一个固定active actor、organization／project memberships、`release_management_reports` capability和UTC reporting-time-zone前置。这些关系逐项绑定同一固定project，只为真实writers提供授权上下文，不代表生产Auth、HTTP、组织准入或真人平台证据。

fixture通过既有0073 configuration writer启用`follow_up_consent_ratio@1`。同一psql session先调用真实0075 release writer建立`approved_baseline`，提交后等待至少10 ms，再在新事务建立`approved`，以确保第二个cutoff严格较晚且可见已提交的first snapshot。两份17字段release receipts不包含report values；first的compared pointer为null，second指回first，两者同lineage／report／version、递增cutoff、snapshot previous pointer、唯一released snapshot、attempt和release-family claim均逐字段对齐。

在升级前，fixture通过同一configuration writer将opt-in设为`not_enabled`。snapshot、release attempt和原release-family claim的完整JSON字节保持不变。runner随后只应用0083；排除新replacement表后，升级前后旧app_data／app_private数据快照必须逐字不变，新表初始为空。

授权actor以固定request将first登记为由second替代。唯一十一字段receipt必须只包含contract、request、project、lineage、report、version、superseded snapshot、replacement snapshot、`late_accepted_data`原因、declared time和`completed`状态。replacement row的actor、workspace、organization／project memberships、capability grant、authorization time和result document必须与receipt对齐；replacement-family claim与row均为1。

first lifecycle必须是`superseded`并指向second，second必须是`active`且replacement snapshot为null；两份输出均精确五字段且不包含report values。replacement前后原两份snapshot、attempt和release-family claim的完整字节不变，且不产生新snapshot或release attempt。

相同actor、request、project、snapshot pair和reason的exact replay必须逐字段返回原receipt，且完整业务快照不变。重复0001至0082部署必须精确命中81个checksum skip；重复0083也只允许checksum skip，最终快照保持不变。

现有0083 fixture继续覆盖当前schema的原因allowlist、跨project／lineage、stale head、分叉／循环、ACL、不可变性和并发矩阵。7CF不重复这些检查，也不声称生成、更新或泄露受保护报告。

#### 6.2.15 真实旧兴趣快照替代升级（Issue #460，MANUAL-115）

7CG在独立库只应用0001至0081。runner核对精确80个migration和最大版本0081。此时0082的interest replacement表、snapshot read policy、provenance／trust／validation／replacement／lifecycle五个函数都不存在，共享request-family check也尚未接受interest replacement family。

upgrade fixture只直接建立固定active actor、organization／project memberships和`release_management_reports` capability。这些关系逐项绑定同一固定project，只为真实timezone、0062 release和0082 replacement writers提供授权上下文，不代表生产Auth、HTTP、组织准入或真人平台证据。fixture调用真实timezone writer建立UTC version 1。

同一psql session先调用真实0062 interest release writer建立`approved_baseline`，提交后等待至少10 ms，再在新事务建立`approved`。两份receipt都精确为17字段且不包含report values：first的compared pointer为null、shared／assessed为0／0，second指回first、shared／assessed为2／10；两者reason为空且source sequence为0。

fixture逐字段核对receipt、snapshot、interest release attempt和release-family claim。second cutoff必须严格较晚，previous pointer指向first，authorization、attempt cutoff、snapshot cutoff和released time一致。两份protected report的privacy policy、source scope和除data cutoff外的periods相同，source watermark不回退。升级前保存两份snapshot、两份attempt和两份release-family claim的完整JSON字节；runner另以固定restrict key取得app_data／app_private dump。

runner随后只应用0082。排除新replacement表后，升级前后旧业务dump必须逐字不变，新表初始为空。授权actor以固定request将first登记为由second替代；唯一十一字段receipt只含contract、request、project、lineage、report、version、superseded snapshot、replacement snapshot、`late_accepted_data` reason、declared time和`completed`状态。

replacement row的actor、workspace、organization／project memberships、capability grant、authorization time和result document必须与receipt对齐，replacement-family claim与row均为1。first lifecycle必须为`superseded`并指向second，second必须为`active`且replacement snapshot为null；两份输出都精确五字段，不含report values或PII。

替代前后原六行历史字节不变，snapshot和attempt仍各为2，不生成新release事实。相同actor、request、project、snapshot pair和reason的exact replay必须返回原receipt，完整业务dump不变。重复0001至0081部署精确命中80个checksum skip；重复0082只允许一个checksum skip，最终dump保持不变。

现有0082 fixture继续覆盖当前schema的负例、ACL、不可变性、多段chain和并发矩阵。7CG不重复这些检查，也不声称生成、更新或泄露受保护报告。

#### 6.2.16 真实旧 current-city 快照替代升级（Issue #462，MANUAL-116）

7CH在独立库只应用0001至0079。runner核对精确78个migration和最大版本0079。此时0080的current-city replacement表、snapshot read policy、provenance／trust／validation／replacement／lifecycle五个函数都不存在，共享request-family check也尚未接受current-city replacement family。

upgrade fixture只直接建立固定active actor、organization／project memberships和`release_management_reports` capability。这些关系逐项绑定同一固定project，只为真实timezone、region-tree publish、0057 release和0080 replacement writers提供授权上下文，不代表生产Auth、HTTP、组织准入或真人平台证据。fixture调用真实timezone writer建立UTC version 1；最小draft tree只含一国、一城和一个boundary，再由真实publish writer发布为current，固定tree version和fingerprint逐字段对齐。

同一psql session先调用真实0057 current-city release writer建立`approved_baseline`，提交后等待至少10 ms，再在新事务建立`approved`。两份receipt都精确为16字段且不包含report values：first的compared pointer为null，second指回first；两者reason为空，target tree／fingerprint一致。

fixture逐字段核对receipt、snapshot、current-city release attempt和release-family claim。second cutoff必须严格较晚，previous pointer指向first，authorization、attempt cutoff、snapshot cutoff和released time一致。两份protected report的privacy policy、source scope和source watermark，以及除data cutoff外的target context和periods相同。升级前保存两份snapshot、两份attempt和两份release-family claim的完整JSON字节；runner另以固定restrict key取得app_data／app_private dump。

runner随后只应用0080。排除新replacement表后，升级前后旧业务dump必须逐字不变，新表初始为空。授权actor以固定request将first登记为由second替代；唯一十一字段receipt只含contract、request、project、lineage、report、version、superseded snapshot、replacement snapshot、`late_accepted_data` reason、declared time和`completed`状态。

replacement row的actor、workspace、organization／project memberships、capability grant、authorization time和result document必须与receipt对齐，replacement-family claim与row均为1。first lifecycle必须为`superseded`并指向second，second必须为`active`且replacement snapshot为null；两份输出都精确五字段，不含report values或PII。

替代前后原六行历史字节不变，snapshot和attempt仍各为2，不生成新release事实。相同actor、request、project、snapshot pair和reason的exact replay必须返回原receipt，完整业务dump不变。重复0001至0079部署精确命中78个checksum skip；重复0080只允许一个checksum skip，最终dump保持不变。

现有0080 fixture继续覆盖当前schema的原因allowlist、跨project／lineage、stale head、分叉／循环、ACL、不可变性和并发矩阵。7CH不重复这些检查，也不声称生成、更新或泄露受保护报告；最小合成区域树也不代表生产区域数据。

#### 6.2.17 真实旧 original-region 快照替代升级（Issue #464，MANUAL-117）

7CI在独立库只应用0001至0071。runner核对精确70个migration和最大版本0071。此时0072的original-region replacement表、snapshot read policy、provenance／trust／validation／replacement／lifecycle五个函数都不存在，共享request-family check也尚未接受original-region replacement family。

upgrade fixture只直接建立固定active actor、organization／project memberships、`release_management_reports` capability和最小questionnaire。这些关系逐项绑定同一固定project，只为真实timezone、region-tree publish、0068 release和0072 replacement writers提供授权与来源上下文。它们不代表生产Auth、HTTP、组织准入或真人平台证据。

fixture调用真实timezone writer建立UTC version 1，再用真实publish writer发布最小一国一城一boundary的source tree。两个已完成期间各有一条resolved contact revision，并使用同一source tree tuple。fixture在两次release前捕获固定`source_change_sequence`，且不在两次release之间新增change-feed事实。

同一psql session先调用真实0068 original-region release writer建立`approved_baseline`，提交后等待至少10 ms，再在新事务建立`approved`。两份receipt都精确为19字段且不包含report values。first的compared pointer为null，shared period／assessed cell为0／0。second指回first，shared period／assessed cell为2／2。两者reason为空，`source_change_sequence`精确等于预先捕获值。

fixture逐字段核对receipt、snapshot、original-region release attempt和release-family claim。`reporting_time_zone_version_number`为1并在receipt与attempt中一致。second cutoff必须严格较晚，previous pointer指向first，authorization、attempt cutoff、snapshot cutoff和released time对齐。两份protected report的identity、periods、privacy、source scope和source-tree tuple在递增cutoff外保持一致；`periods.reporting_time_zone`均为UTC，`source_change_sequence`完全相同。

升级前保存两份snapshot、两份attempt和两份release-family claim的完整JSON字节。runner另以固定restrict key取得app_data／app_private dump，随后只应用0072。排除新replacement表后，升级前后旧业务dump必须逐字不变，新表初始为空。

授权actor以固定request将first登记为由second替代。唯一十一字段receipt只含contract、request、project、lineage、report、version、superseded snapshot、replacement snapshot、`late_accepted_data` reason、declared time和`completed`状态。replacement row的actor、workspace、organization／project memberships、capability grant、authorization time和result document必须与receipt对齐，replacement-family claim与row均为1。

first lifecycle必须为`superseded`并指向second，second必须为`active`且replacement snapshot为null。两份输出都精确为五字段，不包含report values、区域名称、contact、contributor、坐标或PII。替代前后原六行历史字节不变，snapshot和attempt仍各为2，不生成新release事实。

相同actor、request、project、snapshot pair和reason的exact replay必须返回原receipt，完整业务dump不变。重复0001至0071部署精确命中70个checksum skip，重复0072只允许一个checksum skip，最终dump保持不变。

现有0072 fixture继续覆盖当前schema的原因allowlist、跨project／family、source-tree漂移、stale head、分叉／循环、ACL、不可变性和并发矩阵。7CI不重复这些检查，也不声称生成、更新或泄露受保护报告。最小合成区域树与contact revisions不代表生产区域或联系人数据。

#### 6.2.18 真实旧 channel 快照替代升级（Issue #466，MANUAL-118）

7CJ在独立库只应用0001至0066。0050没有对应migration文件，因此runner核对精确65个migration和最大版本0066，而不是按编号推算66个。此时0067的channel replacement表、snapshot read policy和provenance／validation／replacement／lifecycle四个函数都不存在。lifecycle writer role属于整个PostgreSQL cluster；同一runner中的其他数据库可能已建立该role，因此旧库边界不以全局role不存在为证据。

upgrade fixture只直接建立固定active actor、organization／project memberships、`release_management_reports` capability和最小questionnaire。这些关系逐项绑定同一固定project，只为真实timezone、0031 trusted-v2 release和0067 replacement writers提供授权与来源上下文。它们不代表生产Auth、HTTP、组织准入或真人平台证据。

fixture调用真实timezone writer建立UTC version 1，并为两个已完成UTC期间各建立10条voice contact。同一psql session先调用真实0031 trusted-v2 channel release writer建立`approved_baseline`，提交后等待至少10 ms，再在新事务建立`approved`。两份receipt都精确为14字段且不包含report values或contact值；first的compared pointer为null，second指回first，两者reason均为空。

fixture逐字段核对receipt、snapshot、delegated v1 release attempt、v2 release attempt和release-family claim。两份receipt使用固定channel report identity、同一lineage、query fingerprint和UTC timezone version 1；second cutoff严格较晚，previous pointer指向first，attempt cutoff、snapshot cutoff和released time一致。两份protected report除递增cutoff外保持相同。

升级前保存两份snapshot、两份delegated v1 attempt、两份v2 attempt和两份release-family claim的完整JSON字节。runner另以固定restrict key取得app_data／app_private dump，随后只应用0067。排除新replacement表后，升级前后旧业务dump必须逐字不变，新表初始为空。

授权actor以固定request将first登记为由second替代。唯一十一字段receipt只含contract、request、project、lineage、report、version、superseded snapshot、replacement snapshot、`late_accepted_data` reason、declared time和`completed`状态。replacement row的actor、workspace、organization／project memberships、capability grant、authorization time和result document必须与receipt对齐。

0067与后续replacement family不同：它只用shared claim ledger拒绝复用release UUID，不写replacement-family claim。替代后replacement row必须为1，原release-family claims仍为2，replacement request在shared claim ledger中仍为0。

first lifecycle必须为`superseded`并指向second，second必须为`active`且replacement snapshot为null。两份输出都精确为五字段，不包含report values、contact、contributor或PII。替代前后原八行历史字节不变，snapshot、delegated v1 attempt、v2 attempt和release claim仍各为2，不生成新release事实。

相同actor、request、project、snapshot pair和reason的exact replay必须返回原receipt，完整业务dump不变。重复0001至0066部署精确命中65个checksum skip，重复0067只允许一个checksum skip，最终dump保持不变。

现有0067 fixture继续覆盖当前schema的原因allowlist、跨project／lineage、stale head、分叉／循环、ACL、不可变性和并发矩阵。7CJ不重复这些检查，也不声称生成、更新或泄露受保护报告；20条合成contact不代表生产联系人数据。

#### 6.2.19 真实旧 channel 快照授权读取升级（Issue #468，MANUAL-119）

7CK在独立库只应用0001至0031。runner核对精确31个migration和最大版本0031。此时0032的access-events表、validator和reader函数均不存在。

upgrade fixture直接建立固定active publisher和viewer、同一organization／project的memberships、`release_management_reports`／`view_anonymous_analytics` capabilities与questionnaire前置。
它调用真实0029 timezone writer建立UTC version 1，为两个已完成UTC期间各建10条voice contact，再调用真实0031 trusted-v2 writer建立`approved_baseline`。fixture保存旧snapshot、v1 attempt和v2 attempt三行的完整JSON字节，作为升级前历史基线；这些行不是0032新建的审计。

runner随后只应用0032。排除新建的空access-events表后，升级前后的`app_data`／`app_private` data-only dump必须逐字不变；旧snapshot、v1 attempt和v2 attempt三行也必须逐字不变。升级后access-events表必须为空，不能因为migration自动补写读取记录。

授权viewer调用0032 private reader时，成功响应只能有七个键：`access_contract_id`、`access_event_id`、`requested_snapshot_id`、`resolved_snapshot_id`、`result_status`、`reason_code`和`protected_report`。`protected_report`必须与已保存的trusted-v2 snapshot逐字相同。该读取只追加一条17列value-free audit，列为`access_event_id`、`requested_by_app_user_id`、`organization_workspace_id`、`organization_membership_id`、`project_membership_id`、`capability_grant_id`、`capability_id`、`authorization_reference_at_utc`、`project_id`、`requested_snapshot_id`、`resolved_snapshot_id`、`report_id`、`report_version`、`query_fingerprint`、`accessed_at_utc`、`result_status`和`reason_code`。audit不保存`protected_report`、cells、contact、contributor、原始答案或其他报告值。

读取是非幂等操作。同一个合法viewer重复读取同一snapshot时，报告内容可以相同，但每次都产生新的`access_event_id`和新的audit行；它不是release writer的exact replay。现有0032 fixture继续覆盖重复读取，以及unknown／cross-project的`not_found`、legacy或不可信来源、release-only、过期授权和无项目成员等负例。失败读取不返回`protected_report`，也不能借此改写旧发布历史。

从仓库根目录运行完整套件：

```bash
./tool/run_postgres_tests_in_docker.sh
```

套件会在源库先验证0031基线、运行upgrade fixture、只应用0032，再重放0001至0031和0032。必须分别看到31个基线migration与0032的checksum skip，并看到旧三行历史和非审计业务dump保持不变。只调试当前0032合同时，可在确认数据库不是production后运行：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/postgres_migrate.sh
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_authorized_management_report_snapshot_read.sql
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/fixtures/0032_authorized_management_report_snapshot_read.sql
```

check验证对象、函数属性、不可变audit和最小ACL；fixture验证trusted read、重复读取、负例、value-free audit和UPDATE／DELETE拒绝。Docker／CI中的合成PostgreSQL证据只证明当前数据库合同，不证明生产Auth、HTTP、runtime bridge、真人平台或服务交付审计提交。

#### 6.2.20 真实旧 channel 快照 runtime bridge 升级（Issue #470，MANUAL-120）

7CL在独立库只应用0001至0032。runner核对精确32个migration和最大版本0032；0033 runtime exact-identity bridge尚不存在。

upgrade fixture复用真实0029 timezone writer与0031 trusted-v2 writer。它先建立旧`approved_baseline`和trusted-v2 snapshot，再调用0032 private reader。旧库因此留下同一报告的一条17列value-free access audit。固定external identity、snapshot、v1 attempt、v2 attempt和旧audit都是升级前历史，不是0033新建的事实。

runner随后只应用0033。该migration只增加四参数 `app_data.read_authorized_management_report_snapshot_v1` bridge。它接收Backend已验证的 exact `issuer + subject`、显式project UUID和snapshot UUID，映射已存在且active的内部用户，再调用0032 private reader。bridge必须是 `SECURITY DEFINER`、`VOLATILE`，固定 `search_path = pg_catalog`。`PUBLIC`不得执行。`tongxingzhe_runtime`只获这个bridge的最小 `EXECUTE`，不能使用`app_private`、执行private reader或读取identity、snapshot、audit等底表。

runtime以同一固定external identity读取同一旧报告。成功报告仍来自旧snapshot，只允许新增第二条17列value-free audit；0033不得建立app user、workspace或project，也不得复制报告值。旧snapshot、delegated v1／v2 attempt、external identity、0032留下的旧audit，以及排除access-events表数据后的`app_data`／`app_private`业务dump必须逐字不变。

从仓库根目录运行完整套件：

```bash
./tool/run_postgres_tests_in_docker.sh
```

套件会先验证0032旧库和一条既有audit，再运行upgrade fixture。应用0033后，套件以runtime role读取同一旧报告。最后重放0001至0032和0033。必须分别看到32个基线migration与0033的checksum skip。套件还必须看到第二条17列value-free audit。旧历史、固定identity和排除audit业务dump必须保持不变。现有0033 fixture继续覆盖unknown／cross-project、legacy或不可信来源与release-only等负例。它不覆盖停用identity。

Docker／CI中的合成PostgreSQL证据只证明当前migration、exact-identity bridge、private reader委托和ACL合同，不证明生产Auth、HTTP、token验证、network、client delivery或真人数据。

#### 6.2.21 真实旧导航选择与 channel 快照目录升级（Issue #471，MANUAL-121）

7CM在独立库只应用0001至0034。runner核对精确34个migration和最大版本0034；0035 directory access-events表、validator、private reader与runtime bridge均不存在。

upgrade fixture复用真实0029 timezone writer和0031 trusted-v2 writer，建立一份旧`approved_baseline` channel snapshot。它再调用真实0034 `app_data.select_management_analysis_context_v1` selector。
固定external identity和同一active project保存唯一current context。snapshot、v1 attempt、v2 attempt、external identity和current context都是升级前历史，不是0035新建的事实。

runner随后只应用0035。runtime使用固定`issuer`／`subject`和显式project UUID调用directory bridge。directory bridge必须重新确认当前identity、组织membership、project membership、view grant和project状态。它不能把0034保存的context当作token。它不能把排序第一项称为current、latest或最新有效。

成功响应必须只有四个根键：`access_contract_id`、`access_event_id`、`project_id`和`snapshots`，且`snapshots`数组恰有一项。唯一目录项必须只有六个键：`snapshot_id`、`report_id`、`report_version`、`reporting_time_zone`、`data_cutoff_utc`和`released_at_utc`。六个值必须与升级前旧snapshot和成功v2 attempt逐字段一致。

一次目录读取只新增一条12列`completed` value-free audit，且`returned_snapshot_count=1`。audit不保存snapshot ID、report metadata、`protected_report`、cells、contact、contributor、原始答案、报告统计值或其他报告内容。它只保存授权链、project和返回数量所需的非内容事实。directory audit必须保持不可变。runtime role只能获得这个bridge的最小`EXECUTE`。它不能直接读取private snapshot、attempt、directory audit、identity、context或授权表。`PUBLIC`不得执行。

旧snapshot、v1／v2 attempt、external identity和current context必须逐字不变。排除新directory access-events表后，升级前后的`app_data`／`app_private`业务dump必须逐字相同。重放0001至0034应看到34个checksum skip，重放0035应看到1个checksum skip。

现有0035 fixture和并发脚本继续负责20项上限、`data_cutoff_utc`／`released_at_utc`／`snapshot_id`排序、legacy排除、空目录、unknown／unauthorized、audit不可变性和目录读取与撤权竞争。7CM不重复这些检查，只验证旧记录穿过0035后的目录读取和数据保存边界。

从仓库根目录运行完整套件：

```bash
./tool/run_postgres_tests_in_docker.sh
```

Docker／CI中的合成PostgreSQL证据只证明0035 migration、directory bridge、重新授权、旧context保存、metadata-only目录和value-free audit合同，不证明生产Auth、HTTP、token验证、network、client delivery、部署交付或真人数据。

#### 6.2.22 真实旧 channel 发布历史 runtime 重放升级（Issue #473，MANUAL-122）

7CN在独立库只应用0001至0035。runner核对精确35个migration和最大版本0035；0036 runtime release bridge不存在。

upgrade fixture复用真实0029 timezone writer与0031 trusted-v2 writer。它建立固定publisher和固定external identity。它在同一project的两个已完成UTC期间各建立10条voice contact。随后它建立`approved_baseline` channel snapshot、delegated v1 attempt和v2 attempt。
fixture保存旧14字段release receipt及相关历史行的完整JSON字节。这些前置只为0036提供旧发布历史，不代表生产Auth证据。

runner随后只应用0036。runtime以同一exact issuer／subject、显式project UUID和同一旧request UUID调用四参数 release bridge。bridge必须是`SECURITY DEFINER`、`VOLATILE`、固定`search_path = pg_catalog`。`PUBLIC`不得执行，`tongxingzhe_runtime`只获最小`EXECUTE`，不能使用`app_private`或直接读取identity、memberships、capability grants、attempts、snapshots或业务表。

成功结果必须与升级前保存的14字段release receipt完全相同。runtime必须重新确认active external identity和project授权；0036不得新增release attempt、snapshot、app user、workspace或project。带首尾空格的近似subject必须以`42501`失败，且不得留下任何发布或账号证据。

runtime重放后，旧snapshot、v1／v2 attempt和external identity必须逐字不变。升级前后的完整`app_data`／`app_private` data-only dump必须逐字相同。
重放0001至0035应看到35个checksum skip。重放0036应看到1个checksum skip。现有0036 fixture继续覆盖fresh、same-key replay、legacy lineage、cross-project、unknown／disabled／view-only与no-bootstrap。7CN不重复这些矩阵。

从仓库根目录运行完整套件：

```bash
./tool/run_postgres_tests_in_docker.sh
```

Docker／CI中的合成PostgreSQL证据只证明0036 migration、exact-identity bridge、旧receipt重放、零新写入和ACL合同，不证明生产Auth、HTTP、token验证、network、client delivery、部署交付或真人数据。

#### 6.2.23 真实旧 personal contacts 兴趣序数汇总升级（Issue #475，MANUAL-123）

7CO在独立库只应用0001至0040。runner核对精确40个migration和最大版本0040；0041 personal interest ordinal summary函数尚不存在。

upgrade fixture复用真实personal context与contact submit writer，读取与Drift共用的`personal_contact_metrics_v1.csv`，建立固定用户、primary default personal project和7条accepted contacts。
主项目窗内的3条接触位于2030-01-08至2030-01-15 UTC半开区间，兴趣为0、3、4各一场。共享CSV的其他行继续作为右边界、其他项目和其他用户的既有边界数据。contacts、revisions、provenance、处理命令及相关旧业务数据都是升级前历史。

runner随后只应用0041。runtime使用同一active用户、personal workspace和显式project调用窄汇总函数。该函数保持`SECURITY DEFINER`，`PUBLIC`不可执行，`tongxingzhe_runtime`只获最小`EXECUTE`，不能直接读取`app_data.contacts`。2030-01-08至2030-01-15 UTC半开区间必须返回3场，兴趣0、3、4各一场，下中位为3。2030-01-09至2030-01-13 UTC半开区间必须返回2场，兴趣0、3各一场，下中位为0。下中位使用排序后较低的真实等级，不计算算术平均值。

升级和读取不得改写旧contacts、revisions、provenance、处理命令、表行数或完整`app_data`／`app_private` data-only dump。重放0001至0040应看到40个checksum skip，重放0041应看到1个checksum skip。现有0041 fixture继续覆盖空区间、跨项目和跨用户；7CO不重复这些矩阵。

从仓库根目录运行完整套件：

```bash
./tool/run_postgres_tests_in_docker.sh
```

Docker／CI中的合成PostgreSQL证据只证明0041 migration、真实personal writer、UTC半开区间、下中位语义、最小ACL和staged upgrade保存。它不证明生产Auth、HTTP、token验证、network、真人联系人、统计解释或UI行为。

#### 6.2.24 真实旧 personal contact-target links 对象反应分布升级（Issue #477，MANUAL-124）

7CP在独立库只应用0001至0043。runner核对精确43个migration和最大版本0043；0044 personal target response distribution函数尚不存在。

upgrade fixture复用真实personal bootstrap、promotion target、contact submit v3与retention writer。
它建立固定active personal context、promotion target和accepted contact/revision。
三条current target links的response level分别为0、4、NULL。
旧库再对固定target执行真实retention anonymize。
fixture保存contacts、revisions、links、targets、retention action、匿名化事实及相关完整data-only dump。

runner随后只应用0044。
runtime使用同一active用户、personal workspace和显式project调用窄分布函数。
固定UTC半开区间必须返回response level 0至4的五行。
answered denominator为2，unanswered为1，level 0和4各为1，其余等级为0。

当前revision、active contact和同一active用户的personal scope决定候选集。
旧匿名化对象仍按既定非PII link事实计入。
不恢复对象身份。

0044函数保持`SECURITY DEFINER`。`PUBLIC`不可执行，`tongxingzhe_runtime`只获最小`EXECUTE`。runtime不能直接读取contacts、contact-target links、promotion targets或PII表。升级和读取不得改写旧contacts、revisions、links、targets、retention action、匿名化事实、表行数或完整`app_data`／`app_private` data-only dump。重放0001至0043应看到43个checksum skip，重放0044应看到1个checksum skip。

现有0044 fixture继续覆盖多关联、旧revision、作废、UTC时间边界、空范围、跨scope、脱敏与ACL矩阵；7CP不重复这些场景。

从仓库根目录运行完整套件：

```bash
./tool/run_postgres_tests_in_docker.sh
```

Docker／CI中的合成PostgreSQL证据只证明0044 migration、真实personal／target／contact submit v3／retention writer、UTC半开区间、旧匿名化后的非PII事实、最小ACL和staged upgrade保存。它不证明生产Auth、HTTP、token验证、network或真人联系人。它也不证明对象身份恢复、统计解释或UI行为。

#### 6.2.25 真实旧 personal follow-up consent 与 opt-in 汇总升级（Issue #478，MANUAL-125）

7CQ在独立库只应用0001至0048。runner核对精确48个migration和最大版本0048；0049 personal follow-up consent ratio函数尚不存在。

upgrade fixture复用真实personal bootstrap、promotion target、contact submit v3与0048 opt-in writer。
它建立固定active personal context和同一project。
它再建立三条current contact-target links，follow-up consent分别为yes、no、unknown。
接触发生在enabled opt-in之前。fixture保存contact、revision、link、project和opt-in version历史。

runner随后只应用0049。runtime使用exact issuer／subject、显式project、metric和固定UTC半开区间读取旧期间。结果必须为ready：yes=1、no=1、denominator=2、unanswered=1、percentage_basis_points=5000。unknown只计unanswered，不进入分母。当前enabled可以回看配置前已存在的接触；读取不改写旧事实。

0049 bridge必须保持`SECURITY DEFINER`和最小ACL。
`PUBLIC`不可执行，`tongxingzhe_runtime`只获窄函数`EXECUTE`。
runtime不能直接读取contacts、contact-target links、opt-in versions或PII表。
升级和读取不得改写旧contacts、revisions、links、project、opt-in versions、表行数或完整`app_data`／`app_private` data-only dump。
重放0001至0048应看到48个checksum skip。重放0049应看到1个checksum skip。

现有0049 fixture继续覆盖2/3舍入、NULL／拒答／N/A／零分母、旧revision、作废、项目／身份／期间、disabled与unconfigured矩阵；7CQ不重复这些场景。

从仓库根目录运行完整套件：

```bash
./tool/run_postgres_tests_in_docker.sh
```

Docker／CI中的合成PostgreSQL证据只证明0049 migration、真实personal writer、contact-target link候选边界、当前opt-in、UTC半开区间、unknown分母语义、最小ACL和staged upgrade保存。它不证明生产Auth、HTTP、token验证、network、client delivery、部署交付、真人联系人、统计解释或历史as-of查询。

#### 6.2.26 真实旧 channel 快照双授权导出升级（Issue #480，MANUAL-126）

7CR在独立库只应用0001至0051。仓库没有0050 migration，因此runner必须核对实际50个migration和最大版本0051。升级前，0052的export-events表、private exporter和runtime export bridge都不存在。

upgrade fixture复用真实0029 timezone writer、0031 trusted-v2 release writer和0033 runtime read path。
它建立固定project和`approved_baseline`旧snapshot。
它再建立delegated v1／v2 attempts和active external identity。
它只授`view_anonymous_analytics` grant，并留下唯一旧read audit。
它保存旧snapshot、attempts、identity、grant、旧read audit以及完整旧业务dump。

runner随后只应用0052。migration完成后，旧snapshot、attempts、identity、view grant和旧read audit必须逐字不变，新的export audit表必须为空。原view-only identity仍必须能够读取同一旧snapshot，并按0032既定语义追加一条新的read audit。这个回归读取不改变旧snapshot或发布历史。

fixture再为同一viewer追加独立`export_management_reports` grant，并以同一exact external identity、project和snapshot调用runtime export bridge。view与export capability必须在同一授权链中分别解析。导出成功时，`export_document`只能有四个键：`export_contract_id`、`snapshot_id`、`released_at_utc`和`report`。`report`必须与旧snapshot的`protected_report`相等，`released_at_utc`必须是UTC毫秒格式。导出文档不包含内部授权证据。

export只追加一条独立的value-free export audit。它不追加普通read audit，也不把导出伪装成0032读取。export audit保持不可变，不保存报告格值、contact、contributor、位置、PII、query或其他报告内容。

0052的共享授权解析器必须保留旧view合同。`PUBLIC`不得执行export入口，`tongxingzhe_runtime`只获得窄runtime bridge的最小`EXECUTE`，不能直接读取private snapshot、release attempt、read／export audit、identity、grant或业务表。既有0052 fixture继续覆盖view-only／export-only／release-only、legacy、cross-project、重复／错误与ACL矩阵；7CR只验证旧view回归和新增双capability导出，不重复这些场景。

重放0001至0051必须命中50个checksum skip，重放0052必须命中1个skip。除预期新增export grant、一次回归read audit和一次export audit外，旧snapshot、发布历史、identity与其他业务数据必须保持不变。数据库阶段验证固定JSON字段、值相等关系和UTC毫秒文本，不把jsonb文本宣称为canonical UTF-8 bytes；后者属于Backend序列化合同。

从仓库根目录运行完整套件：

```bash
./tool/run_postgres_tests_in_docker.sh
```

Docker中的合成数据库证据只证明0052 migration、旧view兼容、双capability授权、固定四键导出文档、value-free export audit和checksum幂等。它不证明Backend canonical UTF-8字节序、生产Auth、HTTP、token验证、network、文件下载、真人数据、服务交付审计提交或部署完成。

#### 6.2.27 真实旧 channel release requests 回填共享 claim ledger（Issue #482，MANUAL-127）

7CS在独立库只应用0001至0056。仓库没有0050 migration，因此runner必须核对实际55个migration和最大版本0056。升级前，current-city attempts表和共享`management_report_release_request_claims`表都不存在。

upgrade fixture复用真实0029 timezone writer和0031 trusted-v2 writer，建立固定channel `approved_baseline` snapshot及同一个request UUID的delegated v1／v2 attempts。它再使用旧v1 writer，以另一个request UUID建立v1-only legacy attempt。fixture不重复既有0057 fixture已覆盖的schema、ACL、trigger、current-city和cross-family矩阵。

runner随后只应用0057。升级后，共享ledger必须只有两条channel claim：同UUID的v1／v2 attempts合并为一条，v1-only UUID形成一条，current-city family为零。ledger实际只有`release_request_id`和`release_family_id`两个字段，不保存report、protected_report、cells、contact、contributor、授权证据或时间事实。

旧snapshot、两类attempts、旧行和升级前的业务dump必须保持不变。重放0001至0056应命中55个checksum skip，重放0057应命中1个skip；ledger仍为两条，重放不新增claim。ledger保持不可变，`PUBLIC`和runtime不能直接读取或写入；既有0057 fixture继续承担受控writer、ACL和cross-family验证。

从仓库根目录运行完整套件：

```bash
./tool/run_postgres_tests_in_docker.sh
```

Docker中的合成数据库 staged proof只证明0057 migration、真实旧writer、channel UUID去重、v1-only回填、value-free ledger、不可变性和checksum幂等。它不证明生产Auth、HTTP、token验证、network、部署、服务交付审计提交或真人数据。

### 6.3 怎样读输出

正常输出会先显示 `已执行 0001_bootstrap` 到当前最高 migration。第二轮应显示 `无需重复执行`。

下面这行是成功证据，不是错误：

```text
checksum 漂移已按预期被拒绝。
```

地点来源四层阶段开始时还应看到：

```text
用真实 Backend adapter 对账 PostgreSQL（node:24-bookworm）。
```

该行只表示 Node 阶段开始。必须看到该阶段的 integration test 退出码为 0，且最后的总成功标志才算完整套件通过。

最后应出现：

```text
PostgreSQL Docker 测试全部通过。
已删除临时 PostgreSQL 容器：tongxingzhe-postgres-test-...
```

### 6.4 失败时保留容器

默认情况下，脚本在成功或失败后都删除 PostgreSQL 容器。Node 24 容器使用 `--rm`，其 stdout 是唯一的阶段日志，失败后不会保留容器。需要检查 PostgreSQL 失败现场时，运行：

```bash
KEEP_POSTGRES_TEST_CONTAINER=1 \
  ./tool/run_postgres_tests_in_docker.sh
```

脚本失败后会打印准确容器名和三条检查命令。把以下示例中的容器名替换为脚本实际输出：

```bash
docker logs tongxingzhe-postgres-test-12345
docker exec -it tongxingzhe-postgres-test-12345 \
  psql -U postgres -d tongxingzhe_test
```

如果 Node 阶段失败，先保存终端中从 `用真实 Backend adapter 对账 PostgreSQL` 开始的完整输出，再按错误涉及的命令重跑。`npm ci`、TypeScript 编译和 integration test 的断言都在终端输出；脚本不会把依赖或编译目录写回仓库。

进入 `psql` 后可先运行只读命令：

```sql
\dt app_data.*
SELECT version, applied_at_utc
FROM app_migrations.schema_migrations
ORDER BY version;
\q
```

完成检查后，只删除脚本打印的准确容器：

```bash
docker rm --force --volumes tongxingzhe-postgres-test-12345
```

不要用未核对的通配符或批量命令删除其他 Docker 容器。

### 6.5 使用其他 PostgreSQL 16 镜像

默认镜像适合本地脚本，因为它包含 Bash 和 PostgreSQL client。需要验证一个兼容镜像时，可以显式设置：

```bash
POSTGRES_TEST_IMAGE='postgres:16' \
  ./tool/run_postgres_tests_in_docker.sh
```

Node 24 镜像也可以显式设置，用于检查兼容的 Node 基础镜像：

```bash
BACKEND_POSTGRES_TEST_IMAGE='node:24-bookworm' \
  ./tool/run_postgres_tests_in_docker.sh
```

不要把 production 数据库地址传给这个脚本。脚本始终在自己建立的容器内使用固定测试库名。

### 6.6 重跑和清理

成功运行后直接再次执行同一个命令即可。每次运行使用新的进程号命名容器；脚本会先检查同名容器，避免覆盖别的测试现场。若上一次运行设置了 `KEEP_POSTGRES_TEST_CONTAINER=1`，先用脚本输出的准确名称查看并删除旧容器，再重跑：

```bash
docker rm --force --volumes tongxingzhe-postgres-test-12345
./tool/run_postgres_tests_in_docker.sh
```

不要删除未由脚本输出的容器，也不要把 production 数据库、个人 Docker volume 或真实 dump 传给这个 runner。

## 7. PostgreSQL 各类文件分别证明什么

| 文件或步骤 | 作用 | 失败通常表示 |
| --- | --- | --- |
| `migrations/*.sql` | 从上一 schema 迁移到下一 schema | SQL、约束、授权或依赖顺序错误 |
| `runner/*.sql` | 锁定、记录并校验 migration 历史 | 历史被改写或部署并发不安全 |
| `checks/verify_*.sql` | 检查表、函数、角色和权限形状 | schema 缺失或 runtime 权限过大 |
| `fixtures/NNNN_*.sql` | 用 synthetic 数据执行成功与拒绝路径 | 业务事务或不变量错误 |
| `backend/server/test/contact-location-evidence.integration.ts` | 用 Node 24、真实 Backend Store 和 PostgreSQL bridge 对账地点来源 | wire、Store、SQL 结果分类或隐私边界错误 |
| `backend/server/test/personal-current-relationship-stage.integration.ts` | 用 runtime role 对账当前关系阶段 Store 与窄 bridge | current snapshot 参数、结果解析或隐私边界错误 |
| `backend/server/test/personal-follow-up-consent-opt-in.integration.ts` | 用 runtime role 对账项目开关 Store 与 0048 bridge | 固定范围、版本、幂等、停用元数据或错误映射错误 |
| `backend/server/test/personal-follow-up-consent-ratio.integration.ts` | 用 runtime role 对账未启用与启用后的个人比例结果 | identity／project 参数、开关状态或 union 解析错误 |
| `checks/verify_personal_relationship_stage_change_summary.sql` | 检查 0051 bridge 的函数形状、权限、PII-free keys 和索引计划 | runtime 权限过大、合同漂移或历史全表扫描 |
| `fixtures/0050_personal_relationship_stage_change_events.sql` | 对账阶段变更候选集、排除项、方向和重复 revision 失败关闭 | actor、项目、期间或历史保留边界错误 |
| `backend/server/test/personal-relationship-stage-change-summary.integration.ts` | 用 runtime role 对账 Backend Store 与 0051 bridge 的计数、空期间和 PII 边界；SQL fixture 与并发脚本另证实匿名化历史和锁边界 | Backend 参数、结果解析或隐私边界错误 |
| `backend/server/test/management-current-city-report-snapshots.integration.ts` | 用 runtime role 对账 0059 current-city bridge、project／snapshot 绑定和 strict report parser | identity、protected report 或 parser 合同错误 |
| `backend/server/test/management-current-city-report-snapshot-directory.integration.ts` | 用 runtime role 对账 0060 current-city 目录 bridge、排序和 metadata parser | 目录 provenance、排序或 runtime ACL 错误 |
| `backend/server/test/management-interest-report-snapshots.integration.ts` | 用 runtime role 对账 0064 exact identity bridge、一次固定 SQL、0063 状态和十格 strict parser | identity、bridge ACL、结果 envelope 或兴趣报告合同错误 |
| 并发脚本 | 用两个独立 `psql` 会话同时写入 | 锁、唯一约束或冲突合同错误 |
| dump／restore | 从备份重建 schema 后重复验证 | 备份范围、owner、授权或恢复路径错误 |

check 主要观察结构。fixture 会调用正式函数并核对结果。两者不能互相替代。

### 7.1 用关系审计切片理解一次完整数据库测试

`0018_promotion_target_relationship_audit.sql` 是一个可直接对照的例子：

1. migration 给当前关系增加生命周期、备注和 revision，并建立只追加历史；
2. `verify_promotion_target_relationship_audit.sql` 检查表、函数、触发器和 runtime 最小权限；
3. 同名 `0018` fixture 建立 synthetic 对象，测试上升、阶段 4 下降、重放、冲突、别名、撤销分配和 warehouse 隔离；
4. Docker wrapper 先从空库运行它，再在 dump／restore 后的第二个数据库重跑；
5. GitHub Actions 使用同一 check 和 fixture，因此本地证据与远端 CI 证据可比较。

看到 `fixture：0018_promotion_target_relationship_audit.sql` 后失败，表示 migration 已经成功，失败点在行为验证。看到 `已执行 0018_promotion_target_relationship_audit` 前失败，则先检查 migration SQL。不要为绕过失败而删除旧 migration 或修改已经发布版本；修复尚未发布的新 migration，或为已发布 schema 追加更高版本。

`0019_person_institution_relationships.sql` 还示范了“串行 fixture 不足以证明并发安全”的情况。fixture 验证关系形状、权限、重放和结束历史；`verify_person_institution_relationship_concurrency.sh` 另开两个 `psql` 会话，同时建立同一对对象的同一种活动关系。成功输出必须说明只有一个请求成功，并且数据库只保留一条关系和一个初始 revision。Docker wrapper 已自动运行这个脚本；使用现有测试库时也可单独执行：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/verify_person_institution_relationship_concurrency.sh
```

`0020_promotion_target_retention.sql` 使用相同方法证明匿名化并发安全。fixture 先验证较短保留策略、到期前通用复核、明确续期、自动到期、撤回和接触事实保留。`verify_promotion_target_retention_concurrency.sh` 再让两个独立会话同时匿名化同一对象。成功时必须只有一个请求完成，并且数据库只留下匿名化对象、零个活动分配和一条匿名化审计。单独运行方法如下：

```bash
export DATABASE_URL='postgresql://postgres:postgres@127.0.0.1:5432/tongxingzhe_test'
./tool/verify_promotion_target_retention_concurrency.sh
```

`0021_personal_action_plans.sql` 展示另一类时间边界测试。计划保存固定 IANA 时区和 ISO 周起始日；SQL 先在当地日历中找周期边界，再转换为 UTC。这样夏令时切换周可以是 167 或 169 小时，而不是错误地固定成 168 小时。`verify_personal_action_plans.sql` 检查函数和最小权限，`0021` fixture 检查版本、重放、跨用户拒绝和下一周期生效。它不需要独立并发脚本，因为第一次创建用 scope advisory lock 串行化，fixture 与函数约束已覆盖本切片的写入合同。

`0022_personal_action_reminders.sql` 保存可选的每日当地分钟，不保存 UTC 触发时刻。`verify_personal_action_reminders.sql` 检查 runtime role 不能直接读表，也不能调用内部 document 函数。`0022` fixture 检查提醒可以独立于周目标使用、清除写成新版本、mutation 可重放、旧 revision 被拒绝，且另一位用户不能读取。设备 opt-in 不进入 PostgreSQL；它由 Flutter 测试覆盖。

### 7.2 用快照目录理解串行测试和并发测试的分工

`0035_management_report_snapshot_directory.sql` 同时有 check、fixture 和并发脚本。三者验证不同问题：

1. `verify_management_report_snapshot_directory.sql` 检查表、函数、触发器、固定 search path 和最小权限；
2. `0035_management_report_snapshot_directory.sql` fixture 建立 21 份可信 v2 快照和一份 legacy 快照，确认只返回排序后的前 20 项，并检查空目录、无权、未知身份和审计不可修改；
3. `verify_management_report_snapshot_directory_concurrency.sh` 开两个独立数据库会话，让目录访问与撤权竞争，确认锁顺序不会把已撤销权限误当成仍有效。

从仓库根目录运行完整套件即可覆盖三者：

```bash
./tool/run_postgres_tests_in_docker.sh
```

不需要手工建立数据库、用户或测试资料。脚本会启动两个隔离的 PostgreSQL 16 容器，自动执行 migration、check、fixture、并发和跨 cluster dump／restore，然后删除容器。输出中应依次看到：

```text
check：verify_management_report_snapshot_directory.sql
fixture：0035_management_report_snapshot_directory.sql
并发：verify_management_report_snapshot_directory_concurrency.sh
```

并发脚本不能直接在没有准备的空数据库中运行。只有在完整套件失败并保留了容器时，才按 6.4 节的方法进入该测试库单独调查。目录并发测试使用 `pg_locks` 等待实际锁，不用固定休眠猜测请求先后；若它偶尔失败，应先检查锁合同和 synthetic UUID 是否冲突，不要只增加等待秒数。

### 7.3 为什么旧交接 fixture 会把无关提交判成重放写入（Issue #424，MANUAL-101）

main CI run35245849666实际出现 `0086 detached replay wrote transfer facts`。旧fixture在READ COMMITTED下分别读取全库count，并给detached replay复用更早的failure基准；其他integration从另一个连接合法提交交接或成员事实，也能使after变化。这条错误本身不能证明重放writer写入，必须先确定比较的记录与提交来源。

7BP只把三组断言限定到本fixture的live namespace和parent lineage，包含生成UUID的后代及拒绝请求selectors；detached从当前状态独立取before。临时views留在测试事务，不改变产品表、writer、runtime ACL或整套并行方式。原五字段receipt、精确错误、immutable及授权检查继续执行。

原owner-transfer integration加入真实强制回归：两个不同physical PID使用精确两整数advisory key，先从pg_locks和blocking PID证明fixture已经在before之后等待，再由holder提交七类无关事实并释放锁。旧版三条RED包含原CI的detached错误，新版同一检查GREEN；不靠固定sleep或重复rerun碰运气。另七种自身相关写入仍必须触发精确P0001，防止缩小作用域同时漏掉生成UUID或selector漂移。

`TEST-111`随现有完整runner执行。最终owner integration包含全部正反向检查；完整套件还须通过原并发、checksum与独立恢复。scoped零副作用只表示本fixture关联事实，不能替代新业务路径的独立observer对账；合成Node24／Docker／CI不证明生产身份或部署。

#### 0089 组织目录 fixture 的同类误报（Issue #572）

0089 原先也用两次全库计数判断目录读取是否写入。完整并行套件出现 `0089 organization directory wrote business facts` 时，必须先区分目录副作用与其他连接的合法提交。确定性回归在 before／after 之间用独立物理连接提交 bootstrap、组织、项目、成员与 capability，原 fixture 的八项计数随之变化并触发同一 P0001。

before／after 现共用一个事务内的 scoped-counts helper。作用域从 fixture issuer 的身份出发，包含相连组织成员及其个人空间、组织空间、项目和授权后代，不只筛固定 UUID。无关提交检查继续通过；五组相关生成事实仍必须触发 P0001，并核对原八项计数的精确 delta，防止收窄范围时漏检 bootstrap 或跨 issuer 的同账号后代。

这些回归随原 `organization-directory.integration.ts` 运行。它们不改产品 reader、migration、runtime ACL、READ COMMITTED 或整套并行方式；锁等待通过精确 PID 与 advisory key 证明，不用固定休眠猜测提交顺序。

### 7.4 个人对象 assignment end 与 merge activation 的并发检查（Issue #558）

从仓库根目录运行 `./tool/run_postgres_tests_in_docker.sh`。runner 会自动发现 0118 check、行为 fixture 和 `verify_personal_target_assignment_end_concurrency.sh`；它还会在专用升级库先建立真实 0117 preview／activation 数据，再单独应用 0118，比较 target、assignment、retention、preview、generation 与 activation 历史，并验证 migration checksum replay。全套完成后，既有 dump／restore 流程会在恢复库重跑 check 与 fixture。

需要单独调查并发脚本时，应使用完整 runner 保留的测试库并设置 `DATABASE_URL`，再运行：

```bash
./tool/verify_personal_target_assignment_end_concurrency.sh
```

脚本使用独立 PostgreSQL 会话和 0117 的精确等待／gate 模式，检查同 assignment 双调用的单一 event 与一致时间，以及 end-first、activation-first 两种结果。它不适用于空库；并发脚本会提交 synthetic 测试记录。通过只证明当前 PostgreSQL 数据库合同，不证明 runtime 执行权、Backend／HTTP／Flutter、生产身份或部署。

### 7.5 已知原来源合并代次结束（Issue #560）

从仓库根目录运行 `./tool/run_postgres_tests_in_docker.sh`。runner 自动发现 0119 migration、MANUAL-139 结构检查、回滚行为 fixture 和 `verify_personal_target_known_source_merge_end_concurrency.sh`。0118→0119 升级 fixture 由 runner 的专用升级接线调用，不是自动发现项；它从真实 0118 历史数据继续应用 0119，并检查 checksum 与独立 dump／restore。

需要单独调查时，在完整 runner 保留的测试库中设置 `DATABASE_URL`，再运行：

```bash
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_personal_target_known_source_merge_end.sql
./tool/verify_personal_target_known_source_merge_end_concurrency.sh
```

TEST-150 的结构检查核对 migration 记录、value-free 事件表、约束、owner／ACL、函数签名与安全属性，以及 fence、target、assignment 的锁序。行为与升级 fixture 核对授权、manifest 漂移、精确 replay、两条 active mapping 删除、五类业务事实和旧 binding 保留、旧 generation 不复活及 0118 最后 assignment 门禁。

独立会话脚本记录具体 PID、等待锁与最终状态，覆盖双 end、事实 writer 与 end 两种顺序、end 与 activation／assignment end 的竞争及 PII export 的 target 锁序。并发脚本会提交 synthetic 数据，只能在专用测试库运行。

这些检查只证明五类已有明确来源事实条件下的 synthetic PostgreSQL DB-only generation end。它们不证明完整 split、待分配事实、current-contact projection、runtime／Backend／HTTP／Flutter、生产身份、真实 PII 或部署。

### 7.6 已知来源合并代次到期结束（Issue #562）

从仓库根目录运行 `./tool/run_postgres_tests_in_docker.sh`。runner 自动发现 0120 migration、MANUAL-140 结构检查和回滚行为 fixture。它也自动发现并执行 `verify_personal_target_known_source_merge_expiry_concurrency.sh`。

runner 通过专用接线调用 0119→0120 upgrade fixture。该 fixture 不属于自动发现项。它从真实 0119 历史数据升级，并核对旧数据与 checksum。

需要单独检查时，在完整 runner 保留的测试库中设置 `DATABASE_URL`，再运行：

```bash
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_personal_target_known_source_merge_expiry.sql
./tool/verify_personal_target_known_source_merge_expiry_concurrency.sh
```

TEST-151 核对 end event 的两种 operation／reason 组合和旧 end receipt replay。它也检查 expiry 函数 owner、ACL、签名与锁序。

回滚 fixture 覆盖较早截止、时间边界、双端原子匿名化、旧 binding 保留和失败整笔回滚。它也检查精确 replay 与 end／expiry 交叉请求冲突。

独立会话记录具体 PID、等待锁和最终状态。它覆盖两个 expiry 竞争，以及 expiry 与 renewal、policy、known-source end、事实 writer 和 PII export 的锁序。

这些检查只证明当前个人 owner 手动处理单个 generation 的 synthetic PostgreSQL DB-only expiry。它们不证明 batch dispatcher、scheduler、生产部署、到期后 60 分钟物理删除 SLA、完整 split、runtime／Backend／HTTP／Flutter 或真实 PII。

### 7.7 已知来源合并视图（Issue #564）

从仓库根目录运行 `./tool/run_postgres_tests_in_docker.sh`。需要单独检查时，在测试库设置 `DATABASE_URL`，再执行：

```bash
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_personal_target_known_source_merge_projection.sql
```

TEST-152 核对 migration、函数签名、owner／ACL 和 STABLE／SECURITY DEFINER 属性。它也检查单条只读 snapshot 查询、v2 来源选择、响应键及 helper 不写入的边界。

行为与升级 fixture 覆盖完整来源选择、NULL、旧 v1 和错误来源拒绝、两个原对象各自的关系与当前事实、context／assignment／due／终结状态，以及 0120 历史保留。并发测试检查 snapshot 内部一致性和下一次读取观察的新状态；它不要求 writer fence，也不应阻塞写入。

这些测试只证明 synthetic PostgreSQL 中的 private DB-only snapshot。它们不证明返回后的授权仍有效，不证明 runtime、Backend、HTTP、Flutter、用户界面、缓存或生产部署，也不开放产品 active merge。

### 7.8 授权读取已知来源合并视图（Issue #566）

从仓库根目录运行 `./tool/run_postgres_tests_in_docker.sh`。runner 会自动发现 0122 migration、对应结构检查和 `backend/database/fixtures/0122_personal_target_authorized_known_source_merge_projection.sql` 行为 fixture。它也会运行 `tool/verify_personal_target_authorized_known_source_merge_projection_concurrency.sh`。

单独检查时，在测试库设置 `DATABASE_URL`，再执行：

```bash
psql "$DATABASE_URL" --no-psqlrc --set=ON_ERROR_STOP=1 \
  --file backend/database/checks/verify_personal_target_authorized_known_source_merge_projection.sql
```

TEST-153 核对 0121→0122 升级历史与 checksum replay、精确身份映射、owner 和 capability 授权、0121 单次 snapshot 调用、双端 `viewed` 审计及整体回滚。它还检查上下层函数的 volatility、PUBLIC／runtime ACL、既有响应合同和独立会话并发。

这些检查只证明 synthetic PostgreSQL 合同。它们不证明生产身份、生产用户功能、应用层接线或清理 SLA。

### 7.9 已知来源合并投影读取 API（Issue #568）

从仓库根目录运行 `./tool/run_postgres_tests_in_docker.sh`。0123 的 migration、`backend/database/checks/verify_personal_target_merge_projection_read_api.sql`、行为 fixture `backend/database/fixtures/0123_personal_target_merge_projection_read_api.sql` 和升级 fixture `backend/database/fixtures/upgrade/0122_personal_target_merge_projection_read_api_live.sql` 由该 runner 验证。升级检查覆盖 0122→0123 历史保留、checksum replay 和 restore。

Backend 单元测试核对缺 capability 时不调用审计 bridge，以及各层严格响应 parser。integration `backend/server/test/personal-target-merge-projection.integration.ts` 以 synthetic JWT 和 `tongxingzhe_runtime` 核对 HTTP route、两步间撤权、未知身份不 bootstrap、已提交审计后的 parser 拒绝，以及 deferred commit 失败时不交付投影。

这些检查只证明 synthetic PostgreSQL、Backend 和 HTTP 合同，不证明生产身份、真实 PII、客户端收到响应、生产用户可用性或清理 SLA。

### 7.10 Flutter 已知来源合并投影读取（Issue #570）

从仓库根目录运行 focused tests：

```bash
flutter test test/targets/http_personal_target_merge_projection_gateway_test.dart \
  test/features/targets/personal_target_merge_projection_read_controller_test.dart
```

gateway tests 检查固定 GET 的响应合同、严格 JSON／UTF-8／no-store 验证、畸形响应、一次 401 重试、不可变结果、身份 subject ABA 和关闭后的失效。controller tests 检查内存资格门禁、scope／selector 变更后的清除与请求代次隔离、会话流 error／done、相同 subject 的 token 元数据更新，以及只关闭自有订阅并保留借用资源。

这些 synthetic Flutter／HTTP tests 不证明应用启动或 UI 接线、生产身份、真实 PII 或部署可用性；内存引用撤下也不等于物理抹除或收回外部副本。

### 7.11 已知来源合并代次拆分预检（Issue #572）

从仓库根目录运行完整 PostgreSQL 套件：

```bash
./tool/run_postgres_tests_in_docker.sh
```

0124 的检查应覆盖真实 0123→0124 upgrade、fresh 与 rollback fixture、checksum replay 和 dump／restore。独立会话还要比较预检 snapshot 与旧 fingerprint 确认的并发结果。预检读取不得写业务、审计、receipt、ledger、fence 或 context，也不得取得行锁。

升级验证应保留 0119 manifest 函数 OID、owner、ACL、count 与 fingerprint 字节合同，以及 0119 end／0120 expiry replay 行为。reader 验证应包含 v1／v2 generation、NULL merge binding、五类事实与七种 metadata variant、全部历史 revision、两个 assignment 和较早 current due 门禁。
旧 fingerprint 在事实变化后必须继续由锁后确认拒绝，新预检返回新的完整清单。metadata 只返回来源、事实标识和 revision metadata；检查应确认 reader 不读取业务资料或事实值。

这些检查只证明 synthetic PostgreSQL 中的只读预检和迁移合同。它们不证明完整 split、待分配事实存储、Backend／HTTP／Flutter、生产身份、真实 PII、产品功能或部署。

### 7.12 已知来源拆分预检的在线读取（Issue #574）

完整 PostgreSQL 套件继续使用 `./tool/run_postgres_tests_in_docker.sh`。0125 的结构与行为检查核对 exact identity、零 bootstrap／修复、双 member 审计及全回滚、最小 runtime ACL、上下层 volatility 和 READ ONLY 区别。真实 0124→0125 upgrade 保留 catalog／manifest／plan、旧 projection API、历史事实和 end／expiry replay，并验证 checksum 与独立恢复。

独立会话在预检已形成、首条审计插入前暂停 reader，捕获精确 reader／blocker PID 后提交事实变化或 actor 撤权。原 command 应保持完整旧 plan 和两条审计；fresh read 应看到新事实或拒绝撤权后的读取，而非混合 snapshot。

Backend 单测验证七种 native metadata、跨项目历史、重复复合键、错误脱敏、auth-first、两步授权和原生顺序。既有 `personal-target-merge-projection.integration.ts` 增补真实 signed-JWT／runtime-role split-plan HTTP，核对两条提交审计、未知身份零 bootstrap、两步间撤权、parser 失败与提交失败，旧 projection 仍按原合同读取。

Flutter focused tests：

```bash
flutter test test/targets/http_personal_target_merge_split_plan_gateway_test.dart
flutter test --platform chrome test/targets/http_personal_target_merge_split_plan_gateway_test.dart
```

这些 tests 核对 immutable typed metadata、原始 TEXT ID／微秒、HTTP 合同、身份和 caller fence、ABA、一次 401 与 close。gateway 只退役在途请求，不负责已返回结果的长期持有或清除。synthetic 数据和一次真实 Backend wire 对账不证明生产身份、真实 PII、UI、部署或完整 split。

### 7.13 独立只读投影展示组件（Issue #575）

运行 focused widget tests：

```bash
flutter test test/features/targets/personal_target_merge_projection_panel_test.dart
flutter test --platform chrome test/features/targets/personal_target_merge_projection_panel_test.dart
```

测试核对初次挂载零请求、明确读取与重读、loading 撤下旧 PII、固定失败与重试、controller 资格失效、generation 或借用依赖替换后的旧请求退役，以及不关闭借用资源。内容检查应包含字段来源、选定 NULL 不回退、两端独立 stage／alias／note、contact 与 institution facts 的来源和顺序、旧／NULL binding、空列表与缺项目关系。

中英文、person／institution、长 ID／备注、窄屏大字、light／dark、键盘展开和 Reduce Motion 均按实际组件验证。合成 harness 只用于有界渲染与交互检查，不加入 production 入口。浏览器截图与 widget tests 不替代 native 设备的权限、认证、系统返回或真实触控检查，也不证明生产身份、真实 PII 或部署。

### 7.14 受控已知代次目录与选择（Issue #578）

完整 Docker 套件自动发现 0126 migration、结构与行为 fixture 和目录并发脚本；真实 0125→0126 upgrade 保留旧函数 OID／body／ACL、原 projection／split plan、manifest、历史及终结重放，验证 checksum 和独立恢复。分页应包含 20／21、超过两页、nil／max／不存在 cursor、空页和失格过滤。每实际返回 member 精确一条 `viewed`，第 21 项不审计；第二条插入失败或抑制都全回滚。READ ONLY 即使空页也拒绝，未知身份不 bootstrap，无 current pointer 时不修复。

独立会话在首条审计前阻塞，捕获精确 reader／blocker PID，再提交 assignment 结束或 actor 撤权。原 command 仍返回完整旧页与双 member 审计；fresh read 分别为空页或 42501，业务状态不漂移。Backend 真 HTTP 核对原生 JSON、no-store、两步间撤权、parser 失败后的已提交审计和 commit 失败后的零审计，保留旧读取接口。

```bash
flutter test test/targets/http_personal_target_merge_directory_gateway_test.dart test/features/targets/personal_target_merge_directory_read_controller_test.dart test/features/targets/personal_target_merge_directory_panel_test.dart
flutter test --platform chrome test/targets/http_personal_target_merge_directory_gateway_test.dart test/features/targets/personal_target_merge_directory_read_controller_test.dart test/features/targets/personal_target_merge_directory_panel_test.dart
```

检查初次零请求、仅当前页选择、选择不自动读 PII、翻页／刷新／资格变化清除和迟到请求退役。入口测试核对个人在线双 capability、组织／离线／注销／缺单项能力隐藏，以及 route 返回不关闭借用资源；App 测试核对 production builders 和失败／正常／迟到启动的恰好一次关闭。原生 Backend bytes 通过生产 Flutter gateway 对账后，合成验证页作有界宽／窄屏、中英文、大字和键盘选择检查，不加入 production。此证据不替代 native 设备、生产身份、真实 PII、部署或清理 SLA。

### 7.15 待分配接触关联的私有基础层（Issue #580）

运行 `./tool/run_postgres_tests_in_docker.sh`。自动发现的 0127 检查应验证 typed payload／仅标识 ledger 分离、所有新对象 PUBLIC／runtime 封闭、stage 锁后门禁、person／institution、NULL response、精确 TEXT ID、live 重放与漂移，以及失败零变更。私有 plan 必须为 metadata-only、单 command、STABLE READ ONLY；不能把 NULL binding 或既有 source link 改称未知。

新表虽然只服务个人流程，其外键仍从共享 workspace／project 根进入组织清理的结构扫描；`verify_organization_purge_dependency_inventory.sql` 必须登记这 8 条精确外键。该清单不证明运行时清理行为。

fresh／rollback 核对未处置 pending 阻止旧 end；expiry 只处置当前代次，删除 payload、保留不可变 purge metadata 并匿名化两端。第二项抑制、计数不符或清除／匿名化失败使全部回滚。真实 0126→0127 upgrade 保护所有旧 pg_proc 完整定义／ACL／OID、目录／投影／split plan、manifest、历史和终结重放，再检查 checksum 与独立 dump-restore。

独立会话捕获 exact waiter／holder PID 后才释放 request／generation fence。覆盖 stage-first 阻止旧 end、end／expiry-first 阻止迟到 stage、stage 后到期清除、同 request payload 漂移，以及锁后 actor 撤权；失败 waiter 的全业务状态应与 holder 提交前的完整预期快照一致。stage 后到期测试使用明确的 synthetic due 变更，不将它称为真实生产时钟或 scheduler 证据。

跨项目回归先在 A 登记，切到 B 后预检仍包含 A 项；再在 B 登记，返回 A 或 B 都必须得到完整两项。当前项目只作授权门禁，不能过滤同一空间级代次的来源事实。

此片只交付存储、登记、预检和生命周期保护。测试不证明逐项分配／最终写回、其他未知事实类型、生产身份、真实 PII、部署或清理 SLA。

### 7.16 当前单项待分配关联的私有确认（Issue #583）

运行 `./tool/run_postgres_tests_in_docker.sh`，自动发现 0128 check／fixture 和 `verify_personal_merge_unassigned_contact_confirmation_concurrency.sh`。验证私有 ACL、严格两键 assignment、非空完整跨项目集合、仅 metadata receipt，以及单项／current／无任何历史 pair link 的受限合同。无效输入、陈旧、多项、既有关联、预占 child command、确认不足、due 或资格失效均应拒绝。

person／institution、NULL response、原样 TEXT contact ID、两个来源及非 retained 来源都须实际进入新 revision。先在 A 登记、切到 B 后确认，核对 current 仍是 B、revision／feed／pull／outbox 属于 A，旧 revision、事件时间、answers 和其他 link 不变。staged `confirmed_project_entry=false` 不得被默认改成 true：缺少项目关系时整批失败，已有关系时原样成功。outbox 只含既有去标识 facts，不泄露对象 ID、原 targetLinks 或 location。

真实 0127 baseline 先 seed live pending、旧 end／expiry 及原读取，再经正式 runner 升到 0128。除两个扩展 guard 的 body 外，保留全部旧 pg_proc 定义；guard 的 OID、owner、ACL 与其余属性也不变。验证新确认、旧读取／manifest／终结重放及 expiry，再执行 checksum 重放和独立 dump-restore。严格组织清理 inventory 登记新增 9 条实际外键，不弱化目录差集或负面探针。

注入 revision 应用证据、application receipt、end 或 payload 删除抑制，比较全部 `app_data`／`app_private` 状态，包括 fence、commands、revision、feed、audit、outbox 和 ledger；失败必须零部分结果。只有实际应用与真实结束收据才允许消费 payload，假 header 或部分 application 不得绕过旧 end。

独立会话先观察精确 waiter／holder PID 及锁等待再释放事务，覆盖 ordinary-revise-first 的 stale 拒绝、confirm-first 后普通协议的同字段 conflict 与不同字段自动合并、迟到 stage、预锁后新增 pending contact、expiry 两个顺序、相同 request 的终结重放／映射漂移及锁后 actor 撤权。普通协议诊断在断言原来源保留后回滚；其余拒绝 waiter 与 holder 预期全状态快照一致。到期使用明确 synthetic due 变更，不充作真实 scheduler 或生产时钟证据。

此片不验证完整历史／多项拆分、Backend／HTTP／UI、外部消费者、设备同步、生产部署或清理 SLA。MANUAL-150 与 TEST-161 记录这一范围。

### 7.17 历史、多项和当前来源候选的私有预检（Issue #585）

运行 `./tool/run_postgres_tests_in_docker.sh`，自动发现 0129 check／fixture 和 `verify_personal_merge_contact_resolution_plan_concurrency.sh`。结构检查固定七键合同、STABLE／SECURITY DEFINER／owner／封闭 ACL，无新表或 runtime bridge。行为覆盖历史／多项、同／异来源、已有当前关联、NULL／真实旧 generation binding、raw TEXT、person／institution、A pending／B current、规范化映射、空清单及错误零变更。每项业务值仍留在原表，不进入候选清单或新指纹。

真实 0128 baseline 先 seed 旧数据与完整 pg_proc 定义／OID／owner／ACL，再正式升级到 0129，校验原数据和旧读取、checksum 重放及独立 dump-restore。0128 对历史／多项的拒绝仍应保留，不将新预检当作完整 writer 或绕过 pending guard 的通道。此片没有新外键，不改变严格组织清理 inventory。

独立会话在 READ ONLY／READ COMMITTED 中，于同一 command snapshot 建立后等待测试专用 advisory gate；观察 exact reader／holder PID 后，普通 revise 或 actor 撤权必须能先提交。释放 gate 后读取应返回完整旧 snapshot，且不改变 writer 提交后的全业务状态。下一 command 要么返回 current revision 改变的新 resolution 指纹（旧 known／pending 指纹不变），要么因撤权拒绝。reader 不得取得业务行锁或 generation fence，测试 gate 不是生产 reader 的锁。

MANUAL-151／TEST-162 只证明 synthetic PostgreSQL 中的冲突预检；不证明最终历史写回、实际来源分配、生产身份、真实 PII、HTTP／UI、部署、外部消费者或设备同步。

### 7.18 历史、多项与冲突的私有原子确认（Issue #587）

运行 `./tool/run_postgres_tests_in_docker.sh`，自动发现 0130 check／fixture 和 `verify_personal_merge_contact_resolution_confirmation_concurrency.sh`。结构检查核对私有 owner、固定 search path、两个 STABLE proof、VOLATILE confirmer、四张 typed metadata-only 不可变回执表，以及 deferred request／end FK。17 条精确新增 FK 必须纳入组织清理结构清单；这不证明运行时清理或生产删除。

fixture 使用 person／institution、跨项目 contact、不同历史 revision 的多项 pending、同／异源冲突，以及显式 older／current 选择。真实发布新必填问卷后，旧 contact 的历史及最终 answers 仍引用其固定版本；版本不一致提前拒绝。核对原普通字段、事件时间、非 pair 关联、NULL／真实旧 binding 原行、每项独立应用和最终 current，以及原项目 feed／audit／去标识 outbox。相同值不能折叠应用。

[跨代次 fixture](../../backend/database/fixtures/0130_personal_merge_cross_generation_nonpair_links.sql) 使用两对互不重叠的 person 对象：先登记 A 的 pending，再激活包含原 nonpair 对象的 B。它核对旧 NULL binding 不变，新历史／最终 revision 正确绑定 B，A 结束后 B 仍活动、B manifest 增加实际来源事实，A 精确重放保持全部业务状态不变。

所有形状、完整映射、槽位、候选、三指纹、child 预占和资格错误都比较全业务状态。注入后续 contact／最后 current child 非 accepted、metadata INSERT、provenance 缺行、end 与 payload DELETE 抑制，以及 end receipt 后的 final child 破坏，确认 revisions、answers、links、feed、audit、outbox、回执及 pending 全部回滚。

PG16 函数计数应证明一次确认只执行三次全批 proof，不按 payload 数重复。终结精确重放应返回原时间且零写入，各载荷漂移拒绝。普通 writer 作废已确认的 person／institution 接触后，重放仍须保留作废结果和历史应用，全部业务状态不变；旧 0127／0128／0129 fixture 继续通过。

真实 0129 baseline 捕获旧表数据及完整 pg_proc／OID／owner／ACL。升级仅允许两个 pending guard 的 body 增加新证明分支，其余全部函数 metadata 不变。正式 runner 执行 0130 后核对实际历史应用、显式旧候选、payload 消费和终结收据，再验证 checksum replay 与独立 dump-restore。

并发测试使用指定 holder／waiter PID 和精确 blocker 后释放 FIFO。核对所有 child／contact 在 fence 前预锁、同 contact 或新增 contact 的 pending 增长整批拒绝、普通修订先后、stage／expiry 双向、同请求重放／漂移，以及 target／assignment 等待后的撤权。失败状态必须等于 holder 提交后的完整预期状态，不以未观察到任意全库 waiter 代替实际锁证据。

MANUAL-152／TEST-163 不证明生产身份、真实 PII、外部消费者、设备同步、Backend／HTTP／UI、部署或清理 SLA。所有新能力继续关闭 PUBLIC／runtime，普通 writer 与旧 0128 的受限合同不变。

### 7.19 私有批量到期分派与单元隔离（Issue #589）

标准 `./tool/run_postgres_tests_in_docker.sh` 自动发现 0131 check／fixture 与 `verify_personal_target_expiry_dispatch_concurrency.sh`。结构检查核对两张 typed metadata-only 不可变表、即时 FK、私有 owner／ACL、固定 search path 和函数返回形态。六条新增 FK 纳入严格组织清理清单，不放宽集合或负探针；该清单不证明运行时组织删除。

行为 fixture 混合普通对象、不同类型的多组 pair、仅较早端到期、跨项目来源和待分配 payload。第二端异常或 pending purge 抑制必须恢复整对全部业务状态，同时无关单元仍成功；实际匿名化被抑制不得计为 expired。核对结果逐列对应不可变回执与实际 end／retention event，覆盖精确／空重放、context 漂移、新 request 重试、child 预占、metadata 抑制和不可变性。

并发脚本在实际 child／fence／target／assignment key 上观察指定 holder、waiter、blocker PID，再释放 FIFO。验证完整预锁、交叠 batch、旧 0020 自动 child 共存、单项先后、renewal／policy／assignment／confirm／expiry 与锁后撤权。真实关系行等待触发 `55P03` 时，必须传播原 SQLSTATE 并回滚全批；fixture 的显式 `40P01` 注入也须传播，但不能记为真实 deadlock 复现。精确 `55000` 与其他 55 类必须区分。

依赖函数的锁序以最后生效定义为准。0115 已替换 0018 的项目关系 writer，先取得 fence 再锁关系行；只读初始 migration 会误判锁序。

首次与 terminal replay 都必须在非 READ COMMITTED 模式下零写入拒绝 `0A000`。分别检查 REPEATABLE READ、SERIALIZABLE 和 READ UNCOMMITTED，不把 READ COMMITTED 下的新语句快照规则套用到旧事务快照；已建立旧快照后撤销 current project 的真实探针曾证明该授权缺口。

真实 0130 baseline 保存全部旧函数目录和业务状态。仅运行 0131 后，旧函数 body／OID／owner／ACL 与数据须完全一致，再运行新批次、精确 replay 与 checksum。完整 runner 最后在独立 cluster 恢复后重跑 check 和 rollback fixture，不在恢复库重跑会提交 synthetic 状态的并发脚本。

MANUAL-153／TEST-164 不证明全库无 deadlock、inactive-owner 清理、runtime、Backend／HTTP／UI、scheduler、生产部署或真实物理删除 SLA。旧普通目录接线保持不变，#549 的人工门槛不变。

### 7.20 历史确认的事务隔离门禁（Issue #591）

标准 `./tool/run_postgres_tests_in_docker.sh` 自动发现 0132 structural check，并继续执行原 0130 rollback fixture。检查只允许原 confirmer 增加一次 READ COMMITTED 门禁，位置在父请求锁和回执读取前；私有 owner、封闭 ACL、签名、返回值、VOLATILE 与固定 search path 不变。没有新增表或外键，不改变组织清理 inventory。

原确认并发脚本保留 14 项 exact-PID 场景，另增六项隔离级别断言：REPEATABLE READ、SERIALIZABLE、READ UNCOMMITTED 下分别测试首次调用与真实终结回执 replay。每项必须拒绝固定 `0A000` 和错误消息，并比较完整业务状态；READ COMMITTED 下实际历史确认与精确重放继续通过。非 RC 的零写入拒绝不等于证明其他私有入口也使用最新授权。

真实 0131 baseline 先创建历史、多项确认及终结回执，再保存全部旧业务数据和完整 pg_proc。正式迁移到 0132 后，除指定 confirmer 的精确插入外，旧函数目录与数据必须不变；剥离门禁应还原原 body，OID、owner、ACL 等 metadata 必须一致。原终结回执须在 READ COMMITTED 下零写入重放，随后校验 checksum。完整 runner 最后在独立 cluster 恢复后重跑 structural check 与原 rollback fixture。

MANUAL-154／TEST-165 不开放生产、runtime、Backend／HTTP／UI 或 scheduler，不改变普通 writer，不证明真实身份、PII、外部消费者、设备同步或清理 SLA。

### 7.21 账号删除申请与期限内恢复（Issue #593）

标准 `./tool/run_postgres_tests_in_docker.sh` 自动发现 0133 check、rollback fixture 和独立并发脚本。它们检查本人申请与恢复的固定结果、独立 family、720 小时／DST／截止点、current-cycle replay、旧请求拒绝、sole-owner 与组织恢复期，以及原关系和业务事实不变。状态、claim 或 audit 注入失败必须整笔回滚；三个非 READ COMMITTED 模式均在首次和重放时零写入拒绝。

并发通过指定 physical PID、实际 request／user／governance key 与 blocker 证明等待，再释放 FIFO。重点是同 request 只写一次、同账号不同 request 串行、两个 owner 不能一起 pending，以及等待期间发生的 owner／membership／status 变化和恢复 deadline 必须被重新检查。正确结果不能替代精确等待证据。

真实 0132 live 数据保存全部旧表内容和关系／函数 catalog，再仅应用 0133；旧 OID、owner、ACL、定义和业务状态必须原样保留。template clone 的 pending 负向库须拒绝固定 provenance 错误，且无新对象、migration 记录或业务变化；不能改 pending 的开始时间让升级通过。正式升级和 checksum 重放后，再跑新入口行为；独立 cluster 的 dump／restore 重跑所有 check 与 rollback fixture。

MANUAL-155／TEST-166 只证明 private PostgreSQL 核心。未开放 runtime、Backend／HTTP／UI 或生产执行，不证明外部认证身份、本地缓存、全部旧入口并发冻结、个人数据期满清除、组织作者不可反查或完整账号删除。

### 7.22 个人历史贡献核心副本（Issue #595）

标准 Docker runner 自动发现 0134 的结构 check、两个 rollback fixture 和独立并发脚本。核心 fixture 用真实 personal submit／revise／void 及邀请接受、项目分配创建来源，比较五字段预览／副本完整 JSON，证明答案、PII、地点和自由文本没有复制；全部旧表逐值保持不变。真实旧 revise 接受的非法时区也必须在新预览拒绝，projection 与 revision 同时含非法时区时首次确认仍须零写拒绝。

行为覆盖 source revision 漂移、作废、重复预览、同 contact／target 一次贡献、预览过期、完成后冻结重放、撤权、账号状态、组织删除周期和 projection 漂移。副本或 receipt INSERT 注入失败须整笔回滚；三表不可改绑或任意删除，actor／source 只能解除引用。结构 check 固定四个函数、三表、九条即时 FK、owner、ACL 与唯一约束。

普通 owner 删除／恢复流程还须验证：删除周期内的新预览和旧确认重放均拒绝，全部业务状态不变；同一周期真实恢复后，新的个人来源可预览并首次生成五字段核心副本。原来源已修订、作废且预览过期的旧确认仍返回原回执与冻结副本，重放不改写业务事实。

普通账号申请／恢复流程验证：账号 pending 期间，新预览、首次确认和旧回执重放均零写入拒绝；绑定同一周期恢复后，删除前仍在有效期且来源版本未变的预览可首次确认。除账号生命周期四表外，原关系与业务事实不变；旧过期预览的确认回执及副本继续冻结。

独立会话通过实际 physical PID、blocker 和指定 user／governance／membership／project-status／contact／request 锁证明等待，再由 FIFO 放行。测试同 request 只写一次、同来源不同 request 只成功一份，以及等待中撤权、归档、个人修订／作废、账号 pending、组织删除和预览到期后的重验；三个非 RC 模式分别验证 preview、first confirm 和 confirm replay 零写拒绝。

purge fixture 为两个组织分别生成真实副本与未消费预览。清除一个组织须保留另一组织、个人来源和其他旧事实；晚期 DELETE 故障须完整回滚，跨组织来源漂移须失败关闭。独立 rank 14 的 confirmation request 被收集并留 tombstone，终结重试精确幂等，旧 UUID 不能在其他组织重用。严格 FK inventory 从 347 条增加为 356 条，不放宽原断言。

真实 0133 live 库保留全部旧表与 catalog，应用 0134 后仅两个 purge 函数出现固定新增块、一个 CHECK 增加新 family；其他旧 OID、owner、ACL、约束和定义均不变。checksum 重放与新行为再次检查，独立 cluster dump／restore 重跑所有 check 和 rollback fixture，不重跑会提交 synthetic 行的并发脚本。

MANUAL-156／TEST-167 只覆盖封闭 private PostgreSQL。未验证 runtime、Backend／HTTP／UI、生产身份、公开匿名、统计 contributor、个人账号期满清除或贡献撤回，不能据此宣称完整历史贡献已上线。

### 7.23 期满账号历史贡献来源去关联（Issue #597）

0135 check 固定新增一表一函数、三字段结果、trusted owner、SECURITY DEFINER／VOLATILE／固定 search path、不可变 value-free completion 和封闭 ACL，确认无新增 FK。rollback fixture 从真实 0134 preview／confirmation 和 0133 申请建立来源，仅 synthetic 时间设置把匹配 current／claim 移至到期边界；不能把伪造到期写成生产演练。

行为验证跨组织 copy 与未确认 preview、单边已解除引用、空范围、截止点、精确重放，以及期限前、恢复后、旧 cycle、状态和来源矛盾的零写拒绝。逐表比较只允许两列引用和新 completion 变化；核心副本、个人原记录与其他事实保留。UPDATE 或 completion INSERT 失败必须全部回滚，已解除来源的副本仍须由组织 finalizer 成功清除。

独立会话使用 physical PID、blocker 与精确 cycle／confirmation／user／governance 锁证明顺序。等待后状态和期限必须重验，晚到 request／组织不能补锁，组织 purge 的两个先后顺序均须安全；三个非 READ COMMITTED 模式的首次与重放均零写拒绝。

真实 0134 live upgrade 冻结全部旧表与函数／表 catalog，0135 只新增封闭对象，不改旧事实、OID、owner、ACL、约束、定义或 purge 范围。首次 unlink 只允许两列变 null；精确重放不再改变状态，checksum 重放后再验证。独立 cluster dump／restore 重跑结构和 rollback fixtures。

MANUAL-157／TEST-168 仅证明这一私有来源去关联步骤。它不代表 production、外部 Auth、个人账号 purge、全部组织作者匿名化、不可重识别或客户端缓存清除。

### 7.24 未知来源项目关系事实登记与到期清除（Issue #598）

0136 check 固定三表、五函数、typed 载荷与仅标识 header／purge、封闭 owner／ACL、七条即时 RESTRICT FK 和触发器。严格 inventory 从 356 增至 363，不放宽旧集合或负向探针。新 fixture 使用真实对象／分配、receipt activation、旧关系和接触 writer；多 pending 不按值去重，不得改变普通关系、revision、feed 或旧 binding。

验证固定结果、typed 漂移、active scope／capability／assignment／current due、原子 header／payload 故障及不可变门禁。完整 metadata JSON 与按数组重算的 fingerprint 不得有业务值或业务哈希；在 READ ONLY transaction 实际调用 reader 并比较前后状态，不能只凭 STABLE 标记称只读。

旧 end 和可到达的接触确认须因新 pending 整次回滚。真实 pair expiry 验证全部载荷清除和 exact purge／end／时间；DELETE 故障须回滚 pending、两端对象、mapping、end 与 retention。mixed batch 保留单元失败可见及无关项继续，不能吞掉其他 SQLSTATE。

独立会话按 physical PID、blocker、request／global fence 验证 stage 与 split／expiry 两序、同 request 漂移、撤权和等待后到期；三个非 RC 模式首次与 live replay 均零写拒绝。

真实 0135 live upgrade 冻结旧业务数据与完整函数／表 catalog，迁移不改旧 OID、owner、ACL、定义、约束或事实。stage 的既有 fence epoch 副作用及真实 expiry 的授权变更分别核算，不能借排除范围掩盖其他漂移。checksum 和独立 cluster dump／restore 继续重跑 check／rollback fixture。

MANUAL-158／TEST-169 只提供 synthetic 私有 PostgreSQL 证据，不证明完整 mixed split、生产 active merge、真实 PII、外部同步或清理 SLA。

### 7.25 项目关系待分配事实只读冲突预检（Issue #600）

0137 只新增一个 STABLE／SECURITY DEFINER／pg_catalog、owner-only 的 JSONB 函数，不新增表、FK 或 inventory 条目。fixture 从真实两类 pair、contact entry／普通关系修订和 0136 stage 建立多项目、多事件候选，核对完整七键、slots、canonical assignments、conflict count 与前六 metadata JSON 的 SHA-256。

验证 UUID 大小写／顺序等价、同值 pending 不合并、已有／无当前关系、两原来源与空集。shape、遗漏／重复／foreign source、stale known／pending、缺少 current revision 或非法 generation member 须零写拒绝。合并前创建的 NULL 关系在合并期间真实修订后，parent 保持 NULL、current revision 绑定当前代次；旧指纹失效，刷新后成功并返回真实 revision binding。仅 synthetic 修改业务值不改变 metadata fingerprint，不能因此推导写回资格。

在 READ ONLY transaction 实际调用并比较全部旧表，包括 fence、audit 和 context；STABLE 标记本身不算执行证据。该纯 reader 不新增并发写协议或调度脚本，既有相关并发脚本由完整 runner 继续执行。

真实 0136 live upgrade 冻结全部旧数据和函数／表 catalog，仅应用 0137 后逐值保留旧 rows、OID、owner、ACL、约束、触发器及定义。新只读结果、拒绝路径、checksum 和独立 cluster dump／restore 均继续验证。

MANUAL-159／TEST-170 不证明来源已经写回、当前候选已经确认、payload 已消费、完整 mixed split、生产身份或真实 PII。

### 7.26 已有项目关系历史与当前选择原子确认（Issue #601）

0138 fixture 用真实 contact 进入和 ordinary writer 建立两类型、多个原项目与两来源的既有关系，再登记多项同值 pending。核对每项原值／原时间进入独立历史、历史 marker 不冒充 stage 变化、原 current 到明确所选值的最终 revision、全部旧历史和 parent binding 保留。缺关系、接触 pending、输入／完整集／三指纹／选择／资格和 due 失败都须零写。

注入 history、metadata、final current、end 和 payload 的报错／抑制，证明整批回滚；直接 end 或消费不能借不完整 proof 绕过。精确重放、UUID 大小写／顺序等价和请求漂移分别核对原回执与零重复写入。

exact-PID／lock 独立会话覆盖同请求、普通关系更新、stage 增长、expiry、等待后资格与期限；三个非 RC 模式的首次／重放均先拒绝。只有实际锁观察与最终全状态符合时才算并发通过。

真实 0137 升级冻结全部旧 rows 与完整函数／关系 catalog，仅允许两项 0136 guard 的必要 body 扩展，保留其 OID／owner／ACL。新增严格 FK、真实确认、checksum、完整 Docker 和独立恢复继续验证；测试须保留其他上下文的数据，不假定全库为空。

MANUAL-160／TEST-171 不证明缺关系初始化、接触／项目混合确认、完整拆分、生产身份、真实 PII 或设备验收。无 runtime、Backend／HTTP／UI、scheduler 或生产执行。

### 7.27 other 原因详情的匿名化回归（Issue #603）

0139 只改共享匿名化函数的 revision 清除子句。fixture 从真实普通 writer 的 other／non-other 历史和真实 0138 确认的 other pending 验证撤回或到期清除：other 详情为固定 `[已匿名化]`，其余详情及所有 note／requested note 为 NULL，冲突 proposed note／detail 仍为 NULL。原值、哈希或派生文本不得进入 metadata，也不能由精确重放恢复。

缺 other 详情的正常写入仍拒绝，清除故障整批回滚。检查原原因、阶段、revision、操作者、时间、binding、接触和其他上下文仍按原合同保留；不把固定占位值当原业务内容或公开匿名证明。

真实 0138 升级保留全部旧 rows，catalog 只允许唯一 SET 子句变化，函数 OID／owner／ACL／config 与其余 body 原样。没有新表、函数或 FK；checksum、完整 Docker、既有并发和独立恢复继续运行，不新增锁协议测试脚本。

MANUAL-161／TEST-172 不证明备份、本机设备、真实 PII 或部署擦除。production、runtime 权限和既有人工验收门槛不变。

### 7.28 显式项目进入与待分配处置（Issue #605）

0140 fixture 覆盖 person／institution、多原项目、已有与缺失槽混合及全已有空 acknowledgements。核对缺失槽只有明确确认才建立真实阶段 0／active／无备注 revision 1，actor／锁后时间／binder／origin 均精确；没有新增接触、同意或 retention 续期。全部同值 raw pending 仍独立进入历史，current 或较早 pending 只按明确选择生效。

形状、UUID、完整集、三指纹、来源、acknowledgement／选择不匹配、归档非当前原项目、撤权、due 与接触 pending 均零写拒绝。逐步注入新增关系／初始 revision／metadata／内部历史／current／end／消费的报错或抑制，并伪造 origin 验证 proof；规范化精确重放在普通编辑和匿名化后不重复写入或恢复文本。

`verify_explicit_project_entry_relationship_resolution_concurrency.sh` 以真实 ordinary contact entry 覆盖项目进入两序，再用 exact-PID／lock 验证普通更新、stage 增长、expiry、同请求、等待后 actor／scope／due。非 RC 首次及重放均须在读取请求、授权与锁前拒绝；不以 sleep 或仅看到任意 blocker 算通过。

真实 0139 baseline 冻结旧 rows、全函数与旧表／约束／trigger／index catalog，只迁移 0140 后先逐值核对不变，再执行真实缺失槽确认与 canonical replay。八条新增 FK 使严格 inventory 为 385；latest inventory 只在 0140 后运行，各中间版本专用检查保留。fresh、checksum、完整 Docker 和独立 cluster 恢复继续运行。

MANUAL-162／TEST-173 仅提供 synthetic 私有数据库证据，不证明混合完整拆分、生产身份、真实 PII、部署、HTTP／UI 或设备同步。

### 7.29 两类待分配事实的同快照只读预检（Issue #607）

0141 fixture 用真实 person／institution、历史／多项／同值接触与项目 pending，核对四键、前三键 metadata SHA-256 和两份 nested JSON 与原 0129／0137 一致。验证原项目、current／缺关系、canonical UUID／顺序与原样 TEXT ID；不自动补关系、去重或选赢家。

READ ONLY transaction 须真实成功；空单类、非法形状／完整集／source、陈旧 known／两类 pending 指纹、失效范围与不可用 current 的失败须保留全部业务、audit、context 和 fence。新函数 owner／SECURITY DEFINER／pg_catalog、STABLE 与封闭 ACL 单独核对，无新表或 FK，严格 inventory 仍为 385。

`verify_personal_merge_mixed_resolution_plan_concurrency.sh` 只使用测试 gate 观察 exact reader／holder PID。真实 stage 增长或 actor 撤权须能在 reader 等待 gate 时提交，reader 不得持有业务行锁或 fence；释放后返回完整旧组合，下一 command 刷新或拒绝旧输入。gate 不是生产读取协议。

真实 0140 baseline 初始化 current 后建立独立混合样本，冻结旧 rows 和完整函数／关系 catalog；only 0141 只能增加一个函数，所有旧值与定义不变。checksum、完整 Docker 和独立恢复继续验证。MANUAL-163／TEST-174 不证明混合确认资格、完整拆分、生产身份、真实 PII、部署或设备同步。

### 7.30 已有关系的混合原子确认（Issue #611）

0142 fixture 从真实 person／institution、多个原项目和两类历史／多项／同值 pending 建立完整批次。先通过普通 contact 建立全部受影响关系，包含历史与进入前 current 的 nonpair links。按明确 older／current 选择确认后，核对两类实际历史、answers、地点 provenance、原关系历史和 parent binding，关系集与 project_entry 数量不得增加。

两类完整映射与逐槽选择、known／两类 pending／复合指纹、缺失历史或 current 所需关系、失去资格和 due 均须整批零写。对两类实际应用、当前值、family／共同 metadata、end 和两个 payload 消费逐步注入错误或抑制，证明已做的另一类也回滚；静默改写输入指纹或伪造共同回执不能放行。精确重放检查两类 canonical 映射／选择，普通编辑、接触作废或匿名化后不重复历史、初始化或恢复文本；接触作废后的重放还须返回原确认时间，并保持全部业务状态不变。

`verify_personal_merge_mixed_resolution_confirmation_concurrency.sh` 使用独立会话与指定 PID／精确锁，核对完整子命令／接触预锁先于代次锁，以及其他关联对象和关系也在应用前取锁。覆盖普通接触修订、关系更新、两类待分配登记、到期处置、同请求、撤权、当前项目和等待后期限。集合增长须拒绝，不补取反向锁。三个非 RC 模式的首次与终结重放均先返回固定 0A000，全部持久状态不变。

真实 0141 基线冻结全部旧数据、函数与关系目录，仅应用 0142。只允许两个确认器的应用段、项目证明委托和项目结束门禁窄分支变化。旧 OID／owner／ACL／config、其余实现与全部旧数据不变；新 FK 在旧父表增加的内部 RI trigger 精确核对，不忽略原触发器。新增共同四列 metadata 表及三条 FK 后，严格依赖 inventory 为 388；各旧版本保留专用检查，最新 inventory 在 0142 后执行。

完整 Docker runner 继续运行 fresh、全部 check／fixture／并发、checksum、Backend PostgreSQL integration 和独立 cluster dump／restore。恢复库不重跑 migration 或会提交 synthetic 数据的并发脚本。MANUAL-164／TEST-175 不证明缺关系混合进入、完整拆分、生产身份、真实 PII、部署、HTTP／UI 或设备同步。

### 7.31 混合显式项目进入（Issue #613）

0143 fixture 使用真实 owner、对象、接触和两类待分配事实，同时保留已有槽与项目 missing 槽。验证双类型、同槽接触／项目、历史／多项／同值、明确旧候选、历史与当前不同的非配对链接，以及全部已有时的空确认集。原事实、答案、地点来源、历史和 binding 保留；只新增明确确认的真实阶段 0、active、无备注 rev1 进入，最终只有一个共同 end。

缺失、多余、重复、错误项目／来源／pending、没有选作当前候选的确认，以及其他缺失关系均须全库零写拒绝。分别在初始化、初始 revision、外层请求／origins、内部两类应用／回执、end 和两个载荷消费处注入故障或抑制；metadata 静默改写、缺少 origin 或内层证明同样全回滚。重放规范化顺序与 UUID 大小写，普通编辑和匿名化后不恢复历史值或重新初始化。

`verify_personal_merge_mixed_project_entry_confirmation_concurrency.sh` 使用真实双会话和精确 PID／锁，验证全部 child／contact 先于代次锁，其他关联对象和已有关系先于初始化。覆盖普通进入／关系写入双向竞争、接触修订、两类 pending 增长、request、撤权、scope、due 和非配对等待。集合变化须拒绝重取，不补反向锁；三种非 RC 的首次及终态重放均先返回固定 0A000，持久状态不变。

真实 0142 基线冻结全部旧数据、函数、约束、索引与触发器，再仅应用 0143。只允许旧 0140 初始化块精确提取并立即共用；其余旧函数及 OID／owner／ACL／config 不变。两张 metadata 表新增八条 FK，严格清单为 396；旧父表新增的 RI triggers 单独逐项核对，最新 inventory 在 0143 后执行。checksum 重放及重复回滚断言保持旧数据。

完整 Docker runner 继续验证空库、全部 fixtures／并发／权限、历史升级、Backend PostgreSQL integration 和独立 cluster restore；恢复库不重复执行迁移或提交并发样本。MANUAL-165／TEST-176 不证明全部未知事实、完整拆分、生产、真实 PII、部署、HTTP／UI 或设备验收。

### 7.32 旧受限单项确认的事务隔离（Issue #618）

0128 的真实终态重放曾在 REPEATABLE READ 旧快照中，于账号撤权提交后仍返回原回执。合成探针以同 actor／request advisory key 和精确 waiter／holder PID 证明等待及提交顺序；新的 READ COMMITTED 连接对同一请求正确返回 42501。这是旧事务快照的证据，不是生产事故。

0144 只在旧受限 confirmer 的父请求锁之前插入三行 READ COMMITTED 门禁。结构检查确认门禁恰好一次、先于锁和回执读取，签名、私有 owner／ACL、SECURITY DEFINER、VOLATILE 与 search_path 保持原值。其余旧 body 和历史 migration checksum 不变。

原 0128 并发脚本保留全部 exact-PID 场景，并增加 REPEATABLE READ、SERIALIZABLE、READ UNCOMMITTED 的首次及真实终态重放六组拒绝。错误必须精确为 `0A000 pending contact confirmation requires read committed`，完整 app_data／app_private 状态不变。READ COMMITTED 的真实应用和原回执零写入重放继续通过。

正式 runner 在真实 0143 baseline 先提交单项确认，再冻结全部旧业务数据和函数 catalog。0144 后只允许目标函数精确增加门禁；剥离门禁须还原旧 body，OID／owner／ACL 等 metadata 与其他函数不变。旧回执、checksum 重放、fresh、全部并发和独立 cluster restore 分别验证。

MANUAL-166／TEST-177 只补这个旧私有入口，不据此保证所有旧 writer 都有隔离门禁。普通 writer、其他旧入口、外部身份、生产、runtime、Backend／HTTP／UI 及 scheduler 均不在此片范围内。

### 7.33 已知来源代次结束与到期的事务隔离（Issue #620）

合成双会话分别完成真实结束和到期。终态 waiter 在 REPEATABLE READ 中看到 active，随后等待精确的 actor／request advisory key。holder 提交撤权后，旧版本仍返回原回执。新 READ COMMITTED 连接重放同一请求时正确拒绝 42501。

0145 向两个既有私有入口各插入三行隔离检查。迁移锚点和真实升级确认门禁紧跟输入校验。fresh 与独立 restore 检查门禁先于授权查询、请求锁和回执读取。原并发脚本继续覆盖现有锁序，并验证三种非 RC 模式下各入口的首次与终态重放共 12 组。每组核对固定 0A000、消息及完整业务状态。READ COMMITTED 的原回执可精确重放。

真实 0144 升级先提交结束与到期回执，并确认到期匿名化两端。升级和 checksum 重放后，逐值比对全部旧业务数据与应用函数 catalog。两个目标函数各只增加指定门禁，OID、owner、ACL 与其余 body 完全保留。两种原回执都在只读 READ COMMITTED 事务中零写入重放。MANUAL-167／TEST-178 对应此私有数据库修正。

### 7.34 私有 v2 激活的事务隔离（Issue #621）

合成双会话先成功激活，再让 REPEATABLE READ 重放建立旧快照并等待同一请求锁。另一会话提交撤权后，旧实现仍返回原代次。新 READ COMMITTED 连接重放同一请求时拒绝 42501。

0146 在 v2 输入校验之后、首次查询授权之前插入三行门禁。fresh 和独立 restore 检查其位置与私有 ACL。现有并发脚本保留锁后撤权场景，新增三种非 RC 首次及重放共六组，逐组比较固定错误与完整业务状态。

真实 0145 升级先提交原 v2 激活，并保存请求、审计、成员、全部业务表和函数 catalog。升级和 checksum 重放后确认函数仅增加指定门禁，原代次在只读 READ COMMITTED 中零写入重放。MANUAL-168／TEST-179 对应此私有入口。

### 7.35 结束分配的事务隔离（Issue #622）

合成首次调用在 REPEATABLE READ 中建立 active 快照并等待真实代次 fence。撤权提交后，旧实现仍写入结束事件。已完成请求也可在同类旧快照中重放。新 READ COMMITTED 连接对同一已撤权账号拒绝 42501。

0147 在输入校验后、首次授权查询前插入三行门禁。首次与重放各覆盖三种非 RC 模式并比较完整业务状态。新增 READ COMMITTED 对照等待真实 fence，holder 提交撤权后调用必须返回 42501，分配仍活动且无结束事件。原两种激活顺序与精确重放继续验证。

真实 0146 升级先提交原结束回执，保存全部业务表与函数 catalog。升级和 checksum 重放后逐值比较，原回执在只读 READ COMMITTED 中零写入重放。fresh 和独立 restore 校验门禁位置与私有 ACL。MANUAL-169／TEST-180 对应此修正。

### 7.36 旧版私有 v1 激活的事务隔离（Issue #624）

在 0147 合成库中，REPEATABLE READ 激活等待分配结束事务持有的代次 fence。账号删除请求在等待期间提交，持锁的分配事务随后回滚。旧实现仍提交一个代次和两个活动成员。新的 READ COMMITTED 调用返回 42501。

0148 在首次更新 fence 前检查隔离模式。并发回归验证三种非 RC 模式准确拒绝且完整业务状态不变，同一对象对仍可在 READ COMMITTED 中正常激活。真实账号删除竞态复用 0114 锁检查，READ COMMITTED 在锁释放后返回 42501，保留已提交的账号删除记录且没有代次或成员写入。

真实 0147 升级先提交旧版 v1 代次。升级和 checksum 重放后核对旧代次、成员、全部业务表和函数 catalog。fresh 和独立恢复检查门禁位置与私有 ACL。MANUAL-170／TEST-181 对应该修正。

### 7.37 私有双对象预览的事务隔离（Issue #629）

0148 合成库中，一会话在 REPEATABLE READ 下读到活动分配，另一会话通过 0118 结束分配并提交。旧快照随后仍可预览两个对象，并提交一条收据、两条查看事件及一条审计。新的 READ COMMITTED 连接返回 42501。

0149 在预览的首条查询前检查隔离模式。并发回归验证三种非 RC 模式精确拒绝且业务状态不变。真实结束分配提交后，旧快照返回 0A000，新 READ COMMITTED 返回 42501，预览相关记录均不增加。既有单语句快照、15 分钟有效期和保留截止回归继续验证。

真实 0148 升级先提交原预览，再验证收据、查看事件、审计和全部旧业务表与函数 catalog。checksum 重放后再次逐值核对。fresh 和独立恢复检查门禁位置与私有 ACL。MANUAL-171／TEST-182 对应该修正。

### 7.38 私有接触暂存的事务隔离（Issue #631）

0149 合成库先提交一次 0127 暂存。旧 REPEATABLE READ 精确重放等待同一请求锁时，另一会话通过正常入口提交账号删除申请。释放锁后，旧重放仍返回原 pending UUID，并提交一次 fence 更新。新的 READ COMMITTED 调用返回 42501。

0150 在输入校验后、请求锁和 fence 前拒绝三种非 RC 模式。首次和重放均精确返回 0A000，完整业务状态不变。回归用例保留原并发顺序，核对合法重放只按原合同更新 fence，并验证真实账号删除申请提交后的两种拒绝均无副作用。

真实 0149 升级先提交一条有效的暂存，再逐值核对原 header、payload、全部旧业务表和函数 catalog。checksum 重放后重复校验。fresh 和独立恢复检查门禁位置与私有 ACL。MANUAL-172／TEST-183 对应该修正。

### 7.39 私有授权投影的事务隔离（Issue #633）

0150 合成基线先建立旧 REPEATABLE READ 项目快照，再通过正常 `select_personal_project_context` 提交项目切换。旧事务以 runtime 身份调用既有读取桥，仍返回原双来源投影并提交两条 viewed；新的 READ COMMITTED 调用旧项目返回 42501。

0151 只在 0122 私有授权核心的输入校验后、唯一查询前增加 READ COMMITTED 门禁。三种非 RC 模式返回固定 0A000，原输入校验优先。回归重现上述顺序并验证两类拒绝均不改变业务或审计；合法 RC 仍返回原文档，每个来源恰好一条 viewed。原 0122 并发脚本继续验证查询期间事实变化时的单语句一致快照。

真实 0150 升级先提交合法 v2 代次和授权投影读取，再核对原投影、全部业务表与函数 catalog，checksum 重放后重复校验。fresh 和独立恢复检查门禁位置、私有核心及既有 bridge ACL。MANUAL-173／TEST-184 只证明合成数据库行为；当前 HTTP 使用独立自动提交查询，本复现不证明其运行旧 RR 事务。

### 7.40 私有拆分预检与代次目录的事务隔离（Issue #635）

0151 合成基线分别为 0125 拆分预检和 0126 代次目录建立旧 RR 项目快照。正常项目选择接口在另一会话提交切换后，两个旧事务仍能经 runtime wrapper 返回原项目结果，并各追加两条 viewed。fresh RC 均对旧项目返回 42501，完整业务和审计状态不变。

0152 只给两个私有授权核心各加三行 READ COMMITTED 门禁。0125 原 NULL generation 校验在门禁前；0126 在首条 context 查询前检查。其余已进入函数的非 RC 调用返回固定 0A000，嵌套 context 校验仅在支持的 RC 模式执行。SQL 参数求值和类型转换发生在进入函数前，不属于此错误优先级。共享 STABLE context、底层预检和原 wrapper 保留。

回归分别验证三种非 RC、上述校验顺序、原 RC 结果及每来源一条审计，以及真实项目切换后的旧 RR／fresh RC 拒绝。真实 0151 升级先保存合法 v2 代次、收据、预检、目录和四条 viewed，再逐值比较完整业务表与函数 catalog；checksum 重放后再次核对。原 0125／0126 单语句并发、fresh 和独立恢复检查继续执行。MANUAL-174／TEST-185 只证明合成 PostgreSQL 行为，不证明生产或 HTTP 使用 RR。

### 7.41 保留期的 UTC 日历计算（Issue #641）

0152 基线通过普通创建和策略 writer 建立对象后，仅切换 UTC／America/New_York 会话时区，六个月后的绝对截止便相差一小时。旧合同没有指定月份计算时区，ADR-0205 现明确采用 UTC 日历月，并将提前复核窗口固定为连续 720 小时。

普通 v3 提交的有效接触时间比续期时刻晚约十二小时时，旧首次续期回执还会比当时的当前截止早约十二小时。0153 将真实续期时刻与既有最新基准取较晚者，避免遗漏这类有效接触，不改变时间输入规则。

0153 只替换共享截止、续期新截止和任务窗口三处算术，不改变连接时区或 JSON 时间字符串的显示方式。fixture 通过正常 writer 验证跨时区截止、普通和更晚接触两种续期基准、新事件、返回值与精确重放，并以固定日期覆盖月末、闰年、DST 与东西时区。历史回执保留原截止，当前动态截止按新规则重算。

真实 0152 基线先提交一份非 UTC 会话的续期回执，再保存全部业务表和完整函数 catalog。升级与 checksum 重放只允许三处必要 body 变化；原事件、回执及其他数据逐值保留。完整 Docker runner 继续执行 fresh、既有并发和独立恢复。MANUAL-175／TEST-186 只证明合成数据库行为，不证明生产部署或清理 SLA。

### 7.42 管理跟进意愿配置的授权时间精度（Issue #651）

真实 0153 基线中，报告权限在毫秒边界后 1 微秒生效，普通配置调用虽已获授权，仍会因 provenance 参考时间被截到毫秒而返回 42501。0154 只替换配置函数的一处时间赋值：全部锁和最终授权完成后，以完整精度采样时间，再由原 validator 检查 exact actor／membership／grant IDs 及三段半开区间。校验针对保存的参考时点；报告 JSON 和配置回执的毫秒显示合同保留。

fixture 验证 32 次刚生效的合法 grant、逐版本完整 provenance、未来与过期 grant 的零写拒绝，以及原回执精确重放。既有配置、报告发布及并发检查继续运行。真实 0153 升级先保存正常配置回执、全部业务数据和完整函数 catalog；升级与 checksum 重放只允许 configure 的该表达式变化，旧数据、OID、owner、ACL 和其余实现逐值保留。

MANUAL-176／TEST-187 仅证明合成 PostgreSQL 行为，不开放生产、runtime grant、Backend／HTTP／UI 或调度入口。

### 7.43 私有管理跟进意愿配置的事务隔离（Issue #653）

真实 0154 基线中，配置 writer 的旧 RR 事务在另一事务撤销 grant 并提交后，仍能首次写入并提交新配置；保存的参考时间已晚于撤权边界，fresh RC 则返回 42501。advisory locks 串行化变更，但不能刷新旧事务快照。

0155 在原输入校验后、请求锁及授权查询前加入 READ COMMITTED 门禁。三种非 RC 模式的首次与精确 replay 均返回固定 0A000；原 RC 锁后授权、版本、回执和 0154 时间精度保留。脚本以真实独立事务复现撤权交错，核对拒绝后完整业务状态不变，并继续验证 fresh RC 撤权拒绝。

真实 0154 升级先保存两个正常版本、原回执、全部业务数据与完整函数 catalog；升级及 checksum 重放只允许该门禁插入，两个旧回执均在只读 RC 下逐值重放且零写。MANUAL-177／TEST-188 仅覆盖私有 PostgreSQL，不据此声称生产或 HTTP 使用旧快照，也不开放这些入口。

### 7.44 私有管理跟进意愿配置读取的事务隔离（Issue #654）

真实 0155 基线中，reader 的旧 RR 事务在普通 SELECT 固定快照后，仍能沿用另一事务已提交撤销的 grant，返回原 enabled 状态及完整 configuration JSON；同一身份、项目的 fresh RC read 返回 42501。读取没有可触发 serialization 的写入，advisory locks 也不能刷新旧快照。

0156 只在 reader 原输入校验后、首条授权查询与所有锁前加入 READ COMMITTED 门禁。三种非 RC 调用固定返回 `0A000 management follow-up consent opt-in read requires read committed`；NULL／metric 输入错误仍先返回 22023。0074 私有 candidate bridge 通过既有 SECURITY DEFINER helper 委托 reader，窄 ratio role 仍只能执行 helper，原 reader 保持 owner-only ACL。正常 RC 的未配置、enabled、disabled 文档及 0154／0155 writer 修正保留。

[并发脚本](../../tool/verify_management_follow_up_consent_opt_in_read_isolation_concurrency.sh)用正常 bootstrap、组织创建、项目成员分配和 grant DML 建立前提，保留所有约束与 trigger。`MANAGEMENT_OPT_IN_READ_ISOLATION_EXPECT_BASELINE=1` 只接受真实 0155，跳过门禁前置断言，撤权后旧 RR 返回原配置时明确 RED 退出；0156 则验证旧 RR 固定 0A000、fresh RC 42501 及完整业务状态不变。[真实升级 fixture](../../backend/database/fixtures/upgrade/0155_management_follow_up_consent_opt_in_read_isolation_live.sql)保存两个正常版本、原 read／bridge 文档、write 回执、全部业务数据与完整函数 catalog；0156-only 升级及 checksum 重放只允许 reader 门禁插入，所有旧 JSON 逐值保留并在只读 RC 下零写重验。

MANUAL-178／TEST-189 只覆盖合成私有 PostgreSQL，不开放生产、runtime grant、Backend／HTTP／UI 或调度入口。完整 Docker、固定提交 CI 和 main 验收仍须分别通过。

### 7.45 疑似重复联系方式的首尾空白（Issue #657）

真实 0156 基线运行[正式 fixture](../../backend/database/fixtures/0157_personal_target_duplicate_contact_whitespace.sql)时，`all_unicode_edges` 返回空提示，期望为 `{1,2}`，因此明确失败；普通空格对照通过。0157 让 CSV 同文件和已有对象提示、双对象预览及 receipt validator 共用比较 helper，去除首尾 Unicode `White_Space` 与 BOM，空结果转 null。电话大小写、标点和内部空白不变，email 继续使用原 `lower` 比较。

原资料值、普通创建 writer、CSV canonicalizer 和行指纹不变。[真实升级 fixture](../../backend/database/fixtures/upgrade/0156_personal_target_duplicate_contact_whitespace_live.sql)保存全部业务状态、完整函数 catalog 和旧已完成 CSV 回执；0157-only 升级与 checksum 重放只允许三个旧函数的比较表达式变化及新增 helper。旧完成回执仍精确重放；待确认 preview 的提示改变时返回原合同的 `stale_preview`。

从仓库根目录运行 `./tool/run_postgres_tests_in_docker.sh`，由正式 runner 执行 fresh、升级、旧 0111／0113 checks 与 fixtures、checksum 和独立恢复。MANUAL-179／TEST-190 只覆盖合成私有 PostgreSQL；局部回归通过不代替完整 Docker、固定提交 CI 或 main 验收，也不开放生产、runtime grant、Backend／HTTP／UI。

### 7.46 CSV 字段归一化与回执版本（Issue #659）

真实 0157 基线用合法名称、仅含 tab 的电话和仅含 NBSP 的 email 完成普通 preview／confirm，返回 `confirmed`、建立数为 1，两个可选字段仍非 null。0158 新预览使用 normalization version 2，在原长度校验前去除 Unicode `White_Space` 与 BOM，空姓名拒绝，可选空字段转 null，内部字符保留。

preview 的 `normalization_version` 将既有回执固定为 1、新回执固定为 2。确认和重放只按保存版本选择 canonicalizer；旧完成请求继续按原指纹精确重放，原 tab 漂移仍返回 23505。旧待确认字段若按新版会改变，返回 `stale_preview` 且零建立；字段不变的旧回执可确认。新版本的归一化等价输入返回同一已完成回执，不改写原对象或普通创建 writer。

[正式 fixture](../../backend/database/fixtures/0158_personal_target_csv_import_whitespace.sql)验证新字段值、长度边界与重放；[真实升级 fixture](../../backend/database/fixtures/upgrade/0157_personal_target_csv_import_whitespace_live.sql)保存旧完成及待确认回执、全部业务状态和完整函数 catalog，核对升级与 checksum 重放的预期变化。从仓库根目录运行 `./tool/run_postgres_tests_in_docker.sh`，由正式 runner 继续执行 fresh、既有 checks／fixtures 和独立恢复。MANUAL-180／TEST-191 仅覆盖合成私有 PostgreSQL；完整 Docker 与固定提交 CI 分别留证，不开放生产、runtime grant、Backend／HTTP／UI。

### 7.47 项目关系待分配文本的 Unicode 空白（Issue #661）

真实 0158 基线中，正常 private stage 接受并原样保存仅含 U+202F 的备注和仅含 U+00A0 的 `other` 详情；两个字段单独输入也被接受。tab 对照返回原 22023，含实际内容的对照成功。0159 只在原精确重放返回之后、首次 pending UUID 创建之前增加检测，拒绝新请求中全为 Unicode `White_Space` 与 BOM 的非 null 字段，错误仍为 `22023 invalid unassigned project relationship request`。

[正式 fixture](../../backend/database/fixtures/0159_personal_merge_project_relationship_unicode_text.sql)验证新请求拒绝、原长度边界和有内容原文的保存。[真实升级 fixture](../../backend/database/fixtures/upgrade/0158_personal_merge_project_relationship_unicode_text_live.sql)保留真实旧全空白 payload 与 receipt，验证精确重放和 typed 漂移仍走原合同。全部旧业务状态不变，函数 catalog 只允许 stage 的该检测插入。原 POSIX 检查、表 CHECK、普通 writer 与锁序保留，不修改历史文本或增加归一化版本。

从仓库根目录运行 `./tool/run_postgres_tests_in_docker.sh`，由正式 runner 执行 fresh、真实升级、checksum、既有 checks／fixtures 和独立恢复。MANUAL-181／TEST-192 仅覆盖合成私有 PostgreSQL；完整 Docker 与固定提交 CI 分别留证，不开放生产、runtime grant、Backend／HTTP／UI。

### 7.48 个人合并接触确认的有界子命令键（Issue #663）

真实 0159 基线用 2600 字节低压缩 TEXT contact ID 和独立短 command ID，普通 submit、revise、0127 stage 均成功。0128 确认在 audit 唯一索引报 `54000`，索引行 2720 字节超过测试库的 2704 字节上限；0130 的 current 子命令在 `processed_commands` 主键处失败。两条路径各重复两次，短 ID 对照成功。不要把 contact ID 拼入普通提交的 command ID，否则可能在进入本次确认路径前就触发超限。

0160 只缩短内部子命令的 contact 后缀：UTF-8 字节数不超过 2048 时保留原 `字节数:contact ID`，超过时改为 `sha256-v2:` 加原始 UTF-8 字节的 SHA-256 十六进制摘要。外前缀、请求 UUID、current 标记和原 ID 保留。0128、0130、0142 mixed v1、0143 mixed v2 的协调器须在 fence 前预锁新键及长 ID 的旧 v1 别名，并检查两者预占；0142 共享应用只执行新派生键。proof 精确接受旧完整 v1 或新派生式，不改普通 v3 writer。

[正式 fixture](../../backend/database/fixtures/0160_personal_merge_bounded_child_commands.sql)验证四入口长 ID 确认、64 字节对照、2048／2049 UTF-8 字节边界、新旧键预占、typed 漂移和晚期 end 异常的整批回滚。[真实升级 fixture](../../backend/database/fixtures/upgrade/0159_personal_merge_bounded_child_commands_live.sql)先在 0159 提交四入口 pending 和旧可压缩长 v1 完成回执，升级后须逐值核对全部旧业务及完整函数 catalog，验证旧回执零写重放和原 pending 继续确认。仅六个旧函数 body 及新增 helper 可有预期变化，OID、owner、ACL 保留。

从仓库根目录运行 `./tool/run_postgres_tests_in_docker.sh`，由正式 runner 执行 fresh、真实升级、checksum、既有 checks／fixtures 和独立恢复。MANUAL-182／TEST-193 只覆盖合成私有 PostgreSQL；局部通过不代替完整 Docker、固定提交 CI 或 main 验收。无新表、grant 或依赖，不新增生产、Backend／HTTP／UI 入口。

### 7.49 个人合并接触 metadata 的精确私有键（Issue #665）

真实 0160 基线中，2670 字节低压缩 TEXT contact ID 使用独立短 command ID，普通 submit、revise 和 0127 stage 成功。
0128 确认仍在 private application 的复合唯一索引报 `54000`，索引行 2720 字节超过测试库的 2704 字节上限。
此处验证 metadata 索引，0160 的有界子命令修正继续保留；ordinary writer 已拒绝的数据不计为本项回归。

0161 的 private identity map 用 raw contact ID 主键和唯一 bigint identity 建立精确对应，另设 pair UNIQUE。
四张收据表的 key 非空且有 exact pair FK，四个宽 UNIQUE／PK 与 choices→current FK 改用 key，窄 history UNIQUE 和八个 ordinary raw FK 保留。
BEFORE INSERT 只补 null key，显式错误 key 必须被 FK 拒绝。
map 禁止 UPDATE，DELETE 允许 contacts 级联；四表到 map 的 NO ACTION 不能删除历史收据。

[正式 fixture](../../backend/database/fixtures/0161_personal_merge_contact_metadata_keys.sql)验证 0128、0130、0142 mixed v1 和 0143 mixed v2 的短／长 ID、精确映射、同 contact 复用 key、错 key、精确重放与晚期 end 故障整批回滚。
[真实升级 fixture](../../backend/database/fixtures/upgrade/0160_personal_merge_contact_metadata_keys_live.sql)先在 0160 提交四入口长 pending 和短／长已完成回执。
升级后须逐字段核对全部旧值、旧收据和完整旧函数 catalog，再重放原回执及确认原 pending；schema 按 0161 变更。

迁移在独占 DDL 锁下只回填新增列，四个指定 immutable guard 必须恢复启用。
结构检查核对 NOT NULL、identity／pair 唯一性、exact FK、trigger 和私有权限；strict purge inventory 净增五个 FK 至 401，并更新 choices→current 定义。
另验证 contacts 删除会清理 map，其他 contact 映射保留。
原 coordinator、proof、普通表与 writer 不改，不扩大 finalizer 的固定删除范围。

从仓库根目录运行 `./tool/run_postgres_tests_in_docker.sh`，由正式 runner 执行 fresh、真实升级、checksum、既有 checks／fixtures 和独立恢复。
MANUAL-183／TEST-194 只覆盖合成私有 PostgreSQL；各项运行结果分别留证，不能将局部回归写成完整 Docker、固定提交 CI 或 main 已通过。
不新增生产、runtime、Backend／HTTP／UI 入口。

### 7.50 个人计划回拨午夜的首次边界（Issue #667）

真实 0161 基线用正常 bootstrap／list context 建立个人上下文，首版目标设为 3、周起始日设为 7、统计时区为 `America/Havana`。
在 `2025-11-02T04:30Z`（第一次当地 `00:30`）保存，原 cycle start 返回未来的 `05:00Z`，已写 revision 1 后返回 SQL NULL。
同日 `05:30Z`（第二次 `00:30`）、UTC 和 Chicago 对照正常。

0162 的新私有 helper 对 nominal 本身及前后各连续 24 小时采样 offset，构造当地午夜的 UTC 候选并精确 round-trip 过滤，取最早解。
无 exact 候选时仍返回原 nominal，保留 gap 转换。
cycle start 与两参数 cycle until 共用该 helper，Havana 的两个午夜均取 `04:00Z`。
cycle start 在当前周起始日期及其后七天的首次午夜中取不晚于 reference 的最大值，使本票回拨情形的当前 UTC 周期包含 reference。
Casey 的 `2010-03-05` 午夜应取前日 `13:00Z`，较晚解为 `16:00Z`；该三小时回拨已由 PG16 确认。
中间的 `15:30Z` 对应前日 `23:30`，也必须保留 `13:00Z` 开始的新周期。

[正式 fixture](../../backend/database/fixtures/0162_personal_action_plan_midnight_fold.sql)须通过普通 save／read 验证首次与重复午夜、正常和 gap 对照、相邻周期边界。
[真实升级 fixture](../../backend/database/fixtures/upgrade/0161_personal_action_plan_midnight_fold_live.sql)在 0161 保存旧行和旧异常版本，升级后逐字段核对计划、版本及 effective 时间。
完整旧函数 catalog 只允许两个 cycle helper 的 prosrc 变化；原 OID、owner、ACL 和其他函数保留，新 helper 的私有权限单独检查。

旧较晚 effective 时间不会被修正后的 helper 提前激活。
如果历史参考时刻仍早于保存值，read 和精确 replay 可能继续返回 SQL NULL；升级检查须保留并明确这项兼容边界，不能写成历史数据已修复。
PLAN-005 的下一周期生效政策保留，整日跳过（如 Pacific/Apia）另行跟踪。

从仓库根目录运行 `./tool/run_postgres_tests_in_docker.sh`，由正式 runner 执行 fresh、真实升级、checksum、既有 checks／fixtures 和独立恢复。
MANUAL-184／TEST-195 只覆盖合成私有 PostgreSQL，各项执行结果分别留证；未完成的全套或固定提交 CI 不能记为通过。
不新增 runtime、HTTP／UI 或通知入口。

## 8. Drift v19 生成文件怎样检查

当前本地 schema 版本是 v19。数据库结构变化后先重新生成：

```bash
dart run build_runner build
dart run drift_dev schema dump \
  lib/data/local_database.dart \
  drift_schemas/drift_schema_v19.json
dart run drift_dev schema generate \
  drift_schemas \
  test/generated_migrations
```

随后运行：

```bash
dart format --output=none --set-exit-if-changed lib test
dart analyze
flutter test --no-pub test/data/local_database_migration_test.dart
```

CI 会在临时目录重新生成 v19 snapshot 和 migration helper，并与仓库文件逐字比较。手工修改生成文件不能通过该检查。

## 9. 六个平台 build 怎样运行

平台 build 证明工程能编译，不证明真实设备权限或外部服务可用。

| 平台 | CI 操作系统 | build 命令 |
| --- | --- | --- |
| Android | Linux | `flutter build apk --debug --no-pub` |
| Web | Linux | `flutter build web --release --no-pub` |
| Linux | Linux | `flutter build linux --debug --no-pub` |
| iOS | macOS | `flutter build ios --debug --no-codesign --no-pub` |
| macOS | macOS | `./tool/build_macos_unsigned.sh` |
| Windows | Windows | `flutter build windows --debug --no-pub` |

一台 Mac 不能本地完成 Windows 或 Linux build。一台 Windows 也不能构建 iOS。GitHub Actions 使用对应操作系统补齐六个平台。

## 10. GitHub Actions 与本机测试的对应关系

每个 PR 触发 [CI workflow](../../.github/workflows/ci.yml)。当前有九个 job：

| CI job | 重复的主要证据 |
| --- | --- |
| Flutter quality and tests | 格式、分析、全部 Flutter tests、边界、链接和 Drift 生成比较 |
| PostgreSQL rebuild, permissions, and restore | migration、check、fixture、Node 24 Backend→PostgreSQL 对账、并发、checksum 和恢复 |
| Backend identity, context, and sync | TypeScript check 和全部 Backend tests |
| Build Android／Web／Linux／iOS／macOS／Windows | 六个平台独立 build |

CI 的 PostgreSQL job 在 Linux runner 上执行同一个 Docker runner。默认会拉取 `postgres:16` 和 `node:24-bookworm`，在临时容器中运行 `psql`、Backend build 和 runner 明确列出的全部 Backend integration；它不需要 runner 上的 PostgreSQL service，也不占用本机端口。两条路径执行相同的 migration、check、fixture、Backend 对账和并发脚本。

该 job 的总限时为 65 分钟。完整套件曾在恢复库后段触及原 20 分钟上限；加入 0141 后，[CI 39404312508](https://github.com/XavierOwen/tongxingzhe-app/actions/runs/39404312508) 又达到 40 分钟上限。

加入 0142 后，[main CI 39641625912](https://github.com/XavierOwen/tongxingzhe-app/actions/runs/39641625912) 在独立恢复的 0141 fixture 被 50 分钟上限取消。日志没有 SQL 断言错误，且本地完整 runner 与相同内容树的 PR CI 已通过；这不等于该次 main 验证通过，仍须等待修复后的 main 完整验收。

这里只扩大整套执行预算。各脚本的 statement／lock timeout、全部测试和检查保持不变；断言失败仍按具体日志定位，不当作预算问题处理。

本机通过是提交前证据。远端 CI 通过是干净环境证据。合并前应同时检查两者，不能根据本机结果推断 GitHub 已通过。

## 11. 常见失败怎样定位

| 症状 | 先检查 |
| --- | --- |
| `docker: command not found` | Docker 是否已安装，终端是否重启 |
| `Cannot connect to the Docker daemon` | Docker Desktop／Engine 是否已启动，当前用户是否有权限 |
| 镜像下载失败 | 网络、代理和 Docker registry 访问 |
| `bash -n` 失败 | Docker runner 或 PostgreSQL 并发脚本的 shell 语法；CI 逐文件检查 |
| migration 第一次失败 | 输出中的第一个 migration 文件和 PostgreSQL 错误码 |
| 第二次 migration 报 checksum 不同 | 已执行的 migration 是否被改写 |
| fixture 失败 | 最后打印的 fixture 文件和异常文本 |
| `contact-location-evidence.integration.js` 未找到 | 当前 checkout 是否包含对应 TypeScript source；没有它就不能声称四层对账通过 |
| Node 24 `npm ci` 或 build 失败 | npm registry、lockfile、Node 镜像和 Backend TypeScript 错误 |
| Backend 地点来源 integration 断言失败 | 先保留 Node 阶段完整 stdout，再分别检查 Store 映射、SQL fixture 和 privacy assertion |
| Backend 同意占比 integration 断言失败 | 检查 runtime identity／project 参数、0048 当前开关、0049 union 和 Store exact-key 解析 |
| Backend 同意占比开关 integration 断言失败 | 检查 current project、固定 metric、0048 版本／幂等合同与 disabled metadata |
| Backend 阶段变更汇总 integration 断言失败 | 检查 0051 的 current pointer `FOR UPDATE`、actor／project／changed-at 索引、匿名化历史和 `5 / 4 / 3 / 2` 对账 |
| `verify_personal_relationship_stage_change_summary.sql` 失败 | 检查 runtime 是否只有 bridge `EXECUTE`、`search_path`、exact keys 和 `EXPLAIN` 是否走部分索引 |
| restore check 失败 | dump schema 范围、role、函数授权和恢复 owner |
| Flutter 单测通过但完整测试失败 | 共享状态、生成文件或其他模块的回归 |
| 离线对象测试通过但真机不启用缓存 | 安全存储探针、本地数据库能力和六平台证据矩阵 |
| 某平台 build 失败 | 该平台 job 的第一条失败命令，不把它写成所有平台失败 |

先保存第一条稳定错误。后续清理错误常由第一条失败引起，不应同时修改多个层次。

### 7.51 个人计划整日跳过后的周期衔接（Issue #669）

在真实 0162、`Pacific/Apia`、Friday 起始的计划中，正常 bootstrap／list／save 于 `2011-12-31T00:00Z` 创建目标 3。
旧 until 为 `2012-01-06T10:00Z`，下一 Friday start 却是 `2012-01-05T10:00Z`，重叠一天。
正常新 mutation 仅把目标改成 4，也排到较晚一天；下一 Friday 读取仍为目标 3。正式 fixture 必须先在 0162 命中这一 RED。

0163 新私有 helper 输入同一配置算出的 resolved start、时区和 weekday，恢复 nominal 周起始日期后加七天，再调用首次午夜 helper。
只修改 document／save 两个调用点，完整旧函数 catalog 仅允许两处 prosrc 改变；旧两参数 helper、0162 helper 和元数据保留。
[正式 fixture](../../backend/database/fixtures/0163_personal_action_plan_skipped_date.sql)覆盖目标变更、边界场次、三种连接时区、重放、requested 设置的既有下一周期政策，以及 UTC、Apia Saturday、Havana 历史 fold／gap、Casey 和 Chicago 对照。
[真实升级 fixture](../../backend/database/fixtures/upgrade/0162_personal_action_plan_skipped_date_live.sql)经正常 writer 提交旧计划和 pending，冻结全部旧行及函数 catalog，再核对新派生边界和零写重放。

不回写已存 pending effective。旧错误 pending 仍可能晚一天生效并阻止新修改；历史 replay 的派生 until 可变化，不能断言整个 JSON 不变。
由 `./tool/run_postgres_tests_in_docker.sh` 执行 fresh、真实升级、checksum、既有回归和独立恢复，局部 GREEN 不能替代完整 Docker 或固定提交 CI。
MANUAL-185／TEST-196 仅覆盖私有 PostgreSQL，不新增生产、runtime、Backend／HTTP／UI 或通知入口；PR CI 通过后合并，精确 main CI 通过后关票。

### 7.52 时区数据升级后的冻结报告（Issue #672）

真实 PG16.14／0163 上以数据库当前时间正常发布 Havana empty interest baseline，无联系人或伪造 attempts。
旧详情读取 completed、精确 release replay 原样；实际 dump／restore 到 PG16.16 后，详情变为 untrusted_provenance，直接 validator 报 invalid periods，而原报告、回执和相关函数定义未变。
根因是新旧 tzdata 的 UTC 周界不同；本票保留原发布结果，不重算历史，也不改变 #670 的新计算版本范围。

0164 的四个 validator 先精确查找已冻结文档及本 family approved 同值 provenance，使用原 periods；没有该来源时仍调用原 resolver。
各 owner 只读已有权限的 ledger，原其他校验、当前读取资格、接口和元数据保留，无新 helper／表／grant。
[正式 fixture](../../backend/database/fixtures/0164_management_report_frozen_periods.sql)验证新文档、正常冻结发布、变造拒绝、完整文档及回执、准确 access audit 增量和无新增发布事实。
其 resolver 故障单元只在回滚事务中执行，证明冻结结果不依赖重算；不能把该注入写成真实跨版本升级已复现。

[真实升级 fixture](../../backend/database/fixtures/upgrade/0163_management_report_frozen_periods_live.sql)由 [跨镜像检查](../../tool/verify_management_report_frozen_periods_upgrade.sh)以固定官方 PG16.14 建立旧来源，实际 dump／restore，再用正式 runner 只升级 0164。
跨 restore 后按当前数据库 OID 重新冻结 catalog，业务行须先与原源比较；SQL 升级只允许四个 prosrc 改变。
实际新旧 periods 不同时须明确确认旧读取 RED；规则相同时正常对照通过，永久性分支回归由故障单元补足，避免未来规则变化造成夹具误报。
脚本删除自己启动的旧容器和匿名 volume；完整入口继续执行 fresh、checksum、既有回归和独立恢复。
MANUAL-186／TEST-197 只覆盖私有 PostgreSQL，不开放生产、runtime、Backend／HTTP／UI 或通知，固定 PR CI 通过后合并、精确 main CI 通过后关票。

### 7.53 Consent 报告的 canonical 项目 UUID（Issue #673）

真实 0164 中以正常配置、真实数据库时间、opt-in 和私有报告入口，对照 UUID 变体组 8000 与合法 8abc。
前者正常 approved，后者 producer 完成，但原 validator／release 抛 22023；正式 fixture 必须先 RED，原拒绝不留下发布事实。
0165 只把唯一的 `[89ab][0-9]{3}` 改为 `[89ab][0-9a-f]{3}`，其余函数体、0164 冻结来源、OID、owner、ACL、配置和旧行全部保留。

[正式 fixture](../../backend/database/fixtures/0165_management_consent_project_uuid.sql)覆盖五个合法变体组的发布、读取和重放，以及非法版本／变体／格式拒绝。
[真实升级 fixture](../../backend/database/fixtures/upgrade/0164_management_consent_project_uuid_live.sql)保存 8000 完成回执和 8abc 合法配置／待发布文档，升级前后核对全部旧业务和完整 catalog，只允许该字符类变化，再完成原 8abc 发布并验证旧回执不变。
升级后的新发布测试放在外层 BEGIN／ROLLBACK 中，使 checksum 重放前后仍可严格比较同一 seed。
由 `./tool/run_postgres_tests_in_docker.sh` 执行 fresh、真实升级、checksum、既有回归及独立恢复；MANUAL-187／TEST-198 不替代固定 PR/main CI。
无新 helper、表、grant、计算版本或生产、Backend／HTTP／UI 入口，PR CI 通过后合并，精确 main CI 通过后关票。

### 7.54 渠道周报首次重复午夜（Issue #676）

[回归夹具](../../backend/database/fixtures/0166_management_report_vostok_periods.sql)在 Vostok 的 2023-12-18 两次当地 00:30 计算同一批合成记录。
两周各有 12 条接触，新周另有一条。旧版本第一次拒绝，第二次把新的一条计入上一周；新版本按第一次午夜结束上一周，两次都返回 12。
在只迁移到 0165 的合成库可用 `psql -v legacy_report_week=true -f <fixture>` 观察旧行为失败。默认分支验证新版，事务回滚全部夹具数据。

`execute_management_contact_session_report_v2(project_id, cutoff)` 读取截止时已生效的时区版本，不修改该版本的生效时间。
其计算标记为渠道 report version 2、`iso_week_monday_v2` 和独立 fingerprint；既有渠道聚合与保护网格由两版共用。
[真实升级夹具](../../backend/database/fixtures/upgrade/0165_management_channel_week_v2_live.sql)在 0165 正常发布 v1，正式迁移后验证旧快照、回执、详情、原发布重放，再验证 checksum。
MANUAL-188／TEST-199 只交付私有渠道计算。新版没有发布、目录、导出、HTTP 或界面入口，后续边界见 [#670](https://github.com/XavierOwen/tongxingzhe-app/issues/670)。

### 7.55 兴趣分布周报首次重复午夜（Issue #677）

[回归夹具](../../backend/database/fixtures/0167_management_interest_vostok_periods.sql)为两期五档各放入 12 条合成接触，三位贡献者各 4 条。新 ISO 周在第一次午夜另有一条兴趣 2 档接触。
旧计算第一次拒绝，第二次把新的一条计入上一周；在真实 0166 合成库以 `psql -v legacy_interest_week=true -f <fixture>` 可看到这两个失败。新版两次均显示十格各 12。

0167 的私有入口只有项目和 cutoff 两个参数，由原 reader 结合窄日历读取取得生效的时区版本。两版复用原接触筛选、五档网格与同一整期隐私判定。
[真实升级夹具](../../backend/database/fixtures/upgrade/0166_management_interest_week_v2_live.sql)保留旧报告原值、同截止点计算、详情和原发布回执，随后重复 checksum 与读取验证。
MANUAL-189／TEST-200 覆盖私有计算。新版发布、目录、HTTP 和界面属于后续范围。

### 7.56 地区报告首次重复午夜（Issue #678）

[current-city 回归](../../backend/database/fixtures/0168_management_current_city_vostok_periods.sql)与 [original-region 回归](../../backend/database/fixtures/0168_management_original_region_vostok_periods.sql)分别执行两个旧截止点和新版计算。
以 `legacy_current_city_week=true` 或 `legacy_original_week=true` 的 psql 变量切换到真实 0167 的旧计算。两类旧结果第一次拒绝、第二次错用 19Z；新版的先后两个截止都归到 17Z。
current-city 的历史目标选择仍不可用。original-region 用正常合成发布树与接触 revision 的来源，验证上一周从误显示 11 恢复到正确的 10。

[升级夹具](../../backend/database/fixtures/upgrade/0167_management_region_weeks_v2_live.sql)先建立正常 v1 的两个已发布快照，保持旧计算、详情、回执与原业务行。
同一普通 cutoff 的新版地区来源与网格逐值对账，只有报告和周期版本标记不同。正式 runner 做迁移、checksum 重放和独立恢复。
MANUAL-190／TEST-201 只覆盖私有计算；既有生产、HTTP、UI 和发布入口继续使用原合约。

### 7.57 后续联系同意占比首次重复午夜（Issue #680）

[回归夹具](../../backend/database/fixtures/0169_management_consent_vostok_periods.sql)通过正常授权、项目 opt-in、当前 revision 以及两周各 10 yes／10 no 的合成关联复现 Vostok 错误。
额外一条 yes 从周一第一次午夜开始。用 psql `-v legacy_consent_week=true` 在真实 0168 测试旧版，观察第一次拒绝和第二次 11/21。0169 两处均使用 17Z 并按 10/20 计算。

新版计算先通过与旧版相同的授权和 opt-in，再读取 cutoff 生效的项目时区版本。来源和保护算法共用；现有 v1 快照仍按原合同读取和重放。
[升级夹具](../../backend/database/fixtures/upgrade/0168_management_consent_week_v2_live.sql)从正常 0168 已发布旧报告建立基线，正式升级后逐项核对旧同 cutoff 计算、业务、快照详情、原发布回执和 checksum。
MANUAL-191／TEST-202 覆盖私有计算，发布与 lineage 仍由 [#670](https://github.com/XavierOwen/tongxingzhe-app/issues/670) 跟踪。

### 7.58 渠道周报 v2 独立发布存储（Issue #684）

MANUAL-192／TEST-203 使用 [0170 发布夹具](../../backend/database/fixtures/0170_management_channel_week_v2_release.sql)核对正常 v1 快照、独立 v2 baseline、继任快照、blocked 回执及原请求精确重放。
新版存储仅供数据库的信任角色使用。时区配置 revision 变化后，原快照可保留，后续比较生成 blocked 回执。

[0169 升级夹具](../../backend/database/fixtures/shared/management_channel_week_v2_release_upgrade_seed.sql)先用正常入口保存 v1 快照，再按 [升级断言](../../backend/database/fixtures/shared/management_channel_week_v2_release_upgrade_assert.sql)验证旧计算、详情与回执。
[组织清除夹具](../../backend/database/fixtures/0109_organization_purge_finalizer.sql)核对新版归档和共享请求登记被移除，最小完成记录与其他组织数据保留。完整 runner 重验 checksum，fresh 与独立恢复均执行结构检查和夹具。

### 7.59 兴趣分布周报 v2 独立发布存储（Issue #686）

MANUAL-193／TEST-204 使用 [0171 发布夹具](../../backend/database/fixtures/0171_management_interest_week_v2_release.sql)验证正常 v1 和独立 v2，继任快照对齐两周五档共十格。合成来源水位下降或共享格的隐私状态变化时，留下 blocked 回执，原批准记录保留。
[0170 升级夹具](../../backend/database/fixtures/shared/management_interest_week_v2_release_upgrade_seed.sql)先正常发布 v1，再按 [升级断言](../../backend/database/fixtures/shared/management_interest_week_v2_release_upgrade_assert.sql)核对旧详情和精确回执。
[组织清除夹具](../../backend/database/fixtures/0109_organization_purge_finalizer.sql)同时核对渠道和兴趣 v2 两个归档的删除、共享请求登记移除及最小完成记录。

### 7.60 原区域周报 v2 独立发布存储（Issue #688）

MANUAL-194／TEST-205 使用 [0172 发布夹具](../../backend/database/fixtures/0172_management_original_region_week_v2_release.sql)核对获准的原区域 v2 快照及其确切来源树。空项目返回 blocked，保留原请求回执。
[0171 升级夹具](../../backend/database/fixtures/shared/management_original_region_week_v2_release_upgrade_seed.sql)先用已发布的合成区域树生成普通 v1 报告，再用 [升级断言](../../backend/database/fixtures/shared/management_original_region_week_v2_release_upgrade_assert.sql)核对旧快照详情与原回执。
[组织清除夹具](../../backend/database/fixtures/0109_organization_purge_finalizer.sql)同时检查渠道、兴趣和原区域新版归档及请求登记，并核对既有的最小完成记录。

### 7.61 当前城市周报 v2 独立发布存储（Issue #690）

MANUAL-195／TEST-206 使用 [0173 发布夹具](../../backend/database/fixtures/0173_management_current_city_week_v2_release.sql)核对正常选树后的 v2 首次发布、继任、回执重放及旧 v1 快照。
[0172 升级夹具](../../backend/database/fixtures/shared/management_current_city_week_v2_release_upgrade_seed.sql)用历史 schema 发布普通 v1 报告，再用 [升级断言](../../backend/database/fixtures/shared/management_current_city_week_v2_release_upgrade_assert.sql)核对详情和原回执。
[组织清除夹具](../../backend/database/fixtures/0109_organization_purge_finalizer.sql)覆盖新版快照及共享请求登记移除，最小完成记录保留。

### 7.62 后续联系同意占比周报 v2 独立发布存储（Issue #692）

MANUAL-196／TEST-207 使用 [0174 发布夹具](../../backend/database/fixtures/0174_management_consent_week_v2_release.sql)核对 opt-in 未开启时的回执、开启后的 baseline 和继任，以及早先 blocked 请求与已批准请求的精确重放。
[0173 升级夹具](../../backend/database/fixtures/shared/management_consent_week_v2_release_upgrade_seed.sql)保存普通 v1 快照，再用 [升级断言](../../backend/database/fixtures/shared/management_consent_week_v2_release_upgrade_assert.sql)核对旧详情和原回执。
[组织清除夹具](../../backend/database/fixtures/0109_organization_purge_finalizer.sql)核对五类新版归档与共享请求登记清除，同时保留最小完成记录。

### 7.63 个人计划跨午夜跳时（Issue #694）

MANUAL-197／TEST-208 使用 [0175 回归夹具](../../backend/database/fixtures/0175_personal_action_plan_midnight_gap.sql)。以 `America/Toronto` 周一起始，1919-03-31 当地时钟从周日 23:29:59 跳到周一 00:30。参考时刻 04:45Z 仍属上一周期，05:00Z 起进入下一周期。真实 0174 中参考时刻的周期为 null，普通保存报 23502。0175 保留 PostgreSQL 缺失午夜的解释规则，并用上一周期覆盖该间隔。 [IANA Toronto 规则](https://data.iana.org/time-zones/tzdb/northamerica)

正式 runner 在 [0174 历史升级夹具](../../backend/database/fixtures/shared/personal_plan_midnight_gap_upgrade_seed.sql)中建立已有计划，应用 0175 后按 [升级断言](../../backend/database/fixtures/shared/personal_plan_midnight_gap_upgrade_assert.sql)检查旧行、生效时间和重放，并校验 checksum。fresh 与独立恢复重复回归。

### 7.64 报告时区变更跨午夜跳时（Issue #696）

MANUAL-198／TEST-209 使用 [0176 回归夹具](../../backend/database/fixtures/0176_project_reporting_time_zone_midnight_gap.sql)验证旧时区为 `America/Toronto` 时，在 `1919-03-31T04:45Z` 提交的新时区请求于 `05:00Z` 生效，比旧行为提前一周。恰在 `05:00Z` 提交仍排到下一周，已有重复午夜安排沿用原规则。 [ADR-0102](../adr/0102-project-reporting-time-zone-changes-use-the-old-zone-boundary.md)

[0175 升级夹具](../../backend/database/fixtures/shared/reporting_time_zone_gap_upgrade_seed.sql)先登记旧时区和旧版排到下一周的变更。应用 0176 后，[升级断言](../../backend/database/fixtures/shared/reporting_time_zone_gap_upgrade_assert.sql)核对旧记录、原回执和 checksum 重放。fresh 和独立恢复重复正常变更回归。

### 7.65 个人计划与提醒文档统一使用 UTC（Issue #698）

MANUAL-199／TEST-210 使用 [0177 回归夹具](../../backend/database/fixtures/0177_personal_action_plan_document_utc.sql)。真实 0176 中，1919 年的计划和提醒在 `Asia/Kathmandu` 连接中返回 `+05:41:16` 偏移，现有 Node 时间解析器拒绝。0177 核对 UTC 与 Kathmandu 连接中的文档和精确重放，调用后的连接时区保留。

[0176 升级夹具](../../backend/database/fixtures/shared/personal_plan_document_utc_upgrade_seed.sql)保存已有计划、提醒及 UTC 文档。[升级断言](../../backend/database/fixtures/shared/personal_plan_document_utc_upgrade_assert.sql)核对原行、微秒、文档与重放，并在 checksum 重跑后重复核验。fresh 和独立恢复也运行正式回归。

### 7.66 整数题发布范围（Issue #700）

MANUAL-200／TEST-211 使用 [0178 回归夹具](../../backend/database/fixtures/0178_questionnaire_integer_publication_range.sql)。真实 0177 接受 `0.2` 到 `0.8` 的必填整数题，随后普通答卷拒绝两个相邻整数和范围内的小数。0178 在首次发布时返回 `22023`，原现行版本及草稿保留。修正同一草稿后可再次发布。范围内有负整数的整数题，以及同范围的小数题继续可发布、可答。

[0177 升级夹具](../../backend/database/fixtures/shared/questionnaire_integer_range_upgrade_seed.sql)保存旧发布、回执及待发布草稿。[升级断言](../../backend/database/fixtures/shared/questionnaire_integer_range_upgrade_assert.sql)核对存量、精确重放和新规则，以及 checksum 重跑。fresh 和独立恢复均运行正式回归。

### 7.67 问卷发布说明（Issue #701）

MANUAL-201／TEST-212 使用 [0179 回归夹具](../../backend/database/fixtures/0179_questionnaire_publication_note_required.sql)。真实 0178 接受缺少说明的发布并设为现行版本。0179 在创建新版本前返回 `22023`，补上说明可用原请求键重试。

[0178 升级夹具](../../backend/database/fixtures/shared/questionnaire_publication_note_upgrade_seed.sql)保存旧空说明版本和原回执。[升级断言](../../backend/database/fixtures/shared/questionnaire_publication_note_upgrade_assert.sql)核对其读取、重放及新拒绝行为，checksum 重跑后再次核对。fresh 和独立恢复均运行正式回归。

### 7.68 报告时区状态的微秒精度（Issue #704）

MANUAL-202／TEST-213 使用 [0180 回归夹具](../../backend/database/fixtures/0180_project_reporting_time_zone_read_precision.sql)。首次配置在 `.123456Z` 生效，`.123455Z` 读取仍待生效。0179 把两个参考时间都显示为 `.123Z`。0180 保留精确时间，并沿用整毫秒的三位输出。

[0179 升级夹具](../../backend/database/fixtures/shared/reporting_zone_read_precision_upgrade_seed.sql)保存旧时区配置及回执。[升级断言](../../backend/database/fixtures/shared/reporting_zone_read_precision_upgrade_assert.sql)核对原写入回执、精确状态及 checksum 重放。fresh 和独立恢复均运行正式回归。

### 7.69 问卷题目 ID 首尾空格（Issue #706）

MANUAL-203／TEST-214 使用 [0181 回归夹具](../../backend/database/fixtures/0181_questionnaire_publication_question_ids.sql)。真实 0180 发布 `" follow-up "` 后，按发布 ID 提交正常答案返回 `unknown_question:follow-up`。0181 在首次发布时拒绝这种 ID，改为 `"follow up"` 后可用原请求键发布并提交答案。

[0180 升级夹具](../../backend/database/fixtures/shared/questionnaire_publication_question_ids_upgrade_seed.sql)保存带原始 ID 的旧版和回执。[升级断言](../../backend/database/fixtures/shared/questionnaire_publication_question_ids_upgrade_assert.sql)核对旧定义、精确重放及新拒绝行为。fresh、checksum 和独立恢复按正式 runner 验证。

### 7.70 新版报告计算的截止点精度（Issue #708）

MANUAL-204／TEST-215 使用 [0182 回归夹具](../../backend/database/fixtures/0182_management_report_week_v2_cutoff_precision.sql)。真实 0181 把同一毫秒内相隔一微秒的两个计算截止点写成同一值，直接比较两份新版渠道报告会失败。0182 保留所传入的精确截止点，整毫秒仍输出三位小数，两个完成周和报告格保持原值。

[0181 升级夹具](../../backend/database/fixtures/shared/management_report_week_v2_cutoff_upgrade_seed.sql)用正常发布入口保存旧渠道报告快照及回执。[升级断言](../../backend/database/fixtures/shared/management_report_week_v2_cutoff_upgrade_assert.sql)核对原快照、精确重放和新版计算，checksum 重跑后再次核对。fresh 和独立恢复均运行正式回归。

### 7.71 已回答答案必须带真实值（Issue #710）

MANUAL-205／TEST-216 使用 [0183 回归夹具](../../backend/database/fixtures/0183_questionnaire_answer_value_required.sql)。真实 0182 中，正常发布布尔题后，缺少 `value` 的已回答答案漏过复验并在提交时触发 `contact_answers_typed_shape_valid`；显式 null 则返回既有类型化拒绝。0183 在共享验证器中拒绝缺值，不改八题型的值、状态、显示规则或错误码。fixture 同时验证完整／不完整答案、提交、修订、v2／v3 草稿、false 和 0。

[0182 升级夹具](../../backend/database/fixtures/shared/questionnaire_answer_value_upgrade_seed.sql)用正常入口保存旧发布回执、false 接触和已接受的缺值草稿。[升级断言](../../backend/database/fixtures/shared/questionnaire_answer_value_upgrade_assert.sql)在迁移及 checksum 重跑后核对业务行不变、旧发布与命令回执原样重放、新缺值请求不写入。v2 的旧请求只有在原命令字段、base revision 和 change feed 载荷完全匹配时才提前进入原草稿入口重放，原 envelope 检查不跳过，变更载荷或借用其他命令合同不能借此绕过复验。只改变两个函数的实现，默认参数表达式只忽略 PostgreSQL 重新解析带来的源码位置差异，其他属性及权限逐项核对。完整 runner 另验证空库重建及独立容器恢复；升级历史还需独立 dump／restore 后运行上述断言。

### 7.72 答案必须带合法状态（Issue #712）

MANUAL-206／TEST-217 使用 [0184 回归夹具](../../backend/database/fixtures/0184_questionnaire_answer_state_required.sql)。真实 0183 在可选布尔题上会漏过缺失或 JSON null 的 `state`，正常提交随后触发 `answer_state` 非空约束。0184 仅在共享验证器中补上 SQL NULL 检查，沿用 `invalid_answer_state:<questionId>`；五种合法状态、可选未回答、完整／草稿验证和既有重放合同不变。

[0183 升级夹具](../../backend/database/fixtures/shared/questionnaire_answer_state_upgrade_seed.sql)通过正常入口保存问卷发布、false 接触、缺状态 v2 草稿和 null 状态 v3 草稿及其回执。[升级断言](../../backend/database/fixtures/shared/questionnaire_answer_state_upgrade_assert.sql)验证迁移及 checksum 重跑后旧业务行和回执不变、新请求拒绝无写入。完整 runner 验证空库、权限、并发和独立恢复；升级历史还需独立 dump／restore 后核对旧回执和拒绝路径。

### 7.73 问卷首次发布的预期 revision（Issue #714）

MANUAL-207／TEST-218 使用 [0185 回归夹具](../../backend/database/fixtures/0185_questionnaire_publication_expected_revision.sql)。首次发布缺失 revision 返回 `22023`，使用旧 revision 返回 `40001`。两次拒绝均保留草稿和现行版本。使用当前 revision 可用同一请求键发布。

[0184 升级夹具](../../backend/database/fixtures/shared/questionnaire_publication_expected_revision_upgrade_seed.sql)用正常入口建立旧发布和待发布草稿。[升级断言](../../backend/database/fixtures/shared/questionnaire_publication_expected_revision_upgrade_assert.sql)在 0185 迁移和 checksum 重跑后核对旧业务行、发布读取及回执重放。空库与独立恢复均运行正式回归。

### 11.1 先区分项目失败与平台故障

项目失败通常发生在 checkout 之后。日志会显示仓库命令、测试断言、编译器或数据库返回的具体错误。

平台故障通常发生在仓库命令运行之前，或同时影响多个无关 job。常见信号包括：

- job 停在 `Set up job`；
- action 下载信息无法解析；
- GitHub API 返回 `Service Unavailable`；
- hosted runner 无法分配或意外离线；
- [GitHub Status](https://www.githubstatus.com/) 正在报告 Actions 事故。

单次 `5xx` 不能单独证明 GitHub 发生故障。先比较失败阶段、第一条稳定错误、其他 job 和官方状态页。平台故障不应通过修改产品代码来“修复”。

### 11.2 GitHub Actions 基础设施故障的重试策略

按以下顺序处理：

1. 保存 workflow run、失败 job、第一条稳定错误和官方事故链接。
2. 手动重试一次，以排除短暂抖动。
3. 若连续两次出现同类基础设施错误，停止重试。
4. 等待 GitHub Status 将 Actions 标为 `Operational`。
5. 状态恢复后再等待 15 至 30 分钟，让积压任务和缓存逐步恢复。
6. 先重跑一条有代表性的 workflow run。该次通过后，再处理其余失败项。

自动重试只用于可重复执行的 build、静态检查和无副作用测试。它必须使用递增等待时间和明确的最大次数。部署、migration、发信、支付或删除操作不得仅靠 workflow 重试；这些操作必须先有幂等保护和恢复步骤。

自建 runner 可以分担 hosted runner 容量或镜像问题，但不能消除所有 GitHub 依赖。Actions 控制面、action 下载和 GitHub API 故障仍可能阻断自建 runner。不要因为一次官方事故就引入长期的自建 runner 运维负担。

本项目曾遇到 [GitHub Actions 官方事故 qcvjkzcs7j74](https://www.githubstatus.com/incidents/qcvjkzcs7j74)。多次 workflow run 最终取得真实通过结果，但只有实际完成的成功 run 才能记为 CI 通过。事故后的成功不能反向证明先前失败来自项目代码。

### 11.3 并发检查是否真的观察到了指定锁等待

“没有观察到等待”不一定是产品锁错误。先检查 holder 是否用固定 sleep 决定 COMMIT，以及探针是否只寻找全库任意 waiter。保存指定 application_name、physical PID、精确 key、blocking PID 与提交／启动顺序；正确业务结果不能代替实际等待证据。

Issue #405 在加入链接脚本的 create replay、owner transfer、membership close 三处串行延迟 waiter 启动3秒。旧 holder 两秒后先提交；迟到请求正确重放或 forbidden，但检查脚本三处 RED。并行诊断出现跨轮任意 waiter 误认，已弃用该 GREEN，只采用隔离串行证据。

新版复用已有 FIFO 控制：holder 保持事务，controller 观察指定 waiter 在精确 request key 或对应 app-user 的 transactionid 上等待，再 COMMIT。holder／waiter 与 blocker 必须匹配；轮询间隔不是释放 deadline。失败时先关闭 FIFO，再终止并回收本次客户端，最后清理本轮唯一 application_name 对应的残余数据库会话。

`PSQL_COMMAND` wrapper 必须 `exec` 实际客户端；需要创建子进程时，必须在 TERM trap 中终止并 `wait` 回收实际客户端及子进程后退出，退出后不得再启动客户端或连接。远端 transport 与任意非协作 fork 不受支持；仅 `exec docker exec` 不保证远端客户端终止，它的 Bash 3 baseline 只能证明功能与兼容。本脚本不递归杀死 wrapper 的后代。在 PostgreSQL 作为容器 PID 1 的环境，杀子进程后立即杀其父可能让 postmaster 收养异常退出的孤儿，引发数据库恢复；本地强制失败曾观察到这一问题，不能把“拥有的 PID 已消失”单独记为清理通过。

强制 timeout 与 SQL error 清理验证还应确认：本轮客户端／会话／FIFO 已清空，postmaster PID 和启动时间未变，测试窗口日志没有 recovery，无关会话未中断。Linux 进程回收探针和合成数据库验证不证明生产故障发生率。

Issue #408 将[报表替换并发脚本](../../tool/verify_management_report_snapshot_replacements_concurrency.sh)的同源递归清理改为相同客户端契约：EOF、全部 TERM／CONT、全部 wait。它保留已有精确锁协议、三组 job wait／reset 和全部业务断言；原生 baseline 与独立强制失败验证分别留证，不借用加入链接的延迟测试结论，也不改变其他并发脚本。

Issue #410 的完整运行发现另一类误报：0092 预览前后使用八项全库计数，其他 runtime 测试合法提交 owner 后，断言报“preview wrote facts”。新版前后读取同一个 live fixture 计数视图，覆盖本例用户／身份／空间／成员、关联生成的 owner UUID，以及 claim／tombstone／audit；不把无关组织计入，也不写死基准数字。受控回归在指定 fixture PID、精确锁 key 与 blocker 匹配后提交无关组织：旧全库断言 RED，新作用域 GREEN；原 receipt、错误、replay、ACL 和四个申请隔离用例保留。这是测试隔离证据，不是生产预览写入或真实身份的证据。

从仓库根目录运行：

```bash
bash -n tool/verify_organization_shareable_join_link_concurrency.sh
./tool/run_postgres_tests_in_docker.sh
```

三处受控 delayed-launch 回归与 forced-waiter-failure cleanup 是本地测试调度证据。完整 Docker 和精确 head CI 另保留 checksum、业务断言及独立 restore；不改 product writer、migration、fixture 或权限，不证明生产身份、部署或真实故障发生率。

组织到期（0105）、组织终结（0109）和当前城市报告替代（6CB）的持锁会话也通过 FIFO 接收提交指令。控制脚本先核对同一数据库中指定会话的阻塞关系。0105 与 0109 的跨截止用例还检查 PostgreSQL 记录的锁等待开始时间早于原截止，再观察数据库时钟到期后放行。0109 继续在各自的克隆库内执行八场竞争，随后验证外层回滚与重试。

### 11.4 独立恢复后的 fixture 明显变慢

先区分 `pg_restore` 命令和恢复后的 check／fixture。日志中 `restore fixture` 的开始标记到下一标记可以帮助定位慢例，不能把整个恢复验证阶段都算作 `pg_restore` 耗时。查看 main 的 CI 时指定 workflow，避免把 keepalive 等其他任务当作验证结果：

```bash
gh run list --workflow CI --branch main --limit 5
```

并发及 integration 阶段会合法提交 synthetic 行，恢复库包含这些事实。不能删掉这些行或缩小断言范围来提速。全库 JSONB 快照若在每张表后拼接一次，就会反复复制已经增长的对象；测试 helper 改为收集每表 SELECT，最后用一次 `jsonb_object_agg` 生成快照。

七个未筛选的 fixture 共用 [database_state.sql](../../backend/database/fixtures/shared/database_state.sql)。八个有独立表范围或字段投影的 fixture 保留本地实现，包括普通表与分区父表的区别、原有排除项及账号 status 投影。[0000 回归](../../backend/database/fixtures/0000_database_state.sql)将新快照与旧算法逐值比较，并检查重复行、NULL、排序、空表、带引号的表名、分区及 READ ONLY 调用。helper 只创建在 `pg_temp`，随 fixture 事务回滚。

性能对照使用同一 synthetic dump、PostgreSQL 版本和完整业务 fixture，先重复原实现，再只替换快照实现。保存每次退出码、断言结果和耗时；只运行一次或同时删数据，不能说明提速来自哪项修改。统计信息或缓存也应单独对照，不能仅凭一般建议认定为原因。全量 Docker、精确 PR head CI、合并树核对及 main CI 仍分别留证，CI 总预算和 SQL／锁限时保持原值。

完整入口将历史升级与空库验证放在各自的 PostgreSQL 容器中，两条流程可以同时运行。适配器先在独立容器安装并构建依赖，再共享空库容器的回环网络执行对账。并发脚本仍按文件名依次执行，将已提交的合成行一起备份。独立恢复先准备角色，再还原该备份并重跑检查和夹具。每个 SQL 文件使用自己的 psql 会话。

比较 CI 日志时，按 `check`、`fixture`、`concurrency`、`restore check` 和 `restore fixture` 核对文件名及顺序。任一流程失败或收到中断时，入口停止仍在运行的流程，并按本轮 Docker 标签回收容器及工作卷。通过 `KEEP_POSTGRES_TEST_CONTAINER=1` 保留失败现场时，只保留该轮的数据库容器。

## 12. 提交前复制清单

Flutter、Backend 和 PostgreSQL 都发生变化时，从仓库根目录依次执行：

```bash
flutter pub get
npm --prefix backend/server ci

dart format --output=none --set-exit-if-changed \
  lib test integration_test test_driver tool
dart analyze
flutter test --no-pub

npm --prefix backend/server run check
npm --prefix backend/server test

./tool/run_postgres_tests_in_docker.sh

dart run tool/check_production_boundary.dart
dart run tool/check_markdown_links.dart
```

文档只报告实际执行的结果。未运行的平台 build、真实设备流程或外部服务探针应标为未验证。

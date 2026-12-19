# 账号恢复期满后的数据归属

这是 [#9](https://github.com/XavierOwen/tongxingzhe-app/issues/9) 下 `ORG-005` 的工作清单。下方首批引用样本记录 main `911f93b` 时的依赖，后续实现以本节和对应工单为准。见[开发路线](../ROADMAP.md)。

现行迁移已提供 0227 期满协调器、0229 组织作者引用清单和 0230 组织跟进引用清单。本文其余演练使用合成数据和回滚事务，验证可行的表示、归属条件及边界。作者替代键和完整账号行终结尚未作为持久迁移交付。

## 0227 覆盖到哪里

| 场景 | 私有数据库处理范围 | 尚未覆盖 |
| --- | --- | --- |
| 个人记录与空间 | [0219–0224](../adr/0218-due-personal-targets.md) 处理计划、提醒、草稿、普通接触、可归属的同步副本、问卷、普通对象、项目及空间 | 未证明归属的回执、合并历史、导入导出、双对象预览、分配结束审计及调度。未支持的空间依赖会阻止清除 |
| 组织治理 | [0225](../adr/0219-unlink-due-account-governance-claims.md) 解除九类请求中的本人引用。[0226](../adr/0220-end-due-account-memberships.md) 同时结束开放的成员、所有权和报告授权 | 未来生效或预设未来终点的区间、历史成员与业务作者的身份关联 |
| 两项一起处理 | [0227](../adr/0221-coordinate-account-expiry.md) 先统一锁定请求，重用两份完成凭据。组织贡献副本继续保留 | 账号仍为待删除，外部身份仍在。不能据此关闭 `ORG-005` 或证明设备、外部服务与备份已完成清除 |

## 已确定的行为

- [0133](../../backend/database/migrations/0133_account_deletion_recovery_core.sql) 处理申请和恢复。以数据库锁后时间为准，恢复期为连续 720 小时，到截止点即不可恢复。恢复期保留原关系，恢复不会复活已失效的权限。旧申请不能改变新周期。见 [ADR-0194](../adr/0194-account-deletion-recovery-is-cycle-bound-and-preserves-relationships.md)。
- [0135](../../backend/database/migrations/0135_account_history_contribution_unlink.sql) 只解除[历史贡献预览和确认](../../backend/database/migrations/0134_personal_history_contribution.sql)的 `actor_app_user_id`、`source_contact_id`。其完成记录只证明这一步成功。个人原记录尚在，组织核心副本仍由组织清除流程管理。见 [ADR-0196](../adr/0196-due-accounts-unlink-historical-contribution-sources.md)。
- 账号终结时，个人空间及个人资料要清除，组织拥有的接触和共享跟进事实要保留，作者显示为不可反查的“已删除成员”。[账号删除](../adr/0037-delete-accounts-without-erasing-organization-owned-history.md)与[组织终结清除](../adr/0192-organization-purge-finalizer-atomic-scope-and-completion.md)的保留范围不同。

0227 的组织报告回归在合成组织项目中调用 0166/0167 的实际构建函数。测试覆盖三位作者、每人多次接触，并在账号期满处理前后比较渠道与兴趣等级报告；组织接触事实及报告值保持一致。把三位作者统一映射成同一个“已删除成员”统计键会触发贡献者门槛抑制。此证据确认现有作者键对统计的影响，不决定期满账号的匿名标识实现或统计口径。

## 首批引用样本

下表用 `app_data` 下的表名。先按事实所属空间判定归属。仅凭一列作者 ID 无法判断一行是否应删除。

| 入口 | 引用路径 | 终结前要解决的问题 |
| --- | --- | --- |
| [身份与个人空间 0002](../../backend/database/migrations/0002_identity_context.sql) | `external_identities.app_user_id`、`workspaces.personal_owner_app_user_id` 均限制直接删除用户 | 查清个人空间及项目下的记录。区分数据库内映射、外部认证商账号和设备缓存，三者分别验收 |
| [接触与修订 0003](../../backend/database/migrations/0003_contact_sync.sql) | `contacts.workspace_id` 确定空间；`contacts.app_user_id` 与 `contact_revisions.revised_by_app_user_id` 均非空并引用用户 | 组织事实要保留，个人事实要清除。须决定如何处理原作者和历次修订者，不能只改显示名称或直接置空 |
| [跟进分配 0016](../../backend/database/migrations/0016_promotion_target_directory.sql) 与[关系修订 0018](../../backend/database/migrations/0018_promotion_target_relationship_audit.sql) | `promotion_target_assignments` 的 `app_user_id` 与 `assigned_by_app_user_id` 可能不同。另有 `promotion_target_relationship_revisions.changed_by_app_user_id` | 分开处理跟进者、分配者和修改者。不能因分配者注销而误撤其他人的有效分配 |
| [组织与项目成员 0030](../../backend/database/migrations/0030_management_report_authorization.sql) 与[所有权 0084](../../backend/database/migrations/0084_organization_creation.sql) | `organization_memberships.app_user_id` 指向用户。项目成员与所有权通过 `organization_membership_id` 间接关联 | 按 [ADR-0175](../adr/0175-organization-creation-is-atomic-with-first-active-owner.md) 在同一治理事务、同一时刻结束该用户有效的所有权和成员关系，保留其他有效所有者。还须追踪项目能力与历史引用 |
| [个人计划 0021](../../backend/database/migrations/0021_personal_action_plans.sql)（主表与版本表） | 主表分别引用账号、workspace、project；版本表仅经 `plan_id` 回指主表 | 主表 FK 均为 `ON DELETE RESTRICT`，版本 FK 阻止删主表，版本 UPDATE/DELETE 触发器拒绝。0109 对命中组织 workspace/project 的计划作 cross-root 检查；[ADR-0191](../adr/0191-organization-purge-uses-exact-row-transaction-authorizations.md) 明确个人 plan guard 关闭。字段组合一致性由授权函数检查，单列 FK 不保证 |
| [个人提醒 0022](../../backend/database/migrations/0022_personal_action_reminders.sql)（主表与版本表） | 主表分别引用账号、workspace、project；版本表仅经 `reminder_id` 回指主表 | 主表 FK 均为 `ON DELETE RESTRICT`，版本 FK 阻止删主表，版本 UPDATE/DELETE 触发器拒绝。0109 对命中组织 workspace/project 的提醒作 cross-root 检查；[ADR-0191](../adr/0191-organization-purge-uses-exact-row-transaction-authorizations.md) 明确个人 reminder guard 关闭。字段组合一致性由授权函数检查，单列 FK 不保证 |

草稿与尝试需分别追踪。[0005](../../backend/database/migrations/0005_regions_and_private_draft_sync.sql) 使已删除的草稿仍保留正文，[0014](../../backend/database/migrations/0014_questionnaire_draft_upgrades.sql) 还用同一账号的复合外键关联升级来源。[0008](../../backend/database/migrations/0008_contact_attempts.sql) 的尝试可以通过 `linked_contact_id` 引用已提交接触。清除草稿时不能沿 `sourceAttemptId` 把尝试或接触一并删除。

## 同步、回执和分析副本

这四张表都始于 [0003 的第 132–203 行](../../backend/database/migrations/0003_contact_sync.sql)。[0109 组织终结清除](../../backend/database/migrations/0109_organization_purge_finalizer.sql)第 206、504、549、552、605 行给出了可复用的归属核对线索。账号注销时应保留组织事实，不能照搬组织清除的删除范围。

| 表 | 身份与空间依据 | 要保留的判断边界 |
| --- | --- | --- |
| `change_feed` | 直接引用 `app_user_id`、`workspace_id`、`project_id` | [0005](../../backend/database/migrations/0005_regions_and_private_draft_sync.sql) 增加 `change_payload`，[0011](../../backend/database/migrations/0011_questionnaire_execution.sql) 第 617–623 行会写入问卷答案。清点时要覆盖事件正文 |
| `processed_commands` | 有 `app_user_id` 和 `device_id`，没有空间列。成功回执可用 `server_cursor` 关联事件 | 无游标时另查同一账号和命令的审计或冲突记录。缺少证据时列为待定，不能根据 `aggregate_id` 猜空间 |
| `contact_audit_events` | 直接引用账号，可用 `contact_id` 回查接触所属空间 | `contact_id` 是文本，表本身不保证关联成立。审计仍含命令、时间和账号关联，须在失去来源前核对 |
| `warehouse_outbox` | 通过项目和接触间接关联空间，无直接账号列 | [0009](../../backend/database/migrations/0009_contact_revisions.sql) 增加修订号。[0011](../../backend/database/migrations/0011_questionnaire_execution.sql) 移除答案，[0039](../../backend/database/migrations/0039_contact_location_provenance.sql) 清理地点字段。仍须核对关联标识和已发出的副本 |

组织报告另按 [ADR-0151](../adr/0151-management-report-retention-follows-organization-lifecycle.md) 保留。快照、发布、审计中的自然人归属都要纳入清单。

## 需由负责人决定

1. 组织接触的贡献者分组方式已由 [ADR-0222](../adr/0222-organization-scoped-random-author-identifiers-after-account-deletion.md) 确定。已演练分别保留作者、修订者和组织内分组，跨作者真实命令链、持续治理关系、共享跟进和审计的持久表示仍需确定。
2. 个人空间中各类导入导出、预览和调度回执应在何时清除，哪些审计必须保留。既有不可变约束未提供清除例外时，不得跳过约束。
3. 对每条写入路径明确当前删除周期、截止点、旧周期拒绝、回滚与重放的预期。区分数据库可证明的结果和外部认证、缓存、备份或部署仍需提供的证据。

## 期满后仍有多少组织历史引用

[0229](../../backend/database/migrations/0229_due_organization_author_scope.sql) 的私有函数 `app_private.due_organization_author_scope_v1(账号 UUID, 删除请求 UUID)` 先锁定账号并核对当前周期与截止时间，再按接触所属的组织空间返回计数。每个有记录的组织一行。没有结果只说明这两类引用为空。

- `authored_contacts` 按接触计数。一条接触有多次修订也只算一次。
- `edited_revisions` 按修订计数。本人修订他人的接触也计入，只有修订的组织同样返回。

两项在同一条查询中读取，保留历史项目和成员离开后的引用。函数不分配随机键，不写回原表，不向 runtime 授权。账号行锁持续到事务结束，不能把这份计数当作后续写操作的完整清单。实际去关联前仍需按组织锁序核对具体事实，并处理报告与其他可反查身份的副本。

### 在隔离测试库复现 0227 升级

使用 `tool/postgres_migrate.sh` 和仅含 0001 至 0227 的临时 `MIGRATION_DIR` 建空库。用同一个库运行下列步骤。0228 只有回滚夹具，没有迁移。旧库模式会提交合成数据，完成后销毁测试库。

```bash
fixture=backend/database/fixtures/0229_due_organization_author_scope.sql
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -v seed_0227_scope=1 -f "$fixture"
MIGRATION_DIR="$PWD/backend/database/migrations" bash tool/postgres_migrate.sh
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -v check_0227_scope=1 -f "$fixture"
```

检查先比较升级前后的业务表，再验证到期前和旧请求均被拒绝。将合成周期移至截止点后连续查询两次，两个组织的接触数与修订数应分别为 (1, 3) 和 (0, 1)。

## 共享跟进仍保留的账号引用

[0230](../../backend/database/migrations/0230_due_organization_followup_scope.sql) 的私有函数 `app_private.due_organization_followup_scope_v1(账号 UUID, 删除请求 UUID)` 沿用 0229 的到期检查。每个组织只返回有记录的角色及对应行数。访问事件按事件记载的空间计入，其余按对象所属空间计入。不读取备注内容。

[0231 回滚夹具](../../backend/database/fixtures/0231_end_due_organization_followup_assignments.sql)验证期满时只结束该账号作为跟进者的开放组织分配，保留已结束分配及其他成员的开放分配，并检查重复更新无变化、后续失败会回滚。它是合成数据行为验证，不新增生产入口、迁移、授权或持久回执；账号期满调用方接入仍待后续单独实现。

| 来源 | 角色 | 计数依据 |
| --- | --- | --- |
| [0016](../../backend/database/migrations/0016_promotion_target_directory.sql) 对象与创建请求 | `target_creator`、`creation_request` | 分别统计创建者和请求发起人 |
| 0016 分配 | `open_assignee`、`ended_assignee`、`assigned_by` | 以 `ended_at` 区分尚未结束与历史受分配记录。分配人另计，包含两种状态 |
| 0016 访问事件 | `access_event` | 统计操作者的事件条数 |
| [0017](../../backend/database/migrations/0017_contact_target_links.sql) 和 [0018](../../backend/database/migrations/0018_promotion_target_relationship_audit.sql) 项目关系 | `relationship_establisher`、`relationship_updater`、`relationship_revision` | 分别统计建立人、当前投影的最后更新人、逐条历史修订者 |

同一人给自己分配一次，会同时计入受分配人和分配人。各行相加不能得出对象数或人数。0227 结束成员关系后，未结束的分配仍可能存在，不能凭此判断账号仍有访问权。此查询不结束分配，也不改写历史。

升级验证沿用上一节步骤，将基线切到 0229，夹具改为 `0230_due_organization_followup_scope.sql`，变量分别改为 `seed_0229_scope` 和 `check_0229_scope`。

## 同一事务内的期满演练

[0234](../../backend/database/fixtures/shared/account_expiry_rehearsal_0234.sql) 调用真实 0227，随后在测试事务中结束两个组织的本人受分配记录，替换 20 条组织接触的作者。已存在 0227 两份完成凭据时也执行后两步。本人曾分配给其他成员的记录保持不变。第一次调用和已有凭据两种情况下，重复调用都不再改变事实。

遇到保留原账号的接触修订冲突，整次调用回滚。最后一步完成后再注入异常，业务表及原有凭据也恢复到调用前状态。该实验关闭后，现有 0227 仍只处理其原有范围。临时表结构变更会持有数据库锁，因此这里的单事务结果不能证明并发写入已经得到处理。

## 成员结束后仍可关联账号的记录

[0236 跟进历史](followup-history-expiry-proof.md)核对关系冲突、处理人、阶段别名、机构关系及保留记录。组织 A 有八项本人角色引用，组织 B 有七项，另一名成员负责解决该组织的冲突。到期前后两组引用都保留。个人记录与跨空间错配单独检验。角色数不能当作人数。

[0237 五类周报发布凭据](0237-report-history.md)验证发布凭据仍可通过授权、项目成员、组织成员关联账号，且保留原有申请人。原发布者期满后请求被拒绝，仍有授权的成员可独立发布后续比较快照。组织独立到期时，两位发布者的记录均由组织清除处理。

## 冲突命令与组织清除

[0238 对照](../../backend/database/fixtures/shared/conflict_receipt_scope_0238.sql)对同一组织的两条冲突各执行一次原始清除和一次不完整换键后的清除。两组均调用原 0109，回滚后原样继续测试。第二组故意在换键后补入原账号回执，用来观察丢失关联的后果。0235 仍会拒绝对已有这类回执的账号直接换键。

| 合成回执 | 原作者保留 | 接触与冲突均已换键 |
| --- | --- | --- |
| 待处理及已解决冲突的两条原命令 | 清除两条 | 遗留两条 |
| 解决命令，带游标与审计 | 清除 | 清除 |
| 只有游标能定位的对照 | 清除 | 清除 |
| 只有审计能定位的对照 | 清除 | 清除 |
| 另一个账号的五条同号命令 | 完整保留 | 完整保留 |

[0010](../../backend/database/migrations/0010_contact_revision_conflicts.sql) 写入冲突结果时没有服务端游标。成功解决冲突会记录解决命令号。0109 通过冲突记录中的账号与命令号、变更游标或审计定位处理回执。命令号只在账号内唯一，不能去掉账号条件。重放已终结的清除请求也不会补删遗漏的回执。

## 仅含原始冲突回执时的联合换键

[0239 回滚实验](../../backend/database/fixtures/shared/joint_receipt_key_0239.sql)使用与 0238 相同的待处理、已解决两种冲突，各保留一条无游标的原始冲突回执。只接受账号、接触、命令、失败类型一致且没有独立审计的记录。关联解决命令、命令指向其他接触或存在审计时，实验拒绝整批更新。换键后两条原始回执的其余字段保持原样。同一账号的命令号仍须唯一。组织清除后，本组织的两条回执消失，另一账号的两条同号回执完整保留。

实验有三个仅在事务内成立的前提，均未作为迁移交付。

1. 0109 逐行授权删除要求每张表都有主键。模拟中用随机回执主键，另保留原账号与命令号唯一约束。还未验证大表改写、并发和旧客户端兼容性。
2. 回执通过组织、替代作者键、原命令号和接触关联到冲突。模拟的终结函数增加同样的定位条件，原有条件均保留。0109 先删冲突再删回执，因此仅将这条新外键的检查推迟到清除后、重放前，并在此处强制验证。
3. 退回保存点后再次核对原回执表字段、约束和终结函数。实验保留设备号、命令号和正文，不代表全库匿名化。真实成功解决命令通常还涉及游标或审计，需独立验证。

## 成功解决冲突时的历史记录

[0240](../../backend/database/fixtures/shared/resolved_history_0240.sql) 在独立的保存点内给已解决冲突补齐一条成功命令、一条同步事件和一条审计。先按账号、解决命令、接触、游标、空间、项目和修订核对三条记录。只将通过核对的冲突 ID 交给 0239 的回滚实验；离开保存点后，0239 仍拒绝未核对的解决回执。

- 缺少审计、修订不符、两个回执共用同一游标、游标所属账号或项目不符时整批拒绝。最后一步失败不留下部分换键。
- 三条记录均改用与接触相同的组织作者键。对照原行时只排除身份字段，保留原游标、事件及载荷、历史时间、设备号、命令号和处理结果。重试没有新的写入。
- 复用 0239 的临时清除条件，成功回执仍由原有游标路径定位。组织清除及终结重放后，另一账号的同号回执完整保留。临时外键在清除后立即检查。

本节直接构造合成冲突历史。后来 [0241–0256 的接触命令与回执试验](accepted-contact-history.md)复用真实提交、修订、作废与尝试入口。设备号、事件正文、外部认证和并发迁移仍未验收。

## 命令与回执证据的位置

成功回执的游标、审计或原始冲突记录，以及新终态回执的可信范围，分别见[接触历史归属](accepted-contact-history.md)。0252 表明旧终态回执的当前接触标识不足以证明原命令归属。

## 0227 之后的账号行与完成凭据

0246 分别运行仅有个人空间的账号和保留两个组织成员历史的账号。两个账号先通过真实 0227，个人空间均已清除，组织成员历史保留。见[账号行回滚夹具](../../backend/database/fixtures/0246_account_row_retirement.sql)。

- 只拥有个人空间的账号仍受外部身份映射外键限制。在合成测试中删除该映射后，账号行可删除。当前周期随外键级联清除。先前的删除申请、恢复请求及本次申请仅清空账号引用，原时间和请求号保留，审计与 0227 凭据也保留。
- 有组织历史的账号即使在同一事务里先删除身份映射，也会因成员历史外键被拒绝。回滚后映射和已有凭据保持原样。
- 账号行移除后，旧 0227 调用因找不到账号而拒绝，原完成凭据仍存在。将来若需要提供终结后重放，应先定义专用的终结凭据和归属校验。

外部认证商上的账号删除不在 SQL 映射实验内。带组织历史的账号仍需明确成员与发布凭据的去关联规则。

0247 延续同一合成账号的组织历史。保留有效所有权的另一位成员分别申请两次组织清除。第一个组织到期并清除后，第二个组织的历史仍会阻止删除账号行。两个组织分别通过 0109 清除后，可以移除该账号的合成身份映射和账号行。两份组织清除凭据、账号原期满凭据及另一成员的个人空间均保留。见[两组织回滚对照](../../backend/database/fixtures/shared/retire_after_organization_history_0247.sql)。

该对照以两个组织各自合法到期为前提，不使用组织清除代替成员账号删除。仍存续的组织需保留自身历史，并另行设计身份去关联。

## 个人空间清除留下的终态回执

0253 用真实作废入口产生旧回执。0227 返回个人期满完成后，旧回执仍带原账号外键。此时即使已在合成事务内移除外部身份映射，直接删除账号也会被这条外键拒绝，失败不留下部分清除。见[个人终态回执夹具](../../backend/database/fixtures/0253_personal_terminal_receipt_expiry.sql)。

给新回执记录 0249 的可信接触范围后，原 0222 因新外键拒绝并回滚。演练加入按原账号、空间、项目和接触核对的定位条件。新回执随个人接触清除，旧回执、未找到接触的拒绝回执及另一账号同号命令原样保留。全部变化随测试回滚。个人期满凭据的存在只证明它覆盖的清除完成，剩余引用还需独立核对。

## 账号行的直接外键阻碍

0254 在合成试验中从 PostgreSQL 目录核对 `RESTRICT` 和 `NO ACTION` 的直接账号外键。用它检查真实期满后的几个样本。纯个人账号只剩一条外部身份映射。已结束的两个组织成员行仍引用原账号。个人清除后旧终态回执仍提供一条直接引用。五类新版周报的发布记录仍分别引用原申请人。见[外键计数夹具](../../backend/database/fixtures/shared/direct_account_fk_counts_0254.sql)。

计数仅输出表、字段及行数，可帮助定位已声明的直接引用。间接成员链、正文中的标识、触发器行为和外部数据须另行核对。该诊断目前随合成夹具执行。

## 草稿清除核对恢复过的旧周期

0260 在已有 0220 夹具中先恢复原申请，再让新的删除周期到期。使用原 UUID 请求草稿清除时返回 `22023 account expiry cycle conflict`。当前周期、草稿、同步事件、回执和已有完成凭据均保持原样。接着用当前周期成功清除，重放返回原凭据。该断言在 PostgreSQL 16 的完整新库，以及先应用到 0219、写入历史草稿再应用 0220 的升级场景中均通过。见[草稿升级与期满夹具](../../backend/database/fixtures/0220_due_account_drafts.sql)。

## 个人零对象导出的审计阻止空间清除

0261 用真实个人导出函数生成一份零对象导出和它的最小审计。该审计没有指向账号的外键，0254 的直接外键计数也不列出它。0227 通过显式范围检查拒绝清除该空间，账号期满事务回滚，审计和业务行保持原样。同库中没有这份审计的个人空间可正常期满，重放返回原凭据。

测试覆盖 PostgreSQL 16 新库，以及先在 0226 运行导出与删除申请，再升级到 0227 的旧库。未来如为此类审计建立留存与去关联规则，需单独审定。见[零对象导出期满夹具](../../backend/database/fixtures/0261_personal_export_audit_expiry.sql)。

## 个人 CSV 导入零创建时仍保留历史依赖

0262 比较两种由实际入口写出的历史。一份导入只做预览后放弃，另一份导入确认时跳过全部行。两个空间均未创建对象，预览在账号期满前已失效。0227 对两者均拒绝清除，原预览、确认回执和审计保持原样。相邻的干净个人空间可独立清除并精确重放。

PostgreSQL 16 新库和带上述导入历史的 0226→0227 升级库均已验证。见[零创建导入期满夹具](../../backend/database/fixtures/0262_personal_csv_import_expiry.sql)。

## 自行退出后重新加入的两段成员历史

0263 使用实际邀请、接受和退出入口，在同一组织形成已结束和仍开放的两个成员期。夹具回拨合成区间与退出凭据的时间，使它们早于本次删除周期。0227 只结束当前成员期。前一成员期、退出审计和原所有者关系逐字段保留，退出请求凭据仅清除账号引用。个人空间已清除，组织保持有效，重放无写入。

实验覆盖 PostgreSQL 16 新库及实际写入两段成员期之后的 0226→0227 升级。已结束成员行仍直接引用原账号，完整账号行终结仍需处理该关系。见[重新加入后的期满夹具](../../backend/database/fixtures/0263_rejoined_member_account_expiry.sql)。

## 个人尝试单独清除及草稿依赖

[0266](../../backend/database/fixtures/0266_personal_attempt_only_expiry.sql)让一位账号只有未关联接触的尝试。另一位账号有一条接触，使用相同的业务键和命令号。0222 只清除到期账号的尝试、对应同步事件和回执。另一账号的接触、修订、同步事件和回执原样保留。

[0267](../../backend/database/fixtures/shared/prove_draft_attempt_dependency_0267.sql)用实际草稿入口引用一次尝试。先请求 0222 会因草稿依赖拒绝，数据无变化。0220 清除草稿后，尝试及其回执仍完整。随后 0222 清除尝试，两步重放均返回原凭据。两个场景在 PostgreSQL 16 新库和先写入历史的 0221→0222 升级库通过。

[0269](../../backend/database/fixtures/shared/coordinated_draft_attempt_expiry_0269.sql)把这段真实草稿和来源尝试一起交给 0227。调用前两条清除凭据都不存在。协调器按草稿、尝试、空间的次序完成清除，留下对应的三份凭据，重放无写入。PostgreSQL 16 新库与先写入草稿和尝试的 0226→0227 升级库均通过。

## 已结束成员关系解除账号引用的结构实验

[0272](../../backend/database/fixtures/0272_ended_membership_reference_rehearsal.sql)在真实 0227 完成后，先验证现有成员历史规则仍拒绝修改账号。随后只在回滚事务内对两个指定的合成已结束成员行演练解除直接账号引用，保持成员、项目成员、所有权、授权的原身份键及区间。

- 在没有报告凭据的样本里，原账号仅余外部身份映射这一直接限制外键。移除合成映射和账号行后，实际 0109 可清除一个独立到期的组织，另一组织的四类成员历史与原账号三份期满凭据逐字段保持原样，重放无写入。
- 在另一对照中，期满前先实际发布一份渠道周报。成员引用解除后，旧发布行仍引用原账号，0109 拒绝组织清除并报告发布来源不一致。整次拒绝保留原数据。恢复原成员表示后，同一组织的清除正常完成。

两种情形在 PostgreSQL 16 新库和已存成员历史的 0226→0227 升级库通过。持久成员身份表示、报告来源历史及并发锁序需要联合设计。

## 已结束成员与周报共同解除账号引用

[0273 联合实验](0237-report-history.md#已结束的成员与五类周报共用历史身份)用两位到期发布者、两个组织和三个项目验证组织内随机分组。只把发布账号置空，会让另一位有权发布者重放旧请求，0109 也仍然拒绝清除。回滚事务内分别模拟空值安全的请求归属判断和非空历史键核验后，原报告及成员区间保留，独立到期的组织可清除，另一组织不受影响。该验证限于周报 v2，配置、快照和审计中的身份仍须逐类核对。

[0274 访问审计实验](0237-report-history.md#旧快照的读取目录与导出审计)验证到期读者在两组织真实产生的详情、目录、渠道导出和位置异常目录，与两段成员历史共同换键。原报告、另一读者及跨组织缺失快照结果保留。新的访问继续验证当前授权。独立到期组织可以清除审计并保留另一组织的完整报告历史。旧快照的发布者、替换关系及配置作者仍有独立关联。

[0275 旧快照实验](0237-report-history.md#旧报告快照委托发布与更正关系)进一步验证共有快照、渠道委托发布、五类可信发布及更正关系的联合换键。真实读、目录、生命周期查询、原请求与后续发布、更正均有对照。独立组织终结可清除正确的历史，其他组织继续保留。配置身份、旧无可信授权发布及同账号跨角色清除须独立处理。

[0276 跨角色联合实验](0237-report-history.md#同一账号承担多个报告角色)将同一到期账号的旧报告、周历发布、访问审计、配置及成员历史在一个事务中按组织共同换键。共 76 行，一组织一键，两组织相互独立。原有报告、配置语义、后续发布及独立组织清除均有运行证据。旧时区配置仅记录项目和请求账号，不能证明历史成员授权，读取文档的原账号字段在候选表示下需调整。持久合同和无可信来源的旧数据边界仍待审定。

[0277 组织跟进联合实验](followup-history-expiry-proof.md#多角色共同解除账号引用)验证 37 个组织作者及操作者角色共 33 条历史行，与两段成员关系共同换键，并在同一操作内结束本人两个仍开放的分配。创建请求主键及变更号各保留当前账号与历史组织键的候选唯一性。发生跨对象归属错误时整批拒绝；关联正确时原 0109 能按实际范围清除一个组织，另一组织与个人空间原样保留。跟进端点已匿名化、旧请求是否长期保留及相关持久契约仍待审定。

[0279 已匿名化机构关系实验](followup-history-expiry-proof.md#已匿名化端点与关系脱敏操作者)区分最后业务修订者和既有关系的独立脱敏操作者。只有真实端点匿名化时间、事件、原组织成员及关系状态均匹配，才能在回滚事务内换键。两次匿名化同一关系时，后来操作者不能替代首先脱敏的更新者。8 种归属错误及末步失败全部回滚，原 0109 能独立终结一个组织，其他组织及个人操作历史保持。缺失或不唯一的事件以及组织保留权限仍待决定。

[0281 跨角色联合实验](cross-family-organization-identity-proof.md)在同一到期账号的两个组织中统一处理成员、接触作者及独立修订者、初始 feed、报告审计和组织跟进。一次事务共 204 个角色字段、200 条历史行共用两组织独立随机键。分别执行原候选会产生成员前提缺失和接触独立换键问题。联合事务保留实际报告保护结果（两个项目显示 10、一个项目抑制）、原报告及随后发布。发生八种来源错误或最后修改故障时整体恢复，组织独立终结还拒绝五种身份或 feed 归属错误。独立组织清除后另一组织和个人事实保留。缺少可信回执的接触历史和实际组织写入权限仍需独立确定。

[0284 连续两位成员期满扩展](cross-family-organization-identity-proof.md#连续两位成员期满)由实际所有者转移让 B 在 A 之后独立期满，B 联合处理另 117 个角色字段，保持两人各自在两组织的四个独立键，C 继续实际发布。两位账号行移除后，原候选范围检查接受了同组织不同历史作者的跟进投影错误。补齐原修订和目标创建身份核验后，四种同组织错键均整批拒绝。实际独立组织终结、其他组织历史、所有者转移凭据和重放通过。单事务合成时钟与真实并发的边界另行验收。

[0282 早期渠道发布实验](0237-report-history.md#缺少可信发布凭据的旧渠道报告)在真实 0030 旧库生成七次私有 v1 申请及五份快照，经 0084 建立预定的合成所有者关系并继续升级。A 的成员时点存在或根本无成员关系，两种 v1 记录均缺少可信发布凭据。原报告与请求仍在，现有可信查询及旧合同后续发布拒绝。独立周历 v2 可按正常授权建立新基线。0227 后原 0275 候选对两种单独剩余的历史均拒绝；两个组织各自通过原 0109 终结后，合成账号才可移除。旧报告留存、非成员来源身份及可信授权补证政策须另行审定。

## 个人对象操作凭据的到期闭包

[0278 个人凭据实验](personal-target-artifact-expiry-proof.md)在两个个人空间真实产生非零 CSV 导入、过时确认、放弃预览、资料导出、配对预览及分配结束。每个账号有 14 条私有凭据和审计。0113 自身的过期配对预览清理无法满足 0227 的个人空间清除检查。候选在真实期满事务的现有范围锁之后按原来源逐行清除凭据，错误归属、未到期预览和真实空间删除末步故障均导致整批回滚。随后 0227 清除到期账号的目标和空间，另一账号与其同号请求保持原状，重放无写入。逐次审计、跨账号汇总及随个人空间清除的长期取舍仍待审定。

[0280 终态合并实验](personal-merge-account-expiry-proof.md)用实际配对、激活、已知及未知来源写入和保留到期调度生成两账号各两个成功结束的代次与一个普通对象，另保留开放代次。结束时四份真实清单与原凭据一致，匿名化后四个当前清单摘要均改变。候选按成员、激活、未知载荷的原清除凭据、实际调度及绑定事实共同核对后，在既有期满事务中删除个人终态依赖。原 0227 继续清除剩余个人根。错误归属、缺失证据及开放代次整批拒绝，其他账号原请求和历史保持。开放代次、已确认拆分、失败或跳过单元及长期留存仍需各自决定。

[0283 混合拆分确认实验](personal-merge-account-expiry-proof.md#混合拆分确认后的账号期满)使用实际混合 v2 确认个人已知和未知事实、显式进入项目及原结束凭据。现行 0227 拒绝含确认依赖的个人期满。候选核对现存事实和真实确认的双向来源，按原外键处理回执、接触身份键及绑定事实，再由 0227 清除剩余业务。八种来源错误、两种真实后续修改所致的证明失效及最后一步故障均恢复全部历史。两个独立账号同号激活/确认重放、移除合成账号和结构回滚通过。后续编辑、撤回、已清理预览及其他确认合同下的长期留存待决。

## 下一轮待确认的边界

| 待定行为 | 可独立开展的数据库工作 | 已有证据 |
| --- | --- | --- |
| 仍存续组织的成员、发布凭据和共享跟进历史如何去关联 | 核对当前保留的身份列、外键和按组织清除的依赖。按角色给出合成样本及可验证的保留条件 | [0272 成员引用](../../backend/database/fixtures/0272_ended_membership_reference_rehearsal.sql)、[0237 发布历史](0237-report-history.md)、[组织跟进](followup-history-expiry-proof.md) |
| 无可信范围的旧终态回执、跨作者的命令历史 | 核对现有入口能生成的原回执和完整来源链。仅在明确归属时补回滚验证 | [0243、0249–0253、0270–0271](accepted-contact-history.md) |
| 导入、导出、预览和终态审计 | 用合成历史核对每类审计依赖及不可变约束，明确哪些结果仍需要保留规则 | [0261 导出](../../backend/database/fixtures/0261_personal_export_audit_expiry.sql)、[0262 导入](../../backend/database/fixtures/0262_personal_csv_import_expiry.sql)、[0278 非零凭据](personal-target-artifact-expiry-proof.md) |

上述任务使用现有私有数据库和合成数据。持久留存决策、生产迁移与外部身份删除各自需要独立验收。

# ADR-0221 统一锁定账号到期处理涉及的请求

- 已接受，2026-12-15
- [#803](https://github.com/XavierOwen/tongxingzhe-app/issues/803)，`ORG-005`、`ORG-068`、`TEST-227`、`MANUAL-216`
- 关联 [ADR-0196](0196-due-accounts-unlink-historical-contribution-sources.md)、[ADR-0217](0217-due-personal-workspace.md)、[ADR-0219](0219-unlink-due-account-governance-claims.md)、[ADR-0220](0220-end-due-account-memberships.md)。

0226 存量库里，同一账号接受过邀请，也向组织贡献过历史接触。先处理空间时，事务取得了贡献确认请求锁和账号锁，仍缺邀请请求锁。先处理成员时则缺贡献确认请求锁。直接按任一顺序串联，都无法保证先锁请求再锁账号。

使用私有函数 `app_private.expire_due_account_workspace_and_memberships_v1` 在新的 READ COMMITTED 事务内完成以下步骤。

1. 依次取得本周期的治理去关联锁和贡献来源去关联锁。沿用 0109 排序，前九类治理请求在前，贡献确认在后，同类按 UUID 升序。
2. 锁定账号，验证当前申请和期限。将请求、贡献来源及成员历史涉及的组织取并集，按 UUID 顺序取得治理锁。再次收集，若请求或组织集合已变化则返回 `40001`，从新事务重试。
3. 调用现有成员关系和个人空间步骤。筛选治理请求和贡献来源的 SQL 由各自的独立入口及组合入口共用。独立入口原有的授权、范围、校验和完成凭据保持有效。
4. 直接返回周期和两个已有时间。若不能处理某一侧，回滚本次调用的所有写入。已经独立提交的一侧继续使用原凭据。

本次不增加永久清单、业务快照或第三份完成记录。待删除账号、外部身份、组织作者标识和未支持的导入导出等依赖仍按各自合同处理。没有向 runtime 授权或增加生产入口。

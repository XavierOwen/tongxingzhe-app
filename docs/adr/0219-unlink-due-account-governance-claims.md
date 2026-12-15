# ADR-0219 账号期满后按请求解除组织治理记录的直接引用

- 已接受，2026-12-15
- [#798](https://github.com/XavierOwen/tongxingzhe-app/issues/798)，`ORG-005`、`ORG-066`、`TEST-225`、`MANUAL-214`
- 沿用 [ADR-0175](0175-organization-creation-is-atomic-with-first-active-owner.md)、[ADR-0180](0180-organization-directed-account-invitation-contract.md)、[ADR-0185](0185-organization-shareable-join-application-contract.md)、[ADR-0186](0186-explicit-ordinary-project-membership-assignment.md) 和 [ADR-0194](0194-account-deletion-recovery-is-cycle-bound-and-preserves-relationships.md)。

个人空间清除以后，组织邀请仍可能直接指向该账号。只从成员表查找会遗漏尚未接受的邀请和待审批的申请。私有步骤从九种组织治理请求中查找本人引用，按现有不可变约束允许的方向置空。创建、转让、退出、项目分配、删除和恢复只处理操作者。定向邀请分别处理邀请人与收件人。分享链接只处理创建人，加入申请只处理申请人。

单独从 READ COMMITTED 事务调用 `app_private.unlink_due_account_governance_claims_v1`。先按删除周期串行重试，再按 0109 的前九类请求及各自 UUID 顺序取锁。即便两个请求的 UUID 相同，命名空间也各自独立。随后锁账号，核对本人的当前申请已到期限，按组织 UUID 顺序锁治理及成员关系。不能在已经持有账号或组织锁的清除步骤后面临时补取这些请求锁。

锁后重读清单，发现变化即以 `40001` 退出，调用方需回滚并从新事务重试。只更新锁定的请求，最后再次检查没有残留本人引用。全部变更和只含周期及时间的凭据在一起提交。重放仍需当前周期有效且引用已经解除。没有新增 runtime 权限。

这一操作保留原请求编号、有效期、组织成员与权限、组织作者和全部审计。它不执行成员退出，不改写组织报告，也不删除外部身份。后续完整账号终结仍需统一安排事务和锁序。

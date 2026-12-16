# 期满后的报告发布凭据

[0237 回滚演练](../../backend/database/fixtures/0237_report_history_rehearsal.sql)复用 0164 报告样本，调用真实渠道周报 v2 发布函数，再调用 0226 成员结束函数。第二位组织所有者保留有效权限，避免唯一所有者阻止结束。样本中的期满时间和成员起点由测试角色调整，事务最终回滚。

发布行同时保存申请人账号和组织成员、项目成员、授权的键。演练沿授权 → 项目成员 → 组织成员找到原账号，核对三段关系均已结束。整行 JSON 与发布时一致，改写申请人的尝试被不可变触发器拒绝。新的发布请求因当前授权失效被拒绝，项目发布行数保持一条。

这证明历史凭据仍可关联账号。0226 结束权限并未解除凭据中的身份关联。演练只覆盖渠道周报 v2，未验证账号最终清除、其他报告类型或并发行为。

在仓库根目录，使用已迁移的一次性 PostgreSQL 16 合成库和可设置 session_replication_role 的测试角色运行。切勿用于业务库。

```bash
psql -X -v ON_ERROR_STOP=1 "$TEST_DATABASE_URL" -f backend/database/fixtures/0237_report_history_rehearsal.sql
```

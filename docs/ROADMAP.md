# 同行者开发路线

当前主线是 [#9 组织治理与数据可携带性](https://github.com/XavierOwen/tongxingzhe-app/issues/9)。账号过了恢复期，应清除个人资料，同时保留组织拥有的历史事实并解除作者身份关联。用户撤销对象合并后，每条事实都应回到正确来源。

本阶段只做私有 PostgreSQL、合成数据夹具和配套文档。保持现有权限，不新增 runtime 授权、Backend、HTTP、UI、调度或生产部署。后续阶段需另行授权。能力边界以[产品规格](PRODUCT_SPEC.md)、[领域词汇](../CONTEXT.md)和[已接受的 ADR](adr/README.md)为准，交付状态以对应工单和提交为准。

## 当前顺序

1. **保留历史同步兼容。** [PR #783](https://github.com/XavierOwen/tongxingzhe-app/pull/783) 已合入，[main 验证](https://github.com/XavierOwen/tongxingzhe-app/actions/runs/49467070945)通过，[#782](https://github.com/XavierOwen/tongxingzhe-app/issues/782) 已关闭。后续保留历史事件原文。
2. **完成账号期满处理的数据库部分。** 现行 0227 已协调受支持的个人资料清除与成员结束。0229、0230 提供私有组织作者和跟进引用清单。现有[回滚演练](research/account-deletion-readiness.md)覆盖恢复、旧周期拒绝、清除顺序、组织独立终结及多位历史作者。仍存续组织的历史身份、无可靠归属的旧回执和导入导出等审计，需要明确留存与终结规则。外部身份和设备缓存另行验收。
3. **核对可逆拆分的覆盖范围。** 按 `PII-009`、`PII-013` 和 [ADR-0043](adr/0043-promotion-target-merges-are-reversible.md) 逐类核对合并期间的写入。已有[接触与项目关系混合确认](adr/0203-mixed-resolution-confirmation-uses-one-final-manifest.md)和[显式进入项目](adr/0204-mixed-project-entry-prelocks-before-one-confirmation.md)。已知来源自动归回，新增且明确登记为未知来源的事实逐项分配。缺少合并代次绑定不能推断来源未知。验收要求保留历史，整批成功或零变更。核对结果见[个人对象合并与拆分覆盖矩阵](research/personal-merge-split-coverage.md)；跟踪工单为 [#806](https://github.com/XavierOwen/tongxingzhe-app/issues/806)。

账号期满和拆分的已定义数据库行为都有对应证据后，数据库转入维护。接触、问卷、草稿、同步和报告只处理有明确复现、数据风险或阻塞当前交付的问题。发现规格空白时，记录具体场景和待定行为，先做其他已确定的部分。

## 后续阶段

| 阶段 | 交付结果 | 进入下一步前需要的证据 |
| --- | --- | --- |
| Backend 与 API | 按已有入口逐项补齐账号生命周期、组织权限和对象操作 | 同一业务用例在授权、撤权、重复请求和失败时的结果均与数据库约定一致。双对象合并预览开放前还须满足 [#549 的回执清理要求](https://github.com/XavierOwen/tongxingzhe-app/issues/549) |
| Flutter 与内部试用 | 补齐注册、找回密码、账号注销、成员管理和可逆拆分，串联已有报告页面 | 用合成资料走完新用户首次使用、离线记录、同步恢复和关键治理流程，保留可重试或可恢复的失败状态 |
| 集中实测与发布评审 | 汇总六平台、部署、清除和恢复证据 | 完成下列人工验收及[规格第 14 节](PRODUCT_SPEC.md#14-全局发布门槛)，逐项记录通过、失败和未测 |

身份接入沿用 [ADR-0096](adr/0096-use-supabase-auth-with-cognito-fallback.md)。Supabase Auth 验证外部身份，应用通过 `(issuer, subject)` 映射到 `app_user_id`，成员权限和审计留在应用 SQL。六平台必需流程验证失败时按该 ADR 处理 Cognito 后备方案。

最后统一收集 [#11 认证与安全存储](https://github.com/XavierOwen/tongxingzhe-app/issues/11)、[#161 离线敏感资料](https://github.com/XavierOwen/tongxingzhe-app/issues/161)（关联 [#6](https://github.com/XavierOwen/tongxingzhe-app/issues/6)）和 [#50 通知与旅行时区](https://github.com/XavierOwen/tongxingzhe-app/issues/50)（关联 [#7](https://github.com/XavierOwen/tongxingzhe-app/issues/7)）的设备证据。构建成功只证明能构建。保留已取得的有效证据，补测缺项和受变化影响的流程。

## 分工与验收

- **低成本 agent** 每次接一项有明确输入和输出的工作，例如追踪一类 SQL 引用、按已批准的预期补合成夹具、校正文档链接。从[尚待确认的边界](research/account-deletion-readiness.md#下一轮待确认的边界)选取任务，优先复用已有夹具。
- **负责人** 依据规格和 ADR 审查删除与保留规则、作者去关联方式、权限和事务边界，复核实现并负责合并。新决策先写明影响与取舍。可在 CI 等待期间并行做独立任务。按业务结果组织 PR，避免按单个字段拆票。
- **投入参考** 每轮约 70% 用于功能、15% 用于已复现缺陷、10% 用于自主验证、5% 用于文档交接。优先复用同一提交的 CI 证据。不得为凑比例省略关键正确性和数据保护检查。
- **数据库交付** 记录基线、合成输入、预期与实际结果。先跑受影响的回归和含历史数据的真实升级，完整重建、权限与独立恢复复用 [CI](manual/09-local-docker-and-ci-testing.md)。核对 PR 测过的提交和待合并内容，PR CI 通过后合并，对应合并提交的 main CI 通过后再关子票。只清理本轮测试资源。父票按[规格第 13 节](PRODUCT_SPEC.md#13-每个切片的-definition-of-done)另验。

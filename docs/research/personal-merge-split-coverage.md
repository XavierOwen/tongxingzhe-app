# 个人对象合并与拆分覆盖核对

本核对以 `2984c91` 的拆分实现为准，对应 [ROADMAP 第 3 项](../ROADMAP.md)。范围限于私有 PostgreSQL。

## 结论

已知来源的五类事实始终保留原对象键。结束代次时撤掉两条活动映射，事实便按原对象呈现，无需复制或迁回。合并期间新增且明确登记为来源未知的接触和项目关系事件需要逐项分配。两类同时存在时，[0142](../../backend/database/migrations/0142_personal_merge_mixed_resolution_confirmation.sql) 将分配、最终清单核对、结束代次与消费待分配载荷放在同一事务。缺少项目关系时，[0143](../../backend/database/migrations/0143_personal_merge_mixed_project_entry_confirmation.sql) 先核对明确的进入确认，再委托 0142。

## 覆盖矩阵

| 事实／路径 | 当前依据与实现 | 已有证据 | 拆分覆盖结论 |
| --- | --- | --- | --- |
| 五类已知来源事实：contact link、project relationship、project revision、institution relationship、institution revision | `0114_personal_target_merge_generation_fence.sql` 为 contact link、项目关系及项目 revision 绑定 person generation；`0115_personal_target_merge_institution_generation_fence.sql` 为个人—机构关系及 revision 分别绑定 person/institution generation；`0119` manifest/end；`0124` split-plan | `TEST-150/151/156`；`MANUAL-139/145`。0119→0120、0123→0124 populated upgrade 及 checksum/recovery | 两个 migration 的 trigger 构成已知来源 writer inventory；0124 枚举其五类历史来源和七种 metadata variant。预检能枚举并摘要 metadata；end 移除两条 active mapping，但保持业务事实、旧 binding 和 generation 历史。原对象键在合并期间也未被覆盖。 |
| 已知事实目录边界及 NULL binding | `PRODUCT_SPEC.md` §5.6.5（约 L425）；`0124_personal_target_merge_split_plan.sql`；ADR-0043 | `TEST-156` 覆盖五类事实、七类 metadata variant、全部历史 revision、ended relationship；对应 `0124` 结构、fixture、升级和并发证据 | 历史 NULL／旧 generation binding 按原值保留；NULL 本身不成为 unknown-source 事实，也不能作为分配依据。 |
| 新增未知来源接触事实 | `0127` pending 登记；`0128` 单／多项处置；`0129` 预检；`0130` 原子确认；`0142` mixed confirmation；`0143` mixed project-entry confirmation | `TEST-157`–`164`、`171`–`176`、`192`–`194`、`MANUAL-146`–`148`、`150`–`165`、`181`–`183`；包含实际历史应用、来源确认、回执、payload consumption 与完整回滚 | 有明确来源映射和必要关系证据时，可经这些确认路径应用；pending 存续时 split guard 拒绝结束。直接调用结束函数会被拒绝，分配确认函数负责先处理待分配项。 |
| 新增未知来源项目关系事件 | `0136` pending 登记；`0138` 处置确认；`0140` 缺关系显式进入；`ADR-0198`/`ADR-0199` metadata 预检与确认；`ADR-0201`/`ADR-0202` 缺关系及混合预检；`ADR-0203`/`ADR-0204` 混合最终清单确认 | `TEST-169`–`176`、`185`、`MANUAL-158`–`165`、`174`；fresh、真实 upgrade、并发、checksum、restore | 已有关系可明确分配并选择当前项；缺关系只能逐项确认进入原项目并初始化规定的关系/revision；混合确认对两类 pending 共用最终清单。其余未分配 pending 阻止 split。ADR-0203/0204 明确说明不是完整 split。 |
| 其他合并期间写入类型／未知来源登记 | `0114`/`0115` 的 generation-bind trigger 覆盖五类已知事实；`0127` 接触 pending、`0136` 项目关系 pending 是已检出的未知来源登记入口。`PRODUCT_SPEC.md` §5.6.5（约 L460）明确其余未知来源事实类型暂不支持 | 已知五类目录与历史覆盖见 `TEST-156`；两类 pending 及其确认路径分别见上两行 | **待决场景**：现有规格没有将其余未知来源写入规定为可支持路径。若之后发现 active merge 期间可写入、且不属于上述五类或两类 pending 的事实，须先确定登记及恢复语义；目前不把机构关系/revision 误列为 unknown，它们已有 person/institution generation binding，属于已知来源目录。 |
| 接触与项目关系同时待分配 | 0141 生成共同计划，0142 校验两类分配并调用 0119 结束代次，0143 增加显式进入项目 | [ADR-0203](../adr/0203-mixed-resolution-confirmation-uses-one-final-manifest.md)、[ADR-0204](../adr/0204-mixed-project-entry-prelocks-before-one-confirmation.md) | 锁后重验两类清单，写回所选原对象，保留共同回执。任一步失败整批回滚。不能由此推断未定义类型也可分配。 |

## 对应要求与边界

- `PII-009`、`PII-013` 定义原对象保留、generation 绑定、来源保留、原子拆分与未知事实逐项分配。
- `PII-014`–`PII-017` 定义未知项目关系事件、pending 的 split/expiry 门禁及首片边界。
- `PII-018`–`PII-021` 定义项目关系 metadata 预检、已有关系确认、缺关系显式进入，以及接触／项目关系共用清单的混合路径；它们不宣告完整 split 已完成。
- `ADR-0043` 要求整批成功或零变更并保留历史；到期匿名化是不可逆 retention 路径，不可替代 split。

## 剩余边界

目前只有接触和项目关系事件定义了来源未知时的登记与分配合同。若增加其他未知来源事实，需先确定登记时点、原始载荷、冲突处理和保留规则。不可把旧记录的空绑定转换成待分配事实。按 ADR-0204 保留“完整拆分”验收项，生产入口和设备行为也不在本次证明范围内。

[0142 回归夹具](../../backend/database/fixtures/0142_personal_merge_mixed_resolution_confirmation.sql)先要求五类样本都存在，再检查确认前的每一项在确认后仍可找到。项目关系在合并前已经建立，阶段允许变化，因此只比较对象、项目和原有代次绑定。合并期间写入的项目修订另按完整行核对。机构关系和修订同时覆盖个人、机构两个代次。

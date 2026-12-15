# 个人对象合并与拆分覆盖核对

基线：`origin/main` `2984c91`。本核对对应 [ROADMAP 第 3 项](../ROADMAP.md)，只审查私有 PostgreSQL 合同与现有证据；不开放 runtime、Backend、HTTP、UI、调度或生产路径。

## 结论

现有数据库已具备已知来源代次目录、已知来源预检、未知接触／项目关系事实登记和处置，以及混合接触／项目关系确认路径。现有 `known_source_split` 结束操作不等同于完整拆分：它终结代次并保留事实与旧 binding；尚无一个消费者能把五类已知来源事实恢复到原对象，并把所有未决未知事实逐项分配后原子完成 split。该缺口是已接受合同中明确预期的后续能力，不应通过放宽现有 guard 或推断 NULL generation binding 的含义来填补。

## 覆盖矩阵

| 事实／路径 | 当前依据与实现 | 已有证据 | 拆分覆盖结论 |
| --- | --- | --- | --- |
| 五类已知来源事实：contact link、project relationship、project revision、institution relationship、institution revision | `0114_personal_target_merge_generation_fence.sql` 为 contact link、项目关系及项目 revision 绑定 person generation；`0115_personal_target_merge_institution_generation_fence.sql` 为个人—机构关系及 revision 分别绑定 person/institution generation；`0119` manifest/end；`0124` split-plan | `TEST-150/151/156`；`MANUAL-139/145`。0119→0120、0123→0124 populated upgrade 及 checksum/recovery | 两个 migration 的 trigger 构成已知来源 writer inventory；0124 枚举其五类历史来源和七种 metadata variant。预检能枚举并摘要 metadata；end 移除两条 active mapping，但保持业务事实、旧 binding 和 generation 历史。没有恢复五类事实的 split consumer。 |
| 已知事实目录边界及 NULL binding | `PRODUCT_SPEC.md` §5.6.5（约 L425）；`0124_personal_target_merge_split_plan.sql`；ADR-0043 | `TEST-156` 覆盖五类事实、七类 metadata variant、全部历史 revision、ended relationship；对应 `0124` 结构、fixture、升级和并发证据 | 历史 NULL／旧 generation binding 按原值保留；NULL 本身不成为 unknown-source 事实，也不能作为分配依据。 |
| 新增未知来源接触事实 | `0127` pending 登记；`0128` 单／多项处置；`0129` 预检；`0130` 原子确认；`0142` mixed confirmation；`0143` mixed project-entry confirmation | `TEST-157`–`164`、`171`–`176`、`192`–`194`、`MANUAL-146`–`148`、`150`–`165`、`181`–`183`；包含实际历史应用、来源确认、回执、payload consumption 与完整回滚 | 有明确来源映射和必要关系证据时，可经这些确认路径应用；pending 存续时 split guard 拒绝结束。未消费 pending 的完整 split 分配入口尚不存在。 |
| 新增未知来源项目关系事件 | `0136` pending 登记；`0138` 处置确认；`0140` 缺关系显式进入；`0198`/`0199` metadata 预检与确认；`0201`/`0202` 缺关系及混合预检；`0203`/`0204` 混合最终清单确认 | `TEST-169`–`176`、`185`、`MANUAL-158`–`165`、`174`；fresh、真实 upgrade、并发、checksum、restore | 已有关系可明确分配并选择当前项；缺关系只能逐项确认进入原项目并初始化规定的关系/revision；混合确认对两类 pending 共用最终清单。其余未分配 pending 阻止 split。ADR-0203/0204 明确说明不是完整 split。 |
| 其他合并期间写入类型／未知来源登记 | `0114`/`0115` 的 generation-bind trigger 覆盖五类已知事实；`0127` 接触 pending、`0136` 项目关系 pending 是已检出的未知来源登记入口。`PRODUCT_SPEC.md` §5.6.5（约 L460）明确其余未知来源事实类型暂不支持 | 已知五类目录与历史覆盖见 `TEST-156`；两类 pending 及其确认路径分别见上两行 | **待决场景**：现有规格没有将其余未知来源写入规定为可支持路径。若之后发现 active merge 期间可写入、且不属于上述五类或两类 pending 的事实，须先确定登记及恢复语义；目前不把机构关系/revision 误列为 unknown，它们已有 person/institution generation binding，属于已知来源目录。 |
| 全量拆分与逐项分配 | `PII-009`、`PII-013`、`ADR-0043`；现有 split-plan 是只读预检，end writer 只结束代次 | `MANUAL-139`、`MANUAL-145`、`MANUAL-150`–`165` 明确排除完整拆分；`ADR-0203`/`0204` 说完整拆分另行交付 | **明确未实现**：锁后重验完整未知事实集合、逐项只允许分配给两原对象之一、已知来源自动归回、保留原始历史、一次事务全部成功或零变更，并保留 merge/split/assignment 历史。可按现有合同另立数据库切片，不在本核对中创造 payload、权限或错误语义。 |

## 对应要求与边界

- `PII-009`、`PII-013` 定义原对象保留、generation 绑定、来源保留、原子拆分与未知事实逐项分配。
- `PII-014`–`PII-017` 定义未知项目关系事件、pending 的 split/expiry 门禁及首片边界。
- `PII-018`–`PII-021` 定义项目关系 metadata 预检、已有关系确认、缺关系显式进入，以及接触／项目关系共用清单的混合路径；它们不宣告完整 split 已完成。
- `ADR-0043` 要求整批成功或零变更并保留历史；到期匿名化是不可逆 retention 路径，不可替代 split。

## 建议的下一项

现有 0114/0115 writer inventory 已闭合五类有来源绑定的事实；未知来源目前只有 contact 与 project relationship 两条登记路径。建议下一项按 `PII-009`/`PII-013`/`ADR-0043` 实现 private DB-only 完整 split consumer：known-source 自动归回、unknown pending 逐项分配、锁后完整清单复核、单事务成功或零变更，以及 populated upgrade、并发和独立恢复证据。若新发现其他可在 active merge 期间写入的事实，先补其来源登记合同；不按值或 NULL binding 推断来源。

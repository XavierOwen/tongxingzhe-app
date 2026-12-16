# 同行者 App 现代化产品与技术 Spec

- Spec ID：`TXZ-SPEC-001`
- 版本：`1.1`
- 1.1 确认日期：2026-08-03
- 实施路线更新：2026-12-14，见[开发路线](./ROADMAP.md)
- 状态：**1.0 已于 2026-07-31 确认；1.1 的五项设计调整已于 2026-08-03 确认；后续实施必须通过本 Spec 对应的 GitHub Issues**
- 覆盖范围：iOS、Android、Web、macOS、Windows、Linux 六平台正式 App

## 0. 文档权威与使用方式

本 Spec 把已确认的产品需求、领域决策、架构约束、隐私规则、统计口径、学习说明书和迁移路线收敛为一份实施合同。

权威顺序为：

1. [领域词汇 `CONTEXT.md`](../CONTEXT.md) 规定词语含义；
2. [ADR 索引](./adr/README.md) 记录已接受单项决策的状态和取代关系；
3. 本 Spec 定义产品全貌、交付顺序与验收条件；
4. [`docs/research/`](./research/) 提供技术证据与备选比较；
5. 当前代码、测试与对应提交记录说明已交付的行为。实现与需求有差异时，须明确记录差距，不能据此改写已确认需求。

如本 Spec 与已接受 ADR 冲突，以最新 ADR 为准并同步修正 Spec。早期 legacy Demo 的项目设计只保留在 Git 历史中，不再属于现行规范。

## 1. 一句话产品定义

**同行者是一个通用的推广行动记录、跟进协作与隐私保护分析 App：它首先帮助使用者如实看见自己已经采取的行动，其次才在权限范围内为团队提供匿名事实汇总和需关心的异常。**

“推广”是场景中立的总称，可以指课程、产品、服务、公益或信仰内容的介绍与跟进。产品不假定用户属于教会、销售团队或任何特定行业。

## 2. 目标、成功标准与非目标

### 2.1 产品目标

| ID | 目标 |
| --- | --- |
| `GOAL-001` | 使用者可在无网络时快速、可靠地记录一次真实直接互动，默认不采集对方身份。 |
| `GOAL-002` | 使用者能私下设定提醒和可选每周接触场次目标，如实看见差距，但不被排名、惩罚或管理者监控。 |
| `GOAL-003` | 为确有跟进需要的场景提供可审计、最小权限的推广对象与关系进展管理。 |
| `GOAL-004` | 项目可以通过版本化场景问卷调整需求，不需每次发布 App，且不改写历史含义。 |
| `GOAL-005` | 提供可复算、可解释、保护小样本的个人与管理分析，不把观察性数据写成因果结论。 |
| `GOAL-006` | 使用一套现代、可测试、可分步演进的 Flutter／SQL 正式代码支持六平台。 |
| `GOAL-007` | 让正式代码本身成为 Flutter 与 SQL 学习素材，并配套零基础读者可理解的中文开发说明书。 |
| `GOAL-008` | 保留替换认证商、数据库托管商、Backend 运行环境和分析仓库的明确边界。 |

### 2.2 可验证的成功标准

- 简单匿名接触只需填写核心事实，不必创建推广对象或穿过多页向导。
- 草稿、正式提交和同步不会因断网、App 转入后台或意外退出而静默丢失。
- 已批准的管理报告不提供个人绩效或排名，并通过受限查询面、贡献者保护和完整网格抑制降低小群体精确值被恢复的风险。
- 同一指标在 Dart／SQLite、PostgreSQL 和未来 warehouse 上对同一 synthetic fixture 得出一致结果。
- 问卷、指标或认证商变更不需让无关 Flutter Feature 同时重写。
- 六平台共用领域语义、数据约束和主要测试，平台差异局限于 Adapter 与响应式表现。
- 每个发布版本都包含与当时代码匹配的中文说明书，重要代码块可一键复制。

### 2.3 非目标

本产品不是：

- 个人绩效考核、销售竞赛、公开排行榜或惩罚性打卡工具；
- 要求先建客户档案才能记录行动的 CRM；
- 把广告投放、群发、通勤或资料准备冒充为接触的工时记录器；
- 让 Flutter 直接连接 PostgreSQL、Snowflake 或任意 warehouse 的数据库客户端；
- 完整 Event Sourcing、微服务集群、分布式 CQRS 或先造万能框架的项目；
- 在正式 App 中执行任意 Dart、JavaScript 或 SQL 的编程沙盒；
- 一套与真实 App 脱节的教学 Demo；
- 仅换颜色、组件库或状态管理包而不修复业务边界的表面重构。

本 Spec 所有功能都属于完整产品范围。分阶段交付只是依赖与风险顺序，不表示后续功能被取消。

## 3. 使用者、协作边界与权限

### 3.1 业务角色

| 角色／身份 | 主要职责 | 默认看不到的内容 |
| --- | --- | --- |
| 用户账号 | 登录身份，可使用个人空间并加入多个组织 | 未建立成员关系的组织或项目数据 |
| 推广者 | 记录自己的接触并查看个人分析 | 他人个人明细与私人计划 |
| 跟进者 | 跟进明确分配给自己的推广对象 | 组织全部对象目录与未分配对象 PII |
| 项目管理员 | 配置项目、问卷和分析定义，查看匿名汇总与去身份化异常 | 个人反思、私人目标和未分配对象 PII |
| 组织所有者 | 治理组织成员、所有权和项目 | 不因“所有者”身份自动看到个人或对象明细 |
| 区域维护者 | 审核全 App 规范区域树 | 不因区域职责获得接触记录访问权 |

### 3.2 权限原则

| ID | 需求 |
| --- | --- |
| `AUTHZ-001` | 账号只代表身份；组织、项目角色与成员能力保存在具体成员关系上。 |
| `AUTHZ-002` | 权限以 capability 表达；角色只是常用 capability 组合，禁止用 `roleLevel` 数字大小推导权限。 |
| `AUTHZ-003` | 组织成员不自动成为项目成员；新项目成员默认只获得推广者能力。 |
| `AUTHZ-004` | Backend 对每个受保护操作重新验证 workspace、project、membership、capability 和撤权状态；UI 隐藏不是安全边界。 |
| `AUTHZ-005` | 管理角色不自动获得对象 PII、个人反思或个人行动计划访问权。 |
| `AUTHZ-006` | 分配、撤销分配、查看敏感资料、导入导出、合并拆分、权限变更与区域修改都必须审计。 |
| `AUTHZ-007` | 固定匿名管理报告文件导出必须同时具备 `view_anonymous_analytics` 与独立 `export_management_reports` capability；每次请求重新授权，完整授权的导出结果写入独立于普通快照读取的不可变导出审计。 |
| `AUTHZ-008` | 项目范围的去身份化地点异常目录与详情必须使用独立 `view_deidentified_anomalies` capability；组织 owner、项目管理员、`view_anonymous_analytics`、区域维护或其他角色／能力均不能推导该权限。每次访问在授权锁内重新验证 active user、组织／项目 membership 和 active project，并把完整授权 lineage 写入不含异常值的不可变审计。 |

## 4. 核心信息架构

### 4.1 工作空间与项目

| ID | 需求 |
| --- | --- |
| `CTX-001` | 每个用户自动拥有私有个人空间，无需加入组织即可创建个人推广项目。 |
| `CTX-002` | 已验证邮箱的用户可以自助创建组织，并成为首位组织所有者。 |
| `CTX-003` | 组织可拥有多个推广项目；每条接触只属于一个空间和项目。 |
| `CTX-004` | App 顶部持续显示“个人空间或组织 → 当前推广项目”，并允许有权用户切换。 |
| `CTX-005` | 草稿与接触创建后固定原项目归属；切换上下文不会静默搬移数据。 |
| `CTX-006` | 个人历史只能通过明确预览与确认的“历史贡献”产生组织项目的去身份化副本，原记录不移动。 |
| `CTX-007` | 首片私有历史贡献只接受本人个人空间的有效接触及显式组织项目；锁后重新确认 active user、活动目标项目、组织及项目成员资格，组织删除周期内禁止贡献与重放。 |
| `CTX-008` | 预览绑定当前 source revision 与目标项目，有效期为锁后数据库墙钟起 15 分钟；首次确认必须仍在半开窗口内且来源未修订或作废。相同 source contact 对同一目标项目只产生一份副本。 |
| `CTX-009` | 预览和核心副本只包含发生时间、数据库目录认可的时区、有限渠道类别、触达人数与兴趣度；不复制作者、对象及同意关系、地点、渠道详情、问卷答案或自由文本。原记录和全部修订不改变。 |
| `CTX-010` | 确认使用独立 request UUID，原子创建副本与不可变 receipt。精确重放仍需当前目标授权，但返回原结果，不因预览到期或后续个人修订／作废改写副本；actor、selector 或重复贡献漂移 conflict。 |
| `CTX-011` | preview 与 confirmation 保留私有来源引用，仅允许终结处理解除 actor／source 引用，不可重绑。组织终结清除同时清除目标项目全部副本和来源 metadata，保留个人来源及其他组织事实，并阻止已清除 request UUID 再用。 |
| `CTX-012` | 首片核心副本是封闭私有的未聚合事实，不接现有接触、同步、报告或 contributor 计数，也不代表公开匿名。runtime、Backend／HTTP／UI、账号期满清除、贡献撤回和统计披露须另行交付。 |

### 4.2 稳定主导航

App 只保留四个稳定主目的地：

1. **今日**：私人提醒、可选每周目标进度、近期行动与需本人处理的同步异常；
2. **接触**：快速记录、接触尝试、多草稿、补录、修订、作废与同步状态；
3. **对象**：本人有权跟进的个人／机构对象、项目关系和后续事项；
4. **分析**：默认个人分析，有相应能力时才显示匿名项目／组织分析入口。

手机使用 `NavigationBar`，宽屏使用 `NavigationRail`，信息架构不变。所有主页提供明显的“记录接触”操作。项目管理、问卷和成员从项目菜单进入；账号、主题、语言、隐私和开发说明书从个人菜单进入。

## 5. 功能需求

### 5.1 认证、会话与内部身份

| ID | 需求 |
| --- | --- |
| `AUTH-001` | 正式认证以 Supabase Auth 为有条件首选；首版只承诺邮箱＋密码和 App 内输入的邮箱确认／恢复 OTP。 |
| `AUTH-002` | Android、iOS、Web、macOS、Windows、Linux 都必须验证注册、确认、登录、token 刷新、注销、撤销、恢复密码和重启会话恢复。 |
| `AUTH-003` | 如任一平台必需流程或安全会话存储无法可靠通过，停止平台专用长期补丁并改用 AWS Cognito。 |
| `AUTH-004` | Flutter 业务模块只依赖 `IdentitySession`，不导入 Supabase 或 Cognito 用户类型。 |
| `AUTH-005` | Backend 验证受信 issuer／JWKS 后，以 `(issuer, subject)` 映射稳定内部 `app_user_id`；业务表不直接依赖 `auth.users`。 |
| `AUTH-006` | 原生平台使用合适的安全会话存储；客户端不得包含 service-role secret、PostgreSQL 密码或 warehouse 凭据。 |
| `AUTH-007` | 本地单元／组件测试使用无法进入正式构建的 fake；Supabase 接线用本地 CLI＋Mailpit 和隔离 staging。 |
| `AUTH-008` | legacy MD5 认证只能留在明确 Demo／Test 配置，不得进入正式构建。 |

Magic Link、社交登录和短信登录不在首版认证合同中。

### 5.2 今日、私人行动计划与提醒

| ID | 需求 |
| --- | --- |
| `PLAN-001` | 用户可按项目自由设定提醒时间，并可选设定每周接触场次目标；两者可分开使用。 |
| `PLAN-002` | 计划、进度、差距和个人反思只对本人可见；组织不能强制设定、修改或查看。 |
| `PLAN-003` | 每周目标只计当周实际发生且当前有效的已提交接触；草稿、尝试、触达人数、兴趣与结果不能代替场次。 |
| `PLAN-004` | 未达目标时显示计划数、已记录数和差额，但不强制解释、不罚打卡、不通知管理者、不使用羞辱文案。 |
| `PLAN-005` | 目标周期使用计划固定 IANA 统计时区和用户选择的周起始日；修改只从下一周期生效。 |
| `PLAN-006` | 提醒按每台提醒设备的当地时间触发；计划在设备间同步，系统通知必须逐设备明确启用，新设备默认关闭。 |
| `PLAN-007` | 系统通知默认只显示通用提醒；用户可选显示项目名与个人进度，但不得包含推广对象资料。 |

### 5.3 接触、尝试、草稿与修订

#### 5.3.1 计数单位与渠道

| ID | 需求 |
| --- | --- |
| `CONTACT-001` | 接触是不限渠道的直接互动。一个连续互动场次形成一条接触，不因参与人数拆分。 |
| `CONTACT-002` | 每条接触单独保存触达人数，只计实际参与的自然人，不计机构对象，不从对象关联数推导。 |
| `CONTACT-003` | 对明确个人或小组发起但没有获得回应的直接联络是接触尝试：触达人数 `0`，不记兴趣，不改关系阶段，不进入周目标。 |
| `CONTACT-004` | 广告投放、群发宣传、资料准备和通勤既不是接触，也不是接触尝试。 |
| `CONTACT-005` | 每条接触或尝试从七个稳定类别只选一个：面对面、语音通话、视频通话、即时文字互动、异步消息、混合渠道、其他直接渠道。 |
| `CONTACT-006` | 项目可配置显示名、示例和可选渠道明细，不得改变类别语义；“其他”必填简短明细。 |

#### 5.3.2 核心事实与快速记录

每条接触的稳定核心事实至少包含：稳定 ID、空间与项目、实际发生 UTC 时刻与当时 IANA 时区、首次录入时间、渠道、地点、触达人数、必填单次兴趣 `0–4`、创建者、问卷版本、当前修订和有效／作废状态。

| ID | 需求 |
| --- | --- |
| `CONTACT-007` | 快速记录是完整接触草稿的渐进展开入口，不是校验更弱或统计地位不同的另一种记录。 |
| `CONTACT-008` | 首屏只强调项目／问卷版本、时间、渠道、地点、触达人数和单次兴趣；问卷、对象跟进和个人记录按需展开。 |
| `CONTACT-009` | 接触默认匿名；姓名、联系方式等 PII 不得写入接触核心表。 |
| `CONTACT-010` | 补录与更正必须保留首次录入时间和修订历史；按实际发生时间进入目标周期和分析。 |
| `CONTACT-011` | 接触尝试后来获得回应并开始实际互动时，新建真正的接触并可选关联原尝试；不把原尝试静默改写成接触。 |
| `CONTACT-012` | 同一连续互动从一种渠道立即转入另一种渠道时仍是一条接触并归入混合渠道；相隔数小时或数天后重新发起的互动另建接触或尝试。 |

#### 5.3.3 草稿、正式提交与冲突

| ID | 需求 |
| --- | --- |
| `DRAFT-001` | 打开空白页不创建草稿；首次有意义输入才创建，之后在修改、页面切换、转入后台或中断前自动保存。 |
| `DRAFT-002` | 同一用户可以保留多份、不同项目的草稿；列表显示项目、发生时间、修改时间、问卷版本和完成度。 |
| `DRAFT-003` | 草稿只对创建者可见，默认私有跨设备同步；记录者可为单份草稿选择“仅本设备”。 |
| `DRAFT-004` | 草稿冲突不用静默 Last Write Wins；保留私有冲突副本，由本人比较、合并或放弃。 |
| `DRAFT-005` | 已有内容的草稿只能由本人明确放弃并可短暂撤销；草稿不进入接触统计。 |
| `DRAFT-006` | 正式提交在一个 Drift transaction 中原子写入接触、初始 revision、类型化答案与唯一 `sync_outbox` mutation。 |
| `DRAFT-007` | 本地事务成功后 UI 才显示“已保存”；断网只改变同步状态，不删除本地事实。 |
| `DRAFT-008` | 已提交接触不能直接覆盖；更正使用追加 revision，不限于最近十条。 |
| `DRAFT-009` | 不存在、重复或误录的已提交接触使用带原因的 void 作废，从正常统计排除，不静默物理删除。 |
| `DRAFT-010` | 离线并发修改在不同字段时可自动合并；同一字段冲突时保留原始修改并要求有权用户明确解决。 |

### 5.4 接触地点与全平台区域树

| ID | 需求 |
| --- | --- |
| `REGION-001` | 每条接触和尝试都必须明确地点：有线下成分时记录具体线下地点，纯非线下时明确为 `N/A`；不用空值混同定位失败与不适用。 |
| `REGION-002` | 面对面或含线下成分的混合渠道最终至少归入城市；保存当时可确定的最小区域节点。 |
| `REGION-003` | 全 App 使用一棵规范的严格层级树；每个节点只有一个规范父级，上级由父链推导，不在接触上重复存储整条路径。 |
| `REGION-004` | 城市下可有片区、街道、学校、超市或其他地点节点；“校园”、“超市”等是区域属性，不是额外父级。 |
| `REGION-005` | 有经纬度但暂时无法解析时保存坐标与“待解析”，之后必须归入至少城市；该状态不等于 `N/A`。 |
| `REGION-006` | 规范区域树由平台区域维护者管理；组织可提交建议与配置显示别名，但不能改变父级、边界或节点身份。 |
| `REGION-007` | 每次匹配保留解析版本和原结果；分析同时支持“当前区域视图”和用原版本复现的“原始区域视图”。 |
| `REGION-008` | 新节点或边界建议待审核时，接触先归入当时已有的最小规范上级；审核后可用新版本重新解析，但不得抹除原匹配。 |
| `REGION-009` | 日常分析默认使用当前区域视图；原始区域视图用于历史复现、解释跨期边界变化和审计。 |
| `REGION-010` | 没有原始坐标可重新解析时，旧区域只能凭绑定两个已发布树内容指纹的显式一对一映射证据进入指定新版本；缺失、冲突、拆分、合并或证据漂移必须失败关闭，不按名称、父链或坐标猜测。 |
| `REGION-011` | 区域归属证据解析必须接收调用方明确指定的已发布目标树版本和内容指纹；原始视图只接受精确来源证据，当前视图的坐标只接受唯一最深且同属一条父链的命中，跨父链或同深度多命中返回歧义；`region-only` 只接受同版本来源或显式一对一映射，`pending_resolution`、`not_applicable` 和不完整来源返回 `not_reportable`。 |
| `REGION-012` | 固定管理区域报告必须用可信 `data_cutoff_utc` 从追加式区域树选择历史解析唯一目标树；publication selection 和目标 release 的发布时间都必须不晚于该截止点，内容指纹必须精确一致。迁移基线没有真实 `selected_at_utc`，只能从 `recorded_at_utc` 这个观察下界开始使用；更早截止点返回历史不可用，不读取 `is_current`，也不按最新 release 猜测。 |
| `REGION-013` | 首个私有区域报告候选固定为 current 城市粒度。它把 6AM 的显式目标树传给 6AL，把每条可报告的最小区域归入唯一城市祖先，并输出两完整期间 × 目标树全部城市的稳定完整网格；嵌套城市、缺失唯一城市祖先或证据漂移失败关闭。 |

### 5.5 场景问卷

| ID | 需求 |
| --- | --- |
| `QUESTION-001` | 时间、渠道、接触地点、触达人数和单次兴趣是全平台稳定核心；场景特有问题属于推广项目的版本化问卷。 |
| `QUESTION-002` | 第一版支持八类受控题型：是／否、普通单选、有序单选、多选、数字、日期、短文本、长文本。 |
| `QUESTION-003` | 数字题区分整数／小数并可配单位与范围；日期题只表示日期；普通单选不得因显示顺序被当作有序量表。 |
| `QUESTION-004` | 每题区分已回答、未知／无法判断、拒绝回答、不适用、未回答五种状态；状态与真实值分开。 |
| `QUESTION-005` | 问题可按同版本更早问题使用一层 AND 或 OR 的受限声明式显示规则；禁止循环、任意嵌套、代码、公式或 SQL。 |
| `QUESTION-006` | 规则隐藏的问题当次为“不适用／规则跳过”并不携带旧答案；清除前必须提示并可短暂撤销。 |
| `QUESTION-007` | 问卷经历草稿、校验、模拟答案预览、版本差异和指标兼容判断后才能发布；已发布版本不可修改。 |
| `QUESTION-008` | 每个项目只有一个供新草稿使用的当前版本；旧草稿保留原版本，可继续提交或明确升级。 |
| `QUESTION-009` | 草稿升级只自动复制已审计为语义兼容的答案；新题、新必填题与不兼容答案必须重新确认。 |
| `QUESTION-010` | Flutter 离线 evaluator 与 Backend validator 使用同一组 fixture；Backend 不信任客户端的隐藏、必填或类型判断。 |
| `QUESTION-011` | 只有具备 `manage_analysis_definitions` 能力的成员可以确认跨版本语义兼容；必须比较定义、选项、时间范围与回答方式，记录理由、操作者、时间和影响预览，并允许撤销。组织可选启用第二人批准。 |
| `QUESTION-012` | 短文本和长文本默认不进入结构化统计，也不得用来绕过推广对象资料的 PII 存储、授权和保留边界。 |

文件上传、签名、矩阵、重复子表、任意公式和任意 SQL 不属于问卷第一版能力。

### 5.6 推广对象、关系与跟进

| ID | 需求 |
| --- | --- |
| `TARGET-001` | 只在确有跟进需要且对方愿意留下可识别资料时按需建立推广对象；接触始终可以匿名存在。 |
| `TARGET-002` | 推广对象类型必须是个人或机构，并归一个个人空间或组织所有；不同空间不自动匹配或共享。 |
| `TARGET-003` | 姓名、联系方式等 PII 只保存在推广对象中；接触、warehouse 事实和匿名分析不复制这些字段。 |
| `TARGET-004` | 一条接触可关联零个到多个同空间对象；关联数不增加接触场次，未识别参与者不建占位档案。 |
| `TARGET-005` | 关联尚未进入当前项目的对象时，App 在记录流程内明确请求确认；确认后以关系阶段 `0` 建立项目关系。 |
| `TARGET-006` | 每条接触有必填场次单次兴趣；每个已识别对象关联另可选填写对象当次反应。两者均用 `0–4`，但分开存储与统计。 |
| `TARGET-007` | 机构只有在参与者明确代表机构表态时才能拥有对象当次反应；不从个人反应推断机构反应。 |
| `TARGET-008` | 每个“推广对象 × 推广项目”拥有独立 `0–4` 关系阶段和生命周期状态；阶段可上升或下降。 |
| `TARGET-009` | 阶段变更保留原阶段、新阶段、操作者、时间和原因；下降必须有结构化原因，不覆盖历史。 |
| `TARGET-010` | 后续联系同意是一次接触中的明确结构化事实；不得从已有联系方式、导入资料或过去同意推断。 |
| `TARGET-011` | 个人反思只属于记录者；共享跟进备注属于对象的项目关系、只对当前跟进者可见并保留修改历史。两者不进入匿名分析或 warehouse。 |
| `TARGET-012` | 平均心率等个人生理信号默认关闭，只供推广者本人观察，不属于项目或对象数据，也不进入管理分析或 warehouse。 |
| `TARGET-013` | 单次兴趣和对象当次反应的固定语义为：`0` 明确拒绝、`1` 互动但无继续意愿、`2` 中性或无法判断、`3` 明确愿意继续、`4` 主动提出或落实下一步。 |
| `TARGET-014` | 关系阶段的固定语义为：`0` 初次建立、`1` 可以联络、`2` 持续互动、`3` 明确推进、`4` 达成项目定义的目标关系。 |
| `TARGET-015` | 项目可为两套量表配置符合固定语义的显示名，但不得改变含义、顺序或方向；如界面显示 `0／2／4／6／8`，由 `stage * 2` 派生，不写入数据库。 |
| `TARGET-016` | 阶段变更历史保留 `old_stage`、`new_stage`、`changed_by_app_user_id` 和 UTC `changed_at`；个人指标只接受可信当前用户实际执行的 revision，不能从客户端 actor 字段取值。 |

#### 5.6.1 个人与机构关系

- 个人与机构在同一空间内是多对多，每条关系保留开始、结束和历史状态。
- 一条关系必须且只能选择任职／代表、所有／治理、学习／参与、成员／归属、合作／服务或其他；“其他”必填角色说明。
- 同一人与机构可以同时有多条不同性质的关系。
- 该关系不授权、不代表 App 组织成员、不自动关联接触，也不推断反应或阶段。

#### 5.6.2 PII 访问、保留、导入与合并

| ID | 需求 |
| --- | --- |
| `PII-001` | 对象创建者初始自动成为跟进者；之后只有当前明确分配的跟进者能查看 PII，创建者没有永久访问权。 |
| `PII-002` | 离线只缓存本人当前分配的对象资料并加密；自最近联网验权起最多七十二小时可打开，到期后必须联网。 |
| `PII-003` | 取消分配、退出组织、资料到期、退出登录或删除账号时清除相应本地敏感缓存。 |
| `PII-004` | 对方明确退出时立即匿名化；连续十二个 UTC 日历月无接触时必须复核，未明确续期即匿名化。组织可配更短期限。提前复核窗口为连续 720 小时；历史续期回执保留原截止，当前期限按当前策略和 UTC 日历重算。 |
| `PII-005` | 匿名化删除可识别资料，但历史接触继续作为匿名行动事实存在。 |
| `PII-006` | 批量导出 PII 需要独立 `export_target_pii` capability、近期重新认证和审计，且不超过原有可见范围。 |
| `PII-007` | CSV／未来 CRM 导入需要 `import_target_pii` capability；导入只创建对象，不生成接触、兴趣、阶段或同意事实。组织空间与 CRM 另行定义，不从首版 CSV 规则推导。 |
| `PII-008` | 系统可以在同一空间提示疑似重复，但绝不自动合并，也不进行跨空间检测。 |
| `PII-009` | 人工合并保留原对象、字段来源、项目关系和接触关联，必须可逆拆分；无法确定归属的合并后新数据由人工分配。 |
| `PII-010` | CSV v1 只向当前账号拥有的个人空间开放。导入必须先预览、再明确确认；确认时重验权限、行内容和同空间重复提示。同批全部成功或全部回滚，导入者是每个新对象的创建者和初始跟进者。审计不保存原 CSV 或字段值。 |
| `PII-011` | 个人空间 PII 导出 v1 同时要求 `export_target_pii` 与 `view_assigned_target_pii`，并只接受已验签 JWT 中 15 分钟内的 `password` AMR。导出只包含同一事务内仍分配给当前账号的 active 对象，使用固定 canonical JSON，并追加不含对象资料的不可变导出审计。 |
| `PII-012` | 个人空间 PII JSON 导出分为 artifact 准备与 Web 浏览器下载请求两步。准备完成只在当前页面内存保留已验证的原始 bytes、固定 MIME 和文件名；只有用户再次明确操作才请求下载。失败重试复用同一 artifact，不重新请求导出、不重新序列化或新增服务端审计；非 Web 明确 unavailable。成功只表示浏览器已接受请求，不证明文件已保存、打开或保留。 |
| `PII-013` | 个人空间疑似重复对象合并 v1 要求 `view_assigned_target_pii` 与独立 `manage_assigned_target_merges`。候选只来自同空间、同类型、当前可见且仍获分配的 active 对象，并只使用精确电话或 email 信号。一次 active merge 只含两个对象，保留原对象与来源，并以合并代次约束全部相关 writer。拆分必须完整分配本代次内来源不明的事实，并在一个事务中全部生效或零变更。合并不续期；较早的成员截止控制复核，到期未续期或拆分时原子结束 merge 并匿名化两端及本代次敏感事实。 |
| `PII-014` | 合并期间新增的未知来源项目关系事件显式登记到独立待分配区，不从 NULL generation binding 推断，不创建普通关系／revision。每个 request 是独立事件，时间由锁后数据库签发，不回填合并前历史，不按值去重或自动取最新。 |
| `PII-015` | 私有登记重验本人 personal scope、active project、查看／管理合并两项 capability、两端活动分配及未到期代次；live 精确重放返回原结果，context／typed payload 漂移 conflict。新请求的非 null 备注或原因详情不能全为 Unicode White_Space 与 BOM；检测位于原精确重放之后，含实际内容的原文及旧 receipt 不改写。metadata-only READ ONLY 预检不返回或散列阶段、备注等业务值，不保存确认资格。 |
| `PII-016` | 本类 pending 未处理时，所有 known_source_split 整次拒绝，既有接触确认不得绕过。pair expiry 原子写精确 purge 标识并清除全部 typed 载荷；来源、完整性或删除失败使整对回滚，既有 batch 无关项继续。 |
| `PII-017` | 首片只交付登记、只读 metadata、结束门禁与到期清除，不交付分配／消费、当前候选、完整混合 split 或普通 writer 改写；PUBLIC／runtime 关闭，无 Backend／HTTP／UI、scheduler 或生产 active merge。 |
| `PII-018` | 项目关系待分配处置预检只接受绑定当前 known／pending 指纹的完整拟议来源映射；按 source／原项目列出全部 pending 与已有当前 revision／binding 候选。同值不去重，不自动取最新或选赢家；metadata-only 指纹和 READ ONLY 结果不保存分配或写回资格。 |
| `PII-019` | 已有项目关系的私有确认须绑定完整来源映射、逐槽明确当前选择与三项 metadata 指纹。每项 pending 独立保留原值和原时间的来源分配历史；只在最终明确选择时改变当前投影。同值不去重，缺关系或同代次未处理的接触 pending 整批拒绝；历史、当前、回执、代次结束与 payload 消费全部原子成功。 |
| `PII-020` | 缺失原关系的项目 pending 只能通过独立私有 v2 确认：请求须逐槽明确确认来源现在进入仍有效的原项目，并选择同槽已分配的 pending。真实 actor／锁后时间初始化阶段 0、active、无备注的普通关系和初始 revision，再复用已有历史／当前确认；完整 acknowledgements、原三指纹、来源与当前选择及初始化 provenance 同事务绑定，失败全部回滚。不得补造接触、同意或过去的进入事实，旧 v1 缺关系拒绝合同不变。 |
| `PII-021` | 私有混合只读预检须在同一 command snapshot 中组合接触与项目关系两份完整 metadata 计划，绑定共同 known 指纹、两类 pending 指纹和各自完整拟议来源映射。两类均须有 pending；保留原候选、原排序和 TEXT ID，复合指纹只散列 metadata，不写业务或资格。不执行分配、当前选择、项目进入、消费或混合确认。 |
| `PII-022` | 已有关系的私有混合确认须同时核对两类完整映射、逐槽明确当前选择与 known／两类 pending／复合 resolution 四指纹。全部接触历史、进入前 current 的 pair／nonpair links 及项目 pending 槽都须已有原项目关系；完整预锁后重新验证，应用两类事实并采用共同最终清单，只终结一次，再原子消费两类 payload。任一失败全回滚，不自动补关系、不改普通 writer、不复制或散列业务值；精确重放核对两类 metadata，不恢复后来编辑或匿名化的值。 |
| `PII-023` | 私有混合显式进入只允许逐槽确认原项目计划的 missing 关系，所选 pending 须已分配并明确选作 current；已有槽不附加确认，其他缺失关联拒绝。完整预锁和重验后，以真实 actor／当前时间建立阶段 0、active、无备注的真实 revision 1，再重算共同 known 与两份原生／混合指纹并委托原混合确认。外层 metadata／origins 绑定内层共同回执、真实进入和一次 end，任何失败全回滚；重放不初始化或恢复后来编辑／匿名化的数据，不复制或散列业务值。 |

#### 5.6.3 个人空间 CSV 导入 v1

CSV v1 只处理当前可信账号拥有的个人空间。数据库只在 exact identity 对应 active app user、该账号拥有 active personal workspace 且当前项目有效时，为个人空间上下文派生 `import_target_pii`。Backend 检查该 capability，确认 writer 再根据可信身份重验同一 owner 事实。客户端 capability 字符串、建立按钮或 preview receipt 都不授权。组织空间目标还没有接入当前资料授权链，因此不在本合同中。

文件必须是 UTF-8，可以带 BOM，并按 RFC 4180 解码；record 换行接受 CRLF 或 LF。实际字节不超过 1 MiB，且最多包含 500 条解码后数据记录。解码后的 header 精确为 `target_type,display_name,phone,email`；缺失、重复或额外列全部拒绝。`target_type` 只接受 `person` 或 `institution`。新预览在长度校验前去除姓名、电话和 email 首尾的 Unicode `White_Space` 与 BOM（U+FEFF），保留内部字符。名称为 1 至 200 个字符，非空电话为 1 至 80 个字符，非空 email 为 1 至 320 个字符；空姓名拒绝，空电话或 email 转为 `null`。

预览显示每行的校验结果和同空间疑似重复，但不建立对象。重复信号只包含去除首尾空白后完全相同的电话，或去除首尾空白后不区分大小写的 email。名称不参与匹配。同文件重复和当前账号已分配的 active 对象都进入提示，但不读取其他空间或当前不可见的对象。使用者必须排除提示行，或者明确选择建立独立对象；系统不自动合并、覆盖或更新已有对象。提示是确认事务当时的 best-effort 结果，不是唯一性约束；并发建立仍可能生成两个独立对象。

疑似重复比较中的首尾空白明确为 Unicode `White_Space` 与 BOM（U+FEFF），去除后为空即没有信号。电话大小写、标点和内部空白保持原样，email 继续按原 `lower` 规则比较。该规则同时用于 CSV 提示、双对象预览和 receipt validator，只产生比较值，不改写原资料、普通创建 writer、CSV canonicalizer 或行指纹，见 [ADR-0206](./adr/0206-duplicate-contact-signals-trim-whitespace-without-rewriting-values.md)。

预览返回 opaque receipt，绑定规范化完整行集、行序和当时提示；它不携带或授予权限。receipt 从数据库 UTC `previewed_at` 起连续 15 分钟有效，有效区间为半开的 `[previewed_at, previewed_at + 15 minutes)`。确认必须引用该 receipt：无提示的有效行只接受 `skip` 或 `create`，提示行只接受 `skip` 或明确的 `create_separate`。确认时重新运行同一组行校验与重复检查。receipt 过期或任何行内容、行序、提示漂移都返回 stale preview，且不写入任何对象。客户端生成的 import request UUID 固定账号、空间、receipt、规范化行序和完整选择；精确重放返回首次确认结果，任何载荷漂移发生冲突。首次确认在一个事务中建立所有已选行、初始分配和审计；任一行、授权或审计写入失败时整批回滚。

每个新对象的 creator、assignment actor 和 assignee 都是当前可信账号。导入不建立接触、兴趣、对象反应、项目关系、阶段、同意、个人机构关系或共享备注。预览和确认分别追加 value-free 审计，只保存 actor、workspace、request／preview ID、phase、outcome、行数、提示数、建立数、`source_kind = csv` 和数据库时间。原文件名、CSV bytes、字段值、错误行内容和对象 PII 不进入审计、日志或错误。

private preview 保存 `normalization_version`：既有回执为 1，新回执为 2。确认和精确重放只使用该版本，不通过其他 canonicalizer 回退匹配指纹。旧完成请求保留原行指纹和原结果；旧规则下的载荷漂移仍 conflict。旧待确认回执的字段若按新版归一化会改变，首次确认返回 stale preview 且不建立对象；不变的旧回执可继续确认。版本 2 接受归一化后相同的首尾空白表示精确重放。普通创建 writer 和已保存对象保持原值，见 [ADR-0207](./adr/0207-csv-import-normalization-is-bound-to-preview-version.md)。

#### 5.6.4 个人空间 PII 导出 v1

导出 v1 只处理当前可信账号拥有的 active personal workspace。有效个人上下文同时派生 `export_target_pii` 和 `view_assigned_target_pii`；Backend 与 PostgreSQL 每次重验 exact identity、active app user、owner、workspace 和两项 capability。当前项目只用于确认可信上下文，不把 workspace 导出缩成单一项目。组织 owner 或管理员不自动获得导出权，组织空间需要另行定义显式 capability grant。

近期重新认证只接受已验签 Supabase access token 的 `amr` 中 `method = password` 条目。`timestamp` 是 Unix 秒；多个结构有效的 password 条目取最大时间。以数据库事务时间计算的年龄必须满足 `-60 seconds <= age < 15 minutes`；60 秒只容纳服务器时钟偏差。`iat`、`token_refresh`、session restore、普通 refresh、recovery、invite、signup、缺失、畸形或只有未知方法的 AMR 都不是重新认证。Backend 先验 token 与 AMR，再读取上下文或 PII；PostgreSQL 用自己的事务时间再验可信认证时间。

导出范围是同一一致性读取中，当前账号仍有 active assignment 的全部 active 对象。已结束分配、inactive、已匿名化、其他账号或其他空间对象全部排除。空范围返回合法空文件；授权、读取、序列化或审计任一失败都不返回部分资料。

`personal_promotion_target_pii_export_v1` 使用 UTF-8 JSON，无 BOM、额外空白或结尾换行。顶层 exact keys 按顺序为 `export_contract_id`、`export_event_id`、`exported_at_utc`、`targets`。每个 target exact keys 按顺序为 `target_type`、`display_name`、`phone`、`email`；字符串保留数据库原值，空电话或 email 明确序列化为 JSON `null`。对象按 `created_at ASC, promotion_target_id ASC` 稳定排序。`exported_at_utc` 取数据库事务时间并使用 UTC 毫秒格式。非 ASCII 文字直接编码为 UTF-8；引号、反斜线和控制字符按 JSON 规则转义。这是本产品的固定序列化合同，不声称符合 RFC 8785。

v1 不使用 CSV。RFC 4180 quoting 不阻止 spreadsheet formula injection，为 `+phone` 等字段加前缀又会改变权威值。文件固定标示为机器可读 JSON；如果后续要求 Excel 或 Calc 直接打开，另行定义所有 PII 格为 text cell 的 typed XLSX 合同。

只读入口固定为 `GET /v1/promotion-targets/export`，不接受 query 或 request body。成功响应使用 `Content-Type: application/json; charset=utf-8`、`Content-Disposition: attachment; filename="personal-promotion-target-pii-v1.json"`、`Cache-Control: no-store`、`X-Content-Type-Options: nosniff` 和精确 `Content-Length`。缺失或无效身份返回 `401 unauthenticated`；有效身份的近期认证不合格返回 `403 reauthentication_required`；上下文或权限不合格返回 `403 personal_target_pii_export_forbidden`。query 或 body 返回 `400 invalid_personal_target_pii_export_request`，内部依赖失败返回不含值的 `503 personal_target_pii_export_unavailable`。

每次完整授权并准备好全部文件的请求，都在同一数据库事务中追加独立不可变审计。JSON `export_event_id` 等于该审计的 event ID，审计 `result` 固定为 `prepared`。审计其余字段只保存 actor、workspace、导出合同、认证方法与时间、对象数、字节数和数据库时间。对象 ID、姓名、电话、email、文件 bytes 和字段 hash 不进入审计。网络重试产生新导出事件；审计只证明服务端已准备交付，不证明客户端已保存、打开或分享。

Flutter 重新输入的密码只交给 Supabase Auth，不发送到自有 Backend，也不持久化或记录。新会话必须仍是发起导出的同一 external subject；成功后重新读取可信上下文，并立即发起一次导出。artifact 与 bytes 只在内存中保留到明确的系统交付动作，不进入 Drift、离线 PII vault、Outbox、普通缓存、日志或错误。生产 JWT AMR 行为仍需隔离账号观察验证。

7Y／#340 修复现有离线 PII 请求的撤权竞态。请求开始时固定身份、可信上下文和撤权代次。
注销、切换账号或项目、匿名化等撤权使旧请求失效，旧响应不能写回密文、清除锁或返回旧 PII。
旧请求的拒绝和网络回退也不能读取或清除新作用域缓存。撤权后重新开始的有效在线请求仍可恢复快照。

在线上下文确认失去 PII 查看能力时，即使账号和项目 ID 未变也须持久锁定旧快照，不能在下次离线启动时恢复旧权限。
同一身份重新解析到不同上下文也须清除旧快照；等待清除后重新检查会话代次，不能覆盖期间发生的注销或切换。

代次只保护同一 Vault 实例中的在途请求，复用串行队列与既有持久锁；不新增跨重启队列、workspace 清除 API 或组织退出 UI。
回归测试必须以可控 Future 覆盖响应晚于撤权、同上下文匿名化、上下文切换后返回、账号切换、缺失上下文、网络回退和新请求恢复。
这些本地测试不证明多进程安全存储或真人平台运行时。

#### 5.6.5 个人空间疑似重复对象合并与拆分 v1

v1 只处理当前可信账号拥有的 active personal workspace。可信上下文必须同时具有 `view_assigned_target_pii` 与独立的 `manage_assigned_target_merges`。Backend 与 PostgreSQL 每次重验 exact identity、active app user、owner、workspace、两项 capability 和两端 active assignment。客户端 capability、对象 ID、当前项目和 receipt 都不授权。离线缓存上下文不能预览、合并或拆分。

候选只从当前账号可见、仍获分配、未到期、同 workspace、同 `target_type` 的 active 对象中产生。一个非空电话去除首尾空白后完全相同，或一个非空 email 去除首尾空白后不区分大小写时，两个对象成为候选。名称、模糊匹配、电话规范化、跨空间资料和当前不可见对象不参与。候选只是人工复核提示，不能触发自动合并。

预览返回两个原对象、不含跨空间信息的匹配原因、两端保留截止、较早的合并截止，以及到期后两端匿名化的明确后果。opaque receipt 本身不携带 PII；服务端把它绑定到双方 ID、当时字段、状态、assignment、保留截止、匹配信号和数据库预览时间。receipt 从 `previewed_at` 起连续 15 分钟有效，有效区间为半开的 `[previewed_at, previewed_at + 15 minutes)`。确认时重新取得授权并重读全部绑定事实。receipt 过期，任一成员已经到期，或任一对象、字段、状态、assignment、保留截止、capability、owner 事实或匹配信号漂移时，本次确认零写入。

一次 active merge 只包含两个尚未参加其他 active merge 的对象。两个对象必须不同、同 workspace 且同 `target_type`。使用者指定其中一个原对象为保留对象，并为 `display_name`、`phone` 和 `email` 分别选择一个原对象的现有值或该对象原有的 `null`。相同值仍记录所选来源。确认不接受自由编辑、链式合并、嵌套合并或三方 merge group。

active merge 不删除、匿名化或改写任一原对象。普通目录用保留对象 ID 显示合并视图，并隐藏另一成员的独立目录项。授权来源审查仍能读取两个原对象。原字段、创建来源、assignment、项目关系及修订、接触关联、个人与机构关系和其他既有历史继续绑定原 ID。

同一项目的既有关系、阶段、生命周期和备注按来源对象分开展示和操作。合并视图不计算统一阶段，也不覆盖任一关系值。拆分后，这些关系仍归原对象。当前 PII-011 导出也继续按 `personal_promotion_target_pii_export_v1` 分别导出仍符合条件的 active 源对象，不应用合并视图，也不增加 merge metadata。合并后导出若有需要，必须另定版本化文件合同。

active merge 具有稳定的合并代次。所有目标相关 writer 都必须在锁后识别 active merge，并把新增或修订事实绑定当前代次和已知来源对象。该规则覆盖合并视图、既有按对象 ID 的写入入口和旧客户端。writer 无法安全绑定时失败关闭。通过合并视图建立且没有明确来源对象的事实在本代次内保持待分配，不能伪装成合并前事实。

拆分自动把合并前事实和已有明确来源的本代次事实归回原对象。使用者必须把每项待分配事实明确归给一个原对象。确认载荷绑定 active merge、合并代次和完整分配集。数据库在锁后重验两端状态、授权和待处理事实清单；遗漏、新增事实、重复分配、错误对象、漂移或任一写入失败使整次拆分零变更。成功拆分结束 active merge 并恢复两个目录项，但不删除 merge、split 或事实分配历史。

active merge 期间，手动匿名化任一成员、结束其最后 active assignment 或把任一成员加入另一 active merge 前，必须先拆分。合并操作不构成保留续期。active merge 的有效保留截止取两个成员当前截止时间中较早者，并沿用既有的到期前三十天复核任务。继续保留需要在截止前对每个即将到期的成员分别执行明确续期；系统随后重算较早截止。到达截止时仍未续期或拆分，retention writer 必须在一个事务中结束 active merge，并按既有匿名化合同处理两个成员、本代次待分配事实和合并投影。它只保留 value-free 的 merge／retention 历史和必要 opaque 引用。任一清除失败使整个到期事务回滚。该不可逆处理不是拆分，也不能阻断其他到期对象。

merge 与 split 各使用客户端 request UUID 和固定 canonical payload。相同请求精确重放首次结果；载荷漂移、stale receipt、同对象、跨空间、跨类型、并发 merge／split、撤权或不完整分配返回稳定失败，并且不留部分状态。merge ledger 只保存 opaque 对象／事实 ID、合并代次、字段来源指针和拆分分配状态。PII 与事实值仍在各自受保留规则约束的权威表中；ledger 不复制或散列这些值。独立不可变 audit 只保存 event、actor、workspace、request、operation、outcome、计数和数据库时间，不保存姓名、电话、email、备注、接触内容或错误原文。

0113 已提供未向 runtime 开放的数据库已知对象对验证／预览、15 分钟 receipt、private validator 与受控 cleanup 原语。0114 增加 private generation／member ledger，并为 contact link、项目关系和关系 revision 建立代次 fence。既有事实不回填。新事实在受控 synthetic active generation 中由数据库绑定代次，caller 不能伪造或覆盖。activation 与三类 writer 共用 private 串行化边界。

0115 为个人—机构关系及 revision 分别绑定 person 与 institution 两端代次，并让既有单端匿名化在目标本身属于 active generation 时失败关闭。0116 把新 renewal 与 workspace policy update 纳入同一 global fence：current due 按当前 policy 重算，历史 retention event 与其 `review_due_at` 不改写。

0114 至 0116 均未向 runtime 授予 activation 或 ledger 权限，也不消费 receipt。0117 增加未向 runtime 开放的 private activation v2：成功激活原子消费 preview receipt；actor/request exact replay 返回首次 generation，即使 cleanup 已移除 receipt；receipt 唯一约束拒绝不同 request 重复消费。receipt 行锁与 cleanup 的 `SKIP LOCKED` 让两个操作按锁定顺序线性化。

0118 增加独立 assignment end DB-only writer，以 assignment UUID 精确幂等并复用 0114 generation fence；active merge member 结束最后 assignment 前必须先 split。它没有 runtime 执行权，也没有用户可用的 Backend／HTTP／Flutter 路径。到期双端清除、合并投影和 split 尚未加入该边界，因此产品仍不得建立 active merge。当前实现也不发现、枚举或推荐目录候选，不证明 Backend／HTTP／Flutter、清理调度、生产授权、真实 PII、部署或到期后 60 分钟物理删除 SLA。

0119 增加 DB-only known-source generation end。首次执行要求当前个人 owner、两端 active 且未到期、actor 对两端的 active assignment，以及恰为同一对的 generation members 与 active mappings。锁序为 request advisory lock、既有 global fence、按 `(created_at, promotion_target_id)` 排序的两端 target、actor assignments；等待后重取时间、重验授权并重算历史来源 manifest。

manifest 仅摘要五类历史事实的复合键、原对象来源、revision 和必要的 `updated_at` 变化标记，不读取或散列 PII、备注、接触内容、阶段或反应值。成功原子删除该 generation 的两条 active mapping，并追加一条 value-free end event；两个 target、assignment、retention、generation／member、activation 历史及全部业务事实与旧 binding 保持不变。精确 replay 核对 actor、request、context、generation 和 fingerprint，返回首次结束时间，不影响之后新建的 generation；trigger 禁止旧 generation 复活。

0119 只结束已有明确来源的代次，不负责完整 split、待分配事实或逐项分配，也不增加 current-contact projection、runtime／Backend／HTTP／Flutter 或部署能力。runtime 与 PUBLIC 不获新执行或直写权限。产品仍不得开放 active merge；本边界和对应 synthetic 测试不证明生产授权、真实 PII 或用户功能。

0120 为已知来源的 active generation 提供当前个人 owner 调用的 DB-only 到期出口。首次处理按 request advisory lock → global generation fence → 两端 target 按 `(created_at, promotion_target_id)` → actor assignments 加锁，并在等待后重验授权。数据库用一次锁后时间比较两端 current due 的较早值；未到期稳定拒绝且零写入。

到期时，函数在同一事务删除两条 active mapping、复用既有匿名化函数处理两端，并追加两条同时间的 retention events。generation end event 复用 0119 的表，仅使用固定的 `personal_target_known_source_merge_expire`／`retention_expired` 组合；普通 end 保持 `personal_target_known_source_merge_end`／`known_source_split`。manifest、mapping 或任一端处理失败均整体回滚。精确 actor／request/context/generation/operation replay 返回首次时间；end 与 expiry 的 receipt 不互通，expiry replay 不重复匿名化。

0120 只处理单个 generation。不提供 batch 统一预锁、dispatcher、scheduler、生产部署或到期后 60 分钟物理删除 SLA，也不开放 runtime 或产品 active merge。来源未知事实分配、完整 split、Backend／HTTP／Flutter 与用户功能仍未交付。

0121 提供 private、STABLE 的已知来源合并视图读取函数。单条 SQL command snapshot 返回授权、v2 字段来源选择、两端原资料、较早 current due 和按原对象分组的当前项目关系及事实。函数不写入业务表、审计或 fence，不使用行锁，也不调用写入型或自动 expiry helper。

只有完整 v2 activation 选择可以确定保留对象及姓名、电话、email 来源。NULL 不回退。旧 v1 generation、残缺选择、pair 外来源、失效 assignment、到期或已结束代次均失败关闭。返回保留对象标识和逐字段来源，并分别呈现两端项目关系、合格 current contact links 及满足双端分配规则的个人与机构关系，不合并阶段或关系历史。

结果只在本次 command snapshot 内一致。函数返回后 context 或事实仍可变化；后续在线入口必须重新落实身份与 capability。0121 不改普通目录或 PII export，不接 runtime、Backend、HTTP、Flutter、缓存或部署，不开放产品 active merge。

7EH／#566 以 0122 增加 private `app_private.read_authorized_known_source_personal_merge_projection_v1(text,text,uuid,uuid)`，按原始 issuer／subject 精确解析 active app user 与未删除的 personal owner workspace，并从该 owner 身份派生既有查看及合并管理 capability。它不调用会写 context 或 bootstrap 的 helper。

reader 在一个 SQL command snapshot 内调用 0121 一次。每次成功正好追加两条既有 `viewed` 审计，每个实际返回来源一条；任一审计失败时整条 command 回滚。0122 为 VOLATILE；0121 仍为 STABLE、零写入。PUBLIC 与 runtime 均无新执行权。JSON／NULL、当前事实、双端分配和 due 合同沿用 0121；没有 Backend／HTTP／Flutter、缓存、普通目录替换、导出改变或 active merge 开放。证据只限 synthetic PostgreSQL，不证明生产用户可用或清理 SLA。

7EI／#568 以 0123 增加两个 `app_data` runtime bridge。

资格 reader 为 STABLE 且零写入。它按原始 issuer／subject 核对 active app user、personal owner 与 current personal project。它返回既有 `view_assigned_target_pii` 和 `manage_assigned_target_merges` capability。

审计 reader 为 VOLATILE，调用 private 0122 并原子记录两端 `viewed`。

runtime 只获得这两个函数的 EXECUTE。0121／0122、表和既有 merge writer 权限不变。

Backend 的专用 GET 路由先验证 identity，再检查 UUID、调用资格 reader、核对两项 capability，然后调用审计 reader。第二次调用重新授权；缺 capability 不进入审计调用，两步间撤权会被数据库拒绝。严格 parser验证并原样返回 0121 projection。数据库提交审计后 parser／HTTP 仍可失败，因此 `viewed` 只证明数据库授权读取，不证明客户端收到资料。

current personal project 资格独立于组织管理分析导航选择（ADR-0107）。这条 API 只读取已知 generation，不发现或创建 merge，不开放产品 active merge、目录替换、PII export 变更、UI、缓存或部署；#549 preview 阻挡不变。证据限于 synthetic JWT、PostgreSQL 和 HTTP，不证明生产身份、真实 PII 或用户端可用性。

7EJ／#570 增加独立 Flutter typed DTO、只读 gateway 和 headless read-controller。
gateway 只调用 0123 专用 GET，并严格验证原生 JSON 结构。
它保留 0121 定义的字段值、NULL、来源与两端事实。
DTO 不暴露原始 Map，嵌套列表不可变。

HTTP adapter 在 await 前后重验身份 subject 和调用方 request fence。
401 最多刷新重试一次。
响应必须符合 no-store JSON／UTF-8 合同，错误不得包含响应正文或字段值。

controller 只在内存持有一个投影、selector、loading 和固定 failure。
读取要求 ready、非 offline-cache、两会话属于同一 signed-in subject、personal context，以及查看和 merge 管理两项 capability。
身份、actor、workspace、project、任一 capability、offline 资格或 selector 变化，都会撤下引用并退役请求。
相关会话流 error／done 和 close 也会使旧请求失效。

相同 subject 的普通 token 元数据更新不视为换号。
controller 只关闭自己的订阅，不关闭借用资源。
它不调用会 bootstrap／修复 context 的 `AppSession.refreshContext()`。

这项读取不接入启动装配、UI、导航、离线或持久缓存、Vault／Drift／Outbox、自动发现、导出或 writer，也不开放 active merge。撤下 controller 持有的引用不证明物理抹除、外部副本撤回或返回后的持续授权。MANUAL-144 与 TEST-155 记录范围；证据限 synthetic Flutter／HTTP，不证明生产身份、真实界面或部署。

7EK／#572 增加 private、STABLE 的已知来源拆分预检。0124 抽取 private fact-catalog helper，并让 0119 manifest 委托它。新 migration 保留原 manifest 的 OID、owner、ACL、count 与 fingerprint 字节合同，不修改历史 migration。0119 end、0120 expiry 和 replay 语义不变。

预检重验 active personal owner 和当前 active personal project。
它还核验两端 active member 与 actor assignment、代次未结束和两端较早的 current due。
它支持 v1／v2 generation，不依赖 v2 profile 字段选择。
固定输出包含 generation、workspace、project、target 标识和成员 ID，以及六位微秒 UTC `review_due_at_utc`、count、0119 原 fingerprint 和每项 fact 的 `source_target_id`、`metadata`。

目录包含五类事实：contact link、project relationship、project revision、institution relationship 和 institution revision。机构两端分别编码，因此共有七种 metadata variant。目录覆盖全部历史 binding，包括旧 revision 与 ended relationship，不限定 current contact。
metadata 只返回来源、事实标识和 revision metadata。当前合同将 TEXT `contact_id` 作为事实标识；reader 不读取业务资料或事实值。NULL merge binding 不表示来源未知。

0124 reader 是真实 READ ONLY：不写业务、审计、receipt、ledger、fence 或 context，不取行锁，也不调用写入或 expiry helper。它不保存预检资格。预检后授权变化由既有锁后门禁拒绝；manifest metadata 漂移使旧 fingerprint 冲突，后续预检返回新目录。此切片不增加 PUBLIC／runtime 权限，不提供待分配存储、完整 split、Backend／HTTP／Flutter 接线、产品 active merge、部署或 SLA。MANUAL-145 与 TEST-156 记录范围；synthetic PostgreSQL 证据不证明生产身份、真实 PII 或用户功能。

7EL／#574 为预检增加受控在线读取链路。0125 的 private 审计 core 在一个 SQL command 内复用 0123 exact-identity／current-personal-project 资格、调用 0124 一次，并为两个 member 各写一条 `viewed`；失败或条数不等于二时全回滚。runtime 只获新 `app_data.read_personal_known_source_merge_split_plan_v1(text,text,uuid,uuid)` 的 EXECUTE；private schema、catalog、0124、底表及 merge writer 仍关闭。上层为 VOLATILE，0124 保持 STABLE 零写入。

专用 GET `/v1/projects/:projectId/promotion-target-merges/:generationId/split-plan` 先验证身份，只接受两个 UUID，无 query／body。Backend 先检查既有 context 与两项 capability，再用同一原始身份调用重新授权的 bridge；提交审计后才交付 `{ "split_plan": <原生 plan> }`。严格 parser 核对九键与七种 metadata variant，保留历史、跨项目事实、TEXT ID、NULL／旧 binding 和原数据库顺序，不重算 PostgreSQL fingerprint。错误固定为 401／400／403／503 且 value-free，全部响应 no-store。

独立 Flutter gateway 返回不可变 typed plan，只保护在途请求的 subject／scope／generation 与 caller fence；身份 ABA、流 error／done、关闭及跨 await 失效会退役请求，401 最多强刷一次。它没有持有已返回结果的 controller。返回后的引用与资格由未来调用方管理，审计也不证明送达或持续授权。

本片不接 AppDependencies、启动、UI、导航、离线或持久缓存，不提供未知来源分配、完整 split、writer、产品 active merge、部署或 SLA，#549 阻挡不变。MANUAL-146 与 TEST-157 记录范围；synthetic 证据不证明生产身份、真实 PII 或用户界面。

7EM／#575 增加独立 `PersonalTargetMergeProjectionPanel`，复用 7EJ 的 DTO、gateway 和 headless controller，调用方传入已知 generation。首次挂载不自动读取；明确读取或重读才请求。panel 只拥有 controller，借用 identity／AppSession／gateway；换 generation 或任一依赖时立即退役旧 controller，卸载时 dispose，不关闭借用资源，不刷新 context。

组件显示姓名、电话与 email 的选定来源，NULL 明确显示未提供，不回退。两个原对象分别展示 profile、较早 due 对照、自己的项目关系 stage／alias／lifecycle／note／revision，以及按源分组的 contact 与 institution facts；不合并阶段或备注，不查询对侧资料。事实列表默认收起，原顺序保留，刷新或换代重置展开；Material 展开支持键盘、触屏、语义状态和 Reduce Motion。

loading、失败或资格失效时不保留旧 PII；错误和恢复动作使用固定中英文文案。view 是本次读取 snapshot，不保证持续授权；撤下引用不是物理抹除。组件不接启动装配、导航或普通目录，不提供手填 UUID、split-plan 展示、copy／export／业务 writer 或产品 active merge；#549 阻挡不变。MANUAL-147 与 TEST-158 记录范围；synthetic widget／浏览器渲染不证明生产身份、真实 PII、native 设备认证或部署。

7EN／#578 将既有只读投影接入受控代次目录。0126 的 private core 与 runtime wrapper 在一个 SQL command 中读取 exact identity／current-personal-project 资格、筛选满足 0121 双端 active／assignment／due／完整 v2 来源选择的代次，并为实际返回的每个 member 追加一条 `viewed`。按 UUID 升序固定二十条，额外一条仅判断下一页，不审计未返回成员；失败或审计计数不符时全回滚。目录不读取姓名、联系方式、备注或事实值，v1、终结、到期或不完整代次被省略，不返回失格数量或原因。

GET `/v1/projects/:projectId/promotion-target-merges` 只接受可选单个 `after=<UUID>`，任意 canonical PostgreSQL UUID 都是合法边界，包括 nil／max。Backend 捕获同一原始外部身份，先核对两项 capability，再调用重验资格的 bridge；提交审计后才返回 `{ "directory": ... }`。严格四键目录及五键 item 保留原字符串，UUID 比较不区分大小写，不按客户端时钟授权；所有响应 no-store。cursor 不保存资格，也不冻结跨页 snapshot。

正式装配拥有目录与投影两个在线 gateway，不使用离线包装器。在线 ready 的个人双 capability 用户可从目标页进入“合并来源审查”；进入零请求，明确读取目录后仅能选择当前页代次，再明确读取资料。翻页、刷新、身份／项目／权限变化或会话流失效都撤下旧页、选择和资料。组件借用 gateway，App 统一关闭自有资源，不调用 `refreshContext()`，不持久缓存，不替换普通对象目录。

本片不提供创建合并、未知来源分配、完整 split、业务 writer、导出或产品 active merge，#549 与生产部署阻挡不变。MANUAL-148／TEST-159 记录目录、装配与选择；synthetic PostgreSQL／HTTP／Flutter 和浏览器证据不证明生产身份、真实 PII、native 设备认证、部署或清理 SLA。

7EO／#580 为完整拆分交付首个未知来源存储层，仅支持合并期间新增的待分配接触关联。它不质疑或改写既有绑定，不把 NULL binding 当作未知。0127 的 private header 保存 pending／request／代次／联系人 revision 等标识和数据库时间，独立 `app_data` 表保存明确提供的反应、同意及确认值；ledger 不复制或散列业务值，登记也不建立源对象 link。

private stage 只接受当前个人 owner、当前项目、完整 active generation、两端 assignment 和尚未到期的请求。request advisory 后取得既有 generation fence，锁后重新授权并按数据库时钟检查 due；联系人及 revision 必须属于同 actor／workspace／project，contact active，revision 不早于本代次激活，且两端不存在该 revision 的来源 link。同一 live pending 请求仅允许上下文、事实标识和业务值完全相同的重放；漂移冲突，终结或清除后不凭已消失 payload 推断重放。

private STABLE 预检在单 command snapshot 中返回 0124 原 known-source plan、按 pending UUID 排序的 metadata 清单、count 和 metadata fingerprint。当前项目只作资格门禁，预检包括同代次的全部跨项目 pending；登记项目保留作来源，与真实 contact scope 一致，不强制等于当前项目。清单只含 pending／contact 标识、revision、type 和登记时间，不含业务值，不写审计或 fence，不保存资格。TEXT 标识可能敏感，metadata 不等于匿名数据。

未处置 pending 存在时，旧 known-source end 被 end-event guard 拒绝并全回滚。原 expiry 在同一事务登记 value-free purge history、删除该代次业务 payload，再按既有规则匿名化两个成员；任何抑制、计数不符或清除失败使整次 expiry 回滚。header／purge history 只追加，payload 不可更新，只有真实 expiry receipt 允许删除。旧函数 body／OID／ACL、manifest 和既有读取合同不变，全部新对象继续关闭 PUBLIC／runtime。

MANUAL-149／TEST-160 记录这一基础层。它没有逐项分配或最终原子确认 writer，不支持其余未知来源事实类型；后续写回须处理 contact revision、warehouse 和 sync 一致性，不能只贴分配标签。它不提供 Backend／HTTP／UI、产品 active merge、生产部署、定时清理或 SLA。

7EQ／#583 增加受限的 0128 私有原子确认。调用方提交 known／pending 两个预检 fingerprint，以及非空的 `pending_fact_id`→`source_target_id` 完整映射；每项只含这两个 UUID，必须恰好覆盖同代次跨项目的全部 pending。首版要求每个 contact 只有一项 pending、登记 revision 仍为 current，且该 contact 任意历史 revision 均无原 pair link。历史、多项、既有关联或任一资格／确认不足，整批拒绝并保留清单。

确认复用原 v3 revision writer，不修改普通 writer 或旧 snapshot。每项在登记 header 的原项目写回，保留当前项目、原事件时间、answers 和其他 links，明确保存的业务值原样进入新增来源关联。`confirmed_project_entry` 就是既有 wire 字段 `confirmStageZero`，不是另一份确认；缺少关系、同意或机构代表确认时，不自动补造。新增 link 在结束前绑定原 generation，实际 command、revision、current projection、feed、audit 与去标识 outbox 通过验证后，重算 known manifest 并调用原 end。完整应用及真实结束收据允许消费 payload；metadata ledger 不保存业务值、业务值 hash 或确认 flag。

外层先锁 request，再按固定顺序批量锁 child command 与 contact，最后取既有 generation fence 和原 target／assignment 锁；锁后重验全部资格、due、集合和指纹。预锁后出现新 contact 时整次拒绝，不在 fence 下补锁。相同 actor/request 的 context、generation、两指纹和完整映射不变才可终结重放，返回原结束时间且零写入；顺序或 UUID 大小写不构成漂移，其他漂移冲突。预占 child command、任一非 accepted、缺失实际证据、计数不符或消费／end 失败，回滚全部业务与 ledger。0127 原 expiry 分支保留。

MANUAL-150／TEST-161 记录此有界 writer。它保持 PUBLIC／runtime 封闭，不提供历史／多项／冲突的完整拆分、Backend／HTTP／UI、产品 active merge、部署或真实清理 SLA；#582 的剩余合同与 #549 的部署阻挡不变。synthetic PostgreSQL 的 revision／pull／outbox 证据不证明生产身份、真实 PII、外部消费者或设备端同步。

7ER／#585 推进 #582 的历史、多项与当前关联冲突预检。0129 的 private STABLE reader 在同一 SQL command snapshot 中复用原 0127 资格和完整清单，校验 known／pending 两指纹及覆盖全部跨项目 pending 的两键来源映射；空映射只在没有 pending 时有效。输入 shape／重复项拒绝 22023，集合、来源或预期指纹漂移拒绝 23505。PUBLIC／runtime 仍封闭，真实 READ ONLY，无写入、行锁、审计或 fence。

固定七键输出保留原 `known_source_plan` 与 `pending_fingerprint`，另含合同 ID、contacts、source_slots、conflict_count 和 metadata-only `resolution_fingerprint`。每个 contact 保留原项目、current revision、按原 revision／pending UUID 排序的全部历史候选，以及当前 revision 的原 pair links；NULL／旧 generation binding 原样保留。按 contact/source 分槽，候选数为 pending 项数加当前关联数，大于一即要求选择，不比较反应／同意等业务值，不选赢家。raw TEXT contact 按 C 顺序、来源按 UUID 排序；完整映射和当前 revision／项目／binding 都进入新指纹，因此普通修订即使不改变旧两指纹，也会使处置预检变化。

MANUAL-151／TEST-162 记录这份可执行预检，历史事实与当前投影分离见 ADR 0193。0129 自身不应用来源、不消费 pending、不结束代次，也不放宽 0128；单候选仍不是写回授权。后续 0130 私有确认单独处理实际应用。此读取层不接 Backend／HTTP／UI，不开放生产合并或部署，#549 阻挡不变。

7ES／#587 为 #582 增加历史、多项与冲突的私有原子确认。输入包括 known、pending、resolution 三份 metadata 指纹、完整来源映射，以及每个 `(contact, source)` 槽位的明确 current 选择。选择对象固定四键：`contact_id`、`source_target_id`、`candidate_kind`、`pending_fact_id`。`current` 候选须已有入口 current link，pending ID 必须为 JSON null；`pending` 候选须指向该槽位的一项真实 pending。单候选也必须选择，不自动取最新或按值合并。

协调器原样调用 v3，按 contact C 顺序、原 revision 和 pending UUID 逐项追加历史完整 snapshot 与明确来源；再为每个 contact 追加一次最终 current。最终普通字段、事件时间、answers 和非 pair links 来自进入前 current，pair links 来自显式候选。原历史行不变，未选作 current 的 pending 仍有独立实际应用 revision。新 binding 由原 trigger 分配，修订与审计时间使用真实确认时间。contact 固定问卷版本不随项目新发布版本变化；历史 snapshot 的版本不一致时提前拒绝，不迁移答案或静默改标。

新增 typed metadata-only request、历史 application、最终 revision 和 choice 回执，不复制或散列业务值。proof 逐项核对完整 snapshot、实际 answers／地点 provenance、连续 revision 链、accepted command、原项目 feed、audit 与去标识 warehouse。完整证明后调用原 end，再逐项验证实际应用值与精确 receipt 后消费 payload，消费后再次完整证明。任一非 accepted、缺证据、抑制、计数不符或结束／消费失败，回滚全部业务和回执。原关联不满足现有 writer 的资格或校验时同样整批拒绝，不丢关联或补造项目进入、同意或代表确认。

锁序固定为父请求、完整 child 集合、完整 contact 集合、generation fence、两端 target、active assignment。锁后重验授权、三指纹、完整 pending 集合和数据库时钟 due；新增同 contact 或其他 contact 的 pending 均拒绝，不在 fence 后补锁。所有 child 在写前必须没有 processed command，不将 duplicate 当成本次应用。terminal replay 从不可变回执重建映射与选择，核对 context、代次及三指纹，再走原 end 的当前授权门禁；不重新读取已结束的 active planner。

MANUAL-152／TEST-163 记录此私有数据库结果。旧 0128 函数、表、proof 与普通 writer 不变，仅两个 pending guard 纳入新证明。PUBLIC／runtime 仍封闭，不接 Backend／HTTP／UI，不开放生产合并、部署或清理 SLA。合成数据库的 revision／feed／outbox 一致性不证明生产身份、真实 PII、外部消费者或设备同步；#549 的人工部署门槛不变。

7ET／#589 增加当前 owner 的私有批量到期分派。首次 request 固定当前本人个人空间内仍 active、已分配且已到期的候选；普通 target 独立成一项，active generation 去重为一个双端单元，以两端较早 current due 决定。首次选定后出现的其他对象留待新 request，不是后台全局扫描。typed metadata-only request／unit 回执保存完整结果，空批次也有回执；相同 request 重新授权后返回首次结果，新 request 才重试失败或后来出现的候选。

完整 child 在 fence 前按 C 顺序预锁，再按 `(created_at, target UUID)` 锁全批 targets，随后锁全部 active assignments。普通 child 使用独立 `owner-expiry-v1:` 命名空间，不复用旧自动 batch 的 `retention-expired:` key。锁后重验资格、单元、状态、assignment 与 current due；分类改变的对象延期，不在 fence 后补锁。普通项复用原 retention action，双端项复用 0120，0127 仍负责本代次 pending payload 清除，不复制匿名化实现。

每单元在独立子事务中写入并核对实际匿名化、assignment 与 retention receipt；generation 另须有真实 expiry end、两端处理和完整 payload 清除。可识别的未到期、失效或拓扑变化返回固定 skipped 原因。约束或精确 `55000` 的清除／完整性失败回滚该单元，返回 failed、固定原因与 SQLSTATE，继续无关单元；不返回错误原文。整体撤权、未知程序错误、deadlock、serialization、连接、资源、锁／语句超时或 dispatcher 回执失败使整条调用回滚，不能把整个 55 类错误当作可隔离的 `55000`。

MANUAL-153／TEST-164 记录此私有数据库能力。旧目录自动到期 helper、普通 writer 和 runtime 接线不变。新入口保持 PUBLIC／runtime 封闭，不接 Backend／HTTP／UI 或 scheduler，不部署生产，也不改变 #549 的真实清理 SLA 门槛。

新入口首次调用与 replay 都只允许 READ COMMITTED；其他隔离级别在授权、取锁和写入前以固定 `0A000` 拒绝，不在函数内改事务模式。REPEATABLE READ 下的新 SQL 仍可能读取撤权前的事务快照，不能据此承诺锁后最新授权。

7EU／#591 为 0130 的历史、多项确认补上同一隔离级别门禁。首次确认和 terminal replay 仅允许 READ COMMITTED；完成输入形状校验后，在授权、父请求锁和回执读取前，以固定 `0A000 pending contact resolution confirmation requires read committed` 拒绝其他模式。0132 只在该函数原 body 插入门禁，保留 OID、owner、ACL、签名与其余实现，旧迁移校验值不变。

MANUAL-154／TEST-165 覆盖此修正。真实 0131 baseline 的历史应用、终结回执和全部旧业务数据在升级后保留；正常确认及精确重放继续有效。该限制不扩展到其他旧私有入口或普通 writer，不改变事务模式、来源选择、历史应用、payload 消费和既有生产边界。

Issue #618 以 0144 单独为旧 0128 受限单项 confirmer 补上相同限制。首次与真实终态重放只允许 READ COMMITTED；输入规范化之后、父请求锁与回执读取前，其他模式固定拒绝 `0A000 pending contact confirmation requires read committed`。只向原 body 插入三行门禁，保留 OID／owner／ACL 和其余实现。MANUAL-166／TEST-177 验证真实 0143 升级、旧单项回执零写重放及六组非 RC 拒绝；不改变其他旧入口或普通 writer。

Issue #620 以 0145 要求 0119 直接结束和 0120 直接到期使用 READ COMMITTED。首次与终态重放在输入校验后、授权查询前检查隔离模式，其他模式以各自固定的 0A000 拒绝。原锁序、签名、OID、owner、ACL、终结语义及回执保留。MANUAL-167／TEST-178 覆盖两个原回执的真实升级和 12 组非 RC 拒绝。

Issue #621 以 0146 要求 0117 私有 v2 激活使用 READ COMMITTED。首次与精确重放在输入校验后、授权查询前检查隔离模式，其他模式返回固定 0A000。原预览收据消费、授权、锁序、代次与审计保持原合同。MANUAL-168／TEST-179 记录真实升级与六组隔离回归。

Issue #622 以 0147 要求 0118 结束分配使用 READ COMMITTED。首次与重放在输入校验后、授权查询前检查隔离模式，其他模式返回固定 0A000。保留既有私有权限、代次锁序、最后分配限制和原回执。MANUAL-169／TEST-180 验证真实升级、六组隔离拒绝及锁后撤权。

Issue #624 以 0148 要求 0114 旧版私有 v1 激活使用 READ COMMITTED，门禁位于首次更新代次 fence 前。若等待期间提交账号删除申请，当前授权检查返回 42501，本次激活不新增代次或成员。MANUAL-170／TEST-181 记录隔离拒绝、真实升级及旧代次保留。

Issue #629 以 0149 要求 0113 私有双对象预览在首条查询前检查 READ COMMITTED。查询开始前已提交的分配结束使预览返回 42501。MANUAL-171／TEST-182 验证旧快照拒绝、收据保留及现有单语句快照行为。

Issue #631 以 0150 要求 0127 私有接触暂存在输入校验后、请求锁前检查 READ COMMITTED。首次和精确重放适用同一门禁。MANUAL-172／TEST-183 验证锁等待期间撤权、拒绝后状态以及原暂存记录保留。

Issue #633 以 0151 要求 0122 私有授权投影在输入校验后、授权查询前检查 READ COMMITTED，阻止旧事务快照沿用切换前的个人项目资格。MANUAL-173／TEST-184 验证真实项目切换后的旧快照拒绝，并保留单语句投影与双来源审计。

Issue #635 以 0152 要求 0125 私有授权拆分预检与 0126 私有代次目录在 context 查询前检查 READ COMMITTED。0125 原 NULL generation 校验仍优先；0126 在首条查询前拒绝已进入函数的非 RC 调用。RC 的资格校验、结果和审计仍共享原单语句快照。MANUAL-174／TEST-185 记录两处独立复现与升级验证。

Issue #641 以 0153 固定保留期的 UTC 日历计算和连续 720 小时复核窗口，解决同一参考事实因 SQL 会话时区不同而得到不同绝对截止的问题。首次续期先比较真实续期时刻与既有最新基准，再按同一 UTC 规则计算事件和返回值，避免遗漏更晚的有效接触；历史事件与精确重放保留原值。三份函数只改算术，身份、权限、锁序和其余实现保留；不新增生产、Backend／HTTP／UI 或组织策略入口。新增日历时区决定见 ADR-0205，MANUAL-175／TEST-186 对应验证。

Issue #651 以 0154 修正私有管理跟进意愿配置的授权时间精度。全部锁和最终授权完成后采样完整精度参考时间，原 validator 按 exact actor／membership／grant IDs 与原始半开区间校验该时点，避免合法权限刚生效时因毫秒截断被误拒绝。仅配置的一处赋值改变，历史回执、报告时间格式、函数权限和其余实现保留；不新增生产、runtime grant、Backend／HTTP／UI 或调度入口。MANUAL-176／TEST-187 对应验证。

Issue #653 以 0155 要求私有管理跟进意愿配置使用 READ COMMITTED，阻止旧事务快照在撤权提交后首次写入新配置。原输入校验优先，其余已进入函数的非 RC 调用在请求锁和授权查询前返回固定 0A000，首次与精确 replay 适用同一门禁。RC 授权、版本、0154 微秒精度和历史回执保留；不新增生产、runtime grant、Backend／HTTP／UI 或调度入口。MANUAL-177／TEST-188 对应验证。

Issue #654 以 0156 要求私有管理跟进意愿配置读取使用 READ COMMITTED，阻止旧事务快照在撤权提交后继续返回原配置。原 NULL／metric 输入校验仍优先；其他非 RC 调用在首条授权查询和所有锁前返回固定 `0A000 management follow-up consent opt-in read requires read committed`。0074 私有 candidate bridge 继续委托同一 reader；正常 RC 文档、owner-only ACL、0154 精度和 0155 writer 门禁保留。MANUAL-178／TEST-189 仅覆盖私有 PostgreSQL，不新增生产、runtime grant、Backend／HTTP／UI 或调度入口。

Issue #657 以 0157 修正首尾 tab、换行和 Unicode 空白造成的联系方式重复漏报。CSV 提示、双对象预览和 receipt validator 共用纯比较 helper；原 PII 值、CSV canonicalizer、行指纹和已完成导入回执保留。待确认 preview 的提示发生变化时仍按原合同返回 stale preview。MANUAL-179／TEST-190 覆盖真实 0156 基线回归及升级保留，不新增生产、runtime grant、Backend／HTTP／UI。

Issue #659 以 0158 修正 CSV 字段本身的 Unicode 首尾空白处理，新预览按版本 2 归一化并校验。确认和重放绑定 preview 的版本，保留版本 1 已完成回执；旧待确认字段若会改变，返回 stale preview 并要求重新预览。原对象、普通创建 writer 和行指纹算法不改写。MANUAL-180／TEST-191 覆盖真实 0157 普通导入回归、两版回执与升级保留，仅适用于私有 PostgreSQL。

7EY／#598 为合并期间新增的未知来源项目关系事件增加独立 typed 待分配层。0136 header 只含标识与数据库时间，业务值单独保存；同值也不自动合并。metadata-only 预检真正 READ ONLY，旧 end／接触确认不能漏过此类 pending 而结束代次，pair expiry 原子清除全部敏感载荷。五类已知来源事实不重写。

Issue #661 以 0159 拒绝新 stage 请求中全为 Unicode `White_Space` 与 BOM 的非 null 备注或原因详情。检测放在原精确重放返回之后：旧已接受 payload 与 receipt 保留，typed 值漂移仍按原合同 conflict，实际内容不裁剪或归一化。原 POSIX 检查、表 CHECK、普通 writer、锁序与权限不变，见 [ADR-0208](./adr/0208-personal-merge-pending-text-rejects-unicode-blank-new-requests.md)。MANUAL-181／TEST-192 仅覆盖私有 PostgreSQL。

Issue #663 以 0160 修正合法长 TEXT contact ID 在私有确认中派生过长子命令、超过 Btree 索引行上限的问题。UTF-8 字节数不超过 2048 时保留原后缀，超过时使用 `sha256-v2:` 加原始 UTF-8 字节的 SHA-256 摘要；contact ID 与业务事实不改。四条确认入口的协调器预锁并检查新键和长 ID 的旧 v1 别名，实际应用只写新键；共享应用与 proof 同步修改，旧完整 v1 回执继续精确零写重放。见 [ADR-0209](./adr/0209-personal-merge-child-command-keys-are-bounded.md)。MANUAL-182／TEST-193 只覆盖私有 PostgreSQL，不新增表、grant、依赖或生产、Backend／HTTP／UI 入口。

Issue #665 以 0161 为四张 private contact application／history／current／choices 收据增加精确 bigint key。
私有 identity map 保留 raw contact ID 主键、唯一 identity key 及 pair UNIQUE，四表通过非空 key 和 exact pair FK 保持原 ID 对应。
四个宽 UNIQUE／PK 和 choices→current FK 改用 key，窄 history UNIQUE 与八个 ordinary raw FK 保留。
BEFORE INSERT 仅在 key 为 null 时赋值，显式错误 key 由 FK 拒绝；map 禁止 UPDATE，随 contacts 删除级联清理。
独占 DDL 锁下只回填新增列并恢复四个指定 immutable guard，旧字段由真实升级逐字段核对，全部旧函数 body／catalog、普通表和 writer 保留。
MANUAL-183／TEST-194 覆盖原 0160 metadata 索引超限、四入口、升级、401 项 FK inventory 与 map 清理，仅适用于私有 PostgreSQL，见 [ADR-0210](./adr/0210-personal-merge-contact-metadata-uses-exact-private-keys.md)。

Issue #667 以 0162 修正个人计划在回拨午夜选择较晚 UTC、使普通首版 save 写出未来 effective 时间并返回 SQL NULL 的问题。
两个私有 cycle helper 共用当地午夜解析：采样原 nominal 及前后连续 24 小时的 offset，保留精确 round-trip 候选并取最早 UTC，无 exact 候选时保留原 gap 转换。
cycle start 从当前周起始日期及其后七天的首次午夜中取不晚于 reference 的最大值，使本票回拨情形的当前 UTC 周期包含 reference；Casey 中间回到前日 `23:30` 时仍归新周期，PLAN-005 的固定统计时区、周起始日及下一周期生效政策保留。
迁移不改 save／read／document、旧行、历史版本和保存的 effective 时间，旧较晚 effective 导致的历史读取或重放 NULL 仍需独立处理。
MANUAL-184／TEST-195 要求 fresh、真实 0161 升级、checksum、旧 catalog 和独立恢复留证，见 [ADR-0211](./adr/0211-personal-action-plan-midnight-folds-use-first-occurrence.md)。
仅覆盖私有 PostgreSQL，不新增 runtime、HTTP／UI 或通知入口，整日跳过的周期边界不混入本票。

Issue #669 以 0163 修正 Apia 跳过整日后，个人计划 until 与下一 start 重叠一天、普通目标修改延迟一天生效的问题。
新私有 until helper 保留配置 weekday，从已解析 start 的当地日期还原周起始日再加七个日历日，交给 0162 首次午夜 helper。
document／save 两处分别传当前／requested weekday；签名和元数据、旧两参数 helper 及 0162 helper 保留。
旧行和已存 pending effective 不改写，旧错误 pending 仍可能延迟生效并阻止新修改；旧重放零写，派生 until 采用新计算。
MANUAL-185／TEST-196 要求正式 0162 RED、真实升级、边界场次、fold／gap／普通对照、checksum 和独立恢复，见 [ADR-0212](./adr/0212-personal-action-plan-until-retains-configured-weekday.md)。

Issue #694 以 0175 修正当地时间向前跨过午夜时，个人计划在调整后的周界到达前丢失当前周期的问题。按参考时刻的当地星期找到本周起始日期，比较前一周、本周和后一周的实际边界，取已到达的最晚边界。沿用原有跳时规则及已保存的生效时间。MANUAL-197／TEST-208 覆盖历史日期与正常写入。

Issue #698 以 0177 固定个人计划和提醒数据库文档的时间戳为 UTC。连接采用 `Asia/Kathmandu` 时，旧文档可能把历史时间写成带秒的时差，现有 Node 时间解析器会拒绝。0177 只为两个文档函数设置 UTC，保留原有时间值、微秒、存储的版本和请求重放。MANUAL-199／TEST-210 覆盖历史文档和连接时区对照。

Issue #700 以 0178 拦截范围内没有任何整数的整数题首次发布。例如 `0.2` 到 `0.8` 的整数题无法填写有效答案。草稿可以继续编辑，之前已发布的问卷和原请求仍按原内容读取或重放。MANUAL-200／TEST-211 覆盖正常发布、拒绝后修订草稿和历史升级。

Issue #701 以 0179 拒绝缺少发布说明的问卷首次发布。失败后可补充说明并用同一请求重试。历史版本按原说明读取，包括旧版已保存的空值，原发布请求仍可重放。MANUAL-201／TEST-212 覆盖新写入和真实历史升级。

Issue #706 以 0181 拒绝题目 ID 含首尾普通空格的问卷首次发布。答卷校验会去掉这些空格，导致原题目无法匹配。草稿可以修正，ID 中间的空格仍可使用，旧版定义和回执按原值保留。MANUAL-203／TEST-214 覆盖发布和实际作答。
只覆盖私有 PostgreSQL，不增加 runtime grant、生产、Backend／HTTP／UI 或通知入口。

Issue #672 以 0164 保留时区数据升级后原已发布报告的读取：完整文档精确匹配既有 snapshot 及本 family approved 同值 provenance 时，四个严格 validator 使用已保存的 UTC periods，否则仍按当前 resolver 校验。
原 shape、指标、隐私、source、版本和读取资格校验保留；不改旧报告、回执、时区版本、resolver 或 lineage 比较政策。
只改变四个原函数体，不新增 helper、表、grant 或生产、Backend／HTTP／UI 入口。
MANUAL-186／TEST-197 验证真实旧镜像／0163 发布、dump／restore、正式升级、旧行及完整 catalog、原文档读取与重放；resolver 故障单元与真实 RED 分开留证，见 [ADR-0213](./adr/0213-published-report-periods-keep-frozen-provenance.md)。

Issue #673 以 0165 修正 consent validator 对有效 canonical 项目 UUID 的误拒：变体组后三位允许小写十六进制 a–f，与其余 UUID 字段合同一致。
仅改变唯一字符类，原版本／变体／格式校验、0164 冻结来源、函数身份／权限和全部旧事实保留，不引入计算版本或新入口。
MANUAL-187／TEST-198 覆盖真实 0164 下 8000 接受、8abc 正常 producer 完成却 validator／release 22023 的 RED，以及升级后正常发布、读取、重放、旧行／catalog、checksum 和独立恢复。

Issue #676 以 0166 提供渠道报告版本 2 的私有计算。`iso_week_monday_v2` 在当地周一重复午夜时取第一次，按截止点选择已生效的项目 IANA 时区版本。
配置历史仍按 `project_reporting_time_zone_configuration_v1`，只有新计算使用新周界标识和 fingerprint。返回项目时区 revision，不回写时区生效时间。
渠道两版共用聚合和隐私网格。旧快照的发布、读取和比较继续走版本 1；#670 跟踪其他报告族及新版发布和 lineage。
MANUAL-188／TEST-199 覆盖重复午夜错计 13→12、时区选择、真实 0165 升级与旧快照读取／发布重放。

Issue #677 以 0167 接入私有兴趣报告版本 2，复用 `iso_week_monday_v2` 及截止点已生效的项目时区版本。
原 reader 角色内的两版共享接触筛选、五档聚合和整期抑制。新结果独立标记计算版本；既有版本 1 的发布和读取接口继续按旧合同验证与重放。
MANUAL-189／TEST-200 验证 Vostok 两次截止可计算、十格各 12，及真实 0166 升级后旧兴趣报告的数据、读取和回执。

Issue #678 以 0168 接入 current-city 与 original-region 的私有报告版本 2。两者均使用截止点已生效的项目时区及 `iso_week_monday_v2`，原来源证据、维度、隐私网格和旧版发布合同保留。
历史无可用 target selection 时 current-city 继续返回 unavailable；original-region 从真实合成接受记录观察上一周 11→10。MANUAL-190／TEST-201 同时覆盖普通项目的版本间对账和旧地区快照升级。

Issue #680 以 0169 接入私有后续联系同意占比版本 2。旧授权、opt-in、当前 revision 来源与隐私计算由两版共用。新版本按截止点选择生效时区并标记 `iso_week_monday_v2` 和独立 fingerprint。
MANUAL-191／TEST-202 验证重复午夜误计 11/21→10/20、旧快照详情与回执、真实升级和 checksum。既有发布和读取仍使用 v1。

Issue #684 以 0170 保存私有渠道报告 v2 的快照和回执。首次发布建立独立 baseline，后续使用同项目、同报告版本、同时区配置 revision 的已保存快照比较。被阻止的发布保存回执，只有批准的发布保存快照。
原 v1 发布、读取、目录和导出使用原存储。两代共用请求 UUID 登记。组织清除在原事务内移除新版快照、回执及请求登记，仅保留既有格式的最小完成记录。MANUAL-192／TEST-203 覆盖升级和清除。

Issue #686 以 0171 保存私有兴趣分布 v2 的快照和回执。新版按已保存的 UTC 期间和五档兴趣比较共享格，核对时区配置 revision 和来源水位。来源水位回退或共享格的隐私状态、显示值改变时，保存 blocked 回执并保留上一份批准的快照。
旧兴趣 v1 快照及发布保持原合同。两代共用请求 UUID 登记，组织清除同时删除独立新版归档及其请求登记。MANUAL-193／TEST-204 覆盖发布、真实升级和清除。

Issue #688 以 0172 保存私有原区域 v2 快照和回执。批准结果保留确切来源树版本及内容指纹。来源树不可用、混合或相对既有快照改变时，保存 blocked 回执。从未批准过的项目可以在首次取得可发布的来源树后建立 baseline。
原 v1 快照及读取仍走旧存储。新版归档和共享请求登记纳入组织清除。MANUAL-194／TEST-205 覆盖发布、历史升级和清除。

Issue #690 以 0173 保存独立私有当前城市 v2 快照和回执。使用 cutoff 有效的目标树和选择证据，保留来源水位。目标选择不可用，或与上一份获准快照的目标上下文不同，保存 blocked 回执。
既有 v1 快照、详情和回执沿用原合同。新版归档和共享请求登记随组织清除。MANUAL-195／TEST-206 覆盖发布、历史升级和清除。

Issue #692 以 0174 保存私有后续联系同意占比 v2 快照和精确回执。项目 opt-in 未启用时只保存 blocked 回执。开启后，新请求可建立 baseline；原请求精确重放原回执。后续获准快照沿用同意占比的隐私、来源水位和共享周比较。
原 v1 快照、详情和回执仍使用原存储。新版归档及请求登记纳入组织清除。MANUAL-196／TEST-207 验证原合同、历史升级、发布与清除。

Issue #696 以 0176 修正项目报告时区变更的生效时间。当地时钟跳到周一且旧时区调整后的周界尚未到来时，新请求在该周界生效。保留普通周和重复午夜的既有安排，以及全部已保存配置与原请求回执。MANUAL-198／TEST-209 覆盖正常变更、边界读取和历史升级。

Issue #704 以 0180 保留报告时区状态读取中的参考、请求和生效时间精度。整毫秒仍输出三位小数，亚毫秒时间输出六位。保留原写入回执、配置选择和存储时间。MANUAL-202／TEST-213 覆盖相隔一微秒的待生效与已生效状态。

Issue #708 以 0182 让私有 v2 报告计算在结果中保留传入的精确截止点。整毫秒仍输出三位小数。完成周的边界、报告数值、v1 计算、存量快照和原发布回执沿用原合同。MANUAL-204／TEST-215 验证相隔一微秒的渠道报告可以按正确的顺序比较。

Issue #710 以 0183 拒绝标为已回答却缺少 `value` 的新答案，沿用 `answer_value_invalid:<questionId>`，不再漏过复验后抛出表约束异常。历史草稿、接触、问卷和回执不改写；v2 草稿入口仅对命令、载荷和原 change feed 完全匹配的既有请求保留重放，并沿用原 envelope 检查；v3 重放不变。MANUAL-205／TEST-216 覆盖八题型、完整与草稿验证、真实旧库升级及恢复。

Issue #712 以 0184 让缺少或为 JSON null 的新答案状态返回既有 `invalid_answer_state:<questionId>`，不再漏过复验后触发 `answer_state` 非空约束。五种合法状态、可选题未回答、历史草稿及原回执沿用原合同。MANUAL-206／TEST-217 覆盖正常提交、修订、草稿、真实旧库升级和恢复。

Issue #714 以 0185 要求私有数据库首次发布问卷草稿时提供预期 revision。缺失 revision 返回 `22023`，旧 revision 仍返回 `40001`，当前 revision 可正常发布。保留已有发布和按请求键重放的回执。MANUAL-207／TEST-218 覆盖发布、真实升级和恢复。

MANUAL-158／TEST-169 只覆盖这一私有层，不提供普通关系写回资格、来源分配、当前候选、历史应用或完整混合 split；runtime、Backend／HTTP／UI、scheduler、生产 active merge 与 #549 人工门槛不变。

7EZ／#600 以 0137 增加项目关系 pending 的只读冲突预检。完整拟议映射绑定 known／pending 两指纹，当前关系指针再进入 resolution fingerprint；候选与同值事件均完整保留。无新表、事实、audit、context 或 fence 写入，不选定 current，不消费 payload，不提供完整 mixed split 或生产入口。

7FA／#601 的 0138 只确认已有原关系的项目 pending。每项原始事件追加来源分配 revision，不逐项改变当前投影或冒充阶段推进；最后逐槽按明确 current／pending 选择追加当前选择 revision。三个 private metadata 表与完整 proof 绑定既有 end receipt，全部成功才消费载荷；缺关系或同代次还有接触 pending 时零写拒绝，不称完整 mixed split。

7FB／#603 修复普通关系历史 `other` 原因阻断匿名化的旧约束冲突。0139 只让共享匿名化函数把这类详情替换为固定 `[已匿名化]`，其余原因详情仍为 NULL；所有原敏感文本都移除，不放宽普通 writer 或表 CHECK 的必填规则。没有新表、函数、权限或入口，原函数身份及其余实现不变。

7FC／#605 的 0140 为缺失原关系提供显式项目进入确认。acknowledgements 精确覆盖原预检中无 current 的槽，必须与该槽明确选择的 pending 相同；初始化项目仍须属于本人有效 personal workspace 且 active。真实阶段 0 初始化后重算内部 metadata 指纹，调用未改动的 0138；原始指纹与内部指纹分别留存。两张不可变 private metadata 表和 deferred inner-request FK 绑定真实初始关系、revision、所选 pending 与最终回执，精确重放不重新进入、追加历史或恢复匿名化文本。无接触、同意、retention 续期、新权限或入口；同代次接触 pending 仍整批拒绝，不称完整 mixed split。

7FD／#607 的 0141 只增加一个 STABLE 私有读取函数，原样组合 0129 接触处置计划与 0137 项目关系处置计划。两份 known-source JSON 须一致，精确四键结果以复合 metadata 指纹绑定；不展平候选，不自动补关系或选择当前值。READ ONLY 可执行，旧函数与事实不改；旧 snapshot 不保留下一次调用的范围、期限或 mixed writer 资格，无新表、FK、权限或生产入口。

7FE／#611 的 0142 为所有受影响原项目关系已存在的批次增加混合原子确认。两个原应用段抽成共享私有 helper，单类入口保持原校验与终结合同；混合入口共同验证两份原生计划，再应用接触与项目事实。两类 request 共用最终 manifest、context 和确认时间，共同 metadata receipt 绑定完整应用，只调用一次原 end，再消费两类 payload。新的窄证明分支不放宽旧项目 proof；缺关系、漂移、失去资格或任一步失败均全回滚。首版不包含混合项目进入、其他未知事实类型或生产入口，不能称完整拆分。

7FF／#613 的 0143 在原项目计划明确列出缺关系时，接受精确覆盖的逐槽真实进入确认。旧 0140 初始化段抽出共用，先完整预锁接触／子命令、代次、全部相关对象／分配和已有关系，再建立真实初始进入；其他缺失关联仍拒绝。初始化后重算共同和两类计划，以内部指纹委托未改的 0142，外层 origins 证明真实进入与内层共同回执。精确重放只核对 metadata 并返回原回执，不改变普通 writer，不开放生产或其他未知事实类型。

### 5.7 组织治理与生命周期

| ID | 需求 |
| --- | --- |
| `ORG-001` | 组织默认私有；用户只能接受定向邀请，或提交加入申请并获批后入组。 |
| `ORG-002` | 定向邀请绑定指定邮箱或账号，只用一次并在七天后失效；可转发加入链接只创建待审批申请。 |
| `ORG-003` | 每个组织始终至少有一位有效所有者；唯一所有者退出或删除账号前必须转让所有权或删除组织。 |
| `ORG-004` | 组织删除后进入三十天可恢复只读期；期满清除组织业务数据，只保留不含业务内容的最小删除审计。 |
| `ORG-005` | 账号删除也有三十天恢复期；期满清除身份、个人空间、个人反思和成员关系，组织历史事实以不可反查的“已删除成员”保留。 |
| `ORG-006` | 完成邮箱验证的用户可以自助创建组织并成为首位所有者；平台可实施配额、停用和反滥用，但不把组织创建变成人工审批流程。 |
| `ORG-007` | 组织创建必须在一个 PostgreSQL transaction 中原子建立 organization workspace、创建者 membership、首位 active owner、幂等 request claim 和不含组织名称的创建审计；失败不得留下部分组织。 |
| `ORG-008` | owner 使用独立于项目 capability 的追加式 temporal assignment，并从同组织的有效 membership 取得归属；owner 不自动获得项目成员关系、管理报告、异常读取或 PII 权限。 |
| `ORG-009` | 首次 owner transfer 执行只允许当前 owner 把所有权责任 handoff 给同组织已有的 active membership。actor 必须由 trusted exact identity 解析，并在锁后仍是 active app user、该组织 active member 和 current owner；不得复用 Slice 7A 的组织创建资格。target 使用同组织现有 `organization_membership_id`，membership 与 app user 在锁后仍 active，parent 结束点为 null；首次新 grant 还要求 parent 开始点不晚于 handoff 写入时间。transfer 不隐式建立 membership、接受 invitation／application 或改变 capability；target 已是 current owner（包括 actor 等于 target）仍返回固定 conflict。 |
| `ORG-010` | owner handoff 使用同一不可变 transaction timestamp 写入，锁后另用墙钟确认当前授权；实际关闭 actor owner assignment 前，其开始点必须严格早于写入时间。先追加 target owner assignment，再结束 actor 当前 assignment；其他 current owners 保持不变。首次执行依次取得 request lock、按 UUID 排序的 actor／target app-user row locks、organization governance lock 和按 UUID 排序的 membership locks，并在锁后重读事实。exact replay 只继续锁定并重读 active actor row，不重做 FIRST 区间资格。 |
| `ORG-011` | transfer 使用独立 request UUID claim、lock 和 tombstone family。相同 request、workspace、actor 与 target 必须精确重放原 receipt，不重新要求 actor current-owner 或 target not-owner；actor、workspace 或 target 漂移、actor 去关联和 transfer tombstone 必须返回固定 idempotency conflict。终结清除保留只含 family 与 request UUID 的 tombstone。 |
| `ORG-012` | transfer 的数据库 result row、SQLSTATE／message、Backend code、value-free audit allowlist 和 deletion boundary 必须固定。未知 SQLSTATE、constraint、parser 或 adapter 错误统一 unavailable。`deletion_pending`／`deleted` actor 或 target 不能开始新 transfer；组织删除恢复期冻结新 claim，live exact replay 只读。 |
| `ORG-013` | 定向账号邀请只允许组织当前 active owner 发起，并且只面向已有 active 账号。target 是不可信的 opaque internal `app_user_id` selector；锁后必须确认 target 不是 inviter、不是该组织当前成员且账号仍 active。首版不新增或猜测成员管理 capability，不实现 revoke；接受者只能是绑定 target 账号。 |
| `ORG-014` | 邀请创建和接受分别通过 exact `(issuer, subject)` identity bridge 解析当前 actor，不 trim、normalize、bootstrap 或复用 Slice 7A 创建资格。`invitation_id` 是 invitation selector、创建幂等键和 request-lock key；claim、advisory lock 与 tombstone 使用独立的 `organization-directed-account-invitation:v1` family。 |
| `ORG-015` | claim 只保存 invitation、workspace、可去关联的 inviter／target internal user、issued／expiry 和可空 acceptance／membership 字段；expiry 固定为 issued 后连续 168 小时。exact identity 仍须解析 active actor；随后创建与接受 replay 先于 owner、membership、expiry 或 recovery 状态检查。漂移或 tombstone 返回 conflict，账号引用去关联后统一 forbidden；接受成功只原子建立一条 organization membership，不建立 project membership、capability 或 owner assignment。 |
| `ORG-016` | 首次创建／接受使用 request lock、按 UUID 排序的受影响 app-user row locks、organization governance lock、按 UUID 排序的 membership locks，并在锁后重读 claim、tombstone、账号、workspace 和 membership。四个 operation-specific bridge／writer 使用 `VOLATILE SECURITY DEFINER`、`pg_catalog` search path、受控 owner 和最小 ACL；固定 result、SQLSTATE／message、Backend code 与 JSON／`no-store` 传输合同。 |
| `ORG-017` | invitation audit 追加且不可变，只保存固定 event、contract、invitation、workspace、接受后的 membership 与数据库时间；创建／接受回执、全部失败响应、失败审计和结构化日志不得保存身份、邮箱、名称、token、请求原文或数据库原文。绑定收件人的组织名称预览仅按 ORG-021 例外开放。组织恢复期冻结新 claim，终结清除按 ADR-0186 的当前全局 family 顺序取锁，先留 family／UUID tombstone；本票不实现 purge writer。 |
| `ORG-018` | 当前账号的组织目录只列出 active app user 在读取时具有有效组织成员关系、且未删除的 organization workspace 名称和标识；包含尚无项目的组织，空列表正常，同名组织不合并。目录不授予项目、owner 或 capability，不成为全 App 搜索、成员或恢复期目录。 |
| `ORG-019` | 无下游关系成员可自助结束本人当前、尚未安排结束的组织 membership。首次执行在锁后确认 active exact identity、未删除组织、无仍有效或未来有效 owner assignment、无该 membership 的任何项目成员历史、无本人在本组织未结束的对象分配；否则整体 forbidden。不级联关闭权限或清除缓存，不冒充完整组织退出。 |
| `ORG-020` | self-leave 使用独立 `organization-membership-self-leave:v1` claim、request lock、tombstone 和 value-free audit；request → actor row → governance → membership 锁后取一次数据库时间用于授权、membership end、claim、audit 与 receipt。相同 request、active actor、workspace 精确重放旧结果，重新入组后旧请求不得结束新 membership。drift、去关联或同 family tombstone 固定 conflict；runtime 仅可执行 exact identity bridge。 |
| `ORG-021` | 只有 active 的绑定 target，才能按已知 invitation UUID 预览未接受、未过期且组织可加入的邀请名称与有效期。预览不列出 workspace、成员、inviter、target 或权限，不修改数据，不缓存，不保留接受资格；未知、错误收件人、过期、已接受、去关联、已有当前 membership 或恢复期一律 forbidden。接受仍按 ORG-013–ORG-017 锁后重验。 |
| `ORG-022` | 组织写入意图绑定发起时的同一次登录。token 等待、HTTP、一次 401 刷新及重试期间，换账号、注销再登录、身份流失效或 gateway close 均阻止旧请求继续发出或交付结果；不借新账号凭据延续旧意图。已发送请求不承诺撤销服务端事实，Backend 仍独立检查实际 bearer actor 的权限。 |
| `ORG-023` | 已登录用户可以从当前 trusted session context 查看并显式复制本人的内部 `app_user_id`，用于定向邀请的收件人编号交换。页面不得借此读取其他账号、external subject 或邮箱；登录失效或账号切换后须立即隐藏旧编号。该编号只是不透明 selector，不授予目录、成员或权限读取能力。 |
| `ORG-024` | 可分享加入链接只允许组织当前 active owner 通过 exact identity 创建。`link_id` 是 opaque selector、创建幂等键和 `organization-shareable-join-link:v1` family 的 request-lock key；每条 link 从数据库签发时间起连续 168 小时有效。链接不绑定收件人、不是身份凭证，也不直接建立 membership。 |
| `ORG-025` | 任一 active 账号只有持有已知 link UUID 时，才能在线预览尚有效、未处于恢复期的 organization 原名称与 link expiry。预览不开放搜索、列表、成员、owner、创建者或权限资料，不写 claim／audit，也不保留提交资格；link 创建者引用之后去关联不撤销仍有效 link。 |
| `ORG-026` | 非该组织 current member 的 active exact actor 可按有效 link 提交加入申请。`application_id` 使用独立 `organization-shareable-join-application:v1` family；同 actor／link 永久只认首个 application ID，相同 ID 精确重放原 receipt，换 ID 固定 conflict。申请从提交时间起独立有效 168 小时，link 随后到期不使申请提前失效。 |
| `ORG-027` | 组织当前 active owner 可按已知 organization 与 application UUID 批准仍待处理且未过期的申请。首次批准还须锁后确认 applicant 仍 active 且不是 current member，再原子追加一条 organization membership 并记录 approval；它不建立 project membership、owner assignment 或 capability。已批准申请只向重放时仍合格的任一 current owner 返回同一历史 receipt，不把原 approver 身份或 applicant 后来的状态当作重放授权。 |
| `ORG-028` | 首次创建 link 使用 link request → actor row → governance → actor membership 锁；提交使用 link request → application request → applicant row → governance → applicant membership 锁；批准使用 application request → approver／applicant rows（UUID 排序）→ governance → applicant membership 锁，不反向取得 link lock。每条首次写路径在全部锁后重读事实，并以一次 `clock_timestamp()` 同时判断资格、生成时间、写 claim／membership／audit 与返回 receipt。 |
| `ORG-029` | link 与 application claim 只保存操作所需 opaque UUID、可去关联 creator／applicant 引用和有限时间，不保存 approver；audit 追加不可变且不保存 actor、名称、身份、token、请求原文或自由文本。恢复期冻结首次创建、提交和批准，只允许合格的只读精确重放；终结清除按 ADR-0186 的当前全局 family 顺序取锁并先留 tombstone，既有六个 family 的相对顺序不变。PUBLIC 不得执行或直写，runtime 只获 exact-identity bridge／preview 的最小 EXECUTE。 |
| `ORG-030` | 组织 current active owner 可以明确把同组织已有 active membership 安排到同组织 active project，仅追加默认推广者 project membership。owner 可明确安排自己，但所有权不自动建立项目成员关系；不建立组织成员、owner assignment、管理 capability、推广对象分配或 PII 权限。 |
| `ORG-031` | 普通项目安排的 actor 来自 trusted exact identity；workspace、project、target membership 是不可信 UUID selectors，锁后重验。客户端不提交 actor、target app user、角色、capability 或时间，不提供账号／成员搜索。新 membership 用单一锁后墙钟立即生效，结束点沿用 parent bound；不延长父关系、不复活历史，当前或未来重叠区间统一 forbidden。 |
| `ORG-032` | 安排使用独立 `organization-project-membership-assignment:v1` request／claim／tombstone family。相同 active actor／request／workspace／project／target 精确重放原七字段历史 receipt，不重新要求 current owner，不重复写入；其他 actor 或 actor 去关联 forbidden，同 actor selectors drift 或 tombstone conflict。claim 不可改绑，tombstone 只有固定 family 与 UUID。 |
| `ORG-033` | 首次安排依 request → sorted actor／target user rows → governance → sorted org-membership locks → target project-membership lock → 0073 既有 project status fence 取锁，并重读全部事实后原子写 membership／claim／audit。private writer 首先验证 READ COMMITTED；其他隔离模式以固定 0A000 失败关闭。不取额外 project row lock、不新增 status trigger 或配置写入，归档与安排必须线性化。 |
| `ORG-034` | 安排只开放 operation-specific exact-identity bridge；runtime 无 private writer／schema 或表直读写权。SQL 七字段 row、稳定错误、value-free audit 和 active-actor historical replay 按 ADR-0186 固定。恢复期禁止首次安排，终结治理在六个既有 family 后追加 assignment family 并先留 tombstone；具体删除／恢复／purge 与受控 DELETE 例外另票交付。 |
| `ORG-035` | 组织待审批申请目录只向读取快照中的 current active owner 开放，以 exact identity、active user、有效组织 membership/owner 与未删除 workspace 在同一 query snapshot 授权。只调用一次数据库墙钟；未知、错误组织、恢复期或不合格 actor 统一 forbidden，合法 owner 空目录正常。目录不保留批准资格。 |
| `ORG-036` | 目录 pending 只按 approval 两字段为空及 observation 严格早于 application expiry 推导；不额外过滤 inactive、去关联或已入组 applicant，不重验 link/creator。只列最早 20 项，submitted/application UUID 升序，无 cursor/total，不宣称完整队列或有界扫描成本。root/item 与时间精度按 ADR-0187 固定，不返回申请人、资料、成员或批准字段。 |
| `ORG-037` | 目录只开放 operation-specific identity reader，runtime 仅获 EXECUTE，不新增 writer/audit/fence 或底表权限。选择记录只预填既有审批窗口，仍须原渠道核对与明确批准；0094 的锁后判权、固定重试及历史 receipt 不变。会话失效或 ABA 清空并隔离迟到结果，结果不持久化、不自动复制/批准/切项目。 |
| `ORG-038` | 定向账号邀请接受成功后保留窗口，显示既有五字段历史 receipt，含组织 membership UUID 与接受 UTC。历史记录不证明当前 membership，不自动加入项目或授予项目能力；关闭、Back 或 Escape 返回同一 receipt，使原父目录只重新读取一次。换号、会话失效或 ABA 清空并隔离迟到结果；保留原固定邀请重试与 uncertain 退出确认，不新增 reader、资料、缓存或共享资源所有权。 |
| `ORG-039` | 批准成功历史回执可主动进入既有普通项目安排窗口，固定回执中的组织及 organization membership UUID，目标只读；用户仍输入已知 project UUID、本地核对并独立明确提交。手工批准与待审批目录两条入口借用同一 App-owned assignment gateway，不自动安排、复制、重读或切项目。历史批准不保留安排资格，既有 writer 独立锁后重验；子窗关闭保留原批准回执，父子会话失效／ABA及迟到结果不能复活旧内容。原手工目标入口、独立 request／unknown fixed retry及借用资源所有权不变。 |
| `ORG-040` | 组织创建、我的组织目录、定向邀请创建、分享链接创建、加入申请提交、负责人交接及退出组织窗口在借用 AppSession 的事件流结束时，沿原会话失效路径退役：清除旧目录、选择与历史回执，隔离迟到成功，不返回旧账号成功或触发旧父目录重读。流结束不等于业务失败；既有 unknown／停止重试确认与同账号换项目语义保留。窗口仍不关闭借用会话或 gateway。 |
| `ORG-041` | 任一组织 current active owner 都可以提交该组织的删除申请，或在恢复窗口内按已知 workspace 与当前 `deletion_request_id` 申请恢复；actor 必须由 trusted exact identity 在锁后解析并仍是 current active owner，不要求是原申请人，也不接受客户端自报 owner、名称或时间。恢复必须锁后确认 cycle selector 仍指向当前 `deletion_pending` attempt，上一轮迟到请求不能恢复下一轮删除。 |
| `ORG-042` | 首次删除申请时间由数据库 UTC 写入，恢复窗口固定为 `[first_requested_at_utc, first_requested_at_utc + 720 hours)` 半开区间。deadline 只由首次申请确定，后续重放、换 owner 或恢复失败不得重置、缩短或延长它。 |
| `ORG-043` | 生命周期状态必须固定为 `active`、`deletion_pending`、`restored`、`purge_due`、`purging`、`purge_failed` 和 `purged`。首次申请从 `active` 进入 `deletion_pending`；窗口内成功恢复进入 `restored`，该次 lifecycle attempt 终止且运行权限等同 `active`。以后再次删除必须使用新的 request、claim 和恢复窗口。窗口期满进入 `purge_due`；受控清除依次进入 `purging`、`purged`，失败进入 `purge_failed`。后四种状态均不可访问，`purged` 只由墓碑证明。状态转换必须在组织治理锁后重读，未知状态或非法转换统一失败关闭。 |
| `ORG-044` | 删除与恢复各使用独立 request UUID claim；恢复 claim 另绑定目标 `deletion_request_id`。仍存活且 lifecycle 状态匹配的 claim，只有相同 request、workspace、operation、actor 与 deletion cycle 才能精确重放原 receipt；任一绑定或状态漂移返回固定 conflict。exact replay 不重新授权首次资格，也不改变首次申请时间或 deadline。终结后同 UUID 只能命中 value-free tombstone 并返回 conflict，不能为重放保留业务 receipt。 |
| `ORG-045` | `deletion_pending` 恢复期冻结新的普通组织治理／业务 claim、成员／owner／项目安排和 capability 变化；只保留 live exact replay、窗口内首次恢复 writer 及其 claim／状态变更、既有管理报告读取及必要 value-free access audit 这些受控例外。恢复成功前不得以其他写入改变待清除组织的业务事实。 |
| `ORG-046` | `deletion_pending`、`purge_due`、`purging`、`purge_failed` 和 `purged` 组织从普通组织目录隐藏；恢复目录是有界 owner-only 窄目录，只列出读取时 actor 仍是 current active owner 的可恢复组织，并返回 workspace UUID、当前 opaque `deletion_request_id`、原显示名、effective time、deadline 和 status。该 selector 只绑定恢复意图，不是长期资格；目录不提供全局搜索、成员／项目枚举、资料或权限浏览。 |
| `ORG-047` | 当数据库 UTC 到达或超过 deadline 后，组织不可恢复，状态只能进入 `purge_due` 及其终结路径；任何恢复 request、旧 live claim 或普通目录读取都不得重新开放组织或延长期限。`purged` 只由墓碑证明，不由业务目录返回。 |
| `ORG-048` | 终结 purge 只能通过受控 immutable-delete 例外执行；资格、锁、约束、存储或清除任一步失败都必须使业务清除事务整体回滚，不得留下部分清除。回滚后，独立最小生命周期事务可记录不含底层原文或业务内容的 `purge_failed`；只有受控 finalizer 可重试，不能恢复组织。终结后只保留最小 value-free tombstone（仅防重放所需的 family、request UUID 与 `purge_completed_at_utc`），不保留组织名称、成员、报告、PII 或数据库原文。 |
| `ORG-049` | 删除申请入口只向资格读取快照中的 current active owner 显示。独立 exact-identity reader 仅返回未删除、lifecycle current 不存在或为 restored 的组织 workspace UUID；普通目录合同不增加 owner 标志。Flutter 与当前普通目录按 UUID 取交集，资格读取失败时隐藏入口并可重读，不保存长期授权。POST 仍锁后重验；当前成员但非 owner 不显示入口，避免其在首次拒绝前清除离线资料。 |
| `ORG-050` | 账号删除申请的私有核心只接受可信内部 app_user_id 本人的 active 账号。锁后数据库墙钟固定 effective time 与晚连续 720 小时的 deadline；申请只把账号置为 deletion_pending，不删除业务数据或结束原关系。恢复窗口为半开区间，截止点本身不能恢复，不使用客户端时间或事务开始时间。 |
| `ORG-051` | 账号申请与恢复使用独立于组织的 request family。申请 UUID 同时是 opaque deletion cycle；恢复显式绑定当前 cycle。申请重放仅限该 actor 的当前未到期 pending cycle；恢复重放仅限该 actor 的当前 restored cycle 且账号 active，可返回原期限之前已完成的 receipt。精确重放不写事实、不延长期限；旧 cycle、selector／actor 漂移或去关联均 conflict，不能复活或撤销下一轮。 |
| `ORG-052` | 两个账号 writer 只允许 READ COMMITTED，在授权、锁和写入前拒绝其他隔离模式。锁序是本操作 request、本人 user row、本人所有历史组织 membership 涉及的 governance UUID 升序；锁后重读状态、current 与原申请 receipt。不反向锁其他 owner 的 user row，不补造缺失生命周期。 |
| `ORG-053` | 首次账号申请在改变状态前，须证明所有相关、仍物理存在的组织都有另一位 current active owner，包括组织删除恢复期。既有 deferred owner 不变量继续生效。恢复只把当前未到期 pending 账号变回 active，不重新创建、延长或复活 membership、owner、capability、跟进分配，也不撤回组织删除。 |
| `ORG-054` | 账号 current、申请／恢复 claim 与 audit 使用 typed private 存储。claims 追加不可变，仅未来终结删除可解除 actor 引用；audit 不含 actor、外部身份、组织、业务值或自由文本。状态、claim 或 audit 任一步失败均整笔回滚。迁移遇到无来源 pending 账号须失败，不回填申请时间；既有 deleted 账号保留且不能申请／恢复。 |
| `ORG-055` | 0133 账号核心的 PUBLIC／runtime 权限保持关闭，不增加外部身份 bridge、Backend、HTTP、UI、scheduler 或生产部署。普通 writer 与 bootstrap 不变；现有 active-user 拒绝不等于所有旧业务入口的并发冻结证明。外部认证身份、期满个人数据、组织作者不可反查去关联、本地缓存与终结 claims 的清除另行交付。 |
| `ORG-056` | 账号期满的历史贡献来源去关联仅接受本人当前 pending deletion cycle；锁后证明账号、current 与原申请 actor／时间／720 小时期限完全一致，数据库时刻达到 deadline 本身即可执行，期限前、旧 cycle 或来源矛盾拒绝。 |
| `ORG-057` | 去关联覆盖 actor 为本人或 source 仍属于本人个人空间的 preview／confirmation 及其关联闭包，只把两列引用解除为 null。单边合法去关联可继续；actor／source ownership 或 preview／confirmation／copy 目标矛盾整批拒绝，核心副本、个人原记录和其他事实逐值保留。 |
| `ORG-058` | 私有去关联使用 cycle lock、全部 confirmation request UUID 升序、本人 user row、组织 governance UUID 升序；锁后重收集，不得补取晚到 request 锁。新 request／组织范围零写要求重试，组织 purge 导致的范围缩小可接受。所有写入与只含 cycle／时间的不可变 completion 原子提交，空范围与精确重放有固定结果。 |
| `ORG-059` | 来源去关联不标记账号 deleted，不替换原生组织作者，不改 contributor 统计，不删除个人数据或成员关系；PUBLIC／runtime 封闭，无 Backend／HTTP／UI、scheduler 或生产入口，不能据此称 ORG-005 或全部作者匿名化完成。 |

#### 私人计划与提醒的账号期满处理（#785）

`ORG-060`　计划与提醒在账号申请删除后冻结，恢复后可读取原数据及重放原请求。保存与申请通过同一账号行串行。只有当前仍在等待删除、申请凭据一致且已到 720 小时截止点的账号，才允许可信内部调用清除本人个人空间内的计划、提醒和全部版本。账号、空间或项目归属矛盾时整批拒绝。保留他人的版本、组织事实及原账号状态，设备通知另验。

`TEST-219`／`MANUAL-208`　从 0218 已接受的恢复期写入升级，验证原文不变、冻结、锁等待、恢复重放、旧周期拒绝、失败回滚和期满重放。见 [ADR-0214](adr/0214-due-account-planning.md)。


#### 私有草稿与同步副本（#787）

`ORG-061`　恢复期不接受草稿指令或同步拉取，账号恢复后原游标和回执继续有效。仅当前已到期周期可原子清除本人的个人草稿、关联升级稿、软删除历史、草稿事件及由游标证实的已接受回执。归属证据矛盾时拒绝整批操作。没有游标的回执留给账号终结阶段，不能按文本 ID 扩大删除范围。

`TEST-220`／`MANUAL-209`　真实 0219 旧库在恢复期接受了删除指令。0220 保留既有历史，覆盖四条写入路径、两条拉取路径、同名对象、恢复重放、错误回执、失败回滚和期满重放。见 [ADR-0215](adr/0215-expire-private-draft-copies.md)。


#### 恢复期的接触同步（#789）

`ORG-062`　接触尝试、提交、更正、作废和解决冲突的数据库入口，在新写入及历史重放前核对账号仍有效。与 0133 申请或恢复在账号行上串行。等待删除时沿用 `forbidden / project_forbidden`，不返回游标或新增失败回执。冲突详情在同一读取快照内核对账号状态。恢复后原冲突、历史事实和原游标继续有效。

`TEST-221`／`MANUAL-210`　用已填充的 0220 旧库验证未解决冲突和既有回执，覆盖十三个现有命令入口、恢复重放、混合拆分写回及两种并发先后顺序。当前步骤不清除接触。


#### 普通个人接触的期满清除（#791）

`ORG-063`　期满账号的私有清除以本人个人空间和项目为准。组织事实、其他账号、已确认的组织核心副本与无归属证据的回执不动。草稿副本、贡献来源或合并依赖未解除，或来源证据矛盾时，整批拒绝。普通接触、尝试、修订、关联、冲突、地点来源、异常映射和可证明归属的本库副本随完成记录原子提交。

`TEST-222`／`MANUAL-211`　真实 0221 升级保留存量。合成案例含同一作者的组织事实、历史贡献副本、他人接触、关联尝试、未决冲突、两个地点来源、异常映射以及无游标回执。验证保留范围、失败回滚、普通不可变约束及重放。见 [ADR-0216](adr/0216-expire-personal-contact-history.md)。


#### 普通个人空间终结（#795）

`ORG-064`　账号当前周期到期后，可信内部事务可依次解除贡献来源，清理计划、提醒、私人草稿和普通接触，再按所属个人空间清理问卷版本、发布和兼容事件、当前项目选择、项目及空间。不同归属、未支持的对象或残余依赖会使本次操作整体回滚。账号和外部身份仍处于后续治理范围，组织事实与他人数据保留。

`TEST-223`／`MANUAL-212`　0222 旧库升级保留多项目、版本、指标、接触和贡献记录。验证已发布问卷在等待删除时不可读，失败回滚跨越全部内部步骤，并发调用返回同一完成凭据。见 [ADR-0217](adr/0217-due-personal-workspace.md)。


#### 个人空间内的普通推广对象（#797）

`ORG-065`　当前账号删除周期到期后，同一空间清除事务还应移除本人普通推广对象，以及对应的创建、访问、跟进、保留历史、项目关系与冲突、个人与机构关系、阶段别名和保留策略。成员、对象、项目或关系端点归属矛盾，存在合并及未支持的审计或调度依赖时，整笔拒绝。

`TEST-224`／`MANUAL-213`　用有存量数据的 0223 验证原先拒绝的对象在升级后可清除，覆盖其他账号同名请求、跨项目关系、末步失败、精确凭据、并发重放及组织保留。见 [ADR-0218](adr/0218-due-personal-targets.md)。

#### 账号期满时解除组织治理请求的本人引用（#798）

`ORG-066`　私有数据库只允许把当前到期账号在组织创建、定向邀请、所有权转让、自行退出、分享链接、加入申请、项目分配、组织删除与恢复请求中的直接引用置空。另一方、请求标识、审批、成员关系、审计和组织业务事实保持原样。按组织清除的请求锁顺序取得锁，随后锁账号、组织及成员并重读受影响请求。集合变化时回滚后重新收集，禁止未持锁的写入。

`TEST-225`／`MANUAL-214`　0224 存量升级保留全部历史。覆盖同一账号在不同组织及邀请两端、两类请求使用同一个 UUID、恢复后重新申请、并发新增邀请、末步失败与回执重放。仅此步骤完成不代表已撤销成员关系或已解除组织业务作者。见 [ADR-0219](adr/0219-unlink-due-account-governance-claims.md)。

#### 账号期满结束开放的成员和权限区间（#801）

`ORG-067`　当前删除周期到期后，先解除治理请求的本人引用，再在同一治理事务以同一时刻结束本人开放的报告能力授权、项目成员、所有者和组织成员身份。保留其他成员、已经结束的历史和组织事实。每个尚存组织仍须有有效所有者。事务开始早于截止点、尚未开始的区间或预定在未来结束的区间均拒绝，回滚本次调用产生的全部变更。

`TEST-226`／`MANUAL-215`　用 0225 的多组织历史测试升级、其他账号与已结束授权保留、仍需所有者、跨截止点等待及并发重放。只关闭关系的有效期，成员标识与业务作者的去关联仍须另行处理。见 [ADR-0220](adr/0220-end-due-account-memberships.md)。

#### 个人空间与成员关系的同一次到期处理（#803）

`ORG-068`　可信内部事务先统一锁定本周期、九类治理请求和贡献确认，再锁账号及全部相关组织。重读发现请求或组织集合变化时整笔回滚重试。一个事务内结束开放的成员关系并清除支持的个人空间，任一环节失败撤销本次调用产生的全部变更。已经独立完成的一侧保留原凭据。返回当前删除周期、个人空间清除时间和成员关系结束时间。账号和外部身份仍保留。

`TEST-227`／`MANUAL-216`　真实 0226 升级保留原数据。验证不同请求的锁序、等待期间新增确认、任一侧已有回执、并发重试、未支持依赖和末步失败回滚。组织贡献副本和他人数据不变。见 [ADR-0221](adr/0221-coordinate-account-expiry.md)。

#### 已删除作者身份键的组织隔离证明（私有设计）

`TEST-228`　回滚式临时模拟表证明期满作者每组织随机 UUID、组织内跨项目同键、不同作者和跨组织异键；修订者语义独立，丢弃临时映射后重试复用已保留键。调用真实 contact-session 隐私函数验证报告保护结果保持不变，并证明统一匿名号与每接触随机号各自造成阈值误判。见 [ADR-0222](adr/0222-organization-scoped-random-author-identifiers-after-account-deletion.md)。该证明不代表全库匿名化；成员、快照、历史来源及其他关联仍须盘点。无生产迁移或 writer。

#### 期满账号的组织历史引用（私有数据库）

`TEST-229`　对当前已到期的删除请求，[按组织分别统计本人创作的接触和本人编辑的修订](research/account-deletion-readiness.md#期满后仍有多少组织历史引用)。交叉修订不重计接触，不遗漏只有修订的组织。排除个人空间，拒绝未到期和过时请求。真实 0227 升级保留历史，不开放 runtime 调用。

`TEST-230`　[按组织和角色统计共享跟进引用](research/account-deletion-readiness.md#共享跟进仍保留的账号引用)。分开统计未结束与历史分配、分配人、对象创建者、创建请求、访问事件、项目关系建立人、当前更新人和历次修订者。保留一人多角色，不返回正文，不授予 runtime。以真实 0229 升级核对数据保留和查询结果。

`TEST-231`　到期账号的组织跟进分配仅结束本人仍开放的受分配记录。使用回滚夹具核对当前周期、重复执行、末步失败、历史分配和其他成员不变。

`TEST-232`　在隔离的 PostgreSQL 回滚事务中演练[组织接触作者去关联](adr/0222-organization-scoped-random-author-identifiers-after-account-deletion.md)。同一组织跨项目复用随机键，跨组织隔离。到期前、过时请求和未能一并处理的修订冲突均不得留下部分结果。核对五类报告、个人空间与修订者保留、重试及回滚后的列权限。仅验证合成数据，不改变持久表。

#### Slice 7B Spec：固定组织原子创建与首位所有者合同

7B 接续 Slice 7A 的 request-scoped 身份资格，但不把 Auth user object 或邮箱确认事实写入业务数据库。
未来 Backend 只把已验证的 exact `issuer` 和 `subject`、UUID request ID 与 display name 交给
`app_data.create_organization_for_identity_v1`。该 `SECURITY DEFINER` bridge 只映射既有 active internal user，不做 trim、bootstrap 或身份修复。
它再调用仅接收 trusted internal user、request ID 和 display name 的 `app_private.create_organization_v1`。
bridge 要求 issuer 与 subject 非 null 且 `btrim` 后非空，并把原值 `char_length` 分别限制为 2048 和 512。
bridge 和 private writer 都是 `VOLATILE SECURITY DEFINER`，并固定 `search_path = pg_catalog`。
两者的 owner 与现有 private organization membership validator 相同，且不能是 runtime 或普通 writer role。
`PUBLIC` 不得执行任一函数。runtime 只有 bridge `EXECUTE`，无 identity、owner、membership、claim、audit 表或 private function 权限。
HTTP body 不能提供 issuer、subject、internal user、workspace、membership、owner、project、capability、时间或 audit 字段。

owner 使用独立、追加式的 temporal assignment，并且只引用同一组织的 organization membership。assignment 和 membership 都使用 `[active_from_utc, inactive_from_utc)`；起点和非空终点必须是有限 `timestamptz`，终点必须晚于起点。assignment 的范围必须被 membership 包含，同一 membership 的 assignment 不得重叠。只能使用数据库当前时间立即授予或结束 owner，不接受未来时间。owner 不自动创建 project membership，也不能推导任何项目 capability、管理报告访问、异常读取或 PII 权限。

除终结清除外，任意治理 transaction 提交时，每个物理存在的 organization workspace 都必须至少保有一位当前 owner。
当前 owner 要求 assignment 和 membership 当前有效，且对应 `app_user.status = 'active'`。
三十天组织删除恢复期仍保留 owner、membership、claim 和 creation audit。
仅终结清除 transaction 可以连同 workspace 物理清除这些业务记录，并只留 `ORG-004` 的最小删除审计。
后续 DB 必须用 `DEFERRABLE INITIALLY DEFERRED` constraint triggers 在 transaction 结束时检查 workspace、membership、owner assignment 和 app user 状态变更。
它还必须撤销普通 runtime 对相关表的直接写权。migration 如发现已有组织无可证明的当前 owner，必须失败回滚，不自动指定或隔离。

唯一 owner 的 assignment、membership 或账号不能单独结束。owner 转让必须在同一 transaction 中先授予另一位有效 owner，再结束旧 assignment。`deletion_pending` 账号不计作当前 owner；唯一 owner 的账号删除申请必须在改变账号状态前失败，即使组织正在恢复期也不例外。多 owner 组织可让某个 owner 进入账号恢复期；其 assignment 保留但暂不计作当前 owner，账号恢复 active 后重新生效。
账号终结删除必须在同一 governance transaction 中使用同一时间结束该用户的 active owner assignments 和 memberships，然后才清除账号。
该账号已在 `deletion_pending` 恢复期内，因此其 creation claim 集合不再增长。
终结删除先按 UUID 取这些 claim 的 request locks，再取 user row 和 organization governance locks。

创建 transaction 只调用一次 `transaction_timestamp()`。
它把该值显式写入 organization workspace、创建者 membership、首位 owner assignment、request claim 和 creation audit。
display name 的 canonical 形式是 PostgreSQL `btrim` 只去掉两端 U+0020 后的原文本。
`char_length` 必须在 1 至 120 之间，且不得含 U+0000 到 U+001F 或 U+007F 到 U+009F。
此外，canonical name 必须至少有一个不属于 Unicode `White_Space` 的字符，且不能只含 U+200B、U+200C、U+200D、U+2060 或 U+FEFF 这类零宽字符。
canonical name 原样存入 workspace 和 private claim。
服务不做 Unicode normalization、大小写折叠、唯一性检查或相似名称合并。

request UUID 是组织创建命名空间的单列唯一键，不能与 actor 组成联合唯一键。
private claim 只保存 `request_id`、可置空且 `ON DELETE SET NULL` 的 `actor_app_user_id`、`canonical_display_name`、
workspace／membership／owner assignment ID 和单一 `created_at_utc`。
相同 request、actor 和 canonical name 精确重放返回原结果，不追加第二条成功 audit。

actor 或 name 漂移返回 conflict，不创建部分记录。
claim 不是 owner 历史。它的 immutable trigger 只允许账号终结删除将 actor 从非空改为 null，并拒绝其他更改。
去关联后，该 request 对任何 actor 均冲突。

组织终结清除时，最小删除审计保留原 request UUID 作为 value-free idempotency tombstone，然后才删除含 actor、name 和业务 ID 的 claim。后续创建在同一 request lock 内检查 live claim 和 tombstone；任何已保留 UUID 均返回 conflict。因此新创建意图必须使用新 UUID。

创建路径先取 `hashtextextended('organization-creation-request:' || request_id::text, 0)` transaction advisory lock 并检查 claim 与 tombstone。
它再以 `FOR UPDATE` 锁定 active actor row。初次请求生成 workspace UUID 后，它取
`hashtextextended('organization-governance:' || workspace_id::text, 0)` transaction advisory lock。
最后由现有 membership 约束取 `organization-membership:<workspace>:<user>` lock。
带 request UUID 的后续路径先取 request lock。
多用户／多组织治理再按 UUID 排序取 user row locks，按 UUID 排序取 organization governance locks，
然后遵循 organization membership、project membership、capability 的既有顺序。owner 转让、membership 结束和账号删除不得反向取锁。

任何可改变当前 owner 集合的路径都必须在写入前取得所有受影响 organization governance locks。
这包括 owner 授予或结束、membership 写入或结束、app user 状态变更、账号删除和组织清除。
账号状态路径在 user row lock 后收集受影响组织，按 UUID 取锁，然后重新读取 owner 集合。
deferred trigger 只检查事务末状态，不替代这个并发 fence。

组织终结清除先读取不可变的 creation request UUID，取 request lock，再取 governance lock 和 workspace `FOR UPDATE` row lock。
它在取锁后重新确认 claim 归属与恢复期已结束；claim 缺失或漂移均失败关闭。
它在同一 transaction 中按依赖顺序清除 owner、membership、organization business data、claim、creation audit 和 workspace。
所有组织写入路径都在 governance lock 后重新检查 workspace 仍可治理；因此清除与新 owner 或 membership 写入不能交叉提交。

成功数据库结果是一行固定字段：`creation_contract_id = 'organization-creation:v1'`、`organization_workspace_id` UUID、`organization_membership_id` UUID、`organization_owner_assignment_id` UUID 和 `created_at_utc` `timestamptz`。bridge 和 private writer 都返回这一 exact row，不返回 JSONB。未来 HTTP 成功响应只使用同名字段，时间转为 UTC ISO-8601。

数据库错误只固定以下 SQLSTATE 与 message 组合：

| 位置 | SQLSTATE 与固定 message | Backend 结果 |
| --- | --- | --- |
| bridge 的 null、空白或过长 issuer／subject | `22023 invalid organization creation identity` | `503 organization_creation_unavailable` |
| private writer 的 null request 或非法 name | `22023 invalid organization creation request` | `400 invalid_organization_creation_request` |
| exact identity 未知、inactive，或锁后 actor 非 active | `42501 organization creation forbidden` | `403 organization_creation_forbidden` |
| request 已被不同 actor／name 或 tombstone 使用 | `22023 organization creation idempotency conflict` | `409 organization_creation_conflict` |

`401 unauthenticated` 只来自 Backend JWT／Slice 7A verifier，不由数据库生成。
任何未列出的 SQLSTATE、message、约束、parser 或数据库错误均返回 `503 organization_creation_unavailable`。
未来 HTTP 的成功和失败响应都使用 `Content-Type: application/json; charset=utf-8` 和 `Cache-Control: no-store`。
失败 body 只能是 `{ "error": { "code": "<stable-code>" } }`。

每个首次成功只追加一条 creation audit。
其 allowlist 仅含 event ID、`organization-creation:v1`、request ID、workspace／membership／owner assignment ID 和数据库创建时间。
它不保存直接 actor 引用。
audit、失败响应和结构化日志都不得保存 display name、邮箱、external issuer／subject、token、
Auth user object、provider metadata、自由文本、SQL、数据库消息、堆栈或原始错误。
失败 transaction 不写成功 audit。

7B Spec 只固定产品、数据、锁、幂等、审计和证据边界，不新增 migration、SQL、Backend、HTTP、Flutter 或 Apple 平台行为。后续 DB-only 实现必须用 migration、structural check、rollback fixture、并发、checksum 和 dump／restore 证明原子创建、精确重放、payload drift、零 owner 防护、最小 ACL 和失败回滚；synthetic 证据不代表生产身份、部署端点、真实 PII 清除或真人平台。

#### Slice 7E Spec：固定组织创建 HTTP 合同

7E 的 Issue #298 固定组织创建 HTTP transport contract。Issue #300 按本节、`TEST-063` 和 `MANUAL-053` 实现 Backend handler、store、route、production composition 与 synthetic PostgreSQL integration。

唯一公开入口是 `POST /v1/organizations`，且该 path 不接受 query。
其他 method 或未匹配 path 返回通用 `404 {"error":{"code":"not_found"}}`，不验证身份、读取 body 或调用 store。
命中固定 POST path 后，Backend 必须先严格解析 Bearer credential，再把 token 交给 Slice 7A 的 request-scoped `OrganizationCreationIdentityVerifier`。
verifier 先验证 JWT，再以同一 token 读取 Auth user endpoint。
整个身份和资格检查完成前，不读取或解析 JSON body，不调用 store，也不以 query、body 或 store 结果写业务响应。
认证成功后，带 query 的请求返回 `400 invalid_organization_creation_request`，再进入 body 读取和校验。

认证结果固定如下：缺少或无效身份返回 `401 unauthenticated`；匿名或邮箱未确认返回 `403 organization_creation_forbidden`；provider、配置或未知资格状态不可用返回 `503 organization_creation_unavailable`。Backend 不能以 `SessionContext`、客户端提交的 actor 或 body 字段替代 7A verifier 的 exact identity 与 eligibility。

认证成功后，request body 必须是只含以下两个字段的 JSON object，不能有额外字段：

```json
{
  "request_id": "uuid",
  "display_name": "string"
}
```

`request_id` 必须是 UUID 字符串，并且是 body 中唯一的幂等请求键；不使用 `Idempotency-Key` header、缓存或 actor 与 UUID 的联合键。`display_name` 只在 HTTP 层检查为 string；Backend 不 trim、Unicode normalize、大小写折叠、唯一性预检或名称合并，并把原字符串传给 0084 bridge。body 不能提供 issuer、subject、internal user、workspace、membership、owner、project、capability、时间或 audit 字段。空 body 或非法 JSON 复用既有 `400 invalid_json`；超过既有 1 MiB body 上限复用 `413 payload_too_large`；非 object、缺失字段、额外字段、错误类型或无效 UUID 返回 `400 invalid_organization_creation_request`。

通过请求校验后，Backend 只把 7A 已验证的 exact `issuer`、`subject`、body 中的 `request_id` 和原始 `display_name` 交给 0084 的 `app_data.create_organization_for_identity_v1`。它不传入 `SessionContext`、Auth user object、内部 user／workspace／membership／owner ID、时间或审计值，也不绕过 0084 bridge 直接调用 private writer。handler、adapter 和 store 必须等待一次固定调用完成后才写响应。

首次创建和同一 `request_id`、actor、canonical name 的精确重放都返回 `200`；响应不增加 replay 标记。成功 JSON root 的字段集合必须严格是 0084 的以下五项，不能包含组织名称、身份或内部附加字段：

```json
{
  "creation_contract_id": "organization-creation:v1",
  "organization_workspace_id": "uuid",
  "organization_membership_id": "uuid",
  "organization_owner_assignment_id": "uuid",
  "created_at_utc": "UTC ISO-8601 timestamp"
}
```

0084 的固定错误映射如下；任何未列出的 SQLSTATE、message、约束、parser、result shape 或 adapter 错误都返回 `503 organization_creation_unavailable`：

| 来源 | HTTP 结果 |
| --- | --- |
| `22023 invalid organization creation identity` | `503 organization_creation_unavailable` |
| `22023 invalid organization creation request` | `400 invalid_organization_creation_request` |
| `42501 organization creation forbidden` | `403 organization_creation_forbidden` |
| `22023 organization creation idempotency conflict` | `409 organization_creation_conflict` |

所有成功和失败响应都使用 `Content-Type: application/json; charset=utf-8` 与 `Cache-Control: no-store`。失败 body 只能是 `{ "error": { "code": "<stable-code>" } }`。响应、结构化日志和失败审计不得保存 display name、邮箱、external issuer／subject、access token、Auth user object、provider metadata、SQL、数据库 message、stack、自由文本或原始错误；creation audit 继续遵守 0084 的 value-free allowlist。

Issue #298 是 spec-only 工作单元；Issue #300 随后实现 TypeScript handler、Postgres adapter、真实 HTTP route、production composition 和 synthetic PostgreSQL integration。
实现复用 0084 bridge 与 0085 invariant，不增加 migration、SQL function、Flutter、Drift 或 Apple 平台行为。
handler、adapter、真实 HTTP、production composition、脱敏和 promise-before-response 测试只证明 synthetic 合同，不代表 production identity、部署端点或真人平台。

Issue #302 在上述固定 wire 上增加独立 Flutter typed gateway。gateway 只接收调用方提供的 canonical request UUID 和原始 display name，
通过 `IdentitySession` 取得 Bearer token，并在首次 `401` 后只刷新和重试一次。它严格校验 JSON／`no-store`、五字段 receipt、
稳定 error envelope、canonical UUID 和 UTC 时间，把 identity、HTTP、timeout、network 与 parser 失败收敛为不含原始错误的 typed result。
Issue #306 将该 gateway 接入 `AppDependencies` 生命周期。builder 接收启动时打开的同一个 `IdentitySession`，
`AppStartupReady` 暴露 builder 返回的同一个 gateway；未提供 builder 时使用不访问网络的 deferred gateway。
后续启动步骤失败、App 在启动完成前被移除或 `TongxingzheApp` 正常 dispose 时，已创建的 gateway 都只关闭一次。
该切片仍不接入 controller、UI、route 或导航，也不增加 Drift、request UUID 生成器或跨重启 durable retry；调用方必须在不确定重试中复用同一请求参数。

邀请、申请、membership／capability 管理、配额、反滥用和账号／组织删除仍由其他工作单元处理。#304／7G 固定 owner transfer 数据库合同，#310／0086 已提供 DB-only 实现；#309／7J 固定 HTTP 合同，#312／7K 已交付 Backend transport。

#### Slice 7G Spec：固定组织 owner transfer 合同

7G／Issue #304 是 spec-only 决策；#310／0086 已交付其 DB-only 实现。该决策固定正常 owner handoff 的产品、身份、授权、事务、幂等、结果、错误、审计和删除边界；#312／7K 已交付 Backend／HTTP vertical slice，Flutter 和 Apple 平台行为仍未实现。

用户结果是：组织当前 owner 可以把自己的 owner 责任原子 handoff 给同组织另一名有效成员。首次 transfer 与相同请求的精确重放返回同一 receipt；参数漂移不得再次执行。transfer 不改变 membership，不自动授予 project membership、capability 或 PII 权限。

0086 runtime 唯一可执行的 bridge 固定为
`app_data.transfer_organization_owner_for_identity_v1(trusted_issuer text, trusted_subject text, requested_request_id uuid, requested_organization_workspace_id uuid, requested_target_organization_membership_id uuid)`。
它从可信 issuer 与 subject 解析 actor，再调用
`app_private.transfer_organization_owner_v1(trusted_app_user_id uuid, requested_request_id uuid, requested_organization_workspace_id uuid, requested_target_organization_membership_id uuid)`。
transfer 不调用或复用 Slice 7A 的组织创建资格。
它不把 Auth user object、邮箱、external identity 或客户端 actor 字段当作授权事实。

bridge 对 issuer／subject 使用与 0084 相同的 null、空白和 2048／512 字符上限检查。它只做原值精确匹配。

null、空白或过长 identity 返回固定 invalid-identity 错误。未知或非 active identity 返回 forbidden，不能区分身份是否存在。

bridge 和 private writer 都是 `VOLATILE SECURITY DEFINER`，固定 `search_path = pg_catalog`。owner 与 `app_private.validate_organization_membership_v1()` 相同且不是 runtime。

`PUBLIC` 不得执行两者。runtime 只有 bridge `EXECUTE`，没有 private writer 或 identity、membership、owner、claim、audit 表权限。两层都返回同一 exact 五字段 row，不返回 JSONB。

首次执行必须在锁后重新确认 actor 是 active app user、该组织 active membership 和 current owner。
HTTP body 不得提交 actor、email 或 internal user ID。
target selector 固定为同组织现有的 `organization_membership_id`。
organization workspace 和 target UUID 都是待校验的请求输入，不能当作可信授权事实。

首次执行时，target membership 与对应 app user 必须在锁后仍为 active。target 不得属于其他组织。target 不得是 `deletion_pending` 或 `deleted` account。target 已是 current owner 时返回固定 conflict；actor 与 target 相同也属于该 conflict。

0097／Issue #396 具体化首次 target 的既有包含规则：membership 结束点必须为 null，finite parent 即使当前 active 也统一 forbidden。新 owner grant 固定没有结束点，不能超出 parent；不引入 future owner-ending 政策，也不改变 target 后来结束时的历史 replay。

正常 transfer 是 handoff，不是新增 co-owner。已有其他 current owners 不受影响。transfer 不隐式创建 membership、接受 directed invitation、批准 join application、改变 project membership 或增加 capability。

transfer 使用独立于 organization creation 的 request UUID claim 表和 advisory-lock 前缀 `organization-owner-transfer-request:`。transfer claim 的单列主键是 `request_id`；与 creation 使用相同 UUID 不冲突，也不共享 claim 或 lock。

private claim 只保存 `request_id`、可置空且 `ON DELETE SET NULL` 的 `actor_app_user_id`、`organization_workspace_id`、`target_organization_membership_id`、`previous_owner_assignment_id`、`organization_owner_assignment_id` 和有限的 `effective_at_utc`。除 actor 外的 UUID 不设 FK，避免组织终结清除被历史引用阻断；writer 必须在同一 transaction 中验证并写入全部事实。固定 contract ID 由 writer 返回，不在 claim 重复保存。

claim 默认不可变。唯一更新例外是账号终结删除在同一治理 transaction 中把 actor 从非 null 改为 null；其他字段，包括 target membership UUID，不得去关联或改写。去关联后，任何 resolved active actor 使用该 request 都返回 idempotency conflict。已删除或无法解析的 identity 仍在 bridge 返回 forbidden。

writer 取得 request lock 后先读取 live claim 和 transfer tombstone。exact request、workspace、actor 与 target 继续锁定 actor app-user row。它重读 `status = 'active'` 后返回 claim 保存的原始五字段 receipt。

exact replay 不重新要求 actor 仍是 current owner，也不把首次成功后 target 已是 owner 当作 conflict。它不追加 assignment、claim 或 audit。它也不依赖 target 的后来 owner、membership 或账号状态。

actor、workspace 或 target 漂移会返回 idempotency conflict。actor 已去关联或 request 已有 transfer tombstone 时也返回该 conflict。只有没有 live claim 或 tombstone 的请求才进入首次 transfer 的 current-state 校验和写入。

未来 private writer 的事务顺序固定如下：

1. 先取得 request lock。
2. 再按 UUID 排序取得 actor 与 target app-user row locks。
3. 再取得受影响 organization governance lock。
4. 最后按 UUID 排序取得相关 organization membership locks。

drift／tombstone 分支在 request lock 下结束；exact replay 再锁定并重读 actor app-user row 后结束。首次执行继续取得其余锁，再重读 actor、target、workspace、request claim 和 current-owner facts。所有改变 owner 集合的路径继续遵守 0085 的 governance fence，不能反向取锁。

事务只使用一个数据库 transaction timestamp。它先追加 target owner assignment，再以同一时间结束 actor 当前 assignment。assignment history 只能追加和合法结束，不能改写或删除。sole-owner handoff 在结束旧 assignment 前必须已经拥有新的有效 owner；multi-owner handoff 不能结束其他 owner。deferred active-owner invariant 必须在 transaction 结束时仍成立。membership、project membership、capability 和其他业务资料不在本操作内改变；任何失败都不得留下部分写入。

组织删除恢复期是只读期，不能开始新 transfer；live exact replay 只读取既有 receipt，不增加事实。actor 或 target 为 `deletion_pending`／`deleted` 时不能开始新 transfer；actor 终结删除后的去关联 claim 只能返回 conflict。账户恢复不会由本票自动转移或重新指定 owner。唯一 owner 的账号删除、组织终结清除和失主 recovery 使用各自的治理合同；本票不新增 lifecycle schema、purge writer 或 recovery 流程。

未来删除流程进入恢复期时，必须在 governance lock 下冻结新的 transfer claim。

终结清除按 [ADR-0183](./adr/0183-bare-organization-membership-self-leave.md) 的当前全局 family 顺序、各 family 内 request UUID 顺序取得该组织全部 request locks，包含 creation 与 transfer。然后按既有顺序取得 app-user、governance 和 membership locks。取得 governance lock 后必须重读 recovery 状态和 claim 集合。集合与已锁定请求不一致时回滚重试。

清除 transaction 先写 transfer tombstone，再按 FK 依赖删除 transfer claim、audit 和组织业务记录。tombstone 只含 `claim_family = 'organization-owner-transfer:v1'` 与 `request_id`。

transfer writer 只检查本 family 的 live claim 与 tombstone。因此 creation 与 transfer 可以安全复用同一 UUID。

成功数据库结果必须是一行 exact 五字段：

```text
owner_transfer_contract_id = organization-owner-transfer:v1
organization_workspace_id
previous_owner_assignment_id
organization_owner_assignment_id
effective_at_utc
```

后端只把该固定 result 映射为 typed success，不增加 replay 标志、owner name、email、身份或 capability 字段。数据库和 Backend 错误固定如下；未列出的 SQLSTATE、message、constraint、parser、result shape 或 adapter 错误统一映射为 `organization_owner_transfer_unavailable`。

| 条件 | SQLSTATE 与固定 message | Backend code |
| --- | --- | --- |
| trusted identity 输入非法 | `22023 invalid organization owner transfer identity` | `organization_owner_transfer_unavailable` |
| request、workspace 或 target 输入非法 | `22023 invalid organization owner transfer request` | `invalid_organization_owner_transfer_request` |
| actor、target、组织状态或授权不允许 | `42501 organization owner transfer forbidden` | `organization_owner_transfer_forbidden` |
| request 的 actor、workspace 或 target 漂移，或 request 已被 tombstone 保留 | `22023 organization owner transfer idempotency conflict` | `organization_owner_transfer_conflict` |
| target 已是 current owner，包括 actor 等于 target | `22023 organization owner transfer target already owner` | `organization_owner_transfer_target_already_owner` |

null 的 request／workspace／target 属于 invalid request。未知或非 organization workspace、未知／跨组织／非 active target membership、非 active target account、非 active member 或非 current owner actor，以及组织恢复状态，都返回同一个 forbidden，不区分对象不存在、跨组织或已失效。只有已经验证为同组织 active target 且当前是 owner 时才返回 target-already-owner conflict。

transfer audit 的 exact allowlist 是 `organization_owner_transfer_audit_event_id`、`owner_transfer_contract_id`、`request_id`、`organization_workspace_id`、`previous_owner_assignment_id`、`organization_owner_assignment_id` 和 `effective_at_utc`。
`target_organization_membership_id` 只保存在 private claim，不进入 audit；new owner assignment 已是 canonical target lineage。
audit、失败响应和结构化日志不得保存 display name、email、external identity、token、Auth user object、provider metadata、SQL、数据库 message、stack 或自由文本。
7J 固定的 transport error envelope 只能暴露稳定 code，不得把数据库错误或 target 成员资料返回给客户端。

Issue #304 只固定本节数据库合同。Issue #310 已按本节交付 0086 DB-only migration、writer、identity bridge 及 structural check、rollback fixture、并发、最小 ACL、checksum 和 dump／restore 证据。7G 文档与链接检查不证明 HTTP、production identity、部署端点、真实删除、Apple 平台或真人平台运行时。

#### Slice 7J Spec：固定组织 owner transfer HTTP 合同

7J 是 Issue #309 的 spec-only transport 工作单元。它固定 0086 owner transfer 的 route、认证、请求处理顺序、body 限制、store seam、成功／错误 wire、重放和 non-enumeration 边界。
#312／7K 已实现 Backend handler、dedicated store、real HTTP route、production composition 和 local synthetic tests。Flutter、Drift 和 Apple 平台行为仍未实现。

唯一公开入口是 `POST /v1/organizations/:organizationWorkspaceId/owner-transfer`。
router 必须在 WHATWG normalization 前，从 request-target 取第一个 `?` 之前的 raw pathname，并只匹配一个未编码的动态 workspace segment。
wrong method、trailing slash、repeated slash、literal 或 percent-encoded dot segment、任何 percent-encoded path segment 和未匹配 path 都返回通用 `404 {"error":{"code":"not_found"}}`。
这些路径不认证、不读取 body、不调用 store。命中单一动态 segment 但 workspace UUID 无效的请求，在认证后返回 `400 invalid_organization_owner_transfer_request`。

命中 route 后，Backend 必须先严格解析 Bearer，再调用现有 generic `IdentityVerifier`，只取得 exact `issuer` 和 `subject`。
它不得复用 Slice 7A 的 `OrganizationCreationIdentityVerifier`、Auth user lookup 或组织创建 eligibility。
缺少或无效 token、JWT claim／signature 失败返回 `401 unauthenticated`。
缺少 verifier、provider／configuration 错误或未知 verifier exception 返回 `503 organization_owner_transfer_unavailable`。
`IdentityVerificationError.category === "unauthenticated"` 映射前一结果；`category === "unavailable"` 或非 `IdentityVerificationError` 异常映射后一结果。

处理顺序固定为：

1. Bearer 解析；
2. generic `IdentityVerifier` 验证；
3. 拒绝任何 query；
4. 校验 path workspace UUID 并 canonicalize 为 lowercase；
5. 检查 dedicated transfer store 是否存在；
6. 按实际 bytes 读取并解析 body；
7. 只调用一次 transfer store；
8. 等待 Promise settled；
9. 写出响应。

query（包括空 query）和 path UUID 无效都返回 `400 invalid_organization_owner_transfer_request`。
missing verifier 或 store 必须在读取 body 前返回 unavailable。

body reader 按实际 byte 数计数，不信任 `Content-Length`，并支持 chunked body。

1,048,576 bytes 可以继续解析，第 1,048,577 byte 返回 `413 payload_too_large`。
请求不增加 `Content-Type` gate。空 body 或非法 JSON 返回 `400 invalid_json`。
JSON root 必须严格只含 `request_id` 和 `target_organization_membership_id` 两个字符串 UUID。
缺字段、额外字段、非 object、错误类型或无效 UUID 返回 `400 invalid_organization_owner_transfer_request`。
输入 UUID 必须是 `8-4-4-4-12` 十六进制 wire shape，字母可以大写或小写，不额外限制 version／variant nibble。验证后统一传递 lowercase canonical value。
客户端不能提交 actor、workspace、owner assignment、email、name、时间或 capability。

dedicated store 只接收 verified issuer、subject、canonical body request、canonical path workspace 和 canonical body target membership。
它只执行一次参数化的
`app_data.transfer_organization_owner_for_identity_v1(trusted_issuer text, trusted_subject text, requested_request_id uuid, requested_organization_workspace_id uuid, requested_target_organization_membership_id uuid)`。
它不得访问 `app_private`、`SessionContext`、creation store 或客户端 actor。
production composition 复用 generic identity verifier 并注入 dedicated Postgres transfer store，不新增环境变量或组织创建 eligibility。

首次成功与 exact replay 都返回 `200`。成功 JSON root 只含 0086 的五个字段：

```json
{
  "owner_transfer_contract_id": "organization-owner-transfer:v1",
  "organization_workspace_id": "uuid",
  "previous_owner_assignment_id": "uuid",
  "organization_owner_assignment_id": "uuid",
  "effective_at_utc": "YYYY-MM-DDTHH:mm:ss.SSSZ"
}
```

contract ID 固定，三个 UUID 必须是 lowercase canonical form，workspace 必须等于 canonical path。
Backend 接受数据库 Date 或带 offset／fraction 的 RFC 3339 instant，并统一输出 `YYYY-MM-DDTHH:mm:ss.SSSZ`。
不得增加 replay flag 或 target／member 资料。

数据库错误和 transport 结果固定如下：

| 条件 | HTTP 结果 |
| --- | --- |
| wrong method、非法 route、percent-encoded path segment 或未匹配 path | `404 {"error":{"code":"not_found"}}` |
| 缺少或无效 Bearer、JWT claim／signature 失败 | `401 unauthenticated` |
| query、path UUID 或 body shape 无效 | `400 invalid_organization_owner_transfer_request` |
| 空 body 或非法 JSON | `400 invalid_json` |
| body 超过 1,048,576 bytes | `413 payload_too_large` |
| DB forbidden | `403 organization_owner_transfer_forbidden` |
| drift、tombstone 或 deassociated actor | `409 organization_owner_transfer_conflict` |
| target 已是 current owner，包括 actor 等于 target | `409 organization_owner_transfer_target_already_owner` |
| invalid trusted identity、missing verifier／store 或未知错误 | `503 organization_owner_transfer_unavailable` |

未知或非 organization／recovery workspace，以及未知、跨组织、inactive 或 deleted actor／target，只由 DB 收敛为 `403`，不能由 HTTP 预先枚举为 `404`。
只有 DB 已验证同组织 active target 且 target 当前是 owner 时，才返回 target-already-owner conflict。
所有响应都使用精确 `Content-Type: application/json; charset=utf-8` 和 `Cache-Control: no-store`。
错误 root 精确为 `{"error":{"code":"stable_code"}}`，不得返回数据库原文、成员资料或其他自由字段。
响应、结构化日志和失败审计继续遵守 7G 的 PII-free allowlist。

#312／7K 的 handler、store、real HTTP 和 composition tests 覆盖 raw route、认证分类、精确处理顺序、actual-byte inclusive 1 MiB／chunked boundary、strict parser 和 UUID canonicalization。
测试还覆盖一次 0086 bridge call、五字段 success／replay、RFC 3339 时间输出、全部 400／401／403／409／413／503 映射、unknown／recovery non-enumeration、JSON／no-store、PII-free response／logs 和 Promise gate。
这些 local synthetic Backend、HTTP 和 PostgreSQL integration 证据不证明 production identity、部署端点、Flutter、删除流程、Apple 或其他真人平台运行时。

#### Slice 7L Spec：固定组织 owner transfer Flutter typed gateway 合同

7L／Issue #314 只固定组织 owner transfer 的 Flutter typed gateway contract。#309／ADR-0178 已固定 HTTP transport。#312 已交付 Backend handler、dedicated store、route、production composition 和 local synthetic PostgreSQL integration。
本切片不重新定义 0086、owner、membership、recovery 或 purge 合同。

公共接口固定为 `OrganizationOwnerTransferGateway`：

```dart
abstract interface class OrganizationOwnerTransferGateway {
  Future<OrganizationOwnerTransferResult> transfer({
    required String requestId,
    required String organizationWorkspaceId,
    required String targetOrganizationMembershipId,
  });

  Future<void> close();
}
```

公共类型固定为 `OrganizationOwnerTransferReceipt`、`OrganizationOwnerTransferResult`、`OrganizationOwnerTransferSuccess`、`OrganizationOwnerTransferRejected` 和 `OrganizationOwnerTransferFailureCode`。receipt 只含以下不可变字段：`ownerTransferContractId`、`organizationWorkspaceId`、`previousOwnerAssignmentId`、`organizationOwnerAssignmentId`（均为 `String`）和 `effectiveAtUtc`（UTC `DateTime`）。result 只能是 success 或 rejected；failure enum 只能含 `notConfigured`、`unauthorized`、`invalidJson`、`payloadTooLarge`、`invalidRequest`、`forbidden`、`conflict`、`targetAlreadyOwner`、`serviceUnavailable`、`networkUnavailable` 和 `invalidResponse`，不增加业务性 `notFound`。

公开实现名称固定为 `HttpOrganizationOwnerTransferGateway`、`DeferredOrganizationOwnerTransferGateway` 和 `productionOrganizationOwnerTransferGateway(IdentitySession)`。HTTP gateway 复用 `IdentitySession`、pathless `validatePathlessBackendBaseUri`、已安装的 `http.Client` 和现有一次 `401` refresh 模式；不建立通用 router、UUID、时间或错误抽象。

调用方必须提供 request、workspace 和 target membership UUID。输入必须是 `8-4-4-4-12` 十六进制 wire shape，字母可以大写或小写，不额外限制 version／variant nibble。gateway 在取得 token 或发 HTTP 前校验并 canonicalize 为 lowercase；非法输入直接返回 `OrganizationOwnerTransferRejected(invalidRequest)`。gateway 不生成 request UUID，不做 workspace、actor、membership、owner 或权限预查。

`productionOrganizationOwnerTransferGateway` 读取 `BACKEND_BASE_URL`。空或全为空白时返回不触网的 `DeferredOrganizationOwnerTransferGateway`，调用返回 `notConfigured`，`close()` 不做网络操作。非空配置必须先完成 `Uri.parse` 与 pathless validator；URI 非法或 validator 拒绝时同步抛出配置异常，且不创建 HTTP gateway 或 `http.Client`。

HTTP 只发送无 query、无 fragment 的：

```text
POST /v1/organizations/:organizationWorkspaceId/owner-transfer
```

请求 headers 固定为 `Accept: application/json`、`Authorization: Bearer <token>` 和 `Content-Type: application/json; charset=utf-8`。不发送 `Idempotency-Key`、actor 或 workspace 字段。body 只能含 `request_id` 与 `target_organization_membership_id` 两个 canonical lowercase UUID。

gateway 从同一 `IdentitySession` 取得 Bearer token。identity failure 映射固定为：`IdentityFailureCode.notConfigured` 到 `notConfigured`，`networkUnavailable` 到 `networkUnavailable`，其他 `IdentityFailureCode` 到 `unauthorized`。首个响应只有在 headers 和 error envelope 都严格匹配 `401 {"error":{"code":"unauthenticated"}}` 时才强制 refresh 一次；重试复用相同 method、canonical URL 和 body，`Authorization` 使用强制刷新取得的 token。第二个 `401` 返回 `unauthorized`，不得循环刷新。

所有响应先严格要求 `Content-Type: application/json; charset=utf-8` 和 `Cache-Control: no-store`。成功 `200` 只接受 exact 五字段 root、`organization-owner-transfer:v1`、三个 lowercase canonical UUID、与 path 相同的 workspace，以及有效 UTC `YYYY-MM-DDTHH:mm:ss.SSSZ` 时间；结果转为不可变内存 receipt。客户端不判断 replay、owner、membership、组织状态或权限。

稳定错误映射固定如下：

| HTTP response | `OrganizationOwnerTransferFailureCode` |
| --- | --- |
| `400 invalid_json` | `invalidJson` |
| `400 invalid_organization_owner_transfer_request` | `invalidRequest` |
| `401 unauthenticated` | `unauthorized` |
| `403 organization_owner_transfer_forbidden` | `forbidden` |
| `409 organization_owner_transfer_conflict` | `conflict` |
| `409 organization_owner_transfer_target_already_owner` | `targetAlreadyOwner` |
| `413 payload_too_large` | `payloadTooLarge` |
| `503 organization_owner_transfer_unavailable` | `serviceUnavailable` |
| 网络、timeout 或 `http.ClientException` | `networkUnavailable` |

缺少或错误 headers、非法 JSON、非 exact error envelope、unknown status／code、`404 not_found`、字段漂移、非法 UUID／时间和其他 parser／adapter 错误统一返回 `invalidResponse`。不得暴露 HTTP client、provider、数据库、身份或成员原文。

首次成功和 exact replay 在客户端都返回相同的五字段 success。响应和 receipt 只留在内存，不写 Drift、缓存、同步队列或日志。`HttpOrganizationOwnerTransferGateway` 接管并关闭传入的 `http.Client`；production factory 创建该 client，deferred gateway 的 `close()` 是 no-op。任何 gateway 都不关闭 `IdentitySession`。创建后的 AppDependencies、AppStartupReady、controller、UI、lifecycle 和上下文切换不属于本切片。

`TEST-066` 固定 7L／#314 与 7N／#318 的 focused Flutter tests：path、body、headers、UUID canonicalization、invalid-input short-circuit、deferred no-network、identity failure、一次 `401`、相同 retry body、strict response parser、stable mappings、脱敏、内存结果和 close。它还必须覆盖 `AppDependencies` builder 与 `AppStartupReady` 使用同一个 `IdentitySession` 和同一个 gateway、启动失败清理、启动完成前移除 App 以及正常 dispose 的单次 close。`MANUAL-056` 必须用零基础步骤说明这些 interface、request／response、`IdentitySession`、一次 `401`、strict parser、typed failure、deferred、composition、close、测试命令和 evidence boundary。

7L／Issue #314 是 spec-only 工作单元；#316 已交付 Dart gateway、HTTP adapter 和 focused tests。7L 不实现 `AppDependencies`、UI、Drift、缓存、离线队列、同步、UUID generator 或 durable retry。
7N／Issue #318 已将该 gateway 接入 `AppDependencies` composition root：builder 使用启动时打开的同一个 `IdentitySession`，`AppStartupReady` 暴露 builder 返回的同一个 gateway；启动失败、启动完成前移除 App 和正常 dispose 都只关闭已创建的 gateway 一次。gateway 仍只由 composition root 持有，不传入 `_ReadyApp`、controller、UI、route 或 context switch。
7L 与 7N 都不实现 Backend、PostgreSQL、邀请、申请、membership／capability、recovery、deletion、purge 或 owner recovery。它们不使用 7A eligibility、Auth lookup、email、external subject、客户端 actor 或 `SessionContext`。

后续实现使用 fake `IdentitySession` 和内存 `MockClient`，至少运行：

```bash
flutter test --no-pub test/organization_owner_transfer/http_organization_owner_transfer_gateway_test.dart
dart analyze
flutter test --no-pub
dart run tool/check_markdown_links.dart
```

这些文档、Markdown link、no-slop、Dart analyzer、composition 和 widget tests 只证明本地 Flutter transport、parser、内存和资源生命周期合同，不证明 Backend、PostgreSQL、production identity、部署、真实组织、Drift、UI、删除恢复、Apple 或其他真人平台运行时。

#### Slice 7O Spec：固定组织定向账号邀请与接受合同

7O／Issue #320 是 spec-only 工作单元。它固定已有内部账号的定向邀请与接受合同，不实现邮箱投递、未注册账号、可分享链接、加入申请或审批。邀请只能把一个已有账号带入组织，不能把邀请变成 owner、project membership 或 capability 授权。

组织当前的 active owner 才能创建邀请。首版不新增或猜测成员管理 capability。创建请求的 workspace 与 target 都是不可信的 opaque internal UUID selector；数据库在锁后确认 workspace 是目标 organization，且 target 账号 active、不是 inviter、不是该组织当前 active member。历史上已结束的 membership 不等于当前 membership，因此不单独阻止新的邀请。未知 target selector、未知或非 organization workspace、inactive、`deletion_pending` 或 `deleted` 账号都使用同一个 forbidden 结果，不返回可枚举的对象状态。

接受请求只携带 invitation selector。只有 invitation 绑定的 target 账号能接受。
接受者不能提交 actor、email、external identity、Auth user object 或 invite token 作为业务事实。
接受成功只建立一条新的 organization membership，并使用同一 transaction 的数据库时间作为 membership 起点。
它不建立 owner assignment、project membership 或 capability，也不复活或改写历史 membership。
邀请发出后，即使 inviter 后来失去 owner 身份，也不影响 target 对仍有效邀请的首次接受。

创建与接受各使用一条 operation-specific exact-identity bridge 和一条 private writer。
bridge 接收可信验证流程提供的 exact `(issuer, subject)`，只映射当前 internal `app_user_id`。
private writer 只接收 trusted internal user ID 和该操作的内部参数。
两条 bridge 都不得 trim、normalize、bootstrap 或复用 Slice 7A 的组织创建 eligibility。
issuer／subject 的 null、空白和长度边界沿用 0084 的 exact identity input contract，但 lookup 使用原始值。

四个 SQL seam 的名称、参数顺序和类型固定为：

- `app_data.create_organization_directed_account_invitation_for_identity_v1(text, text, uuid, uuid, uuid)`：trusted issuer、trusted subject、invitation、organization workspace、target app user；
- `app_private.create_organization_directed_account_invitation_v1(uuid, uuid, uuid, uuid)`：trusted actor、invitation、organization workspace、target app user；
- `app_data.accept_organization_directed_account_invitation_for_identity_v1(text, text, uuid)`：trusted issuer、trusted subject、invitation；
- `app_private.accept_organization_directed_account_invitation_v1(uuid, uuid)`：trusted actor、invitation。

参数名依次固定为 create bridge 的 `trusted_issuer`、`trusted_subject`、`requested_invitation_id`、`requested_organization_workspace_id`、`requested_target_app_user_id`，create writer 的 `trusted_actor_app_user_id` 加后三个 UUID，accept bridge 的 `trusted_issuer`、`trusted_subject`、`requested_invitation_id`，以及 accept writer 的 `trusted_actor_app_user_id`、`requested_invitation_id`。输入 selector 使用 `requested_` 前缀，避免与 PL/pgSQL 返回列重名；返回字段不加前缀。

两个 create 函数返回 exact row：`organization_invitation_contract_id text`、`invitation_id uuid`、`organization_workspace_id uuid`、`issued_at_utc timestamptz`、`expires_at_utc timestamptz`。两个 accept 函数返回 exact row：`organization_invitation_contract_id text`、`invitation_id uuid`、`organization_workspace_id uuid`、`organization_membership_id uuid`、`accepted_at_utc timestamptz`。bridge 只调用对应的 private writer，不调用另一个 operation 的 writer。

四个 bridge／writer 都必须是 `VOLATILE SECURITY DEFINER`，固定 `search_path = pg_catalog`，owner 使用现有 private membership validator 的 trusted owner，且不能是 runtime。`PUBLIC` 不得执行任何 bridge 或 writer。runtime 只执行两个 exact-identity bridge，不能直接写 invitation claim、audit、organization membership 或调用 private writer。普通角色不能因为 owner 身份自动取得这些表的直接写权。

`invitation_id` 是单列 UUID，同时承担 invitation selector、创建幂等键和 request-lock key。它不与 actor 组成联合幂等键。invitation 使用独立 claim family `organization-directed-account-invitation:v1`，advisory lock key 前缀固定为 `organization-directed-account-invitation-request:`。该 family 与 organization creation、owner transfer 的 claim、lock 和 tombstone 分开；不同 family 可以安全复用同一 UUID，清除和重放只匹配本 family。private 关系名固定为 `app_private.organization_directed_account_invitation_request_claims`、`app_private.organization_directed_account_invitation_request_tombstones` 和 `app_private.organization_directed_account_invitation_audit_events`。

每条 private invitation claim 只保存以下字段：

```text
invitation_id
organization_workspace_id
inviter_app_user_id                  nullable, ON DELETE SET NULL
target_app_user_id                   nullable, ON DELETE SET NULL
issued_at_utc
expires_at_utc                       exactly issued_at_utc + 168 hours
accepted_at_utc                      nullable
accepted_organization_membership_id  nullable
```

`invitation_id` 是 claim 的单列 primary key。`workspace` 和已接受的 membership UUID 是由 writer 在治理锁内验证的 opaque references，不用会阻断组织终结清除的 foreign key。inviter／target internal user 引用可以在账号终结删除时去关联；claim 不保存邮箱、姓名、external identity、token 或其他账号 metadata。`issued_at_utc`、`expires_at_utc` 和 `accepted_at_utc` 必须是有限 UTC 时间，expiry 必须正好比 issued 晚 168 小时，不受数据库 session time zone 或 DST 影响。acceptance time 与 accepted membership ID 必须同时为空或同时非空。除账号终结删除去关联和一次 pending-to-accepted 更新外，claim 字段不可改写。

claim 不增加 status history。pending 由 `accepted_at_utc IS NULL` 且数据库当前时间早于 expiry 推导；expiry 时刻及之后的未接受 claim 是 expired；两个 acceptance 字段非空时是 accepted。首版没有 revoked 状态，不实现 revoke，也不写 expiry sweeper 或后台状态变更。过期只按数据库时间失败关闭，不消费 claim，不追加失败 audit。

创建首次路径先在 request lock 内检查 live claim 与本 family tombstone。
然后按 UUID 排序锁定 inviter 和 target 的 app-user rows，再取得 organization governance lock 和相关 membership locks。
锁后必须重读 claim、tombstone、inviter、target、workspace recovery 状态和 current membership。
inviter 在锁后仍须是 active app user、该 organization 的 active member 和 current owner。
target 在锁后仍须 active、不是 inviter 且没有 current membership。

首次创建在一个 transaction 中写入 claim。它用一次数据库时间生成 issued time 和 expiry，再追加 invitation-issued audit。
相同 `invitation_id`、inviter、workspace 和 target 的请求返回原始 receipt，不追加第二条 audit。
inviter、workspace、target 漂移或本 family tombstone 都返回固定 conflict。user 引用去关联后统一返回 forbidden。
exact replay 仍须由同一 active inviter identity 进入 bridge。解析后先于新的 owner、inviter membership 或 target membership 状态检查。

接受首次路径也先取得 invitation request lock。
然后按 UUID 排序取得受影响 app-user row lock，再取得 governance lock 和 membership lock。
它在锁后重读 claim、tombstone、target identity、workspace recovery 状态、target account status 和 current membership。
只有 live、未过期 claim 的 exact target identity 才能进入首次接受。
target 已有 current membership、账号不 active、workspace 处于 recovery，或 invitation 不存在、跨组织、过期、已去关联时，都失败且不消费 claim。

claim 已接受时，只有仍映射同一 active target 的 exact identity 才返回原 membership receipt。
replay 不重新要求当前 owner 或 target current membership，也不重复建立 membership、更新 claim 或追加 audit。
target 不再 active 时由 bridge 返回 forbidden。target 引用在终结删除时去关联后也返回 forbidden。
未接受 claim 的 exact target replay 不能绕过 active-account、expiry 或 current-membership 检查。

接受 transaction 使用一个 `transaction_timestamp()`，原子完成 organization membership 插入、claim acceptance 写入和一条 invitation-accepted audit。membership 必须属于 claim 的 organization workspace，target 是 membership 的 internal user，且 `inactive_from_utc` 为 null。任何校验、约束、授权或并发失败都不得留下 membership、claim acceptance 或 audit 的部分写入。

所有首次路径的锁顺序固定为：

1. `organization-directed-account-invitation-request:<invitation_id>` transaction advisory lock；
2. 按 UUID 排序的受影响 app-user row locks；
3. organization governance advisory lock；
4. 按 UUID 排序的 organization membership locks。

exact replay 仍先取得 request lock，并在需要时锁定可解析的 target／inviter user row；它在返回 receipt 前不取得治理或 membership 写锁。任何删除、恢复或其他 owner／membership 写入都不得反向取得这些锁。治理锁后必须重新读取 claim、tombstone、workspace、账号和 membership，advisory lock 不能代替事实校验。

创建成功 receipt 是严格五字段：

```json
{
  "organization_invitation_contract_id": "organization-directed-account-invitation:v1",
  "invitation_id": "uuid",
  "organization_workspace_id": "uuid",
  "issued_at_utc": "UTC RFC3339 timestamp",
  "expires_at_utc": "UTC RFC3339 timestamp"
}
```

接受成功 receipt 也是严格五字段：

```json
{
  "organization_invitation_contract_id": "organization-directed-account-invitation:v1",
  "invitation_id": "uuid",
  "organization_workspace_id": "uuid",
  "organization_membership_id": "uuid",
  "accepted_at_utc": "UTC RFC3339 timestamp"
}
```

两个成功 root 分开定义，不能合并为含糊的可选字段 envelope。
未来 HTTP 的 UUID 输出必须 canonical lowercase，时间输出必须是 UTC 毫秒精度 RFC3339。
SQL row 保留 `timestamptz` 的完整精度；membership、claim acceptance、audit 和返回行使用同一个未截断的 `transaction_timestamp()`。
receipt 不含 target profile、name、email、external identity、owner、project、capability 或 replay flag。

未来 HTTP 层的成功和失败响应都使用精确 `Content-Type: application/json; charset=utf-8` 与 `Cache-Control: no-store`。
错误 root 只能是 `{ "error": { "code": "<stable-code>" } }`。
具体 route、method、body byte limit 和 refresh 顺序留给后续 transport slice。

数据库错误只固定以下 SQLSTATE、message 和 Backend code：

| 条件 | SQLSTATE 与固定 message | Backend code |
| --- | --- | --- |
| exact identity 输入为 null、空白或超出既有边界 | `22023 invalid organization invitation identity` | `organization_invitation_unavailable` |
| invitation、workspace 或 target 的 typed UUID 参数为空 | `22023 invalid organization invitation request` | `invalid_organization_invitation_request` |
| actor、target、workspace、expiry、current membership 或 recovery 状态不允许 | `42501 organization invitation forbidden` | `organization_invitation_forbidden` |
| 已识别 claim 的 inviter／workspace／target drift 或本 family tombstone | `22023 organization invitation idempotency conflict` | `organization_invitation_conflict` |

未知 invitation／target UUID、未知或非 organization workspace、inactive／`deletion_pending`／`deleted` account、已过期或已接受但由错误账号调用，都统一返回 forbidden。
SQL seam 只接收 typed UUID；非法 UUID 文本会在进入函数前由 PostgreSQL parser 拒绝。未来 transport 负责把 wire 格式错误映射为 invalid request，不改变 SQL 函数签名。
已有 current membership 和组织 recovery 状态也返回 forbidden。
这些结果不区分对象不存在、错误 target、过期或已使用。
只有已经识别且引用仍在的 claim drift，或本 family tombstone 返回 conflict。账号引用去关联统一返回 forbidden。
未知 SQLSTATE、constraint、parser、result shape、数据库错误或 adapter 错误统一返回 `organization_invitation_unavailable`，不返回数据库原文。
`401 unauthenticated`、`invalid_json`、`payload_too_large` 和未匹配 route 的通用 `404` 由后续 HTTP contract 固定，不由 invitation database writer 生成。

每次首次创建只追加一条 `invitation_issued` audit。
每次首次接受只追加一条 `invitation_accepted` audit。
audit 是 append-only、不可变，exact allowlist 仅含：`organization_invitation_audit_event_id`、`organization_invitation_contract_id`、`invitation_id`、`organization_workspace_id`、固定 `event_kind`、接受时的 `organization_membership_id`（创建事件为 null）和 `occurred_at_utc`。
audit、失败响应、失败审计和结构化日志都不得保存 inviter／target internal user ID、email、姓名或 display name。
它们也不得保存 external issuer／subject、access／refresh／invite token、Auth user object、provider metadata、请求 body／URL 原文、SQL、数据库 message、stack 或自由文本。
失败与 replay 不追加成功 audit。

组织进入删除恢复期后冻结新 invitation claim 和首次接受；已经接受的 claim 只允许 exact target replay。账号终结删除可以按统一 lifecycle contract 把 claim 中 inviter／target internal user ID 去关联，但不保留邮箱或 external identity；去关联 claim 不再开始新操作，公开路径统一 forbidden。

账号终结删除必须先收集并按 `(claim_family, invitation_id)` 排序取得受影响 invitation request locks，再取得 app-user、governance 和 membership locks。取得治理锁后必须重读 claim 集合；若集合新增了未锁定的 invitation，则回滚并按完整集合重试。组织恢复、账号恢复、membership lifecycle、invitation revoke 和 owner recovery 不由本票新增。

组织终结清除必须先按 `(claim_family, invitation_id)` 排序取得 request locks。
当前全局 family 顺序见 [ADR-0183](./adr/0183-bare-organization-membership-self-leave.md)，包含 organization creation、directed account invitation、owner transfer 与 membership self-leave。
取得 request locks 后，再按既有顺序取得 app-user、governance 和 membership locks，并在治理锁后重读 recovery 状态和 claim 集合。

清除 transaction 先写仅含 `claim_family = 'organization-directed-account-invitation:v1'` 与 `invitation_id` 的 tombstone。
然后删除该 family 的 claim、audit 和组织业务记录。
tombstone 与 live claim 都在同一 request lock 内检查。
删除／purge writer、恢复流程和 tombstone storage 不在本票实现。

7O 只固定现有账号邀请／接受的产品、身份、数据、锁、幂等、错误、审计、隐私和删除边界，不新增 migration、SQL、Backend route／store、Flutter gateway、controller、UI、通知或邮件供应商。它不实现邮箱邀请、未注册账号、可分享链接、加入申请、审批、成员目录、revoke、project membership、capability、co-owner、owner transfer、组织上下文切换、Drift、缓存、离线或同步。

7O 的证据只包括 Product Spec、ADR、学习文档、no-slop、Markdown links 和 diff 检查。
它不证明 PostgreSQL 原子性、并发锁、真实 identity bridge、Backend、HTTP、邮件投递、生产部署、真实组织、PII 清除、Apple 或真人平台运行时。
后续 DB、Backend、HTTP 和 Flutter 工作单元必须分别复用本节的 claim family、receipt、错误、锁序、audit allowlist 和 deletion boundary。
它们不能重新解释这些边界。

#### Slice 7R：接通定向账号邀请与接受 HTTP

7R／Issue #326 在 7P／#322 的 0087 数据库实现之上固定并实现 HTTP；它不修改 7O 的授权、claim、锁、receipt、错误或删除边界。
完整 transport 决策见 [ADR-0181](./adr/0181-organization-directed-account-invitation-http-contract.md)。两个唯一入口为：

| 操作 | Route | 精确 JSON body |
| --- | --- | --- |
| 创建 | `POST /v1/organizations/:organizationWorkspaceId/directed-account-invitations` | `{"invitation_id":"uuid","target_app_user_id":"uuid"}` |
| 接受 | `POST /v1/organization-directed-account-invitations/:invitationId/accept` | `{}` |

接受的组织和目标账号只能来自 claim。客户端不能另交 workspace、target、actor、email、external identity 或 token。
router 在 WHATWG URL normalization 前匹配 raw pathname；wrong method、trailing／repeated slash、dot segment、任何含 `%` 的 path、extra 或未匹配 path 统一 `404 not_found`，不认证、不读 body、不调用 store。
命中单一动态 segment 后，即使该 segment 不是合法 UUID，也必须先认证。

两操作固定顺序是 Bearer → generic `IdentityVerifier` → 拒绝 query（含空 query）→ path UUID → missing dedicated store → body → 一次对应 store method → await → response。
缺少或无效 Bearer、verifier 的 unauthenticated category 返回 `401 unauthenticated`；其他 verifier 错误和 missing verifier／store 返回 `503 organization_invitation_unavailable`，且不读取 body。
不复用 7A eligibility、Auth user lookup、`SessionContext` 或账号目录。

body 复用 actual-byte inclusive 1 MiB reader，支持 chunked，不信任声明长度。1,048,576 bytes 可解析，超过边界返回 `413 payload_too_large`。
不增加请求 `Content-Type` gate。空 body 或非法 JSON 返回 `400 invalid_json`；非 object、缺字段、额外字段、错误类型或 UUID 返回 `400 invalid_organization_invitation_request`。
接受必须发送 `{}`，不是空 body。UUID 接受大小写 `8-4-4-4-12` 十六进制，不限制 version／variant；path 和 body 验证后均转 lowercase。

专用 `OrganizationDirectedAccountInvitationStore` 保留 create 与 accept 两个 method、两个独立 result type。
每次只执行对应的一条 0087 参数化 identity bridge SQL，不访问 private schema 或拆分写入。production composition 复用 generic verifier 与 pool query，不增加配置。
首次与 exact replay 都返回 `200` 和 7O 的独立五字段 receipt；create 绑定请求 invitation／workspace，accept 绑定请求 invitation。
UUID 输出 lowercase，数据库 Date 或有效有限 RFC3339 instant 输出 UTC 毫秒时间；create expiry 仍精确晚于 issued 168 小时。错误字段、类型、日期或绑定漂移统一失败关闭。

SQLSTATE／message 仅按 7O allowlist 映射：invalid request → 400，forbidden → 403，claim drift／tombstone → 409，invalid identity 或未知错误 → 503。
query／path 错误也为 400 invalid request。HTTP 不预查 invitation、账号或 workspace，不区分 unknown、expired、wrong target、already member、recovery 或 deassociated 状态；这些条件继续由 DB 统一 forbidden。
所有响应固定 JSON utf-8 与 `Cache-Control: no-store`；错误 root 只有 `error.code`，不得泄露身份、请求原文、SQL、数据库 message 或其他自由字段。

`TEST-068` 与 `MANUAL-058` 覆盖上述 HTTP、store、composition、runtime integration、可复制命令和证据边界。
7R 不新增 migration、SQL function、权限、Flutter、UI、邮件、账号／成员／邀请目录、通知、分享链接、审批、revoke、owner／capability、上下文切换、Drift、缓存、离线、durable retry 或 deletion／recovery／purge API。
local synthetic HTTP、PostgreSQL 与 CI 不证明 production identity、部署端点、邮件、真实组织、Apple 或真人平台运行时。

#### Slice 7S：定向邀请 Flutter gateway 与启动生命周期

7S／Issue #328 消费 7R 的两个 HTTP 操作，并在同一工作单元接入 App composition。
它沿用 7O／ADR-0180 的邀请语义、7R／ADR-0181 的 transport 和 ADR-0179 的身份刷新／资源模式，不重新定义邀请资格或数据库状态。

公共接口固定为：

```dart
abstract interface class OrganizationDirectedAccountInvitationGateway {
  Future<OrganizationDirectedAccountInvitationCreateResult> create({
    required String invitationId,
    required String organizationWorkspaceId,
    required String targetAppUserId,
  });

  Future<OrganizationDirectedAccountInvitationAcceptResult> accept({
    required String invitationId,
  });

  Future<void> close();
}
```

`OrganizationDirectedAccountInvitationCreateReceipt` 和 `OrganizationDirectedAccountInvitationAcceptReceipt` 是独立不可变值，各有 7O 对应的五个字段。
ID 字段为 `String`，时间字段为 UTC `DateTime`。create 字段为 `organizationInvitationContractId`、`invitationId`、`organizationWorkspaceId`、`issuedAtUtc`、`expiresAtUtc`；accept 的末两项改为 `organizationMembershipId`、`acceptedAtUtc`。
两种 result 各有同前缀的 `CreateSuccess(receipt)`／`CreateRejected(code)` 和 `AcceptSuccess(receipt)`／`AcceptRejected(code)`，不使用可选字段混合结果。
它们共用 `OrganizationDirectedAccountInvitationFailureCode`，且只有 `notConfigured`、`unauthorized`、`invalidJson`、`payloadTooLarge`、`invalidRequest`、`forbidden`、`conflict`、`serviceUnavailable`、`networkUnavailable`、`invalidResponse`。

实现固定为 `HttpOrganizationDirectedAccountInvitationGateway`、`DeferredOrganizationDirectedAccountInvitationGateway` 和 `productionOrganizationDirectedAccountInvitationGateway(IdentitySession)`。
factory 读取既有 `BACKEND_BASE_URL`；空或全空白使用 deferred，create／accept 返回 notConfigured，不触网。
非空配置先解析并运行既有 pathless URI validator，非法配置在分配 HTTP client 前同步失败，不降级为 deferred。
只复用 `IdentitySession`、`validatePathlessBackendBaseUri`、现有 `http.Client` 和一次 401 模式，不新增依赖或公共 router／UUID／日期／错误框架。

create 的三个 UUID 与 accept 的 invitation UUID 都在取 token／HTTP 前验证 `8-4-4-4-12` 十六进制形状并转 lowercase；无效值返回 invalidRequest。
请求严格使用 7R 的 POST route 和 body：create 只交 invitation／target，accept path 带 invitation 且 body 精确为 `{}`。
headers 为 `Accept: application/json`、`Authorization: Bearer <token>`、`Content-Type: application/json; charset=utf-8`；没有 query、fragment、`Idempotency-Key` 或其他业务字段。
gateway 不生成 invitation UUID，不读取账号目录或预查 owner、membership、组织、邀请状态与权限。

两操作都从同一 `IdentitySession` 取得 token。identity 的 notConfigured／networkUnavailable 映射为同名 failure，其他 identity failure 映射 unauthorized。
只有 headers 和精确 error envelope 均符合 `401 unauthenticated` 的首次响应，才强制 refresh 一次。
retry 使用相同 method、canonical URL 和 body，换用新 token；第二次 401 返回 unauthorized，其他状态不刷新。

所有响应先验证 JSON utf-8 与 `Cache-Control: no-store`。200 只接受各自精确五字段、固定 contract ID、小写 canonical UUID 和有效 UTC `YYYY-MM-DDTHH:mm:ss.SSSZ` 时间。
create receipt 绑定请求 invitation／workspace，accept receipt 绑定请求 invitation；create 的两个时间必须相差 168 小时。
时间必须通过 UTC 解析与 canonical round-trip，不能接受日期溢出后的自动归一化。
客户端不按设备当前时间拒绝旧 receipt，也不判断 expiry、replay、owner 或 membership 资格；这些由 Backend／0087 决定。

稳定错误沿用 7R status／code：400 invalid_json → invalidJson，400 invalid request → invalidRequest，401 → unauthorized，403 → forbidden，409 → conflict，413 → payloadTooLarge，503 → serviceUnavailable。
network、timeout 或 `http.ClientException` 为 networkUnavailable；缺少／错误 headers、非法 JSON、非精确 error root、未知 status／code、404、错误字段／类型／日期／绑定或其他未知异常为 invalidResponse。
不增加业务 notFound、expired、wrongTarget、alreadyMember 或 replay flag，也不返回 provider、HTTP client、数据库、身份或账号原文。

HTTP gateway 接管传入的 client，重复 close 只关闭一次；deferred close 不触网，任何 gateway 都不关闭 `IdentitySession`。
response／receipt 只存在内存，不写 Drift、缓存、同步队列或日志。
`AppDependencies.organizationDirectedAccountInvitationGatewayBuilder` 接收启动时同一个 identity session，production builder 使用上述 factory，缺少 builder 时返回 deferred。
`AppStartupReady.organizationDirectedAccountInvitationGateway` 暴露同一实例。后续启动失败、启动完成前移除 App、正常 dispose 都只关闭已创建的 gateway 一次。
gateway 只由 composition root 持有，不传入 `_ReadyApp`、controller、UI、route 或 context switch。

`TEST-069` 与 `MANUAL-059` 覆盖输入、transport、parser、身份刷新、错误、内存和三类关闭路径。
7S 不修改 Backend、PostgreSQL、权限或邀请规则，不提供 UI、账号／成员／邀请目录、邮件、通知、分享链接、审批、revoke、owner／capability、上下文切换、UUID generator、离线、durable retry 或删除 API。
fake identity、MockClient、analyzer 与 widget tests 只证明本地 Flutter 合同，不证明 production identity、部署服务、真实组织、邮件、Apple 或真人平台运行时。

#### Slice 7T：当前项目菜单中的组织创建入口

7T／Issue #330 把既有 `OrganizationCreationGateway` 接到 `project-context-menu`，提供一个局部 Material 3 创建对话框。
所有 ready 登录账号都能看到入口，不按当前 workspace kind、owner 或 capability 隐藏，也不从客户端邮箱／身份快照判断 7A 创建资格。
未登录界面没有该入口；Backend 继续决定实际资格。

唯一可见输入是组织名称。界面只提示明显空值或去掉两端 U+0020 后 Unicode scalar 数超过 120 的输入，不截断或重写名称，不复制完整数据库 Unicode validator。
提交给 gateway 的 display name 保持输入原文本；界面不接收 actor、owner、membership、project、capability 或业务时间。
隐藏 request ID 使用既有 UUID-v4 算法提取出的 `secureUuidV4()`，不新增依赖，不改变 `SecureIdGenerator` 的非 UUID 输出格式。
既有 consent opt-in generator 复用同一函数，保留原 API 与 UUID-v4 行为。

同一个对话框中的提交意图由 request UUID 和原名称组成。首次有效提交才生成 ID，同原名称的重试复用它；busy 时禁止重复点击、Enter 提交和误关闭。
`networkUnavailable`、`serviceUnavailable`、`invalidResponse` 和 `conflict` 按不确定结果处理，冻结原名称与 ID，重试只发送原参数。
不确定性在该意图内保持，直到成功或明确放弃；后续重试的明确拒绝不能证明先前请求没有成功，不能据此解冻名称。
未知异常归入 invalidResponse，不展示原文。只有从未出现不确定结果的明确拒绝后才允许编辑；原名称改变时，下一次提交建立新意图 ID。
不自动重试，不以 timeout、网络恢复或关闭重开静默生成替代请求。

不确定意图关闭前必须明确确认：请求可能已经成功；关闭后无法继续该次重试；再次创建可能产生另一个组织。
该确认在当前对话框完成，不叠加多层对话框。保留操作返回原表单，放弃操作才关闭。
创建意图仅在当前对话框内存保留，不写 Drift、偏好、缓存、日志、同步队列或 durable retry；页面提前说明关闭 App 后不恢复。
取消、退出身份或关闭 App 都不能撤销已经发送的 Backend 请求。

对话框记录开窗时的 trusted app user，并在每次提交前确认仍是同一 ready 账号。
它观察 `AppSession.changes`；账号不再 ready 或 app user 改变时立即清除旧表单，不允许提交或展示迟到结果。
它只清理自己持有的 controller／subscription，不关闭 gateway 或 AppSession。

十种既有 typed failure 都有脱敏中英文提示。失败保留表单，明确拒绝可修正，不确定结果可同意图重试或确认放弃。
成功关闭对话框并提示“组织已创建，当前项目未切换”，不显示内部 IDs 或原始 response。
创建只产生 workspace、membership 和首位 owner，receipt 没有 project；当前上下文又必须含 project 与 questionnaire。
因此本切片不刷新或伪造组织目录，不创建组织项目，不自动选择上下文，不把 owner 推导为项目 capability。

同一个 startup gateway 经 `_ReadyApp` 传给 `ProductionHomeShell`，仍由 composition root 负责关闭。
入口沿用项目菜单、既有主题与对话框；不新增主导航、route、视觉系统或第二套产品文档。
键盘提交／Escape／焦点返回、状态 live region、48 dp 控件、小屏与大字号属于本切片验收，不以颜色或 spinner 单独表达状态。

`TEST-070` 和 `MANUAL-060` 覆盖 UI 状态、请求意图、身份边界、既有 gateway／生命周期回归与证据范围。
本切片不修改 Backend、数据库、权限、邀请 UI／目录／投递、组织项目／context discovery／selection、跨重启恢复、删除或生产配置。
synthetic widget／视觉检查和六平台 build 不等于真实身份、部署服务、真实组织或真人平台操作已经验收。

#### Slice 7U：当前账号的只读组织目录

7U／Issue #332 提供“我的组织目录”的 PostgreSQL reader 与 Backend GET，决策见 [ADR-0182](./adr/0182-organization-directory-is-membership-scoped.md)。
它只返回可信当前 active 账号具有有效 organization membership、且 `deleted_at IS NULL` 的 organization workspace。
同一账号的个人 workspace、其他账号组织、future／ended membership 和恢复期组织不在结果内。
目录包含尚无项目的组织，不依赖 owner、project membership、questionnaire、管理分析或其他 capability；空目录是正常结果。

0089 增加 `app_data.list_organizations_for_identity_v1(trusted_issuer text, trusted_subject text)`，仅返回 `organization_workspace_id uuid` 与 `organization_name text`。
identity 必须按原 issuer／subject 精确查找，不 trim、normalize、bootstrap 或执行 7A 创建资格检查。
NULL、去掉 U+0020 后空值、原 issuer 超过 2048 字符或原 subject 超过 512 字符返回 `22023 invalid organization directory identity`。
没有映射到 active app user 时统一 `42501 organization directory forbidden`，不区分未知、inactive、deletion_pending、deleted 或去关联。

一次 `clock_timestamp()` 取样与同一个 SQL 查询快照同时验证 active user、organization membership 的 `[active_from_utc,inactive_from_utc)` 和 workspace 状态。
结果按原名称 `COLLATE "C"`、workspace UUID 排序，名称原样返回，同名组织不合并；不分页，不设任意数量上限或静默截断。
这是读取时的目录快照，不保证响应后资格仍有效；后续操作仍单独重新授权，不增加读锁协议或写入审计。
reader 为 VOLATILE、SECURITY DEFINER、固定 `search_path=pg_catalog`，复用既有可信 owner；显式撤销 PUBLIC 的函数权限，runtime 仅获该函数 EXECUTE，不获底表 SELECT 或新的 private 权限。

唯一读取入口为 `GET /v1/organizations`，与既有 POST 创建按 method 共存；它取代 7E 对该 GET 尚未实现时的 404 行为，不改变 POST 合同。
router 只匹配 canonical raw path。wrong method、encoded／dot segment、重复／尾 slash 或 extra path 返回通用 404，不认证、不读 body、不调用 store。
有效 GET 顺序为 strict Bearer → generic identity verifier → 拒绝任何 query（含裸 `?`）或声明 body → 检查 dedicated store → 一次参数化 reader → await → response。
GET 不解析 body；`Content-Length` 缺省或精确 `0` 且无 `Transfer-Encoding` 才算无 body。复用既有声明检查，不引入 GET JSON reader。

成功 `200` root 精确为：

```json
{"organization_directory_contract_id":"organization-directory:v1","organizations":[]}
```

数组每项精确包含 `organization_workspace_id` 与 `organization_name`。UUID 必须是小写 canonical 形状，名称是去掉两端 U+0020 后非空的原数据库字符串。
不把 7B／0084 的新建名称上限或 Unicode validator 倒灌到旧组织的读取；不修剪、改名、合并或重新排序。
错误字段／类型、非法 UUID／名称、重复 UUID 或未知数据库结果失败关闭。响应不附加 owner、membership、project、能力、业务时间或账号资料。

错误 root 精确为 `{ "error": { "code": "stable_code" } }`：query／声明 body 为 `400 invalid_organization_directory_request`，未认证为 `401 unauthenticated`，exact DB forbidden 为 `403 organization_directory_forbidden`，缺配置、无效 trusted identity、parser 或未知异常为 `503 organization_directory_unavailable`。
所有响应固定 JSON UTF-8 与 no-store，不回传或记录 token、身份、SQL、原始异常或目录内容。
production composition 注入独立 Postgres store，复用 generic verifier 与 pool，不增加环境变量或数据库连接。

`TEST-071` 与 `MANUAL-061` 覆盖数据库、HTTP、runtime bridge、ACL 与恢复验证。
7U 不实现 Flutter、UI、全 App 搜索、账号／成员目录、owner flag、分页、项目创建／选择、组织恢复／删除、缓存、离线或生产配置。
本地 synthetic PostgreSQL／HTTP 和 CI 不证明 production identity、部署、真实组织或真人平台操作。

#### Slice 7V：在 App 查看我的组织

7V／Issue #333 消费 7U 的只读合同，增加独立 Flutter gateway、App composition 与现有项目菜单中的“我的组织”对话框。
它复用 ADR-0182、既有 IdentitySession、pathless Backend URI validator 与 Material 3，不改变 Backend、数据库、成员关系或项目权限。

`OrganizationDirectoryGateway.list()` 返回 `OrganizationDirectorySuccess(organizations)` 或 `OrganizationDirectoryRejected(code)`；`close()` 沿用既有 client ownership。
entry 是不可变的 `OrganizationDirectoryEntry`，仅含 `organizationWorkspaceId` 与 `organizationName`；success 在构造时持有不可修改的列表。
typed failure 固定为 notConfigured、unauthorized、invalidRequest、forbidden、serviceUnavailable、networkUnavailable、invalidResponse，不引入 POST 的 conflict、invalidJson 或 payloadTooLarge。

HTTP adapter 只发送 `GET /v1/organizations`，使用 Accept JSON 与 Bearer，不发送 query、selector、body、Content-Type 或幂等键。
响应必须具备 JSON UTF-8 与 no-store；200 必须是精确两字段 root、固定 `organization-directory:v1`、精确两字段 row、小写 canonical UUID、ASCII-space btrim 后非空的原名称，且无重复 UUID。
顺序、同名组织和历史原名称原样保留，不 trim、不按创建 validator 重验、不排序、不合并、不截断数量。
只有合法 headers 与 exact error shape 的 `401 unauthenticated` 才触发一次 token refresh，并向同一 URL 重发无 body GET；第二次 401 为 unauthorized。
400／403／503 只映射 7U 的 exact code，network／timeout 为 networkUnavailable，其余 status、header、JSON、字段或未知异常为 invalidResponse，不输出原文。

空 `BACKEND_BASE_URL` 使用无网络 deferred；非空非法配置同步失败，URI 验证通过后才分配 client。
HTTP gateway 接管传入 client，重复 close 只关闭一次；不关闭 IdentitySession，不把目录或失败写入 Drift、偏好、日志、缓存、离线或同步队列。
`AppDependencies.organizationDirectoryGatewayBuilder` 接收同一 startup IdentitySession，production 使用 factory，缺省 builder 使用 deferred。
`AppStartupReady.organizationDirectoryGateway` 暴露同一实例，后续启动失败、启动完成前移除 App 与正常 dispose 都只关闭已创建的 gateway 一次。
该实例经 `_ReadyApp` 传给 `ProductionHomeShell`，仍只由 composition root 关闭。

所有 ready 登录账号都能从 `project-context-menu` 打开目录，不按当前 personal／organization、owner 或 capability 隐藏；未登录没有入口。
打开时只加载一次，之后只显式刷新，不自动轮询；busy 防止重复刷新，但读取期间仍能关闭。
每次刷新先清除旧列表，失败不显示过期数据或伪装为空结果。成功显示原名称与可选择文本形式的完整组织 UUID，同名条目仍可区分。
组织行不是可点击的上下文选择器，不提供 owner、成员、项目、邀请或管理操作。查看、刷新、关闭均不创建／选择项目，不改变当前 context，也不刷新项目目录。
创建成功后，下次打开“我的组织”重新读取；本切片不增加自动跳转或创建后的后台列表请求。

对话框捕获开窗时的 ready appUserId，并观察 AppSession。账号不再 ready 或 appUserId 改变时清空数据、禁用再读取并忽略迟到结果。
该失效状态在本次开窗内保持；同一对话框不能在账号恢复后复活旧列表。相同账号的项目变化不被当成目录 selector。
关闭／移除后忽略晚到结果，不关闭共享 AppSession 或 gateway，也不声称取消已经发送的 Backend 请求。

初始 loading、成功、空目录、刷新和全部失败均有中英文状态；使用 live region、键盘／Escape／焦点返回与 48 dp 控件。
长名称和完整 UUID 必须可读，列表自然滚动，不因 320×568／200% 字号、宽屏或暗色主题裁切必要内容。
沿用局部 Material 对话框，不增加主导航、route、视觉系统、持久化或第二套产品文档。

`TEST-072` 与 `MANUAL-062` 覆盖 gateway、身份与关闭边界、真实 App 接线、UI 状态和相关回归。
synthetic widget／视觉与六平台 build 不证明 production identity、部署、真实组织或真人平台操作。

#### Slice 7W：无下游关系成员自助退出

7W／Issue #336 增加 DB 与 Backend HTTP 操作，服务于刚接受邀请、尚未参与组织项目的成员。
完整合同见 [ADR-0183](./adr/0183-bare-organization-membership-self-leave.md)；这是一个受限的 membership end，不是完整组织退出 UI。

0090 bridge 为 `app_data.leave_organization_membership_for_identity_v1(text,text,uuid,uuid)`，依次接收 trusted issuer、subject、request、workspace；private writer 为 `app_private.leave_organization_membership_v1(uuid,uuid,uuid)`，依次接收 resolved actor、request、workspace。
identity 原值精确匹配 active app user，沿用原 issuer 2048／subject 512 字符与 ASCII-space 空值检查，不 normalize、bootstrap 或复用创建资格。
首次执行固定 request → actor row → governance → membership 锁序，取得全部锁后以一次 `clock_timestamp()` 重读资格并结束 membership。
只允许当前且 `inactive_from_utc IS NULL` 的成员；任何已排定结束、仍有效或未来有效 owner assignment、任何项目成员历史、同组织任何未结束对象分配都统一 forbidden。
过去已结束的 owner 历史不阻止退出；其他成员、项目、capability、对象分配与当前项目均不修改。

成功原子写一条 membership end、一条独立 claim 与一条 value-free audit；四字段 receipt 为 `membership_self_leave_contract_id`、`organization_workspace_id`、`organization_membership_id`、`effective_at_utc`。
contract 固定 `organization-membership-self-leave:v1`，数据库保存同一未截断时间，HTTP 按既有 adapter 规范输出 UTC 毫秒。
exact request、active actor 与 workspace 只读重放旧 receipt，不重新要求 membership 当前有效；重新入组后再次退出必须用新 request UUID。
actor／workspace drift、actor 去关联或本 family tombstone 返回 conflict。恢复期禁止首次执行，仅保留 live exact replay。
claim 只有 actor 是可一次性去关联的 FK；审计不保存 actor、名称、身份、token、PII 或自由文本。其余 claim／audit 追加不可变，具体 allowlist 与未来 purge 锁序见 ADR-0183。

唯一入口为 `POST /v1/organizations/:organizationWorkspaceId/membership-self-leave`，body 精确为 `{ "request_id": "uuid" }`。
canonical raw path 先匹配；有效入口依次验证 strict Bearer／generic identity、禁止任何 query（含裸 `?`）、path UUID、dedicated store、实际 1 MiB 上限 JSON body，然后等待一次参数化 bridge 调用。
路径或 body 不能提交 actor、membership、时间、owner、project 或 capability；不查询当前项目，也不执行 Auth user lookup。
成功 200 只返回固定四字段、小写 canonical UUID、有限 UTC 时间且 workspace 与请求一致。全部响应 JSON UTF-8、no-store，错误精确为 `{ "error": { "code": "stable_code" } }`。

| 条件 | HTTP status 与 code |
| --- | --- |
| 未认证 | `401 unauthenticated` |
| 非 canonical route／wrong method | `404 not_found`，不认证或调用 store |
| query／path／body 形状或 exact DB invalid request | `400 invalid_organization_membership_self_leave_request` |
| 空 body／非法 JSON；超过实际 body 上限 | `400 invalid_json`；`413 payload_too_large` |
| exact DB forbidden，包括 owner／下游关系 | `403 organization_membership_self_leave_forbidden` |
| exact DB idempotency conflict | `409 organization_membership_self_leave_conflict` |
| 缺配置、invalid trusted identity、未知 DB／parser／adapter | `503 organization_membership_self_leave_unavailable` |

`TEST-073` 与 `MANUAL-063` 覆盖时间／并发、重放、依赖拒绝、ACL、Backend transport 与 Docker restore。
不实现 Flutter、成员移除、owner relinquish、项目或对象级递归撤权、敏感缓存清除、邀请预览、删除／恢复／purge writer 或生产配置。
现有组织 target writer 尚未开放；未来接入时必须另定与退出共同使用的授权、锁与撤权合同。synthetic 与 CI 不证明真实用户退出、生产部署、PII 清除或真人平台运行时。

#### Slice 7X：成员自助退出 Flutter 网关与生命周期

7X／Issue #338 只消费 7W／ADR-0183，增加独立 Flutter gateway 与 App composition；不新增退出按钮或修改组织目录。
`OrganizationMembershipSelfLeaveGateway.leave()` 只接收 named `requestId` 与 `organizationWorkspaceId`，返回 Success 的不可变四字段 receipt 或 Rejected 的固定 code；`close()` 只释放自有资源。
failure 固定为 notConfigured、unauthorized、invalidJson、payloadTooLarge、invalidRequest、forbidden、conflict、serviceUnavailable、networkUnavailable、invalidResponse，没有 targetAlreadyOwner 或下游依赖专用分类。

gateway 在取得 token 或联网前验证输入 UUID，并将合法大小写规范为小写。POST 路径与 body 精确沿用 7W，无 query、额外 selector 或 Idempotency-Key，不生成 UUID。
200 parser 验证 JSON UTF-8／no-store、四个 exact keys、固定 `organization-membership-self-leave:v1`、小写 canonical workspace／membership UUID、与请求 workspace 相同和合法 UTC 毫秒时间。
其他响应只接受 7W exact status／code／shape；网络或 timeout 为 networkUnavailable，无法验证的响应及未知异常为 invalidResponse，不保存或输出内部原文。
只有完整合法的 `401 unauthenticated` 才刷新 token 一次，向同一 URL 重发同一 JSON body 与 request UUID；第二次 401 为 unauthorized，不循环，不自动重试业务失败。

receipt 只证明这个 request 的结果，不证明 membership 现在仍结束；重加入后的新退出意图需要调用者提供新 UUID。
空 Backend 配置使用 deferred；非法非空配置在分配 client 前同步失败。复用既有 pathless URI validator、IdentitySession 和 http，gateway 只关闭 client 一次，不关闭共享 session。
不写 Drift、缓存、偏好、日志、同步队列或持久化 receipt，不提供跨重启恢复。

AppDependencies 的可选 builder 缺省 deferred，production 使用 factory，并传同一 startup IdentitySession。
AppStartupReady 暴露同一 gateway；后续启动失败、启动完成前移除 App 和正常 dispose 都只关闭一次，保持既有资源生命周期。
本切片不向 controller／UI 发出请求，不增加 `_ReadyApp` 功能接线，不刷新目录或切换项目。

`TEST-074` 与 `MANUAL-064` 覆盖 strict wire、重试意图、配置和三类关闭路径。
没有 DB／Backend／权限变更，也不实现完整退出、级联撤权、敏感缓存清除或生产配置；synthetic 与 build 不代表真人或生产退出已验收。

#### Slice 7Z：在我的组织安全退出无下游关系的成员身份

7Z／Issue #342 把 7V 组织目录、7X 退出 gateway 和本地敏感缓存清除接成一个用户路径。
用户只能明确选择本次目录中的一个组织；确认页显示原名称、完整组织 UUID、7W 资格限制，以及“先清除本设备匹配缓存，再提交退出”的影响。
本次 membership 的任何项目成员历史、当前或未来 owner、未结束的组织对象分配仍由 7W 拒绝；不开放级联退出或替他人移除成员。

确认时生成一次 UUID-v4，仅在本对话框保存 request 与所选组织。每次提交或重试先调用 AppSession 的窄清除入口；Widget 不取得 external subject、token 或 Vault。
Vault 同步失效该 subject 的旧请求代次，在既有串行队列内解读唯一快照，并 exact 比较 workspace。
匹配时先持久化 `organizationLeaveRequested` 锁再删除；无快照或其他 workspace 返回 `notPresent`，其他 workspace 密文与已有锁保持原样。
无法读取或判断归属时返回 `unavailable`，不盲目清除；删除失败返回 `pending`，不解除锁。
只有 `deleted`／`notPresent` 且原账号仍可信，才调用退出 gateway；未启用离线 Vault 时视为无缓存。
因此服务端拒绝或网络失败也不会恢复已经预清的缓存。确认页必须在提交前说明这一代价。

清除前后同时核对可信 app user、实时登录 subject 和会话代次，清除后／HTTP 前再次同步核对。
退出 HTTP gateway 绑定一次不间断登录，等待 token、HTTP 或单次 401 refresh 后均复核；账号变化、注销后回到同一账号、gateway close 或 identity stream 失效都会拒绝迟到结果，不把原请求交给新账号。
同账号 token 更新本身不改变 gateway 的请求身份；UI 的可信上下文失效仍停止该窗口。

网络不可用、服务不可用或无法验证响应是结果不确定，保持同一 UUID 和组织，只有用户主动重试才发送；不增加自动重试或持久化恢复。
一旦结果不确定，后续本地清除失败或明确拒绝也不能静默丢弃该状态。关闭时须确认放弃本窗口重试，并提示重新读取组织目录。
busy 阻止重复提交；注销、账号变化或 dispose 使旧 UI 回应失效。清除失败不发送 HTTP，也不显示退出成功。
成功只表示这次请求已完成；父目录重新读取，不按 receipt 盲删组织行。重新入组仍可能出现在新目录里，新退出须重新确认并生成新 UUID。
当前项目不切换，目录、receipt 和请求意图不进入 Drift、Outbox、日志或偏好。

界面沿用 Material 3，支持中英文、键盘／Escape、焦点返回、live region、48 logical pixel 触控、小屏及 200% 字号。
`TEST-075`／`MANUAL-065` 覆盖该路径。当前正式组织 target writer 与组织 SessionContext 尚未开放；未来开放时必须补充本次退出期间对新组织 PII 请求的作用域门禁，不能把本进程旧请求 fence 当成跨进程或永久 workspace 撤权。
本切片不修改 DB／Backend、组织权限、完整成员退出、删除恢复或生产配置，也不增加持久 request、workspace tombstone 或多 workspace 缓存。
本地可控存储／identity／Widget 与 CI build 只证明 synthetic 合同，不证明真实设备物理清除、production identity、部署端点或 Apple 行为。

#### Slice 7AA：绑定收件人预览并确认接受组织邀请

7AA／Issue #344 让现有账号从“我的组织”输入已知 invitation UUID，先核对组织名称与有效期，再明确接受。
用户已允许这一限域的入组前读取；它是私有组织目录之外的例外，见 [ADR-0184](./adr/0184-bound-recipient-organization-invitation-preview.md)。UUID 只是 selector，不是身份凭证。

数据库只新增 `app_data.preview_organization_directed_invitation_for_identity_v1(text, text, uuid)`。函数名省略 `account`，以保留 `_v1` 并遵守 PostgreSQL 的 63-byte 标识符上限。
参数依次为 `trusted_issuer`、`trusted_subject`、`requested_invitation_id`；不 trim、normalize、bootstrap，也不复用组织创建资格。
函数为 `VOLATILE SECURITY DEFINER`、`search_path = pg_catalog`，复用成员校验器的非 runtime owner，仅给 runtime EXECUTE，不给 PUBLIC 或表直读权。
一次 `clock_timestamp()` 与同一查询快照核对 exact identity、active target、绑定 claim、组织状态与 target 当前 membership。
claim 的 inviter／target 不能已去关联，acceptance 必须为空，读取时间必须早于 expiry；workspace 须为未删除的 organization，target 不能已有当前成员关系。
不重验邀者的当前 owner 身份，不读取 tombstone 详情，不取得写锁，不写 membership、claim 或 audit。
非法 identity、空 typed UUID 与无权读取分别沿用既有 invitation identity／request／forbidden SQLSTATE 和固定 message；所有不可见邀请状态统一 forbidden。

HTTP 固定为 `GET /v1/organization-directed-account-invitations/:invitationId`，无 query 或 body，认证先于形状与 store 检查。
原始 URL 中的编码、dot segment、额外路径或错误 method 不经归一化别名到达其他入口。成功与错误均使用严格 JSON／`no-store`。
成功只有下列四个字段，不附加 workspace、target、inviter、成员状态或权限：

```json
{
  "organization_invitation_preview_contract_id": "organization-directed-account-invitation-preview:v1",
  "invitation_id": "uuid",
  "organization_name": "组织原名称",
  "expires_at_utc": "UTC RFC3339 timestamp"
}
```

SQL 时间保留完整精度，HTTP 输出 canonical lowercase UUID 与 UTC 毫秒时间。名称沿用组织目录边界并保留原值。
既有 invitation store／gateway 增加 `preview` 和独立不可变 preview result；它不是操作 receipt，也不重新定义 create／accept receipt 或十种客户端错误。
共享 HTTP 请求入口在 token、HTTP 和一次 401 refresh 前后绑定不间断原登录；换账号、注销再登录、stream 失效或 close 都不能借用新凭证或返回旧账号内容。

确认页只显示在线验证的名称、有效期与“只加入组织，不加入项目或取得权限”的说明。用户可返回修改 invitation UUID；修改后旧预览失效。
只有用户明确确认才调用现有 accept。客户端时间仅用于展示，不代替数据库 expiry 判定；预览成功后资格仍可能变化。
接受结果不确定时，在同一窗口保留相同 invitation UUID，由用户主动重试接受，不以再次预览成功作为重试前提。
因为首次接受可能已经完成，之后预览会 forbidden，而旧 accept 仍可 exact replay。关闭不确定结果须提示重新读取我的组织。
成功回执只表示历史接受操作；父目录重新在线读取，不按回执添加成员行，不切换项目，不解除已有离线 PII 锁。

AppSession 在异步清除旧缓存前发布非 ready 状态，隐藏旧账号内容；旧清除完成不能覆盖后来的会话。
窗口在会话失效、账号变化或 dispose 后清除预览并拒绝迟到结果。preview、invitation UUID、receipt 和重试意图仅在窗口内存，不写 Drift、Outbox、偏好或日志，不自动写剪贴板。
界面采用既有 Material 3，对关键状态置顶并保证窄屏、大字号、键盘、焦点和 live region 可用。
`TEST-076`／`MANUAL-066` 覆盖数据库权限与只读边界、Backend、gateway、UI、composition 及会话切换。
本票不实现创建邀请 UI、邮件投递、未注册账号、分享链接、收件箱、revoke、审批、项目成员或 capability；本地 PostgreSQL／Flutter 和 CI 不证明生产身份、部署或真实 Apple／设备行为。

#### Slice 7AB：组织写入意图不跨登录

7AB／Issue #346 把已用于 invitation／self-leave 的登录连续性检查补到 organization creation 和 owner transfer 两个 HTTP gateway。
它修复的是客户端意图与凭据不一致：UI 丢弃迟到结果，不能阻止仍在等待 token 的网关继续写入。

有效请求开始时捕获登录主体，并在整个操作期间监听 identity changes。只比较最终 subject 不够，因为注销后重新登录同一账号也必须结束旧意图。
首次 token、HTTP、合法 401 刷新及第二次 HTTP 后均复核；stream 失败／结束、current 状态变化与 close 也会使请求失效。
身份失效优先映射各模块既有 `unauthorized`，包括迟到异常；正常同一登录内的 token 更新不视为换账号。
最后身份检查之后不等待监听清理，避免清理等待期间再次出现身份变化窗口；清理异常不得逸出 typed result。[ADR-0179](./adr/0179-organization-owner-transfer-flutter-gateway-contract.md) 已显式补入此次优先级与生命周期修订。
保持原始 body、request UUID、一次合法 401 重试、strict receipt 和输入校验顺序，不新增错误类别或含身份资料的日志。

creation client close 改为幂等，owner transfer 保持幂等 close。等待 token 时 close 后不再发送；HTTP 已发后 close 不再交付成功；有效的 close 后调用不取 token。
两者只关闭自有 client，不关闭共享 `IdentitySession`。已发出的写入可能完成，客户端检查不是服务端回滚，也不替代 Backend 的权限校验。
creation 已有操作页面；owner transfer 在本切片仍只有 gateway 与 composition，没有新增操作 UI。
`TEST-077`／`MANUAL-067` 覆盖两个模块的先红后绿复现及既有 UI／composition 回归；不修改 Backend／SQL，不重复未改的本地 DB 实验，不把 synthetic 或 CI build 当生产身份与真人平台证明。

#### Slice 7AC：邀请与退组的监听清理不延迟结果

7AC／Issue #348 修复 7AB 复核期间确认的两个同类路径：invitation 共享请求方法和 membership self-leave。前者统一覆盖 create、preview、accept。
旧实现在选定 typed result 后等待监听取消，期间已无法完整观察身份变化；清理错误还可能覆盖结果并直接抛出。
修复沿用 7AB 的局部时序：保持监听直到 token／HTTP／单次 401／parser 完成，同步发起取消并吸收清理 Future 的错误，再做最后身份与 close 检查；此后不再等待。
未完成的清理 Future 不阻塞交付。已知登录失效仍优先返回既有 `unauthorized`，包括 self-leave 的迟到失败；同步清理异常不泄露原文。
`TEST-078`／`MANUAL-068` 覆盖清理 gate、异步清理错误及清理启动时的身份／close 漂移，保留原输入、body、UUID、401 和 strict parser 合同。
本票不增加公共抽象、错误类别、UI、Backend、SQL、依赖或持久化，不关闭共享 identity，也不承诺撤销已发送的服务端写入。

#### Slice 7AE：按已知账号编号创建定向邀请

7AE／Issue #351 在“我的组织”的单个组织行接入现有 invitation create gateway。使用者须已持有收件人的内部账号 UUID；此界面不提供账号搜索、成员目录、邮箱解析或本人编号展示。
目录没有 owner 标志，因此入口说明只有当前有效所有者可以创建，但不把行可见性当作权限证明。Backend 在原有锁后授权边界判断所选组织和 target；403 不透露账号是否存在。

对话框固定所选组织，只接受格式有效的 target UUID。首次有效提交生成安全 invitation UUID；相同意图的主动重试复用该编号，不因重复点击增加请求。
network／service unavailable、invalid response、意外异常及 conflict 按不确定结果处理，冻结组织、target 与 invitation UUID。后续确定性失败也不能解除冻结；用户只能重试原请求，或确认放弃本页重试信息。
提交期间阻止重复提交与关闭；关闭或放弃都不代表服务端撤销。不会持久化意图、自动重试或新增撤销接口。

成功后在本页保留原有五字段创建回执，展示 invitation UUID 和服务端签发／过期 UTC 时间。复制只由用户明确触发，内容仅为 invitation UUID；复制失败可再次复制，不重新创建邀请。
界面说明邀请没有自动投递，须把编号交给绑定收件人，由对方在线预览并明确接受。历史创建回执不证明发起者仍是 owner，也不证明邀请当前仍可接受。
创建不改变目录成员关系、当前项目、owner、project membership 或 capability。

会话失效、换号、同账号注销重登和离开页面都清除输入、编号及回执，拒绝迟到结果。页面不关闭共享 gateway 或 AppSession；复制前重新核对会话，失效后不再发起复制。已经由用户交给系统剪贴板的内容不由本页追踪或撤回。
`TEST-079`／`MANUAL-069` 覆盖交互、固定意图、错误、复制、会话与目录接线。界面沿用既有 Material 3，保证中英文、320×568、200% 字号、键盘、焦点、live region 与触控目标可用。
本票不改 Backend／SQL／依赖；7AF 另行补充本人编号显示。本地 Widget、渲染与 CI 不证明邮件投递、生产身份、部署或六平台真人行为。

#### Slice 7AF：显示并复制本人账号编号

7AF／Issue #354 在“我的组织”显示当前 ready `AppSession` 的 trusted `app_user_id`。该 UUID 已由现有 session context gateway 校验；页面不发新请求，也不从 external subject 或邮箱推导编号。

编号在空目录或目录加载失败时仍可见。用户可以显式复制；成功和失败均更新 live region，失败后可重试。登录失效、换号或同账号注销重登会立即隐藏旧编号和复制操作。此功能不显示其他用户、不增加账号搜索或成员目录，也不改变邀请权限与服务端校验。
`TEST-080`／`MANUAL-070` 覆盖显示、复制、失败、会话隔离和可访问性。本地 Widget 与 synthetic Clipboard 不证明真实设备、生产身份、部署或实际投递。

#### Slice 7AG Spec：固定可分享加入链接与 owner 审批合同

7AG／Issue #356 固定“可分享 link → authenticated application → current owner approval”的首版合同。持有 link 只允许读取最小组织预览并提交申请，不能直接进入组织。当前仓库没有组织级成员管理 capability，因此首版只允许 current active owner 创建 link 和批准申请；不把项目级报告 capability 借作组织授权。

link 和 application 使用两个独立 UUID、claim／tombstone／request-lock family。
link 连续有效 168 小时，可供多个 active 非成员分别申请；同一 actor／link 只保留首个 application ID。
application 自提交起另有连续 168 小时生命周期，提交后不再依赖 link 是否到期。
current member 的首次提交、未知或不可用 selector、恢复期、过期及资格失败统一 forbidden。

live link claim 的 creator 不同或 live application claim 的 applicant 不同也统一 forbidden。
同一 creator 的 workspace drift、同一 applicant 的 link drift、同 actor／link 换 application ID，以及 create／submit 遇本 family tombstone 固定 conflict。
approval 遇 application tombstone 固定 forbidden，因为 value-free tombstone 不保存 workspace，不能据此向其他组织 owner 暴露已清除 UUID。

创建 link 的 exact replay 仍要求同一 active creator identity，但不重验其当前 owner 状态。
提交申请的 exact replay 仍要求同一 active applicant，但不重验 link expiry 或 current membership。

已批准申请可以重放同一历史 approval receipt；重放者必须仍是 current active owner。
它不要求原 approver 仍存在，也不重建 membership。
批准后 applicant 的账号去关联、账号状态或 membership 变化不阻止该历史重放。
link creator 引用在账号终结时去关联后，link 仍按原期限供其他合格账号使用。
去关联的 creator 不能重放创建，pending application 的 applicant 去关联后不能获批。

成功结果分为四种 exact typed row：

- link create：`organization_shareable_join_link_contract_id text`、`link_id uuid`、`organization_workspace_id uuid`、`issued_at_utc timestamptz`、`expires_at_utc timestamptz`；
- preview：`organization_shareable_join_link_preview_contract_id text`、`link_id uuid`、`organization_name text`、`expires_at_utc timestamptz`；
- application submit：`organization_shareable_join_application_contract_id text`、`application_id uuid`、`link_id uuid`、`organization_workspace_id uuid`、`submitted_at_utc timestamptz`、`expires_at_utc timestamptz`；
- approval：`organization_shareable_join_application_contract_id text`、`application_id uuid`、`organization_workspace_id uuid`、`organization_membership_id uuid`、`approved_at_utc timestamptz`。

前三种 contract ID 依次固定为 `organization-shareable-join-link:v1`、`organization-shareable-join-link-preview:v1` 和 `organization-shareable-join-application:v1`。
approval 与 submit 共用 application contract ID，但保持不同的 exact row shape。
receipt 不含 actor、applicant profile、email、owner、capability、replay flag 或自由字段。未来 HTTP 只输出 canonical lowercase UUID、UTC 毫秒时间、严格 JSON UTF-8 和 `no-store`。

SQL seam 固定为四个 `app_data` exact-identity 函数和三个 private writer：

- `create_organization_shareable_join_link_for_identity_v1(text,text,uuid,uuid)` → `create_organization_shareable_join_link_v1(uuid,uuid,uuid)`；
- `preview_organization_shareable_join_link_for_identity_v1(text,text,uuid)` 直接执行只读查询；
- `submit_organization_shareable_join_application_for_identity_v1(text,text,uuid,uuid)` → `submit_organization_shareable_join_application_v1(uuid,uuid,uuid)`；
- `approve_organization_shareable_join_application_for_identity_v1(text,text,uuid,uuid)` → `approve_organization_shareable_join_application_v1(uuid,uuid,uuid)`。

每个 `app_data` 函数先接收 `trusted_issuer`、`trusted_subject`；private writer 则先接收 `trusted_actor_app_user_id`。
create 的 UUID 顺序是 link、workspace；submit 是 application、link；approve 是 application、workspace。
所有 selector 参数使用 `requested_` 前缀。七个函数均为 `VOLATILE SECURITY DEFINER`，并固定 `search_path = pg_catalog` 和既有非 runtime owner。
approve identity 函数名恰为 PostgreSQL 上限 63 个 ASCII 字节，实现和结构检查不得依赖静默截断。

数据库稳定错误只使用：`22023 invalid organization shareable join identity` → `organization_shareable_join_unavailable`、`22023 invalid organization shareable join request` → `invalid_organization_shareable_join_request`、`42501 organization shareable join forbidden` → `organization_shareable_join_forbidden`、`22023 organization shareable join idempotency conflict` → `organization_shareable_join_conflict`。未知 SQLSTATE、message、constraint、row shape 或内部异常统一 unavailable；后续 transport 再固定 route、status、body 顺序与 parser。

approval 必须先确认调用者是 requested workspace 的 current active owner，再分类 application。
unknown application、live claim workspace 不符和其他资格失败统一 forbidden，不得用 conflict 暴露跨组织 application 是否存在。
application tombstone 同样返回 forbidden；它只保存 family 与 UUID，无法在清除后证明原 workspace。

首次路径采用 ORG-028 的全局锁序。approve 不回头取得 link request lock，因为 application 已是独立事实；这既保留申请自己的期限，也避免 application → link 的反序。全部资格和 expiry 都在锁后按一次墙钟重读；失败不留下 claim、membership 或 audit 的部分写入。恢复期冻结新写入，精确重放保持只读；组织清除在既有 family 后追加 shareable link 与 join application，账号清除先锁完整受影响 request 集合再去关联 app-user 引用。

exact replay 使用不写业务事实的缩减锁序，并在最后一把锁后重读：

- link create replay：link request → creator app-user row；
- application submit replay：link request → application request → applicant app-user row；
- approved application replay：application request → current approver app-user row → requested organization governance lock。

approval replay 不锁 applicant 或 membership，因为两者后来可能已去关联或结束。
它不能先取 governance 再取 user row，也不能省略 governance 后直接返回历史 receipt。

`TEST-081`／`MANUAL-071` 覆盖身份、资格、两个 168 小时生命周期、首申请唯一性、精确重放、锁序、并发 membership、稳定错误、最小 receipt、value-free audit、ACL、恢复与清除边界。本票只修改 Product Spec、ADR 与学习文档；不新增 migration、Backend、Flutter、deep link、列表、profile、reject、revoke、rotation、通知、项目权限或生产证明。

#### Slice 7AH：实现可分享加入链接数据库合同

7AH／Issue #358 用 0092 实现 7AG 的 link 子集。

数据库增加 shareable link claim、value-free tombstone 和 append-only audit。SQL seam 只有 private create writer、exact-identity create bridge 和只读 preview bridge。

application submit 与 approval 留给后续切片，0092 不建立 membership。

create 首次路径采用 link request → creator app-user row → governance → creator membership 锁序。全部锁取得后重读资格，再读取一次 `clock_timestamp()`。issued、claim、audit 和 receipt 使用该时间，expiry 精确晚 168 小时。精确重放只锁 link request 与 creator row，要求同一 active creator 和 workspace，但不重新要求 owner 或 current membership。

preview 只按已知 link UUID 返回 contract、link、组织原名称与 expiry。它要求 exact identity 仍映射 active 账号，并在一次只读查询中排除未知、过期、非 organization 和 recovery workspace；creator 已去关联不阻止其他 active 账号预览。preview 不取写锁、不写 claim／audit，也不保留后续申请资格。

`TEST-082`／`MANUAL-072` 覆盖 0092 的结构、事务、精确重放、稳定错误、去关联、不变约束、最小 ACL、并发、checksum 和 dump／restore。synthetic PostgreSQL 证据不证明 Backend、HTTP、生产 identity、部署、客户端分享、Apple 或真人平台。

#### Slice 7AI：实现可分享加入申请提交数据库合同

7AI／Issue #360 用 0093 实现 7AG 的 application submit 子集。数据库建立完整且 approval-ready 的 application claim。
它也建立 value-free tombstone 和 append-only audit。SQL seam 只增加 private submit writer 与 exact-identity submit bridge。
7AI 本身不实现 approval 或 membership 写入；7AJ／0094 实现数据库 approval。Backend、HTTP、Flutter 和 deep link 仍未实现。

首次 submit 采用 link request → application request → applicant app-user row → governance → applicant membership 锁序。全部锁取得后重读并物化 application、link、账号、workspace 和 membership 事实，再读取一次 `clock_timestamp()`。submitted、claim、audit 和六字段 receipt 使用该时间，application expiry 独立晚 168 小时。

精确重放只锁 link request、application request 和 applicant row，要求同一 active、未去关联 applicant、application 与 link。它不重验 link／application expiry、recovery、current membership 或 approval。

application tombstone、同 applicant／link 的另一 application ID 和同 applicant/application 的 link drift 固定 conflict。未知或过期 link、非 organization、recovery workspace、current member 和错误 applicant 固定 forbidden。历史分类先于首次资格；link creator 后来的 owner、membership、active 或去关联状态不影响合格 applicant。

`TEST-083`／`MANUAL-073` 覆盖 0093 的完整 schema、approval-ready guard、六字段 receipt、时间一致性、精确重放、稳定分类、最小 ACL、零 membership 副作用、锁后失效竞争、checksum 和 dump／restore。synthetic PostgreSQL 证据不证明 approval、membership 建立、Backend、HTTP、生产 identity、部署、Apple 或真人平台。

#### Slice 7AJ：实现可分享加入申请 owner 审批数据库合同

7AJ／Issue #362 用 0094 实现 7AG 的 approval 子集。0094 复用 0093 的 claim、guard 和 audit，只增加 private approval writer 与 exact-identity approval bridge。runtime 只获得 bridge 的 `EXECUTE`。

所有分类前，actor 必须是 requested organization 的 current active owner。首次 approval 采用 application request → 按 UUID 排序去重的 approver／applicant app-user row → requested governance → applicant membership 锁序。全部锁取得后重读并物化资格，再读取一次 `clock_timestamp()`。

首次成功只建立普通 organization membership，并以同一 approved time 推进 claim、追加 audit 和返回五字段 receipt。它不建立 project membership、owner assignment 或 capability。pending application 必须未过期，workspace 必须不是 recovery，applicant 必须仍 active、未去关联且不是 current member。

已批准精确重放采用 application request → approver app-user row → requested governance 的缩减锁序。它仍要求 actor 是 current active owner，但不重验 recovery、applicant、membership 或 application expiry。未知 application、tombstone、workspace drift 和不合格 actor 都固定 forbidden，不产生 approval conflict。

`TEST-084`／`MANUAL-074` 覆盖 0094 的两个函数、五字段 receipt、单一批准时间、最小 ACL、普通 membership 原子写入、精确重放、稳定分类、失败零部分写入、owner／applicant／membership／recovery／expiry 并发、checksum 和 dump／restore。synthetic PostgreSQL 证据不证明 Backend、HTTP、生产 identity、部署、Apple 或真人平台。

#### Slice 7AK：接通可分享加入链接 Backend

7AK／Issue #364 只接通 0092 已成立的 link create 与 preview bridge。创建使用 `POST /v1/organizations/:organizationWorkspaceId/shareable-join-links`，body 精确为 `{ "link_id": "uuid" }`；预览使用 `GET /v1/organization-shareable-join-links/:linkId`，不接受 query 或 declared body。两者首次执行和精确重放都返回 `200`。

Backend 使用通用 verified exact identity，不调用组织创建专用 Auth user lookup、`SessionContext` 或 private writer。

单一 link-family module 负责 raw route、handler、store、PostgreSQL adapter、strict parser 和 wire mapping。它不增加 controller、service 或共享 parser 抽象。store 每次只执行一条参数化 0092 `app_data` bridge query，handler 等待其 settled 后才响应。

raw pathname 和 method 在 URL 归一化前匹配。错误 method、percent encoding、dot segment、重复或尾随 slash 在认证和 body 读取前返回 `404 not_found`。

命中后顺序固定为 Bearer → identity → query／body declaration → path UUID → store → create body。create body 只接受 `link_id`，按共享 1 MiB 实际字节上限处理。preview 不读取 body。

成功响应只含 ADR-0185 的五字段 create receipt 或四字段 preview receipt；UUID 为 canonical lowercase，时间为 UTC 毫秒。稳定 HTTP 映射为 `401 unauthenticated`、`400 invalid_organization_shareable_join_request`、`403 organization_shareable_join_forbidden`、`409 organization_shareable_join_conflict` 和 `503 organization_shareable_join_unavailable`；空／非法 JSON 与过大 body 仍使用共享 `invalid_json`／`payload_too_large`。所有响应为 JSON UTF-8 且 `no-store`。

`TEST-085`／`MANUAL-075` 覆盖 matcher、认证顺序、exact body、1 MiB 边界、strict receipt、bridge SQL、稳定错误、commit Promise gate、production composition 和真实 PostgreSQL runtime integration。本票不接 application submit／approve、Flutter、deep link、申请列表、通知、rotation／revoke、删除／恢复／purge 或生产部署。

#### Slice 7AL：接通可分享加入申请与审批 Backend

7AL／Issue #366 把 0093 application submit 和 0094 owner approval 一起接到 Backend。submit 使用 `POST /v1/organization-shareable-join-links/:linkId/applications`，body 精确为 `{ "application_id": "uuid" }`。approve 使用 `POST /v1/organizations/:organizationWorkspaceId/shareable-join-applications/:applicationId/approve`，body 精确为 `{}`。两者不接受 query，首次执行与精确重放都返回 `200`。

单一 application-family module 负责两条 raw route、handler 和 store。
它也负责 PostgreSQL adapter、strict parser 与 wire mapping。
它复用 generic exact identity，不调用组织创建 verifier、`SessionContext` 或 `app_private`。
它也不预读 link、application、workspace、owner 或 membership。
submit 与 approve 各执行一条对应 exact-identity bridge query。

raw method 与 pathname 在 URL 归一化前匹配。错误 method、编码、dot segment 或 slash 形状在认证和 body 读取前返回 `404 not_found`。命中后依次处理 Bearer、identity、query、path UUID 和 store。之后才运行共享 body reader 和 exact body parser。body reader 位于 store error catch 外，保留 `400 invalid_json` 和 `413 payload_too_large`。

submit 成功只返回 application contract、application、link 和 workspace。
它还返回 submitted time 与 expiry，并验证独立 168 小时期限。
approve 成功只返回 application contract、application 与 requested workspace。
它还返回普通 membership 和 approved time，不返回 link。

Backend 不增加 owner checker。
0094 仍唯一负责 owner-first 分类。
known、unknown 和 cross-workspace application 对不合格 actor 均为同一 forbidden。

`TEST-086`／`MANUAL-076` 覆盖两条 route、exact body、共享 1 MiB 边界、六／五字段 receipt、request 绑定、UTC、submit 168 小时、稳定错误、Promise gate、production composition 和 0093／0094 runtime integration。本票不增加申请列表、通知、reject、rotation／revoke、Flutter、deep link、自动 context switch、删除／恢复／purge 或生产部署。

#### Slice 7AM：接通可分享加入 Flutter typed gateway

7AM／Issue #368 为 Flutter 增加单一 `OrganizationShareableJoinGateway`。它提供 link create／preview 与 application submit／approve 四个操作。每个操作使用独立 immutable receipt 和 typed result；submit 与 approve 不合并为带 optional 字段的 envelope。

HTTP gateway 严格调用 7AK／7AL 已交付的四条 route。调用方提供 opaque UUID；gateway 不生成 selector，也不预读 link、application、owner 或 membership。非法输入在取得 token 或发网前返回 invalid request，合法输入规范为 lowercase。

响应必须同时满足 JSON UTF-8、`Cache-Control: no-store`、exact keys、固定 contract、request selector 绑定、canonical lowercase UUID 与 UTC 毫秒。create 和 submit 分别验证自己的精确 168 小时期限。稳定 Backend 错误映射为共享 typed failure，未知 status、code、header 或 shape 统一 invalid response。

一个请求只属于一个连续 signed-in subject。401 只允许一次 refresh，并以同一 URL 与 body 重试。token／HTTP／refresh 期间的换号、注销重登、close 或迟到结果不能向新会话交付旧结果。空 Backend 配置使用 deferred gateway；配置存在时严格验证 pathless base URI，close 只释放 gateway 自有 client。

`TEST-087`／`MANUAL-077` 覆盖四操作、strict response、failure mapping、单次 401、身份 ABA fence、timeout／network、deferred、配置和 client ownership。本票不接 `AppDependencies`、UI、router、deep link、申请列表、通知、Drift、离线缓存或生产部署。

#### Slice 7AN：在“我的组织”创建可分享加入链接

7AN／Issue #370 把 7AM 的 gateway 接入 `AppDependencies` 和 App 启停生命周期，并提供第一个真实 consumer。当前账号可从“我的组织”选择一个组织，明确创建 link，再复制 opaque link UUID 手工交付。组织目录不包含 owner 角色；客户端不推断权限，Backend 仍在每次提交时确认 current active owner。

窗口首次提交生成一个 canonical UUID。请求结果不确定时，重试必须保留同一组织和 link UUID；放弃重试前要明确确认。成功页只显示组织、link UUID、签发时间和过期时间，并由用户显式复制 UUID。仓库尚未定义 share URL 或 universal-link 合同，因此本切片不拼接可点击 URL。

builder 使用启动时打开的同一个 `IdentitySession`，`AppStartupReady` 暴露同一个 gateway。后续启动失败、启动完成前移除 App 和正常 dispose 都会关闭已创建的 gateway。账号失效或切换后，窗口清除内存中的 UUID、receipt 和复制状态，并拒绝迟到结果。

`TEST-088`／`MANUAL-078` 覆盖选中组织、owner 服务端判权、同 UUID 重试、稳定失败、会话隔离、显式复制、窄屏高字号、production composition 和三条资源关闭路径。本票不增加 link preview、application submit／approve UI、router、deep link、申请列表、通知、Drift、离线缓存或生产证明。

#### Slice 7AO：预览可分享链接并提交入组申请

7AO／Issue #372 提供 shareable join 的申请人入口。已登录用户从“我的组织”顶部输入已知 link UUID；即使当前目录为空，入口仍可用。App 先读取有界预览，只显示组织原名称、link UUID 和到期时间，不搜索组织，也不把 preview 当成 membership 或授权证明。

用户确认预览后，窗口首次 submit 生成一个 canonical application UUID。请求发出后，link 与 application UUID 固定；network unavailable、service unavailable、invalid response 或意外异常只允许原意图重试，放弃前需要再次确认。conflict 是稳定拒绝，不生成新 UUID；其他 typed failure 同样保留当前意图。

成功页显示组织原名称、application UUID、link UUID、organization workspace UUID、提交时间和过期时间。用户必须显式复制 application UUID 并手工交给 owner；申请成功不等于入组，不刷新组织目录、不切换当前项目，也不授予项目或其他权限。

窗口复用 7AN 已组合的同一个 gateway 和 `AppSession`，不新增 composition。账号失效、换号或 ABA 会清除输入、preview、UUID、receipt 和复制状态，并拒绝迟到的 preview、submit 与 Clipboard 完成结果；同账号切项目不改变申请意图。

`TEST-089`／`MANUAL-079` 覆盖 link 输入与 preview、明确 submit、同意图不确定重试、稳定 conflict、成功回执、显式复制、会话隔离、空目录入口和窄屏高字号。本票不增加 router、deep link、扫码、分享 URL、申请列表、通知、approve／reject／revoke UI、Drift、离线缓存或生产证明。

#### Slice 7AP：在选定组织明确批准入组申请

7AP／Issue #374 提供 shareable join 的所有者入口。用户从“我的组织”的单个组织行输入通过可信渠道收到的 application UUID。窗口在本地 trim、lowercase 并验证编号，再显示本地确认页；确认页不调用 preview API、不读取申请人资料，也不能仅凭编号确认申请人身份。用户须通过原渠道核对申请人。

用户明确批准后才调用现有 `approveApplication`。首次请求发出后，organization 与 application UUID 固定。不确定结果只用原意图重试，关闭须确认放弃窗口内重试信息；稳定拒绝结束不确定状态，不替换申请编号。Backend 仍在每次请求中确认 current active owner，组织目录不提供 owner 资格证明。

成功留窗显示五字段 approval receipt 中的申请、组织、membership UUID 和 UTC 批准时间。历史回执不是申请人当前成员资格证明；申请人须重新读取自己的组织目录。窗口不刷新 owner 目录、不创建 project membership、owner 或 capability、不切换项目、不自动复制，也不关闭共享 gateway。

账号失效、换号或 ABA 会清除输入、固定 UUID 和 receipt，并拒绝迟到结果；同账号切项目不改变组织级意图。`TEST-090`／`MANUAL-080` 覆盖明确批准、同意图重试、稳定拒绝、会话隔离、中英文和窄屏高字号。本票不增加申请列表、profile、reject／revoke、通知、router、平台链接或生产证明。

#### Slice 7AQ：将组织所有权交接给已知成员

7AQ／Issue #375 消费 [ADR-0177](./adr/0177-organization-owner-transfer-is-an-atomic-handoff.md) 和 [ADR-0179](./adr/0179-organization-owner-transfer-flutter-gateway-contract.md) 已固定的 owner-transfer 合同。从“我的组织”的单个组织行输入同组织有效成员的 membership UUID，规范化并进入本地核对页。membership UUID 可以从批准入组的历史回执取得，但编号和历史回执都不证明接收方现在仍有效；必须通过可信渠道核对成员。账号、申请或 owner assignment UUID 不能替代 membership UUID。

明确转让前不提交，也不预查 owner 或成员资料。交接会结束调用者的当前 owner assignment，使目标成员成为 owner；其他所有者、项目成员关系和 capability 不变。Backend 在首次执行时锁后确认 current active owner、同组织 active target 和 target-not-owner；组织目录不能证明这些资格。

首次转让生成一次 request UUID，之后固定 request／workspace／target。所有重试使用原意图；不确定结果关闭须确认，稳定拒绝结束不确定状态。exact replay 不要求调用者仍是 current owner，不重复交接，App 不用本地资格推断阻挡它。

成功留窗显示五字段历史 receipt、已提交的目标 membership UUID 和 UTC 生效时间，不推导当前所有者。不刷新目录、不切换项目、不自动复制、不关闭共享 gateway。已组合的 gateway 从 `AppStartupReady` 经 Home、目录到窗口；默认 deferred 保持兼容。会话失效、换号或 ABA 清除输入、固定意图和回执并隔离迟到结果，同账号切项目不改变意图。

`TEST-091`／`MANUAL-081` 覆盖明确转让、固定意图、全部 typed failure、会话隔离、production 接线、中英文、键盘、触控目标和窄屏高字号。本票不增加成员目录、profile、co-owner grant、恢复或手动改派、通知、router、Drift、离线重试或生产证明。

#### Slice 7AR：保留组织创建请求的防重放墓碑

7AR／Issue #377 用追加的 0095 migration 补齐 [ADR-0175](./adr/0175-organization-creation-is-atomic-with-first-active-owner.md) 已固定的 creation tombstone。0084 的 live claim 和审计仍保留；新 private 表只有固定 `organization-creation:v1` family 和 request UUID，无 actor、组织、名称、时间或业务内容，禁止 UPDATE／DELETE，PUBLIC 和 runtime 无直接访问权。

现有 private create writer 在同一 creation request lock 内先检查本 family tombstone，再检查 live claim 和 actor。命中墓碑稳定返回既有 idempotency conflict，不创建组织，也不交付 live replay；其他 family 的相同 UUID 不影响 creation。现有函数 OID、owner、ACL、exact-identity bridge、名称验证、原子首位 owner、五字段 receipt 和审计语义不变。

`TEST-092`／`MANUAL-082` 覆盖值域、immutable guard、ACL、首次／live replay／墓碑并存的冲突优先级、family 隔离和双序 request-lock 等待。synthetic 墓碑只模拟终结事实，不证明组织已实际清除。本票不实现 deletion／restore／purge eligibility 或 runner，也不删除 live claim、审计或任何组织业务记录。

#### Slice 7AS：修复组织输入窗口的软键盘裁切

7AS／Issue #379 根据 Android 原生审批复核发现的同类问题，检查创建组织、创建定向邀请、接受定向邀请和提交分享链接申请四个既有窗口。320×568、200% 字号、307px 键盘与 24px 顶部安全区下，新回归在修复前实际复现七条裁切或 overflow；中文创建组织原本通过。

只在键盘打开时收紧 dialog inset／content 留白，不缩小字体或 48px 触控目标。三个原固定标题进入既有正文滚动区，并保留 headlineSmall、heading 和 route semantics；创建组织沿用已有 scrollable AlertDialog。非 IME 保留默认 M3 留白。创建操作使用既有简短“创建／Create”，两个英文 preview 使用“View”；对象、编号和风险仍由标题、字段和正文说明。

`TEST-093`／`MANUAL-083` 覆盖四窗口的中英文完整输入、键盘以上动作、viewport 和触控目标，保留既有 fixed-intent、会话、未知结果、receipt、复制和 gateway ownership tests。本票不改变 UUID、请求、身份、Backend、数据库、权限或返回语义，不添加共享窗口抽象或依赖；synthetic emulator 与 Widget 检查不证明生产或真人辅助技术。

#### Slice 7AT：固定普通项目成员安排合同

7AT／Issue #381 用 [ADR-0186](./adr/0186-explicit-ordinary-project-membership-assignment.md) 具体化 owner 的既有成员／项目治理职责。current active owner 只能明确把同组织现有 active membership 安排到一个 active project，默认推广者；不推导管理角色、报告 capability、对象分配或个人资料访问权。

合同固定 exact-identity bridge／private writer、独立 request family、七字段历史 receipt、nullable parent bound 和原子 membership／claim／audit。stable errors 与恢复／清除边界也保持一致。

写入复用 0030 hierarchy 与 0073 项目状态 fence，private seam 验证 READ COMMITTED，不新增 project row lock、状态 trigger 或角色分配能力。

`TEST-094`／`MANUAL-084` 只检查 Spec、ADR、术语与学习材料的一致性。该切片不包含 migration、SQL 实现、Backend、HTTP、Flutter、成员目录、权限提升、完整撤权、项目创建、删除／恢复或 purge writer；文档和静态锁序推演不证明数据库、生产或平台运行。

#### Slice 7AU：普通项目成员安排的数据库入口

7AU／Issue #383 用追加的 0096 migration 实现 [ADR-0186](./adr/0186-explicit-ordinary-project-membership-assignment.md) 的 writer、exact-identity bridge、claim、两字段 tombstone 和最小 audit。成功只建立默认推广者 project membership；current active owner 的组织治理权不因此变成项目管理或 PII 权限。

两 seam 首先要求 READ COMMITTED，首次写入按固定 request／user／governance／hierarchy／status fence 顺序锁后重验。复用 0073 既有 project-wide key，不新增 project row lock、trigger 或配置能力。

单一墙钟用于新 membership、claim、audit 和七字段 receipt，child end 复制 nullable parent bound，当前／未来 overlap 整体 forbidden。

exact active-actor replay 只取 request 与 actor row locks，返回原历史 receipt，不重验后来 owner、target、project 或恢复状态。tombstone 优先 conflict；immutable guards 只允许 claim actor 终结去关联。runtime 只有 identity bridge EXECUTE，不能直读写 private 或业务表。

`TEST-095`／`MANUAL-085` 覆盖 schema／ACL、稳定错误、有限／空 parent、历史 replay、overlap、恢复与墓碑，以及十二种真实双会话等待。完整 Docker 检查 checksum、重建与独立 dump／restore；合成通过不证明生产身份、Backend transport、客户端、管理授权、完整撤权或实际 purge。

#### Slice 7AV：普通项目成员安排的 Backend typed adapter

7AV／Issue #385 新增 0096 exact-identity bridge 的 PostgreSQL adapter，每次单条参数化 query，不实现 HTTP route 或 production composition。identity 原值传入，不预查 owner、资料或 current context；parser 只接受固定 family 的单行七字段，并核对 submitted workspace／project／target parent。

UUID 规范为 lowercase，有限日历时间投影为 UTC 毫秒。parent end 必须显式 null 或合法时间，不能把缺失／undefined 当无结束。正的 SQL sub-ms 区间可投影为相等两端；adapter 不重判完整精度资格，也不把历史 receipt 当访问凭据。

五组固定 SQLSTATE／message 只映射四个脱敏 code，未知数据库、constraint、parser、行数或结果漂移统一 unavailable。`TEST-096`／`MANUAL-086` 区分单元 fake 与真实 runtime-role rollback integration；完整 Docker 显式执行后者，不扩大为 HTTP、生产或真人平台证明。

#### Slice 7AW：普通项目成员安排的 HTTP 接线

7AW／Issue #386 开放 `POST /v1/organizations/:organizationWorkspaceId/projects/:projectId/memberships`。body 精确为 `{ "request_id": "uuid", "target_organization_membership_id": "uuid" }`；workspace／project 只取路径，不接受 query、actor、target user、角色、capability 或时间。

raw method／pathname 先于 URL 归一化匹配。错误 method、percent encoding、dot segment、重复／尾随／额外 slash 在认证和 body 读取前返回 `404 not_found`。命中后依次验证 Bearer、generic exact identity、query 是否存在、两个 path UUID、store，然后读取 body。裸 `?` 也属于 query；输入 UUID 可为 uppercase，规范到 lowercase，不 trim。

复用共享 JSON reader，按实际字节限制为 1 MiB，等于上限可接受。空／非法 JSON 为 `400 invalid_json`，超过上限为 `413 payload_too_large`；不新增 Content-Type 检查，缺失或 `text/plain` 不单独产生 415。非 object、extra／missing keys、错误类型或无效 UUID 为本操作 invalid request。body reader 在 store catch 外，保留其稳定分类。

首次执行与 exact replay 都返回 `200`，只含 ADR-0186 同名七字段，UUID canonical lowercase，时间 UTC 毫秒，`inactive_from_utc` 显式 null 或时间。receipt 不含 replay flag、actor、owner、姓名、角色或新权限；历史 receipt 不是当前访问凭据。

| 来源 | HTTP 结果 |
| --- | --- |
| Bearer 缺失／无效，或 verifier 明确认定未认证 | `401 unauthenticated` |
| query、path UUID 或 exact body 无效；固定 SQL request 错误 | `400 invalid_organization_project_membership_assignment_request` |
| 固定 SQL forbidden | `403 organization_project_membership_assignment_forbidden` |
| 固定 SQL conflict | `409 organization_project_membership_assignment_conflict` |
| verifier／store 缺失、固定 SQL identity／isolation 错误、其他未知失败 | `503 organization_project_membership_assignment_unavailable` |

成功和错误响应均为 JSON UTF-8／`Cache-Control: no-store`；错误仅含 `{ "error": { "code": "stable_code" } }`。unknown／cross-organization／non-owner／overlap 的首次资格沿用 SQL 统一 forbidden，不新增 owner 或对象枚举结果。

production composition 注入既有 generic JWT verifier，并用同一个 pool 的 `query` 构造 store。每次一条隐式提交的 bridge statement，等待 Promise settled 后才响应；不新增连接池、transaction、隔离模式设置、Auth lookup、current context 或授权预查。`TEST-097`／`MANUAL-087` 验证合成 HTTP 与接线，不证明部署、production identity、Flutter 或真人平台。

#### Slice 7AX：普通项目成员安排的 Flutter typed gateway

7AX／Issue #388 提供独立 `OrganizationProjectMembershipAssignmentGateway.assign`，输入 request／organization／project／target parent 四个 UUID，返回 immutable 七字段历史 receipt 或十类 typed failure。HTTP 路径与两字段 body 沿用 7AW；本票不接 UI、App composition、目录或本地缓存。

HTTP gateway 在 token／网络前验证四个 UUID，uppercase 规范为 lowercase，不 trim。production factory 复用既有 pathless Backend URI validator，非法配置在分配 HTTP client 前同步失败；未配置返回无网络 deferred gateway。gateway 只拥有自己的 client，close 幂等，不关闭共享 IdentitySession。

成功响应严格要求 JSON UTF-8／no-store、exact 七字段、固定 family、canonical lowercase UUID／UTC 毫秒与 submitted workspace／project／target parent。parent end 显式 null 或时间；缺失、undefined、calendar drift、end 早于 start 均 invalidResponse。允许正的 SQL 微秒区间投影为相等毫秒两端，不把历史 receipt 变成当前访问证明。

每次意图属于同一次未中断登录。token 等待、HTTP、唯一一次 401 强制刷新重试和结果交付均观察身份流；注销、换号、ABA、流失效或 close 阻止旧意图继续发送或交付。正常同账号续 token 保留意图，重试路径／body／request 相同，不用新账号完成旧请求；已发送请求不承诺撤销服务端事实。

严格配对 HTTP status 与 stable code，错误映射十类 typed failure。未知 envelope、status／code、headers、JSON 或 receipt 漂移均 invalidResponse。
timeout／client network error 为 networkUnavailable，不返回 provider、token、SQL 或原始错误，也不添加日志。`TEST-098`／`MANUAL-088` 区分 fake transport、source review、完整 Flutter、CI 与生产。

#### Slice 7AY：普通项目成员的明确安排窗口与 App 接线

7AY／Issue #390 把 7AX shared gateway 接到 AppDependencies、Home 和组织目录。每个组织行打开固定 organization 的窗口，只输入已知 project／target membership UUID；本地 review 零网络，明确安排才生成一次 hidden request。成功只建立默认推广者，不授管理／PII capability，不搜索成员、不自动 reload 或切换 current context。

unknown 结果重试固定原 request 与 selectors。首次提交后禁止编辑，稳定失败只清除 unknown 状态，仍可固定重试或直接关闭；编辑只在未提交确认页，新窗口才开始新意图。同用户正常 token renewal／current project switch 保留意图，logout／switch／ABA／stream error／done／session loss／late／dispose fence 阻止交付旧意图。退出 unknown 需确认仅放弃本地重试，不撤销可能已提交的事实；不预查 current owner，以免阻断历史 replay。

中英文确认页说明项目安排与组织加入的区别；七字段成功页显示 UTC 毫秒、显式 null 与历史结果边界。窄屏高字号 IME 使用局部留白和正文滚动，保留字体、heading／route semantics 和 48px 触控目标。shared gateway 的 ready／failed／late-startup close 路径均覆盖，窗口不拥有 gateway，不新增 Drift、cache、sync、Auth lookup 或日志。

`TEST-099`／`MANUAL-089` 区分 widget、synthetic native batch、完整 Flutter、source review、CI 和生产；本票不实现 deep link、申请列表、角色提升或六平台真人运行。

#### Slice 7AZ：实际 HTTP 与 runtime-role 提交对账

7AZ／Issue #392 增加 integration 和 runner entry，不改变生产代码、migration 或资格政策。实际 Node HTTP server 使用真实 assignment adapter、runtime-role query 和 fake generic verifier；只提交 synthetic seed，业务 bridge 每次隐式提交一个 statement。

有限／空 parent 的首次 HTTP 200 后，不同 PID 的 observer 对账 membership／claim／audit 各一条、相同 selectors 与完整 SQL 时间；exact replay 返回相同 wire body，计数不变。409 selectors drift、403 overlap／non-owner 和 transport 拒绝无附加业务事实；wire 毫秒投影不改变 SQL 精度。

`TEST-100`／`MANUAL-090` 同时保留完整 checksum、并发与独立 restore。local HTTP／Docker／CI 是 synthetic 证据，不证明 production identity、部署、Flutter、App 接线、真人平台或当前成员权限。

7BD／Issue #400 随本切片修复并行提交暴露的旧 0093／0094 fixture 全库计数假差异：live temporary views 限定全部 fixture 组织／用户／个人空间及动态 parent／project／grant，四个 exact key／PID／blocking PID barrier 受控提交无关事实，旧断言 RED、新断言 GREEN。原本域副作用、claims、receipt 和 runtime ACL 验证保留，不改 product writer、旧 migration、隔离或 file 并行。

#### Slice 7BA：从申请批准到明确项目安排的实际 HTTP 对账

7BA／Issue #395 只新增跨操作 integration 与 runner entry。actual HTTP 使用真实 link／application／assignment stores、runtime role、单 statement 隐式提交和 fake verifier，独立 PID observer 逐次核对 committed facts。

link／submit／approve／assign 四步后，申请人的 organization membership 为 `0→0→1→1`，project membership 为 `0→0→0→1`，management capabilities 不增加。approval 返回的 parent 正是 assignment 提交的 target；SQL 文本／等值比较保留微秒，wire receipt 只保留毫秒。

精确重放不增加各 family claim／audit／membership，non-owner、overlap、drift 和 unknown／cross-organization approval 稳定拒绝且不增写。`TEST-101`／`MANUAL-091` 保留完整 checksum、并发与独立 restore；synthetic 合同证据不代表生产、客户端、真人平台或自动授管理权限。

#### Slice 7BB：首次 owner transfer 的 unended parent qualification

7BB／Issue #396 以追加 0097 migration 替换当前 0088 private writer，仅在原锁后首次 target guard 拒绝 finite end。原本 null-ended owner grant 违反 0084 parent containment 的情形，现在使用既有 exact forbidden／HTTP403，零 request／claim／audit／旧owner变化；不改旧 migration、validator 或 Backend 错误映射。

exact replay、双时间、锁序、grant-before-close、bridge、OID／owner／ACL／search path 保留。随机 synthetic fixture 以两次合法跨事务 handoff 结束原 target assignment／parent并保留 successor owner，随后 active原actor的原request返回相同receipt，计数不增。

`TEST-102`／`MANUAL-092` 包含旧writer RED、新guard GREEN、runtime稳定403／unended成功和完整 checksum／并发／restore。它具体化现有无到期 owner grant，不定义未来到期、生产部署、账号终结或真实删除。

#### Slice 7BE：owner handoff 的锁后写入时间资格

7BE／Issue #402 追加0098，只在共享FIRST writer原锁后、实际写入前验证target parent start不晚于immutable effective time、actor owner start严格早于该时间。既有target-already-owner conflict先返回，不因无须执行的close检查改为forbidden。target相等允许，actor相等会形成零长close而拒绝；不满足用既有42501／403 forbidden，零部分assignment／claim／audit。

锁后wall-clock授权、transaction timestamp写入、target无结束点、lock order、grant-before-close、exact replay和OID／owner／ACL／bridge保持。不给未知constraint增加mapper、不放宽包含或append-only、不新增到期政策。

`TEST-103`／`MANUAL-093` 使用actual implicit runtime bridge，精确physical PID／advisory key／blocking PID控制target等待期间开始有效、actor等待期间经合法已提交handoff才成为owner；旧writer RED、新guard GREEN，完整snapshot不变和同request的fresh transaction成功。边界fixture检查相等起点，既有fixture继续历史replay，完整Docker保留checksum／并发／独立restore；synthetic不证明真实Auth、生产部署或真实删除。

### 5.8 分析、指标与报告

#### 5.8.1 统计单位和核心口径

| 指标 | 真实统计单位 | 核心计算 |
| --- | --- | --- |
| 接触场次 | 当前有效的已提交接触 | `count(distinct contact_id)`；排除草稿、尝试和作废 |
| 触达人数 | 有效接触中的自然人 | `sum(reach_count)`；不等于对象关联数 |
| 单次兴趣分布 | 有效接触 | 对 `0–4` 分别计数，不按对象去重 |
| 对象当次反应 | 当前有效 revision 中已填反应的接触对象关联 | 与场次兴趣分开的 `0–4` 分布、中位等级和五档比例；比例共同分母只含已填关联 |
| 当前关系阶段 | 去重的“对象 × 项目” | 每个当前有效项目关系只计一次 |
| 阶段变更事件（`relationship_stage_change_events@1`） | 合格的阶段变更 revision | `count(event)`；按可信当前用户和可信 workspace／project 统计 |
| 阶段变更方向分布（`relationship_stage_change_direction_distribution@1`） | 合格的阶段变更事件 | 固定 `upward`／`downward` 两格；两格之和等于事件数 |
| 发生过阶段变更的项目关系（`relationships_with_stage_change@1`） | 去重的“对象 × 项目”关系 | `count(distinct (promotion_target_id, project_id))`；同一关系多次事件只计一次 |
| 后续联系同意占比 | 适用且明确回答是／否的有效接触对象关联 | `yes / (yes + no)`；同一接触的不同对象分别计数，其他状态分开报告 |

五级有序量表默认展示各级数量、比例和中位等级；单次兴趣另可显示 `3–4` 占比与 `0` 占比。

对象当次反应五档比例的五个分子必须穷尽同一期间全部已填关联。未填写的
`response_level` 不进入分子或分母，不改写为等级 `2`，并作为未回答覆盖单独报告。
比例使用整数分子、分母和按 half-up 计算的百分比基点；空分母显示 `0 / 0` 和空百分比，
不显示 `0%`。

后续联系同意占比只在项目明确启用时存在。启用后，候选集只包含可信个人项目和 UTC
半开期间内，当前有效 contact revision 的对象关联。`yes` 是分子，`yes + no` 是分母；
`refused` 与 `not_applicable` 分开报告。现有对象关联的 `unknown` 同时也是新关联默认值，
无法证明使用者主动选择了“未知”，因此 v1 一律作为未回答覆盖，不进入分母。草稿、接触
尝试、作废接触、旧 revision、其他项目和期间外记录在候选集之前排除，不用来凑
`excluded_count`。启用但没有 `yes` 或 `no` 时显示 `0 / 0` 和空百分比；项目未启用时返回
独立的 `not_enabled` 状态，不返回数值或覆盖计数。

项目启用采用可审计的当前开关。当前启用后可以计算项目已有期间；当前停用或从未配置时均为
`not_enabled`。启用或停用不改写接触事实，也不按配置时间裁切统计期间。

个人当前关系阶段分布是动态当前快照，不使用接触期间。候选集只包含可信当前项目中，
查看者仍有活动分配、对象仍有效且项目关系生命周期为 `active` 的去重“对象 × 项目”关系。
`paused`、`ended`、匿名化对象和已结束分配不进入五档；分配只限制个人可见范围，
不改变共享项目关系本身。结果必须显示当前快照时刻、来源新鲜度和以对象 × 项目为单位的
同步覆盖；覆盖未知时不得显示“已同步”。历史某一时点的分布必须另行从 revision、分配
有效区间和匿名化事实重建，不能使用今天的当前投影回填。

阶段变更使用独立的历史事件合同，不把当前关系阶段快照回填成历史。三个指标固定为
`relationship_stage_change_events@1`、`relationship_stage_change_direction_distribution@1`
和 `relationships_with_stage_change@1`。它们都使用 `changed_at` 的 UTC 半开期间
`[from_utc, until_utc)`，`MetricTimeBasis` 固定为 `relationshipChangedAtUtc`：包含左边界，
不包含右边界。查询范围、workspace、project 和
actor 来自可信上下文；个人结果只保留 `changed_by_app_user_id` 等于可信当前用户的 revision。

一条 revision 只有在 `old_stage IS NOT NULL`、`old_stage <> new_stage` 且 `changed_fields` 包含
`stage` 时才是合格事件。初始 `project_entry`、只改变 lifecycle 或备注的 revision、同阶段
revision，以及同一 revision 的重复输入都不计入；重复输入必须失败关闭，不能静默加一条事件。
`new_stage > old_stage`
固定为 `upward`，`new_stage < old_stage` 固定为 `downward`。同一“对象 × 项目”关系的
不同 revision 分别计入事件数和方向分布，但在 `relationships_with_stage_change@1` 中只计一次。
事件发生后当前分配结束，不会把该事件从原 UTC 期间移除；本合同不按当前分配或历史分配区间
归因，也不提供历史 `as-of` 快照。

Slice 6AE-1 通过固定的
`GET /v1/personal/relationship-stage-change-summary?from_utc=...&until_utc=...`
读取个人汇总。请求只接受两个 UTC `Z` query key 和无 body；Backend 先验证 Bearer，再由
PostgreSQL 从可信 issuer／subject 解析 active app user、锁定当前项目指针并重新验证 personal
workspace／project。响应固定为 `personal_relationship_stage_change_summary_result_v1`，包含
`project_id`、`relationshipChangedAtUtc`、UTC 半开 `period`、statement 时刻的
`data_cutoff_utc`／`authorized_at_utc` 和四个非负计数。两者是读取时刻，不是历史 `as-of` 或
客户端收包时刻。对象匿名化或当前分配结束不会删除此前合格事件；匿名化产生的 lifecycle-only
和 note-only revision 不计入。该入口不提供逐事件明细，也不返回 PII。

Slice 6AE-1 中的阶段变更指标仍属于个人事实；该服务端切片不新增 Flutter 页面、Drift 表、
关系历史同步、Outbox 或管理报告。

事件数和方向分布的 `managementPrivacyUnit` 固定为
`targetProjectRelationship`，去重关系指标本身也使用该单位。未来管理报告若使用事件数，
`k=10` 仍必须由不同的“对象 × 项目”关系满足；同一关系的重复事件不能满足阈值，并继续遵守
贡献者保护和互补隐藏规则。

Slice 6AE-2 在 personal workspace 的最近七日页面显示该固定汇总。Flutter 请求仍只含 UTC
半开期间；当前项目 ID 只用于核对返回 scope 和丢弃迟到响应，不进入 query。卡片同时显示事件
总数、`upward`、`downward`、去重关系数、回显期间和 Backend 的可信数据截止。页面说明结果按
实际操作者归属，同一关系可有多次事件但只形成一个关系统计单位，上升和下降不表示成功或失败。

它是独立的远端个人事实，不写入 Drift，不把当前关系阶段、本地接触事实或客户端收包时间当作
历史替代值或数据截止。项目／期间变化、同步完成、项目设置返回、App 恢复和手工重试会触发
重新读取。

Slice 6AF（Issue #140）只在 personal workspace 比较个人指标 `interest_3_4_ratio@1`。一次刷新
只读取一次当前 UTC 时钟。较晚期的 `until` 固定为当天 UTC `00:00`，该期覆盖此前完整的七个
UTC 自然日；较早期紧接其前，满足 `previous.until = current.from`。两个期间都是不重叠的
`[from_utc, until_utc)` 半开区间，不能包含尚未结束的日期，也不接受项目报告时区、旅行时区或
任意期间。

两期事实在同一个 Drift transaction 中读取，使用同一可信身份、personal workspace 和项目范围，
并共享一次取得的本地 `dataCutoffUtc`。候选集继续排除草稿、接触尝试、作废记录、旧 revision、
期间外记录和其他项目；待同步只作为同步覆盖，不伪装成后端已接受。每期显示整数分子、分母、
既有 half-up 百分比和本地待同步接触数。分母为零时显示 `0 / 0` 和“暂无可计算比例”，不显示
`0%`。

比较器必须确认两期的 metric ID／version、统计单位、公式、时间基准、UTC 时区、七日长度、
personalFact 隐私状态、身份／workspace／project 范围和 `dataCutoffUtc` 一致。只有两期都有
百分比时，才显示带正负号的 `current - previous` 百分点差；可按
`current.percentage_basis_points - previous.percentage_basis_points` 复算。任一条件不一致或
趋势读取失败时，趋势显示不可用，不遮蔽已有“今日”和“最近七日”个人事实。该差异只是个人
观察到的描述性事实，不表示成功、失败或因果关系。

页面自动测试覆盖 320×568、小屏、200% 字号、键盘路径、heading、屏幕阅读器语义和中英文文案。
这些测试不把 Slice 6AF 扩展为真机通知验收。

Slice 6AF 不协调后续联系同意占比的两个独立 HTTP GET，也不新增管理报告、管理隐私抑制、固定
报告导出、图表、排名、任意指标、任意期间、Backend、PostgreSQL、migration、Drift schema、
离线趋势缓存、历史 `as-of`、报告更正／删除、区域下钻或真机通知验收。

#### Slice 6AH：固定匿名管理报告文件导出

Slice 6AH 只为一份已发布、具有可信 v2 来源的
`contact_sessions_by_channel_two_periods@1` 固定管理报告提供 canonical JSON v1 文件导出。
它使用显式项目和快照 ID 的窄 GET；请求不接受 query、body、报告定义、格式、时区、数据截止点或筛选。
Backend 和 PostgreSQL 每次重新验证活动账号、组织／项目成员关系、`view_anonymous_analytics`
与独立 `export_management_reports` capability。`release_management_reports` 不自动包含查看或导出权。

导出 JSON 的顶层 exact keys 固定为 `export_contract_id`、`snapshot_id`、`released_at_utc` 和
`report`。`report` 复用 6L 已验证的固定来源、定义、时区、截止点、期间和 16 格 `cells`；格子顺序
使用 `cell_order`，`displayed` 只能带大于等于 10 的整数，`suppressed` 必须是 JSON `null`。服务端直接序列化
已保存的受保护快照，不重新执行动态报告或隐私政策，不接受客户端自定义字段。响应使用 UTF-8、
`application/json`、稳定的 canonical 序列化和 `Cache-Control: no-store`。

每次通过身份验证并完成完整授权的导出请求都写入独立、不可变的管理报告导出审计，记录内部 actor、项目、快照、
导出合同、请求时间、结果状态和事件 ID，不记录报告格、贡献者、推广对象、地点或 PII。审计只证明
服务端已完成授权、生成并准备交付，不证明客户端已经落盘、分享或读取。固定匿名管理报告文件导出
不等同于推广对象资料导出，也不声称形式化不可重识别。

本 Slice 不交付 Flutter、浏览器或原生保存／分享、CSV、六平台真机验收、图表、批量导出、任意查询、
区域下钻、报告更正／取代、缓存、保留或删除策略；推广对象资料导出和 Slice 7 删除规则保持原边界。

#### Slice 6AI：Flutter 验证管理报告导出 artifact

Slice 6AI 只把 6AH 的固定导出接入 Flutter transport。客户端使用当前显式管理项目和目录中的快照
摘要调用同一窄 GET，不增加 query 或 body。成功响应必须同时通过固定响应头、export event ID、
Content-Length、UTF-8、canonical key 顺序、项目／快照／发布时间／报告元数据和 16 格合同验证。

成功结果是只存在于内存的 typed export artifact。它保留服务端原始 canonical bytes、固定文件名、
content type、export event ID 和已核对的快照，不重新序列化，不写入 Drift、离线缓存或日志。`401`
最多强制刷新并重试一次；权限、未找到、不可信、网络和协议漂移保持不同的稳定失败类别。

本 Slice 不增加 Widget 下载按钮、浏览器 API、原生文件系统、系统分享、文件插件或真实平台证据。
浏览器下载、原生保存和系统分享是三种不同的后续交付行为；任何一项成功都不能证明另外两项成功，
也不能扩大服务端导出审计的含义。

#### Slice 6AJ：Web 两阶段下载管理报告 artifact

Slice 6AJ 只为 Web 提供浏览器下载请求。详情页先通过 6AI 准备并验证一份内存 artifact；准备完成后，
用户必须再次选择下载。第二次操作把 artifact 的原始 bytes、固定 content type 和固定文件名交给 Web
delivery adapter。adapter 使用 Blob、临时 object URL 和带 `download` 的 anchor 发起请求，随后移除
anchor 并释放 object URL。它不重新序列化、不再次读取服务端，也不写入 Drift、缓存或日志。

浏览器只向客户端提供“已接受下载请求”的可观察边界。页面使用“已请求下载”，不使用“下载成功”或
“已保存”；浏览器可能自动保存、询问用户或阻止请求。delivery 失败时复用同一份内存 artifact，
不重复调用 6AH，也不产生新的服务端导出审计。切换项目或快照、返回目录和销毁页面都会清除 artifact。

非 Web build 使用明确的 unavailable adapter。Web 下载不复用持久文件系统 capability，也不证明
Android、iOS、macOS、Windows 或 Linux 已支持保存。本 Slice 不增加原生保存、系统分享、文件打开、
下载历史、File System Access API、离线缓存、CSV／PDF、Backend／PostgreSQL 变更或跨浏览器声明。

#### Slice 6AK：规范区域树跨版本显式映射证据

Slice 6AK 只在私有数据边界保存已发布规范区域树之间的显式一对一映射。每条事实固定来源和目标的
`tree_version + region_id + content_fingerprint`、稳定 mapping／request ID、
`canonical-region-version-mapping-evidence:v1` 和原始证据的 SHA-256 摘要。摘要只证明维护流程曾明确
引用一份证据，不证明两个真实区域天然相同，也不保存自由文本、坐标、接触资料或 PII。

登记函数必须重新读取并锁定两个 release，确认均已发布、请求指纹与冻结内容精确一致、两个节点属于
相应版本且版本不同。同一 request 的完全相同重试幂等；载荷漂移，或同一来源节点到同一目标版本的
第二个目标，必须失败关闭。映射事实只可追加，不能更新、删除、清空或静默取代。私有解析只在调用方提供的
来源、目标版本和两个指纹与唯一登记事实一致时返回 `mapped`；缺失映射、错误指纹、未知节点、草稿树、
拆分、合并和歧义均不可按名称、父链或坐标猜测。

这张表不改写旧 contact revision 的地点来源，也不把 target tree 的 current 选择时间写进映射。
未来报告必须另行按自己的数据截止点确定目标树，并决定有坐标时是否按当时 current 边界重新解析。
`pending_resolution`、`not_applicable` 和来源不完整记录没有可映射的规范区域 ID。

本 Slice 不注册生产区域报告，不增加 runtime／HTTP／Flutter 入口，也不交付完整网格、互补隐藏、授权、
快照 lineage、动态下钻、缓存、导出、历史 as-of、更正版、删除或一对多／多对一映射。

#### Slice 6AL：固定私有管理区域归属证据解析接缝

Slice 6AL 只提供供未来固定区域报告复用的私有、只读 typed resolver。调用方必须提供
`original` 或 `current` 视图；`original` 的两个 target 参数必须为 `NULL`，`current` 才必须提供
一个明确的已发布目标 `tree_version` 和 `content_fingerprint`。resolver 不读取 current 选择开关，也不
替调用方决定报告截止点的目标树。

`original` 视图只在地点来源的 release 已发布、来源指纹精确匹配、节点真实存在且父链包含城市时返回
原始区域 tuple。`current` 视图对 `resolved_from_coordinates` 使用原始坐标和指定目标树的边界重新解析，
只接受唯一最深候选；多个命中只有在同一父链上才可继续，跨父链或同深度多候选返回稳定歧义状态，零命中
返回未映射。`resolved_region_only` 在来源与目标树相同时保留已验证来源，跨版本时只调用 6AK 的显式
一对一 mapping resolver，不组合映射链。

`pending_resolution`、`not_applicable` 和 `legacy_incomplete` 不产生区域 tuple，返回稳定的
`not_reportable` 状态。成功结果只包含固定 contract、视图、状态、原因和区域 ID、树版本、内容指纹；
不得返回来源 ID、contact、revision、贡献者、地点名称、坐标或 PII。错误视图、缺少 current 目标、草稿
目标、目标指纹漂移、未知目标节点或没有城市父链的目标均失败关闭。

resolver 由无登录、无成员的 `tongxingzhe_region_attribution_reader` 拥有；`tongxingzhe_runtime`、区域发布者、
mapping writer 和 provenance writer 不得执行它。

本 Slice 不选择 current tree，不实现报告截止点或历史 `as-of`，不读取接触统计资格，不注册生产区域报告，
也不增加完整区域网格、父子或重叠查询、互补隐藏、授权、快照 lineage、HTTP、Flutter、缓存或导出。
组织成员治理和区域维护者审核仍由后续工作单元负责。

自动测试使用 synthetic provenance 和区域树，覆盖原始成功、坐标 current 成功／零命中／同链嵌套／跨链
歧义／同深度歧义、region-only 同版本／显式 mapping／缺失 mapping、错误指纹、草稿树、未知树、
pending／N/A／不完整来源以及敏感字段不出现在输出。结构与权限 check、migration checksum 和跨 cluster
dump／restore 必须重复验证同一合同。

#### Slice 6AM：按报告截止点固定区域目标树上下文

Slice 6AM 只提供私有、只读的历史派生报告截止上下文。resolver 接收可信的 `data_cutoff_utc`，读取
追加式区域树 current selection history 和已发布 release，返回固定 contract、状态、原因、截止点、
`target_tree_version`、`target_content_fingerprint`、`selection_sequence`、`selection_source`、
证据时间和 `tree_published_at_utc`。它不读取 mutable `is_current`，不按最新 release 或区域名称选择目标树。

publication selection 只有在 `selected_at_utc <= data_cutoff_utc` 时才有效，目标 release 还必须在该截止点
前已发布，且保存的内容指纹与 release 精确一致。0038 migration baseline 的 `selected_at_utc` 是 `NULL`，
只能把 `recorded_at_utc` 当作“已观察到该基线”的下界；截止点早于该时间时返回稳定的历史不可用状态，
不能把观察时间伪装成真实选择时间。
没有符合 cutoff 的历史时返回不含 target tuple 的 `selection_history_unavailable`；已经选中的历史若指向
草稿或缺失 release，或者指纹、选择时间和发布时间不一致，则以 `SQLSTATE 55000` 拒绝解析，不返回上下文。

区域树发布函数和 resolver 共用 publication transaction advisory lock。resolver 虽然不写表，也必须在这把
锁内线性化，避免读取未提交 selection 或把结果排在发布提交之前。resolver 由最小权限的无登录 reader
role 拥有，使用固定 `SECURITY DEFINER` 和 search path；`PUBLIC`、`tongxingzhe_runtime`、区域发布者、
mapping writer 和 provenance writer 都不能执行它。`PUBLIC`、runtime、mapping writer 和 provenance writer
也不能直接读取 selection history；区域发布者只保留 0038 发布流程所需的既有 `SELECT`／`INSERT`。

未来固定区域报告先消费 6AM 返回的显式 `target_tree_version + target_content_fingerprint`，再把这两个值传给 6AL 的
`current` 归属 resolver。6AM 不修改 6AL 的 `original`／`current` 合同，6AL 也不自行选择目标树。没有可
验证的截止上下文时，调用方必须保持不可报告，不生成区域 tuple。

本 Slice 不注册生产区域报告，不执行接触统计资格或区域聚合，不实现完整网格、父子或重叠查询、`k=10`、
三位贡献者、单人占比、互补隐藏、snapshot lineage、capability、任意历史 `as-of`、报告修订／删除、
项目目标树配置、区域发布 UI、HTTP、Flutter、Drift、缓存、导出或 UI。

自动测试覆盖无历史、publication 在 cutoff 前／等于／之后、两次切换、migration baseline 在观察下界前／
等于／之后、草稿、缺失 release、指纹或发布时间不一致、敏感字段不输出、读写权限和同一 cutoff 重试。
并发测试覆盖 publication-first 与 resolver-first 两种锁顺序。完整 Docker 套件必须在源库执行 migration、check、fixture、checksum 和并发脚本；
随后在没有源 cluster roles 的恢复库只重跑 check 和 fixture。

#### Slice 6AN：私有 current 城市报告执行与保护合同

Slice 6AN 注册私有固定定义 `contact_sessions_by_current_city_two_periods@1`，但不把它接入既有生产发布链。
定义固定 `contact_sessions@1`、`current` 视图、城市粒度、项目报告时区下最近两个完整 ISO 周和
`management_current_city_contact_session_privacy_v1`。专用 canonicalizer 只接受该 ID 和 version；现有渠道
canonicalizer、16 格校验、快照、HTTP 和导出必须继续拒绝它，不能把“注册表已有一行”解释成生产支持。

私有 executor 只接受可信项目、报告时区和 `data_cutoff_utc`。它先调用 6AM，再把显式 target tree version
和 fingerprint 传给 6AL。当前 active、首次提交不晚于 cutoff 且发生在两完整期间的接触使用当前 revision
地点来源。`attributed` 结果归入目标树中唯一城市祖先；`pending_resolution`、`not_applicable`、不完整来源、
零命中、歧义和缺失 mapping 不进入城市格。缺失 current revision 来源、嵌套城市或证据不一致失败关闭。

完整网格包含 `previous/current × target tree 全部 city`，按 `region_id` 的 `C` 排序稳定输出。每格以接触
场次为真实单位，先检查 `k=10`、至少三位贡献者和单人不超过一半。一个期间若恰有一个 primary-suppressed
格且仍有可显示格，再按稳定城市顺序互补隐藏一个格。所有 suppressed 值为 `null`。文档可以包含固定定义、
期间、目标树选择证据、数据截止和 source change watermark，但不得包含名称、geometry、坐标、来源、
contact、revision、贡献者或 PII。

executor 由无登录、无成员的最小 reader role 拥有；runtime、`PUBLIC` 和区域维护身份没有执行权。本 Slice
不提供 original 视图、父子 rollup、任意区域集合、生产快照 lineage、runtime bridge、HTTP、Flutter、缓存、
导出、区域治理、历史 `as-of`、更正版或删除。读取 current projection 和 watermark 不能解释成历史重放。

#### Slice 6AO：固定 current 城市报告快照与发布 lineage

Slice 6AO 只在私有数据库边界把 6AN 的 current 城市报告候选固定为受保护快照。它复用通用不可变快照存储，
但使用独立的区域发布尝试和 provenance；不能把区域文档写入或伪装成既有渠道 v2 的 provenance、16 格
validator、读取、目录或导出通道。

区域 validator 和 pair comparison 固定 6AN 的 report、metric、dimension、view、granularity、query fingerprint、
privacy、source scope、期间、source watermark、target context 和完整 cells。unavailable、额外字段、错误 report
identity、错误 target tuple、缺失或重复网格、乱序网格及其他期间错误都失败关闭；`displayed` 必须满足 6AN 的
`k=10` 保护，`suppressed` 必须是 JSON `null`。

每次私有发布只接受 request ID、可信内部用户、项目和固定报告 definition/version。数据库在取得必要锁后
重新验证 `release_management_reports`，并在同一 release transaction 中派生项目可信报告时区 revision、
`data_cutoff_utc` 和 6AM target context，再调用 6AN executor。调用方不能提交 capability、JSON、时区、截止点、
城市列表或 target tree tuple。快照文档必须保留 6AN 固定定义、两个期间、完整城市网格、保护状态、目标树
`version + content_fingerprint`、可信时区 revision、数据截止时间和 source change watermark。

首个合法文档建立唯一的区域 lineage baseline。后续同一项目的滚动发布只能推进 cutoff，并保持定义、期间、
网格、目标 tuple 和可信时区 revision 一致；成功发布必须链接前一 snapshot。相同 request 和固定上下文必须
精确幂等，不新增 snapshot 或 attempt。current-city 与渠道发布不能复用 request UUID；trusted v2 与其内部
委托的 v1 记录仍属于同一渠道发布。same／earlier cutoff、无共享期间、与已发布文档共享的期间／城市值或
隐私状态发生变化，以及目标 tuple、时区 revision、定义、期间或网格上下文漂移，都返回稳定 blocked reason。

被阻断的尝试只保存不含 protected document、cells、来源、贡献者、隐藏前值和 PII 的最小 attempt／provenance
证据，不能把候选值带入失败记录。snapshot 与 attempt 均追加不可变，不允许 UPDATE 或 DELETE。

区域 release writer 之外，runtime、`PUBLIC` 和区域维护身份不能执行发布、读取区域 provenance 或直接写区域
attempt／snapshot 表。

本 Slice 仅交付 DB-only 的存储、授权重检、lineage 和失败关闭合同。它不交付 HTTP、runtime bridge、Flutter、
Drift、缓存、UI、目录、读取、导出、生产调度、区域能力授予／撤销、original、历史 `as-of`、更正版、删除、
retention 或 warehouse 流程；既有渠道 v2/read/directory/export 继续只接受其固定渠道定义。

#### Slice 6AP：授权读取 current 城市受保护快照

Slice 6AP 在私有 PostgreSQL 中增加一个显式的三参数读取合同：用户、项目和 snapshot UUID。读取先重新解析
`view_anonymous_analytics`，再检查组织成员、项目成员、项目状态和 capability 的有效时间。授权解析和撤权使用同一
事务锁，因此结果按数据库的锁取得顺序线性化。

读取只接受 0057 的 current-city release attempt。attempt 必须通过
`current_city_management_report_snapshot_release` claim，状态为 `approved` 或 `approved_baseline`，且
`reason_codes = []`。它还必须与 snapshot 对齐 report、version、query fingerprint、release lineage、
`reporting_time_zone`、`data_cutoff_utc`、`previous_snapshot_id` 和 target tree tuple。数据库在返回前再次调用 0057
的 current-city document validator。

成功结果只在同一事务追加不含报告格的不可变访问审计，然后返回受保护报告。未知 snapshot、跨项目请求和不可信
provenance 失败关闭，不返回报告正文，只记录最小的 `not_found` 或 `untrusted_provenance` 事件。runtime、`PUBLIC`
和区域维护身份没有审计表或读取函数权限。本 Slice 不增加 HTTP、Flutter、Drift、缓存、目录、导出、区域名称、
几何数据或任意查询。

#### Slice 6AQ：向 Backend runtime 开放 current 城市快照读取桥

Slice 6AQ 只把 6AP 的 current 城市快照读取合同接到 Backend runtime。runtime 使用可信 external identity 的
`issuer + subject`，并显式提供 project UUID 与 snapshot UUID。0059 的 bridge 必须用 exact issuer／subject 匹配现有且
active 的 identity；它不能通过 trim、别名、session context 或 bootstrap 逻辑扩大身份映射。

bridge 使用 `SECURITY DEFINER` 和固定 `search_path = pg_catalog`。它只调用 0058 的 current-city 私有函数，并原样
返回 6AP 固定合同；completed 报告内的 project UUID 必须匹配请求。它不调用渠道 read、generic reader、目录、导出或任意查询。runtime 只拥有该
bridge 的 `EXECUTE`；它没有 `app_private` 的 schema usage、关键私有表或函数权限，也不能读取 `app_users` 或
`external_identities`。bridge owner 必须与 0058 私有函数 owner 相同，且不能是 runtime、区域维护或 release writer。

Backend adapter 只发送一次固定 bridge 调用，并严格解析返回 JSON。它核对 root keys、请求 project／snapshot、固定
report identity、query fingerprint、privacy、source、period／target context shape、两个期间的 city grid、cell keys
和顺序，以及 `suppressed = null` 和 `displayed` 的整数语义。它拒绝 contact、source、contributor、city name、
坐标、geometry 和其他多余字段。adapter 只把 `42501` 映射为稳定的 `forbidden`；本 Slice 没有 wire 入口，其他数据库
错误的统一映射留给后续 HTTP 切片。

真实 PostgreSQL integration 自己建立数据并在事务结束时回滚；synthetic fixture 仍覆盖 approved／approved_baseline、
空 reason、精确身份边界、未知／停用／跨项目／非法 UUID、直接私有函数拒绝和 value-free audit。完整 Docker runner
把 migration、check、fixture、adapter integration、并发检查、checksum 和 dump／restore 一起运行。

本 Slice 仍是 DB-only runtime bridge，不交付 HTTP handler、Flutter、Drift、缓存、目录、导出、区域名称、边界、
坐标、生产 identity provider 或六平台 runtime 证据。

#### Slice 6AR：通过 Backend HTTP 读取 current 城市快照

Slice 6AR 为 6AQ adapter 增加一个固定的 Backend HTTP 读取入口：

```text
GET /v1/projects/:projectId/management-current-city-report-snapshots/:snapshotId
```

请求只接受路径中的 project UUID 和 snapshot UUID。handler 先验证 Bearer token，再检查 UUID、query、GET body
和 adapter 是否可用。它不读取 SessionContext，不接受筛选、报告定义、时区、截止点或客户端 SQL。认证失败时，
即使路径、query、body 或 adapter 状态无效，也先返回 `401`。

通过验证后，handler 只调用 6AQ 的 current-city adapter。adapter 的单次 PostgreSQL Promise 完成后，handler 才发送
响应。成功响应保留 6AP 的受保护报告形状，并包含 `access_event_id` 与 `snapshot_id`。错误响应只含稳定错误码和
必要的访问事件 ID，不含数据库消息、SQL、栈、external subject、报告格、城市名称或坐标。

| 结果 | HTTP 合同 |
| --- | --- |
| token 缺失或验证失败 | `401 unauthenticated` |
| UUID、query 或 GET body 无效 | `400 invalid_management_current_city_report_snapshot_request` |
| 6AP 授权拒绝 | `403 management_current_city_report_snapshot_forbidden` |
| 快照不存在或跨项目 | `404 management_current_city_report_snapshot_not_found` |
| current-city provenance 不可信 | `409 management_current_city_report_snapshot_untrusted` |
| adapter、数据库或未知 SQLSTATE 异常 | `503 management_current_city_report_snapshot_unavailable` |

成功和错误响应都使用 JSON `Content-Type` 与 `Cache-Control: no-store`。生产入口只组合
`PostgresManagementCurrentCityReportSnapshotStore`，不调用渠道快照 reader、通用 reader、私有表或任意查询。

本 Slice 不增加 Flutter、目录、分页、搜索、导出、下载、离线缓存、同步、快照创建／刷新／更正／删除、六平台
真机验收或 Apple Developer Program 工作。Backend handler、route、composition 和错误映射由单元、HTTP、静态边界及
既有 PostgreSQL Docker 测试覆盖。

#### Slice 6AS：发现 current 城市受保护快照目录

Slice 6AS 为 6AP／6AQ／6AR 增加一个只返回元数据的 current-city 快照目录。它使用独立的 0060 DB 合同，不调用 0035
渠道目录、6AP 单份读取或任何客户端提供的查询。

private 函数固定为：

```text
app_private.list_authorized_management_current_city_report_snapshots_v1(
  requested_app_user_id,
  requested_project_id
) -> jsonb

app_data.list_authorized_management_current_city_report_snapshots_v1(
  trusted_issuer,
  trusted_subject,
  requested_project_id
) -> jsonb
```

private 函数在同一事务重新解析 `view_anonymous_analytics` 的组织成员、项目成员、项目状态和有效时间。它只接受
0057 current-city release family 的 `approved`／`approved_baseline` attempt，且 `reason_codes = []`。attempt 必须与
snapshot 对齐 project、report、version、query fingerprint、release lineage、`reporting_time_zone`、`data_cutoff_utc`、
`previous_snapshot_id` 和 target tree tuple，并使用 0057 的 provenance 边界。报告固定为
`contact_sessions_by_current_city_two_periods@1`，固定 release lineage 和 query fingerprint 也必须匹配。

目录最多返回 20 项，按 `data_cutoff_utc DESC`、`released_at_utc DESC`、`snapshot_id DESC` 排序。根对象只含固定的
`access_contract_id`、`access_event_id`、`project_id` 和 `snapshots`。每项只含 `snapshot_id`、`report_id`、
`report_version`、`reporting_time_zone`、`data_cutoff_utc` 和 `released_at_utc`。目录不返回报告格、来源、贡献者、
城市名称、边界、坐标或 PII。空目录仍返回 `200`，并追加返回数量为 0 的不可变 value-free 访问审计。legacy channel、
blocked／unavailable、跨项目、claim 不匹配、tuple 漂移或其他不可信 provenance 记录只被排除，不转换为逐 snapshot
的可观察资源错误。

0060 runtime bridge 使用 `SECURITY DEFINER` 和固定 `search_path = pg_catalog`，只做 exact `issuer + subject` 的
active identity 映射，再调用上述 private 函数。runtime 只拥有 bridge `EXECUTE`，没有 `app_private` schema usage、
private directory／snapshot／attempt／claim 表、`app_users` 或 `external_identities` 的读取权，也不能执行 private
函数。区域发布、区域映射、接触来源、区域归属和 current-city release writer 角色同样没有 bridge 或目录审计权；bridge
owner 与 private function owner 相同，且不能是这些运行或写入角色。

Backend 使用固定 HTTP 入口：

```text
GET /v1/projects/:projectId/management-current-city-report-snapshots
```

handler 先验证 Bearer token，再检查 project UUID、query、GET body 和 adapter 是否可用。认证失败时，即使 path、query、
body 或 store 状态无效，也先返回 `401 unauthenticated`。认证通过后只把 verified issuer、subject 和显式 project UUID
交给 0060 adapter；不读取 `SessionContext`。adapter 的单次 PostgreSQL Promise 完成后，handler 才写响应。

| 结果 | HTTP 合同 |
| --- | --- |
| token 缺失或验证失败 | `401 unauthenticated` |
| project UUID、query 或 GET body 无效 | `400 invalid_management_current_city_report_snapshot_directory_request` |
| 0060 重新授权拒绝 | `403 management_current_city_report_snapshot_directory_forbidden` |
| adapter、数据库、返回合同或未知 SQLSTATE 异常 | `503 management_current_city_report_snapshot_directory_unavailable` |

成功响应包含 `access_event_id`、`project_id` 和 metadata-only `snapshots`。所有响应使用 JSON `Content-Type` 与
`Cache-Control: no-store`。目录只帮助调用方选择显式 snapshot，第一项不表示“当前”“最新有效”或“取代”。

新增的 DB check、synthetic fixture、真实 PostgreSQL adapter integration、并发脚本、strict parser unit／HTTP／route 测试
必须覆盖 active／停用／未知 exact identity、授权与撤权、跨项目、current-city claim、legacy channel、blocked／unavailable、
tuple 漂移、空目录、20 项上限、稳定排序、value-free audit、不可改删、runtime ACL、直接 private access 拒绝、认证顺序、
query／GET body、错误脱敏、Promise gate 和 `no-store`。Docker runner 还要在源库执行 0060 migration、check、fixture、并发脚本和 checksum；
dump／restore 后，恢复库只重跑 check 和 fixture，不重新执行 migration、checksum 或提交型并发脚本。

本 Slice 不增加 Flutter、Drift、管理导航上下文、分页、搜索、筛选、导出、下载、缓存、离线、同步、动态报告、快照
创建／刷新／更正／删除、retention、warehouse、区域发布、授权授予／撤销、六平台真机验收或生产 identity provider。

#### Slice 6AT：Flutter current-city 目录与详情 typed gateway

Slice 6AT 只把 6AS 的 metadata-only 目录和 6AR 的单份受保护详情接入 Flutter transport。它定义独立的 current-city
typed gateway、目录类型和详情类型；不复用 legacy channel gateway，因为两者的目录、授权来源和报告合同不同。gateway
是把 HTTPS JSON 转成不可变 Dart 类型的窄适配器，不是 Widget、管理导航上下文或 Drift repository。

固定入口为：

```text
GET /v1/projects/:projectId/management-current-city-report-snapshots
GET /v1/projects/:projectId/management-current-city-report-snapshots/:snapshotId
```

两个请求都只接受显式 UUID path 参数，不接受 query、GET body、筛选、分页、报告定义、时区、截止点或客户端提供的
内部身份。目录响应的根对象严格只含 `access_event_id`、`project_id` 和 `snapshots`；每个目录项严格只含
`snapshot_id`、`report_id`、`report_version`、`reporting_time_zone`、`data_cutoff_utc` 和 `released_at_utc`。目录最多
返回 20 项，顺序由 Backend 固定为 `data_cutoff_utc DESC`、`released_at_utc DESC`、`snapshot_id DESC`。第一项只是
这个排序结果，绝不表示 current、latest、最新有效或取代关系；调用方必须把用户选择的显式 `projectId` 和
`snapshotId` 原样传给详情入口。

详情响应沿用 6AP／6AR 的固定 protected report root：`access_event_id`、`snapshot_id` 和 `report`。Flutter 只解码
已通过 Backend 隐私和 provenance 检查的报告，严格检查 report、periods、target context 与 city grid 的固定字段、
类型、顺序和 `suppressed = null`；不重算指标、不解释隐藏值、不把城市 ID 变成城市名称，也不接受 source、contributor、
坐标、geometry、contact 或其他 PII 字段。目录和详情类型均不暴露任意 JSON。

gateway 从 `IdentitySession` 取得 Bearer token，不能从 Widget、ViewModel 或调用参数接收 token。请求顺序和失败关闭规则
如下：先取得并验证当前身份，再发送请求；收到一次 `401` 时刷新一次并重试一次，不能循环刷新或把 token 写入日志；其余
`401`、`400`、`403`、`404`、`409`、`503`、网络失败、非 JSON、响应头错误、字段缺失、额外字段、类型错误或项目／快照
不匹配都映射为稳定 typed failure，不显示部分报告。成功响应要求 JSON `Content-Type` 与
`Cache-Control: no-store`；非成功响应按状态码映射，不解析或暴露响应正文。

本 Slice 的自动测试使用 synthetic HTTP 和 fake `IdentitySession`，必须覆盖固定 path、无 query／GET body、Bearer 注入、
一次 401 刷新、目录与详情的 strict parser、显式 ID 传递、目录空结果和稳定排序、第一项不具 current/latest 语义、所有
错误映射、无 PII 字段、重复目录项、timeout 和 gateway close。它不增加 UI、Drift／SQLite、缓存、离线、同步、导出／下载、搜索、
分页、管理导航、报告创建／刷新／删除、生产 identity provider、真实平台或真机验收；这些边界另行交付。

#### Slice 6AU：Flutter current-city 管理报告 consumer

Slice 6AU 把 6AT gateway 接入已有管理报告浏览器。项目坐标只来自该浏览器已经通过 management-analysis context 端点
重新授权的 `ManagementAnalysisContext`；它不从个人 `TrustedSessionContext`、Widget 自由输入或 current-city 响应正文
推导项目。个人项目和管理项目继续保持独立。

已有渠道报告仍是默认视图。用户必须明确选择“当前城市”后，客户端才为当前管理项目读取 current-city 目录；目录第一项
不自动打开，也不称为 current、latest、最新有效或取代快照。详情只使用用户选中的
`CurrentCityReportSnapshotSummary`。切换管理项目、切回渠道视图、重试或销毁页面时，ViewModel 增加 generation 并清除
旧目录、旧选择和旧报告；迟到响应不能恢复已清除的状态。

current-city panel 只显示 6AT 已严格解析的固定元数据、报告版本、来源范围、隐私规则、时区、截止点、两个期间、target
context、城市 ID、`displayed` 计数和 `suppressed` 状态。它不重算指标或隐私，不把隐藏值显示为 `0`，也不把城市 ID
转换或猜测成名称。城市行使用按需构建的纵向列表，不使用要求横向滚动的宽表。

composition root 构造、传递并关闭独立 `CurrentCityReportGateway`；未配置 Backend、未认证、禁止、未找到、不可信、服务
不可用、网络或协议失败都显示稳定文案，不显示响应正文。空目录是成功空态。目录、报告和错误状态提供 heading／live
region 语义；320×568、200% 字号和键盘进入详情、返回目录、焦点恢复必须有 Widget 测试。

本 Slice 不修改 PostgreSQL、Backend HTTP、6AT parser 或渠道 wire／DTO，不增加 Drift、缓存、离线、同步、导出、地图、
城市名称、geometry、搜索、分页、筛选、original／parent／overlap 区域视图、报告更正／删除／retention、warehouse、真实
identity provider 或六平台 runtime 证据。

只有高级分析可显示：

```text
兴趣算术指数 = sum(单次兴趣等级) / 有效接触数
```

显示时必须警示：该公式临时假设 `0→1→2→3→4` 相邻等级距离相等，不能取代分布和中位等级。

#### Slice 6AV：私有管理兴趣五档分布合同

Slice 6AV 固定一个独立、版本化的管理报告候选：
`contact_sessions_by_interest_level_two_periods@1`。它的 metric identity 是
`interest_distribution@1`，dimension 是 `interest_level`，产品视图分类是 `management`（不是 DB 输出字段），granularity 是
`iso_week_monday_v1`，query fingerprint 是
`management-report:contact_sessions_by_interest_level_two_periods:v1`，privacy policy 是
`management_interest_distribution_privacy_v1`，source scope 是
`backend_accepted_active_contacts_current_revision`。

统计单位固定为 Backend 已接受的有效接触场次。贡献者固定为可信的 `app_user_id`，不是客户端提交的姓名、邮箱或其他
身份字段。服务端使用项目的 IANA 报告时区和可信 `data_cutoff_utc`，取截止点之前最近两个已经结束且相邻的完整 ISO 周，
并以当地周边界分别转换为 UTC 半开期间。客户端不能提交项目、时区、截止点、期间、等级、筛选或任意 SQL。

结果固定为 `previous × 0..4` 与 `current × 0..4` 的十个格。每格只有期间、`interest_level`、privacy status 和可选的
整数 count；没有 total cell。v1 是 count-only，不返回中位数、比例、百分点差、算术指数或其他派生统计。没有记录的等级仍须
出现在完整网格中，但不能把未通过隐私检查的值表示为精确 `0`。

每个期间的五个等级分别计算 `N`、`P` 和 `M`：`N` 是该期间该等级的有效接触场次数，`P` 是不同可信贡献者数量，
`M` 是单一贡献者的最大贡献数。单格只有在 `N >= 10`、`P >= 3` 且 `2 × M <= N` 时才可显示。若该期间任一等级不安全，
该期间五格整体为 `suppressed`，每格的 count 都是 JSON `null`；另一期间独立判断。这个期间闭包不依赖已有渠道或 current-city
报告是否恰好隐藏总数，避免通过跨报告相减恢复兴趣档位。

PostgreSQL private policy／executor 与独立 Dart 纯政策合同必须对同一无 PII synthetic fixture 产生相同的十格顺序、状态和值。
检查应包含“兴趣某一档不安全，但同期渠道总数和城市总数可显示”的反例；兴趣报告仍整体隐藏该期间。输出不得包含贡献者、接触、
revision、原始答案、地点、推广对象、PII 或隐藏前值。

本 Slice 不增加 runtime bridge、HTTP、快照、发布 lineage、目录、Flutter UI、导出、缓存、离线、同步、warehouse 或任何
真实平台／真人证据。不修改已有渠道或 current-city 报告合同，也不交付 original、parent、overlap 区域视图、报告更正／取代或
retention。

#### Slice 6AW：固定管理兴趣报告快照与发布 lineage

Slice 6AW 只在私有 PostgreSQL 边界把符合 6AV 完整受保护文档合同的兴趣五档候选保存为不可变快照。它复用通用的受保护 snapshot
storage，但必须使用独立的兴趣 release attempt、request claim family 和 provenance；不能把十格兴趣文档塞入渠道
16 格发布链或 current-city 区域 lineage。

兴趣专用 validator／pair comparison 固定 6AV 的 report、metric、dimension、统计单位、两个完整 ISO 周、period
boundary、query fingerprint、privacy policy、source scope 和 `previous/current × interest_level 0..4` 的十格顺序。
只有符合 6AV 完整受保护文档合同的文档可以建立快照；私有 release 在固定事务内调用 6AV executor 生成候选；`displayed` 只能有通过 6AV 保护的整数 count，`suppressed` 必须是 JSON `null`。
它仍然是 count-only，不增加中位数、比例、百分点差、total cell 或其他派生值。unavailable、额外字段、错误固定 identity／
metadata、缺失／重复／乱序网格和敏感字段都必须失败关闭。

私有 release 只提交 request UUID、可信内部用户、项目和固定报告 definition／version。数据库在锁内重新验证
`release_management_reports`，在同一 release transaction 中派生可信项目报告时区 revision 与 `data_cutoff_utc`，再执行
6AV executor；调用方不能提交报告 JSON、时区、截止点、期间、兴趣等级、筛选或 SQL。首次合法发布建立唯一
baseline；后续成功发布只能推进 cutoff，保持定义、period definition／boundary、网格、query fingerprint、privacy policy、source scope 和
时区 revision 一致，并链接前一 snapshot。相同 request 与固定上下文必须精确幂等，不新增 snapshot 或 attempt。

same／earlier cutoff、没有共享期间、共享期间内的兴趣格值或隐私状态变化，以及报告定义、period definition／boundary、网格、query fingerprint、privacy
policy、source scope 或可信时区 revision 漂移，都返回稳定 blocked reason。blocked attempt 只保存最小 lineage 和 reason，
不保存候选文档、cells、来源、贡献者、隐藏前值或 PII；snapshot、attempt 和 request claim 均追加不可变，不允许 UPDATE
或 DELETE。兴趣 request UUID 与 channel、current-city request UUID 互斥，兴趣 provenance 不能冒充它们的 provenance。

release writer 之外，runtime、`PUBLIC`、普通 app role 和区域维护角色不能执行兴趣发布、读取兴趣 provenance 或直接写兴趣
snapshot／attempt 表。通用 snapshot storage 必须对专用 release writer 实施 report-family 行级隔离；current-city writer 不能读取或
插入兴趣 snapshot，兴趣 writer 也不能越过自己的固定 report 与 lineage。6AW 不交付 authorized read、runtime bridge、HTTP、Flutter、Drift、缓存、离线、同步、目录、导出、
warehouse、retention、报告更正／取代、生产调度或任何 Apple／Android／iOS／macOS／Windows／Linux／Web 真人平台证据；
完整 Docker、checksum、dump／restore 和 synthetic fixture 只证明当前 DB-only 合同与 ACL 边界。

#### Slice 6AY：向 Backend runtime 开放管理兴趣快照读取桥

Slice 6AY 只把 6AX 的 private read 接到 Backend runtime。它依赖已交付的 0063 合同，不重复实现授权、interest provenance、6AV
validator、撤权锁或 value-free audit。bridge 接收 Backend 已验证的 exact external `issuer + subject`、显式 project UUID 和
snapshot UUID。它只映射现有且 active 的 identity，不 trim、bootstrap、读取 session context 或接受客户端提交的内部用户、capability、
时区、截止点、期间、筛选或 SQL。

0064 bridge 使用 `SECURITY DEFINER` 和固定 `search_path = pg_catalog`，只调用
`app_private.read_authorized_management_interest_report_snapshot_v1(uuid, uuid, uuid)`。runtime 只拥有 bridge 的
`EXECUTE`，不能使用 `app_private`，不能执行 0063 private function，也不能读取用户、identity、snapshot、provenance 或 audit 表。
bridge owner 必须与 0063 private function owner 相同，且不能是 runtime、reader 或 release-writer。

Backend adapter 接收已有 `VerifiedIdentity`，只执行一次固定参数化 SQL。它严格解析 0063 的 root keys、access contract、请求和解析出的
snapshot、结果状态、reason code 及 6AX protected report。它只接受 `previous/current × interest_level 0..4` 的十格、合法 count 和
`suppressed = null`，拒绝额外字段、PII、报告值漂移和其他 report family。它只把 `42501` 映射为 typed `forbidden`；未知 SQLSTATE、SQL、
数据库消息和栈不进入 runtime 结果。此 Slice 不增加 HTTP route；wire 错误映射留给后续切片。

真实 PostgreSQL integration 在自己的事务中建立 synthetic identity、project 和 6AW snapshot，设置 runtime role，验证一次 bridge
调用、严格 parser 和未知 identity 的失败关闭，最后回滚。Docker runner 自动发现 0064 migration、check 和 fixture，并显式运行第八条
Backend integration；现有 0063 read/revoke 并发、checksum 和 dump／restore 继续运行。恢复库只重跑 check 和 fixture，不重新执行 migration，也不重跑
会提交 synthetic 行的并发脚本。所有结果仍是 DB-only 证据，不证明 HTTP、Flutter、导出、生产 identity provider、真实账号或真人平台。

#### Slice 6AZ：通过 Backend HTTP 读取管理兴趣快照

Slice 6AZ 将 6AY 的 interest snapshot store 接到一个固定的 HTTP GET：

```text
GET /v1/projects/:projectId/management-interest-report-snapshots/:snapshotId
```

handler 先解析 Bearer token 并完成 identity verification，再检查 project／snapshot UUID、query、GET body 和 6AY store 是否存在。
认证失败时，即使路径、query、body 或 store 不合法，也先返回 `401 unauthenticated`。认证通过后，handler 只调用 6AY adapter，不读取
`SessionContext`、通用报告 reader、current-city reader、private schema 或客户端查询条件。

成功响应保留 6AX 的 protected report，并返回 `access_event_id` 和 `snapshot_id`。handler 等待 adapter 的 PostgreSQL Promise 完成后才
发送响应。HTTP 只做 wire mapping，不复制 6AX／6AY 的授权、provenance、validator、锁或审计逻辑。

| 结果 | HTTP 合同 |
| --- | --- |
| token 缺失或验证失败 | `401 unauthenticated` |
| UUID、query 或 GET body 无效 | `400 invalid_management_interest_report_snapshot_request` |
| 6AY authorization forbidden | `403 management_interest_report_snapshot_forbidden` |
| 快照不存在或跨项目 | `404 management_interest_report_snapshot_not_found` |
| interest provenance 不可信 | `409 management_interest_report_snapshot_untrusted` |
| verifier、adapter、数据库或未知 SQLSTATE 异常 | `503 management_interest_report_snapshot_unavailable` |

`404` 和 `409` 可以带不含报告值的 `access_event_id`。所有响应使用 JSON `Content-Type` 和 `Cache-Control: no-store`；错误不含数据库消息、
SQL、栈、external subject、授权关系、报告格或 PII。6AZ 不增加 PostgreSQL migration、check、fixture、并发脚本或新的 Docker 数据库
合同。CI 仍运行既有 6AY PostgreSQL suite；本切片的新增证据来自 Backend handler、route 和 production composition 测试。

本 Slice 不增加目录、分页、搜索、latest／current 选择、Flutter、Drift、导出、下载、缓存、离线、同步、快照创建／刷新／更正／删除、
warehouse、retention、生产 identity provider、真实账号或任何平台真机证据。

#### Slice 6BA：提供管理兴趣快照 metadata-only 有界目录

Slice 6BA 为 6AW／6AX／6AY／6AZ 增加 interest 专用的 metadata-only 快照目录。它使用独立的数据库 directory function、runtime bridge、
访问审计和 provenance 过滤，不复用 0035 channel directory 或 0060 current-city directory。调用方必须提供显式 project UUID；数据库在每次
请求中重新确认组织成员、项目成员、项目状态和 `view_anonymous_analytics`。

目录只接受 6AW interest release family 中 `approved`／`approved_baseline` 且 `reason_codes = []` 的快照。snapshot 与 release attempt 必须在
project、report、version、query fingerprint、release lineage、报告时区、`data_cutoff_utc`、previous snapshot 和 source watermark 上完全对齐。
channel、current-city、legacy、blocked、跨项目、claim 不匹配和 lineage／metadata 漂移的记录不进入目录。

结果最多 20 项，按 `data_cutoff_utc DESC`、`released_at_utc DESC`、`snapshot_id DESC` 排序。数据库 envelope 固定包含
`access_contract_id`、`access_event_id`、`project_id` 和 `snapshots`；HTTP 成功正文不转发内部 `access_contract_id`，只含其余三项。
每项只包含 `snapshot_id`、`report_id`、`report_version`、`reporting_time_zone`、`data_cutoff_utc` 和 `released_at_utc`。第一项只是固定排序中的
第一项，不表示 current、latest、最新有效或未被取代。响应和审计均不得包含 protected report、cells、suppressed 前值、来源、贡献者或 PII。
空目录仍返回成功结果，并保存不含 snapshot ID 的 value-free directory audit。

runtime bridge 使用 exact external `issuer + subject`，`SECURITY DEFINER` 和固定 `search_path = pg_catalog`。runtime 只有 bridge `EXECUTE`，
不能使用 `app_private`、读取 directory／snapshot／attempt／claim 表或直接执行 private function。Backend 只调用专用 directory adapter，
严格解析固定 JSON，不能调用 6AX 单份读取、6AY bridge、通用 reader、current-city reader、`SessionContext` 或客户端查询。

HTTP 固定入口为：

```text
GET /v1/projects/:projectId/management-interest-report-snapshots
```

handler 先验证 Bearer token，再检查 project UUID、query、GET body 和 directory store。认证失败先返回 `401`。认证通过后，成功响应只返回
metadata-only directory；所有响应使用 JSON 和 `Cache-Control: no-store`。目录错误只使用稳定的 `400`、`403` 和 `503` code，不为被过滤的
单个 snapshot 暴露 `404` 或 `409`。

本 Slice 的 PostgreSQL migration、check、fixture、并发脚本、Backend integration、strict parser、HTTP route 和 composition 测试必须覆盖
授权、撤权、exact identity、跨项目、独立 interest provenance、20 项上限、空目录、固定排序、审计不可变、最小 runtime ACL、认证顺序、
GET body、错误脱敏、Promise gate 和 `no-store`。Docker runner 在源库执行完整数据库合同和 checksum；dump／restore 后，恢复库只重跑
check 和 fixture，不重新执行 migration、checksum 或提交型并发脚本。Docker、HTTP 和 Backend 测试分别只证明各自合同，不证明 Flutter、导出、缓存、离线、生产身份或真人平台运行时。

本 Slice 不增加 Flutter、Dart gateway、管理 consumer、导航上下文、分页、搜索、筛选、导出、下载、缓存、离线、同步、快照创建／刷新／更正／
删除、retention、warehouse、生产调度、真实账号或六平台真机验收。

#### Slice 6BB：为管理兴趣快照目录与详情提供 Flutter typed gateway

Slice 6BB 只为 6BA 的 interest snapshot metadata-only 目录和 6AZ 的显式单份详情提供独立的 `InterestReportGateway`。它是
把固定 HTTPS JSON 解析成不可变 Dart 类型的窄 transport 适配器，不复用 legacy channel gateway 或 current-city gateway，也不
承担管理项目上下文、页面状态或报告计算。

固定入口为：

```text
GET /v1/projects/:projectId/management-interest-report-snapshots
GET /v1/projects/:projectId/management-interest-report-snapshots/:snapshotId
```

两个请求只接受显式 UUID path 参数，不接受 query、GET body、筛选、分页、报告定义、时区、截止点或客户端提交的内部身份。6BA
数据库 bridge 的内部 envelope 固定有 `access_contract_id`、`access_event_id`、`project_id` 和 `snapshots` 四项；这是 DB-only
合同。HTTP 目录成功正文只含 `access_event_id`、`project_id` 和 `snapshots` 三项，内部 `access_contract_id` 不得转发，也不得
出现在 Dart 类型。目录项严格只有 `snapshot_id`、`report_id`、`report_version`、`reporting_time_zone`、`data_cutoff_utc` 和
`released_at_utc` 六项，最多 20 项，并保持 Backend 的 `data_cutoff_utc DESC`、`released_at_utc DESC`、`snapshot_id DESC`
顺序。空目录是成功的空列表；第一项只是固定排序中的第一项，不表示 current、latest、最新有效或未被取代。

6AZ 详情成功正文严格只有 `access_event_id`、`snapshot_id` 和 `report` 三项。`report` 必须符合 6AV 的固定十格 interest
protected report：报告和指标 identity、项目、两个相邻完整期间、`previous/current × interest_level 0..4` 的十格顺序、
`displayed` 的安全整数和 `suppressed` 的 JSON `null` 均须严格验证。目录摘要与详情的 project／snapshot 必须一致；调用方只能
把用户明确选择的摘要传给详情，不从目录首项推断 current 或 latest。解析器拒绝额外字段、缺失字段、类型错误、重复或错误顺序、错误
项目／快照绑定、非 canonical UTC／IANA 时区和任何 source、contributor、contact、location、geometry 或 PII。

gateway 从 `IdentitySession` 取得当前 Bearer token，调用参数和 Widget／ViewModel 都不能提供 token。每个请求先取得 token；收到
一次 `401` 时只刷新并重试一次，第二次 `401` 不得继续循环。`400`、`403`、`404`、`409`、`503`、网络／timeout、非 JSON、错误
`Content-Type`、缺失或额外字段、strict parser 失败和 `no-store` 不符合时，均映射为稳定 typed failure，不返回部分目录或报告。
成功和错误响应都不把 token、external subject、响应正文或数据库错误写入日志；成功必须有 JSON `Content-Type` 与
`Cache-Control: no-store`。

解析后的对象只在本次调用期间保存在内存，并通过不可变类型暴露。6BB 不增加 UI、ViewModel、Widget、composition／AppDependencies
接线、导航、Drift／SQLite、缓存、离线、同步、导出／下载、搜索、分页、报告创建／刷新／更正／删除、生产 identity provider、真实
账号或 Android、iOS、macOS、Windows、Linux、Web 真机验收。它也不修改 6BA／6AZ 的 PostgreSQL 或 Backend 合同；Backend、DB 和
Flutter 各自的测试证据不得相互冒充。

本 Slice 的自动测试使用 synthetic HTTP、fake `IdentitySession` 和内存 `MockClient`，覆盖固定 path、无 query／GET body、Bearer
注入、一次 `401` 刷新、严格目录／详情 parser、20 项上限和服务端顺序、空目录、首项无 current／latest 语义、显式 project／snapshot
传递、错误映射、项目／快照不匹配、PII／额外字段拒绝、`no-store`、timeout、网络失败和 gateway `close`。这些测试证明 Dart
transport 合同，不证明 6BA／6AZ 的数据库授权、HTTP 生产身份、UI、Drift、缓存、离线、导出、真实账号或六平台 runtime。

#### Slice 6BC：为管理兴趣报告提供 Flutter UI consumer

Slice 6BC 在既有管理报告浏览器中增加独立 interest consumer。浏览器使用一个互斥 report-family 状态表示
渠道、当前城市和兴趣三个视图，不使用多个布尔开关组合隐式状态。渠道报告仍是默认视图；未选择 interest 时，
`InterestReportGateway` 不发请求。

interest project ID 只来自当前已解析并重新授权的 `ManagementAnalysisContext`。无管理上下文时不请求，也不回退到
个人 `TrustedSessionContext`、Widget 自由输入或响应正文的 project ID。切换管理项目或 report family 会立即移除旧 interest
panel，使待定目录或详情响应无法恢复旧项目或旧 family。

独立 `InterestReportPanel` 和 ViewModel 使用 6BB 的 typed directory、summary、snapshot、period 和 cell，不复用 channel 或
current-city DTO。目录保留服务端顺序，空目录是成功状态，第一项不会自动打开，也不获得 current、latest 或 as-of
语义。只有用户明确选择当前目录成员后，ViewModel 才将同一 project 和 summary 交给详情 gateway。

详情只显示固定报告 identity、项目、时区、截止时间、期间、来源／隐私元数据和十格服务端已保护结果。`displayed`
显示计数；`suppressed` 只显示“已隐藏 / Hidden”，不显示为零。consumer 不计算总计、比例、平均等级、中位数或趋势。

ViewModel 使用 generation 隔离目录、详情、项目切换、返回目录、重试和 dispose；旧响应不能改变当前状态。UI 提供中英文、
320×568、200% 字号、Tab／Shift-Tab、Enter／Space、Escape／返回、焦点恢复、heading 和错误 live region。composition root 构造、
传递并关闭独立 gateway；未配置 Backend 时使用 deferred 失败状态，不访问网络。

6BC 不修改 6BB parser、Backend、PostgreSQL、channel／current-city 合同，不建立共享 report-family DTO 或泛型 panel，也不增加
Drift、缓存、离线、同步、导出、下载、分享、报告生成／更正／删除、生产身份或真机证据。

#### Slice 6BD：固定原始区域城市保护报告的 PostgreSQL 合同

Slice 6BD 只定义一份私有、DB-only 的原始区域城市报告候选：
`contact_sessions_by_original_region_two_periods@1`。它固定 `metric=contact_sessions@1`、
`view_mode=original`、`dimension=original_region`、`region_granularity=city`、项目报告 IANA 时区和两个相邻完整 ISO 周。
它的来源树上下文是一个精确的 `source_tree_version + source_content_fingerprint` tuple；报告不得混合两个来源树，
也不得为了得到单一结果自动选择 current、latest 或名称相似的树。

每条统计记录必须通过 6AL 的 `original` 证据解析，并使用保存的原始版本、指纹和区域节点沿同一棵树找到唯一城市祖先。
6BD 不读取 6AM current target context，不做 current selection、跨版本 mapping、坐标重新解析或名称／父链猜测。来源 release、
指纹、节点、城市父链或其他必要证据缺失时，该记录不进入可报告集合；如果候选集合出现多个来源树 tuple、没有可用来源树或证据漂移，
executor 返回稳定 unavailable／失败关闭，而不是筛掉冲突项后跨树聚合。

报告的 `data_cutoff_utc` 只定义本次纳入已接受事实的边界；它不是用户可选择的历史 `as-of`，不重建某一时刻的区域树，
也不把 cutoff 当作 current 或 latest release 选择。输出包括固定报告 identity、项目、时区、两个期间、cutoff、单一来源树 tuple 和该来源树的全部城市
稳定完整网格。每个期间和城市格先执行 `k=10`、至少三位贡献者和任一贡献者不超过一半的保护，再按稳定城市顺序执行互补隐藏；
`displayed` 只保存安全整数，`suppressed` 固定为 JSON `null`。输出不得包含城市名称、边界、坐标、来源、接触、revision、贡献者或其他 PII。

这是一份 private PostgreSQL 合同，不是 snapshot、release lineage、authorized read、runtime bridge、HTTP route、Flutter consumer、
Drift、缓存、离线、同步、导出、parent／overlap 处理、retention、warehouse、自动调度或真实平台验收。它不修改 6AN current-city 合同，
也不把 current projection 解释为 original 历史重建。

本 Slice 的数据库实现应新增 0066 migration、结构／权限 check、synthetic fixture 和独立并发检查。检查必须覆盖 original 精确来源、单一来源树、
唯一城市祖先、missing／drift／`not_reportable`、混合来源树失败关闭、两个完整期间、全城市网格、三项 primary 阈值、互补隐藏、无敏感输出、
最小 private ACL、checksum 和 dump／restore。Docker、SQL fixture 和并发脚本只证明 synthetic DB-only 合同，不证明 runtime、HTTP、Flutter、
导出、生产身份、任意 as-of 或六平台真人运行时。

#### Slice 6BE：登记渠道管理报告快照的更正与取代关系

Slice 6BE 只在 private PostgreSQL 中登记已有 6J trusted-v2 渠道管理报告快照的 replacement lineage。它不生成新的报告快照，也不改变 6J 的发布函数、
快照内容、目录、授权读取、HTTP、导出或 Flutter 行为。

登记请求必须引用一份旧快照和一份新快照。数据库重新确认两份快照都属于同一项目、同一 report ID、version、query fingerprint、reporting time zone 和
release lineage，并确认两份快照都有 6J trusted-v2 provenance。新快照的 `data_cutoff_utc` 和发布时间必须晚于旧快照。调用方不能提交报告 JSON、cells、
时区、截止点、来源证据或 capability 来替代数据库检查。

登记原因只允许 `late_accepted_data`、`contact_revision` 和 `contact_void`。分析定义修正和跨版本取代留给后续独立工作单元。

每份旧快照最多有一个直接 replacement，每份新快照最多替代一份旧快照。合法关系可以继续向前形成严格有向链，但不能自链接、循环或分叉；已被取代的快照
不能再次作为当前链头。登记只引用已有快照，不创建 snapshot、release attempt 或报告正文。相同 request UUID 和完全相同的 canonical payload 精确幂等；
载荷漂移、跨项目、current-city、interest、legacy、blocked、未知 provenance、stale head、倒序时间或上下文漂移失败关闭。

登记使用 `release_management_reports` 授权链。事务取得请求、项目和 replacement lineage 锁后，必须重新确认授权和两份 trusted-v2 provenance。
撤权先提交时登记失败，登记先取得锁时撤权等待事务完成。生命周期查询对可信渠道快照只返回快照 ID、`active`／`superseded` 状态和直接 replacement snapshot ID，
未知或不可信来源返回 value-free `not_found`。
不返回报告正文、cells、隐藏前值、来源、贡献者、地点、授权关系或 PII。关系和最小审计证据追加不可变，不允许 UPDATE 或 DELETE；`PUBLIC`、
`tongxingzhe_runtime`、普通 app role、reader 和其他 report-family writer 不能绕过 private function 直接读写关系。

6BE 不决定或执行物理删除、tombstone、账号／组织删除、恢复期或 retention 期限。current-city、interest 和 original-region report family 不复用该合同，
必须各自验证 provenance 和生命周期语义。Docker 和 SQL fixture 只证明 synthetic DB-only replacement ledger、授权、并发、不可变约束和 ACL，
不证明报告生成、HTTP、Flutter、导出、生产身份、删除规则、retention 或六平台真人运行时。

本 Slice 的数据库实现应新增 0067 migration、结构／权限 check、synthetic fixture 和独立并发脚本。完整测试覆盖合法链、生命周期查询、精确幂等、载荷漂移、
跨项目／跨 report family／legacy／blocked／未知来源拒绝、stale head、自链接、分叉、循环、倒序时间、旧快照字节不变、value-free 结果、追加不可变、
最小 ACL、两种撤权锁顺序、checksum 和 dump／restore。并发脚本提交 synthetic 行，恢复库只重跑 check 和 fixture，不重新执行 migration，也不重跑该脚本。

#### Slice 6BF：固定管理报告删除与保留边界

管理报告没有按创建时间计算的独立 retention TTL。组织存在时，快照、发布 provenance、replacement lineage 和含业务内容的审计属于组织业务数据。
授权撤回只立即阻止该成员继续读取、发布和导出，不删除报告。更正版取代只登记 lineage，也不删除旧快照。

账号删除恢复期届满后，组织报告继续保留。报告和审计中的自然人归属必须改为不可反查的“已删除成员”，不能阻止账号身份清除或保留可反查身份。
组织删除申请生效后的三十天只读期内，仍获授权的成员可以读取已有报告，但不能发布新报告、登记 replacement 或生成新的导出文件。期限内恢复时，
已有报告保持原状，不产生 tombstone 或清除资格记录。

组织删除恢复期届满后，Slice 7 的删除终结流程必须清除全部 report family 的快照、正文、provenance、replacement lineage，以及含业务内容的读取、目录和导出审计。
只保留不含报告 ID、快照 ID、报告内容、成员身份或其他业务内容的最小组织删除审计。清除未完成或无法证明时，组织及其报告保持不可访问，不能返回部分成功。
logical tombstone 或 purge eligibility 只能证明访问门禁或清除资格，不能冒充物理清除证据。

生产备份的具体期限、RPO 和 RTO 由部署评审决定。恢复副本在对外服务前必须重放已完成的组织删除事实，防止已删除数据复活。Docker dump／restore 只证明测试库结构和
synthetic 合同，不证明生产备份、灾备副本或底层报告数据已清除。

6BF 只交付产品、隐私和后续测试合同。它不新增 PostgreSQL migration、tombstone、清除资格、清理 worker、HTTP、Flutter 或组织删除入口。
账号与组织生命周期、物理清除、备份演练和真实平台证据仍由 Slice 7 的独立工作单元交付。

#### Slice 6BG：固定原始区域管理报告快照发布 lineage

Slice 6BG 为 6BD 的原始区域报告候选增加独立的、私有 DB-only snapshot／release lineage。它复用不可变的
`app_private.management_report_snapshots` 存储，但使用专用的原始区域 release attempt、writer role、行级范围和
request-claim family；不能把原始区域报告伪装成 channel、current-city 或 interest provenance。

发布调用方只提交 request UUID、可信内部用户、项目和固定 report identity。数据库在请求、项目和 lineage 锁后重新确认
`release_management_reports`、组织／项目成员关系和项目报告时区 revision，再调用 6BD executor 生成候选。调用方不能提交
报告 JSON、cells、时区、截止点、来源树 tuple、capability、target tree 或 SQL。候选必须继续遵守 6BD 的 original 证据、单一
`source_tree_version + source_content_fingerprint`、完整城市网格和隐私保护合同。

首个成功的 `completed` 候选建立唯一 `approved_baseline`。后续成功发布只能使用同一项目、report／version、query fingerprint、
privacy、source scope、期间定义、报告时区 revision 和精确来源树 tuple，并把新 snapshot 链接到当前 lineage head。`data_cutoff_utc`
必须严格前进，source change sequence 不能回退；共享期间的 displayed 值或 privacy 状态变化、没有共享期间、来源树 tuple 改变、
来源不可用，或已发布 lineage 与候选的固定上下文漂移，都返回稳定 blocked reason，不生成新 snapshot。executor 内部定义不一致属于实现错误，必须抛出，不能伪装成业务 blocked attempt。

授权仍有效时，同一 request UUID 与完全相同的固定输入精确幂等，不新增 attempt 或 snapshot；身份漂移、跨项目和跨 report family
request claim 复用失败关闭。blocked attempt 只保留固定 reason 和最小 value-free lineage metadata，不保存候选报告、
cells、隐藏前值、来源、contact、contributor、区域名称、坐标或 PII。snapshot、attempt 和 request claim 均追加不可变，不允许
UPDATE 或 DELETE；撤权与发布在等待锁后重新确认授权。

本 Slice 不增加 authorized read、runtime bridge、HTTP、Flutter、目录／latest 查询、导出、缓存、离线、同步、parent／overlap
下钻、任意历史 `as-of`、replacement、tombstone、retention、组织清除、warehouse、调度或真实平台验收。6BF 的删除／保留边界和
Slice 7 的组织生命周期继续独立存在。

本 Slice 的数据库实现应新增 0068 migration、结构／权限 check、synthetic rollback fixture 和独立并发检查。Docker runner 在源库验证 checksum；
dump／restore 后，恢复库只重跑 check 和 fixture，不重新执行 migration，也不重跑会提交 synthetic 行的并发脚本。通过只证明 synthetic
PostgreSQL 中已观察到的 snapshot／release、授权、幂等、并发、不可变性、value-free 失败关闭和 ACL；不证明 authorized read、
runtime、HTTP、Flutter、生产身份、删除、备份清除或六平台真人运行时。

#### Slice 6BH：授权读取单份原始区域管理报告快照

Slice 6BH 只在 private PostgreSQL 中读取一份显式指定的 6BG 原始区域快照。调用方只提交可信内部用户、项目和 snapshot UUID；
不能提交报告 JSON、cells、来源树 tuple、时区、cutoff、capability、筛选或 SQL。数据库在同一事务内重新确认 active user、组织成员、
项目成员、项目状态和 `view_anonymous_analytics`。

读取只信任 0068 `original_region_management_report_snapshot_release` request claim family 中的 `approved_baseline`／`approved` attempt。
attempt、claim 和 snapshot 的 project、report／version、query fingerprint、release lineage、报告时区 revision、cutoff、previous／compared
pointer、source change watermark 和 `source_tree_version + source_content_fingerprint` 必须完全对齐。返回前再次运行 6BD original-region
document validator；不重算、不重新归类、不改写，也不自动选择 latest。

`completed` 才返回既有 protected report。unknown 或 cross-project snapshot 统一返回 value-free `not_found`；同项目的 channel、current-city、
interest、legacy、blocked、缺失或漂移 provenance 返回 `untrusted_provenance`。后两种结果都不返回报告正文，不能用来探测其他项目。

每次已授权尝试在同一事务追加原始区域专用、不可变、value-free 的访问审计。审计只保存最小授权和 lineage metadata，不保存
`protected_report`、cells、隐藏前值、来源记录、contact、contributor、区域名称、坐标或 PII。未授权、撤权、过期、release-only、
无有效项目成员或 inactive project 调用失败关闭且不写审计。`untrusted_provenance` 审计中的 source tree tuple 和 watermark 固定为 `NULL`，
不能把未经验证的字段写成可信 provenance。读取与撤权复用同一授权锁顺序。

本 Slice 增加 0069 migration、structural check、rollback fixture 和 read／revoke 并发脚本。Docker runner 自动运行 checksum 与
dump／restore；恢复库只重跑 check 和 fixture，不重新执行 migration，也不重跑会提交 synthetic 行的并发脚本。它不增加 runtime bridge、HTTP、
目录／latest、Flutter、Drift、导出、缓存、离线、同步、replacement、删除、retention、warehouse、生产身份或真实平台验收。

#### Slice 6BI：通过 exact identity bridge 读取原始区域管理报告快照

Slice 6BI 通过 0070 `app_data` bridge 把 6BH 的 0069 private read 接到 Backend runtime。Backend 先验证 external `issuer + subject`，然后只把
verified identity、显式 project UUID 和 snapshot UUID 传给 bridge。bridge 只映射现有且 active 的 identity，不 trim、bootstrap、读取
`SessionContext`，也不接受内部用户 ID、capability、时区、截止点、source tree tuple、筛选或 SQL。runtime 只拥有 bridge `EXECUTE`，不能使用
`app_private` schema 或读取 private 表。

bridge 使用 `SECURITY DEFINER` 和固定 `search_path = pg_catalog`，只调用
`app_private.read_authorized_management_original_region_report_snapshot_v1(uuid, uuid, uuid)`。Backend adapter 只执行一次固定参数化 SQL，并
严格解析 0069 envelope。`completed` 必须通过 original-region report 的固定 17 个 keys、project／snapshot 绑定、selected source tree tuple、
两期完整城市网格、连续 `cell_order`、安全整数和 `suppressed = null` 检查。parser 拒绝额外字段、其他 report family、城市名称、坐标、来源记录、
贡献者、contact 和 PII。`not_found` 与 `untrusted_provenance` 不含正文；只有 SQLSTATE `42501` 映射为 typed `forbidden`，其他数据库错误继续向上抛出。

本 Slice 增加 0070 migration、structural check、rollback fixture、Backend typed store、strict parser 和真实 PostgreSQL integration。0069 已覆盖
private read 与撤权并发，因此本 Slice 不增加新的提交型并发脚本。它不增加 HTTP route、Bearer／JWT 验证、目录／latest、导出、缓存、离线、Drift、
同步、Flutter UI、replacement、删除、retention、warehouse、生产身份或六平台真人证据。Docker synthetic 与 Backend integration 只能证明已观察到的
DB-only bridge、parser 和 ACL 合同。

#### Slice 6BJ：通过 Backend HTTP 读取原始区域管理报告快照

Slice 6BJ 将 6BI 的 `ManagementOriginalRegionReportSnapshotStore` 接到一个固定的 HTTP GET：

```text
GET /v1/projects/:projectId/management-original-region-report-snapshots/:snapshotId
```

handler 先解析并验证 Bearer identity，再验证两个 UUID、query、GET body 的 `Content-Length`／`Transfer-Encoding` 声明和专用 store。认证失败先返回
`401 unauthenticated`；认证通过后只把 verified identity、显式 project UUID 和 snapshot UUID 传给 6BI store，并等待 store Promise 完成后写响应。
它不使用 `SessionContext`、generic／current-city／interest store、`app_private` 或客户端 SQL。

`completed` 只返回 `access_event_id`、`snapshot_id` 和 `report`。`401`、`400`、`403`、`404`、`409`、`503` 使用固定 code；`404`／`409` 只能附带
value-free `access_event_id`。所有成功和错误响应使用 JSON 与 `Cache-Control: no-store`，不暴露数据库消息、SQL、栈、external subject、授权关系、报告格、
来源、贡献者、区域名称、坐标或 PII。production composition 只注入 6BI Postgres store，不复制 6BH／6BI 的授权、provenance、validator、撤权锁或 audit。

6BJ 只增加 Backend handler、route、composition 自动测试，不增加 migration、database check、fixture、PostgreSQL integration 或并发脚本。Docker
继续运行既有 0069／0070 suite，但不新增数据库步骤；synthetic HTTP 测试才是认证顺序、wire、status、no-store 和 Promise gate 的证据。本 Slice 不交付目录、
latest、分页、搜索、筛选、导出、缓存、离线、Flutter、Drift、UI、报告生成／发布／更正、删除、retention、warehouse、production JWT provider、真实账号或六平台真人运行时证据。

#### Slice 6BK：提供原始区域管理报告快照有界目录

Slice 6BK 为 6BG 至 6BJ 增加 original-region 专用 metadata-only 快照目录。数据库 private function 每次重新验证 active identity、组织／项目成员、
项目状态和 `view_anonymous_analytics`，并只列出 original-region release family 中 provenance 完整的 `approved_baseline` 或 `approved` 快照。它重新核对
project、report identity、query fingerprint、release lineage、报告时区 revision、cutoff、previous pointer、source watermark 和精确 source tree tuple。
generic、channel、current-city、interest、legacy、blocked、跨项目或漂移 provenance 不进入目录。

结果固定最多 20 项，按 `data_cutoff_utc DESC`、`released_at_utc DESC`、`snapshot_id DESC` 排序。第一项不表示 current、latest、最新有效或未被取代。
每项只含 snapshot ID、固定 report ID／version、报告时区、截止时间和发布时间。空目录返回成功和空数组。独立、追加不可变的 directory audit 只记录授权
lineage、project、访问时间和 0 至 20 的返回数量，不记录 snapshot ID、报告 metadata、source tuple、protected report、cells、来源、贡献者、区域名称、坐标或 PII。

runtime bridge 只接受 Backend 已验证且完全匹配的 active external `issuer + subject`，不 trim、不 bootstrap；`tongxingzhe_runtime` 只有 bridge `EXECUTE`。
Backend adapter 只执行一次固定 SQL，并严格检查四字段 DB envelope、三字段 HTTP root、六字段 item、project 绑定、UUID、时间、无重复、20 项上限和固定排序。
固定 HTTP collection route 为 `GET /v1/projects/:projectId/management-original-region-report-snapshots`。handler 先认证，再检查 project UUID、query、GET body 和
专用 store，并等待 Promise 完成后写响应。所有结果使用 JSON 与 `Cache-Control: no-store`。

本 Slice 增加 0071 migration、check、rollback fixture、授权撤回并发脚本、PostgreSQL integration、Backend adapter／handler／route／composition 测试和
production wiring。它不增加 Flutter、导出、缓存、离线、Drift、分页、搜索、自动 latest、snapshot 发布、更正、删除、retention、production identity 或真人平台证据。

#### Slice 6BL：为原始区域管理报告提供 Flutter typed gateway

Slice 6BL 只为 6BK 的 original-region metadata-only 目录和 6BJ 的显式单份详情提供独立的 `OriginalRegionReportGateway`。它把固定 HTTPS JSON
解析成不可变 Dart 类型，不复用 channel、current-city 或 interest gateway，也不承担管理项目上下文、页面状态或报告计算。

固定入口为：

```text
GET /v1/projects/:projectId/management-original-region-report-snapshots
GET /v1/projects/:projectId/management-original-region-report-snapshots/:snapshotId
```

两个请求只接受显式 canonical UUID path 参数，不接受 query、GET body、筛选、分页、时区、截止点、source tree tuple 或客户端身份。6BK 数据库
envelope 的 `access_contract_id` 仍是 DB-only 字段；HTTP 目录和 Dart 类型只接受 `access_event_id`、`project_id`、`snapshots` 三项。目录项严格
只有六个 metadata 字段，最多 20 项，无重复，并保持 `data_cutoff_utc DESC`、`released_at_utc DESC`、`snapshot_id DESC`。空目录成功；首项不表示
current、latest、最新有效或未被取代。

6BJ 详情成功正文只接受 `access_event_id`、`snapshot_id` 和 `report`。report parser 核对 17 个固定 keys、original view、city granularity、
显式 project／snapshot／summary、两个相邻完整期间、单一 selected source tree tuple、previous／current 相同城市集合与顺序、连续 `cell_order`、安全整数和
`suppressed = null`。它拒绝额外字段、错误绑定、其他 report family、来源记录、贡献者、contact、location、geometry、区域名称、坐标或 PII。

gateway 每次从 `IdentitySession` 取得 Bearer token。第一次 `401` 只刷新并重试一次；第二次 `401`、其他 HTTP 状态、timeout、network、identity、响应头或
parser 错误映射为稳定 typed failure，不返回部分结果。成功必须是 JSON 并带 `Cache-Control: no-store`。解析结果只留在内存；`close` 关闭 HTTP client。

本 Slice 使用 synthetic HTTP、fake `IdentitySession` 和内存 `MockClient` 测试 transport 合同。它不修改 Backend 或 PostgreSQL，不增加 Widget、ViewModel、
composition／`AppDependencies`、Drift、缓存、离线、同步、导出、下载、分享、生产 identity、真实账号或六平台真人运行时证据。

#### Slice 6BM：在 Flutter 中消费原始区域管理报告

6BM 把 6BL 的独立 `OriginalRegionReportGateway` 接入 `ManagementReportBrowser`。浏览器保留四个互斥 report family，默认仍为渠道报告。只有用户明确
选择原始区域视图后，consumer 才使用当前已重新授权的 `ManagementAnalysisContext.projectId` 读取目录。它不回退到个人项目，不自动打开首项，也不推断
current、latest、最新有效或 replacement。

独立 panel 和 ViewModel 只读取当前目录中用户明确选择的 summary。详情显示固定 report identity、项目、时区、截止点、发布时间、两个期间、source scope、
privacy policy、source-tree context、城市 ID 和服务端已保护的完整城市格。`displayed` 显示安全整数；`suppressed` 只显示“已隐藏 / Hidden”，不能显示为零。
客户端不排序、聚合、重算、重新归类或计算总计、比例、差值、趋势和隐私状态。

项目切换、report family 切换、返回目录、重试和 dispose 使旧 generation 失效。consumer 提供中英文、320×568、200% 字号、键盘、焦点恢复、heading 和
live region。composition root 构造、传递并关闭独立 gateway。

本 Slice 不修改 6BL parser、Backend、PostgreSQL、授权、provenance 或审计，也不增加 Drift、缓存、离线、同步、导出、下载、分享、搜索、分页、筛选、
地图、城市名称、父级／重叠区域、生产 identity 或六平台真人运行时证据。

#### Slice 6BN：固定原始区域快照的更正版取代 lineage

6BN 只在 private PostgreSQL 登记两份已经通过 6BG 的 original-region approved snapshot 之间的直接 replacement。两份快照必须属于同一
project、report／version、query fingerprint、privacy、source scope、报告时区 revision、期间、release lineage 和精确的
`source_tree_version + source_content_fingerprint`。新快照的 `data_cutoff_utc` 与发布时间必须晚于旧快照。该关系使用管理报告共享 request UUID ledger
中的独立 original-region replacement family claim、original-region 专用 provenance 和最小权限，不复用 6BE 的渠道 replacement ledger。release 与
replacement 使用同一个 request lock，同一 UUID 在两个合同中的先后顺序都失败关闭。

登记原因只允许 `late_accepted_data`、`contact_revision` 和 `contact_void`。旧快照与新快照保持不变；关系和最小 audit 追加且不可变，不允许
`UPDATE` 或 `DELETE`。每份旧快照最多有一个直接 replacement，每份新快照最多有一个 predecessor；自链接、循环、分叉和 stale head 失败关闭。
事务取得 request 与 lineage 锁后必须再次确认 `release_management_reports`。相同 request UUID 与 canonical payload 精确幂等，载荷漂移失败关闭。

生命周期查询只返回 snapshot ID、`active`／`superseded` 和直接 replacement ID，不返回报告格、来源、贡献者、地点或 PII。该 Slice 是 DB-only、value-free
合同，不生成 snapshot，不增加 runtime、HTTP、Flutter、目录、导出、缓存、离线或分享，也不执行删除、tombstone、retention、备份清除、
parent／overlap 查询、warehouse 或真人平台验收。跨版本或分析定义更正留给后续独立合同。

#### Slice 6BO：固定组织项目后续联系同意占比 opt-in 配置生命周期

6BO 只为组织项目保存 `follow_up_consent_ratio@1` 的当前 opt-in。它使用独立的 `app_private` 配置表和 private configure/read 合同，不复用个人项目的
0048 配置表。调用方使用可信内部 `app_user_id`，数据库重新确认活动账号、组织 workspace、组织 membership、项目 membership、项目状态和
`release_management_reports` capability。`view_anonymous_analytics` 只允许读取受保护管理分析，不允许修改此配置；本 Slice 不新增 capability。

每个版本追加保存 `enabled`、预期版本、版本号、request UUID、操作者、完整授权 provenance 和数据库记录时间。历史版本不能 UPDATE 或 DELETE。未配置和
当前停用均返回 `not_enabled`，启用返回 `enabled`。记录时间是审计时间，不是指标生效边界，也不裁切统计期间。调用方只提供可信内部 `app_user_id`，不能
自行提交 workspace、membership、capability grant 或 provenance。请求锁、项目配置锁、项目 status 变更触发器共享的 project lock 和既有授权锁必须保持固定顺序；
每次可能等待后都重新授权。项目归档与 configure 通过同一 project lock 线性化，0030 resolver 不替代归档锁。相同 request UUID 与相同 payload 精确幂等，载荷漂移、过期版本和并发冲突失败关闭。

配置结果只返回 metric、项目、状态、版本和时间等 value-free metadata，不返回比例、报告格、contact、推广对象、贡献者、地点或 PII。6BO 不读取
contact-target link，不生成比例候选，不增加 runtime bridge、HTTP、Flutter、报告、目录、导出、缓存、离线或 UI。它只提供 synthetic PostgreSQL DB-only
合同，不能证明比例数学或披露风险控制已经完成。

#### Slice 6BP：固定组织项目后续联系同意占比 private release-candidate

6BP 在组织项目当前 opt-in 为 enabled 时生成固定的
`contact_target_follow_up_consent_ratio_two_periods@1` private release-candidate。它使用
`follow_up_consent_ratio@1`、`contact_target_link` 统计单位、两个相邻且已经结束的完整 ISO 周、项目报告时区和数据库拥有的 cutoff。
配置记录时间不裁切统计期间。调用方只能提供可信内部 actor、显式项目、可信报告时区和数据库 cutoff；数据库在授权锁和项目锁后重新确认活动账号、
组织／项目 membership、项目状态、`release_management_reports` capability 和 6BO 当前 opt-in。`view_anonymous_analytics` 不能执行候选或修改配置。

候选只读取目标组织项目中当前有效 contact revision 的 contact-target link。同一 contact 的多个 link 分别计数，contributor 固定为 contact 的可信
`app_user_id`。草稿、接触尝试、作废接触、旧 revision、其他项目和 cutoff 之外的事实在候选集之前排除；问卷答案、reach count 和推广对象资料不能形成统计单位。
`yes` 是分子，`yes + no` 是分母；`unknown` 映射为 unanswered，`refused` 与 `not_applicable` 分别作为 coverage cell，`unknown_count` 与 `excluded_count` 固定为零。

每个期间的 `yes` 与 `no` 各自执行 `N >= 10`、至少三位不同 contributor 和 `2 * M <= N`。只有两类都通过保护时才返回 numerator、denominator 和
half-up basis points；任一类不安全时，ratio 为 `suppressed`，所有 ratio 数值为 `null`。unanswered、refused 和 not_applicable 各自执行同样的三项保护，
隐藏值为 `null`，不返回可从 ratio、coverage 或总数相减恢复的 contact-target-link 总量。两个期间独立保护，不返回趋势或差值。

未配置或停用时，executor 在读取 contact-target link 前返回 `not_enabled`，不返回 report、ratio 或 coverage。`not_enabled` 不表示零、空样本、样本不足或授权错误。
已启用但不满足保护时返回 `suppressed`，不把隐藏值解释为零。候选输出只含固定定义、项目、期间、状态和已经保护的数值，不含 contact、target、contributor、
membership、capability provenance、地点、原始回答、隐藏前值或 PII。6BP 是 PostgreSQL DB-only 合同，不增加 snapshot、release lineage、authorized read、
runtime、HTTP、Backend、Flutter、Drift、UI、目录、导出、缓存、离线、同步、删除、retention、warehouse 或真人平台证据；它不修改个人 0048／0049 合同。

#### Slice 6BQ：固定组织项目后续联系同意占比 snapshot release lineage

6BQ 只把 6BP 的 completed protected candidate 固定为不可变 snapshot。它使用独立 closed release-writer role、release attempt、共享 request UUID ledger 中的独立 family claim、report-scoped RLS 和
`management-follow-up-consent-ratio-report:<report_id>` lineage。它不复用渠道、current-city、interest 或 original-region provenance。

发布入口只接受 request UUID、可信内部 actor、显式 project 和固定 report identity。数据库按固定锁顺序解析并重新验证组织／项目 membership、项目状态、
`release_management_reports` capability、项目报告时区 revision 和 6BO 当前 opt-in；数据库派生 cutoff，并从 `change_feed` 取得 source watermark。调用方不能提交候选 JSON、period、ratio、coverage、时区、cutoff、watermark、opt-in 或授权 provenance。

首个 completed candidate 建立唯一 `approved_baseline`。后续成功发布必须推进 cutoff，保持报告／指标定义、统计单位、dimension、period boundary、privacy policy、query fingerprint、source scope 和时区 revision，并链接当前 predecessor。相同 request 与 canonical context 精确幂等。

validator 固定 6BP 的两个期间和 exact-key protected document。每个共享期间比较一个 ratio 和三个 coverage cell；`displayed` 只保存安全整数，`suppressed` 只保存 JSON `null`。`not_enabled` 不生成 snapshot，只能产生不含候选内容的最小 blocked attempt。same／earlier cutoff、无共享期间、共享显示值或 privacy status 变化、定义／期间／时区／source scope 漂移和 watermark 回退也必须 value-free 地失败关闭。snapshot、attempt 和 request claim 追加不可变。

6BQ 是 PostgreSQL DB-only 发布合同。它不增加 authorized read、runtime bridge、HTTP、Backend、Flutter、Drift、UI、目录、导出、缓存、离线、同步、replacement、删除、retention、warehouse、调度、生产身份或真人平台证据。

#### Slice 6BR：授权读取组织项目后续联系同意占比私有快照

6BR 只在 private PostgreSQL 中读取一份显式指定的 6BQ 后续联系同意占比快照。调用方只提交可信内部用户、project UUID 和 snapshot UUID；数据库在授权锁内重新确认 active user、组织／项目 membership、active project 和 `view_anonymous_analytics`，不能用发布能力或数据库角色代替查看授权。

读取只接受 0075 `follow_up_consent_ratio_management_report_snapshot_release` claim family 的 approved／approved_baseline attempt。
claim、attempt 和 snapshot 的 actor、project、固定 report／version、query fingerprint 和 release lineage 必须完全对齐。
时区 revision、cutoff、previous／compared pointer 和 source change watermark 也必须对齐。
返回正文前再次运行 6BQ strict protected-document validator；读取不重算报告、不恢复隐藏值、不修改 snapshot，也不自动选择 latest。

`completed` 返回既有 protected report，所有 suppressed ratio／coverage 继续是 JSON `null`。unknown 或 cross-project UUID 统一返回 metadata-only `not_found`；同项目的 foreign family、legacy、blocked、缺失或漂移 provenance 返回 metadata-only `untrusted_provenance`。每次已授权调用追加独立、不可变、value-free access audit；未授权、撤权、过期、release-only、无有效项目成员或 inactive project 调用失败关闭且不写审计。

6BR 是 PostgreSQL DB-only 读取合同。它不增加 runtime identity bridge、HTTP、Backend、目录、Flutter、Drift、UI、导出、缓存、离线、同步、replacement、删除、retention、warehouse、生产身份或真人平台证据。

#### Slice 6BS：通过 exact identity bridge 读取后续联系同意占比快照

6BS 在 6BR private reader 之上增加一个窄 `app_data` bridge。调用方只提交 Backend 已验证的 exact external `issuer + subject`、显式 project UUID 和 snapshot UUID。bridge 只映射既有 active identity；长度检查不能改变 identity，函数不 trim、bootstrap、创建账号、读取 `SessionContext`，也不接受内部用户、capability、时区、截止点、筛选或 SQL。

bridge 使用 `SECURITY DEFINER`、`VOLATILE` 和固定 `search_path = pg_catalog`，owner 与 0076 private reader 一致。它只调用 0076 reader；授权、0075 provenance、6BQ validator、撤权锁和 value-free audit 继续由 6BR 负责。runtime 只有 bridge `EXECUTE`，不能使用 `app_private` 或读取用户、identity、snapshot、attempt、claim 和 audit 表。

Backend adapter 只执行一次固定四参数 SQL。strict parser 只接受 6BR 固定 envelope 和 `contact_target_follow_up_consent_ratio_two_periods@1` protected report，验证 exact keys、project／snapshot 绑定、相邻完整期间、两个 period result、ratio、三项 coverage、连续顺序、安全整数和 `suppressed = null`。额外字段、其他报告 family、PII、contact、target、contributor、source 和隐藏前值失败关闭。只有 SQLSTATE `42501` 映射为 typed `forbidden`。

6BS 当时不增加 HTTP、Bearer／JWT 验证、目录、Flutter、Drift、导出、缓存、离线、同步、replacement、删除、retention、warehouse、生产身份或真人平台证据。HTTP 详情由后续 6BT 单独定义，不改变 6BS 的 runtime／数据库边界。0076 已覆盖 private read／revoke 并发，本 Slice 不增加重复的并发脚本。

#### Slice 6BT：通过 HTTP 读取后续联系同意占比快照

6BT 将 6BS 的专用 snapshot store 接到一个固定的只读详情入口：

```text
GET /v1/projects/:projectId/management-follow-up-consent-ratio-report-snapshots/:snapshotId
```

在固定 path 命中后，handler 必须先验证 Bearer identity，再检查 project／snapshot UUID、query、GET body 和 6BS 专用 store。缺少或无效 token 时，
即使 UUID、query、body 或 store 不合法，也先返回 `401 unauthenticated`。认证通过后，只把 verified `issuer + subject`、显式 project UUID 和
snapshot UUID 传给 6BS store；不调用 `SessionContext`、generic reader、其他 report-family store、`app_private` 或客户端 SQL。

GET 不接受 query 参数或 body；非零 `Content-Length`、`Transfer-Encoding` 等 body 声明也必须失败关闭。handler 等待 store Promise 完成后才写响应，
不提前释放数据库已经追加的 value-free audit。

成功 HTTP wire 固定为三个字段：`access_event_id`、`snapshot_id` 和 `report`。`report` 逐字保留 6BR／6BS 已保护的 consent-ratio report，HTTP 层不重算
ratio、不恢复 `suppressed` 值，也不改写 6BQ snapshot。

| 结果 | HTTP 合同 |
| --- | --- |
| token 缺失或验证失败 | `401 unauthenticated` |
| UUID、query 或 GET body 无效 | `400 invalid_management_follow_up_consent_ratio_report_snapshot_request` |
| 6BS authorization forbidden | `403 management_follow_up_consent_ratio_report_snapshot_forbidden` |
| snapshot 不存在或跨 project | `404 management_follow_up_consent_ratio_report_snapshot_not_found` |
| 6BQ provenance 不可信 | `409 management_follow_up_consent_ratio_report_snapshot_untrusted` |
| verifier、adapter、数据库或未知 SQLSTATE 异常 | `503 management_follow_up_consent_ratio_report_snapshot_unavailable` |

`404`／`409` 可以带 6BS store 返回的 value-free `access_event_id`，但任何错误都不得包含报告格、授权关系、external subject、数据库消息、SQL、栈或 PII。
所有成功和错误响应使用 `Content-Type: application/json; charset=utf-8` 与 `Cache-Control: no-store`。

6BT 只增加 Backend handler、固定 route、专用 production composition、real HTTP route tests 和 composition tests；不增加 PostgreSQL migration、reader、
directory、latest／current 选择、分页、筛选、Flutter、Drift、导出、缓存、离线、同步、replacement、删除、retention、warehouse、生产身份提供方或真人平台证据。
synthetic handler、route 和 composition 测试只证明 Backend HTTP transport contract，不证明已部署端点、production identity、真实账号或客户端消费。

#### Slice 6BU：列出后续联系同意占比快照目录

6BU 只在 private PostgreSQL 中为一个显式 project 列出后续联系同意占比 snapshot。canonical 函数名是
`app_private.list_authorized_management_follow_up_consent_snapshots_v1(uuid, uuid)`。名称保持在 PostgreSQL 63 字节标识符限制内，避免长名称被截断。
函数每次调用都重新确认 active user、组织／项目 membership、active project 和 `view_anonymous_analytics`，并沿既有 authorization／revoke lock order。

目录只接受 0075 consent-ratio family 的 `approved_baseline`／`approved` exact provenance。project、report／version、query fingerprint、privacy、source scope、
报告时区 revision、期间、release lineage、cutoff、previous pointer 或 source watermark 不一致的 provenance 不进入目录；unknown、cross-project、cross-family、
legacy、blocked、missing 和 drifted provenance 失败关闭。

成功 envelope 的 exact root keys 是 `access_contract_id`、`access_event_id`、`project_id` 和 `snapshots`。`snapshots` 最多 20 项，每项 exact metadata keys 是
`snapshot_id`、`report_id`、`report_version`、`reporting_time_zone`、`data_cutoff_utc` 和 `released_at_utc`。固定排序为
`data_cutoff_utc DESC`、`released_at_utc DESC`、`snapshot_id DESC`。第一项只是固定排序的第一项，不表示 current、latest 或未被取代；合同不提供 latest、current、
分页或筛选语义。已授权 project 没有合格 snapshot 时返回空数组，并写入数量为 0 的成功 audit。

目录 audit 使用专用、追加式、不可变、value-free 合同，只记录授权和访问 metadata，不记录 snapshot ID、report、period、ratio、coverage、source、contributor、
target、contact 或 PII。授权撤回、过期、无成员、inactive project、unknown ID、跨 project 和权限不足都失败关闭，且不写成功 audit。`PUBLIC`、runtime、普通
app role、其他 report reader／writer 不能执行 private function 或读取 audit。

6BU 是 SQL-only。它不修改前序 6BS／6BT 已定义的 `app_data` identity bridge、runtime、Backend adapter 和 HTTP route，也不增加 Flutter、Drift、导出、缓存、离线或同步。
structural check、rollback fixture、directory／revoke concurrency、checksum 和 dump／restore 只提供 synthetic PostgreSQL 证据，不能替代
production identity、部署服务或 Android、iOS、macOS、Windows、Linux、Web 真人平台验收。

#### Slice 6BV：通过 exact identity bridge 读取后续联系同意占比快照目录

6BV 在 6BU 的 private directory 之上增加 0079 `app_data` bridge。Backend 先验证 external identity，再把 exact `issuer + subject` 和显式 project UUID
交给 bridge。bridge 只映射已存在且 active 的 identity，不 trim、不 bootstrap、不创建 identity，也不接受内部用户、capability、筛选或 SQL。

0079 只调用 0078 的 `app_private.list_authorized_management_follow_up_consent_snapshots_v1(uuid, uuid)`。它使用 `SECURITY DEFINER`、`VOLATILE` 和固定
`search_path = pg_catalog`，owner 与 0078 private function 对齐。`tongxingzhe_runtime` 只有 bridge `EXECUTE`，不能使用 `app_private` schema，也不能直接读取
identity、snapshot、attempt、claim、directory 或 audit 表。0078 继续负责 active user、membership、project、`view_anonymous_analytics`、provenance、撤权锁和
value-free audit。

Backend 为该目录使用独立 store 和 strict parser。store 只执行一次固定参数化 SQL。parser 只接受 0078 的四项 root envelope 和六项 metadata item，检查
exact keys、project 绑定、UUID、UTC 时间、最多 20 项、无重复和 `data_cutoff_utc`／`released_at_utc`／`snapshot_id` 固定降序。它拒绝额外字段、错误
contract、非 consent-ratio report、无效 UUID 或时间以及错误排序。只有 SQLSTATE `42501` 映射为 typed `forbidden`；其他数据库或 parser 错误保持
unavailable。

6BV 不增加 HTTP route、认证顺序、wire error mapping、Flutter、Drift、UI、缓存、离线、导出、分页、筛选、current／latest 选择或生产身份／真人平台验收。
0079 的 structural check、rollback fixture、Backend unit／integration、checksum 和 dump／restore 只证明 synthetic bridge、adapter、parser 和 ACL 合同，
不证明 HTTP、部署服务或真实平台运行时。

#### Slice 6BW：通过固定 HTTP GET 列出后续联系同意占比快照目录

6BW 在 6BV 的 runtime bridge 和 Backend directory store 之上增加固定的只读 collection route：

```text
GET /v1/projects/:projectId/management-follow-up-consent-ratio-report-snapshots
```

固定 path 命中后，handler 必须先验证 Bearer identity，再检查 project UUID、query、GET body 和 dedicated directory store。GET 不接受 query 或 body；非零
`Content-Length`、`Transfer-Encoding` 等 body 声明也必须失败关闭。认证失败始终先返回 `401 unauthenticated`，不会使用 malformed path parameter、query、body
或缺失 store 探测资源状态。认证通过后，handler 只把 verified identity 和显式 project UUID 交给 6BV 专用 store，并等待 store Promise 完成后写响应。

成功 HTTP `200` 的 root keys 固定为 `access_event_id`、`project_id` 和 `snapshots`。每项只含 `snapshot_id`、`report_id`、`report_version`、
`reporting_time_zone`、`data_cutoff_utc` 和 `released_at_utc` 六个 metadata keys。空目录仍返回 `200` 和空数组，第一项只是服务端固定排序的第一项，
不表示 current、latest 或未被取代。

HTTP 错误固定为：

| 状态 | code |
| --- | --- |
| token 缺失或验证失败 | `401 unauthenticated` |
| project UUID、query 或 GET body 无效 | `400 invalid_management_follow_up_consent_ratio_snapshot_directory_request` |
| 6BV directory authorization forbidden | `403 management_follow_up_consent_ratio_snapshot_directory_forbidden` |
| verifier、store、parser、数据库或未知错误 | `503 management_follow_up_consent_ratio_snapshot_directory_unavailable` |

目录 collection route 不把业务结果映射为详情读取的 `404` 或 `409`。被过滤、未知或不可信的单份 snapshot 不在集合 wire 中产生详情读取错误；其他 method 或未匹配
path 仍可由通用 server 返回 `404`。所有响应使用
`Content-Type: application/json; charset=utf-8` 和 `Cache-Control: no-store`。HTTP 层不返回 protected report、period、ratio、coverage、source、
contributor、target、contact、external subject、数据库消息、SQL、栈或 PII。

6BW 只增加 Backend handler、固定 route、production composition 和 synthetic HTTP unit／route／composition tests。它不增加 PostgreSQL migration、check、fixture、
integration、并发、runtime bridge、Flutter、Drift、UI、缓存、离线、同步、导出、分页、筛选、自动 latest／current 选择或部署／真人平台验收。
测试只证明 HTTP transport contract、认证顺序、请求形状拒绝、dedicated store、Promise gate、状态映射、wire 和 no-store；不证明 production identity、
部署端点、真实账号或 Android、iOS、macOS、Windows、Linux、Web 真人平台运行时。

#### Slice 6BX：通过 Flutter typed gateway 读取后续联系同意占比快照

6BX 为 6BW collection 和 6BT detail 建立独立的 Flutter typed gateway。它把数据库四字段 directory envelope 与 HTTP／Dart 三字段 root 分开，
不把 `access_contract_id` 带入客户端类型。gateway 提供目录读取、用户明确选择的单份快照读取和 `close`；它不自动选择第一项，不推断
current、latest 或 replacement 状态。

目录请求固定为 6BW 的 collection path，详情请求固定为 6BT 的 detail path。两个请求都只使用 GET、显式 project UUID 和已选 snapshot UUID，
不发送 query 或 body。gateway 从 `IdentitySession` 取得 Bearer token；第一次收到 `401` 时强制刷新并只重试一次。它要求成功响应为 JSON 并带
`Cache-Control: no-store`，把 identity、HTTP、timeout、network、非成功状态和 parser 错误映射为稳定 typed failure。

固定 HTTP 状态映射为：`400 → invalidRequest`、`401 → unauthorized`、`403 → forbidden`、`404 → notFound`、`409 → untrusted`、`503 → serviceUnavailable`。
其他非成功状态进入 `serverRejected`；身份获取、timeout、网络、响应头、JSON、strict parser 和已关闭 gateway 分别保持稳定失败分类。失败结果不携带
响应正文、数据库消息、授权详情或 PII。

目录 parser 只接受三项 root、六项 metadata、最多 20 项、空数组、无重复和服务端固定降序。详情 parser 只接受三项 root，并严格解析
`contact_target_follow_up_consent_ratio_two_periods@1` 的两个完整期间、ratio、coverage 顺序、受保护的 `suppressed = null` 和安全整数。
它核对 project／snapshot／summary 绑定、比例算术、期间边界和固定 key 集合；额外字段、PII 形状、错误绑定、错误顺序、非安全整数和隐藏值恢复均失败关闭。

结果只保存在内存，并通过不可修改集合暴露。`close` 释放 gateway 持有的 HTTP client。6BX 只增加 Dart 类型、HTTP adapter 和 synthetic Flutter tests，
不增加 Backend、PostgreSQL、runtime、UI、ViewModel、composition、Drift、缓存、离线、同步、导出、分页、筛选、生产身份或六平台真人平台验收。
测试只证明 Flutter transport、strict parser 和内存边界，不证明 6BW／6BT 的 Backend authorization、数据库 provenance、部署端点或真实平台运行时。

#### Slice 6BY：把后续联系同意占比 typed gateway 接入 AppDependencies 生命周期

6BY 在 `AppDependencies` composition root 增加可选的
`followUpConsentRatioReportGatewayBuilder`。生产配置使用现有 HTTP gateway factory；缺少 builder 时使用
`DeferredFollowUpConsentRatioReportGateway`。deferred 实现返回 `notConfigured`，不访问网络。

启动流程打开一个 `IdentitySession` 后，只把这个实例传给 builder。`AppStartupReady.followUpConsentRatioReportGateway` 暴露 builder 返回的同一个
gateway。个人同意占比 gateway、其他管理报告 gateway 和这个 gateway 仍是独立资源。

如果 gateway 已建立而后续启动阶段失败，启动清理关闭它一次。`TongxingzheApp` 移除时关闭 ready gateway 一次；重复关闭必须安全。
本切片不把 gateway 传给 `_ReadyApp`、`ProductionHomeShell`、管理报告 browser、ViewModel、widget、导航或 UI。后续 UI 切片再定义消费边界。

6BY 只处理 composition、同一 identity 传递、deferred fallback 和资源所有权，不改变 gateway parser、HTTP、Backend、PostgreSQL、runtime、Drift、
缓存、离线、同步、导出或生产身份合同。fake identity、fake gateway 和 widget lifecycle 测试只证明这些本地边界，不证明网络解析、Backend 授权、
数据库行为、UI 消费或 Android、iOS、macOS、Windows、Linux、Web 真人平台运行时。

#### Slice 6BZ：新增后续联系同意占比管理报告独立面板

6BZ 在 6BY 已装配的 `FollowUpConsentRatioReportGateway` 上增加独立的
`FollowUpConsentRatioReportPanel` 与 `FollowUpConsentRatioReportPanelViewModel`。面板接收 `AppStrings`、typed gateway 和可空的已授权
`projectId`。项目为空时显示 inactive；项目非空时只为该项目请求一次目录并先显示 loading。目录成功后显示服务端顺序的 snapshot metadata，保持空目录状态，
不自动选择第一项、不请求详情，也不选择 current、latest 或 replacement。

用户明确选择当前目录中的一个 summary 后，面板只为该 summary 请求详情。详情显示固定 report／metric identity、project、source scope、privacy policy、报告时区、
data cutoff、两个相邻完整期间、服务端 ratio 和 unanswered／refused／not_applicable coverage。面板按 typed 值显示；percentage basis points 只做本地文字格式化，
客户端不计算 ratio、总数、趋势、百分点差、互补值，不排序或填补值。`displayed` ratio 保留 yes／no count、numerator、denominator 和 basis points；`suppressed` ratio
只显示本地化 hidden 状态，不显示这些数值、零或推断值。每个 coverage cell 独立保留 `displayed` 或 `suppressed`，隐藏 cell 只显示 hidden 状态。

面板支持 inactive、loading directory、directory、loading detail 和可恢复 failure。项目切换、返回目录、retry 和 dispose 都使旧 generation 失效，迟到响应不能改写当前
状态。面板提供本地化的 panel、state、period、ratio、coverage 和 privacy 文本，并保持目录、详情、返回和 retry 的键盘 traversal、Escape、focus return、heading、label
与 live region。`320×568` 和 `200%` 字号下所有状态都必须可读且不溢出。failure 只显示稳定的本地化消息和 retry，不显示 response body、数据库消息、授权详情、内部 ID 或 PII。

6BZ 只交付独立 panel、ViewModel、localized strings 和 focused Flutter tests。它不增加 `ManagementReportBrowser` 第五个 report-family choice，不修改 `_ReadyApp`、
`ProductionHomeShell`、`AppDependencies`、导航或 gateway passing route，也不改变 typed gateway、HTTP、Backend、PostgreSQL、runtime、identity、authorization、Drift、缓存、
离线、同步、导出、搜索、分页、latest／current 选择或报告生成合同。它沿用现有 panel／ViewModel 模式，不需要新增 ADR。

本切片的 fake gateway tests 证明 panel 状态转换、exact summary、typed rendering、suppression、generation 隔离、focus／semantics 和响应式布局。它们不证明 gateway
parser、HTTP transport、Backend authorization、PostgreSQL、部署端点、production identity、持久化、offline 或 Android、iOS、macOS、Windows、Linux、Web 真人平台运行时。

#### Slice 6CA：把后续联系同意占比接入管理报告浏览器

6CA 在 `ManagementReportBrowser` 中增加第五个、互斥的后续联系同意占比 report family。渠道 family 仍默认选中；默认状态和其他
family 不调用 `FollowUpConsentRatioReportGateway`。只有用户明确选择第五个 family 后，浏览器才创建并显示 6BZ panel，并把当前已重新授权的
`ManagementAnalysisContext.projectId` 传给它。它不回退到个人项目、旧项目或 gateway 内置项目，也不自动打开目录首项、详情、current、latest 或 replacement。

`FollowUpConsentRatioReportGateway` 沿 `AppStartupReady → _ReadyApp → ProductionHomeShell → ManagementReportBrowser` 原样传递。
浏览器和 panel 只借用 6BY 已创建的同一实例；gateway ownership 和 close 仍属于 6BY 的 composition root。第五个 family 使用本地化的中英文标签，
并与 channel、current-city、interest、original-region 保持单一互斥选择。

项目或 family 切换会使 panel 的当前 generation 失效。旧项目的 directory 或 detail 响应不能写回新项目，也不能在离开第五个 family 后重新显示 panel。
既有 report family 的行为保持不变。6CA 只增加浏览器选择、panel 接线和对应测试，不改变 6BZ panel、typed gateway、HTTP、Backend、PostgreSQL、runtime、
identity、authorization、Drift、缓存、离线、同步、导出或导航合同，也不改变 `AppDependencies` 的 gateway 构造、ownership 或 close 逻辑。

本切片的 browser、app 和 composition tests 使用 fake gateway，证明默认不请求、明确选择、当前管理项目传递、键盘／触摸路径、family／project 切换隔离、同一实例传递、
既有 family 不回归以及 `320×568` 和 `200%` 字号布局。它们不证明 gateway parser、Backend authorization、PostgreSQL、部署端点、production identity、缓存、离线、
导出或 Android、iOS、macOS、Windows、Linux、Web 真人平台运行时。该切片沿用现有 browser 和 composition 模式，不需要新增 ADR。

#### Slice 6CB：登记 current-city 快照更正版取代

6CB 只登记两份已经通过 0057 的 current-city approved snapshot 之间的直接 replacement。它不生成 snapshot，也不修改 0057 发布函数。
两份快照必须属于同一 project、report／version、query fingerprint、privacy policy 和 source scope。报告时区 revision、期间和 release lineage 也必须相同。
它们还必须保持相同的 target tree version、content fingerprint 和 selection evidence。新快照的 `data_cutoff_utc` 与发布时间必须更晚，source change sequence 不得回退。

replacement 在管理报告共享的 value-free request UUID ledger 中使用独立 current-city family claim，并与 release 共用 request lock。登记复用既有关闭的 lifecycle writer role，但该 role 只能通过 current-city 专用 provenance seam 核对 0057 approved attempt，不能直接读取 attempt ledger。登记原因只允许 `late_accepted_data`、`contact_revision` 和 `contact_void`。

关系和最小 audit 追加不可变；每份旧快照最多一个直接 replacement，每份新快照最多一个 predecessor。请求、lineage 和授权锁取得后必须再次确认 `release_management_reports`、membership、项目状态与 provenance。精确重试幂等；载荷漂移、跨项目／family、target context 漂移、same／earlier cutoff、倒序、自链接、分叉、循环和 stale head 均失败关闭。

生命周期查询只返回 snapshot ID、`active`／`superseded` 和直接 replacement ID，不返回报告格、区域来源、贡献者、接触、坐标或 PII。6CB 不改变目录排序、既有读取、HTTP、导出或 Flutter，也不提供分析定义／跨版本更正、interest／follow-up-consent replacement、删除、retention、warehouse 或真人平台证据。

#### Slice 6CD：登记 interest 快照更正版取代

6CD 只登记两份已经通过 0062 的 interest approved snapshot 之间的直接 replacement。旧、新快照必须属于同一 project、report／version、query fingerprint、privacy policy、source scope、报告时区 revision、期间和 release lineage。新快照的 `data_cutoff_utc` 与发布时间必须更晚，source change sequence 不得回退。

replacement 使用管理报告共享的 value-free request UUID ledger 和独立 interest family claim。release 与 replacement 共用 request lock。关闭的 lifecycle writer 只能通过 interest 专用 provenance seam 核对 0062 approved attempt，不能直接读取 attempt ledger。原因只允许 `late_accepted_data`、`contact_revision` 和 `contact_void`。

关系和最小 audit 追加不可变。每份旧快照最多一个直接 replacement，每份新快照最多一个 predecessor。请求、lineage 和授权锁取得后必须再次确认 `release_management_reports`、membership、项目状态与 provenance。精确重试幂等；载荷漂移、跨项目／family、same／earlier cutoff、倒序、自链接、分叉、循环和 stale head 均失败关闭。

生命周期只返回 snapshot ID、`active`／`superseded` 和直接 replacement ID。6CD 不返回 interest cells、计数、贡献者、接触或 PII，不生成 snapshot，也不改变目录、读取、runtime、HTTP、Flutter 或导出。分析定义／跨版本更正、follow-up-consent replacement、删除和 retention 不属于本切片。

#### Slice 6CE：登记后续联系同意占比快照更正版取代

6CE 只登记两份已经通过 0075 的
`contact_target_follow_up_consent_ratio_two_periods@1` approved snapshot（`approved_baseline` 或 `approved`）之间的直接 replacement。它不生成或修改 snapshot，也不改变 0074 candidate 或 0075 release。旧、新快照必须属于同一 project、report／version、query fingerprint、privacy policy、source scope、报告时区 revision、期间和 release lineage；新快照的 `data_cutoff_utc` 与发布时间必须更晚，source change sequence 不得回退。

replacement 使用管理报告共享的 value-free request UUID ledger 和独立 consent-ratio replacement family。它只通过 0075 专用 provenance seam 核对已存在的 approved attempt，不能直接读取 attempt ledger，也不读取当前 6BO opt-in。

停用 opt-in 不会阻止既有 approved snapshot 的合格更正登记。数据库仍须在锁后重新确认 `release_management_reports`、membership、active project、0075 provenance 和 protected-document validator。

replacement lineage lock 与 release lineage lock 分开。不同 request UUID 的普通 release／replacement 不互相串行，只有同一 UUID 的共享 request claim 互斥。原因只允许 `late_accepted_data`、`contact_revision` 和 `contact_void`。关系和最小 audit 追加不可变；每份旧快照最多一个直接 successor，每份新快照最多一个 predecessor。载荷漂移、跨项目／family、same／earlier cutoff、自链接、分叉、循环和 stale head 失败关闭。

生命周期只返回 snapshot ID、`active`／`superseded` 和直接 replacement ID，不返回 ratio、coverage、隐藏前值、来源、贡献者、接触或 PII。6CE 不改变授权读取、runtime、Backend、HTTP、Flutter、目录、导出或缓存。

它不处理分析定义／跨版本更正、删除、retention、warehouse 或 production identity。只有 0083 migration、structural check、rollback fixture、并发、checksum 和 dump／restore 在 synthetic PostgreSQL 中通过后，才能报告该 DB-only 合同成立。

#### Slice 6CF Spec：固定分析定义变更与跨版本报告快照更正合同

6CF 只固定后续 report-family 实现必须遵守的共同政策。跨版本更正只能连接同一 project、report family 和 stable metric 的两份既有 approved snapshot；两端的 report version、metric version 或 definition fingerprint 至少一项不同，全部相同时仍走该 family 的同版本合同。6CF 不生成、修改或重新发布 snapshot，也不改变任一版本内部的 replacement 图。

旧、新端必须引用由 `manage_analysis_definitions` 成员确认、当前有效且方向明确的直接兼容决定。决定固定 project、report family、stable metric、两端 definition ID、report／metric version 和 definition fingerprint。
它还审计单位、分子／分母、维度、排除项、期间、时区、privacy、source scope、两端 query、validator 和问卷语义。登记时，决定的 project／family／metric／方向／definition tuple 必须与两端 immutable trusted provenance 精确相等。
期间、时区、privacy 和 source scope 也必须相同；缺失、未知、漂移、撤销或反向决定失败关闭。不得从版本顺序、目录顺序或传递关系推断兼容。

跨版本登记另由当前具备 `release_management_reports` 的成员执行；若组织启用第二人批准则沿用定义管理流程，不新增强制审批。确认、撤销和登记统一按 request claim、project／family／metric definition pair、cross-version lineage（仅登记）和既有 authorization／revoke 顺序取得锁。各路径在锁后重核 active identity、membership、active project、grant validity 和对应 capability；登记还重核 direct compatibility 和两端 provenance。

原因只允许 `analysis_definition_change`；同版本的三个原因不能伪装跨版本更正。每份旧 snapshot 最多一个 direct successor，每份新 snapshot 最多一个 predecessor。
cross-version lineage lock 与 release／同版本 replacement lineage lock 分离；不同 request UUID 的普通操作不串行，只有同 UUID claim 互斥。相同 UUID 与 canonical payload 精确幂等。
payload drift、未知 version／fingerprint 和 shape／validator 漂移以 value-free reason 失败关闭。自链接、环、分叉和 stale head 也失败关闭。

兼容决定撤销后，edge 保留为不可变历史，但当前跨版本投影只将它标为 `compatibility_revoked`；两端各自按本版本 replacement 图计算 version-scoped lifecycle。目录、读取、导出和缓存不自动选择 latest、current 或 successor，也不把跨版本 edge 当作趋势合并授权。

兼容决定、claim、edge、结果和最小 audit 必须追加不可变且 PII-free。组织删除恢复期禁止新兼容决定、撤销和登记；期满清除 compatibility history 和 edge，并继续遵守既有组织生命周期。6CF 不选择首个 report family，不增加 migration、SQL、fixture、concurrency、runtime、Backend、HTTP、Flutter、读取、目录、导出、删除入口或 Apple 平台证据。后续实现必须另建 review-sized Issue。

#### Slice 6CC：读取项目范围的去身份化地点异常

6CC 在 private PostgreSQL 中提供独立的去身份化地点异常目录与详情。候选只来自 active contact 的当前 accepted revision；来源必须精确为
`pending_resolution + pending_coordinates` 或 `unknown + legacy_incomplete`，且 revision kind 为 `submitted` 或 `corrected`。resolved、not-applicable、draft、
attempt、voided、旧 revision 和跨项目记录均不进入结果。

读取使用独立 `view_deidentified_anomalies` capability，每次调用在既有 authorization／revoke 锁顺序内重新确认 active user、组织／项目 membership 和 active project。
组织 owner、项目管理员、`view_anonymous_analytics`、区域维护角色和其他 capability 不自动获得访问权。私有追加式映射只把合格 provenance 绑定到随机 opaque
`anomaly_id`，不把 contact、revision、source 或 project identity 暴露给 caller。

目录最多返回 20 项，按 `occurred_at_utc` 和 opaque ID 降序；只含 reason、open status、发生时间、location／evidence kind 和是否有可用坐标，不返回坐标。
详情只读取用户明确提交的 anomaly ID：pending 异常返回最小 latitude、longitude 和可空 accuracy，legacy 异常的 coordinates 为 `null`。unknown、cross-project
和 stale ID 都返回相同的 value-free `not_found`。目录和详情只追加包含 access event、授权 lineage、project、operation、result、数量与数据库时间的不可变 audit；
audit 不保存 anomaly ID、坐标、发生时间、provenance、contact、revision、source 或 PII。

6CC 只交付 DB-only read contract，不修改 contact／provenance，不提供 correction mutation、runtime、Backend、HTTP、Flutter、地图、geocode、分页、搜索、导出、缓存、
离线、组织清除或真人平台证据。后续修正必须使用独立 capability 和 append-only revision，并单独处理 stale revision conflict。

#### 5.8.2 时间、趋势、版本与因果边界

| ID | 需求 |
| --- | --- |
| `ANALYTICS-001` | 管理日／周／月使用项目固定报告 IANA 时区和实际发生时间；不使用查看者设备或录入时间。 |
| `ANALYTICS-002` | 按小时分析默认使用接触当地时间；可切换项目报告时区，但两种口径不混入同一数列。 |
| `ANALYTICS-003` | 已启用且产生数值合同的比例同时显示分子、分母、百分比、未知、拒答、不适用、未回答与排除数；`not_enabled` 不伪造这些字段。 |
| `ANALYTICS-004` | 趋势默认显示两期原始数和百分点差；只在单位、时长、时区、版本一致且两期通过隐私保护时比较。 |
| `ANALYTICS-005` | 普通数据只能描述数量、分布、差异与关联；不得自动使用“导致”、“提升了”或“最佳策略”等因果语言。 |
| `ANALYTICS-006` | 核心报表默认不展示置信区间、`p-value` 或显著性；推断性分析必须先定义总体、抽样、重复观察和数学模型。 |
| `ANALYTICS-007` | 每个正式指标在指标目录中保存稳定 ID、版本、单位、分子／分母、排除项、时间口径和隐私规则。 |
| `ANALYTICS-008` | 平台核心指标随代码发布；项目只能使用受验证配置器组合问卷数量、分布和比例，不执行任意 SQL。 |
| `ANALYTICS-009` | 问卷版本只在已明确审计为语义兼容时合并；兼容判断可撤销，已生成报告保留原定义。 |
| `ANALYTICS-010` | 个人分析在本地事实写入后立即更新并标明同步状态；管理分析只统计后端已接受数据，目标在五分钟内更新。 |
| `ANALYTICS-011` | 未来 warehouse 第一阶段允许最多二十四小时延迟；图表、缓存和报告显示数据截止时间和新鲜度层级。 |
| `ANALYTICS-012` | 动态分析随补录、修订和作废重算；正式导出是固定截止、指标、问卷兼容、区域、时区和计算版本的报告快照。 |
| `ANALYTICS-013` | 同版本数据更正使用既有 report-family replacement 合同；任何跨 definition 或 report version 的关系都必须遵守 6CF 的双授权、直接兼容与撤销投影。不静默覆盖原报告，也不用报告绕过删除规则。 |
| `ANALYTICS-014` | “后续联系同意占比”由项目选择是否启用，不是平台必显核心指标，也不得作为个人目标、排名或考核；管理展示继续经过匿名保护。 |
| `ANALYTICS-015` | 阶段变更三个指标固定 ID／version、事件或对象×项目统计单位、UTC `changed_at` 半开期间、`upward`／`downward` 顺序、actor scope 和排除项；个人事件数与去重关系数必须同时可复算。 |
| `ANALYTICS-016` | 个人阶段变更汇总只通过固定 GET 读取；认证优先、当前项目由数据库解析并加锁，响应使用单 statement 的授权／数据截止时刻，不提供历史 as-of 或逐事件明细。 |
| `ANALYTICS-017` | 个人兴趣 `3–4` 趋势只比较两个相邻、完整结束的 UTC 七日期间；两期使用同一 Drift transaction 和本地 `dataCutoffUtc`，只有两期可计算时才显示 `current - previous` 百分点差，并保持个人观察、非因果边界。 |
| `ANALYTICS-018` | 固定管理报告详情只显示已解析的报告／指标 ID 与 version、`source_scope`、`privacy_policy`、时区、数据截止、发布时间和 16 格 `displayed`／`suppressed` 计数；稳定 ID 与 version 同时保留，`suppressed` 不解释为零，客户端不重算指标或隐私；中英文和屏幕阅读器在 320×568、200% 字号下仍可读，并明确匿名控制只降低披露风险、不构成形式化不可重识别保证。 |
| `ANALYTICS-019` | 固定匿名管理报告文件导出只返回已发布可信 v2 快照的 canonical JSON v1；报告定义、指标、来源、时区、截止点、发布时间和 16 格顺序固定，后续数据不改变同一快照的导出字节。 |
| `ANALYTICS-020` | Flutter 只把固定导出解码为内存 artifact；它严格核对响应头、原始 canonical bytes、目录摘要和受保护报告合同，不重新序列化、不持久化，也不把取得 bytes 表述为下载、保存或分享成功。 |
| `ANALYTICS-021` | Web 管理报告下载使用两阶段操作：先准备并验证内存 artifact，再由新的用户操作把原始 bytes、固定 MIME 和文件名交给浏览器；结果只表示已请求下载，delivery 重试不重复生成服务端导出事件，非 Web 平台明确 unavailable。 |
| `ANALYTICS-022` | 固定区域报告的 `history-derived cutoff context` 只由可信 `data_cutoff_utc` 和追加式 selection history 派生；它保存目标树、指纹、selection evidence 和发布时间。selection time 与 release `published_at_utc` 必须不晚于 cutoff，指纹必须精确一致；migration baseline 只能从 `recorded_at_utc` 观察下界使用，更早 cutoff 不可判定，不能回退到 `is_current` 或最新 release。 |
| `ANALYTICS-023` | `contact_sessions_by_current_city_two_periods@1` 只统计两个完整 ISO 周内、截止点前已首次提交的 current active 接触，并返回固定定义、目标树选择证据、source change watermark 和完整受保护城市网格；它不声称 current projection 是历史 `as-of`。 |
| `ANALYTICS-024` | current 城市私有 validator／pair comparison 固定 6AN 的 report、metric、dimension、view、granularity、query fingerprint、privacy、source scope、期间、watermark、target context 和完整 cells；unavailable、额外字段、错误 identity、错误 tuple、期间或网格失败关闭。发布在锁后重新验证 `release_management_reports`，由同一 release transaction 派生可信项目报告时区 revision、`data_cutoff_utc` 和 6AM target context；成功发布链接前一 snapshot，相同 request 与固定上下文精确幂等，不新增 snapshot 或 attempt。current-city 与渠道发布 UUID 互斥；trusted v2 与其委托的 v1 记录共享渠道 claim。same／earlier cutoff、无共享期间、共享值／隐私变化及定义、期间、网格、target tuple 或时区 revision 漂移返回稳定 blocked reason；区域 attempt／provenance 不得冒充渠道 v2 provenance。 |
| `ANALYTICS-025` | current 城市快照读取只接受显式 project／snapshot、重新解析的 `view_anonymous_analytics` 和通过 current-city release family claim 的 0057 approved attempt；attempt 与 snapshot 的 report、query、lineage、reporting time zone、`data_cutoff_utc`、previous pointer 和 target tuple 必须一致，并在返回前重新运行 current-city document validator。 |
| `ANALYTICS-026` | Backend runtime current 城市读取只通过 0059 narrow bridge；bridge 用 exact external identity、显式 project／snapshot 和 0058 current-city private function，不调用渠道 read、generic reader、目录、导出或任意查询；它原样返回 6AP 固定合同，completed 报告的 project 必须匹配请求。 |
| `ANALYTICS-027` | Backend HTTP 只接受固定 current-city snapshot path；认证先于 UUID、query、GET body 和 store 检查，成功只通过 6AQ adapter 返回 6AP 固定报告，响应在 adapter Promise 完成后发送。 |
| `ANALYTICS-028` | current-city 快照目录只通过 0060 独立 DB／runtime bridge 和固定 HTTP collection route 返回至多 20 项可信 current-city metadata；它重新授权、复核 0057 provenance、固定排序并保持显式 project scope，不把第一项解释为当前或最新。 |
| `ANALYTICS-029` | Flutter current-city typed gateway 将 6AS 目录仅作为有序元数据，将显式选择的 project／snapshot 传给 6AR 详情；它不把第一项解释为 current／latest，不复用 channel gateway，不在客户端聚合、重算或推断报告。 |
| `ANALYTICS-030` | Flutter current-city consumer 只在用户明确选择当前城市视图后，使用已重新授权的 `ManagementAnalysisContext` 项目读取目录；它不使用个人 workspace 项目、不自动打开第一项，切换项目或视图时清除旧状态并隔离迟到响应。 |
| `ANALYTICS-031` | `contact_sessions_by_interest_level_two_periods@1` 使用可信项目 IANA 时区、`data_cutoff_utc` 和两个相邻完整 ISO 周，按 `previous/current × interest_level 0..4` 返回 count-only 完整网格；统计单位是 Backend 已接受的有效接触场次，贡献者是可信 `app_user_id`，metric identity 固定为 `interest_distribution@1`，不返回中位数、比例或总计格。 |
| `ANALYTICS-032` | 6AW 只接受符合 6AV 完整受保护文档合同的十格文档，使用独立 request claim／release provenance 和通用不可变 snapshot storage；私有 release 在固定事务内调用 6AV executor 生成候选，validator 固定 6AV 定义、两个期间、十格顺序、count-only 状态和值。首个成功发布建立唯一 baseline，后续发布只能推进 cutoff、保持定义／period definition／boundary／网格／query fingerprint／privacy／source scope／时区 revision 一致并链接前一 snapshot；相同 request 与固定上下文精确幂等。same／earlier cutoff、无共享期间、共享期间内的兴趣格值或隐私状态变化及任一固定上下文漂移返回稳定 blocked reason；失败尝试不得保存候选报告值。 |
| `ANALYTICS-033` | 6AX 只按显式 project／snapshot ID 读取一份兴趣快照；数据库重新验证 `view_anonymous_analytics`，只接受 0062 interest release family 的 approved／approved_baseline attempt、空 reason 和完整匹配的 project／report／version／fingerprint／lineage／时区／cutoff／`source_change_sequence`／previous pointer，并在返回前再次运行 6AV 文档 validator。`completed` 才返回原始十格 protected report；unknown／cross-project 返回 `not_found`，同项目但 foreign 或不可信 provenance 返回 `untrusted_provenance`，两者都不返回正文。6AX 是 private DB-only 合同，不增加 runtime、HTTP、目录、Flutter 或导出。 |
| `ANALYTICS-034` | 6AY 只通过受控 Backend runtime bridge 调用 0063 private read。bridge 使用 exact external `issuer + subject`、显式 project／snapshot UUID 和 active identity 映射；它不 bootstrap、trim、读取 session context 或开放任意查询。Backend adapter 只执行一次固定参数化 SQL，严格解析 0063 的固定 envelope 和 6AX 十格 protected report；它不增加 HTTP、目录、导出或客户端计算。 |
| `ANALYTICS-035` | 6AZ 只通过固定 HTTP GET 调用 6AY interest snapshot store。handler 先完成 Bearer identity verification，再检查显式 project／snapshot UUID、query、GET body 和 store；认证通过后只传递 verified identity 与显式资源 ID，不使用 `SessionContext`、通用 reader、current-city reader 或客户端查询。成功响应保留 6AX protected report、`access_event_id` 和 `snapshot_id`，并等待 adapter Promise 完成。 |
| `ANALYTICS-036` | 6BA 只通过 interest 专用 DB／runtime bridge 和固定 HTTP collection route 返回至多 20 项 metadata-only snapshot；数据库重新授权并复核 6AW interest provenance 的 project、report、version、fingerprint、lineage、时区、cutoff、previous pointer 和 source watermark 对齐。结果固定排序，第一项不表示 current、latest 或未被取代。 |
| `ANALYTICS-037` | 6BB 通过独立的 Flutter `InterestReportGateway` 消费 6BA 有界目录和 6AZ 显式详情；目录 HTTP 根只含三项 wire 字段，不能暴露 DB envelope 的内部 `access_contract_id`，详情只按用户明确选择的 project／snapshot 读取固定十格 interest report。gateway 保持服务端最多 20 项及固定排序，不把第一项解释为 current／latest，不在客户端重算、聚合或推断报告。 |
| `ANALYTICS-038` | 6BC 只在用户明确选择 interest report family 后，使用当前已重新授权的 `ManagementAnalysisContext.projectId` 读取目录；默认 channel 视图不调用 interest gateway。consumer 不使用个人项目，不自动打开首项，只读取用户明确选择的当前目录 summary，不重算总计、比例、平均等级或趋势；切换项目／family、返回目录、重试和 dispose 会隔离迟到响应。 |
| `ANALYTICS-039` | 6BD 固定私有 `contact_sessions_by_original_region_two_periods@1`：`metric=contact_sessions@1`、`view_mode=original`、城市粒度、两个完整 ISO 周、项目报告时区、`data_cutoff_utc` 和一个精确来源树 tuple。每条记录只能凭保存的 original 证据进入同树的唯一城市；不读取 current target context，不猜测或做任意历史 `as-of`，混合来源树、缺失或漂移证据失败关闭。输出是来源树全部城市的稳定保护网格，不含城市名称、边界、坐标、来源、接触、revision、贡献者或 PII。 |
| `ANALYTICS-040` | 6BE 只登记已有 6J trusted-v2 渠道快照之间的直接 replacement lineage。两份快照必须同项目、同 report／version、query fingerprint、reporting time zone 和 release lineage，且新快照的 cutoff 与发布时间晚于旧快照；旧快照和新快照均保持不变，不生成新 snapshot。登记原因只允许 `late_accepted_data`、`contact_revision` 和 `contact_void`，分析定义修正和跨版本取代留给后续合同。每个旧快照最多一个直接 replacement，每个新快照最多一个 predecessor；关系可形成严格向前链，但不能自链接、循环或分叉，只有当前链头可以继续被取代。登记在锁后重新验证 `release_management_reports` 和 trusted-v2 provenance；同 request 精确幂等，载荷漂移、跨项目、跨 report family、legacy、blocked、未知来源、stale head 或倒序时间失败关闭。生命周期查询对可信快照只返回快照 ID、`active`／`superseded` 和直接 replacement ID，对未知或不可信来源返回 value-free `not_found`；不返回报告正文或敏感字段，也不改变目录、读取、HTTP、导出或 Flutter。 |
| `ANALYTICS-041` | 管理报告没有独立年龄 TTL。授权撤回只停止该成员访问，更正版取代只登记 lineage，账号删除保留组织报告并去除可反查作者身份。组织删除恢复期内只允许已有授权者读取既有报告；禁止新发布、replacement 和导出。期满后由 Slice 7 清除全部 report family 及含业务内容的依赖，只保留最小组织删除审计。清除未完成时组织保持不可访问。 |
| `ANALYTICS-042` | 6BG 为 6BD 原始区域报告增加独立 DB-only snapshot／release lineage。它复用不可变 snapshot storage，但使用独立 writer role、RLS 范围、release attempt、provenance 和 request-claim family。发布在锁后重新确认 `release_management_reports`、成员授权、可信时区 revision 和 6BD original candidate；首个 `completed` 候选建立唯一 baseline，后续只能在同一 report／version／query／privacy／source scope／期间／时区 revision 和精确 source tree tuple 下推进 cutoff、保持 source change sequence 不回退并链接当前 lineage head。授权仍有效时，相同 request 精确幂等；身份漂移、跨项目／跨 report family、来源树变化或不可用、same／earlier cutoff、无共享期间、共享 displayed／privacy 变化，以及已发布 lineage 与候选的上下文漂移失败关闭。executor 内部定义不一致必须抛出。它不增加 authorized read、runtime、HTTP、Flutter、目录、导出、replacement、删除或 retention。 |
| `ANALYTICS-043` | 6BH 只按显式 project／snapshot ID 读取一份 6BG 原始区域快照。数据库重新验证 `view_anonymous_analytics`，只接受 0068 original-region claim family 的 approved／approved_baseline attempt，以及完全匹配的 project／report／version／query／lineage／时区 revision／cutoff／previous pointer／source watermark／source tree tuple，并在返回前再次运行 6BD validator。`completed` 才返回既有 protected report；unknown／cross-project 返回 `not_found`，同项目 foreign／legacy／blocked／漂移 provenance 返回 `untrusted_provenance`，两者都不返回正文。它是 private DB-only 合同，不增加 runtime、HTTP、目录、Flutter 或导出。 |
| `ANALYTICS-044` | 6BI 通过 0070 `app_data` bridge 将 6BH private read 接到 Backend runtime。bridge 只接受 Backend 已验证的 exact external `issuer + subject`、显式 project／snapshot UUID，映射现有 active identity 后调用 0069 private reader；不 trim、bootstrap、读取 `SessionContext` 或接受内部用户、capability、时区、截止点、source tuple、筛选和 SQL。adapter 只执行一次固定 SQL，并严格解析 0069 envelope、17 个 original-region report keys、两期完整城市网格、selected source tree tuple、连续 `cell_order`、安全整数和 `suppressed = null`。runtime 只有 bridge `EXECUTE`，不获得 `app_private` 权限；不增加 HTTP、目录、导出、Flutter 或生产平台证据。 |
| `ANALYTICS-045` | 6BJ 只通过固定 HTTP GET `/v1/projects/:projectId/management-original-region-report-snapshots/:snapshotId` 调用 6BI 专用 store。handler 必须先验证 Bearer identity，再检查显式 project／snapshot UUID、query、GET body 的 `Content-Length`／`Transfer-Encoding` 和 store；认证通过后只传 verified identity 与显式资源 ID，并等待 store Promise。它不使用 `SessionContext`、generic／current-city／interest store、`app_private` 或客户端查询。 |
| `ANALYTICS-046` | 6BK 通过 original-region 专用 DB function、exact-identity runtime bridge 和固定 HTTP collection route 返回最多 20 项 metadata-only snapshot。数据库重新授权并复核 6BG provenance 的 project、report identity、query、lineage、时区 revision、cutoff、previous pointer、source watermark 和 source tree tuple。结果固定降序，第一项不表示 current、latest 或未被取代。 |
| `ANALYTICS-047` | 6BL 通过独立 Flutter `OriginalRegionReportGateway` 消费 6BK 目录和 6BJ 详情。目录只保留 HTTP 三字段根、六字段摘要、20 项上限和服务端固定排序；详情只读取调用方明确选择的同项目 summary，并严格解析固定 original-region 城市报告。gateway 不自动选择首项，不推断 current／latest，不重算、聚合或重新归类报告。 |
| `ANALYTICS-048` | 6BM 只在用户明确选择 original-region report family 后，使用当前已重新授权的 `ManagementAnalysisContext.projectId` 读取目录；默认 channel 视图不调用 original gateway。consumer 不使用个人项目，不自动打开首项，只读取用户明确选择的当前目录 summary，不排序、聚合、重新归类或计算总计、比例、差值和趋势；项目／family 切换、返回目录、重试和 dispose 会隔离迟到响应。 |
| `ANALYTICS-049` | 6BN 只登记两份已经通过 6BG 的 original-region approved snapshot 之间的直接 replacement。两份快照必须同 project、report／version、query fingerprint、privacy、source scope、报告时区 revision、期间、release lineage 和精确 source-tree tuple；新快照的 `data_cutoff_utc` 与发布时间必须更晚。关系在共享 value-free request UUID ledger 中使用独立 replacement family claim，并使用 original-region 专用 provenance；release 与 replacement 共享 request lock，同一 UUID 双向互斥。关系追加不可变，支持 value-free `active`／`superseded` 生命周期查询、精确幂等和锁后授权复核；不生成 snapshot，不复用 6BE 渠道关系。 |
| `ANALYTICS-050` | 6BO 只为组织项目保存 `follow_up_consent_ratio@1` 的当前 opt-in。配置必须独立于个人 0048 表，使用组织／项目 membership 和 `release_management_reports` capability 重新授权，并采用追加式版本、预期版本、request UUID、锁后复核和 current-switch 语义；配置时间不裁切统计期间。6BO 不实现比例候选或报告读取。 |
| `ANALYTICS-051` | 6BP 只生成组织项目 `contact_target_follow_up_consent_ratio_two_periods@1` private release-candidate。它固定 `follow_up_consent_ratio@1`、`contact_target_link`、两个相邻已结束完整 ISO 周、项目报告时区、数据库 cutoff、当前有效 contact revision 和组织项目 opt-in；`yes`／`no` 是比例二元类别，`unknown`／`refused`／`not_applicable` 作为 coverage。候选在锁后重新确认 `release_management_reports`、membership、项目状态和 6BO；两个期间独立保护，不返回趋势或差值。 |
| `ANALYTICS-052` | 6BQ 使用独立 request claim／release provenance 和通用不可变 snapshot storage 固定 6BP completed protected candidate。发布在锁内调用 6BP executor，由数据库派生时区、cutoff 和 `change_feed` watermark；首份报告建立唯一 baseline，后续只允许 cutoff 前进、固定上下文不变并链接 predecessor。相同 request 精确幂等；not-enabled、same／earlier cutoff、无共享期间、共享 ratio／coverage 显示值或隐私状态变化以及定义／时区／watermark 漂移稳定失败关闭。 |
| `ANALYTICS-053` | 6BR 只按显式 project／snapshot ID 读取一份 6BQ 后续联系同意占比快照。数据库重新验证 `view_anonymous_analytics`，只接受 0075 consent-ratio claim family 的 approved／approved_baseline attempt，以及完全匹配的 actor／project／report／version／query／lineage／时区 revision／cutoff／previous pointer／source watermark，并在返回前再次运行 6BQ validator。`completed` 才返回既有 protected report；unknown／cross-project 返回 `not_found`，同项目 foreign／legacy／blocked／漂移 provenance 返回 `untrusted_provenance`，两者都不返回正文。它是 private DB-only 合同，不增加 runtime、HTTP、目录、Flutter 或导出。 |
| `ANALYTICS-054` | 6BS 通过 0077 `app_data` bridge 将 6BR private read 接到 Backend runtime。bridge 只接受 Backend 已验证的 exact external `issuer + subject`、显式 project／snapshot UUID，映射现有 active identity 后调用 0076 private reader；不 trim、bootstrap、读取 `SessionContext` 或接受内部用户、capability、时区、截止点、筛选和 SQL。adapter 只执行一次固定 SQL，并严格解析 0076 envelope 与固定 consent-ratio protected report；runtime 只有 bridge `EXECUTE`，不获得 `app_private`、identity、snapshot、provenance 或 audit 访问权。 |
| `ANALYTICS-055` | 6BT 只通过固定 HTTP GET `/v1/projects/:projectId/management-follow-up-consent-ratio-report-snapshots/:snapshotId` 调用 6BS 专用 snapshot store。handler 在固定 path 命中后先验证 Bearer identity，再检查显式 project／snapshot UUID、query、GET body（含 `Content-Length`／`Transfer-Encoding`）和 store；认证通过后只传 verified `issuer + subject` 与显式资源 ID，并等待 store Promise。成功 wire 只有 `access_event_id`、`snapshot_id`、`report`；错误固定映射 `401`／`400`／`403`／`404`／`409`／`503`、错误脱敏和 `Cache-Control: no-store`。不使用 `SessionContext`、generic 或其他 report-family store，不增加数据库状态、目录、latest、Flutter、Drift、导出、缓存、离线、同步或真人平台证据。 |
| `ANALYTICS-056` | 6BU 只在 private PostgreSQL 中为显式 project 列出 0075 consent-ratio family 的 `approved_baseline`／`approved` snapshot。canonical 函数 `app_private.list_authorized_management_follow_up_consent_snapshots_v1(uuid, uuid)` 每次重新确认 active user、组织／项目 membership、active project 和 `view_anonymous_analytics`，并沿 authorization／revoke lock order。返回 envelope 固定为 `access_contract_id`、`access_event_id`、`project_id`、`snapshots`；列表最多 20 项，每项固定六项 metadata，按 cutoff／release time／snapshot ID 降序。第一项不表示 current、latest 或未被取代；空目录仍写成功 zero-count audit。6BU 不增加 runtime、Backend、HTTP 或客户端合同。 |
| `ANALYTICS-057` | 6BV 通过 0079 `app_data` exact-identity bridge 和独立 Backend directory store 读取 6BU 目录。bridge 只映射现有 active external `issuer + subject`，只接受显式 project UUID，并只调用 0078 private directory；runtime 只有 bridge `EXECUTE`。Backend 只执行一次固定参数化 SQL，strict parser 只接受四项 root envelope、六项 metadata、project 绑定、UUID／UTC 时间、最多 20 项、无重复和固定排序；只将 SQLSTATE `42501` 映射为 typed `forbidden`。6BV 不增加 HTTP、Flutter、缓存、离线、导出、分页、筛选或 current／latest 选择。 |
| `ANALYTICS-058` | 6BW 通过固定 `GET /v1/projects/:projectId/management-follow-up-consent-ratio-report-snapshots` 列出 6BV 提供的 consent-ratio snapshot metadata。handler 先验证 Bearer identity，再检查显式 project UUID、query、GET body 和 dedicated store；成功 `200` 的 root 只有 `access_event_id`、`project_id` 和 `snapshots`，每项只有六个 metadata 字段，空目录仍返回 `200` 空数组。认证失败为 `401`，请求无效为 `400`，授权拒绝为 `403`，其他 verifier／store／parser／数据库错误为 `503`；本 collection route 不产生 `404` 或 `409`。所有响应使用 JSON 与 `Cache-Control: no-store`，第一项不表示 current／latest。6BW 不增加数据库、Flutter、缓存、离线、分页、筛选或真人平台证据。 |
| `ANALYTICS-059` | 6BX 通过独立 Flutter typed gateway 消费 6BW 的 metadata-only collection 和 6BT 的显式 detail。gateway 严格分离 DB 四字段 envelope 与 HTTP／Dart 三字段 root，目录最多 20 项并保持服务端排序，详情只接受用户明确选择的 project／snapshot。它使用 `IdentitySession`、一次 `401` 刷新、JSON／`no-store`、稳定 typed failure、不可修改的内存结果和 `close`；strict parser 校验两个完整期间、ratio、coverage、`suppressed = null`、安全整数、绑定、key 集合和 PII 边界。6BX 不增加 UI、Backend、数据库、Drift、缓存、离线、导出或真人平台证据。 |
| `ANALYTICS-060` | 6BY 在 `AppDependencies` composition root 中装配独立的后续联系同意占比 typed gateway。可选 builder 接收启动流程已经打开的同一个 `IdentitySession`，`AppStartupReady` 暴露返回的实例；缺少 builder 时使用不访问网络的 `DeferredFollowUpConsentRatioReportGateway`。后续启动失败和 `TongxingzheApp` dispose 都必须关闭已拥有的 gateway 一次。6BY 不把 gateway 传入 UI，不改变 parser、HTTP、Backend、数据库、缓存、离线或真人平台证据边界。 |
| `ANALYTICS-061` | 6BZ 的独立 Flutter panel 只消费已授权 typed gateway 返回的一个项目目录和用户明确选择的详情。它按服务端顺序显示固定 metadata、两个完整期间、ratio 和 coverage，basis points 只做显示格式化；不自动选择 first／latest／current，不排序、重算 ratio／总数／趋势／互补值或补回隐藏值。`displayed` 与 `suppressed` 按每个 ratio／coverage cell 独立呈现；suppressed 只显示本地化 hidden 状态。panel 必须隔离 project／返回／retry／dispose 的迟到响应，并在 320×568、200% 字号、键盘、heading、label 和 live region 路径可读。 |
| `ANALYTICS-062` | 6CA 在 `ManagementReportBrowser` 中增加第五个互斥的后续联系同意占比 family，保持 channel 默认选中；只有用户明确选择后才消费 6BZ panel。浏览器把当前已重新授权的 `ManagementAnalysisContext.projectId` 传给 panel，并沿 `AppStartupReady → _ReadyApp → ProductionHomeShell → ManagementReportBrowser` 借用同一个 gateway 实例；composition root 保持 ownership 和 close。family／project 切换隔离旧 generation 和迟到 directory／detail 响应，标签提供中英文，既有四个 family 行为不变。6CA 不自动选择首项、current／latest／replacement，不回退个人项目，不改变 AppDependencies 构造或 6BZ、gateway、HTTP、Backend、PostgreSQL 合同。 |
| `ANALYTICS-063` | 6CB 只登记两份 0057 current-city approved snapshot 的直接 replacement。旧、新快照必须同 project、report／version、query／privacy／source scope、报告时区 revision、期间、release lineage 和完整 target context；新快照 cutoff／发布时间更晚且 source watermark 不回退。关系使用共享 value-free request ledger 中的独立 current-city replacement family、追加不可变直接链、锁后重授权、精确幂等和 value-free lifecycle；不生成 snapshot，不改变目录、读取、HTTP、导出或 Flutter。 |
| `ANALYTICS-064` | 6CC 只列出 active contact 当前 accepted revision 的 `pending_resolution + pending_coordinates` 与 `unknown + legacy_incomplete` 异常。每项使用追加式 opaque ID；目录固定最多 20 项并只含 reason、open status、发生时间、location／evidence kind 和坐标可用状态，详情只对显式 ID 返回相同 metadata 与必要坐标。resolved、not-applicable、draft、attempt、voided、旧 revision、跨项目和 stale ID 失败关闭。6CC 不修改 provenance，不提供 correction、runtime、Backend、HTTP、Flutter、地图、搜索、分页或导出。 |
| `ANALYTICS-065` | 6CD 只登记两份 0062 interest approved snapshot 的直接 replacement。旧、新快照必须同 project、report／version、query／privacy／source scope、报告时区 revision、期间和 release lineage；新快照 cutoff／发布时间更晚且 source watermark 不回退。关系使用共享 request ledger 中的独立 interest replacement family、interest 专用 provenance、追加式直接链、锁后重授权和 value-free lifecycle；不生成 snapshot，也不改变目录、读取、runtime、HTTP、Flutter 或导出。 |
| `ANALYTICS-066` | 6CE 只登记两份 0075 `contact_target_follow_up_consent_ratio_two_periods@1` approved snapshot（`approved_baseline` 或 `approved`）的直接 replacement。旧、新快照必须同 project、report／version、query／privacy／source scope、报告时区 revision、期间和 release lineage；新快照 cutoff／发布时间更晚且 source change sequence 不回退。它只核对 0075 approved provenance，不读取当前 6BO opt-in；关系使用独立 consent-ratio replacement family，区分 replacement／release lineage lock，只让同一 request UUID claim 互斥，并保持 value-free lifecycle。 |
| `ANALYTICS-067` | 6CF 规定跨版本更正只连接同 project、report family、stable metric 的既有 approved snapshot，并引用当前有效、方向明确、不可传递推断的直接定义兼容决定。决定的 project／family／metric／方向和两端 definition ID／version／fingerprint 必须与 snapshot immutable provenance 精确相等；缺失、未知、漂移、撤销、反向、跨边界或 stale 决定失败关闭。定义确认／撤销需要 `manage_analysis_definitions`，登记另需 `release_management_reports`；专用原因固定为 `analysis_definition_change`。撤销后 edge 只作历史证据，两端恢复各自版本内投影；关系不授权趋势合并、latest／current 推断或读取。 |

### 5.9 管理分析的匿名保护

| ID | 需求 |
| --- | --- |
| `PRIVACY-001` | 管理分析只返回权限范围内的匿名汇总和去身份化异常，不提供个人绩效、排名或个人目标达成。 |
| `PRIVACY-002` | 每个可显示或可推导统计单元至少包含 `10` 个该指标的真实统计单位；不足时只返回“样本不足”。 |
| `PRIVACY-003` | 每个管理单元还必须包含至少三位不同推广者，且任一人的统计单位不超过该单元一半。 |
| `PRIVACY-004` | 二元比例的两类和多级分布的每格分别检查阈值；隐藏小格时使用互补隐藏，不让总数相减恢复精确值。 |
| `PRIVACY-005` | 后端在返回 API、图表或导出前完成阈值、贡献者保护、完整结果网格和互补隐藏；Flutter 不先收到精确明细再隐藏。 |
| `PRIVACY-006` | 第一阶段不对安全单元加随机噪声；这些控制用于降低披露风险，不构成形式化的不可重识别保证，也不证明统计显著性或结论可靠性。 |
| `PRIVACY-007` | 去身份化异常只包含纠错所需时间、区域、定位状态和必要坐标，不含推广者／对象身份、联系方式或备注。 |
| `PRIVACY-008` | 本人查看自己的事实不受管理匿名阈值限制，但界面必须标明这是个人数据，不能据此代表团队或总体。 |
| `PRIVACY-009` | 组织可以提高最小统计单位、要求更多推广者或降低单人占比上限，但不能弱化平台底线。 |
| `PRIVACY-010` | 第一阶段只开放服务端定义、版本化的固定报告形状；后端对维度、时间／区域粒度、筛选和导出字段使用 allowlist，将请求 canonicalize 后执行完整网格与互补隐藏，并以审计和重识别 fixture 验证风险边界。 |
| `PRIVACY-011` | 查看或修正去身份化异常需要相应 capability 并留下审计；修正采用接触 revision，不借纠错入口取得记录者或对象身份。 |
| `PRIVACY-012` | 未来管理阶段变更报告的 `k=10` 以不同“对象 × 项目”关系为真实统计单位；事件数和方向事件数不能靠同一关系重复发生来达到阈值。 |
| `PRIVACY-013` | 固定匿名管理报告文件导出只能接收已经完成阈值、贡献者保护、完整网格和互补隐藏的快照；`suppressed` 永远是 `null`，客户端和导出过程都不得重算或补回隐藏值。 |
| `PRIVACY-014` | 区域目标上下文只返回固定合同、状态、原因、截止点、树版本、内容指纹和选择／发布时间证据，不返回坐标、来源、接触、贡献者、区域名称或 PII；历史不可用时失败关闭，不能用 current、名称或几何相似度补造归属。 |
| `PRIVACY-015` | current 城市报告只返回完整城市网格中的保护后接触场次数；每格执行 `k=10`、三位贡献者和单人不超过一半，单一 primary suppression 触发确定性互补隐藏，所有 suppressed 值为 `null`，输出不含名称、边界、坐标、来源、接触、revision、贡献者或 PII。 |
| `PRIVACY-016` | current 城市受保护快照可以复用通用不可变 snapshot storage，但区域发布 attempt／provenance 必须独立；只允许保存已通过 6AN 合同的文档，失败关闭的尝试不保存 protected document、cells、来源、贡献者、隐藏前值或 PII。snapshot 与 attempt 追加不可变，不允许 UPDATE 或 DELETE；runtime、`PUBLIC` 和区域维护身份不能读取区域 provenance 或直接写表，也不因此取得读取、目录或导出能力。 |
| `PRIVACY-017` | current 城市快照读取只在 provenance、授权和 validator 全部通过时返回受保护报告；未知、跨项目或不可信快照不返回正文。访问审计不可变且 value-free，只保存最小授权 lineage、结果和稳定 reason code；runtime、`PUBLIC` 和区域维护身份不能读取审计或执行读取函数。 |
| `PRIVACY-018` | 0059 runtime bridge 使用 `SECURITY DEFINER`、固定 `pg_catalog` search path 和 exact external identity 映射；runtime 只拥有 bridge `EXECUTE`，不能使用 `app_private` 或读取 identity／用户／快照／审计表。Backend parser 只接受固定 current-city protected JSON，拒绝 contact、source、contributor、城市名称、坐标、geometry 和其他多余字段。 |
| `PRIVACY-019` | current-city HTTP 错误只返回稳定 code 和必要的访问事件 ID；未知 SQLSTATE、数据库消息、SQL、栈、external subject、报告格、城市名称和坐标不进入响应。所有响应使用 `Cache-Control: no-store`。 |
| `PRIVACY-020` | current-city 目录使用独立 release family provenance、value-free directory audit 和最小 runtime ACL；响应只含固定快照 metadata，不含报告格、来源、贡献者、城市名称、边界、坐标、PII 或 generic channel provenance。 |
| `PRIVACY-021` | Flutter current-city gateway 只在内存中保存严格解析后的受保护类型；不写 Drift、不做缓存、离线、同步或导出，不暴露 PII 或隐藏前值。授权、隐私和 provenance 仍由 Backend 决定，解析失败和授权失败均失败关闭。 |
| `PRIVACY-022` | current-city panel 只渲染 6AT 受保护类型中的固定元数据、城市 ID、`displayed` 计数和 `suppressed` 状态；它不收到隐藏前值、不把隐藏值当零、不猜测城市名称，也不把 Widget 显示门控冒充 Backend 授权。 |
| `PRIVACY-023` | 6AV 对每个期间×兴趣档分别执行 `N >= 10`、至少三位可信 `app_user_id` 和 `2 × M <= N`；任一档不安全时，该期间五档整体 `suppressed` 且 count 为 `null`，另一期间独立判断，不依赖渠道或 current-city 总数隐藏，不允许跨报告相减恢复值。 |
| `PRIVACY-024` | 6AW 的兴趣快照只接受 6AV 保护后的十格；`suppressed` 永远为 JSON `null`，不把隐藏前值带入 snapshot、attempt、claim、audit 或错误。兴趣 request claim／provenance 与 channel／current-city family 互斥；blocked attempt 只保存最小 value-free lineage 和稳定 reason。snapshot、attempt、claim 追加不可变且不可 UPDATE／DELETE；通用 snapshot storage 对专用 writer 实施 report-family 行级隔离，runtime、`PUBLIC`、普通 app role 和区域维护角色不能执行兴趣发布、读取兴趣 provenance 或直接写表。 |
| `PRIVACY-025` | 6AX 只有在 `view_anonymous_analytics`、项目／组织成员关系和 interest release provenance 全部有效时才返回十格；unknown／cross-project 与 same-project foreign／untrusted provenance 均不返回正文。每次已授权尝试追加不含 `protected_report`、cells、`value_count`、贡献者、contact、来源或 PII 的不可变 value-free audit；未授权、撤权、过期、release-only 和无项目成员调用失败关闭且不写 audit。读取和撤权共享授权锁；runtime、`PUBLIC`、普通 app role、interest reader、current-city writer 和区域角色不能执行读取或读取审计。 |
| `PRIVACY-026` | 6AY bridge 使用 `SECURITY DEFINER`、固定 `search_path = pg_catalog` 和 exact active identity 映射；runtime 只有 bridge `EXECUTE`，不能使用 `app_private`、执行 0063 private read 或读取用户、identity、snapshot、provenance、audit 表。adapter 只接受固定 root keys、固定 snapshot/project 绑定和 6AX protected report keys；它拒绝额外字段、PII、报告值错误、SQL、数据库消息和栈信息进入 runtime 结果。0063 是唯一授权和 audit 来源，bridge 不复制授权或追加第二条 audit。 |
| `PRIVACY-027` | 6AZ HTTP 只返回固定 JSON wire contract。`401`、`400`、`403`、`404`、`409` 和 `503` 使用稳定 code；`404`／`409` 只可带 value-free `access_event_id`。响应不得包含数据库消息、SQL、栈、external subject、授权关系、报告格或 PII，成功和错误响应都使用 `Cache-Control: no-store`。HTTP 层不复制 6AY 的授权、provenance 或 audit 逻辑。 |
| `PRIVACY-028` | 6BA 目录使用独立 interest release family provenance、value-free immutable directory audit 和最小 runtime ACL。响应只含固定 snapshot metadata，最多 20 项，不能含 protected report、cells、suppressed 前值、来源、贡献者、PII 或 generic/current-city provenance；第一项不获得 current、latest 或取代语义。 |
| `PRIVACY-029` | 6BB 的 Dart 类型只保存已通过 strict parser 的固定 interest 目录摘要和十格 count-only report；DB 内部 `access_contract_id` 不进入 HTTP 或 Dart，`suppressed` 只表示隐藏而不是零。gateway 不接收或暴露 source、contributor、contact、location、geometry、PII 或隐藏前值；结果只在内存存在，失败关闭，不写 Drift、缓存、离线存储、同步队列或导出。 |
| `PRIVACY-030` | 6BC 只渲染 6BB typed metadata 和服务端已保护的十格计数；`suppressed` 只显示“已隐藏 / Hidden”，不显示为零、不读取隐藏前值，不引入 PII、个人绩效、排名或因果结论。panel 状态只留在内存，不写 Drift、缓存、离线存储、同步队列或导出。 |
| `PRIVACY-031` | 6BD 只接受完整 original 来源证据和一个精确来源树 tuple，并把记录归入该树的唯一城市；缺失、歧义、漂移、混合来源树或不可用来源不得通过 current／mapping／名称猜测补齐。每个期间独立执行 `k=10`、三位贡献者和半数上限，再执行互补隐藏；响应只含安全整数或 `suppressed = null`，不含城市名称、边界、坐标、来源、接触、revision、贡献者或 PII。 |
| `PRIVACY-032` | 6BE 的 replacement ledger 只接受两份同项目、同 report／version／query／时区／lineage 的 6J trusted-v2 渠道快照，并在锁后重新验证 `release_management_reports`。登记关系和 value-free 生命周期查询不得泄露报告正文、cells、隐藏前值、来源、贡献者、地点、授权关系或 PII。关系、最小审计和快照引用追加不可变，不允许 UPDATE／DELETE；`PUBLIC`、runtime、普通 app role、reader 和其他 report-family writer 没有直接关系表权限。该合同不执行删除、tombstone 或 retention，也不改变既有读取、目录、HTTP、导出或 UI。 |
| `PRIVACY-033` | 组织删除期满后的管理报告清除必须覆盖快照正文、provenance、replacement lineage 和含业务内容的读取／目录／导出审计。最小删除审计不得含报告 ID、快照 ID、报告内容、成员身份或其他业务内容。清除失败、遗漏 report family 或恢复副本尚未重放删除事实时，组织及其报告保持不可访问；logical tombstone、清除资格和 Docker dump／restore 不构成物理清除或生产备份清除证据。 |
| `PRIVACY-034` | 6BG 的 original-region snapshot 只能由独立 release family 产生，并且 snapshot、attempt、claim 和 blocked result 必须保持追加不可变。成功 snapshot 必须通过 6BD original document validator，固定完整城市保护网格、单一 source tree tuple、report identity、期间、时区 revision、cutoff 和 source watermark；blocked attempt 只能保存固定 reason 与 value-free lineage metadata，不得保存候选 cells、隐藏前值、来源、contact、contributor、区域名称、坐标或 PII。channel、current-city、interest、legacy、`PUBLIC`、runtime、普通 reader 和其他 report-family writer 均不能绕过 family ACL。 |
| `PRIVACY-035` | 6BH 只有在 `view_anonymous_analytics`、项目／组织成员关系和 0068 original-region release provenance 全部有效时才返回 protected report；unknown／cross-project 与 same-project foreign／untrusted provenance 均不返回正文。每次已授权尝试追加不含 `protected_report`、cells、隐藏前值、来源记录、contact、contributor、区域名称、坐标或 PII 的不可变 value-free audit；untrusted audit 的 source tuple／watermark 固定为 `NULL`。未授权、撤权、过期、release-only、无项目成员和 inactive project 调用失败关闭且不写 audit。读取和撤权共享授权锁；runtime、`PUBLIC`、普通 app role、各报告 reader／writer 和区域维护角色不能执行读取或访问审计。 |
| `PRIVACY-036` | 6BI 的 0070 bridge 使用 `SECURITY DEFINER`、固定 `search_path = pg_catalog` 和 exact active identity 映射，只调用 0069 private reader。runtime 只有 bridge `EXECUTE`，不能使用 `app_private` schema，不能读取 identity、snapshot、attempt、claim 或 audit 表；`PUBLIC`、普通 app role、0066 reader、0068 writer 和其他 report-family 角色不能调用 bridge。adapter 只接受固定 envelope、17 个 original-region report keys、完整城市网格和 source tree tuple；拒绝额外字段、其他报告族、城市名称、坐标、来源、贡献者、contact、PII、SQL 和数据库错误文本。只有 SQLSTATE `42501` 映射为 typed `forbidden`。 |
| `PRIVACY-037` | 6BJ HTTP 只返回固定 JSON wire contract。`401`、`400`、`403`、`404`、`409` 和 `503` 使用稳定 code；`404`／`409` 只可带 value-free `access_event_id`。成功和错误响应都使用 `Cache-Control: no-store`，不得包含数据库消息、SQL、栈、external subject、授权关系、报告格、来源、贡献者、区域名称、坐标或 PII。HTTP 层不复制 6BI／6BH 的授权、provenance、validator、撤权锁或 audit，也不调用其他 report family store。 |
| `PRIVACY-038` | 6BK 使用独立 original-region provenance、value-free immutable directory audit 和最小 runtime ACL。响应只含固定 snapshot metadata，最多 20 项，不含 protected report、cells、隐藏前值、source tuple、来源、贡献者、contact、区域名称、坐标或 PII。空目录写入返回数量 0 的成功 audit；失败授权不写成功 audit。 |
| `PRIVACY-039` | 6BL 的 Dart 类型只保存 strict parser 已接受的目录摘要、selected source tree tuple 和服务端已保护的完整城市网格。DB-only `access_contract_id`、来源记录、贡献者、contact、location、geometry、区域名称、坐标、PII 和隐藏前值不得进入类型；`suppressed` 只保留 `null`。结果只留在内存，不写 Drift、缓存、离线存储、同步队列或导出。 |
| `PRIVACY-040` | 6BM 只渲染 6BL typed 元数据、source-tree context、城市 ID 和服务端已保护的完整城市格。`displayed` 显示安全整数，`suppressed` 只显示“已隐藏 / Hidden”，不得显示为零或读取隐藏前值。UI 不显示城市名称、边界、坐标、来源记录、贡献者、contact 或 PII；panel 状态只留在内存，不写 Drift、缓存、离线存储、同步队列或导出。 |
| `PRIVACY-041` | 6BN 的 original-region replacement 只接受同一 project、report／version、query／privacy／source scope、报告时区 revision、期间、lineage 和 source-tree tuple 的已批准快照。旧新快照和关系均不可改删；失败尝试不写关系或报告值。生命周期结果只返回 snapshot ID、`active`／`superseded` 和直接 replacement ID；allowlisted reason 只留在私有关系／audit 合同，不返回 protected report、cells、隐藏前值、来源、贡献者、地点或 PII。`PUBLIC`、runtime、普通 app role、reader 和其他 report-family writer 不能访问该私有合同。 |
| `PRIVACY-042` | 6BO 的组织 opt-in 只保存配置和授权 provenance。private contract 及其 value-free 结果不得读取或返回比例、报告格、contact、推广对象、贡献者、地点或 PII；`PUBLIC`、runtime、普通 app role、个人 opt-in 合同和 report reader 不能直接访问组织配置表。该配置不构成统计或披露安全证据。 |
| `PRIVACY-043` | 6BP 的 `yes` 与 `no` cell 必须分别满足 `N >= 10`、至少三位 contributor 和 `2 * M <= N`；只有两类都安全才返回 ratio 数值，否则 ratio 状态为 `suppressed` 且所有 ratio 数值为 `null`。unanswered、refused、not_applicable coverage 各自独立执行同一保护，隐藏值为 `null`，不返回可用于相减的总 contact-target-link 数。未启用或停用在读取 source link 前返回 `not_enabled`，不返回 report、ratio 或 coverage；`not_enabled` 与 `suppressed` 都不能解释为零。private contract 使用专用 closed role 和最小 ACL，不返回 contact、target、contributor、授权 provenance、原始回答、隐藏前值或 PII。该 synthetic DB-only 证据不构成形式化不可重识别保证。 |
| `PRIVACY-044` | 6BQ 的 strict validator 只接受 6BP completed exact-key protected document；suppressed ratio／coverage 必须保持 JSON `null`。blocked attempt 不保存 `protected_report`、period、ratio、coverage、contact、target、contributor、原始回答、隐藏前值或 PII。专用 closed writer 只能访问固定 report／lineage；runtime、`PUBLIC`、普通 app role 和其他 report-family writer 无执行或表访问权。snapshot、attempt 和 claim 追加不可变；这些 synthetic 证据不构成形式化不可重识别保证。 |
| `PRIVACY-045` | 6BR 只有在 `view_anonymous_analytics`、项目／组织成员关系和 0075 consent-ratio release provenance 全部有效时才返回 protected report；unknown／cross-project 与 same-project foreign／untrusted provenance 均不返回正文。每次已授权调用追加不含 `protected_report`、period results、ratio、coverage、contact、target、contributor、原始回答、隐藏前值或 PII 的不可变 value-free audit。未授权、撤权、过期、release-only、无项目成员和 inactive project 调用失败关闭且不写 audit。读取和撤权共享授权锁；runtime、`PUBLIC`、普通 app role、reader／writer 和区域维护角色不能执行读取或访问审计。 |
| `PRIVACY-046` | 6BS bridge 使用 `SECURITY DEFINER`、固定 `search_path = pg_catalog` 和 exact active identity 映射。runtime 只有 bridge `EXECUTE`，不能使用 `app_private`、执行 0076 private read 或读取用户、identity、snapshot、attempt、claim 和 audit 表。adapter 只接受固定 root envelope、project／snapshot 绑定、17-key consent-ratio report、两个 period result、ratio／coverage 安全整数和 `suppressed = null`；它拒绝额外字段、其他 report family、PII、contact、target、contributor、source 和隐藏前值。synthetic 结果不构成生产身份或真人平台证据。 |
| `PRIVACY-047` | 6BU 目录只返回固定四项 root envelope 和最多 20 项六字段 snapshot metadata；固定排序的第一项不表示 current、latest 或未被取代。目录只接受 0075 consent-ratio `approved_baseline`／`approved` exact provenance，并在 authorization／revoke lock order 内重新确认 active user、membership、active project 和 `view_anonymous_analytics`。专用 audit 追加、不可变且 value-free，只记录授权／访问 metadata，不记录 snapshot ID、report、period、ratio、coverage、source、contributor、target、contact 或 PII。未授权、撤权、过期、无成员、inactive、unknown、跨 project 或 drift 失败关闭；`PUBLIC`、runtime、普通 app role 和其他 reader／writer 无执行或 audit 读取权。synthetic DB-only 结果不构成 runtime、Backend、HTTP、生产身份或真人平台证据。 |
| `PRIVACY-048` | 6BV 的 0079 bridge 使用 `SECURITY DEFINER`、`VOLATILE`、固定 `search_path = pg_catalog` 和 exact active external identity 映射，只调用 0078 private directory。`tongxingzhe_runtime` 只有 bridge `EXECUTE`，无 `app_private` schema usage，也不能直接读取 identity、snapshot、attempt、claim、directory 或 audit 表。Backend parser 只接受四项 root envelope、六项 metadata、project 绑定、合法 UUID／UTC 时间、最多 20 项、无重复和固定排序；额外字段、错误 contract、非 consent-ratio report、PII 或错误时间失败关闭。只有 SQLSTATE `42501` 映射为 typed `forbidden`；synthetic bridge／Backend 证据不构成 HTTP、生产身份或真人平台证据。 |
| `PRIVACY-049` | 6BW 的固定 HTTP collection route 先验证 Bearer identity，再验证 project UUID、query、GET body 和 dedicated store。成功 wire 只含 `access_event_id`、`project_id` 和 `snapshots`；snapshot 只含六项 metadata，不返回 protected report、授权 lineage、内部 identity 或 PII。空目录仍返回 `200`；授权失败返回 `403`，其他失败按 `401`、`400` 或 `503` 关闭，目录业务不产生 `404` 或 `409`。所有响应使用 JSON 和 `Cache-Control: no-store`；synthetic HTTP 证据不构成 production identity、部署端点或真人平台证据。 |
| `PRIVACY-050` | 6BX 的 typed gateway 只保留 strict parser 已接受的 directory metadata、用户明确选择的 summary 和 6BT 已保护的 consent-ratio detail。DB-only `access_contract_id`、授权 lineage、来源、贡献者、contact、target、PII 和隐藏前值不得进入 Dart 类型或错误。gateway 不重算、补回或改写 ratio、coverage、`suppressed`，结果只留在内存，不写 Drift、缓存、离线存储、同步队列或导出；解析、身份、HTTP、timeout、网络和关闭错误均失败关闭。 |
| `PRIVACY-051` | 6BY 只装配已有 typed gateway，不新增身份、token、报告解析或持久化路径。builder 使用启动流程打开的同一个 `IdentitySession`；缺少 builder 的 deferred gateway 不访问网络并返回 `notConfigured`。`AppStartupReady` 和 App widget 只拥有该实例的生命周期，启动失败清理和 app dispose 关闭已拥有的 gateway 一次；本切片不把它传给 UI，也不新增 Drift、缓存、离线、同步或导出。composition 测试使用 fake identity／gateway，只证明资源所有权，不证明生产身份、HTTP、Backend、数据库或真人平台。 |
| `PRIVACY-052` | 6BZ 的 panel 只显示 typed gateway 已接受的固定 metadata、report periods、ratio 和 coverage。每个 ratio／coverage cell 独立保留 `displayed` 或 `suppressed`；suppressed 只显示本地化 hidden 状态，不以零、相邻字段、总数、互补值或趋势推断。panel 不重算、排序、选择 latest／current 或恢复隐藏值。panel state、retry 和错误内容不得包含 response body、数据库消息、授权 lineage、source、contributor、contact、target、内部 ID 或 PII；结果只存在于当前 widget 内存。fake Flutter tests 只证明渲染和状态边界，不构成 Backend、数据库、生产身份或真人平台隐私证据。 |
| `PRIVACY-053` | 6CA 只在用户明确选择第五个 report family 后显示 6BZ panel，并把当前 `ManagementAnalysisContext.projectId` 作为项目边界；它不以 UI 选择代替服务端授权，不回退个人项目或旧上下文。browser、`_ReadyApp`、`ProductionHomeShell` 和 panel 只借用 6BY 创建的同一 gateway，不能替换或关闭它。family／project 切换必须阻断旧响应写回；标签、状态和错误不得加入内部授权详情、response body、数据库消息、PII 或隐藏值。fake composition／widget tests 只证明本地传递和状态隔离，不构成 Backend、数据库、部署、生产身份或六平台真人平台隐私证据。 |
| `PRIVACY-054` | 6CB 的 current-city replacement 只接受两份具有完整 0057 approved provenance、精确 target context、同一报告定义／时区／期间／lineage 和前进 cutoff 的 snapshot。关系、claim 和最小 audit 追加不可变；失败不写部分关系或报告值。生命周期结果只含 snapshot ID、`active`／`superseded` 和直接 replacement ID；不返回 protected report、cells、隐藏前值、区域来源、贡献者、接触、坐标、授权关系或 PII。`PUBLIC`、runtime、普通 app role、reader、release writer 和其他 report-family writer 不能访问该私有合同。 |
| `PRIVACY-055` | 6CC 的目录不得返回坐标；详情只对用户明确选择的 opaque anomaly ID 返回 pending 异常的 latitude／longitude／可空 accuracy，legacy 异常固定返回 `coordinates: null`。两条路径都不得返回 contact、target、user、revision、source、区域树、授权内部 ID 或 PII。unknown、cross-project 和 stale ID 使用同一 value-free `not_found`。不可变 audit 不保存 anomaly ID、坐标、发生时间或 provenance 值；closed reader 只有必要列 ACL，`PUBLIC`、runtime、普通 app role、管理报告 reader／writer 和 provenance writer 均不能访问私有合同。synthetic DB 证据不构成形式化不可重识别保证。 |
| `PRIVACY-056` | 6CD 只接受具有完整 0062 approved provenance、同一 interest 报告定义／时区 revision／期间／lineage 和前进 cutoff 的快照。关系、claim 和 audit 追加不可变；失败不写部分关系或报告值。生命周期结果不含 protected report、interest cells、计数、贡献者、接触、授权关系或 PII。`PUBLIC`、runtime、普通 app role、reader、release writer 和其他 report-family writer 不能访问该私有合同。 |
| `PRIVACY-057` | 6CE 只接受完整 0075 approved provenance、同一 consent-ratio 报告定义／时区 revision／期间／lineage 和前进 cutoff 的快照。replacement 不读取当前 6BO opt-in；停用 opt-in 不改变既有 approved snapshot 的更正资格。关系、claim 和最小 audit 追加不可变；replacement 与 release lineage lock 分开，不同 request UUID 不互相串行，只有同一 UUID claim 互斥。生命周期只返回 snapshot ID、`active`／`superseded` 和直接 replacement ID，不返回 ratio、coverage、隐藏前值、来源、贡献者、接触、授权关系或 PII。`PUBLIC`、runtime、普通 app role、reader、release writer 和其他 report-family writer 不能访问该私有合同。 |
| `PRIVACY-058` | 6CF 的兼容决定／撤销、request claim、cross-version edge、结果和最小 audit 必须追加不可变且 PII-free；撤销另写事件。允许字段只限内部 event／request、project／family／metric、两端 definition ID／version／fingerprint、固定 reason／decision／status、数据库时间、服从账号删除去关联规则的 opaque actor 和枚举化 comparison／impact。不得保存 email、姓名、外部身份、自由文本理由、原始问题／定义／选项文字、报告正文、cell、ratio、answer、contact、source value、隐藏前值、坐标或贡献者。调用方不能提交 capability、provenance、兼容结论或报告正文替代可信注册表和数据库核对。组织删除恢复期禁止新决定、撤销和登记；期满清除 compatibility history、edge 和其他报告业务记录，只保留既有最小组织删除审计。 |

个人查看自己的数据不受匿名阈值限制，但页面必须标示“个人数据”，不将它表述为团队或总体结论。

### 5.10 开发说明书与中文注释

| ID | 需求 |
| --- | --- |
| `MANUAL-001` | 项目只维护一套可正式上线的代码；学习内容解释这套代码，不另建脱节 Demo。 |
| `MANUAL-002` | 完整说明书以 `docs/manual/README.md` 为唯一入口，分章 Markdown 是唯一内容来源；HTML 只由 Markdown 生成。 |
| `MANUAL-003` | App 设置中提供“开发说明书”页，可渲染目录、正文、搜索和代码块；每个代码块有一键复制与反馈。 |
| `MANUAL-004` | 每个 App 发布版本离线打包与当时代码匹配的说明书；在线版必须标明对应 App 版本。 |
| `MANUAL-005` | 中文是权威版；英文使用同一章节 ID 和版本逐章同步，未核对时明确回退中文。 |
| `MANUAL-006` | 为零基础读者解释架构、数据流、Flutter、Drift／SQLite、PostgreSQL、SQL、迁移、权限、同步和选择的优缺点；不要求理解 Dart／SQL 底层实现。 |
| `MANUAL-007` | 统计章解释数学背景、单位、公式、分子／分母、去重、排除、时区、缺失、有序量表假设、隐私和因果边界。 |
| `MANUAL-008` | 声称来自当前 App 的 Dart／SQL 片段从正式源码或可执行测试中以 marker 自动提取；教学改写标记“简化示例”。 |
| `MANUAL-009` | 可执行 SQL 示例使用 synthetic fixture 自动测试；正式 App 不提供任意代码或 SQL 执行器。 |
| `MANUAL-010` | 手写业务代码注释以中文为主；公共业务接口说明用途、参数来源／单位／空值语义、返回值、副作用和权限边界。 |
| `MANUAL-011` | 复杂 SQL、事务、migration、同步、冲突、统计和隐私逻辑按不变量与原因注释；不机械给每个括号、赋值或生成代码加注释。 |
| `MANUAL-012` | 注释和说明书不引用会随编辑失效的固定行号；使用稳定类、函数、字段和 snippet marker 追溯。 |
| `MANUAL-013` | 学习文档必须说明 6AM 的可信 cutoff、history-derived context、migration baseline 观察下界、publication 共享事务锁、私有无 runtime 边界、6AL 显式消费方式，以及 Docker 和已有测试库中的手工命令。 |
| `MANUAL-014` | 学习文档必须说明 6AN 的固定 current 城市范围、完整网格、三项 primary 阈值、互补隐藏、source watermark、6AO 的 validator／pair 字段、前一 snapshot 链接、精确幂等、稳定 blocked 条件、value-free attempt、snapshot／attempt 不可改删、发布能力与可信时区 revision、6AP 的显式授权读取、current-city claim、时区／截止点／前一 snapshot 对齐、再次 validator、value-free read audit、角色读写边界、漂移失败关闭、warehouse／retention 非范围、私有非生产边界、与旧渠道发布链的隔离，以及 Docker 和已有测试库中的验证步骤。 |
| `MANUAL-015` | 学习文档必须用零基础读者可以复制的步骤说明 6AV 的 Dart 与 PostgreSQL 测试、Docker 首次启动、预期输出、常见失败排查、专用测试库边界和证据限制；必须明确自动测试和 Docker 不证明真人平台运行时。 |
| `MANUAL-016` | 学习文档必须用零基础读者可以复制的步骤说明 6AW 的 0062 migration、validator／fixture／并发检查、Docker 首次启动和专用测试库命令；必须解释十格 count-only、独立 request claim／provenance、baseline、精确幂等、稳定滚动、blocked 与 value-free attempt、不可变和最小 ACL，并明确这些 DB-only synthetic 证据不证明 HTTP、Flutter、生产发布、真实账号、真人平台或形式化不可重识别保证。 |
| `MANUAL-017` | 学习文档必须用零基础读者可以复制的步骤说明 6AX 的 0063 migration、private read check、synthetic fixture、read/revoke 并发检查、Docker 首次启动和专用测试库命令；必须解释 0062 interest attempt／claim lineage、`completed`／`not_found`／`untrusted_provenance`、value-free immutable audit、撤权锁、完整 Docker 自动发现以及 restore 只重跑 check／fixture，不重新执行 migration，也不重跑会提交测试行的并发脚本，并明确这些 DB-only synthetic 证据不证明 runtime、HTTP、Flutter、导出、生产发布、真实账号或真人平台。 |
| `MANUAL-018` | 学习文档必须用零基础读者可以复制的步骤说明 6AY 的 exact identity bridge、一次固定 SQL、strict parser、runtime 最小 ACL、Backend integration、Docker 自动发现和 restore 行为，并明确这组 DB-only synthetic 证据不证明 HTTP、Flutter、导出、生产身份或真人平台。 |
| `MANUAL-019` | 学习文档必须用零基础读者可以复制的步骤说明 6AZ 的固定 HTTP GET、认证先于请求验证、6AY store 复用、wire 错误映射、`no-store`、Backend unit／route／composition 测试和无数据库变更边界；必须解释本切片不新增 DB test，但 CI 仍运行既有 6AY Docker suite，并明确不证明 Flutter、导出、缓存、离线、生产身份或真人平台。 |
| `MANUAL-020` | 学习文档必须用零基础读者可以复制的步骤说明 6BA 的 interest 专用 directory provenance、metadata-only 根／item 合同、20 项稳定排序、第一项没有 current/latest 语义、授权与撤权、value-free audit、runtime ACL、strict parser、HTTP collection route、Docker migration／check／fixture／并发／restore 步骤和证据边界；必须明确不证明 Flutter、导出、缓存、离线、生产身份或真人平台。 |
| `MANUAL-021` | 学习文档必须用零基础读者可以复制的步骤说明 6BB Flutter `InterestReportGateway` 的两个固定 path、DB 四字段与 HTTP 三字段边界、6AZ 三字段详情、`IdentitySession`、一次 `401` 刷新、strict parser、内存边界、typed failure、`no-store` 和测试命令；必须明确没有 UI、ViewModel、Widget、Drift、缓存、离线、同步、导出或六平台真机证据。 |
| `MANUAL-022` | 学习文档必须用零基础读者可以复制的步骤说明 6BC 的三个互斥 report family、channel 默认、管理项目唯一来源、显式 summary 选择、十格 displayed／suppressed 语义、generation 隔离、焦点恢复、小屏／大字号测试和 composition 关闭；必须明确没有 Backend／DB 变更、Drift、缓存、离线、导出或真机证据。 |
| `MANUAL-023` | 学习文档必须用零基础读者可以复制的步骤说明 6BD 的 original 城市、单一来源树、保存的 original 证据、完整城市网格、三项 primary 阈值、互补隐藏、`data_cutoff_utc` 不是任意 `as-of`、缺失／混合／漂移失败关闭，以及 0066 migration／check／fixture／并发／checksum／dump／restore 命令；必须明确这是 DB-only synthetic 证据，不证明 runtime、HTTP、Flutter、导出、生产身份、历史 as-of 或真人平台。 |
| `MANUAL-024` | 学习文档必须用零基础读者可以复制的步骤说明 6BE 的两份已有 6J trusted-v2 渠道快照、同项目／report／version／query／时区／lineage 合同、直接 replacement 链、active／superseded 查询、锁后重授权、精确幂等、stale head／分叉／循环／跨 report family 失败关闭、value-free 结果、追加不可变、最小 ACL，以及 0067 migration／check／fixture／并发／checksum／dump／restore 命令；必须明确不生成新快照，不改变目录、读取、HTTP、导出或 Flutter，也不处理删除、tombstone、恢复期或 retention，并明确 Docker synthetic DB-only 证据不证明生产身份或六平台真人运行时。 |
| `MANUAL-025` | 学习文档必须向零基础读者区分授权撤回、账号删除、组织删除、更正版取代和管理报告清除；说明三十天恢复期、无独立报告 TTL、全部 report family、最小删除审计、失败关闭和恢复副本边界。文档必须明确 6BF 没有新增数据库或运行时行为，现有 Docker 通过不能证明逻辑门禁、物理清除、生产备份清除或真实平台行为。 |
| `MANUAL-026` | 学习文档必须用零基础读者可以复制的步骤说明 6BG 的 0068 migration、original-region 专用 release role／claim／attempt、snapshot validator、baseline／滚动 cutoff、source tree tuple 不变、source watermark、精确幂等、blocked value-free 结果、并发、checksum、dump／restore 和 restore role 准备。必须说明恢复库不重跑会提交 synthetic 行的并发脚本，并明确这些 PostgreSQL synthetic 证据不证明 authorized read、runtime、HTTP、Flutter、导出、删除、生产身份或六平台真人运行时。 |
| `MANUAL-027` | 学习文档必须用零基础读者可以复制的步骤说明 6BH 的 0069 private read、0068 original attempt／claim／snapshot provenance、`completed`／`not_found`／`untrusted_provenance`、source tree tuple／watermark／previous pointer 复核、再次 6BD validator、value-free immutable audit、撤权锁、Docker 自动发现和专用测试库命令。必须说明 restore 只重跑 check／fixture，不重新执行 migration，也不重跑会提交 synthetic 行的并发脚本，并明确这些 DB-only 证据不证明 runtime、HTTP、Flutter、目录、导出、生产身份或真人平台。 |
| `MANUAL-028` | 学习文档必须用零基础读者可以复制的步骤说明 6BI 的 0070 exact identity bridge、一次固定 SQL、strict parser、17 个 original-region report keys、source tree tuple、完整两期城市网格、`suppressed = null`、SQLSTATE `42501` 映射、Backend check／test、Docker 自动发现和 restore 行为。必须说明 0069 已覆盖 read／revoke 并发，0070 不增加提交型并发脚本，并明确 synthetic DB-only 证据不证明 HTTP、Flutter、目录、导出、生产身份或真人平台。 |
| `MANUAL-029` | 学习文档必须用零基础读者可以复制的步骤说明 6BJ 的固定 HTTP GET、auth-before-validation 顺序、专用 6BI store、固定三字段成功 wire、`401`／`400`／`403`／`404`／`409`／`503` 映射、`no-store`、Promise gate、Backend unit／route／composition 测试和 production wiring。必须说明本切片不新增 DB migration／check／fixture／integration／并发步骤，Docker 只保留既有 0069／0070 合同，并明确 synthetic HTTP 证据不证明 Flutter、导出、缓存、离线、生产身份或真人平台。 |
| `MANUAL-030` | 学习文档必须用零基础读者可以复制的步骤说明 6BK 的 0071 private directory、独立 original-region provenance、exact-identity runtime bridge、20 项稳定排序、第一项无 current／latest 语义、value-free audit、strict parser、固定 HTTP collection route、认证顺序、Docker migration／check／fixture／并发／integration／restore 步骤和证据边界。必须明确不证明 Flutter、导出、缓存、离线、生产身份或真人平台。 |
| `MANUAL-031` | 学习文档必须用零基础读者可以复制的步骤说明 6BL 的两个固定 GET path、DB 四字段与 HTTP／Dart 三字段边界、六字段目录摘要、17-key original-region report、source tree tuple、完整城市网格、`IdentitySession`、一次 `401`、strict parser、typed failure、`no-store`、内存边界和测试命令。必须说明本切片不增加 UI、Drift、缓存、离线、导出、Backend／DB 行为或真人平台证据。 |
| `MANUAL-032` | 学习文档必须用零基础读者可以复制的步骤说明 6BM 的四个互斥 report family、显式 original-region 选择、`ManagementAnalysisContext` 项目来源、目录／详情状态、source-tree context、displayed／suppressed 语义、迟到响应隔离、composition 生命周期，以及 focused Widget／ViewModel／browser／app 测试命令。必须说明 Flutter 模拟测试不证明 Backend／DB 授权、真实身份、离线、导出或真人平台。 |
| `MANUAL-033` | 学习文档必须用零基础读者可以复制的步骤说明 6BN 的独立 original-region provenance、同一 source-tree tuple、replacement 原因 allowlist、active／superseded 生命周期、value-free 输出、锁后授权、幂等、并发、不可变 ACL、Docker migration／check／fixture／concurrency／dump／restore 命令和证据边界。必须明确 6BN 不生成 snapshot，不扩展到其他 report family，不处理分析定义／跨版本更正、删除、retention、runtime、HTTP、Flutter、导出、缓存、离线或真人平台。 |
| `MANUAL-034` | 学习文档必须用零基础读者可以复制的步骤说明 6BO 的组织项目范围、个人 0048 配置隔离、`release_management_reports` caller、membership／capability 重新授权、锁后复核、追加式版本、精确幂等、value-free 结果、Docker migration／check／fixture／concurrency／dump／restore 命令和证据边界。必须明确 6BO 不实现比例候选、报告、runtime、HTTP、Flutter、统计或披露安全证据。 |
| `MANUAL-035` | 学习文档必须用零基础读者可以复制的步骤说明 6BP 的 0074 private release-candidate、专用 closed role、`release_management_reports` 重新授权、两个相邻完整 ISO 周、contact-target-link 统计单位、yes/no 成对保护、coverage 独立保护、`not_enabled`／`suppressed` 分离、无敏感输出、structural check、rollback fixture、disable／archive／revoke 并发、restore role、checksum、dump／restore 和专用测试库命令。文档必须说明完整 Docker runner 通过 `pg_restore` 重建恢复库，再重跑 check／fixture；恢复库不重新执行 migration，也不重跑提交 synthetic 行的并发脚本。文档必须明确这些 DB-only synthetic 证据不证明 snapshot、release、authorized read、runtime、HTTP、Backend、Flutter、生产身份或真人平台。 |
| `MANUAL-036` | 学习文档必须用零基础读者可以复制的步骤说明 6BQ 的 0075 独立 snapshot lineage、专用 closed writer、request claim family、baseline／successor、predecessor、锁内 `change_feed` watermark、not-enabled 和 value-free blocked、strict validator、RLS／ACL、rollback fixture、release／disable／revoke／archive 并发、restore role、checksum 和 dump／restore。文档必须说明 runner 自动发现 0075 文件，恢复库只重跑 check／fixture；并明确 synthetic DB-only 证据不证明 authorized read、runtime、HTTP、Backend、Flutter、生产身份或真人平台。 |
| `MANUAL-037` | 学习文档必须用零基础读者可以复制的步骤说明 6BR 的 0076 private read、0075 consent-ratio attempt／claim／snapshot provenance、`completed`／`not_found`／`untrusted_provenance`、时区 revision／cutoff／previous pointer／source watermark 复核、再次 6BQ validator、value-free immutable audit、撤权锁、Docker 自动发现和专用测试库命令。必须说明 restore 只重跑 check／fixture，不重跑会提交 synthetic 行的并发脚本，并明确这些 DB-only 证据不证明 runtime、HTTP、Backend、目录、Flutter、导出、生产身份或真人平台。 |
| `MANUAL-038` | 学习文档必须用零基础读者可以复制的步骤说明 6BS 的 0077 exact-identity bridge、runtime 最小 ACL、0076 private reader 复用、Backend 单次参数化 SQL、strict consent-ratio parser、typed `42501`、rollback fixture、真实 PostgreSQL integration、Docker 自动发现、checksum 和 dump／restore。必须说明 0076 并发测试仍是撤权锁证据，restore 不重跑提交型并发脚本，并明确这些 synthetic 证据不证明 HTTP、Flutter、生产身份或真人平台。 |
| `MANUAL-039` | 学习文档必须用零基础读者可以复制的步骤说明 6BT 的固定 HTTP GET `/v1/projects/:projectId/management-follow-up-consent-ratio-report-snapshots/:snapshotId`、认证先于 UUID／query／GET body／store、`Content-Length`／`Transfer-Encoding` body 拒绝、6BS 专用 store、三字段成功 wire、`401`／`400`／`403`／`404`／`409`／`503`、Promise gate、错误脱敏和 `Cache-Control: no-store`。必须说明 6BT 不增加 PostgreSQL migration 或数据合同，Docker 只作既有 6BS 回归；HTTP／route／composition 测试使用 synthetic identity，不证明部署端点、production identity 或真人平台。 |
| `MANUAL-040` | 学习文档必须用零基础读者可以复制的步骤说明 6BU 的 0078 SQL-only private directory、canonical 函数名、0075 consent-ratio exact provenance、active user／membership／project／`view_anonymous_analytics` 重新授权、authorization／revoke lock order、最多 20 项六字段 metadata、固定 cutoff／release time／snapshot ID 降序、第一项无 current／latest 语义、空目录 zero-count audit、value-free immutable audit、权限与 provenance 负例、rollback fixture、directory／revoke concurrency、checksum、restore role、dump／restore 和专用测试库命令。必须明确 6BU 不增加 runtime、Backend、HTTP 或客户端合同；synthetic PostgreSQL 证据不证明 production identity、部署服务或六平台真人平台。 |
| `MANUAL-041` | 学习文档必须用零基础读者可以复制的步骤说明 6BV 的 0079 exact-identity `app_data` bridge、0078 private directory delegation、exact active issuer／subject、显式 project、trim／bootstrap 拒绝、`SECURITY DEFINER`／`VOLATILE`／固定 search path、runtime 最小 ACL、独立 Backend directory store、一次固定 SQL、四项 root envelope、六项 metadata、UUID／UTC 时间／20 项／去重／排序 strict parser、仅映射 SQLSTATE `42501`、unknown／inactive／空白变体／release-only／跨项目失败、Backend unit／integration、Docker 自动发现、checksum、restore role、dump／restore 和证据边界。必须明确 6BV 不增加 HTTP、Flutter、Drift、缓存、离线、导出、分页、筛选、current／latest 选择或生产／真人平台证据。 |
| `MANUAL-042` | 学习文档必须用零基础读者可以复制的步骤说明 6BW 的固定 HTTP GET collection path、认证先于 project UUID／query／GET body／dedicated store、非零 `Content-Length`／`Transfer-Encoding` body 拒绝、200 成功三字段 wire、空目录、第一项不表示 current／latest、401／400／403／503 映射、无 404／409、Promise gate、JSON／`Cache-Control: no-store`、unit／route／composition 测试和 production wiring。必须说明本切片不新增 PostgreSQL migration、数据库合同、Flutter、Drift、缓存、离线、导出、分页、筛选或真人平台证据；synthetic HTTP 测试不证明 production identity、部署端点或 Android、iOS、macOS、Windows、Linux、Web 真人平台运行时。 |
| `MANUAL-043` | 学习文档必须用零基础读者可以复制的步骤说明 6BX 的独立 Flutter typed gateway、6BW collection 与 6BT detail 两个固定 GET path、DB 四字段与 HTTP／Dart 三字段边界、显式 project／snapshot、六字段 metadata、两个完整期间、ratio、coverage、`suppressed = null`、安全整数、strict parser、`IdentitySession`、一次 `401` 刷新、JSON／`no-store`、typed failure、不可修改内存结果、`close` 和 focused／全量 Flutter 测试命令。必须说明 6BX 不增加 UI、ViewModel、composition、Backend、PostgreSQL、Drift、缓存、离线、导出或真人平台证据；Docker 只能回归前序数据库合同，synthetic Dart 测试不证明 production identity、部署端点或 Android、iOS、macOS、Windows、Linux、Web 真人平台运行时。 |
| `MANUAL-044` | 学习文档必须用零基础读者可以复制的步骤说明 6BY 的 `AppDependencies` builder、production factory、同一 `IdentitySession`、`AppStartupReady` 暴露、无 builder 时的 `DeferredFollowUpConsentRatioReportGateway`、无网络降级、后续启动失败清理、`TongxingzheApp` dispose 关闭、现有 gateway 隔离和不传入 UI。必须给出 focused composition／widget lifecycle 与全量 Flutter 测试命令，并明确 6BY 不增加 parser、HTTP、Backend、PostgreSQL、Drift、缓存、离线、同步、导出或真人平台证据；fake identity／gateway 测试只证明 composition 与资源所有权。 |
| `MANUAL-045` | 学习文档必须用零基础读者可以复制的步骤说明 6BZ 独立 panel 的 `AppStrings`、typed gateway、可空授权 `projectId`、inactive／目录 loading／directory／detail loading／failure 状态、显式 summary、两个完整期间、ratio／coverage、`displayed`／`suppressed` 独立 cell、basis points 显示、禁止客户端重算／排序／latest 选择／隐藏值推断、generation／键盘／Escape／focus return／heading／label／live region、320×568 和 200% 字号。必须给出 focused panel 与全量 Flutter 测试命令，明确不接 `ManagementReportBrowser`、`_ReadyApp` 或 `ProductionHomeShell`，并说明 fake tests 不证明 gateway、Backend、数据库、生产身份或六平台真人运行时。 |
| `MANUAL-046` | 学习文档必须用零基础读者可以复制的步骤说明 6CA 的第五个互斥 report family、channel 默认选择、明确选择后才显示 6BZ panel、当前 `ManagementAnalysisContext.projectId`、`AppStartupReady → _ReadyApp → ProductionHomeShell → ManagementReportBrowser` 的同一 gateway 传递、composition root ownership／close、family／project 切换与迟到响应隔离、中英文标签、键盘／触摸路径、`320×568` 和 `200%` 字号。必须给出 browser／app composition focused tests、全量 Flutter 命令和 Docker 回归边界；明确 6CA 不改变 AppDependencies 构造、6BZ、gateway、Backend、PostgreSQL、缓存、离线、导出或导航，也不证明部署、production identity 或 Android、iOS、macOS、Windows、Linux、Web 真人平台运行时。 |
| `MANUAL-047` | 学习文档必须用零基础读者可以复制的步骤说明 6CB 的 0080 current-city replacement、0057 approved provenance、完整 target context、共享 request UUID ledger 中的独立 family、release／replacement 双向互斥、active／superseded 生命周期、原因 allowlist、锁后授权、精确幂等、stale head／分叉／循环／跨 family／context drift 失败关闭、value-free 输出、最小 ACL，以及 migration／check／fixture／concurrency／checksum／dump／restore 命令。必须明确 6CB 不生成 snapshot，不改变目录、读取、HTTP、导出或 Flutter，不处理跨版本更正、删除或 retention；synthetic Docker 证据不证明生产身份或真人平台。 |
| `MANUAL-048` | 学习文档必须用零基础读者可以复制的步骤说明 6CC 的 0081 migration、独立 `view_deidentified_anomalies` capability、当前 accepted revision 的两种精确异常 tuple、opaque ID、无坐标目录、最小坐标详情、unknown／cross-project／stale 等价 `not_found`、value-free immutable audit、closed role 与最小 ACL，以及 migration／check／fixture／concurrency／checksum／dump／restore 命令。必须明确 Docker 是隔离 synthetic PostgreSQL，不连接 production；6CC 不修改 provenance，也不提供 correction、runtime、Backend、HTTP、Flutter、地图、搜索、分页、导出、组织清除、生产身份或真人平台证据。 |
| `MANUAL-049` | 学习文档必须说明 6CD 的 0082 interest replacement、0062 approved provenance、共享 request ledger 中的独立 family、release／replacement 双向互斥、active／superseded、原因 allowlist、锁后授权、精确幂等、stale head／分叉／循环／跨 family 失败关闭、value-free 输出、最小 ACL，以及 migration／check／fixture／concurrency／checksum／dump／restore 命令。必须明确 6CD 不生成 snapshot，不改变目录、读取、runtime、HTTP、Flutter 或导出；synthetic Docker 证据不证明生产身份或真人平台。 |
| `MANUAL-050` | 学习文档必须说明 6CE 的 0083 migration、0075 approved provenance、当前 6BO opt-in 不参与更正资格、停用后仍可登记既有 approved snapshot、更换原因 allowlist、独立 consent-ratio family、replacement／release lineage lock 分离、不同 request UUID 不互相串行、同 UUID claim 互斥、active／superseded、精确幂等、stale head／分叉／循环／跨 family 失败关闭、value-free 输出、最小 ACL，以及 migration／check／fixture／concurrency／checksum／dump／restore 命令。必须明确 6CE 不生成或修改 snapshot，不改变 0074／0075、读取、runtime、HTTP、Flutter、目录、导出、缓存、删除或 retention；synthetic Docker 证据不证明生产身份或真人平台。 |
| `MANUAL-051` | 学习文档必须区分同版本数据更正与跨版本定义更正，说明 `manage_analysis_definitions` 与 `release_management_reports` 双授权、直接兼容证据、`analysis_definition_change`、锁后复核、撤销投影、各版本 replacement 图独立、PII-free 和组织删除边界。必须明确 6CF 只交付政策，不选择 report family、不实现数据库或客户端，也不把文档检查写成并发、生产或真人平台证据。 |
| `MANUAL-052` | 学习文档必须区分 Slice 7A 身份资格与 7B 组织写入，说明 exact-identity bridge 与 private writer、独立 temporal owner assignment、membership containment、原子 workspace／membership／首位 owner、canonical display name、live claim／tombstone、精确重放、payload drift、governance fence 与锁顺序、延迟零 owner 防护、exact SQLSTATE／message、PII-free audit 和删除边界。必须明确 7B Spec 不实现数据库、route 或 UI，也不把文档检查写成 PostgreSQL、生产身份或真人平台证据。 |
| `MANUAL-053` | 学习文档必须说明 7E 的固定 `POST /v1/organizations`、认证和 7A eligibility 先于 body／store、严格两字段 JSON、body request UUID、既有 1 MiB／`invalid_json`／`payload_too_large`、首次与精确重放同为 `200`、0084 五字段 success wire、四组 SQLSTATE 映射、JSON／`no-store`、PII-free 响应与日志，以及 promise-before-response。必须区分 #298 的 spec-only 决策与 #300 的 handler、adapter、真实 HTTP、production composition 和 synthetic PostgreSQL integration；synthetic 证据不证明生产身份、部署端点或真人平台。 |
| `MANUAL-054` | 学习文档必须说明 7G 的 trusted exact identity 与 7A 创建资格边界、current owner 到同组织 active membership 的 handoff、target membership UUID、独立 request claim、精确重放与 actor／workspace／target drift、固定锁序、锁后重读、同一数据库时间、grant-before-close、sole／multi-owner invariant、五字段 result、SQLSTATE／Backend code、value-free audit 和 deletion boundary。必须区分 #304 的 spec-only 决策与 #310 已交付的 0086 DB-only migration、writer、identity bridge 和验证；7G 不实现 Backend、HTTP、Flutter、邀请、申请、成员／capability 管理、删除恢复或 owner recovery。文档检查不证明数据库并发、runtime ACL、生产身份或真人平台。 |
| `MANUAL-055` | 学习文档必须说明 7J 的 raw owner-transfer route、generic `IdentityVerifier`、Bearer→verifier→query→path→missing store→body→一次 store→Promise→response 顺序、actual-byte inclusive 1 MiB 边界、strict two-field UUID body、0086 exact-identity store seam、五字段 receipt、RFC 3339 时间归一化、稳定 HTTP 错误、replay／non-enumeration 和 JSON／`no-store`。必须区分 #309 的 spec-only transport、#310 的 0086 DB-only 实现与 #312 的 Backend route、store、composition 和 PostgreSQL integration；local synthetic 证据不证明 production identity、部署、Flutter、Apple 或真人平台。 |
| `MANUAL-056` | 学习文档必须用零基础步骤说明 7L 的 `OrganizationOwnerTransferGateway`、五字段 immutable receipt、typed result／failure、三个 UUID、`IdentitySession`、固定 request headers、空配置 deferred、一次 `401` refresh、strict response parser、stable mappings、内存结果和 `close`。必须说明非法输入在取得 token 前失败、非空非法 Backend URI 同步配置失败、客户端不做 owner／membership 预查、不保存 PII，并给出 focused／全量 Flutter tests、`dart analyze`、Markdown link 和 evidence boundary；文档不证明 Dart adapter、Backend、PostgreSQL、production identity、部署、Drift、UI、Apple 或真人平台。 |
| `MANUAL-057` | 学习文档必须用零基础步骤说明 7O 的现有账号定向邀请与接受：current owner、opaque target selector、exact identity bridge、连续 168 小时 expiry、claim 字段、invitation selector／幂等／request lock、exact replay 与 drift、只建立 organization membership、固定锁序、稳定 SQLSTATE／Backend code、五字段 create／accept receipt、JSON／`no-store`、value-free immutable audit、账号去关联、recovery 与 purge family。必须说明首版没有 revoke、邮箱／未注册／分享链接／申请／审批，也不证明数据库、Backend、HTTP、邮件、生产身份、部署、Apple 或真人平台。 |
| `MANUAL-058` | 学习文档必须说明 7R 两个 raw POST route、create 两字段／accept 空 object、认证先于 query／path／store／body、generic verifier 与 7A 分离、actual-byte inclusive 1 MiB、UUID lowercase、两个 store method 与独立五字段 receipt、一次对应 0087 bridge、Promise gate、固定错误、non-enumeration 和 JSON／no-store。提供 unit／route／composition／runtime integration 命令，并区分本地 synthetic、数据库、production identity、部署、邮件、Flutter、UI 与真人平台证据。 |
| `MANUAL-059` | 学习文档必须说明 7S 的两操作 typed gateway、两个 immutable receipt／result、共用 failure enum、输入在 token 前校验、固定 route／body／headers、一次严格 401 刷新、相同请求重试、strict parser、UTC 毫秒与 168 小时、deferred／非法配置、client ownership、内存结果、同一 IdentitySession 与三类启动／关闭路径。提供 focused／完整 Flutter tests、配置变体、analyzer、格式与链接命令，明确不提供 UI、目录、投递或生产／真人平台证据。 |
| `MANUAL-060` | 学习文档必须说明 7T 的项目菜单创建入口、唯一原名称输入、Backend 资格边界、隐藏 UUID-v4、同意图重试、busy 防重、不确定结果冻结／放弃确认、明确拒绝后的编辑、仅对话框内存、身份失效后清理、十种错误与成功不切换上下文。提供 focused／完整 tests、analyzer、格式、生产边界与链接检查，说明 synthetic UI／视觉、六平台 build 与真实身份／运行时的区别。 |
| `MANUAL-061` | 学习文档必须说明 7U 的独立当前账号组织目录、projectless 与空列表、exact active identity、单次时间取样／查询快照、成员半开区间、deleted 排除、名称与 UUID 稳定顺序、只读 bridge／ACL、GET 与既有 POST 共存、认证优先与无 query／body、strict response／错误、无任意截断和读取后重新授权。提供 DB／Backend／runtime／Docker 验证命令，区分 synthetic 与生产、Flutter／UI、真实组织和真人平台。 |
| `MANUAL-062` | 学习文档必须说明 7V 的独立 Flutter directory gateway、不可修改列表、无 body GET、strict response、七类失败与单次 401、配置与 client ownership、App 三类关闭路径、项目菜单只读入口、开窗／显式刷新、刷新先清空、身份失效与迟到结果隔离、完整 UUID 和不切换项目。提供相关测试／分析／格式／边界／链接命令，并区分 synthetic UI、六平台 build 与生产、真实组织和真人平台。 |
| `MANUAL-063` | 学习文档必须区分 7W 的无下游 membership end 与完整组织退出，解释未排定结束、owner／项目历史／对象分配拒绝、锁后单次时间、旧 request 不结束重加入的新 membership、claim／audit／tombstone／去关联、exact identity 与 runtime ACL、strict HTTP 和稳定错误。提供 DB／Backend／并发／Docker 命令，明确没有级联撤权、缓存清除、Flutter 或生产证明。 |
| `MANUAL-064` | 学习文档必须说明 7X 的不可变 receipt／十类失败、输入先验、strict POST 与响应、单次 401 保留请求意图、receipt 不是当前成员状态、配置与 client ownership、同一 identity／gateway、三类 App close 及 focused／完整 Flutter 验证命令；明确没有 UI、UUID 生成、目录刷新、完整退出、缓存清除或生产证明。 |
| `MANUAL-065` | 学习文档说明 7Z 的明确选择与确认、匹配 workspace 预清、清除失败零 HTTP、其他缓存与锁保持、旧请求代次、原账号及 token／401 身份绑定、同窗口 UUID 重试与放弃确认、历史 receipt 与目录重读，以及 focused／完整 Flutter 验证命令；区分 synthetic 清除、完整组织退出与真实平台证据。 |
| `MANUAL-066` | 学习文档说明 7AA 仅绑定收件人的入组前预览、只读和非枚举边界、固定四字段与认证顺序、预览后资格可变、未知接受结果直接同 ID 重试、历史回执后重读目录、不切项目、会话立即失效及验证命令；区分 synthetic 与生产／真机证据。 |
| `MANUAL-067` | 学习文档说明 7AB 的请求意图与 bearer actor 区别、UI 丢弃结果的局限、token／HTTP／401 的登录连续性、同账号注销重登、close 和迟到异常；提供 focused／完整 Flutter 验证命令，说明不改变服务端权限且不重复未改的本地 DB 实验。 |
| `MANUAL-068` | 学习文档说明 7AC 中同步停止监听与异步清理的区别、最后身份检查后不再等待，以及 invitation 三操作和 self-leave 的 typed result 边界；提供定向回归命令，不把 synthetic 清理当生产网络取消或数据库回滚。 |
| `MANUAL-069` | 学习文档说明 7AE 的已知内部账号 UUID 前提、目录与 owner 权限区别、固定组织与幂等意图、不确定结果及放弃、历史回执、显式复制与手工交付、会话清理和验证命令；不声称已提供账号编号获取、邮件投递、生产或真人平台证据。 |
| `MANUAL-070` | 学习文档说明 7AF 如何从现有 trusted session context 显示并复制本人内部账号编号，以及编号、组织 UUID 与 invitation UUID 的区别。必须说明会话失效后隐藏、Clipboard 失败重试、无账号搜索或新网络接口，并区分 Widget synthetic 与真实设备、生产身份和实际投递证据。 |
| `MANUAL-071` | 学习文档说明 7AG 的 owner-only shareable link、最小预览、authenticated application、两个独立 family 与连续 168 小时期限、同 actor／link 首申请唯一性、四种 typed result、精确重放、锁后墙钟与固定锁序、稳定错误、value-free audit、最小 ACL、账号去关联、恢复期和全局清除顺序。必须明确本票只有文档，不实现数据库、Backend、Flutter、deep link、列表、profile、reject、revoke、通知、生产身份或真人平台。 |
| `MANUAL-072` | 学习文档说明 7AH／0092 已实现的 shareable link create／preview 边界、三个 SQL seam、claim／tombstone／audit、一次锁后墙钟、168 小时、精确重放、稳定错误、creator 去关联、只读预览、最小 ACL 和验证命令。必须明确 application／approval、purge、Backend、HTTP、Flutter、deep link、生产身份与真人平台仍未实现。 |
| `MANUAL-073` | 学习文档说明 7AI／0093 已实现的 application submit schema、approval-ready guard、六字段 receipt、独立 168 小时、同 actor／link 首申请唯一性、精确重放、稳定 conflict／forbidden、最小 ACL、零 membership 副作用和并发验证。必须区分 synthetic PostgreSQL、Backend、Flutter、生产身份与真人平台证据。 |
| `MANUAL-074` | 学习文档说明 7AJ／0094 已实现的 owner approval、五字段 receipt、普通 organization membership 原子写入、owner-first 非枚举、精确重放、申请人与恢复期边界、最小 ACL 和并发验证。必须明确没有 Backend、Flutter、申请列表、生产身份或真人平台证明。 |
| `MANUAL-075` | 学习文档说明 7AK 的 link create／preview raw route、generic exact identity、strict request／receipt、0092 bridge、稳定错误、1 MiB 边界、Promise gate、production composition 与 runtime integration。必须区分 synthetic Backend／PostgreSQL、Flutter、deep link、部署和真人平台证据。 |
| `MANUAL-076` | 学习文档说明 7AL 的 application submit／approve raw route、六／五字段 receipt、0093／0094 bridge、submit 168 小时、owner-first 非枚举、稳定错误、1 MiB 边界、Promise gate、production composition 与 runtime integration。必须明确没有 Flutter、申请列表、通知、部署或真人平台证明。 |
| `MANUAL-077` | 学习文档说明 7AM 的单一四操作 Flutter typed gateway、独立 receipt／result、输入先验、strict JSON／no-store response、两个 168 小时期限、稳定 failure、一次 401、连续身份 fence、deferred／配置与 client ownership。必须明确未接 App composition、UI、router、deep link、Drift、生产身份或真人平台。 |
| `MANUAL-078` | 学习文档说明 7AN 如何把 shareable join gateway 接入同一启动身份与三条关闭路径，并在“我的组织”用固定组织、客户端 UUID、同意图重试和显式复制创建 link。必须说明服务端判定 owner、历史 receipt 不是当前权限证明、只复制 opaque UUID、不拼分享 URL，并区分 Widget／Clipboard synthetic、CI、生产部署与真人平台证据。 |
| `MANUAL-079` | 学习文档说明 7AO 如何从“我的组织”输入 link UUID、读取最小 preview、明确提交固定 application UUID，并显式复制 application UUID 给 owner。必须说明申请不是 membership、preview 不提供组织搜索、稳定 conflict 与不确定结果的差异、会话 fence，以及 Widget／Clipboard synthetic、CI、生产部署与真人平台证据边界。 |
| `MANUAL-080` | 学习文档说明 7AP 如何从选定组织输入 application UUID、本地核对后明确批准，复用固定 organization／application 重试，并区分稳定拒绝与不确定结果。必须说明不读取申请人资料、服务端判断 current owner、历史回执不证明当前 membership、不授予项目或额外权限、会话 fence 和 synthetic／CI／生产证据边界。 |
| `MANUAL-081` | 学习文档说明 7AQ 如何用同组织成员关系 UUID 核对接收方、明确结束自己的 owner assignment，并用固定 request／workspace／target 重试。必须说明首次授权与 exact replay 的差异、历史回执不证明当前 owner、不改变其他 owner／项目权限、既有 gateway 接线与 ownership、会话 fence 和 synthetic／CI／生产证据边界。 |
| `MANUAL-082` | 学习文档说明 7AR 的独立 creation family、两字段 value-free immutable tombstone、同 request lock 下的冲突优先级、原 writer／identity bridge 保留及完整 Docker 验证命令。必须区分防重放存储与实际组织清除，不定义 deleted_at 的申请时间或期限，不新增 runtime 写入口或授权受控删除例外。 |
| `MANUAL-083` | 学习文档说明 7AS 四个既有组织窗口在高字号软键盘下的裁切机制、IME-only 留白和标题共用滚动区，保留字号／48px 触控目标及原请求语义。说明 307px 键盘／24px 安全区的中英文回归、原生 synthetic batch 和本地／CI／生产边界，不把截图当几何或真人辅助技术证明。 |
| `MANUAL-084` | 学习文档说明 7AT 的 owner 普通项目成员安排与管理权限提升的区别、exact identity 与不可信 selectors、nullable parent bound、历史 replay、七字段 row、原子 audit／claim、READ COMMITTED 和复用 0073 status fence。解释 value-free UUID 不是不可反查匿名数据、恢复／purge 尚未实现，以及文档验证的证据边界。 |
| `MANUAL-085` | 学习文档说明 7AU 的真实 writer／bridge、单一墙钟、nullable parent、overlap、历史 replay、RC-only、immutable／去关联和 runtime 最小 ACL；提供完整 Docker 命令并解释十二种独立会话的 advisory／PID 与 user-row-first transactionid 证据，区分局部 fixture、完整套件、CI 与生产。 |
| `MANUAL-086` | 学习文档说明 7AV 单次参数化 bridge、exact 七字段与 submitted selectors、identity 原值、canonical UUID／UTC 毫秒和显式 null parent end；解释 SQL 微秒区间的投影 ceiling、稳定脱敏错误与无 Auth／context 预查。给出 unit 与完整 Docker 命令，区分 fake、runtime integration、CI 与生产。 |
| `MANUAL-087` | 学习文档说明 7AW raw route 与 POST、认证／query／path／store／body 顺序、exact 两字段、共享实际字节上限和无新增 415、exact 七字段及显式 null、稳定 HTTP 分类、no-store、共享 pool 与单 statement 等待。区分 HTTP fake、composition、runtime 对账、CI 与生产。 |
| `MANUAL-088` | 学习文档说明 7AX 独立 assign API、七字段历史 receipt／nullable end、四 UUID 的本地 short-circuit、固定 HTTP path／body、严格 JSON／no-store／status／code、单次 401 同意图重试与身份 ABA／cleanup fence、deferred／配置／client ownership；给出 Flutter 命令并区分 fake、CI、生产与真人平台。 |
| `MANUAL-089` | 学习文档说明 7AY 固定组织／已知项目及 target parent、本地 review 与明确 submit、一次 request／unknown fixed retry、稳定失败与 session fences、历史七字段回执、未知退出和无 owner 预查；解释 shared composition close、目录不 reload／不切 current project、IME 留白／滚动及 widget／synthetic native／CI／生产边界。 |
| `MANUAL-090` | 学习文档说明 7AZ actual HTTP、fake verifier、真实 adapter／runtime role、单 statement 隐式提交和独立 PID observer；首次／replay 对账 selectors／SQL 时间及拒绝零写入，解释临时库 cleanup、不绕过 guard 和 HTTP／Docker／CI／生产边界。 |
| `MANUAL-091` | 学习文档说明 7BA link／submit／approve／assign 是独立操作，organization `0→0→1→1`／project `0→0→0→1`，approval parent 与 assignment target 相同、不授管理 capability；对账各 family committed claim／audit、SQL 微秒及稳定拒绝，区分 actual HTTP／Docker／CI 与生产。 |
| `MANUAL-092` | 学习文档区分 active／unended target、0084 null-ended owner grant 与包含约束、旧 containment failure／unavailable 和 0097 锁后 exact forbidden／零写入；解释 unchanged replay／双时间／锁／ACL、合法跨事务 ended-parent replay 及 Docker／CI／生产边界，不推导 owner future expiry。 |
| `MANUAL-093` | 学习文档区分锁后墙钟授权与immutable transaction写入时间，解释target parent start≤effective time、actor owner start<effective time及相等边界；两个精确锁等待actual implicit bridge回归、完整snapshot零副作用、fresh transaction成功、历史replay与Docker／CI／生产边界。 |
| `MANUAL-094` | 学习文档说明 owner 申请目录的单query授权、原pending定义、最早20项非完整队列、metadata-only root/item、SQL微秒与HTTP毫秒边界、读取零写入、shared gateway及选择后仍原渠道核对/明确批准；给出runtime/HTTP/Dart/Widget/Docker/restore检查与合成身份、生产和真人证据边界。 |
| `MANUAL-095` | 学习文档说明定向邀请接受后的五字段历史回执、membership UUID 与 UTC，区分历史接受和重新读取的当前组织状态；说明各关闭路径返回原 receipt、父目录重读一次、无重复接受、unknown 解消、账号隔离及小屏检查，不把合成原生截图写成生产身份或当前授权。 |
| `MANUAL-096` | 学习文档说明批准历史回执主动进入固定成员的普通项目安排、已知项目UUID与独立核对／提交、原手工目标入口、同一借用gateway、子窗关闭保留批准回执及无自动刷新／切项目；区分历史批准与安排时独立授权，说明request／unknown／会话边界和Widget／原生／CI证据等级。 |
| `MANUAL-097` | 学习文档说明共享 AppSession.close 结束事件流而不发送 invalid snapshot、七个组织窗口的原失效路径复用、旧目录／回执清理及迟到隔离；保留 unknown 与借用资源所有权，并区分真实 stream-close Widget、合成原生操作及生产身份／真人验收。 |
| `MANUAL-098` | 学习文档说明真实0098基线在reader不存在时用旧runtime writer提交pending application，仅0099升级后owner读取与原存储四字段逐字段相同、非owner精确拒绝、checksum跳过及完整业务快照不变；区分旧记录升级、空库fixture和生产升级。 |
| `MANUAL-099` | 学习文档说明真实0096基线用旧writer提交成功负责人交接，再仅升级0097/0098，保存五字段原receipt与完整业务快照；合法后续交接并结束旧parent后的精确replay、checksum幂等及零事实改写，与新建库fixture／当前schema恢复和生产升级证据区分。 |
| `MANUAL-100` | 学习文档说明真实App/Home经手工批准和待审批目录两路进入固定成员安排，逐层借用同一App-owned gateway/session、明确批准与安排的独立意图、子窗关闭保留父回执及App级资源所有权；区分生产UI的合成组合测试与生产Auth/RPC/数据库。 |
| `MANUAL-101` | 学习文档说明READ COMMITTED下全库count与旧baseline如何误报0086重放副作用、live namespace及parent-lineage断言范围、独立detached基准、精确PID/advisory等待下强制无关提交与自身写入反向检查；不把测试修复写成业务writer或权限变更。 |
| `MANUAL-102` | 学习文档说明现有离线PII探针的Android模拟器九种scenario、三个独立OS进程、断网的active-default-network确认、原始allowlist JSON与授权不续期；说明synthetic时间、撤权与删除失败注入、五scope清理及高字号多行按钮的完整小圆角／48dp边界，不改变真实身份、硬件安全或#161人工验收状态。 |
| `MANUAL-103` | 学习文档说明真实0094基线用旧writer提交组织创建claim，再仅升级0095；保存原五字段receipt，验证升级、精确replay与checksum重跑不改既有业务行，并区分空库fixture、当前schema恢复和生产升级。 |
| `MANUAL-104` | 学习文档说明真实0093基线用旧writer提交待审批申请，再仅升级0094；current owner批准原申请时只建立一个普通组织成员关系，并验证原receipt重放、checksum幂等与零额外授权。 |
| `MANUAL-105` | 学习文档说明真实0092基线用旧writer提交live分享链接，再仅升级0093；active non-member通过原链接提交独立申请，并验证两条168小时期限、原link lineage、精确replay、checksum幂等与零成员授权。 |
| `MANUAL-106` | 学习文档说明真实0087基线使用0084创建writer与原0086交接writer提交负责人交接，再仅升级0088；保存原五字段receipt、private function身份与完整业务快照，验证已失去owner身份的原actor仍可精确重放。说明它与0096→0098升级证明的差异，并区分合成Docker证据与生产升级。 |
| `MANUAL-107` | 学习文档说明真实0090基线用旧0087 runtime writer签发pending定向邀请，再仅升级0091；绑定target可预览原组织名称和expiry，升级、预览与checksum重跑均不改写业务事实。 |
| `MANUAL-108` | 学习文档说明真实0088基线用0084 runtime writer创建projectless组织，再仅升级0089；原actor目录返回旧workspace和canonical组织名，升级、读取与checksum重跑均不改写业务事实或增加项目授权。 |
| `MANUAL-109` | 学习文档说明真实0089基线用0084创建writer与0087定向邀请create／accept writers建立普通成员，再仅升级0090；升级不改旧业务事实，普通成员可取得四字段self-leave receipt并结束原membership。说明邀请与owner lineage保留、exact replay／checksum幂等、无下游关系前提，以及合成Docker证据不等于生产升级或Auth。 |
| `MANUAL-110` | 学习文档说明真实0095基线用0084／0092／0093／0094 runtime writers建立已批准普通成员，再仅升级0096。由于仓库没有组织项目创建writer，fixture直接建立唯一active项目。owner安排返回七字段receipt，只新增普通project membership。旧link／application／organization membership／owner lineage不变，且不授capability或对象分配。说明exact replay、checksum幂等和合成证据边界。 |
| `MANUAL-111` | 学习文档说明真实0091基线用0084 runtime writer创建旧组织，再仅升级0092。原owner创建并预览分享链接，五字段create receipt、四字段preview、claim和audit逐字段对齐；旧组织与owner lineage不变，且不增加项目、capability或对象分配。说明exact replay、checksum幂等和合成证据边界。 |
| `MANUAL-112` | 学习文档说明真实0086基线用0084 runtime writer创建旧组织，再仅升级0087。原owner向只建立active identity的target签发定向邀请，target接受后只取得普通组织membership；create／accept五字段receipts与claim、两条audit及membership逐字段对齐。说明接受后先重放accept、再重放create的exact replay、checksum幂等和合成证据边界。 |
| `MANUAL-113` | 学习文档说明真实0085基线用0084 runtime writer创建旧组织，再仅升级0086。因此时没有成员准入writer，fixture只为ORG-009前置条件直接建立一个target active membership，不代表生产准入、Auth、HTTP、邀请或批准证据。五字段transfer receipt与claim、audit、新旧owner assignments逐字段对齐，并说明失去owner身份后的exact replay和checksum幂等。 |
| `MANUAL-114` | 学习文档说明真实0082基线直接建立固定授权前置，通过既有0073 configuration writer启用6BO，并通过真实0075 release writer建立同lineage的approved_baseline与approved快照。在升级前用同writer停用6BO，再仅升级0083；十一字段value-free replacement receipt、authorization、claim、row和五字段lifecycle逐字段对齐。说明旧snapshot／release attempt／release-family claim字节不变、exact replay、checksum幂等，以及直接前置不代表生产Auth、HTTP或真人平台证据。 |
| `MANUAL-115` | 学习文档说明真实0081基线直接建立固定actor、organization／project memberships、release capability和UTC timezone前置，通过真实0062 interest release writer分事务建立approved_baseline与approved快照，再仅升级0082。两份17字段release receipt、snapshot、attempt、release-family claim和受保护period前置逐字段对齐；十一字段value-free replacement receipt、authorization、claim、row与五字段lifecycle逐字段一致。说明旧六行历史字节不变、exact replay、80+1 checksum幂等，以及直接前置不代表生产Auth、HTTP、组织准入或真人平台证据。 |
| `MANUAL-116` | 学习文档说明真实0079基线直接建立固定actor、organization／project memberships、release capability和UTC timezone前置，并用真实region-tree publish writer发布最小一国一城一边界。真实0057 current-city release writer分事务建立approved_baseline与approved快照，再仅升级0080。两份16字段release receipt、snapshot、attempt、release-family claim、target context、period、privacy、source和watermark逐字段对齐；十一字段value-free replacement receipt、authorization、claim、row与五字段lifecycle逐字段一致。说明旧六行历史字节不变、exact replay、78+1 checksum幂等，以及合成前置的证据边界。 |
| `MANUAL-117` | 学习文档说明真实0071基线直接建立固定actor、organization／project memberships、release capability、questionnaire和UTC timezone前置，并用真实region-tree publish writer发布最小一国一城一边界。两期resolved contact revisions共用固定source tree和source sequence；真实0068 original-region release writer分事务建立approved_baseline与approved快照，再仅升级0072。两份19字段release receipt、snapshot、attempt、release-family claim和protected report逐字段对齐；十一字段value-free replacement receipt、authorization、claim、row与五字段lifecycle一致。说明0／0→2／2、严格递增cutoff、旧六行历史字节不变、exact replay、70+1 checksum幂等和合成证据边界。 |
| `MANUAL-118` | 学习文档说明真实0066基线直接建立固定actor、organization／project memberships、release capability、questionnaire和UTC timezone前置，并为两个已完成期间各建10条voice contact。真实0031 trusted-v2 channel release writer分事务建立approved_baseline与approved快照，再仅升级0067。两份14字段release receipt、snapshot、delegated v1 attempt、v2 attempt和release-family claim逐字段对齐；十一字段value-free replacement receipt、authorization、row与五字段lifecycle一致。说明0067不创建replacement-family claim、旧八行历史字节不变、exact replay、65+1 checksum幂等和合成证据边界。 |
| `MANUAL-119` | 学习文档说明真实0001至0031基线精确31个migration、真实0029 timezone writer与0031 trusted-v2 writer建立`approved_baseline`，并保存旧snapshot、v1 attempt与v2 attempt三行。随后只应用0032；授权viewer成功读取返回精确七键且包含`protected_report`，只追加一条17列value-free audit。说明读取非幂等，现有0032 fixture覆盖重复读取与负例，旧历史与其他业务数据不变、31+1 checksum skip，以及合成DB证据不证明生产Auth、HTTP、runtime、真人平台或服务交付审计提交。 |
| `MANUAL-120` | 学习文档说明真实0001至0032基线精确32个migration，复用真实0029 timezone writer与0031 trusted-v2 writer建立旧snapshot，并让0032 private reader先留下旧value-free audit与固定external identity。随后只应用0033；runtime 通过 `SECURITY DEFINER`、`VOLATILE`、固定 `pg_catalog` search path 和最小ACL的 exact-identity bridge 读取同一旧报告，只新增第二条17列value-free audit，不建立用户、空间或项目。旧snapshot、v1／v2 attempt、external identity、旧audit与排除audit表后的业务dump保持不变；重复0001至0032与0033分别命中32+1 checksum skip。既有0033 fixture继续覆盖unknown／cross-project、legacy或不可信来源与release-only等负例；合成DB证据不证明生产Auth、HTTP、token、network、client delivery或真人数据。 |
| `MANUAL-121` | 学习文档说明真实0001至0034基线精确34个migration，复用真实0029 timezone writer、0031 trusted-v2 writer和0034 runtime context selector，建立旧channel snapshot、固定external identity与唯一current context。随后只应用0035；runtime按显式project列出一项六字段旧snapshot metadata，只新增一条12列value-free directory audit。说明目录逐次重新授权而不把context当作token，旧五行和排除新audit后的业务dump不变、34+1 checksum skip、最小ACL、既有负例与并发覆盖，以及合成DB证据边界；目录第一项不称current、latest或最新有效。 |
| `MANUAL-122` | 学习文档说明真实0001至0035基线精确35个migration，复用真实0029 timezone writer与0031 trusted-v2 writer建立旧channel release receipt、snapshot、v1／v2 attempt和固定external identity。随后只应用0036；runtime以同一exact issuer／subject、显式project和同一request UUID重新授权并精确返回旧14字段receipt，不新增attempt、snapshot、账号或个人上下文。说明近似subject（首尾空格）必须失败、bridge的exact identity与最小ACL、35+1 checksum skip，以及合成DB证据边界。 |
| `MANUAL-123` | 学习文档说明真实0001至0040基线精确40个migration，复用真实personal context与contact submit writer，按共享CSV建立7条accepted contacts。随后只应用0041；主UTC半开区间返回3场（兴趣0、3、4各一场、下中位3），窄区间返回2场（兴趣0、3各一场、下中位0）。说明0041的最小ACL、旧contacts／revisions／provenance／处理命令和完整data-only dump逐字不变、40+1 checksum skip，不重复既有空区间、跨项目与跨用户矩阵，并界定合成数据库证据边界。 |
| `MANUAL-124` | 学习文档说明真实0001至0043基线精确43个migration，复用真实personal bootstrap、promotion target、contact submit v3与retention writer，建立三条response level为0、4、NULL的current target links，并在旧库完成固定target的retention anonymize。随后只应用0044；runtime返回0至4五行分布，answered denominator为2、unanswered为1，旧匿名化对象按既定非PII link事实计入。说明0044的最小ACL、旧contacts／revisions／links／targets／retention action／匿名化事实和完整data-only dump逐字不变、43+1 checksum skip，不重复既有多关联、旧revision、作废、时间边界、空范围、跨scope、脱敏与ACL矩阵，并界定合成数据库证据边界。 |
| `MANUAL-125` | 学习文档说明真实0001至0048基线精确48个migration，复用真实personal bootstrap、promotion target、contact submit v3与0048 opt-in writer，建立同一project的yes、no、unknown三条current contact-target links，且接触早于enabled opt-in。随后只应用0049；runtime以exact issuer／subject、显式project、metric与UTC半开区间返回ready的1／1／2／1／5000结果，unknown只计unanswered，不进入分母，当前enabled可回看配置前旧期间。说明0049的最小ACL、旧contacts／revisions／links／project／opt-in versions和完整data-only dump逐字不变、48+1 checksum skip，不重复既有2/3舍入、NULL／拒答／N/A／零分母、旧revision、作废、项目／身份／期间、disabled与unconfigured矩阵，并界定合成数据库证据边界。 |
| `MANUAL-126` | 学习文档说明真实0001至0051基线实际50个migration且没有0050，复用真实0029 timezone writer、0031 trusted-v2 release writer与0033 runtime read path建立旧approved_baseline snapshot、v1／v2 attempts、固定identity、view grant和旧read audit。随后只应用0052；旧view-only读取仍成功并只追加既定read audit，新增独立export grant后runtime导出同一旧snapshot，四键export document中的`report`等于旧`protected_report`，UTC时间为毫秒格式。说明双capability、最小ACL、独立value-free export audit、旧数据保存、50+1 checksum skip、不重复0052既有矩阵，以及数据库证据不证明canonical UTF-8 bytes或生产交付。 |
| `MANUAL-127` | 学习文档说明真实0001至0056基线实际55个migration且没有0050，复用真实0029 timezone writer、0031 trusted-v2 writer与旧v1 writer建立同UUID的delegated v1／v2 attempts和另一UUID的v1-only legacy attempt。随后只应用0057；共享ledger精确回填两条channel claims，同UUID去重、v1-only保留、current-city为0，ledger实际只含`release_request_id`与`release_family_id`两个字段，不虚构时间事实。说明旧snapshot、attempts、旧行与业务dump保存、55+1 checksum replay不重复写入，既有0057 fixture继续覆盖schema／ACL／trigger／current-city／cross-family矩阵，以及合成数据库 staged proof不证明生产Auth、HTTP、token、network、部署或服务交付。 |
| `MANUAL-128` | 学习文档说明7CT的生命周期合同：任一current active owner可提交删除申请或在连续720小时恢复窗口内恢复；首次申请时间取数据库UTC，窗口为半开区间，恢复绑定当前opaque `deletion_request_id`以隔离跨周期迟到请求，状态转换、exact replay、drift conflict与不可延长deadline固定。恢复期冻结普通组织写入，只允许首次恢复writer及其claim／状态变更、live exact replay、既有管理报告读取和必要value-free access audit四类受控例外；普通目录隐藏，恢复目录仅向current owner开放。期满不可恢复，受控purge任一步失败都关闭且不留部分清除，只保留最小value-free tombstone。明确本票仅文档合同，#350 readiness不是实现证据，不证明DB、HTTP、Flutter、清除、备份或真人平台。 |
| `MANUAL-129` | 学习文档说明个人空间 CSV v1 的 `import_target_pii` 来源、UTF-8 文件与四列 header、500 行／1 MiB 上限、行校验、精确重复提示、明确另建、stale preview、整批原子写入、精确重放与 value-free 审计。它明确导入者只是 creator 和初始跟进者，不因导入生成接触、阶段或同意；文档合同不证明 parser、数据库、HTTP、Flutter、真实 PII 或部署。 |
| `MANUAL-130` | 学习文档说明个人空间 PII 导出 v1 的双 capability、workspace-wide active assignment 范围、15 分钟 `password` AMR、60 秒时钟偏差、固定 canonical JSON 与下载 headers。它说明失败关闭、不返回部分资料、value-free 审计、重试的新 event 和客户端内存交付边界。文档合同不证明数据库、Backend、Flutter、生产 AMR、真实 PII 或六平台交付。 |
| `MANUAL-131` | 学习文档说明个人空间 PII JSON 导出的服务端准备／审计、客户端内存 artifact 与 Web 浏览器下载请求的区别。第二次明确操作传递原始 bytes、固定 MIME 和文件名；失败重试不重新 GET 或新增审计，状态只表示“已请求下载”。Web 请求不证明保存，原生保存／分享和生产 Supabase password AMR 尚未验证。 |
| `MANUAL-132` | 学习文档说明个人空间疑似重复对象与可逆合并 v1：双 capability、同空间同类型的精确候选、15 分钟 opaque receipt、双对象上限、保留对象和逐字段来源、原事实保留、来源分开的项目关系、合并代次 writer 约束、全有或全无拆分、较早保留截止、到期双端匿名化和既有 PII 导出边界。它明确当前产品尚未实现候选目录、合并或拆分。 |
| `MANUAL-133` | 学习文档说明 0113 只提供调用方已知双 UUID 的 DB-only preview：单 command snapshot 绑定授权、revision、assignment、匹配信号和 retention 截止，签发 15 分钟 value-free receipt，并提供 private validator 与固定批量 cleanup。runtime 权限保持关闭；本票不证明候选发现、清理调度／60 分钟 SLA、Backend／HTTP／Flutter、active merge／split、生产授权或真实 PII。 |
| `MANUAL-134` | 学习文档说明 0114 的 private generation／member ledger、contact／项目关系事实代次绑定、caller 伪造拒绝和 activation／writer 串行化边界。它明确既有事实不回填，runtime 无 activation 权限，个人—机构、retention／assignment、receipt consumption、合并投影与 split 仍未交付。 |
| `MANUAL-135` | 学习文档说明 0115 为个人—机构关系与 revision 分别保存 person／institution generation binding；generation 固定单一 target type，因此两端只能都未绑定、仅一端绑定或分别绑定不同 generation。新关系和 created revision 使用创建时两端代次，ended revision 使用结束时两端代次，既有历史不回填。单端匿名化仅在目标自身为 active member 时失败关闭；若只有关系另一端为 active member，仍结束关系并记录该端代次。runtime 仍无 activation。该 7EA 记录之后，7EB／0116 已完成 renewal／policy fence；到期双端清除、独立 assignment end、receipt consumption、runtime merge、投影、split、Backend／Flutter／部署仍未交付。 |
| `MANUAL-136` | 学习文档说明 0116 不新建表，将新的 retention renewal 与 workspace policy update 纳入 0114 global fence；已完成 exact replay 只在 mutation advisory lock 后返回原结果，不要求 target 仍 active，也不进 fence。新 renewal 按 mutation lock、global fence、target row lock 顺序执行，等待后取时并重验；policy update 等待后重授权。current due 按当前 policy 动态重算，历史 retention event 的 `review_due_at` 不改。runtime activation 仍关闭；到期双端清除、独立 assignment end、receipt consumption、合并投影、split、Backend／HTTP／Flutter 与部署仍未交付。 |
| `MANUAL-137` | 学习文档说明 0117 private activation v2 原子消费 preview receipt、actor/request exact replay 可在 receipt cleanup 后返回原 generation、不同 request 不能重复消费同一 receipt，以及 activation／cleanup 的行锁与 `SKIP LOCKED` 线性化边界。明确 runtime activation 仍关闭；到期双端清除、独立 assignment end、runtime merge、合并投影、split、Backend／HTTP／Flutter 与部署仍未交付。 |
| `MANUAL-138` | 学习文档说明 0118 的 `app_data.end_personal_target_assignment_v1` 是未授权 runtime 的 DB-only writer：assignment UUID 精确幂等，value-free append-only event 固定为 `user_requested`，writer 按 fence→target→assignment 顺序复验并加锁；active merge member 结束最后 assignment 前必须先 split。文档记录 0117→0118 upgrade 对 target／assignment／retention／preview／generation／activation 的保留断言、同 assignment 双调用和 activation 两种锁顺序，并明确不证明 runtime、Backend／HTTP／Flutter、生产身份、部署或真实 PII。 |
| `MANUAL-139` | 学习文档说明 0119 DB-only known-source generation end 的授权、manifest、fence 与 target／assignment 锁序、value-free end event、原对象和五类事实及旧 binding 保留、精确 replay 与旧 generation 防复活；明确不提供完整 split、待分配事实、current-contact projection、runtime／Backend／HTTP／Flutter 或产品 active merge。 |
| `MANUAL-140` | 学习文档说明 0120 只提供当前个人 owner 手动结束单个已知来源 generation 的 DB-only 到期出口。说明以两端较早 current due 为准、复用既有双端匿名化、共享结束时间、operation／reason、精确 replay 和全有或全无边界；明确不提供 batch 预锁、dispatcher、scheduler、生产 60 分钟清理 SLA、runtime 或产品 active merge。 |
| `MANUAL-141` | 学习文档说明 0121 private、单 command snapshot 的已知来源合并投影。记录 v2 字段来源选择、NULL 不回退、两端当前项目关系与事实分别呈现、partner visibility 和返回后的失效边界；明确不改变普通目录或 PII export，不接应用层或缓存，也不开放产品 active merge。 |
| `MANUAL-142` | 学习文档说明 0122 private 授权读取器按原始 issuer／subject 精确映射 active app user 与个人 owner，复用两项 capability，并在一个 command 内调用 0121 一次且为两个返回来源各追加 `viewed` 审计。记录原子回滚、VOLATILE／STABLE 区别和最小 ACL；明确没有应用层接线或产品 active merge，也不证明生产用户可用或清理 SLA。 |
| `MANUAL-143` | 学习文档说明 0123 只向 runtime 开放两个 `app_data` 读取 bridge：STABLE 零写入的 personal owner／current project 资格读取，以及重新授权并调用 private 0122 的 VOLATILE 审计读取。记录最小 EXECUTE ACL、个人 current project 与管理分析导航分离、已知 generation 限定，以及 API 不开放普通目录合并、产品 active merge 或 UI。synthetic 证据不证明生产身份、真实 PII 或用户交付。 |
| `MANUAL-144` | 学习文档说明 7EJ 的独立 Flutter DTO、只读 gateway 与 headless controller：固定 0123 GET、严格解析与不可变结果、身份及 request fence、有限 401 重试、内存资格门禁和失效规则。记录借用资源所有权、无 `refreshContext()`、不接 UI／启动／缓存／writer，以及撤下内存引用不等于物理抹除。synthetic Flutter／HTTP 证据不证明生产身份、真实界面或部署。 |
| `MANUAL-145` | [学习文档](manual/08-promotion-target-directory-and-pii.md#0124-已知来源合并代次拆分预检issue-572)说明 0124 的 private STABLE 只读预检、v1／v2 支持、五类事实与七种 metadata variant、历史 revision／ended relationship 覆盖、原 fingerprint 与返回后漂移拒绝，以及 NULL merge binding 不等于来源未知。明确没有待分配存储、完整 split、runtime／Backend／HTTP／Flutter 接线、产品 active merge 或部署。 |
| `MANUAL-146` | 学习文档说明 0125 受控预检读取的 exact-identity／current-project 双重授权、两端原子 `viewed`、最小 runtime EXECUTE、固定 GET 与严格原生 plan parser。记录七种 metadata、跨项目历史、数据库原顺序与 opaque fingerprint、Flutter immutable DTO 和在途身份围栏；明确没有结果持有 controller、UI、完整 split、writer 或产品 active merge，审计不证明送达或持续授权。 |
| `MANUAL-147` | 学习文档说明独立只读 projection panel 的明确读取、controller／借用资源所有权、换代或依赖变化时退役、字段来源与 NULL 不回退、原对象分组和 Material 内容展开。记录无自动读取／refreshContext、无 App 入口或 writer、snapshot 与物理抹除的边界；不把该组件或 synthetic 渲染称为产品 active merge、生产授权或 native 设备认证。 |
| `MANUAL-148` | 学习文档说明受控 v2 代次目录的固定二十条 UUID 游标分页、失格省略和每实际 member 的 viewed 审计。记录个人在线双 capability 入口、显式目录读取／选择／资料读取、翻页或资格变化清除、App 资源所有权、零 bootstrap／修复及无持久缓存；不开放业务 merge／split 或生产部署。 |
| `MANUAL-149` | 学习文档说明合并期间新增待分配接触关联的 typed 业务存储、仅标识 ledger、私有登记与 metadata-only 预检。记录 live 精确重放、旧 end 防绕过、expiry 处置与全回滚，以及无最终分配／确认 writer、其他未知事实类型、runtime／HTTP／UI 或产品 active merge 的边界。 |
| `MANUAL-150` | 说明 0128 当前单项 pending 的私有原子确认、完整跨项目映射、原 v3 新 revision 写回、实际应用证据、payload 消费与终结重放；明确历史／多项／原 pair 既有关联整批拒绝、普通 writer 不变、权限封闭及非完整拆分的边界。 |
| `MANUAL-151` | 说明历史、多项 pending 与已有当前来源关联的私有处置预检、候选冲突、稳定顺序及覆盖 current revision／binding 的 metadata 指纹；明确不选赢家、不写回、不消费或结束代次，不改变 0128 限制或生产边界。 |
| `MANUAL-152` | 说明 0130 为每项历史 pending 追加实际应用、每个来源槽明确选择 current、全部回执 proof 后才结束并消费 payload。记录固定问卷版本、完整事实与原项目、完整预锁集合、三指纹、终结重放及失败全回滚；保留旧 0128 和普通 writer，不开放生产、runtime、Backend／HTTP／UI。 |
| `MANUAL-153` | 说明 0131 当前 owner 私有批量到期的固定候选、普通／双端单元、完整预锁和独立 child key；记录逐项子事务失败可见、系统错误整批回滚、实际清除证明及精确／空重放。保留旧普通接线，不接 runtime、Backend／HTTP／UI、scheduler 或生产部署。 |
| `MANUAL-154` | 说明 0132 仅为 0130 历史确认的首次与终结重放增加 READ COMMITTED 门禁，在授权、父锁和回执读取前拒绝其他隔离级别。保留原函数身份、权限、其余 body、全部旧业务数据和迁移校验值，不修改其他旧私有入口或普通 writer。 |
| `MANUAL-155` | 说明账号申请／恢复的独立 720 小时周期、私有接口、current-cycle 重放、原关系保留、全部组织治理锁与 sole-owner 拒绝。明确迁移不回填 pending 来源，未交付终结清除、外部 Auth、本地缓存或旧入口并发冻结，不把 synthetic PostgreSQL 通过称为完整账号删除。 |
| `MANUAL-156` | 说明历史贡献私有预览／确认的五字段 allowlist、15 分钟 revision 绑定、一份来源／目标副本、冻结重放、当前目标授权与固定锁序；明确来源引用、组织 purge/tombstone、统计未接入及非公开匿名边界。 |
| `MANUAL-157` | 说明期满账号历史贡献来源去关联的私有接口、exact pending cycle／deadline、两列引用闭包、预锁与晚到重试、原子 value-free completion 及精确重放；保留核心副本和个人事实，明确非账号 purge 或全部作者匿名化。 |
| `MANUAL-158` | 说明未知来源项目关系事件的私有登记、typed 载荷与仅标识 ledger、锁后授权／期限、live replay、metadata-only READ ONLY 预检、旧 split 门禁及原子到期清除；明确未交付分配／完整 split 或生产 active merge。 |
| `MANUAL-159` | 说明项目关系处置预检的完整拟议映射、两指纹、按 source／原项目的 pending／current 候选、canonical metadata 和 resolution fingerprint；解释单候选不授权、同值不合并，以及不写回／不保留资格的边界。 |
| `MANUAL-160` | 说明已有关系确认的完整分配与逐槽明确选择、历史 marker 和真实当前变化的区别、raw 值／原时间保留、三指纹、锁序、精确重放和 proof／end／消费原子性。缺关系和接触 pending 整批拒绝；不改普通 writer 或 initial revision 合同，不开放生产入口。 |
| `MANUAL-161` | 说明 other 原因历史匿名化后仅保留固定无业务占位详情，其余详情／备注仍为 NULL；区别已移除的原文与结构化原因事实。只修共享清除子句，不放宽必填 CHECK、改变身份／锁序／重放或增加生产入口。 |
| `MANUAL-162` | 说明显式项目进入与自动补关系、真实阶段 0 初始化与待分配历史／当前选择的区别；记录完整 acknowledgement、原／内部三指纹、有效原项目、初始化 provenance、固定锁序、原子失败和精确重放。旧 v1 与普通 writer 不变，接触 pending 仍拒绝，无生产、HTTP 或 UI。 |
| `MANUAL-163` | 说明混合只读预检的两份原生 nested 计划、共同 snapshot、完整拟议映射、known／两类 pending 指纹及四键复合指纹。只列候选，既不保留授权也不提供 mixed 确认；两类 confirmer 不能据此直接串联，旧单类合同与生产边界不变。 |
| `MANUAL-164` | 说明已有关系混合确认的两类完整映射与明确选择、四指纹、完整历史／current／nonpair 关系闭包、统一预锁与 READ COMMITTED 门禁。区分共同最终清单、两类原回执和最小共同 receipt，记录窄 proof／单次 end／两类消费原子性及后来编辑后的 metadata 重放；明确缺关系仍拒绝，无生产、runtime、HTTP 或 UI。 |
| `MANUAL-165` | 说明混合显式项目进入的精确 missing 槽确认、其他缺失关联拒绝、完整预锁与锁后重验。区分真实当前 rev1 行政进入和原 pending 历史，记录内部指纹重算、外层 origins／内层共同回执证明、整批回滚和 metadata 重放；明确普通 writer 不改，无生产、runtime、HTTP 或 UI。 |
| `MANUAL-166` | 说明旧受限单项 confirmer 的 READ COMMITTED 门禁、首次与终态重放的固定 0A000、旧事务快照不能重验当前授权的原因。记录三行精确插入、metadata 保留、真实旧回执升级与本片私有范围；不将限制推广到所有旧 writer。 |
| `MANUAL-167` | 说明已知来源代次直接结束和到期的 READ COMMITTED 要求，记录首次与终态重放的门禁位置、固定错误及两个原回执的升级验证。 |
| `MANUAL-168` | 说明 0117 私有 v2 激活的 READ COMMITTED 要求、首次与重放的检查位置，以及旧代次的升级和只读重放。 |
| `MANUAL-169` | 说明 0118 结束分配的 READ COMMITTED 要求、首次与重放的门禁位置、锁后撤权以及原回执的升级与只读重放。 |
| `MANUAL-170` | 说明 0114 旧版私有 v1 激活的 READ COMMITTED 门禁、等待代次锁时的账号删除竞态和旧代次保留验证。 |
| `MANUAL-171` | 说明 0113 私有双对象预览的 READ COMMITTED 门禁、已提交分配结束的旧快照回归和原收据保留。 |
| `MANUAL-172` | 说明 0127 私有接触暂存的 READ COMMITTED 门禁、锁后授权和原暂存 header／payload 保留。 |
| `MANUAL-173` | 说明 0122 私有授权投影的 READ COMMITTED 门禁、真实当前项目切换及原投影与双来源审计保留。 |
| `MANUAL-174` | 说明 0125 私有拆分预检与 0126 私有目录的 READ COMMITTED 门禁、各自校验顺序，以及原结果与查看审计保留。 |
| `MANUAL-175` | 说明推广对象保留期采用 UTC 日历月、首次续期保留最新基准、提前复核为连续 720 小时，历史续期回执不回填；记录 0152 真实升级与跨时区回归的数据库边界。 |
| `MANUAL-176` | 说明管理跟进意愿配置在锁后保存完整精度的授权参考时点；记录刚生效 grant 的真实 0153 复现、原 validator 校验及旧回执和权限保留边界。 |
| `MANUAL-177` | 说明私有管理跟进意愿配置的 READ COMMITTED 门禁、原输入校验顺序、已提交撤权的旧快照复现及历史版本和回执保留。 |
| `MANUAL-178` | 说明私有管理跟进意愿配置 reader 的 READ COMMITTED 门禁、原输入校验顺序、candidate bridge 的原权限与结果，以及撤权后旧快照拒绝和原文档保留。 |
| `MANUAL-179` | 说明疑似重复联系方式比较去除首尾 Unicode 空白与 BOM；记录真实 0156 漏报、原资料与已完成 CSV 回执保留，以及提示改变后旧 preview 的 stale 行为。 |
| `MANUAL-180` | 说明 CSV 新预览的 Unicode 首尾空白归一化、preview 版本绑定、旧完成回执精确重放及旧待确认回执的 stale 条件；记录真实 0157 普通导入和升级验证。 |
| `MANUAL-181` | 说明项目关系待分配新请求拒绝全 Unicode 空白备注／详情，检测位于原精确重放之后；记录真实 0158 普通 stage 回归、旧原文与回执保留及原漂移错误。 |
| `MANUAL-182` | 说明长 TEXT contact ID 的内部子命令键上限与 UTF-8 摘要后缀，记录真实 0159 索引超限回归；说明四条确认入口及共享应用、新旧键预锁与预占检查、旧完成回执零写重放和真实升级验证。 |
| `MANUAL-183` | 说明精确私有 contact identity map、四个 metadata 宽键与 choices→current FK 的替换，以及原 raw 唯一性、八个 ordinary FK 和旧字段保留。说明 null key 分配、显式错 key 拒绝、map 随 contacts 清理、真实 0160 升级及独立恢复的证据边界。 |
| `MANUAL-184` | 说明个人计划回拨午夜取第一次出现、两种 cycle helper 共用边界、三点 offset 采样及 gap 回退，当前 UTC 周期须包含 reference。记录 Havana 普通 save 的 SQL NULL 复现、Casey 三小时回拨、真实 0161 升级和旧 effective 时间不回写；明确旧异常读取／重放及整日跳过另行处理。 |

## 6. 领域数据模型与生命周期

### 6.1 核心逻辑实体

| 实体 | 所有权／作用域 | 关键不变量 |
| --- | --- | --- |
| `app_user` | 全平台内部身份 | 与外部 issuer／subject 分开，不携带全局权限等级 |
| `workspace` | 个人空间或组织 | 数据共享、对象所有权与跨空间隔离边界 |
| `project` | 一个 workspace | 接触、问卷、项目关系、计划和分析上下文 |
| `membership` + `capability` | 组织或项目 | 账号不等于成员，角色不等于数字权限 |
| `region_node` + `region_version` | 全平台 | 唯一父级、最小节点引用、版本化解析 |
| `contact_draft` | 创建者／项目 | 私有、多份、自动保存、固定问卷版本，不进统计 |
| `contact_session` | 空间／项目 | 一个互动场次一条，默认匿名，已提交后只追加修订 |
| `contact_attempt` | 空间／项目 | 无回应的直接联络，不伪装成接触 |
| `promotion_target` | 一个 workspace | 个人或机构，PII 集中存储，不跨空间自动识别 |
| `contact_target_link` | 一条接触 | 零对多关联，可选对象当次反应，不改变场次数 |
| `target_project_relation` | 对象 × 项目 | 长期阶段与生命周期，不从单次反应推断 |
| `person_institution_relation` | 一个 workspace | 多对多、六类性质、保留历史，不授权 |
| `questionnaire_version` + typed answers | 一个 project | 已发布版本不可变，值、状态与题型可验证 |
| `personal_plan` | 用户 × 项目 | 私人、可选周目标、版本化时区／起始日 |
| `metric_definition` + `report_snapshot` | 平台或项目 | 稳定版本口径、可复算快照和隐私状态 |
| `processed_command` + `change_feed` | Backend | 幂等结果、同步 cursor 与客户端变更 |
| `warehouse_outbox` | Backend | 只输出已批准、版本化、去身份化分析事实 |

实际表名可在实施 Issue 中细化，但不得用一张宽表重新把接触、对象 PII、关系阶段、个人反思、心率和问卷答案混在一起。

### 6.2 接触生命周期

```mermaid
stateDiagram-v2
    [*] --> Blank
    Blank --> Draft: 首次有意义输入
    Draft --> Draft: 事务性自动保存
    Draft --> Abandoned: 本人明确放弃
    Draft --> SubmittedLocal: 本地原子提交
    SubmittedLocal --> Accepted: Backend 接受
    SubmittedLocal --> SyncFailed: 可重试失败
    SyncFailed --> SubmittedLocal: 重试
    SubmittedLocal --> Conflict: 同字段并发修改
    Conflict --> SubmittedLocal: 明确解决后新 revision
    Accepted --> Accepted: 追加 revision
    Accepted --> Voided: 带原因作废
    Voided --> [*]
    Abandoned --> [*]
```

`SubmittedLocal` 已是本人的正式本地事实，可进入个人分析并显示未同步状态；只有 `Accepted` 才进入管理分析和服务端报告。

## 7. 系统架构和数据流

### 7.1 总体架构

```mermaid
flowchart LR
    subgraph Client["Flutter 六平台 App"]
        UI["Feature UI / ViewModel"]
        Domain["深业务模块"]
        SQLite["Drift / SQLite"]
        ClientOutbox["sync_outbox"]
        UI --> Domain --> SQLite --> ClientOutbox
    end

    Auth["Supabase Auth\nCognito 后备"]
    API["自有 HTTPS Backend API\n模块化单体"]
    PG["Supabase PostgreSQL\n首阶段"]
    ServerOutbox["warehouse_outbox"]
    DeId["去身份化／指标治理"]
    Warehouse["Snowflake-like warehouse\n未来可替换"]

    Domain --> Auth
    ClientOutbox -->|"HTTPS typed command + access token"| API
    API -->|"验证 token"| Auth
    API --> PG --> ServerOutbox --> DeId --> Warehouse
    PG -->|"change feed + opaque cursor"| API --> SQLite
```

### 7.2 强制边界

| ID | 需求 |
| --- | --- |
| `ARCH-001` | Flutter 使用 Drift／SQLite 作为离线事实、草稿、同步状态和个人即时查询的本地存储。 |
| `ARCH-002` | Flutter 只调用自有 HTTPS API，不直接读写 Supabase Data API 业务表、PostgreSQL 或 warehouse。 |
| `ARCH-003` | Backend 是按业务模块组织的模块化单体，负责 token 验证、身份映射、授权、校验、幂等、修订、审计、同步和隐私。 |
| `ARCH-004` | 首阶段业务数据库使用与 Supabase Auth 同一 project 的 Supabase PostgreSQL，但核心 schema 保持标准 PostgreSQL。 |
| `ARCH-005` | 正常 Backend 流量使用最小权限数据库角色；`service_role` 不得进入 Flutter，RLS 只是额外防线，不取代 Backend 授权。 |
| `ARCH-006` | PostgreSQL schema 的唯一权威来源是仓库内有序、可审阅的 `.sql` migration；不在生产 Dashboard 手工改 schema。 |
| `ARCH-007` | 业务事实、revision、audit、幂等结果、`change_feed` 和 `warehouse_outbox` 尽可能在同一 PostgreSQL transaction 中提交。 |
| `ARCH-008` | warehouse 只接收已批准的去身份化分析事实；不把 Auth schema、PII、精细位置、备注或整库 CDC 默认复制过去。 |
| `ARCH-009` | Backend 运行位置当前优先考虑 Cloud Run，但不进入业务合同；第一批不可丢失数据前执行 ADR-0097 的跨云／私网／HA／SLA／PITR 复审。 |
| `ARCH-010` | 定期使用 `pg_dump`／restore 在 stock PostgreSQL 或 Cloud SQL staging 执行恢复演练，确保托管商可替换。 |

### 7.3 同步协议

Outbox command envelope 至少包含：

```text
protocol_version
command_id / client_mutation_id
device_id
aggregate_id
base_revision
type
typed_payload
```

客户端不得把自报 `app_user_id`、角色或项目权限作为可信事实。服务端稳定结果为 `accepted`、`duplicate`、`conflict`、`rejected` 和 `forbidden`。Pull 使用不透明 server cursor，不用客户端时钟排序；客户端在一个 Drift transaction 内幂等应用 batch，成功后才推进 cursor。

首批 command 是 `contact.submit.v1`、`contact.revise.v1` 和 `contact.void.v1`。同一 `app_user_id + command_id` 重放必须返回原结果，不重复写入、计数或发布 warehouse 事实。

Outbox 采用 ADR-0098 的持久状态机。`ContactJournal` 在本地业务 transaction 中写入唯一 command；内部 `SyncEngine` 在 SQLite transaction 中领取并租赁待发送项，ACK 后更新稳定 command 结果。依 ADR-0100，pull cursor 只在整批远端变化本地落盘后推进。关键运行合同如下：

| 合同 | 规则 |
| --- | --- |
| 状态 | `pending`、`leased`、`needs_resolution`、`permanent_failure`、`completed` |
| 顺序与并行 | 同一 aggregate 同时最多一条租约并按创建顺序发送；其他 aggregate 可以继续 |
| 崩溃恢复 | 租约过期后可重新领取；Web 以持久租约保证单 drainer，tab 内存锁只作优化 |
| 结果 | accepted／duplicate 完成，conflict 待解决，rejected／forbidden 永久失败，超时／429／5xx 退避重试 |
| 确认与清理 | push result 与 command 状态原子确认；pull 事实与 cursor 原子确认；待解决项不自动清理 |
| 健康状态 | 只返回数量、最旧等待时长、最后成功时间和稳定错误码，不暴露 payload、PII 或自由文本 |

重试采用有上限的指数退避、jitter 和可信 `Retry-After`。服务端幂等仍是 ACK 丢失后重放的最终安全边界。

### 7.4 SQL 的三个学习层

| 层 | 用途 | 学习重点 |
| --- | --- | --- |
| Drift／SQLite | 草稿、本地原子提交、Outbox、个人即时查询 | transaction、JOIN、index、migration、NULL 与本地时间 |
| PostgreSQL | 共享事实、权限、revision、幂等、审计、管理分析 | constraint、recursive CTE、partial index、lock／isolation、隐私查询 |
| Warehouse SQL | 去身份化趋势和较大规模分析 | 分层模型、窗口函数、快照、延迟、隐私与对账 |

三层方言不强行共用一段 SQL，但必须共用指标定义和 synthetic fixture。有教学与统计价值的 SQLite JOIN／聚合放入按领域命名的 `.drift` 文件；PostgreSQL 使用有序 migration 和命名 `.sql` query，不让 ORM 隐藏重要 SQL。

## 8. Flutter 代码组织与变更灵活性

### 8.1 依赖方向

```text
Feature View / ViewModel
        ↓
窄的业务模块接口
        ↓
领域规则（不依赖 Flutter／Drift／认证 SDK）
        ↓
Drift、HTTP、Auth、Location、Notification 等 Adapter
```

| ID | 需求 |
| --- | --- |
| `CODE-001` | 代码按用户行为和 Feature 组织，不强制每个 Feature 复制四层目录。 |
| `CODE-002` | View 只负责布局、动画、简单显示与用户意图；Widget 不执行 SQL、HTTP、认证 SDK、权限或指标公式。 |
| `CODE-003` | ViewModel 只向 UI 暴露不可变 ViewState，不暴露 Drift row、HTTP DTO 或认证商 User。 |
| `CODE-004` | 深模块以少量完整行为作为公共接口，内部协调多表、事务、校验和失败；不为每张表建浅 Repository／DAO／UseCase 三件套。 |
| `CODE-005` | 只有确有生产／测试、跨平台或复杂外部失败需要替换时才建 Port，不为抽象而抽象。 |
| `CODE-006` | 新需求按最小可用垂直切片进入，只创建当前行为需要的表和模块；第二个真实重复场景后再抽取通用机制。 |
| `CODE-007` | 禁止继续扩张万能 `AppController`、万能 `ConversationRecord`、Widget 内统计和一个任意 JSON 包含所有业务语义。 |

### 8.2 首批深模块

| 模块 | 对外表达 | 内部隐藏 |
| --- | --- | --- |
| `AppSession` | 登录态、语言、主题、当前空间／项目、capabilities | 认证商、设置表、上下文恢复和路由输入 |
| `ContactJournal` | 自动保存、提交、修订、作废、观察记录／草稿状态 | 多表 SQL、revision、Outbox 原子性和错误分类 |
| `QuestionnaireCatalog` | 取得绑定版本、显示规则、验证、升级 | 八题型、五状态、兼容关系与不可变版本 |
| `TargetFollowUp` | 有权对象、接触关联、项目阶段、备注与后续事项 | PII 隔离、分配、关系历史、保留期与匿名化 |
| `PersonalPlan` | 提醒、周期、可选目标和私人差距 | 时区版本、设备 opt-in、补录重算 |
| `MetricRepository` | 返回带版本、单位和口径的 `MetricResult` | SQL、去重、分母／排除、隐私抑制和数据截止 |
| `ManualCatalog` | 目录、章节、版本、代码块和复制内容 | bundled Markdown、manifest、snippet 和在线／本地版本差异 |

`SyncEngine` 是内部深模块，独占领取、租约、ACK、退避、pull cursor 和错误分类。页面只观察“仅本机／同步中／失败／冲突／已同步”及不含 payload 的健康状态，不需理解 HTTP 或 Outbox 表结构。

### 8.3 七类固定测试接缝

“测试接缝”不是多造七层代码，而是在最容易出错的边界保留可替换入口：测试时可以把真实云服务、网络、时钟或设备能力换成能够稳定制造断网、过期、重复、冲突和拒绝的测试实现。

| ID | 接缝与必须证明的行为 |
| --- | --- |
| `TEST-001` | `ContactJournal` 使用真实测试 Drift，证明草稿、接触、revision、答案和 Outbox 的原子成功／失败。 |
| `TEST-002` | Identity fake／staging Adapter 与 Backend SQL 授权共同证明内部身份映射、membership、capability、对象分配、撤权和越权拒绝。 |
| `TEST-003` | Sync 的 HTTP／内存合同 Adapter 共同覆盖幂等、原子 claim／lease／ACK、过期租约、指数退避、离线重启、Web 单 drainer、乱序、部分失败、冲突、健康状态和旧 contract。 |
| `TEST-004` | Questionnaire 的 Flutter evaluator 与 Backend validator 对同一 fixture 运行八题型、五状态、显示规则、旧草稿和升级用例。 |
| `TEST-005` | Metric fixture 对账 Dart／SQLite、PostgreSQL 与未来 warehouse；`MetricResult` 固定来源层级、单位、分母、排除、时区、版本、截止、同步覆盖与隐私状态。 |
| `TEST-006` | Platform Capability／Policy 覆盖位置、持久化、认证、安全缓存、通知和后台同步的可用、拒绝、超时与降级。 |
| `TEST-007` | Database fixture 覆盖新库初始化、每次正式升级、关键 SQL、失败恢复和 forward-fix，不拿真实用户资料试 migration。 |
| `TEST-008` | 阶段变更共享 fixture `relationship_stage_changes_v1.csv` 由 Dart 与 PostgreSQL 独立重算；覆盖 actor、项目、UTC 边界、结束分配、排除项、上升／下降、重复关系和重复 revision，错误输入失败关闭。 |
| `TEST-009` | Dart／Drift synthetic fixture 覆盖一次时钟读取、相邻 UTC 边界、scope／排除项、half-up、正／负／零差、空分母、同一 Drift transaction 与共享 `dataCutoffUtc`，以及不可比较结果失败关闭。 |
| `TEST-010` | 管理报告浏览器 synthetic snapshot 覆盖中英文固定元数据、稳定 ID／version、16 格 displayed／suppressed 计数、`management-report-privacy-summary` Semantics、隐藏格不显示零，以及 320×568、200% 字号无溢出；`AppStrings` 同时验证中英文边界文案。 |
| `TEST-011` | 固定匿名管理报告文件导出使用共享 synthetic snapshot 和 canonical JSON golden fixture；覆盖双 capability 授权、可信 provenance、16 格顺序、`suppressed = null`、稳定字节、独立不可变导出审计和无 PII／贡献者／地点字段。 |
| `TEST-012` | Flutter 导出 gateway 使用 canonical UTF-8 golden bytes；覆盖固定请求／响应头、一次 `401` 刷新、稳定错误、Content-Length、key 顺序、目录摘要绑定、16 格、`displayed >= 10`、`suppressed = null`、额外字段和非 canonical 响应失败关闭。 |
| `TEST-013` | Web 下载 delivery、管理报告状态机和 Widget 覆盖两阶段操作、原始 artifact 透传、非 Web unavailable、重复点击、delivery 重试不重复导出、迟到响应和页面离开清理，以及中英文 live semantics、320×568 和 200% 字号；Web build 验证条件导入，真实浏览器证据单独记录。 |
| `TEST-014` | 规范区域跨版本映射 fixture 覆盖已发布树与精确指纹、未知节点、草稿树、同版本、幂等、request 漂移、冲突目标、追加不可变、最小权限和缺失映射；确定性双事务测试证明同一来源到同一目标版本至多提交一个目标，完整 Docker 套件在恢复库只重跑 check 和 fixture。 |
| `TEST-015` | 私有区域归属 resolver fixture 覆盖 original 精确来源、current 显式目标树、坐标唯一／零命中／同链嵌套／跨链歧义／同深度歧义、region-only 同版本与 6AK 映射、错误指纹、草稿或未知树、`not_reportable` 状态、无敏感输出和最小权限；完整 Docker 套件在恢复库只重跑 check 和 fixture。 |
| `TEST-016` | 6AM fixture 覆盖无历史、publication 在 cutoff 前／等于／之后、两次切换、migration baseline 观察下界前／等于／之后、草稿、缺失 release、指纹或发布时间不一致、稳定 blocked 状态、无敏感输出和最小权限；publication-first 与 resolver-first 并发脚本证明共享锁线性化。恢复库只重跑 check 和 fixture。 |
| `TEST-017` | 6AN fixture 覆盖固定请求、两完整期间、全城市网格、空格、三项 primary 阈值、单一／多个隐藏、互补隐藏、稳定排序和 watermark；current 坐标、同版本 region-only、6AK mapping、无 mapping、歧义、pending、N/A、不完整或缺失来源及嵌套城市均有失败关闭证据。publication-first 与 report-first 并发脚本证明组合仍使用 6AM 锁；恢复库只重跑 check 和 fixture。 |
| `TEST-018` | 6AO fixture 覆盖完整 6AN validator／pair 字段、completed／unavailable、额外字段、错误 identity、错误 tuple、缺失／重复／乱序网格、首个唯一 baseline、前一 snapshot 链接、相同 request 与上下文精确幂等、跨区域／渠道 release family 的 request UUID 冲突、稳定滚动发布、same／earlier cutoff、无共享期间、共享值／隐私变化、定义／期间／网格／target tuple／时区 revision 漂移、并发发布和 value-free blocked attempt；blocked 记录不含 protected document、cells、来源、贡献者、隐藏前值或 PII，snapshot／attempt／request claim UPDATE／DELETE、固定 reason allowlist、最小权限和旧渠道回归均有证据。还要检查 `release_management_reports`、通用 snapshot storage 复用、区域 provenance 与渠道 v2/read/directory/export 隔离和 checksum。dump／restore 后，恢复库只重跑 check 和 fixture。 |
| `TEST-019` | 6AP fixture 覆盖 approved／approved_baseline 与 current-city family claim、`reason_codes = []`、reporting time zone／cutoff／previous snapshot 对齐、再次 current-city validator、固定 protected grid 与 `suppressed = null`、unknown／cross-project／legacy channel／untrusted provenance 失败关闭、撤权和不可变 value-free read audit。并发脚本覆盖 read-first 与 revoke-first 的锁线性化；checksum 在源库验证，dump／restore 后的恢复库只重跑 check 和 fixture。 |
| `TEST-020` | 6AQ fixture 覆盖 exact issuer／subject、active／停用／未知 identity、trim 不映射、显式 project／snapshot、0058 private bridge、runtime ACL、owner 对齐、固定 root／period／target／cell keys、两期间 city grid 和 rejected extra fields。真实 PostgreSQL adapter integration 自建数据并回滚；Docker runner 运行 migration、check、fixture、integration、并发、checksum 和 dump／restore。 |
| `TEST-021` | 6AR handler 覆盖认证先于 UUID／query／GET body／store、401／400／403／404／409／503 稳定映射、未知 SQLSTATE 不泄漏、adapter Promise gate 和固定 route；route 覆盖 method、path、transfer-encoding body 与 no-store；production entry 只组合 6AQ adapter。 |
| `TEST-022` | 6AS 覆盖 current-city provenance 过滤、approved／approved_baseline、legacy／blocked／unavailable／tuple 漂移、精确 identity、授权撤权、跨项目、空目录、20 项上限、稳定排序、value-free audit、不可改删、runtime ACL、checksum、dump／restore、真实 PostgreSQL adapter parser，以及 HTTP 认证顺序、固定 collection route、query／GET body、错误脱敏、Promise gate 和 no-store。 |
| `TEST-023` | 6AT Flutter typed gateway 使用 synthetic HTTP 与 fake `IdentitySession` 覆盖目录／详情固定 path、显式 project／snapshot、无 query／GET body、Bearer 注入、一次 401 刷新、strict parser、目录排序与空结果、第一项不代表 current/latest、详情 project 对齐、错误映射、PII／额外字段拒绝、timeout、gateway close 和 no-store；不以此声称 UI、Drift、离线、导出或真实平台证据。 |
| `TEST-024` | 6AU ViewModel、Widget 和 composition 测试覆盖显式管理项目、视图选择、空目录、不自动选第一项、详情返回与焦点恢复、项目／视图切换、逐阶段重试、迟到响应、dispose、稳定错误、displayed／suppressed 语义、320×568 和 200% 字号；build smoke 不冒充真实平台 runtime 证据。 |
| `TEST-025` | 6AV Dart 与 PostgreSQL 对同一无 PII synthetic fixture 对账 `previous/current × 0..4` 十格、完整顺序、count-only、边界 `10`／三人／`50%`、`9`／两人／`6/10`、期间整体闭包、跨期间独立判断、跨报告相减反例、截止点／半开周边界、草稿／尝试／作废／其他项目排除、畸形输入、最小权限、checksum 和 dump／restore；通过不声称 HTTP、Flutter、真人平台或真机证据。 |
| `TEST-026` | 6AW fixture 覆盖符合 6AV 完整受保护文档合同的十格、unavailable、额外字段、错误 report／metric／dimension／统计单位／fingerprint／privacy／source scope、缺失／重复／乱序网格、`displayed`／`suppressed` 值语义、唯一 baseline、相同 request 精确幂等、稳定滚动、same／earlier cutoff、无共享期间、共享期间内的兴趣格值／隐私变化、定义／period definition／boundary／网格／query／privacy／source／时区 revision 漂移、期间整体隐藏和跨报告相减反例；并发覆盖同 request、不同 request、baseline、previous pointer 和跨 family claim 冲突。另检查 value-free blocked attempt、snapshot／attempt／claim 不可 UPDATE／DELETE、owner／`SECURITY DEFINER`／固定 `search_path`、最小 ACL、release writer 之外角色拒绝、旧 channel／current-city／6AV 回归、checksum、dump／restore。通过不声称 HTTP、Flutter、生产发布、真人平台或真机证据。 |
| `TEST-027` | 6AX fixture 覆盖合法与重复读取、完整十格 validator、approved／approved_baseline、0062 claim／attempt／snapshot 对齐、unknown／cross-project 的 `not_found`、same-project channel／current-city／legacy／blocked／缺失或漂移 provenance 的 `untrusted_provenance`、`suppressed = null`、额外敏感字段、active／撤权／过期／release-only／无项目成员和 value-free audit。检查必须拒绝 audit UPDATE／DELETE，固定 owner／`SECURITY DEFINER`／`search_path` 和最小 ACL；并发覆盖 read-first／revoke-first。完整 Docker 在源库自动发现 0063 migration、check、fixture 和并发脚本，并验证 checksum；dump／restore 后，恢复库只重跑 check 和 fixture，不重新执行 migration，也不重跑会提交测试行的并发脚本；旧 channel、current-city、6AV 和 6AW 回归继续通过。通过不声称 runtime、HTTP、Flutter、导出、真人平台或真机证据。 |
| `TEST-028` | 6AY 检查 0064 bridge 的 exact issuer／subject、active／停用／未知 identity、trim 不映射、显式 project／snapshot、0063 private call、owner、`SECURITY DEFINER`、固定 `search_path` 和最小 ACL。Backend unit test 必须证明一次固定 SQL、参数顺序、`42501` 窄映射、strict root／report parser、十格顺序、`suppressed = null`、extra key／PII／错误 project 拒绝和 `not_found`／`untrusted_provenance` 无正文；真实 PostgreSQL integration 自建数据并回滚。Docker runner 运行 migration、check、fixture、八条 Backend integration、既有 0063 并发、checksum 和 dump／restore；restore 只重跑 check 和 fixture，不重新执行 migration，也不重跑会提交 synthetic 行的并发脚本。通过不声称 HTTP、Flutter、导出、生产身份或真人平台证据。 |
| `TEST-029` | 6AZ handler／route／composition 测试覆盖认证先于 UUID、query、GET body 和 store，固定 route 与 GET 方法，200、401、400、403、404、409、503 映射，未知 SQLSTATE 脱敏，adapter Promise gate，value-free `access_event_id` 和 `no-store`。测试必须证明 production entry 只复用 6AY store，不调用 `SessionContext`、通用 reader、current-city reader 或 private schema。既有 6AY PostgreSQL Docker suite 继续运行；6AZ 不新增数据库 fixture 或 migration。 |
| `TEST-030` | 6BA SQL check／fixture／并发／adapter integration／HTTP route／composition 测试覆盖 exact identity、授权撤权、approved interest provenance、channel/current-city/legacy/blocked/跨项目/drift 排除、空目录、20 项上限、固定降序、strict metadata parser、value-free audit、不可改删、runtime ACL、认证顺序、GET body、Promise gate、错误脱敏和 `no-store`。Docker 在源库验证 checksum；dump／restore 后，恢复库只重跑 check 和 fixture，不重新执行 migration，也不重跑提交 synthetic 行的并发脚本；通过不声称 Flutter、导出、缓存、离线、生产身份或真人平台证据。 |
| `TEST-031` | 6BB Flutter synthetic HTTP／fake `IdentitySession` 测试覆盖两个固定 path、显式 project／snapshot、无 query／GET body、Bearer、一次 `401` 刷新、严格目录与十格详情 parser、20 项和服务端排序、空目录、首项无 current／latest 语义、项目／快照绑定、PII／额外字段拒绝、稳定错误、`no-store`、timeout、网络失败和 `close`。通过只证明 Dart transport 与内存边界，不声称 DB／Backend 授权、UI、Drift、缓存、离线、导出、生产身份或六平台运行时。 |
| `TEST-032` | 6BC ViewModel／Widget／browser／composition 测试覆盖三个互斥 report family、channel 默认、interest 明确启用、`ManagementAnalysisContext` project 来源、空目录、显式 summary、十格 displayed／suppressed、分阶段 retry、项目／family／返回／dispose 的迟到响应隔离、稳定错误、heading／live region、320×568、200% 字号、键盘／焦点恢复以及 gateway 构造／传递／关闭。通过只证明 Flutter consumer 与可访问性模拟路径，不声称 Backend／DB 授权、离线、导出或真机运行时。 |
| `TEST-033` | 6BD SQL check／fixture／并发测试覆盖原始来源 release／指纹／节点／唯一城市父链、单一来源树、混合树失败关闭、missing／drift／`not_reportable`、current／mapping／名称猜测排除、两个完整期间、全部城市网格、`k=10`／三位／半数边界、期间独立判断、互补隐藏、`displayed`／`suppressed` 合同、无敏感输出、最小 ACL 和旧 6AN 回归；Docker 在源库验证 checksum；dump／restore 后，恢复库只重跑 check 和 fixture，不重新执行 migration，也不重跑提交 synthetic 行的并发脚本。通过不声称 runtime、HTTP、Flutter、导出、任意 as-of、生产身份或真人平台证据。 |
| `TEST-034` | 6BE 的 0067 structural check／fixture／并发测试覆盖两份同项目 6J trusted-v2 渠道快照、同 report／version／query／时区／lineage、后续 cutoff／发布时间、登记原因 allowlist（`late_accepted_data`、`contact_revision`、`contact_void`）、链式 replacement、active／superseded 生命周期查询、同 request 精确幂等、载荷漂移、跨项目／current-city／interest／legacy／blocked／未知来源、stale head、倒序、自链接、分叉、循环、旧快照字节不变、value-free 结果、追加不可变、最小 ACL、锁后授权撤回和竞争登记。Docker 在源库验证 checksum；dump／restore 后，恢复库只重跑 check 和 fixture，不重新执行 migration，也不重跑会提交 synthetic 行的并发脚本；通过不声称新快照生成、定义修正或跨版本取代、既有目录／读取／HTTP／导出／Flutter、删除／retention 或生产／真人平台证据。 |
| `TEST-035` | 6BF 只运行文档格式、链接和一致性检查，不新增数据库行为测试。未来 Slice 7 的删除实现必须覆盖恢复期前后、期限内恢复、重复请求、授权撤回、账号删除保留组织历史、全部 report family、replacement 链、清除失败、最小删除审计和恢复副本。测试报告必须区分访问门禁、清除资格、在线物理清除和生产备份清除，不用低层级证据替代高层级结论。 |
| `TEST-036` | 6BG 的 0068 structural check／fixture／并发测试覆盖 original 6BD document validator、独立 writer role／RLS、request claim family、授权与时区 revision、唯一 baseline、后续 cutoff、previous／compared pointer、source tree tuple 不变、source watermark 不回退、same／earlier cutoff、无共享期间、共享 displayed／privacy 变化、来源不可用、跨项目／跨 family claim、授权有效时的同 request 精确幂等、身份漂移、旧 snapshot 字节不变、value-free blocked attempt、追加不可变、并发 successor、撤权锁顺序、checksum 和 dump／restore。Docker 恢复库只重跑 check 和 fixture，不重新执行 migration，也不重跑提交 synthetic 行的并发脚本；通过不声称 authorized read、runtime、HTTP、Flutter、导出、删除、生产备份或真人平台证据。 |
| `TEST-037` | 6BH 的 0069 structural check／fixture／并发测试覆盖合法 baseline／successor 与重复读取、完整 original city grid、`suppressed = null`、0068 approved claim／attempt／snapshot／时区 revision／cutoff／previous pointer／source watermark／source tree tuple 对齐、unknown／cross-project 的 `not_found`、same-project channel／current-city／interest／legacy／blocked／missing／drift provenance 的 `untrusted_provenance`、active／撤权／过期／release-only／无成员／inactive project 和 value-free audit。检查必须拒绝 audit UPDATE／DELETE，固定 owner／`SECURITY DEFINER`／`search_path` 和最小 ACL；并发覆盖 read-first／revoke-first。完整 Docker 在源库自动发现 0069 migration、check、fixture 和并发脚本，并验证 checksum；dump／restore 后，恢复库只重跑 check 和 fixture，不重新执行 migration，也不重跑提交 synthetic 行的并发脚本；通过不声称 runtime、HTTP、Flutter、目录、导出、删除、生产身份或真人平台证据。 |
| `TEST-038` | 6BI 的 0070 structural check／rollback fixture／Backend unit 与 PostgreSQL integration 测试覆盖 exact issuer／subject、active／停用／未知 identity、trim 不映射、显式 project／snapshot、一次固定 SQL、0069 private call、owner、`SECURITY DEFINER`、固定 `search_path` 和最小 runtime ACL。strict parser 必须覆盖固定 envelope、17 个 original-region report keys、project／snapshot 绑定、selected source tree tuple、两期完整城市网格、连续 `cell_order`、安全整数、`suppressed = null`、额外字段／PII／其他 report family 拒绝和 `not_found`／`untrusted_provenance` 无正文；adapter 只窄映射 `42501`，未知 SQLSTATE 失败关闭。Docker 自动发现 0070 migration、check、fixture 和 integration，继续运行 0069 并发、checksum 和 dump／restore；restore 只重跑 check／fixture，不重新执行 migration。通过不声称 HTTP、Flutter、目录、导出、生产身份或真人平台证据。 |
| `TEST-039` | 6BJ handler、route 和 production composition 测试覆盖固定 GET path、wrong method、query、GET body 的 `Content-Length` 与 `Transfer-Encoding` 两种声明、认证先于 malformed UUID／query／body／store、verified identity／显式 project／snapshot 传递、Promise gate、`401`／`400`／`403`／`404`／`409`／`503` 映射、未知 adapter／SQLSTATE／parser 错误脱敏、`404`／`409` value-free `access_event_id`、成功三字段 wire、所有结果的 JSON／`no-store` 和只注入 6BI Postgres store。测试不得调用 generic、current-city、interest store、`SessionContext` 或 `app_private`；本切片不新增 DB migration、check、fixture、PostgreSQL integration 或并发脚本。通过不声称 DB、Flutter、导出、缓存、离线、生产身份或六平台真人证据。 |
| `TEST-040` | 6BK 的 0071 check／fixture／并发／runtime integration 和 Backend unit／route／composition 测试覆盖 exact identity、授权撤回、可信 original-region provenance、foreign family／legacy／blocked／跨项目／drift 排除、空目录、20 项上限、固定降序、strict metadata parser、value-free audit、不可改删、最小 runtime ACL、认证顺序、GET body、Promise gate、错误脱敏和 `no-store`。Docker 在源库验证 checksum；dump／restore 后，恢复库只重跑 check 和 fixture，不重新执行 migration，也不重跑会提交 synthetic 行的并发脚本。通过不声称 Flutter、导出、缓存、离线、生产身份或真人平台证据。 |
| `TEST-041` | 6BL Flutter synthetic HTTP／fake `IdentitySession` 测试覆盖两个固定 path、canonical project／snapshot、无 query／GET body、Bearer、一次 `401`、严格三字段目录／详情 root、六字段摘要、20 项上限、无重复、固定排序、空目录、显式 summary、17-key original report、source tree tuple、两期完整城市网格、连续 cell order、安全整数、`suppressed = null`、额外字段／PII 拒绝、JSON／`no-store`、稳定 HTTP／identity／timeout／network failure、不可变集合和 `close`。通过只证明 Dart transport 与内存边界，不声称 Backend／DB 授权、UI、缓存、离线、导出、生产身份或六平台真人运行时。 |
| `TEST-042` | 6BM ViewModel／Widget／browser／composition 测试覆盖四个互斥 report family、channel 默认、original-region 明确启用、`ManagementAnalysisContext` project 来源、空目录、显式 summary、source-tree context、完整城市格、displayed／suppressed、分阶段 retry、项目／family／返回／dispose 的迟到响应隔离、稳定错误、heading／live region、320×568、200% 字号、键盘／焦点恢复以及 gateway 构造／传递／关闭。通过只证明 Flutter consumer 与可访问性模拟路径，不声称 Backend／DB 授权、离线、导出或真人运行时。 |
| `TEST-043` | 6BN 的 0072 structural check／rollback fixture／并发测试覆盖合法同项目 original-region 快照、共享 request UUID ledger 中的独立 replacement family claim、release／replacement UUID 双向互斥、专用 provenance、同 source-tree tuple、后续 cutoff／发布时间、原因 allowlist、active／superseded 查询、同 request 精确幂等、载荷漂移、跨项目／跨 family／legacy／blocked／drift、same／earlier cutoff、倒序、自链接、分叉、循环、stale head、旧快照字节不变、value-free 结果、锁后授权撤回、最小 ACL、checksum 和 dump／restore。通过只证明 synthetic DB-only replacement ledger，不声称新快照生成、其他 report family、分析定义／跨版本更正、runtime、HTTP、Flutter、目录、导出、删除、retention、生产身份或真人平台证据。 |
| `TEST-044` | 6BO 的 0073 structural check／rollback fixture／并发测试覆盖组织项目与个人项目隔离、`release_management_reports` caller、membership／capability 重新授权、启用／停用、追加式版本、精确幂等、payload 漂移、过期版本、撤权锁顺序、并发双写、直接 UPDATE／DELETE、value-free 输出、无 contact／report 读取、最小 ACL、checksum 和 dump／restore。通过只证明 synthetic DB-only 配置合同，不声称比例候选、报告、runtime、HTTP、Flutter、统计或披露安全证据。 |
| `TEST-045` | 6BP 的 0074 structural check、rollback fixture 和并发测试必须覆盖 contract／allowlist、专用 closed role、owner、`SECURITY DEFINER`、固定 search path、列级 ACL、无 `PUBLIC` execute、yes/no 边界 `N=10`／三位／`M=5/10` 与 `N=9`／两位／`M=6/10`、单类不安全、分母为零、coverage 独立保护、两个期间独立隐藏、not_enabled／suppressed、候选集排除、value-free 输出、personal／unknown／cross-project／archive／revoke／disable 负例、左右半开边界、checksum、dump／restore 和 restore role。并发必须覆盖 candidate-first 与 disable／capability revoke／membership revoke／project archive-first；通过只证明 synthetic PostgreSQL DB-only candidate contract。 |
| `TEST-046` | 6BQ 的 0075 structural check、rollback fixture 和并发测试必须覆盖 strict protected-document validator、唯一 baseline、successor／predecessor、suppressed 安全发布、not-enabled value-free blocked、exact idempotency、payload drift、cross-project／cross-family claim、same／earlier cutoff、无共享期间、ratio／coverage 显示值和 privacy transition、时区 revision 与 watermark 漂移、snapshot／attempt／claim 不可改删、RLS／最小 ACL、restore role、checksum 和 dump／restore。并发必须覆盖同 request、同 lineage，以及 release 与 opt-in disable、capability revoke、project archive 的两种锁顺序。通过只证明 synthetic PostgreSQL DB-only snapshot release contract。 |
| `TEST-047` | 6BR 的 0076 structural check、rollback fixture 和并发测试必须覆盖合法 baseline／successor、重复读取、完整 protected document、`suppressed = null`、0075 approved claim／attempt／snapshot／时区 revision／cutoff／previous pointer／source watermark 对齐、unknown／cross-project 的 `not_found`、same-project channel／current-city／interest／original-region／legacy／blocked／missing／drift provenance 的 `untrusted_provenance`、active／撤权／过期／release-only／无成员／inactive project 和 value-free audit。检查必须拒绝 audit UPDATE／DELETE，固定 owner／`SECURITY DEFINER`／`search_path` 和最小 ACL；并发覆盖 read-first／revoke-first。完整 Docker 在源库自动发现 0076 migration、check、fixture 和并发脚本，并验证 checksum；dump／restore 后，恢复库只重跑 check 和 fixture，不重跑提交 synthetic 行的并发脚本；通过不声称 runtime、HTTP、Backend、目录、Flutter、导出、删除、生产身份或真人平台证据。 |
| `TEST-048` | 6BS 的 0077 structural check、rollback fixture、Backend unit 和 PostgreSQL integration 必须覆盖 exact active identity、空白变体、unknown／inactive／release-only、参数边界、单一 0076 private-reader 调用、重复 value-free audit、`completed`／`not_found`／`untrusted_provenance`、固定 envelope、17-key consent-ratio report、两个 period result、ratio／coverage、连续顺序、安全整数、`suppressed = null`、额外字段／其他 family／PII 拒绝、只映射 SQLSTATE `42501`、owner／`SECURITY DEFINER`／`VOLATILE`／固定 search path 和最小 runtime ACL。Docker 自动发现 0077 migration／check／fixture，显式运行 integration，并继续运行 0076 read／revoke 并发、checksum 和 dump／restore；通过不声称 HTTP、Flutter、生产身份或真人平台证据。 |
| `TEST-049` | 6BT 的 handler、real HTTP route 和 production composition 测试必须覆盖固定 method／path、认证先于 UUID／query／GET body／store、缺失或无效 Bearer 的 `401`、malformed UUID／query／GET body（包括 `Content-Length`／`Transfer-Encoding`）的 `400`、6BS `forbidden`／`not_found`／`untrusted`／`unavailable` 的 `403`／`404`／`409`／`503`、verified identity 与显式资源 ID 传播、单次专用 store 调用、Promise gate、三字段 success wire、`404`／`409` 的 value-free `access_event_id`、错误脱敏和所有响应 `no-store`。composition 必须拒绝 `SessionContext`、generic／其他 report-family store、`app_private` 和客户端 SQL；通过只证明 synthetic Backend HTTP transport contract，不声称 production identity、部署端点、Flutter 或真人平台证据。 |
| `TEST-050` | 6BU 的 0078 structural check、rollback fixture 和 directory／revoke concurrency 必须覆盖 canonical private function、owner／`SECURITY DEFINER`／固定 search path、无 `PUBLIC` execute、最小 ACL、0075 consent-ratio `approved_baseline`／`approved` exact provenance、最多 20 项、cutoff／release time／snapshot ID 固定降序、第一项不表示 current／latest、四项 root envelope、六字段 metadata、空目录 zero-count audit、value-free immutable audit、直接 UPDATE／DELETE 拒绝、unknown／inactive／cross-project／cross-family／legacy／blocked／missing／drift provenance、撤权／过期／无成员／inactive project 失败关闭、directory-first／revoke-first 锁顺序、checksum、restore role、dump／restore 和 committed namespace 隔离。通过只证明 synthetic PostgreSQL SQL-only directory contract，不声称 runtime、Backend、HTTP、Flutter、导出、缓存、离线、生产身份或真人平台证据。 |
| `TEST-051` | 6BV 的 0079 structural check、rollback fixture、Backend unit 和 PostgreSQL integration 必须覆盖 exact active issuer／subject、unknown／inactive／release-only／空白变体、显式 project、0078 private delegation、单次固定参数化 SQL、`SECURITY DEFINER`／`VOLATILE`／固定 search path、owner、无 `PUBLIC` execute、runtime 最小 ACL 和 direct app_private／identity／snapshot／attempt／claim／directory／audit 拒绝。strict parser 必须拒绝额外或缺失字段、错误 contract、错误 project、非 consent-ratio report、无效 UUID／UTC 时间、重复 item、超过 20 项和错误排序，并接受固定四项 envelope、六项 metadata、空目录和重复授权读取的不同 access event。仅 SQLSTATE `42501` 映射 typed `forbidden`；未知 SQLSTATE、数据库错误和 parser 错误失败关闭。Docker 自动发现 0079 migration／check／fixture，运行专用 Backend integration，继续执行 0078 directory／revoke concurrency、checksum 和 dump／restore；通过只证明 synthetic runtime bridge、Backend adapter、parser 和 ACL 合同，不声称 HTTP、Flutter、生产身份或真人平台证据。 |
| `TEST-052` | 6BW 的 handler、real HTTP route 和 production composition 测试必须覆盖固定 `GET /v1/projects/:projectId/management-follow-up-consent-ratio-report-snapshots`、认证先于 project UUID／query／GET body／store、缺失或无效 Bearer 的 `401`、malformed UUID／query／GET body（包括 `Content-Length`／`Transfer-Encoding`）的 `400`、dedicated store `forbidden` 的 `403` 和 verifier／store／parser／数据库／未知错误的 `503`。测试还必须覆盖空目录、固定三字段 success wire、第一项不表示 current／latest、业务结果不映射 `404`／`409`、wrong method 的通用 `404`、verified identity 与显式 project 传播、单次 store 调用、Promise gate、错误脱敏和所有响应 `no-store`。composition 必须拒绝 `SessionContext`、generic／其他 report-family store、detail reader、`app_private` 和客户端 SQL；通过只证明 synthetic Backend HTTP transport contract，不声称 PostgreSQL、Flutter、缓存、离线、production identity、部署端点或 Android、iOS、macOS、Windows、Linux、Web 真人平台证据。 |
| `TEST-053` | 6BX 的 Dart tests 必须覆盖两个固定 GET path、显式 project／snapshot、无 query／GET body、Bearer、第一次 `401` 后只刷新并重试一次、JSON／`no-store`、目录三字段 root、详情三字段 root、六字段 metadata、空目录、20 项上限、无重复、固定降序、用户明确 summary、两个完整期间、ratio 算术、coverage 顺序、`suppressed = null`、安全整数、project／snapshot／summary 绑定、额外字段／错误 contract／PII／隐藏值拒绝，以及 400／401／403／404／409／503、identity、timeout、network、closed 和 invalid-response failure。测试还必须确认不可修改集合、`close` 和不保存持久化结果；通过只证明 Flutter transport、strict parser 与内存边界，不声称 Backend／PostgreSQL 授权、UI、缓存、离线、导出、生产身份或六平台真人运行时。 |

| `TEST-054` | 6BY 的 Flutter composition 与 widget lifecycle tests 必须通过 `AppDependencies.start()` 和 `TongxingzheApp` 生命周期观察行为：builder 收到与 `AppStartupReady` 相同的 `IdentitySession`，ready 结果暴露 builder 返回的同一 gateway，缺少 builder 使用 `DeferredFollowUpConsentRatioReportGateway` 且不访问网络；个人同意占比和其他管理报告 gateway 保持独立。测试还必须覆盖 gateway 建立后后续启动失败时只关闭一次，以及移除 `TongxingzheApp` 时只关闭 ready gateway 一次。focused 测试使用 fake identity／gateway，另运行全量 Flutter tests；通过只证明 composition、deferred fallback 和资源关闭，不声称 parser、HTTP、Backend、数据库、UI 消费或真人平台运行时。 |
| `TEST-055` | 6BZ 的 ViewModel 与 Widget tests 必须覆盖 inactive／目录 loading／空目录／成功目录、exact summary、detail loading、retry、稳定 failure、project change、late response、return 和 dispose；Widget 必须覆盖两个期间的 ratio、unanswered／refused／not_applicable 三项 coverage、displayed／suppressed 混合 cell、suppressed 不显示零或隐藏前值、键盘／Escape／focus return、heading／label／live region、English localization、320×568 和 200% 字号。使用 fake typed gateway，不重复 HTTP parser 或 Backend tests；运行 focused panel tests 和全量 Flutter tests。通过只证明 panel state、typed rendering、accessibility、responsive layout 和内存内 failure handling，不声称 gateway parser、HTTP、Backend、PostgreSQL、部署、生产身份、持久化、offline 或真人平台运行时。 |
| `TEST-056` | 6CA 的 browser、app 和 composition tests 必须覆盖 channel 默认且第五个 gateway 不请求、第五个 family 的 mouse／touch／Enter／Space 明确选择、当前 `ManagementAnalysisContext.projectId` 传递、无自动 directory／detail、第五个 chip 与既有四个 family 互斥且有中英文标签、project／family 切换的 generation 与迟到响应隔离，以及既有 family 不回归。测试还必须证明 `_ReadyApp`、`ProductionHomeShell`、browser 和 panel 借用同一 gateway，只有 6BY composition root 关闭它，并覆盖键盘 focus、`320×568` 和 `200%` 字号。使用 fake gateway；通过只证明本地 UI／composition 行为，不声称 gateway parser、Backend、PostgreSQL、部署、production identity 或六平台真人平台证据。 |
| `TEST-057` | 6CB 的 0080 structural check／rollback fixture／并发测试必须覆盖合法同项目 current-city approved snapshot、独立 replacement family、release／replacement UUID 双向互斥、0057 专用 provenance、document 与 snapshot 行的 project／cutoff／watermark 绑定、同 report／version／query／privacy／source scope／时区 revision／期间／lineage／target context、后续 cutoff／发布时间、watermark 不回退、原因 allowlist、active／superseded、精确幂等、载荷漂移、跨项目／family、legacy／blocked／missing／drift、same／earlier cutoff、倒序、自链接、分叉、循环、stale head、旧新 snapshot 字节不变、value-free 结果、锁后撤权、竞争 replacement、最小 ACL、checksum 和 dump／restore。通过只证明 synthetic DB-only replacement，不声称 snapshot 生成、定义／跨版本更正、runtime、HTTP、Flutter、目录、导出、删除、retention、生产身份或真人平台。 |
| `TEST-058` | 6CC 的 0081 structural check／rollback fixture／并发测试必须覆盖独立 capability、active current accepted revision、pending／legacy 精确 tuple、submitted／corrected revision、opaque ID 稳定映射、目录 20 项上限与稳定排序、目录无坐标、pending 最小坐标详情、legacy null coordinates、resolved／not-applicable／draft／attempt／voided／旧 revision 排除，以及 unknown／cross-project／stale 等价 `not_found`。还必须覆盖其他角色／capability 拒绝、每次重授权、目录／详情与撤权双向锁顺序、value-free immutable audit、mapping 不可改删、最小列 ACL、checksum 和 dump／restore。通过只证明 synthetic DB-only 读取，不声称 correction、runtime、Backend、HTTP、Flutter、地图、导出、生产身份、真实 PII 清除或真人平台。 |
| `TEST-059` | 6CD 的 0082 structural check、rollback fixture 和并发测试必须覆盖合法 interest approved snapshot、独立 replacement family、release／replacement UUID 双向互斥、0062 专用 provenance、同 report／version／query／privacy／source scope／时区 revision／期间／lineage、后续 cutoff／发布时间、watermark 不回退、原因 allowlist、active／superseded、精确幂等、载荷漂移、跨项目／family、same／earlier cutoff、自链接、分叉、循环、stale head、旧新 snapshot 字节不变、value-free 结果、锁后撤权、竞争 replacement、最小 ACL、checksum 和 dump／restore。通过只证明 synthetic DB-only replacement，不声称 snapshot 生成、runtime、HTTP、Flutter、目录、导出、删除、retention、生产身份或真人平台。 |
| `TEST-060` | 6CE 的 0083 structural check、rollback fixture 和并发测试必须覆盖合法 0075 consent-ratio approved snapshot、独立 replacement family、release／replacement lineage lock 分离、只有同 request UUID claim 互斥、0075 专用 provenance、protected-document／snapshot binding、同 report／version／query／privacy／source scope／时区 revision／期间／lineage、后续 cutoff／发布时间、watermark 不回退、当前 6BO opt-in 不参与更正资格、停用后既有 approved snapshot 仍可更正、原因 allowlist、active／superseded、精确幂等、载荷漂移、跨项目／family、same／earlier cutoff、自链接、分叉、循环、stale head、旧新 snapshot 字节不变、value-free 结果、锁后授权、竞争 replacement、最小 ACL、checksum 和 dump／restore。通过只证明 synthetic DB-only replacement，不声称 snapshot 生成、runtime、HTTP、Flutter、目录、导出、删除、retention、生产身份或真人平台。 |
| `TEST-061` | 6CF 当前只验证 Spec、ADR、手册和 Markdown 链接一致，不证明数据库合同。后续单一 report-family 实现必须用 migration、structural check、rollback fixture、concurrency、reader／directory／export 回归覆盖 approved provenance、版本／definition fingerprint 至少一项变化、compatibility 与两端 project／family／metric／方向／definition tuple 精确绑定、定义管理与报告发布两条独立 capability 路径、组织可选第二人批准、共同锁顺序、独立 lineage lock、仅同 UUID claim 互斥、锁后 active identity／membership／project／grant 复核、撤销先后竞争、专用原因、canonical 幂等／payload drift、每端单一 direct edge、缺失／未知／漂移／撤销／反向决定、全同版本、shape／validator drift、self-link／cycle／branch／stale head、value-free `compatibility_revoked`、PII-free allowlist／拒绝字段、最小 ACL、组织删除 compatibility history、checksum 和 dump／restore；synthetic 通过不证明生产身份、部署或真人平台。 |
| `TEST-062` | 7B Spec 当前只验证 Spec、ADR、学习文档和 Markdown 链接一致，不证明数据库合同。后续 DB-only 实现必须用 migration、structural check、rollback fixture 和 concurrency 覆盖 active exact identity bridge、private writer、canonical name 边界、原子 workspace／membership／首位 owner／claim／audit、单列 request 唯一、live claim／tombstone 拒绝复用、actor 一次性去关联例外、相同请求精确重放、actor／payload drift、并发同请求、并发不同请求、assignment containment／不重叠、唯一 owner 结束拒绝、不同 owner 并发失效、先授予后结束、membership／账号结束防护、purge 与治理写入 fence、删除恢复与终结清除、失败零部分写入、exact SQLSTATE／message、owner／audit 追加不可变、延迟零 owner 约束、固定 owner／`VOLATILE SECURITY DEFINER`／search path、无 `PUBLIC` execute、runtime 最小 ACL、checksum 和 dump／restore。synthetic 通过不证明 HTTP、Flutter、production identity、部署、真实删除或真人平台。 |
| `TEST-063` | 7E 后续实现必须以 Backend unit／handler、real HTTP route、production composition、Postgres adapter 和 synthetic PostgreSQL integration 覆盖固定 `POST /v1/organizations`、wrong method／query、认证先于 body parser／store、`401`／`403`／`503` eligibility 分类、严格两字段／exact keys／types／UUID／额外字段、body request UUID 而非 `Idempotency-Key` 或缓存、既有 1 MiB／`invalid_json`／`payload_too_large`、原始 display name 传递、一次 0084 bridge 调用、promise-before-response、首次／精确重放同为 `200`、无 replay flag、五字段 success wire、四组 SQLSTATE 映射、unknown error 的 `503`、JSON／`no-store` 和 PII-free response／logs。必须明确这些测试不证明 production identity、部署端点、Flutter、Drift 或 Apple 平台运行时。 |
| `TEST-064` | 7G 的 0086 DB-only 实现必须覆盖 trusted exact identity 与 7A creation eligibility 分离、current owner／同组织 active target membership、target UUID 与 account 状态、target 已是 owner／actor 等于 target、sole／multi-owner handoff、request claim、精确 replay、actor／workspace／target drift、tombstone、同 request／不同 request 并发、固定锁序与锁后重读、grant-before-close、同一数据库时间、append-only history、deferred active-owner invariant、membership／capability 不变、删除恢复只读、失败零部分写入、五字段 result、精确 SQLSTATE／Backend code、未知错误 unavailable、PII-free audit／错误／日志、最小 ACL、rollback、checksum 和 dump／restore。现有 synthetic DB 证据不证明 production identity、部署、真实删除、HTTP、Flutter 或 Apple 平台。 |
| `TEST-065` | 7K／#312 的 Backend unit、real HTTP、composition 和 PostgreSQL integration tests 必须覆盖 raw route（wrong method、trailing／repeated slash、literal／percent-encoded dot、任意 percent-encoded path segment 和 unmatched path 均在认证前返回 404）、generic Bearer／`IdentityVerifier`（`unauthenticated` category 映射 401，`unavailable` 与非 typed 异常映射 503，且不复用 7A 或 Auth lookup）、Bearer→verifier→query→path→missing store→body→一次 store→Promise→response 顺序、actual-byte inclusive 1 MiB／chunked boundary、strict two-field UUID body 与 lowercase canonicalization、一次参数化 0086 bridge call、五字段 strict result／canonical path workspace／RFC 3339 到 SSSZ 时间、首次／replay 200、全部 400／401／403／409／413／503 映射、unknown／recovery non-enumeration、JSON／no-store、PII-free response／logs。这些 local synthetic 证据不证明 production identity、部署、Flutter、删除流程或 Apple 平台。 |
| `TEST-066` | 7L／#314 的 focused Flutter tests 必须覆盖 `OrganizationOwnerTransferGateway` 的固定 interface、path／body／`Accept`／`Authorization`／`Content-Type` headers、无 `Idempotency-Key`、三个 `8-4-4-4-12` 十六进制 UUID 的大小写输入与 lowercase canonicalization、非法输入在 token／HTTP 前 short-circuit、空 `BACKEND_BASE_URL` 的 `DeferredOrganizationOwnerTransferGateway` 与 no-network、非空非法 URI／path validator 的同步配置失败、`IdentitySession` failure、一次精确 `401 unauthenticated` refresh 与完全相同 retry URL／body、strict JSON／`no-store`／五字段 receipt／UTC `DateTime`、全部 stable mappings、unknown／404／parser／network／timeout 脱敏、immutable in-memory result 和 `close`。fake identity／`MockClient` 证据不证明 Backend、PostgreSQL、production identity、部署、Drift、UI、Apple 或真人平台。 |
| `TEST-067` | 7O 的文档验收必须核对 ORG-013–ORG-017 在 Product Spec、ADR-0180 和学习文档中的一致性：current-owner-only、existing active account、exact identity、target selector、连续 168 小时 expiry、claim 字段与独立 family、同 invitation replay／drift、接受只建 organization membership、request→sorted user→governance→sorted membership 锁序、稳定 SQLSTATE／Backend code、分开的五字段 receipts、精确 JSON／`no-store`、append-only value-free audit、账号去关联、recovery freeze 和当前全局 purge family 锁序。Markdown link、no-slop 和 diff 检查通过只证明文档一致，不证明数据库、并发、Backend、HTTP、邮件、生产身份、部署、Apple 或真人平台。 |
| `TEST-068` | 7R 的 Backend handler／store、真实本地 HTTP、production composition 与 PostgreSQL runtime integration 必须覆盖两个 raw POST route、无认证 404、认证先于 query（含空 query）／path／store／body、generic verifier 分类、create 两字段／accept 空 object、exact keys／types／UUID canonicalization、actual-byte inclusive 1 MiB／chunked／多字节边界、一次对应 0087 bridge、两个 strict receipt 的请求绑定／有效日期／168 小时、首次与 replay 200、400／401／403／409／413／503、unknown 与 recovery non-enumeration、Promise gate、JSON／no-store 与脱敏。既有 0087 fixture／concurrency／ACL／restore 继续运行；这些 synthetic 证据不证明 production identity、部署、邮件、Flutter、UI、Apple 或真人平台。 |
| `TEST-069` | 7S 的 focused Flutter tests 必须覆盖两操作 API／独立 receipt／result、输入 UUID lowercase 与 token 前 short-circuit、固定 URL／body／headers、精确 401 单次刷新与相同 retry request、全部 typed failure、strict JSON／no-store／keys／UUID／UTC 日期／请求绑定／168 小时、旧 receipt 不按设备时间拒绝、deferred 无网络、非法配置同步失败和 client close ownership。composition／widget tests 覆盖同一 identity／gateway、缺省 deferred、后续启动失败、启动完成前移除 App 与正常 dispose 的单次 close；不把本地证据写成 Backend、数据库、生产身份、UI 或真人平台验收。 |
| `TEST-070` | 7T 的 Widget／App tests 必须覆盖个人／组织 ready 入口与未登录隐藏、原名称与 UUID-v4、首次意图与同参重试、busy 防双击、全部 failure、明确拒绝编辑新意图、不确定结果冻结与放弃确认、异常脱敏、身份失效／切换与迟到结果、成功 receipt 和保持当前 context、Keyboard／Escape／焦点返回、live region、中英文、320×568／200% 字号及宽屏。既有 creation gateway／生命周期与 consent UUID 回归继续通过；本地 synthetic 和 CI build 不证明 production identity、部署或真人平台运行。 |
| `TEST-071` | 7U 必须用结构 check／回滚 fixture 覆盖 exact identity、原值长度、active／inactive／去关联、空目录、projectless、当前成员半开区间、恢复期／个人／跨账号排除、同名组织顺序与 owner／ACL／无写入，并确认 PUBLIC 无函数权限；用 Backend unit／real HTTP／composition／runtime integration 覆盖 GET 与 POST 共存、raw path／query、Bearer 优先、声明 body、store 缺省、一次参数化 SQL、Promise gate、strict 两字段 row／固定 root、重复 UUID、稳定错误与 JSON／no-store。既有 Docker rebuild／checksum／dump／restore 和 CI 继续通过；不把 synthetic 证据扩大为生产或真人平台验收。 |
| `TEST-072` | 7V 的 gateway／widget／App tests 必须覆盖不可修改列表、顺序／同名保留、GET URL／headers／无 body、strict root／row／UUID／名称／重复 ID、七类失败、合法 401 单次刷新、deferred／非法配置、client ownership与三类 App close；覆盖 personal／organization ready 菜单、未登录隐藏、同一 gateway、开窗／刷新／busy、空列表与失败分离、刷新先清空、账号失效／切换／迟到结果、关闭和不改变当前项目；检查中英文、键盘／Escape／焦点、live region、48 dp、长文本／UUID、320×568／200% 字号与暗色宽屏。完整 Flutter tests、analyzer、format、生产边界和链接通过，synthetic 与 build 不等于生产或真人平台验收。 |
| `TEST-073` | 7W structural check／rollback fixture／独立会话并发必须覆盖 exact active identity、current unended membership、过去 owner 可退出、当前／未来 owner、未来已排定结束、任何项目历史和未结束组织对象分配拒绝；覆盖锁后时间、等待中失效、退出事务开始后由独立事务建立新 membership（模拟接受邀请的产物）、同／异 request、exact replay、重新入组旧请求、drift、去关联、tombstone、恢复期和失败零写入。验证 claim／audit 不可变、单次时间、受控 owner、PUBLIC／runtime ACL、一次参数化 SQL、严格 receipt／错误、真实 HTTP／composition／runtime integration，并通过 Docker rebuild／checksum／dump／restore 与 CI；不据此宣称完整退出、生产身份或 PII 清除。 |
| `TEST-074` | 7X gateway／App tests 必须覆盖四字段 receipt、十类失败、输入先于 token／网络、固定 POST／headers／body、strict keys／lowercase UUID／workspace echo／UTC 毫秒、全部 exact error code、合法 401 单次刷新且 URL／UUID／body 不变、非法 401 不刷新、网络／timeout 与未知异常、deferred／valid／invalid 配置、client 只关一次、同一 session／gateway、三类 App close。完整 Flutter tests、analyzer、format、生产边界、链接与 CI 通过，不重复执行未改变的数据库实验，也不把 synthetic 当完整退出或真人平台证明。 |
| `TEST-075` | 7Z 覆盖匹配／其他 workspace／无缓存、已有锁保持、read／decode／delete 失败、旧请求与排队写入、原账号预清及清除期间换账号；覆盖明确选择／取消、busy 防重、十类拒绝、同 UUID 主动重试、放弃确认、历史 receipt 后重读不盲删、同一 App gateway、不切项目、迟到结果与 dispose 隔离，以及 token wait／401 refresh／注销再登录的身份竞态。Widget 检查中英文、小屏 200% 字号、暗色、键盘／焦点、live region 和触控目标；完整 Flutter、analyzer、format、生产边界、链接和 CI 通过，不重复未改 DB 实验，不把 synthetic 写成真机清除或生产退出。 |
| `TEST-076` | 7AA 覆盖 preview exact identity、active 绑定收件人、当前状态、墙钟有效期、原名称、只读与 ACL；Backend 覆盖原始路径、method、认证优先、无 query／body、strict 四字段、一次 SQL 和 runtime 集成。Flutter 覆盖原登录代次与 401、严格解析、明确预览与接受、十类失败、同 ID 直接重试、编辑／放弃／忙状态、会话失效和迟到结果、目录重读及不切项目；检查中英文、窄屏 200% 字号、暗色、键盘、焦点、live region 与触控目标。完整 Flutter／Backend、Docker rebuild／checksum／restore、静态检查及 CI 通过，不据此宣称生产或真机验收。 |
| `TEST-077` | 7AB 两个 gateway 的可控 Future 测试先复现 token 等待或 401 刷新期间旧意图使用新账号 token，以及切号／close 后迟到成功；修复后覆盖换号、同账号注销重登、current 与 stream 失效、迟到异常、幂等 close，以及不阻塞交付且不逸出异常的监听清理。正常请求、同登录 token 更新、合法单次 401、相同 body／UUID、strict parser、typed failures 及原输入优先顺序继续通过；相关 UI／composition、完整 Flutter、analyzer、format、生产边界、链接和 9 个 CI job 通过，不新增 Backend 或数据库验证结论。 |
| `TEST-078` | 7AC 两个既有 gateway test 文件覆盖未完成 cancel Future 不阻塞结果、清理 Future 异常不逸出、清理启动时身份／close 变化及 self-leave 迟到失败；invitation create／preview／accept 均经过修复路径。原 token／HTTP／401 连续性、输入顺序、body／UUID、parser、failure 和 ownership 回归通过；完整 Flutter、analyzer、format、生产边界、链接与 9 个 CI job 通过，不重复未改 DB 实验。 |
| `TEST-079` | 7AE Widget 覆盖合法／非法 target UUID、首次有效提交生成编号、busy 防重、固定组织与 UUID、十类失败、意外异常、粘性不确定状态、关闭／放弃、原五字段回执、显式复制及失败重试；覆盖原账号、换号／ABA、迟到结果、dispose 与共享 gateway ownership、目录接线且不切项目。检查中英文、320×568 和 200% 字号、键盘／焦点、live region 与触控目标；完整 Flutter、analyzer、format、生产边界、链接和 9 个 CI job 通过，不重复未改 DB 实验。 |
| `TEST-080` | 7AF Widget 覆盖 trusted current `app_user_id` 的显示、显式复制、失败重试、空目录与目录失败，以及登录失效／换号后隐藏旧编号。检查中英文、live region、键盘、48 dp 触控目标和 320×568／200% 字号；完整 Flutter、analyzer、format、生产边界、链接与 CI 通过，不把 synthetic Clipboard 当作真实设备或生产身份证据。 |
| `TEST-081` | 7AG 文档验收核对 ORG-024–ORG-029 在 Product Spec、ADR-0185 与学习文档中的一致性：owner-only create／approve、最小预览、link 与 application 独立 168 小时期限、同 actor／link 首申请唯一性、current-member 拒绝、四种 typed result、exact replay／drift、三条固定锁序、锁后 `clock_timestamp()`、批准只建 organization membership、稳定错误、claim／audit／ACL、账号去关联、recovery freeze 与全局 purge family 顺序。Markdown link、no-slop 与 diff 检查通过只证明文档一致，不证明数据库、并发、HTTP、生产身份、部署、Apple 或真人平台。 |
| `TEST-082` | 7AH／0092 的 structural check、rollback fixture 与独立会话脚本覆盖 link 表／约束／触发器、三个 exact functions、owner／ACL、owner-only 首次创建、一次锁后 `clock_timestamp()`、168 小时、精确重放／drift、tombstone、creator 去关联、最小只读 preview、失败无写入及治理并发。完整 Docker 还验证 migration checksum 与 dump／restore；这些 synthetic PostgreSQL 结果不证明 application／approval、Backend、HTTP、生产 identity、部署、Apple 或真人平台。 |
| `TEST-083` | 7AI／0093 的 structural check、rollback fixture 与独立会话脚本覆盖 approval-ready application 表／约束／guard、两个 exact submit functions、owner／ACL、六字段 receipt、一次锁后 `clock_timestamp()`、独立 168 小时期限、精确重放、历史 conflict 优先、link creator 状态无关、失败零写入／零 membership 副作用，以及 link、账号、recovery 和 membership 并发。完整 Docker 还验证 migration checksum 与 dump／restore；这些 synthetic PostgreSQL 结果不证明 approval、membership 建立、Backend、HTTP、生产 identity、部署、Apple 或真人平台。 |
| `TEST-084` | 7AJ／0094 的 structural check、rollback fixture 与独立会话脚本覆盖两个 exact approval functions、owner／ACL、五字段 receipt、一次锁后 `clock_timestamp()`、普通 organization membership 原子写入、精确重放、稳定 forbidden 分类、失败零部分写入，以及同／异 owner、同 applicant 的异 application、submit replay、expiry、recovery、账号、owner 和 membership 并发。完整 Docker 还验证 migration checksum 与 dump／restore；这些 synthetic PostgreSQL 结果不证明 Backend、HTTP、生产 identity、部署、Apple 或真人平台。 |
| `TEST-085` | 7AK Backend route、unit、composition 与真实 PostgreSQL integration 覆盖 link create／preview 的 raw matcher、auth-first、exact body、共享 1 MiB 边界、四／五字段 receipt、UUID／UTC 规范化、0092 bridge、稳定错误、最小 runtime 权限、精确重放、drift 和 commit 后响应。它不证明 application、Flutter、deep link、生产 identity、部署、Apple 或真人平台。 |
| `TEST-086` | 7AL Backend route、unit、composition 与真实 PostgreSQL integration 覆盖 application submit／approve 的 raw matcher、auth-first、exact body、共享 1 MiB 边界、六／五字段 receipt、request 绑定、UTC、submit 168 小时、0093／0094 bridge、稳定错误、owner-first 非枚举、最小 runtime 权限、精确重放、submit conflict 和 commit 后响应。它不证明列表、通知、Flutter、deep link、生产 identity、部署、Apple 或真人平台。 |
| `TEST-087` | 7AM focused Flutter tests 覆盖四操作 API 与独立 receipt／result、输入 UUID lowercase 和 token 前 short-circuit、固定 method／URL／body／headers、strict JSON／no-store／keys／contract／selector／UUID／UTC、create 与 submit 各 168 小时、全部 typed failure、一次 401 相同请求重试、token／HTTP／refresh／close 的身份 ABA fence、timeout／network、deferred、非法配置和 client 单次 close。完整 Flutter tests、analyzer、format、生产边界、链接与 CI 通过不证明 App composition、UI、Backend、PostgreSQL、production identity、部署、Apple 或真人平台。 |
| `TEST-088` | 7AN focused Widget 与 composition tests 覆盖组织行入口、固定 workspace、不预判 owner、canonical UUID、同意图不确定重试与放弃确认、五字段成功回执、显式 Clipboard 复制及失败重试、十类 typed failure、账号失效／换号／迟到结果、默认 deferred、同一 identity／gateway、后续启动失败、启动中移除和正常 dispose。检查中英文、live region、键盘、触控目标与 320×568／200% 字号；完整 Flutter、analyzer、format、生产边界、链接和 CI 通过不证明真实剪贴板、生产身份、部署、Apple universal link 或真人平台。 |
| `TEST-089` | 7AO focused Widget 与目录接线 tests 覆盖 link UUID 规范化、本地拒绝、preview 后确认、单一 application UUID、同意图不确定重试、稳定 conflict、六字段成功回执、显式 Clipboard 复制及失败重试、账号失效／换号／ABA／迟到结果、空目录入口、不刷新目录与共享 gateway ownership。检查中英文、live region、键盘、触控目标与 320×568／200% 字号；完整 Flutter、analyzer、format、生产边界、链接和 CI 通过不证明真实剪贴板、生产身份、部署、Apple universal link 或真人平台。 |
| `TEST-090` | 7AP focused Widget 与目录接线 tests 覆盖固定组织、application UUID 规范化与本地拒绝、本地核对后明确 approve、同意图重试、不确定结果转稳定拒绝、五字段成功回执、全部 typed failure、busy 防重入、账号失效／换号／ABA／迟到结果、不刷新目录／切项目／复制／关闭 gateway。检查中英文、live region、键盘、触控目标与 320×568／200% 字号；本地 synthetic、完整 Flutter、analyzer、format、生产边界、链接和 CI 不证明 production identity、Backend 部署、数据库权限、通知或真人平台。 |
| `TEST-091` | 7AQ focused Widget、目录和 App 接线 tests 覆盖 target membership UUID 规范化与本地拒绝、本地核对后明确 transfer、首次提交生成 request UUID、固定 request／workspace／target、全部 typed failure、不确定结果转稳定拒绝、五字段历史回执、busy 防重入、会话／ABA／迟到结果、同账号切项目、共享 gateway 与不刷新／切项目／复制。检查中英文、live region、Tab／Escape／系统返回、48px 控件和 320×568／200% 字号；完整 Flutter、analyzer、format、生产边界、链接和精确 head CI 不证明生产身份、部署端点、数据库实权或真人平台。 |
| `TEST-092` | 7AR structural check、rollback fixture 和独立会话并发覆盖 creation tombstone 两字段、固定 family、immutable guard、owner／PUBLIC／runtime ACL、首次创建、精确 replay、墓碑与 live claim 并存时优先 conflict、不同 family 相同 UUID 隔离、旧 writer OID／owner／ACL／参数保留，以及墓碑先行和 create 先行的真实 request-lock 持有／等待。完整 Docker 验证旧 checksum、rebuild 和 dump／restore；synthetic 通过不证明实际 purge、生产删除或恢复。 |
| `TEST-093` | 7AS 为四个组织窗口各增加中英文 IME regression：320×568／200% 字号、bottom 307px／top 24px，输入完整可滚动露出，scroll viewport 可容纳输入框，动作全部位于键盘以上且至少 48px。八条新回归保留全部既有请求／会话／receipt tests；完整 Flutter、analyzer、format、边界、链接、原生 Android synthetic batch 和精确 head CI 不证明生产权限、真人 TalkBack／VoiceOver 或六平台运行。 |
| `TEST-094` | 7AT 文档检查核对 ORG-030–034 与 ADR-0033／0034／0186 的 owner／default-promoter 方向、exact identity、输入与七字段 row、parent interval、claim／replay／tombstone、原子时间／审计、锁序与 isolation、ACL、稳定错误和终结边界，运行链接、no-slop、diff；文档和静态推演不证明实际数据库、归档并发、生产身份或平台运行。 |
| `TEST-095` | 7AU structural、rollback fixture 与十二种独立会话竞态覆盖 exact 七字段、schema／guard／owner／PUBLIC／runtime ACL、RC-only 两 seam 的拒绝与零 advisory lock、nullable／有限 parent、history／active／future overlap、self assignment、recovery、exact／other-actor／drift／去关联 replay 和 tombstone 优先级。空项目与两种 UUID 顺序历史成员归档双序、request／tombstone 用精确 advisory／PID；parent 双序用真实 transactionid／blocking PID。完整 Docker 检查旧 checksum、重建与独立 dump／restore；synthetic 不证明生产、HTTP、客户端、完整撤权或 purge。 |
| `TEST-096` | 7AV unit tests 覆盖单次 query 的六参数／identity 原值、exact 一行七字段、family／selectors／UUID／时间漂移、显式 null／undefined、日历／时区和合法毫秒相等投影、五组固定错误及未知失败脱敏。真实 runtime-role rollback integration 对账有限／空 parent 的 first／exact replay、selectors conflict 和仅两条 claim／audit；完整 Docker 显式接入 fixture env 与 integration entry，再检查 checksum／并发／restore，不声称 HTTP、production composition 或生产验证。 |
| `TEST-097` | 7AW handler／真实 HTTP route／composition tests 覆盖两个 selectors 的 raw alias、method、auth-first、query／UUID／store 在 body 前、exact 两字段、共享 1 MiB inclusive／chunked／JSON 分类、无新增 Content-Type gate、七字段有限／空 end、稳定 status／code、no-store、共享 verifier／pool 与 bridge Promise settled 后响应。合成测试不证明生产身份、部署、Flutter、真人平台或当前成员资格。 |
| `TEST-098` | 7AX focused tests 覆盖四 UUID 本地拒绝／lowercase、固定 method／path／两字段 body／headers、exact 七字段／family／selectors／UTC／null／相等毫秒端点、全部 typed failure 与 status 配对、一次 401 同请求重试、token／HTTP／refresh／cleanup 的 identity／logout／switch／ABA／error／done／late／close fence、timeout／network、deferred、非法配置和 client 单次 close。完整 Flutter／analyzer／format／boundary／links／source review／CI 不证明 UI 接线、Backend 部署、production identity 或真人平台。 |
| `TEST-099` | 7AY dialog／directory／App tests 覆盖四 UUID、本地 review 零调用、明确一次 submit、unknown 固定 request／selectors 重试、稳定失败／编辑、正常 renewal／project switch 与 logout／switch／ABA／stream失效／session loss／late／dispose、七字段历史 receipt／null、unknown Close／Escape／back、无 owner gate／自动 reload／context change，factory identity 与自有 gateway 三种 close 路径。中英文 native `320×568`／200%／IME 检查输入、滚动内容和动作；完整 Flutter／analyzer／format／boundary／links／source review／CI 不代表真实 Auth、部署、六平台真人或当前访问权。 |
| `TEST-100` | 7AZ actual Node HTTP＋真实 PostgreSQL adapter／runtime role 检查有限／空 parent first 200、不同 PID observer 的 committed membership／claim／audit／selectors／SQL 时间、exact wire replay 不增写、409 drift、403 overlap／non-owner、raw aliases、auth、JSON／extra key／actual-byte 超限／verifier 503 的 query 边界。完整 Docker 继续 checksum、并发与独立 restore；synthetic 不证明真实身份、部署、Flutter、App 接线或真人平台。 |
| `TEST-101` | 7BA actual HTTP＋runtime role＋独立 PID observer 覆盖分享 link／submit／owner approve／explicit assign、org与project逐步计数、approval parent绑定、default-promoter／capability零增加、各 family claim／submitted／approved／assignment audit 和 SQL完整时间，三次 exact replay、non-owner／overlap／drift／unknown／cross-org稳定拒绝零附加写入。完整 Docker继续checks／checksum／并发／restore；不代表真实Auth、部署、Flutter、真人平台或自动项目加入。 |
| `TEST-102` | 7BB 旧writer实际finite containment RED，0097 structural／fixture检查首次finite／expired／future target exact forbidden和owner／claim／audit零变化、unended成功、两次合法跨事务handoff后target assignment／parent结束时原active actor exact replay receipt相同且计数不增。既有Backend runtime integration验证finite HTTP403／savepoint零写及unended first／replay；完整Docker继续旧checksum、OID／owner／ACL／search path、全部checks／fixtures／并发及独立restore，不代表生产、未来owner expiry或真实删除。 |
| `TEST-103` | 7BE两个actual implicit runtime bridge锁等待回归，以exact advisory key／physical PID／blocking PID证明target才active或actor经另一已提交handoff才owner；旧writer containment／append-only错误映射503，新0098统一403，scoped owner／claim／audit完整snapshot不变，同request的fresh事务控制200。新fixture检查target起点相等允许、actor起点相等拒绝，既有0086冲突与0097replay继续运行；完整Docker保留checks／旧checksum／并发／独立restore，不证明真实Auth或生产部署。 |
| `TEST-104` | 7BI验证current-owner/empty/forbidden、20项与UUID tie-break、expiry与approved排除、invalid/unlinked/member applicant仍pending、过期link不影响、授权半开区间、fixture scoped零副作用/ACL/同session复验；runtime-role与实际HTTP严格合同、认证顺序/GETbody/Promisegate，Dart单次401/ABA/close，Widget明确选择/刷新/审批复用与320×568/200%字号；完整Docker/checksum/restore和精确head CI不等于生产或六平台真人验收。 |
| `TEST-105` | 7BK Widget检查五字段历史UTC、接受后不再preview/accept、unknown到known清除uncertain、关闭/Back/Escape返回同receipt且父目录各重读一次、历史replay后当前目录仍空、快速ABA/迟到响应/同账号换项目、借用gateway不关闭、共享AppSession关闭后隐藏回执且不返回旧receipt、中英文320×568/200%/IME、heading/live status及48dp。定向analyze、链接、production boundary与精确head CI继续运行；合成Android原生复核不证明生产JWT、部署或六平台真人验收。 |
| `TEST-106` | 7BJ Widget验证入口仅known success出现、手工／待审批两路同一App-owned gateway、组织与目标固定且无可编辑target、开窗／review零assign、独立一次提交／固定unknown重试、原手工目标、关闭子窗仍见原批准回执且目录不重读、会话关闭／ABA／迟到隔离与不关闭借用资源；中英文320×568/200%／IME、焦点／语义与48dp。关联analyze、format、production boundary、链接及精确head CI；合成Android原生不代表生产身份、部署或六平台真人验收。 |
| `TEST-107` | 7BL 对七个组织窗口实际关闭借用 AppSession 而非注入失效 snapshot，先RED再GREEN；验证旧目录／选择／历史回执清空、请求中与迟到结果隔离、父目录不旧重读、不返回旧成功及不关闭借用 gateway。完整关联Widget、analyze、format、production boundary、链接与精确head CI继续运行；合成Android抽查目录和邀请回执的真实 stream-close，不代表生产Auth、部署或六平台真人验收。 |
| `TEST-108` | 7BM 正式Docker独立库只应用0001至0098，断言97个版本/max0098及0099 reader不存在；真实旧runtime writer提交link/application后捕获旧item四字段原值，仅0099升级，owner reader的UUID与UTC六位时间和原jsonb精确相同，非owner42501固定Forbidden。第二次0099 checksum跳过，完整app_data/app_private快照字符串不变且不依赖宿主shasum；既有全部checks/fixtures/runtime/并发/漂移拒绝/独立restore及精确head CI继续运行，不代表生产升级或Auth。 |
| `TEST-109` | 7BN 正式Docker从真实0001至0096建立独立旧库，runtime旧writer分事务提交创建／成功交接，保存原五字段receipt与完整app_data/app_private快照；仅0097/0098升级本身零事实改写，合法交接给active successor再结束原actor/target父关系，原active actor exact request replay返回原receipt。重复baseline／upgrade走checksum跳过，业务快照逐字节不变；不依赖宿主shasum。完整既有空库／checks／fixtures／runtime integration／并发／漂移拒绝／独立恢复及精确head CI继续运行，不代表生产升级或Auth。 |
| `TEST-110` | 7BO 两条回归实际挂载TongxingzheApp，经Home菜单、组织目录、手工批准或待审批选择进入项目安排；逐层核对同一gateway/session，核对阶段零写入、明确批准与安排各一次、固定组织/成员与手工项目、新UUIDv4意图，关闭子窗保留同一批准State及全部回执值，不自动读目录/切context。借用窗口不关闭gateway，移除App才各关闭一次；完整App测试、analyze/format/边界/链接和精确head CI继续运行，不代表真实Auth、RPC、数据库或真人验收。 |
| `TEST-111` | 7BP 强制0086的exact/failure/detached三组before/after间由独立physical PID在精确advisory barrier提交七类无关事实，旧全库count三条RED含实际main CI同症，新scoped断言GREEN。七种自身相关生成UUID/selector/lineage写入仍触发精确P0001；detached基准独立取当前状态，原receipt/拒绝/immutable/ACL保留。真实Node24、最终owner integration、完整PostgreSQL/并发/restore和精确head CI继续运行，不改业务writer/权限/并行策略，不代表生产Auth或部署。 |
| `TEST-112` | 7BQ 实际OfflinePiiProbeApp在320×568／线性2倍Widget字号下验证Filled／Outlined多行按钮使用完整小圆角且高度至少48dp，先RED再GREEN；保留原探针阶段、异常、unsupported失败关闭及Vault自动测试。原生Android模拟器的独立进程九种scenario另存simulated allowlist证据，系统高字号与默认字号检查不代替真实Auth、硬件安全、实际72小时、服务器撤权或六平台真人验收；analyze／format／生产边界／链接及精确head CI继续运行。 |
| `TEST-113` | 7BU 正式Docker从真实0001至0094建立独立旧库，runtime旧writer提交组织创建并保存原五字段receipt；仅0095升级不改既有app_data/app_private业务行，原active actor以相同request和canonical payload精确重放原receipt且不增加组织、membership、owner、claim或audit。重复0095命中checksum并跳过，既有业务快照不变；完整空库／checks／fixtures／runtime／并发／漂移拒绝／独立恢复及精确head CI继续运行，不代表生产升级或Auth。 |
| `TEST-114` | 7BV 正式Docker从真实0001至0093建立独立旧库，用旧runtime writer提交link和pending application；仅0094升级不改既有app_data/app_private业务行。current owner批准原申请时生成一个active ordinary organization membership，claim、membership及approved audit共用批准时间，不增加owner、project membership或capability grant；exact replay返回原五字段receipt且不增写。重复0094命中checksum并保持已批准快照不变；完整既有套件及精确head CI继续运行，不代表生产升级或Auth。 |
| `TEST-115` | 7BW 正式Docker从真实0001至0092建立独立旧库，用旧runtime writer提交live分享链接并保存原五字段receipt；仅0093升级保留原link claim及created audit。active non-member通过旧link提交独立application，workspace沿用原link，submitted与expires形成新的168小时期限，approval字段为空且只写一条submitted audit；membership、owner、project membership及capability均不增加。exact replay返回原六字段receipt且不增写，重复0093命中checksum并保持业务快照不变；完整既有套件及精确head CI继续运行，不代表生产升级或Auth。 |
| `TEST-116` | 7BX 正式Docker从真实0001至0087建立独立旧库，使用0084创建writer与原0086交接writer提交负责人交接并保存五字段receipt。仅0088替换private writer，保留function OID／owner／ACL且不改app_data/app_private业务行；已失去owner身份的原active actor精确重放原receipt，不增加owner assignment、claim、audit或其他业务行。重复0088命中checksum并保持快照不变；完整既有套件及精确head CI继续运行，不代表生产升级或Auth。 |
| `TEST-117` | 7BY 正式Docker从真实0001至0090建立独立旧库，用旧0087 runtime writer签发pending定向邀请并保存原五字段receipt。claim、tombstone、invitation_issued audit总数为1／0／1，签发者、target、workspace、同一签发时间及168小时expiry与receipt一致，target仍无组织membership。仅0091升级不改app_data/app_private业务行；绑定target调用新reader时返回原invitation UUID、组织原名和expiry的单行四字段preview。preview与重复0091 checksum都不改写业务快照；完整既有套件及精确head CI继续运行，不代表生产升级或Auth。 |
| `TEST-118` | 7BZ 正式Docker从真实0001至0088建立独立旧库，用0084 runtime writer创建projectless组织并保存五字段receipt。writer把带首尾空格的输入转为canonical组织名；active owner membership／assignment与receipt一致，且无project membership或capability。仅0089升级不改app_data/app_private业务行；原actor目录返回旧workspace和canonical组织名的单行两字段结果。读取与重复0089 checksum都不改写业务快照；完整既有套件及精确head CI继续运行，不代表生产升级或Auth。 |
| `TEST-119` | 7CA 正式Docker从真实0001至0089建立独立旧库，用0084 runtime writer创建组织，再用0087 runtime create／accept writers建立普通成员并保存五字段accept receipt。claim、issued／accepted audit、active membership与receipt一致，target无owner、project、capability或对象分配。仅0090升级；排除三张新增空表后的旧业务快照不变，且新表分别为空。target调用runtime self-leave取得原workspace／membership的四字段receipt；membership end、claim和唯一audit共用数据库effective time，claim／tombstone／audit为1／0／1。旧invitation与owner不变，exact replay及重复0090 checksum不改最终数据；完整既有套件及精确head CI继续运行，不代表生产升级或Auth。 |
| `TEST-120` | 7CB 正式Docker从真实0001至0095建立独立旧库，精确核对94个migration和最大0095。0084／0092／0093／0094 runtime writers建立owner、link、待审申请和已批准普通成员；fixture只因缺少组织项目创建writer而直接建立一个active项目。基线无project membership、capability或对象分配。仅0096升级且三张新表为空，排除新表后的旧业务快照不变。owner以固定request调用runtime bridge后取得七字段receipt；child membership、claim和唯一audit逐字段与receipt对齐，claim／tombstone／audit为1／0／1。旧link／application／organization membership／owner lineage不变，capability和对象分配仍为零。exact replay及重复0096 checksum不改最终快照；完整既有套件及精确head CI继续运行，不代表生产升级或真实Auth。 |
| `TEST-121` | 7CC 正式Docker从真实0001至0091建立独立旧库，精确核对90个migration和最大0091。0084 runtime writer用含首尾空格的名称创建组织；五字段creation receipt与canonical workspace、active owner membership／assignment、claim及audit逐字段对齐，且无项目或授权事实。仅0092升级且三张新表为空，排除新表后的旧业务快照不变。owner以固定link UUID调用runtime create bridge，取得数据库签发时间和168小时expiry的五字段receipt；claim／tombstone／audit为1／0／1并与receipt对齐。四字段preview返回原canonical组织名和同一expiry且零写入。旧组织与owner lineage保持1／1，项目、project membership、capability和全历史对象分配仍为零。exact replay及重复0092 checksum不改最终快照；完整既有套件及精确head CI继续运行，不代表生产升级或真实Auth。 |
| `TEST-122` | 7CD 正式Docker从真实0001至0086建立独立旧库，精确核对85个migration和最大0086。0084 runtime writer用含首尾空格的名称创建组织；五字段creation receipt与canonical workspace、active owner membership／assignment、claim及audit逐字段对齐，target仅有active identity，且无项目或授权事实。仅0087升级且三张新表为空，排除新表后的旧业务快照不变。owner用固定invitation UUID签发，五字段create receipt含墙钟边界内的有限数据库issued time和168小时expiry；target接受取得五字段accept receipt及唯一普通membership。claim绑定owner／target／workspace／时间／membership，两条audit逐字段一致，claim／tombstone／audit为1／0／2。owner lineage仍为1／1，项目、project membership、capability和全历史对象分配仍为零。先accept后create的exact replay及重复0087 checksum不改最终快照；完整既有套件及精确head CI继续运行，不代表生产升级或真实Auth。 |
| `TEST-123` | 7CE 正式Docker从真实0001至0085建立独立旧库，精确核对84个migration和最大0085。0084 runtime writer建立旧组织及唯一active owner；因基线无成员准入writer，fixture只为ORG-009前置条件直接建立一个target active membership。仅0086升级且三张新表为空，排除新表后的旧业务快照不变。原owner通过runtime bridge取得五字段transfer receipt；claim和唯一audit逐字段对齐，claim／tombstone／audit为1／0／1。原owner assignment在effective time结束，新assignment在同一时刻开始；两个organization memberships保持active，creation lineage保持1／1，项目、project membership、capability和全历史对象分配为零。原actor失去owner身份后的exact replay及重复0086 checksum不改最终快照。直接membership不代表生产准入、Auth、HTTP、邀请或批准证据；完整既有套件及精确head CI继续运行。 |
| `TEST-124` | 7CF 正式Docker从真实0001至0082建立独立旧库，精确核对81个migration和最大0082，且0083 replacement表与五个函数不存在。fixture直接建立固定actor、organization／project memberships、release capability与timezone前置，通过既有0073 writer启用opt-in，并通过真实0075 writer依次建立同lineage的approved_baseline和approved快照。两份17字段value-free release receipts与snapshot、attempt、release-family claim逐字段对齐；升级前用既有writer停用opt-in且不改历史。仅应用0083，排除新表后旧app_data／app_private字节不变且新表为空。授权actor登记first→second后取得唯一十一字段value-free receipt；replacement claim／row均为1，row与receipt、authorization及固定late_accepted_data reason对齐。first／second的五字段lifecycle分别为superseded／active；原两份snapshot、attempt和release claim字节不变，不生成新release事实。exact replay及81+1个checksum skip不改最终快照；完整既有套件及精确head CI继续运行，直接前置不代表生产Auth、HTTP或真人平台证据。 |
| `TEST-125` | 7CG 正式Docker从真实0001至0081建立独立旧库，精确核对80个migration和最大0081，且0082 replacement表、read policy、五个函数及interest replacement request-family均不存在。fixture直接建立固定actor、organization／project memberships、release capability和UTC timezone前置，通过真实0062 writer在独立事务建立同lineage的approved_baseline与approved快照。两份17字段value-free receipts分别为0／0与2／10，cutoff递增，snapshot、attempt、release-family claim、privacy policy、source scope及除cutoff外periods逐字段对齐。仅应用0082，排除新表后旧app_data／app_private字节不变且新表为空。授权actor登记first→second后取得唯一十一字段value-free receipt；replacement claim／row均为1，row与receipt、authorization及固定late_accepted_data reason对齐。first／second五字段lifecycle分别为superseded／active；原两份snapshot、attempt和release claim字节不变，不生成新release事实。exact replay及80+1个checksum skip不改最终快照；完整既有套件及精确head CI继续运行，直接前置不代表生产Auth、HTTP、组织准入或真人平台证据。 |
| `TEST-126` | 7CH 正式Docker从真实0001至0079建立独立旧库，精确核对78个migration和最大0079，且0080 replacement表、read policy、五个函数及current-city replacement request-family均不存在。fixture直接建立固定actor、organization／project memberships、release capability和UTC timezone前置，以真实publish writer发布最小一国一城一边界，再通过真实0057 writer在独立事务建立同lineage的approved_baseline与approved快照。两份16字段value-free receipts与snapshot、attempt、release-family claim、固定target tree／fingerprint、privacy policy、source scope、除cutoff外target context／periods及固定watermark逐字段对齐。仅应用0080，排除新表后旧app_data／app_private字节不变且新表为空。授权actor登记first→second后取得唯一十一字段value-free receipt；replacement claim／row均为1，row与receipt、authorization及固定late_accepted_data reason对齐。first／second五字段lifecycle分别为superseded／active；原两份snapshot、attempt和release claim字节不变，不生成新release事实。exact replay及78+1个checksum skip不改最终快照；完整既有套件及精确head CI继续运行，合成前置不代表生产Auth、HTTP、真人平台或生产区域数据证据。 |
| `TEST-127` | 7CI 正式Docker从真实0001至0071建立独立旧库，精确核对70个migration和最大0071，且0072 replacement表、read policy、五个函数及original-region replacement request-family均不存在。fixture直接建立固定actor、organization／project memberships、release capability、questionnaire和UTC timezone前置，以真实publish writer发布最小一国一城一边界，再为两期各建一条共用source tree的resolved contact revision。真实0068 writer在独立事务建立同lineage的approved_baseline与approved快照；两份19字段value-free receipts分别为0／0与2／2，cutoff严格递增，source sequence固定且相同。receipt、snapshot、attempt、release-family claim、reporting timezone version、source tree tuple、privacy、source scope及除cutoff外periods逐字段对齐。仅应用0072，排除新表后旧app_data／app_private字节不变且新表为空。授权actor登记first→second后取得唯一十一字段value-free receipt；replacement claim／row均为1，row与receipt、authorization及固定late_accepted_data reason对齐。first／second五字段lifecycle分别为superseded／active；原六行历史字节不变，不生成新release事实。exact replay及70+1个checksum skip不改最终快照；完整既有套件及精确head CI继续运行，合成前置不代表生产Auth、HTTP、真人平台或生产区域／联系人数据证据。 |
| `TEST-128` | 7CJ 正式Docker从真实0001至0066建立独立旧库，精确核对65个migration和最大0066，且0067 replacement表、snapshot read policy和四个函数均不存在。fixture直接建立固定actor、organization／project memberships、release capability、questionnaire和UTC timezone前置，并为两个已完成UTC期间各建10条voice contact。真实0031 trusted-v2 writer在独立事务建立同lineage的approved_baseline与approved快照；两份14字段value-free receipts的cutoff严格递增，receipt、snapshot、delegated v1 attempt、v2 attempt、release-family claim、reporting timezone version和previous pointer逐字段对齐，protected report除cutoff外保持一致。仅应用0067，排除新表后旧app_data／app_private字节不变且新表为空。授权actor登记first→second后取得唯一十一字段value-free receipt；replacement row与receipt、authorization及固定late_accepted_data reason对齐。0067不创建replacement-family claim：原release claims仍为2，replacement request claim为0。first／second五字段lifecycle分别为superseded／active；原八行历史字节不变，不生成新release事实。exact replay及65+1个checksum skip不改最终快照；完整既有套件及精确head CI继续运行，合成前置不代表生产Auth、HTTP、组织准入或真人平台数据证据。 |
| `TEST-129` | 7CK 正式Docker从真实0001至0031建立独立旧库，精确核对31个migration和最大0031，且0032 access-events表、validator与reader函数均不存在。fixture用真实0029 timezone writer和0031 trusted-v2 writer建立`approved_baseline`，保存旧snapshot、v1 attempt与v2 attempt三行；仅应用0032后，授权viewer成功读取必须返回精确七键`access_contract_id`、`access_event_id`、`requested_snapshot_id`、`resolved_snapshot_id`、`result_status`、`reason_code`、`protected_report`，并只写一条17列value-free audit。重复读取生成新的审计事件，读取本身非幂等；现有0032 fixture继续覆盖重复读取与未知、跨项目、legacy／失效授权等负例。0032不改旧历史或其他业务数据，重复0001至0031与0032分别命中31+1 checksum skip；完整套件通过不证明生产Auth、HTTP、runtime、真人平台或服务交付审计提交。 |
| `TEST-130` | 7CL 正式Docker从真实0001至0032建立独立旧库，精确核对32个migration和最大0032。fixture复用真实0029 timezone writer与0031 trusted-v2 writer建立旧trusted-v2 snapshot，并先通过0032 private reader留下旧value-free audit与固定external identity；仅应用0033。runtime bridge必须是 `SECURITY DEFINER`、`VOLATILE`、固定 `search_path = pg_catalog` 的 exact-identity bridge，`tongxingzhe_runtime` 只有最小 `EXECUTE`，不能使用 `app_private` 或底表权限。runtime读取同一旧报告必须只新增第二条17列value-free audit，不建立app user、workspace或project；旧snapshot、v1／v2 attempt、external identity、旧audit及排除audit表后的业务dump保持不变，重复0001至0032与0033分别命中32+1 checksum skip。既有0033 fixture继续覆盖unknown／cross-project、legacy或不可信来源与release-only等负例；完整套件不证明生产Auth、HTTP、token、network、client delivery或真人数据。 |
| `TEST-131` | 7CM 正式Docker从真实0001至0034建立独立旧库，精确核对34个migration和最大0034；0035 directory access-events表、validator、private reader与runtime bridge均不存在。fixture复用真实0029 timezone writer、0031 trusted-v2 writer和`app_data.select_management_analysis_context_v1`，建立固定external identity、同一project的一份旧trusted-v2 channel snapshot及唯一current context。仅应用0035后，runtime以固定issuer／subject重新确认目录查看授权，并以显式project ID返回四个根键`access_contract_id`、`access_event_id`、`project_id`、`snapshots`，且`snapshots`恰有一项，目录项只有六字段旧snapshot metadata。读取只新增一条12列completed value-free audit，`returned_snapshot_count=1`；audit不保存snapshot ID、report metadata、protected_report、cells、contact、报告统计值或其他报告内容，也不把0034 context当作token。0035 bridge为`SECURITY DEFINER`、`VOLATILE`、固定`search_path = pg_catalog`，`PUBLIC`不可执行，`tongxingzhe_runtime`只有最小bridge `EXECUTE`且不能读private表。旧snapshot、v1／v2 attempt、external identity、current context及排除新audit表后的业务dump逐字不变；重跑0001至0034与0035分别命中34+1 checksum skip。现有0035 fixture与并发脚本继续覆盖20项上限、排序、legacy排除、空目录、unknown／unauthorized、不可变性和撤权竞争；第一项不称current、latest或最新有效。完整套件不证明生产Auth、HTTP、token、network、真人数据或部署交付。 |
| `TEST-132` | 7CN 正式Docker从真实0001至0035建立独立旧库，精确核对35个migration和最大0035；0036 runtime release bridge不存在。fixture复用真实0029 timezone writer与0031 trusted-v2 writer建立固定publisher、两期各10条voice contact、approved_baseline channel snapshot、delegated v1 attempt、v2 attempt和固定external identity，并保存旧14字段release receipt及完整JSON字节。仅应用0036后，runtime用同一exact issuer／subject、显式project和同一request UUID重新授权，返回与旧receipt完全相同的14字段结果，不新增attempt、snapshot、账号、workspace或project。bridge必须是`SECURITY DEFINER`、`VOLATILE`、固定`search_path = pg_catalog`且只授`tongxingzhe_runtime`最小`EXECUTE`；runtime不能使用`app_private`或直接读取identity、memberships、grants、attempts、snapshots及业务表。首尾空格近似subject必须以`42501`失败且零写入。旧历史与完整data-only dump逐字不变，重跑0001至0035与0036分别命中35+1 checksum skip。现有0036 fixture继续覆盖fresh、same-key replay、legacy lineage、cross-project、unknown／disabled／view-only及no-bootstrap；完整套件不证明生产Auth、HTTP、token、network、client delivery或真人数据。 |
| `TEST-133` | 7CO 正式Docker从真实0001至0040建立独立旧库，精确核对40个migration和最大0040；0041 personal interest ordinal summary函数不存在。fixture复用真实personal context与contact submit writer，按共享CSV建立7条accepted contacts。仅应用0041后，主UTC半开区间返回3场，兴趣0、3、4各一场且下中位为3；窄区间返回2场，兴趣0、3各一场且下中位为0。函数保持`SECURITY DEFINER`与最小ACL，`PUBLIC`不可执行，runtime只有窄函数`EXECUTE`且不能直接读取contacts。升级和读取不改写旧contacts、revisions、provenance、处理命令、表行数或完整data-only dump；重跑0001至0040与0041分别命中40+1 checksum skip。现有0041 fixture继续覆盖空区间、跨项目与跨用户，不重复这些矩阵；完整套件通过不证明生产Auth、HTTP、token、network、真人联系人、统计解释或UI行为。 |
| `TEST-134` | 7CP 正式Docker从真实0001至0043建立独立旧库，精确核对43个migration和最大0043；0044 personal target response distribution函数不存在。fixture复用真实personal context、promotion target、contact submit v3与retention writer，建立三条current target links，response level为0、4、NULL，并对固定target执行旧库真实retention anonymize。仅应用0044后，runtime在固定UTC半开区间返回五行0–4分布，answered denominator为2、unanswered为1，等级0和4各为1；旧匿名化对象仍按既定非PII link事实计入。函数保持`SECURITY DEFINER`与最小ACL，`PUBLIC`不可执行，runtime只有窄函数`EXECUTE`且不能直接读取contacts、links、targets或PII表。升级和读取不改写旧contacts、revisions、links、targets、retention action、匿名化事实、表行数或完整data-only dump；重跑0001至0043与0044分别命中43+1 checksum skip。现有0044 fixture继续覆盖多关联、旧revision、作废、时间边界、空范围、跨scope、脱敏与ACL矩阵，7CP不重复这些矩阵；合成数据库证据不证明生产Auth、HTTP、token、network、真人联系人、对象身份恢复、统计解释或UI行为。 |
| `TEST-135` | 7CQ 正式Docker从真实0001至0048建立独立旧库，精确核对48个migration和最大0048；0049 personal follow-up consent ratio函数不存在。fixture复用真实personal bootstrap、promotion target、contact submit v3与0048 opt-in writer，建立固定active personal context、同一project的三条current contact-target links（yes、no、unknown），且接触早于enabled opt-in。仅应用0049后，runtime以exact issuer／subject和显式project、metric与UTC半开区间读取旧期间，返回ready：yes=1、no=1、denominator=2、unanswered=1、percentage_basis_points=5000；unknown只计unanswered，不进入分母。当前enabled可以回看配置前接触，读取不改写旧contacts、revisions、links、project、opt-in versions、表行数或完整data-only dump。bridge保持`SECURITY DEFINER`与最小ACL，`PUBLIC`不可执行，runtime只有窄函数`EXECUTE`且不能直接读取contact、link、opt-in或PII表；重跑0001至0048与0049分别命中48+1 checksum skip。现有0049 fixture继续覆盖2/3舍入、NULL／拒答／N/A／零分母、旧revision、作废、项目／身份／期间、disabled与unconfigured矩阵，7CQ不重复这些矩阵；合成数据库证据不证明生产Auth、HTTP、token、network、真人联系人、统计解释、历史as-of查询或UI行为。 |
| `TEST-136` | 7CR 正式Docker从真实0001至0051建立独立旧库，精确核对实际50个migration和最大0051，仓库没有0050 migration；0052 export-events表、private exporter与runtime export bridge均不存在。fixture复用真实0029 timezone writer、0031 trusted-v2 release writer与0033 runtime read path，建立固定project、approved_baseline旧snapshot、delegated v1／v2 attempts、active external identity、仅view grant和唯一旧read audit，并保存旧snapshot、attempts、identity、grant、read audit与完整旧业务dump。仅应用0052后，旧view-only identity仍可读取同一旧snapshot并按既定语义新增一条read audit；追加独立`export_management_reports` grant后，runtime导出同一旧snapshot，`export_document`固定为四键`export_contract_id`、`snapshot_id`、`released_at_utc`、`report`，其中`report`等于旧`protected_report`，UTC时间为毫秒格式且不暴露授权证据。export只追加独立value-free export audit，不因export追加普通read audit；view与export capability及授权证据分离，`PUBLIC`不可执行，runtime只有窄bridge `EXECUTE`且不能直读private快照、attempt、read／export audit、identity、grant或业务表。旧历史与其他业务数据保存，重跑0001至0051与0052分别命中50+1 checksum skip；既有0052 fixture继续覆盖view-only／export-only／release-only、legacy、cross-project、重复／错误与ACL矩阵，7CR不重复这些场景。数据库证据不把jsonb文本声明为canonical UTF-8 bytes，也不证明生产Auth、HTTP、token、network、文件交付、真人数据或部署完成。 |
| `TEST-137` | 7CS 正式Docker从真实0001至0056建立独立旧库；仓库没有0050 migration，因此实际为55个migration，最大版本为0056。fixture复用真实0029 timezone writer与0031 trusted-v2 writer，建立固定channel approved_baseline snapshot及同UUID的delegated v1／v2 attempts，再用旧v1 writer建立另一UUID的v1-only legacy attempt；current-city attempts表与共享`management_report_release_request_claims`表在升级前均不存在。仅应用0057后，共享ledger恰有两条channel claim：同UUID的v1／v2 attempts只去重为一条，v1-only UUID保留一条，current-city family为0；ledger只保存`release_request_id`与`release_family_id`两个字段，不虚构时间事实，也不保存report或其他报告值。旧snapshot、attempts、旧行与业务dump保持不变；重放0001至0056命中55个checksum skip，重放0057命中1个skip，ledger仍为两条，55+1 replay不重复写入。既有0057 fixture继续覆盖schema、ACL、trigger、current-city与cross-family矩阵；7CS只补旧channel历史回填。合成数据库 staged proof只证明migration、真实旧writer、UUID去重、value-free ledger、不可变性与幂等，不证明生产Auth、HTTP、token、network、部署或服务交付。 |
| `TEST-138` | 7CT 只验证文档合同：Product Spec 的 `ORG-041`–`ORG-048`、Slice 7 current status 与说明书 3.52／`MANUAL-128` 逐项覆盖 owner 申请／恢复、数据库UTC与720小时半开窗口、当前 `deletion_request_id` cycle selector、状态、exact replay／drift／deadline、恢复期冻结、目录、期满、受控purge和value-free tombstone。运行 Markdown links、diff 与 no-slop 检查；#350 readiness不作为实现证据，本票不证明DB、HTTP、Flutter、清除、备份或真人平台。 |
| `TEST-139` | 删除入口资格的 DB reader 验证 exact identity、active 账号空目录、current owner 与 membership 半开区间、projectless／多 owner、restored 与 pending／due 排除、只读及 runtime 最小 ACL；0105→0106 升级、checksum 重放和 dump／restore 保留既有数据。HTTP 与 Flutter 继续验证固定 UUID-only 合同、失败关闭、目录取交集、会话隔离以及撤权后 POST 重新授权。合成证据不证明生产身份、部署、真人平台或终结清除。 |
| `TEST-140` | 7DN 只验证文档合同：Product Spec 的 `PII-007`／`PII-010`、ADR-0041 与说明书 `MANUAL-129` 逐项覆盖个人空间 capability、UTF-8 四列 CSV、预览 receipt 绑定与 15 分钟半开期限、精确重复信号、明确另建、stale preview、best-effort 非唯一性边界、整批原子写入、精确重放和 value-free 审计。运行 Markdown links、diff 和 no-slop 检查；本票不证明 parser、DB、HTTP、Flutter、真实 PII、生产授权或部署。 |
| `TEST-141` | 7DR 只验证文档合同：Product Spec 的 `PII-006`／`PII-011`、ADR-0040 与说明书 `MANUAL-130` 逐项覆盖个人／组织 capability 边界、workspace-wide active assignment 范围、15 分钟 `password` AMR 与 refresh 排除、canonical JSON exact keys／顺序／null、下载 headers、稳定失败和零部分资料。还要覆盖 value-free 审计、`export_event_id` 绑定、`prepared` 结果、重试新 event 与客户端内存边界。运行 Markdown links、diff 和 no-slop 检查；本票不证明 DB、Backend、Flutter、生产 JWT AMR、真实 PII、六平台保存／分享或部署。 |
| `TEST-142` | 7DV 覆盖 artifact 未准备时阻止 delivery、准备后不自动下载、第二次明确操作传递原始 bytes／固定 MIME／文件名、无第二次 export GET、双击去重、失败后同 artifact 重试、非 Web unavailable，以及身份／上下文／capability／在线状态／页面生命周期／请求代次变化后的迟到结果隔离。Web adapter 另覆盖 anchor 与 object URL 清理；既有管理报告行为必须保持。测试只证明浏览器下载请求，不证明文件保存、生产 AMR 或原生交付。 |
| `TEST-143` | 7DW 只验证文档合同：Product Spec 的 `PII-008`／`PII-009`／`PII-013`、ADR-0042／0043 与说明书 `MANUAL-132` 逐项覆盖个人／组织边界、双 capability、精确候选、15 分钟 receipt、双对象上限、逐字段来源、原事实保留、合并代次 writer 约束、来源分开的项目关系、原子拆分、较早保留截止、到期双端匿名化、既有 PII 导出和 value-free audit。运行 Markdown links、diff 和 no-slop 检查；本票不证明 DB、Backend、Flutter、生产授权、真实 PII、并发安全或部署。 |
| `TEST-144` | 7DX 从真实 0112 baseline 升级 0113，保留旧资料、CSV import／PII export 行为及 context 函数 OID／owner／ACL；fresh check／fixture 与独立会话脚本覆盖资料 revision、exact identity、双 assignment、同空间／类型、精确信号、单 command snapshot、15 分钟半开 receipt、漂移 validator、value-free audit、固定 100 行 cleanup、runtime 最小 ACL、checksum 和 restore。合成 PostgreSQL 证据不证明候选发现、调度／60 分钟 SLA、Backend／HTTP／Flutter、active merge／split、生产授权或真实 PII。 |
| `TEST-145` | 7DZ 从真实 0113 baseline 升级 0114，保留 preview／validator／cleanup 函数 OID／owner／ACL、既有 receipt、target、contact link、项目关系／revision 及 CSV import／PII export 行为。fresh check／fixture 覆盖 value-free immutable ledger、runtime ACL、无 active generation 的旧 writer 结果、受控 generation 的唯一绑定、multi-target、void 复制、caller 伪造和失败零部分写入。四场独立会话竞争核对 exact blocker／waiter 与 activation／writer 两种线性化结果。完整套件另覆盖 checksum、organization purge FK inventory 和 dump／restore。合成 PostgreSQL 证据不证明 receipt consumption、runtime active merge、个人—机构或 retention／assignment fence、合并投影、split、Backend／HTTP／Flutter、生产授权、真实 PII 或部署。 |
| `TEST-146` | 7EA 的 0114→0115 验证应保留旧关系／revision、retention 历史、preview／generation 函数 OID／owner／ACL 与 CSV import／PII export 行为，并覆盖既有历史不回填、新关系及 created revision 的创建时双端 binding、ended revision 的结束时双端 binding、两端属于不同 generation、caller 篡改／错误 member／workspace／type 拒绝、整笔零部分状态、匿名化 active member 失败关闭、匿名化非 member 时结束关系并绑定另一端代次，以及 activation／writer／匿名化并发。还应验证 runtime 无 activation／binding 权限、checksum 与 restore。合成 SQL 证据不证明 retention renewal／policy、到期双端清除、独立 assignment end、receipt consumption、runtime merge、合并投影、split、Backend／HTTP／Flutter、生产授权、真实 PII 或部署。 |
| `TEST-147` | 7EB 从真实 0115 baseline 升级 0116，保留 target、关系／revision、retention event、policy、preview／generation 函数及被替换函数的 OID／owner／ACL、历史 event JSON、既有 CSV import／PII export 行为；覆盖无 active generation 时的 renewal、anonymization、policy、稳定错误与 exact replay 结果，并证明 exact replay 不进 fence。独立会话验证 activation／renewal、activation／policy 与 renewal／policy 的两种顺序，锁后取时和跨 cutoff 失败、等待后重授权、current due 按当前 policy 更新而历史 `review_due_at` 不变、失败零部分状态、runtime 无 activation 权限、checksum 与 restore。Markdown links 与 `git diff --check` 通过；合成 SQL 证据不证明到期双端清除、独立 assignment end、receipt consumption、runtime merge／split、Backend／HTTP／Flutter、生产授权、真实 PII、部署或物理清理 SLA。 |
| `TEST-148` | 7EC 从真实 0116 baseline 升级 0117，保留旧 preview／validator／cleanup／activation 函数 OID、owner 与 ACL、既有 receipt 和历史；fresh／upgrade checks 覆盖 request exact replay、actor/request 隔离、receipt 单次消费、cleanup 后 replay、失败零部分状态、runtime ACL、checksum 与 restore。独立会话验证同 request replay、不同 request 竞争同 receipt、activation／cleanup 两种顺序及 activation／既有 fenced writer 两种顺序，并核对精确 blocker／waiter。Markdown links 与 `git diff --check` 通过；合成数据库证据不证明 runtime merge、到期双端清除、独立 assignment end、合并投影、split、Backend／HTTP／Flutter、生产授权、真实 PII 或部署。 |
| `TEST-149` | 7ED 的 0117→0118 upgrade fixture 在真实 0117 baseline 建立 preview／activation，再校验 target、assignment、retention、preview、generation、activation 历史保持不变，runner 验证 0118 checksum replay。Fresh check／rollback fixture 覆盖函数与 event table 的最小 ACL、append-only、身份／workspace／project 授权、last-assignment merge 拒绝、exact replay／身份漂移、单一 event，以及失败不改 target／retention；独立会话脚本核对同 assignment 双调用一致时间和 end-first／activation-first 的精确等待、零副作用。全套恢复流程沿用 runner 既有 dump／restore；这些 synthetic PostgreSQL 证据不证明 runtime 执行权、Backend／HTTP／Flutter、生产身份、部署或真实 PII。 |
| `TEST-150` | 0118→0119 专用 upgrade fixture 从真实 0118 历史数据升级并核对五类来源事实、target、assignment、retention、preview 与 merge history 保留及 checksum replay。结构检查与 rollback fixture 覆盖 manifest、12 列 value-free event、owner／ACL／immutability、安全属性和锁序；独立会话覆盖双 end、事实 writer 与 end、activation／assignment end，以及 PII export 的 target 锁顺序。全套恢复流程重跑结构检查与 fixture；synthetic PostgreSQL 证据不证明完整 split、runtime／Backend／HTTP／Flutter、生产授权、真实 PII 或部署。 |
| `TEST-151` | 0119→0120 专用 upgrade fixture 保留旧 end event、五类来源事实、target、assignment、retention、preview 与 merge history，并验证 checksum replay。结构检查和 rollback fixture 覆盖互斥 operation／reason、旧 end replay、minDue 截止、双端原子匿名化、同时间 retention events、manifest、权限与失败回滚；独立会话核对竞争及与 renewal、policy、known-source end、事实 writer 和 PII export 的锁序。synthetic PostgreSQL 证据不证明 batch dispatcher、scheduler、生产 SLA、完整 split、runtime 或真实 PII。 |
| `TEST-152` | 0120→0121 专用 upgrade fixture 保留 activation 来源指针、end／expiry event 与既有历史并验证 checksum replay。结构与行为检查覆盖只读 snapshot、v2 来源选择、NULL／旧 v1／错误来源、context／assignment／due／终结拒绝、两端关系和 current facts；独立会话核对 snapshot 一致性与下一次读取，不要求 fence 阻塞。synthetic PostgreSQL 证据不证明返回后的授权、runtime、应用层、缓存、部署或真实 PII。 |
| `TEST-153` | 0121→0122 专用 upgrade fixture 保留 0121 与既有历史并验证 checksum replay。结构、行为和并发检查覆盖 exact 外部身份映射、active personal owner、两项 capability、单 command 调用 0121 一次、两条来源 `viewed` 审计及任一失败时全回滚，并验证上层 VOLATILE、下层 STABLE 零写入、PUBLIC／runtime 无 EXECUTE 和既有 JSON／NULL 合同。证据限于 synthetic PostgreSQL，不证明生产身份、生产用户功能或清理 SLA。 |
| `TEST-154` | 0122→0123 upgrade 保留私有 reader 与既有历史并验证 checksum／restore。DB 与 Backend integration 覆盖精确身份、零 bootstrap／修复、personal current project、最小 runtime EXECUTE ACL、两步授权、缺 capability 不调用审计 bridge、两步间撤权、strict parser、auth-first 与 UUID-only route、no-store 和错误脱敏。也验证 DB 审计提交后 parser／HTTP 失败仍可留有两条 `viewed`。synthetic JWT／PostgreSQL／HTTP 证据不证明生产身份、真实 PII、客户端收件或 SLA。 |
| `TEST-155` | Flutter focused tests 覆盖 0123 GET 的严格 JSON／UTF-8／no-store 合同、畸形响应、一次 401、不可变 DTO、取 token 与响应期间的身份 ABA 和 close；controller tests 覆盖资格门禁、selector 与 scope 变化时清除结果、请求代次隔离、会话流 error／done、同 subject token 更新及保留借用资源。synthetic Flutter／HTTP 证据不证明生产身份、UI 接线、真实 PII 或部署。 |
| `TEST-156` | 0123→0124 upgrade 保留旧历史与 0119 manifest 函数身份／权限，核对原 fingerprint 字节合同和 checksum replay。Fresh／rollback fixture 与独立会话检查覆盖 v1／v2、NULL binding、五类事实／七种 metadata variant、全部历史 revision、owner／current project／两端 assignment／due／ended 门禁、只读 snapshot 与旧 fingerprint 的锁后冲突拒绝、最小 ACL 和 dump／restore。synthetic PostgreSQL 证据不证明生产身份、真实 PII、完整 split 或用户功能。 |
| `TEST-157` | 0124→0125 upgrade 保留旧函数、事实、manifest／plan 和 end／expiry replay，验证 checksum／restore。结构、行为与独立会话检查覆盖单 command 资格／plan／双审计、任一审计失败全回滚、exact identity 零 bootstrap、最小 ACL、上下层 volatility 和事实／撤权 snapshot。Backend unit 与真实 JWT／runtime HTTP 核对 auth-first、两步间撤权、七种 metadata、跨项目历史、重复键、parser／提交失败及旧 projection；Flutter VM／Chrome tests 核对不可变 DTO、原字符串／顺序、scope／caller／ABA 围栏、401 与 close。synthetic 证据不证明生产身份、真实 PII、UI、部署或完整 split。 |
| `TEST-158` | 独立 projection panel widget tests 核对首次零请求、明确读取、loading／失败／重试／资格失效、generation／依赖替换和借用资源未关闭。验证字段来源、NULL 不回退、两端独立 stage／alias／note／facts、旧／NULL binding、empty、person／institution、中英文、窄屏大字、键盘展开与 Reduce Motion，以及无编辑／拆分／导出动作。VM／Chrome、全量 Flutter 与有界真实渲染核对布局；synthetic 证据不证明生产身份、真实 PII、native 设备认证或部署。 |
| `TEST-159` | 0126 fresh／upgrade／checksum／restore 与 exact PID 并发测试验证 20／21／多页、nil／max、资格过滤、零 bootstrap／修复、每实际 member 审计及全回滚，保留旧读取与终结重放。Backend 真 HTTP 与 Flutter 原生 wire 对账；gateway／controller／panel 的 VM／Chrome、入口门禁、App 资源关闭和有界渲染验证仅当前页选择、无自动 PII 读取、翻页／刷新／资格失效清除及无持久缓存。 |
| `TEST-160` | 0127 fresh／upgrade／checksum／独立恢复核对所有旧函数／读取／历史不变，新增业务值与 ledger 分离、资格、live 精确重放／漂移、metadata-only READ ONLY 预检、未知不从旧 binding 推断、旧 end 拒绝，以及 expiry 清除和故障全回滚。exact PID 并发覆盖 stage／end／expiry、相同 request 漂移和锁后撤权，验证来源事实不改写、失败无部分状态及仅处置当前代次。 |
| `TEST-161` | 0128 fresh、真实 0127→0128 upgrade、checksum 与独立恢复验证旧 writer／读取／历史和 guard OID／ACL 保留；覆盖双类型、raw TEXT、NULL、两来源、A 写回／B 当前、实际 pull／去标识 outbox、终结精确重放及全输入／冲突／确认不足拒绝。故障与 exact PID 并发核对全业务状态回滚、预锁后 pending 增长、ordinary revise／stage／expiry 顺序、请求漂移及锁后撤权。 |
| `TEST-162` | 0129 fresh／真实 0128 upgrade／checksum／独立恢复核对原函数、权限与数据不变；验证历史、多项同／异来源、已有同源冲突／异源保留、NULL／旧 binding、跨项目、规范化映射与严格 shape。READ ONLY／READ COMMITTED exact-PID 竞争验证单 command snapshot、零写入和无行锁，普通修订仅改变新指纹，撤权后的新 command 拒绝。 |
| `TEST-163` | 0130 fresh／真实 0129 upgrade／checksum／独立恢复验证旧函数及数据保留、最小 ACL 和 17 条精确 FK。覆盖双类型、历史多项、同／异源冲突、显式 older／current、旧问卷与 answers、跨项目、原 binding、全部实际应用及 current 恢复、精确重放和漂移。两个独立活动代次共用接触时，保留旧 nonpair binding，新 revision 绑定其实际代次；一个代次结束与重放不改变另一个代次的活动状态。故障注入及 exact-PID 并发核对完整预锁、pending 增长、普通 revise／stage／expiry、锁后撤权、child 预占和全业务状态回滚。 |
| `TEST-164` | 0131 fresh／真实 0130 upgrade／checksum／独立恢复核对旧函数与全部旧数据不变、私有 ACL、typed 不可变回执和六条精确 FK。混合普通／多 pair、较早端到期、pending 与第二端失败、清除抑制、精确／空重放、新请求重试及 child 预占验证逐项结果；非 RC 的首次与重放零写入拒绝。exact PID 并发覆盖完整预锁、旧／新 batch、renewal／policy／assignment／confirm／expiry、撤权和真实 55P03，40P01 注入须整批传播，不伪称真实 deadlock 复现。 |
| `TEST-165` | 0132 fresh／真实 0131 upgrade／checksum／独立恢复验证 confirmer 仅增加隔离门禁，OID／owner／ACL／其余 metadata 与全部旧业务数据保留。REPEATABLE READ、SERIALIZABLE、READ UNCOMMITTED 的首次与真实 terminal replay 均拒绝固定 0A000 且零写入；READ COMMITTED 的实际历史确认、原回执重放及原 14 项 exact-PID 并发继续通过。 |
| `TEST-166` | 0133 验证账号申请／恢复、精确与旧 cycle 重放、720 小时／DST／截止点、未知／deleted／无来源 pending、sole-owner／组织恢复期、多 owner、原关系及个人／组织事实不变、不可变 claims／audit、故障全回滚与封闭 ACL。指定 PID／精确锁覆盖同 request、同账号不同 request、双 owner、owner／membership／status 变化和恢复等待后到期；三个非 RC 模式的首次与重放均零写入拒绝。真实 0132 upgrade 冻结旧数据与函数 OID／owner／ACL／定义，无来源 pending 的失败迁移零残留；checksum、完整 Docker 与独立恢复继续验证。 |
| `TEST-167` | 0134 用真实 personal writer、邀请接受与项目分配验证五字段 allowlist、合法时区、revision／projection 一致、预览期限、来源修订／作废、一次贡献及冻结重放；PII／答案／地点／文本不复制，旧表逐值不变。普通组织删除期间拒绝新预览和旧确认重放且全部业务状态不变；真实恢复后可首次贡献，旧回执和副本继续冻结。普通账号 pending 期间拒绝新预览、首次确认和旧回执重放；同周期恢复后删除前有效预览可首次确认，原关系和旧回执不变。指定 PID／精确锁覆盖双 request、撤权、归档、账号／组织删除、来源变更和等待后到期；三个非 RC 模式均零写拒绝。验证写入故障、不可变／解除引用、两组织 purge 保留与失败回滚、UUID tombstone、严格 FK inventory、真实 0133 升级、checksum 和独立恢复。 |
| `TEST-168` | 0135 验证 due pending cycle、多组织与未确认 preview、单边引用、空集及精确重放；期限前／restored／旧 cycle／状态和来源矛盾零写拒绝。UPDATE／completion 故障须全回滚，核心副本及其余旧事实逐值不变，解除后组织 purge 继续成功。精确 PID／锁覆盖 cycle、request→user→governance、等待后状态／期限、晚到范围重试及 purge 两序；三个非 RC 模式首次／重放拒绝。真实 0134 升级不改旧 OID／owner／ACL／定义或事实，checksum、完整 Docker 与独立恢复继续验证。 |
| `TEST-169` | 0136 验证真实 activation／两类 pair、多事件不去重、精确 live replay／typed 漂移、完整授权／分配／retention、header／payload 故障回滚、metadata 无业务值／业务哈希且真正 READ ONLY。旧 end／接触确认因新 pending 零写拒绝；真实 pair expiry、精确 receipt、删除故障全回滚与 mixed batch 无关项继续。精确 PID／request／fence 并发覆盖 stage 与 split／expiry 两序、撤权和等待后到期，三个非 RC 模式首次／重放拒绝；严格七条 FK、真实 0135 升级、checksum、完整 Docker 与独立恢复保留旧事实及函数身份。 |
| `TEST-170` | 0137 用真实两类 pair／多项目／多 pending 验证已有和无当前关系、完整 JSON、canonical UUID／顺序、同值不去重、metadata-only hash 和空集。shape／遗漏／重复／foreign source、stale known／pending、缺少 current revision 或非法 generation member 零写拒绝。合并前 NULL 关系的真实 ordinary revision 可绑定当前代次，旧指纹失效、刷新后返回真实 revision binding；synthetic 业务值变化不改变 metadata 指纹。READ ONLY 实际成功，全部旧业务、audit、context、fence 与函数 catalog 保留；真实 0136 升级、checksum、完整 Docker 和独立恢复继续验证。 |
| `TEST-171` | 0138 验证双类型、多项目／来源、多项同值历史、current／older pending 明确选择、raw 值／原时间与旧历史／parent binding 保留。缺关系、接触 pending、形状／完整集／三指纹／选择／资格／due 拒绝均零写；精确重放和逐步故障回滚覆盖 metadata、history、current、end 与 payload。指定 PID／锁覆盖普通 writer、stage、expiry 和锁后变化，三个非 RC 模式首次／重放拒绝。真实 0137 升级、严格 FK、checksum、完整 Docker 与独立恢复保留旧事实及除两项必要 guard 外的函数定义。 |
| `TEST-172` | 0139 用普通 other 历史和真实 0138 已确认的 other pending 验证撤回／到期匿名化成功、仅固定占位详情残留、原敏感文本清除、其余事实与上下文保留及精确重放。non-other 仍 NULL，缺 other 详情仍拒绝，清除故障全回滚。真实 0138 升级逐值保留旧数据，唯一匿名化子句之外的函数 body／OID／owner／ACL／config 不变；checksum、完整 Docker、既有并发与独立恢复继续验证。 |
| `TEST-173` | 0140 验证 person／institution、多原项目及已有／缺失关系混合、同值 pending、明确 current／pending 与空 acknowledgements。真实初始化须为阶段 0、active、无备注、revision 1、真实 actor／锁后时间及 binder，零新增接触／同意／续期；归档原项目拒绝新进入。输入、原三指纹、acknowledgements、权限／due、接触 pending 及逐步抑制／故障全部零写，伪造 origin 拒绝；普通编辑／匿名化后精确重放不恢复原值。指定 PID／锁覆盖普通真实项目进入、更新、stage、expiry、请求与锁后资格，非 RC 首次／重放拒绝。真实 0139 升级、385 条严格 FK、checksum、完整 Docker 与独立恢复保留旧 rows 和 catalog。 |
| `TEST-174` | 0141 用真实 person／institution 的历史／多项／同值接触及项目 pending 验证同快照 nested 结果等于原 0129／0137、四键与复合 SHA-256、canonical UUID／顺序和精确 TEXT ID、原项目范围及有无当前关系。READ ONLY 成功，空单类、非法形状／完整集／source、陈旧三指纹及失效范围零写拒绝；全部业务、audit、context、fence 与旧 catalog 保留。exact-PID 测试 gate 证明真实 stage 增长或撤权可先提交、reader 仍返回完整旧 snapshot，下一 command 刷新或拒绝。真实 0140 升级、checksum、完整 Docker 与独立恢复继续验证，无新 FK。 |
| `TEST-175` | 0142 验证两类对象、多原项目、历史／多项／同值 pending、明确 older／current、原 answers／provenance／nonpair links／关系历史和 binding 保留，无新关系或 project_entry。缺关系、两类输入与四指纹、资格／due、任一步故障或抑制均全回滚，伪造共同 receipt 不放行；两类 canonical 重放及普通编辑／匿名化后重放不恢复旧值。指定 PID／锁验证完整预锁、ordinary／两类 stage／expiry／request／撤权／scope／due 与 nonpair 等待，非 RC 首次／重放先拒绝。真实 0141 升级仅四个必要旧函数 body 精确变动，旧 rows／catalog 和新 FK 的 RI trigger 分别核对；严格 inventory 为 388，checksum、完整 Docker 与独立恢复通过。 |
| `TEST-176` | 0143 验证双类型、同槽两类 pending、历史／多项／同值／旧候选、已有槽与缺失槽及空确认。真实初始 rev1 的 actor／时间／stage 0／active／project_entry／binding 正确，原事实、答案、来源及非配对链接保留。错误确认、其他缺失关系、权限／due／指纹变化、初始化及 metadata 静默篡改、内层应用／end／双消费故障均整批回滚。真实 PID／锁覆盖完整预锁和普通进入／关系竞争，六组非 RC 首次／重放拒绝。真实 0142 升级只允许旧初始化块精确提取及新增 FK 的 RI triggers，严格 inventory 为 396；checksum、完整 Docker 和独立恢复通过，不恢复后来编辑或匿名化的数据。 |
| `TEST-177` | 0144 fresh／真实 0143 upgrade／checksum／独立恢复确认旧受限 confirmer 只增加一次隔离门禁，OID／owner／ACL／其余 metadata、全部旧函数与业务数据保留。三种非 RC 的首次与真实终态重放均精确拒绝 0A000 且零业务写入；原 RC 单项确认、旧回执、漂移及全部 exact-PID 并发继续通过。无新表或外键。 |
| `TEST-178` | 0145 验证两个私有终结入口的 12 组非 RC 首次／重放拒绝及完整状态不变。真实 0144 升级保留两种原回执、旧数据、完整函数 catalog 和元数据，checksum 重放后仍在只读 READ COMMITTED 中返回原回执。fresh、原并发与独立恢复继续通过结构检查。 |
| `TEST-179` | 0146 验证 v2 激活的三种非 RC 首次和三种重放精确拒绝，完整业务状态不变。真实 0145 升级保留原请求、审计、活动成员、业务数据和完整函数 catalog。checksum 重放后仍在只读 READ COMMITTED 中返回原代次。fresh、既有锁后撤权与独立恢复继续验证。 |
| `TEST-180` | 0147 验证结束分配的六组非 RC 首次／重放拒绝和完整业务状态不变。真实 fence 等待后提交撤权，READ COMMITTED 首次返回 42501，分配仍活动且无结束事件。真实 0146 升级与 checksum 重放核对旧业务数据、完整函数 catalog 和原回执。fresh 和独立恢复验证门禁位置、私有 ACL 与现有行为。 |
| `TEST-181` | 0148 验证旧版私有 v1 激活在三种非 RC 模式下返回固定 0A000 且业务状态不变。READ COMMITTED 等待真实 fence 期间提交账号删除申请后返回 42501，无代次或成员写入。真实 0147 升级与 checksum 重放核对已提交代次、旧数据及函数 catalog。fresh 和独立恢复检查门禁位置及私有 ACL。 |
| `TEST-182` | 0149 验证私有双对象预览在三种非 RC 模式下返回固定 0A000，业务状态不变。结束分配提交后，旧快照被拒绝，新 READ COMMITTED 返回 42501，两者均不新增预览记录。真实 0148 升级与 checksum 重放核对原收据、查看事件、预览审计及函数 catalog。fresh 和独立恢复检查门禁位置及私有 ACL。 |
| `TEST-183` | 0150 验证私有接触暂存的三种非 RC 首次及精确重放拒绝，业务状态不变。真实账号删除申请提交后，旧快照返回 0A000，新 READ COMMITTED 返回 42501。真实 0149 升级和 checksum 重放核对原 header、payload、业务状态及函数 catalog。fresh 和独立恢复检查门禁位置及私有 ACL。 |
| `TEST-184` | 0151 验证私有授权投影的三种非 RC 调用返回固定 0A000，输入校验仍优先，拒绝不改变业务和审计。真实项目切换提交后，旧快照返回 0A000，新 READ COMMITTED 调用旧项目返回 42501；合法当前项目读取保留原双来源文档及两条 viewed。真实 0150 升级与 checksum 重放逐值保留原投影、业务与函数 catalog。fresh、原单语句并发及独立恢复检查继续运行。 |
| `TEST-185` | 0152 对拆分预检和代次目录分别验证三种非 RC 固定 0A000、完整状态不变、合法 RC 原结果及每成员一条 viewed。两个真实项目切换各有旧 RR 拒绝与 fresh RC 42501；0125 保留 NULL generation 优先，RC 保留原 context 校验，其他已进入函数的非 RC 调用先受门禁限制。真实 0151 升级及 checksum 重放保留原预检、目录、代次、收据、四条审计、全部业务与函数 catalog。原单语句并发、fresh 和独立恢复继续执行。 |
| `TEST-186` | 0153 通过正常创建、策略、v3 接触提交和续期 writer 验证跨会话时区的绝对截止一致；首次续期包含更晚的有效接触，事件、返回值和当前截止相同。固定日期覆盖月末、闰年、DST 与东西时区，复核窗口为连续 720 小时。真实 0152 升级及 checksum 重放保留全部旧业务数据、历史续期事件和原回执；完整函数 catalog 只允许三处算术变化。fresh、既有并发与独立恢复继续验证，不据此声称生产已部署。 |
| `TEST-187` | 0154 验证 32 次刚生效的合法 grant、版本与完整 provenance、未来和过期 grant 的零写拒绝，以及配置回执精确重放。正式 fixture 在真实 0153 基线先复现 42501。真实升级及 checksum 重放逐值保留全部旧业务数据、历史回执和完整函数 catalog，仅 configure 的时间表达式可变；fresh、既有配置和报告发布、并发及独立恢复继续验证。 |
| `TEST-188` | 0155 验证三种非 RC 首次与精确 replay 均以固定 0A000 零写拒绝，原输入 22023 仍优先；RC 初始配置、版本推进和原回执逐值保留。真实独立事务先固定旧 RR、再提交 grant 撤销，旧快照拒绝且完整业务状态不变，fresh RC 返回 42501。真实 0154 升级和 checksum 重放保留两个旧版本、回执、全部业务与完整函数 catalog，仅门禁插入可变；fresh、既有并发及独立恢复继续验证。 |
| `TEST-189` | 0156 验证 reader 及原 candidate bridge 的三种非 RC 调用以固定 0A000 零写拒绝，NULL／metric 输入 22023 仍优先；RC 未配置、enabled、disabled 的原 JSON 和窄角色权限保留。真实 0155 上先固定旧 RR，再提交 grant 撤销，正式脚本复现仍返回原 enabled 配置并明确失败；0156 后旧 RR 返回 0A000，fresh RC 返回 42501，完整业务状态不变。真实 0155 升级和 checksum 重放保留原 read／bridge 文档、两个版本及 write 回执、全部业务与完整函数 catalog，仅 reader 门禁插入可变；fresh、既有并发和独立恢复继续验证。 |
| `TEST-190` | 正式 0157 fixture 在真实 0156 基线对 Unicode 首尾空白返回空提示而失败，普通空格对照通过；0157 验证 CSV 同文件及已有对象、双对象预览与 receipt validator 的一致信号，空白空值无信号，电话大小写、标点和内部空白不归一，email 保留原 lower 比较。真实 0156 升级和 checksum 重放逐值保留全部业务状态、完整函数 catalog 及已完成 CSV 回执，仅三个旧函数的比较表达式和新增 helper 可变；待确认 preview 的提示改变后返回 stale preview。fresh、旧 0111／0113 checks 与 fixtures、独立恢复继续验证。 |
| `TEST-191` | 真实 0157 基线通过普通 preview／confirm 接受 tab 电话和 NBSP email 并保留非空值。0158 验证新版本 2 在原长度校验前归一化全部 Unicode White_Space 与 BOM，空姓名拒绝、可选空字段为 null、内部字符保留；新完成请求对归一化等价输入返回原回执。真实 0157 升级和 checksum 重放保留全部旧业务状态、版本 1 canonicalizer、原对象及已完成回执，旧 tab 载荷漂移仍返回 23505；字段会改变的旧待确认回执 stale 且零建立，不变的旧回执可确认。fresh、既有 checks／fixtures 和独立恢复继续验证，完整函数 catalog 只允许本次预期变化。 |
| `TEST-192` | 真实 0158 普通 stage 接受并保存 U+202F 备注和 U+00A0 other 详情，分别单独输入也被接受；tab 对照返回原 22023，实际内容对照成功。0159 验证非 null 全 Unicode White_Space／BOM 字段的新请求返回原 22023，实际内容及原长度边界保持原值。真实 0158 升级和 checksum 重放保留旧全空白 payload、receipt、全部业务与函数 catalog，仅 stage 增加一处首次请求检测。旧请求成功重放保留业务事实和回执，并沿用原 fence epoch 推进；新请求拒绝与 typed 漂移错误均完整回滚。fresh、既有 checks／fixtures 和独立恢复继续验证。 |
| `TEST-193` | 真实 0159 中，2600 字节低压缩 contact ID 使用短独立 command，普通 submit／revise／stage 成功，0128 audit 索引与 0130 processed command 主键报 54000，各重复两次且短 ID 对照成功。0160 验证 0128／0130／0142／0143 四入口的长 ID 确认、64 字节对照、2048／2049 UTF-8 字节边界、新旧键预占、typed 漂移和晚期 end 故障整批回滚。真实 0159 升级及 checksum 重放须保留全部旧业务与函数 catalog，仅六个旧 body 按预期变化；旧可压缩长 v1 完成回执零写重放，原四入口 pending 可继续确认。fresh、既有 checks／fixtures 与独立恢复分别验证。 |
| `TEST-194` | 真实 0160 基线中，2670 字节低压缩 contact ID 用短 command 完成普通 submit／revise／stage，0128 metadata 唯一索引报 54000。0161 验证四入口的短／长 ID、精确 raw/key 映射、同 contact 复用 key、显式错误 key 拒绝、精确重放和晚期 end 故障整批回滚。真实 0160 升级逐字段保留四表旧值和已完成回执，所有旧函数完整 catalog 不变，原 pending 可确认。fresh、checksum、401 项 FK inventory、contacts→map 级联清理、既有 fixtures 与独立恢复分别验证。 |
| `TEST-195` | 真实 0161 基线以 Havana 周日起始、第一次 00:30 运行普通首版 save，旧 cycle start 在未来，已写版本后返回 SQL NULL；第二次 00:30、UTC／Chicago 对照正常。0162 验证两次午夜取同一首次边界、Casey 三小时回拨中间的前日 23:30 仍归新周期、正常／gap 对照和相邻周期衔接。真实升级逐字段保留计划、版本和 effective 时间，旧异常版本的历史读取／重放 NULL 不被改写，完整旧函数 catalog 仅两个 cycle helper 的 prosrc 按预期变化。fresh、checksum、既有 fixtures 与独立恢复分别验证。 |
| `TEST-196` | 真实 0162 以 Apia Friday 周期正常保存并修改目标，先复现 until 晚于下一 start 一天、新目标延迟生效。0163 验证初始周期、下一版 effective、边界前／正好／后场次、三种连接时区及 UTC、Apia Saturday、历史 Havana fold／gap、Casey 和 Chicago 对照；保留 requested 设置的原下一周期策略。真实升级逐字段保留全部旧行、旧 pending 时间及完整函数 catalog，只改 document／save 两个 prosrc；旧 replay 零写而派生 until 更新，fresh、checksum、既有回归和独立恢复分别留证。 |
| `TEST-197` | 固定官方旧 PG16.14 上的真实 0163 经正常 empty 发布、dump／restore 到当前镜像，先验证旧冻结 UTC periods 被重算造成读取失败；正式 0164 后原 protected_report／receipt 保持逐值相同，详情恢复、审计增量准确且重放不新增发布事实。fresh 未冻结文档仍按当前 resolver，变造 periods／fingerprint 拒绝，四 family 正常回归保留。另以回滚事务 resolver 故障单元验证精确冻结来源不重算。真实升级保留全部旧业务行和完整 catalog，只改四个 prosrc，checksum、完整 Docker 和独立恢复分别验收。 |
| `TEST-198` | 正常 consent 项目的 8000 UUID 路径先通过，合法 8abc 同 prefix/tail 的 producer 完成而原 validator／release 抛22023；正式 fixture 在真实164先RED。0165 验证 8000、8abc、9def、a123、bfed 的 producer／validator／approved release、完整读取和精确重放，以及非法版本／变体／格式拒绝。真实164存原完成回执和8abc合法配置／待发布文档，原拒绝零发布事实；升级保留所有旧行和完整catalog，仅该validator字符类改变，checksum、既有consent／冻结来源回归、完整Docker和独立恢复分别验收。 |
| `TEST-199` | 在真实 0165 的渠道执行器复现 Vostok 第一次周一 00:30 拒绝、第二次把 12 计为 13。0166 两次均使用 17Z 半开边界并返回 12；验证已生效的旧时区 revision、普通周界、私有 ACL、既有发布快照与回执、升级、checksum 和独立恢复。 |
| `TEST-200` | 0166 旧兴趣计算在 Vostok 第一处 00:30 拒绝，第二处把上一周兴趣 2 档计为 13。0167 在两个截止点均报告十个显示值 12，验证精确 v2 定义和 v1 拒绝新文档。真实升级保持原业务行、既有 catalog 属性、同截止点旧计算、已发布快照、详情和回执，包含 checksum 和独立恢复。 |
| `TEST-201` | 真实 0167 两类地区 producer 在 Vostok 第一处 00:30 拒绝，第二处错用 19Z；original-region 另多计一条。0168 两处均使用 17Z，保留 current-city 历史来源不可用，original-region 两周各 10。普通时间下对账两版实际区域来源和显示网格，真实升级保留两类已发布 v1 快照、精确回执、原计算和 catalog，校验 checksum 与独立恢复。 |
| `TEST-202` | 正常启用的 0168 consent 计算第一次周一 00:30 拒绝，第二次把新周一条同意关联多计，11/21。0169 两个 cutoff 均按 17Z、10/20，保留 opt-in 与来源。真实升级保持旧计算、冻结快照、详情、精确回执与额外审计边界，覆盖 checksum 和独立恢复。 |
| `TEST-203` | 0170 独立保存渠道 v2 baseline、继任、blocked 回执与原请求的精确重放，并注册组织清除。真实 0169 升级保持原 v1 快照、详情和回执。fresh、checksum 与独立恢复覆盖 archive、请求登记和完成记录。 |
| `TEST-204` | 0171 独立保存兴趣 v2 baseline 和继任，验证共享两期十格、来源水位回退和隐私状态变化 blocked、精确重放。真实 0170 升级保留旧 v1 详情和回执。fresh 与独立恢复覆盖组织清除和最小完成记录。 |
| `TEST-205` | 0172 独立保存原区域 v2 的批准快照和精确回执。来源树不可用时保存 blocked 并保持零快照。真实 0171 升级保留旧 v1 的受保护报告、详情与回执。fresh 与独立恢复验证归档清除及最小完成记录。 |
| `TEST-206` | 0173 独立保存当前城市 v2 的批准快照和精确回执，覆盖已选目标树及其来源证据。真实 0172 升级保留普通 v1 详情与回执。fresh 与独立恢复验证归档清除及最小完成记录。 |
| `TEST-207` | 0174 独立保存同意占比 v2 快照和回执，验证 opt-in 未启用时 blocked、开启后新请求 baseline、获准继任与原请求精确重放。真实 0173 升级保持 v1 详情和回执。fresh 与独立恢复验证五类归档及共享请求登记清除。 |
| `TEST-208` | 真实 0174 在 Toronto 跨午夜跳时内返回空周期，新建与修改报 23502。0175 验证上一周期持续到原定边界、新计划可保存、修改在边界生效。实际旧 schema 升级保留业务行、已保存生效时间和函数元数据，并核对重放、checksum 和独立恢复。 |
| `TEST-209` | 从实际旧 schema 复现 Toronto 午夜跳时后的请求晚一周生效。0176 用实际配置 writer 和 reader 验证下一旧时区周界，检查边界对照、旧配置及原回执重放、checksum 和独立恢复。 |
| `TEST-210` | 真实 0176 从 Kathmandu 连接读取旧计划或提醒时输出 Node 拒绝的秒级时差。0177 比较 UTC 与 Kathmandu 的完整文档，涵盖普通读取、精确重放、时间戳微秒和连接设置，并验证真实升级、checksum 和独立恢复。 |
| `TEST-211` | 真实 0177 能发布范围内没有整数的必填题，且无法提交有效数值。0178 核对发布拒绝时现行版本、草稿和回执不变、纠正草稿后可发布、合法整数和小数可答。历史升级保留已发布定义与精确重放，另验证 checksum 和独立恢复。 |
| `TEST-212` | 真实 0178 能以 SQL NULL 发布说明创建新版本。0179 验证拒绝时版本、草稿和回执不变，补充说明后可重试，历史空说明及原请求仍可读取和重放。另覆盖 checksum 和独立恢复。 |
| `TEST-213` | 真实 0179 会把相隔一微秒的两次时区状态读取显示为同一时间。0180 验证读出精确参考、请求和生效时间，保留整毫秒格式、已存配置及旧写入回执。另覆盖真实升级、checksum 和独立恢复。 |
| `TEST-214` | 真实 0180 可发布含首尾普通空格的题目 ID，正常答卷却找不到题目。0181 阻止该草稿首次发布，校正后可提交匹配答案。真实升级保留旧定义和精确重放，另覆盖 checksum 和独立恢复。 |
| `TEST-215` | 真实 0181 将相隔一微秒的两份新版计算结果记为同一截止点，渠道比较拒绝该报告对。0182 保留精确截止点和整毫秒格式，渠道比较通过。真实升级保留存量快照和原回执，另覆盖 checksum 和独立恢复。 |
| `TEST-216` | 真实 0182 的缺值布尔答案漏过复验，提交抛出 23514；显式 null 正常拒绝、false 正常接受。0183 验证八题型的缺值与 null 均返回既有拒绝且不写入，false、0 和正常答案仍可保存。真实升级保留旧缺值草稿、接触、发布及命令回执，另覆盖 checksum 和独立恢复。 |
| `TEST-217` | 真实 0183 的可选题答案缺少状态或状态为 JSON null 时漏过复验，提交抛出 23502。0184 沿用非法状态拒绝且不写入，五种合法状态和 false 不变。真实升级保留旧缺状态／null 状态草稿、接触、发布及原回执，另覆盖 checksum 和独立恢复。 |
| `TEST-218` | 0185 验证首次发布缺失预期 revision 和旧 revision 分别返回 `22023` 和 `40001`，两者都不写入。当前 revision 可用同一请求键发布。真实 0184 升级核对已保存发布和回执重放，另覆盖 checksum 和独立恢复。 |

## 9. UI、视觉与可访问性

| ID | 需求 |
| --- | --- |
| `UI-001` | 使用 Material 3 并建立统一 color、type、spacing、shape 和 motion tokens；不把换色当作 UI 现代化。 |
| `UI-002` | 使用 `MaterialApp.router` 与稳定 URL／deep link，支持浏览器前进后退、详情页和说明书章节地址。 |
| `UI-003` | 同时支持触摸、鼠标、键盘、Tab focus、hover、tooltip 和可读的点击区域。 |
| `UI-004` | 不用颜色单独表达兴趣、同步错误、作废或隐私抑制；图表同时提供文本／表格与口径说明。 |
| `UI-005` | 快速记录在手机为单列渐进表单，宽屏可为表单＋摘要双栏；字段顺序、校验和含义不随屏幕改变。 |
| `UI-006` | 草稿、同步、冲突、样本不足、权限失效和网络降级都使用明确可恢复状态，不只显示 spinner 或静默失败。 |
| `UI-007` | 正式 Widget 大量编写前用可丢弃 UI prototype 验证信息密度、主导航和关键尺寸；prototype 不承载正式业务逻辑。 |

## 10. 六平台能力合同

| ID | 需求 |
| --- | --- |
| `PLATFORM-001` | 六平台共用同一 Flutter 产品、领域规则、四主导航、指标定义和大部分测试。 |
| `PLATFORM-002` | 原生平台使用 Drift Native，Web 使用 Drift Wasm；重 SQL／I/O 不在 UI isolate 执行。 |
| `PLATFORM-003` | 定位、可靠持久化、安全存储、背景同步、系统通知和文件系统通过 Capability／Policy 适配，不在 Widget 散落平台判断。 |
| `PLATFORM-004` | 能力不可用时提供明确降级，但不改变接触、兴趣、阶段或隐私的核心语义。 |
| `PLATFORM-005` | Web 验证 OPFS／IndexedDB／内存降级、普通／隐私窗口、刷新、崩溃、断网和双标签；同一时刻只有一个 tab drain Outbox。 |
| `PLATFORM-006` | `unsafeIndexedDb` 必须警示不要多开标签页；`inMemory` 不得声称未同步草稿已可靠保存。 |
| `PLATFORM-007` | 六平台进入 build smoke 和关键宽度 Widget 验收；硬件能力只需少量真机 integration，不重复全部业务测试。 |

## 11. legacy v5 处理

用户已确认：当前没有真实用户，也没有任何设备上不可丢失的 schema v5 真实数据。因此不开发复杂旧业务数据迁移向导，采用“保留证据＋干净初始化”。

| ID | 需求 |
| --- | --- |
| `MIGRATION-001` | 第一次改 schema 前保存 v5 Drift schema 快照与只读 SQLite／数据导出，并区分空库、Demo seed 与演示账号。 |
| `MIGRATION-002` | 使用新 schema 从零初始化，重新生成明确标记为 synthetic 的 Demo／Test 数据。 |
| `MIGRATION-003` | 不从 legacy `roleLevel`、team、联系方式、关系等级、备注、姓名或旧区域默认值猜测现代领域事实。 |
| `MIGRATION-004` | 自第一个正式新 schema 起，每次升级保存真实旧库 fixture，自动验证 migration、约束、索引、seed、关键 SQL 和失败恢复。 |
| `MIGRATION-005` | 如以后意外发现未知真实 v5 数据，必须暂停导入并单独评估，不静默套用 Demo 转换。 |

## 12. 交付切片与验收顺序

当前优先级、各阶段的完成条件与可分派任务见[开发路线](./ROADMAP.md)。本节保留各切片的依赖和验收要求。私有数据库子票可以先行验收，涉及设备、部署或完整业务流程的父票仍需相应证据。

以下切片只是依赖顺序，不是功能删减。除非新的 ADR 明确修改，前文所有需求都属于完整产品范围；每个切片都必须形成可运行、可测试、可解释的端到端增量。

### Slice 0：安全地基与可测试接缝

交付：

- 保存 v5 schema、SQLite／数据备份和 legacy 行为证据，隔离 Demo seed 与旧 MD5 登录；
- 建立 composition root，并为 Clock、ID、Error mapping、Database factory、Authentication 和平台 Capability 提供可替换边界；
- 通过 Fake Identity 完成本地单元／Widget 测试，以真实 Supabase test project 建立六平台认证与安全存储证据矩阵；已验证、仅 build 通过和待实测必须分开记录；
- 建立 PostgreSQL 本地／测试 migration runner、受限 runtime role、CI 空库重建和 fixture 机制。

验收：生产路径不存在 MD5、Demo 密码、客户端数据库凭据或 service-role secret；时间、ID、数据库和认证失败均可确定性测试；任意空 PostgreSQL 与空 Drift 数据库都能从 migration 重建；证据矩阵诚实记录各平台已通过和待完成项目。尚未完成的 Android、Windows、Linux 运行时证据可与领域切片并行推进，但仍是公开发布门槛；失败平台按 ADR-0096 评估 Cognito。

### Slice 1：匿名接触的第一个完整闭环

交付：

- `Identity → app_user → 个人空间 → 推广项目 → 当前上下文 → 基础问卷`；
- 多草稿、自动保存、匿名接触、七类渠道、地点／`N/A`、触达人数和单次兴趣；
- Drift 事务内同时写入接触、首个 revision、答案和 `sync_outbox`；
- `SyncEngine` 实现原子 claim／lease／ACK、过期租约恢复、基本退避和不含 payload 的同步健康状态；
- 自有 API 将幂等 mutation 写入 PostgreSQL，并以游标拉取服务端变化；
- 建立稳定 router 和跨尺寸主框架；“今日”和“接触”可完成本切片行为，“分析”显示最近七日个人接触场次及来源／新鲜度／同步覆盖，“对象”明确显示尚未开放，不伪造功能；
- 本人看到保存后的即时反馈和“仅本机／同步中／失败／已同步”状态。

验收：用户可断网完成、关闭并重开草稿，联网后重复重放同一 mutation 不产生重复事实；进程退出和过期租约不会永久卡住 command，Web 双标签最多一个 drainer；整个切片不要求或生成 PII；最近七日计数只统计当前有效、已提交的接触，并明确显示同步覆盖。

### Slice 2：修订、作废、重试与冲突

交付：接触尝试、提交、补录、修订、作废、稳定服务端处理结果、完整退避与错误分类、批次部分失败、跨设备冲突和旧 contract fixture。

验收：历史只追加不覆盖；重复请求幂等；不同字段可按规则合并，同字段并发进入显式冲突；作废记录从当前指标排除但审计仍可见；失败可区分可重试、需用户处理和永久拒绝。

### Slice 2 后的内部 Alpha 门槛

Slice 0、1、2 完成后可以发放内部 Alpha，用于验证匿名接触闭环、修订、冲突和同步恢复。该里程碑只允许测试资料，不开放推广对象 PII、组织管理或管理分析，也不等于公开发布。平台能力页面和证据矩阵必须明确哪些平台只完成 build、哪些已通过真实运行；未完成认证或安全存储实测的平台不得被宣称为已支持。

### Slice 3：项目问卷设计与版本化

交付：八题型、五回答状态、受限显示规则、草稿预览、发布、旧草稿保留／升级、不可变问卷版本、指标语义兼容决定。

验收：Flutter evaluator 与 Backend validator 跑同一 fixture；隐藏字段伪造、越界答案和过期权限由后端拒绝；发布新版本不改变旧提交，也不破坏离线待同步记录；兼容决定可审计并可撤销。

### Slice 4：推广对象与隐私跟进

交付：个人／机构对象、个人与机构历史关系、接触对象关联、对象×项目关系阶段、对象当次反应、后续联系同意、分配、共享备注、保留／匿名化，以及加密本地 PII 缓存。

先做七十二小时离线 PII 方案的 security spike，再决定各平台具体存储实现；CSV 导入、批量导出、疑似重复和可逆合并可在本切片后半段逐项开放。

验收：未授权访问必须由后端拒绝；取消分配、退出、过期和登出后本地敏感缓存按合同清除；日志、通知、匿名分析和 warehouse 不含 PII；导入不生成接触、兴趣、阶段或同意事实。

### Slice 5：私人计划、提醒与跨平台交互

交付：在 Slice 1 的稳定导航上加入项目提醒、可选每周接触场次目标、私人进度、系统通知 opt-in，以及键盘、鼠标、触摸和可访问状态的跨平台细化。

验收：不存在供管理者读取个人目标或差距的 API／UI；不做排名；计划时区、周起始日、下周期生效和逐设备通知 opt-in 有自动测试；通知默认不含项目名和任何对象资料。

### Slice 6：指标、管理汇总与隐私

交付：指标目录、个人即时分析、管理匿名汇总、区域与时间分析、问卷兼容合并、动态报表、固定报告快照、固定匿名管理报告文件导出和必要 SQL 教学样例。

验收：Drift、PostgreSQL 和前端使用同一 synthetic fixture 对账。管理界面只调用版本化固定报告，后端 canonicalize 请求并统一执行 `k=10`、至少三位推广者、单人不超过一半、完整结果网格与互补隐藏。

区域 current 城市候选进入快照前，数据库重新确认 `release_management_reports`、可信报告时区 revision 和 6AM target tuple，并以独立区域 attempt／provenance 做基线、滚动发布和漂移失败关闭。6AP 的私有读取只接受显式 project／snapshot 和通过 current-city claim 的 approved provenance。它在返回前重检授权、时区／截止点／前一 snapshot 对齐和 current-city validator，访问审计不含报告值。

固定匿名管理报告文件导出同时检查 `view_anonymous_analytics` 与 `export_management_reports`，只序列化可信 v2 快照，保持 16 格顺序和 `suppressed = null`，并留下独立不可变导出审计。区域文档不进入该渠道 v2/read/directory/export。相邻周期、重叠区域、互补类别和已知外部事实的重识别 fixture 通过。

Widget 只渲染已带来源、单位、版本、截止时间和抑制状态的 `MetricResult`，拿不到被隐藏的精确值。6AO 与 6AP
仍只证明 DB-only 合同；6AQ、6AR 与 6AS 增加 Backend runtime bridge、固定 HTTP 读取和 metadata-only 目录，但不交付
Flutter UI 或生产调度；6AT 增加独立 typed gateway，6AU 再以已重新授权的管理项目接入 Flutter panel。两者都不增加
Drift、离线、导出或真实平台证据。

6AX（Issue #181）只在 private PostgreSQL 中读取一份明确指定的管理兴趣快照。它重新验证
`view_anonymous_analytics`，只接受 0062 interest attempt、request claim 和 provenance 全部匹配的
`approved`／`approved_baseline` 快照，并在交付前重新运行 6AV validator。未知或跨项目 snapshot 返回
`not_found`；同项目但属于 channel、current-city、legacy、blocked 或其他不可信来源的 snapshot 返回
`untrusted_provenance`，两者都不返回报告正文。每次已授权尝试追加 value-free、不可变读取审计，读取和撤权使用同一
授权锁。6AX 不增加 runtime bridge、HTTP、目录、Flutter、Drift、缓存、离线、同步、导出、生产发布或真人平台证据。

6AX 的 Docker 证据在源库自动发现 0063 migration、check、fixture 和 read/revoke 并发脚本。dump／restore 后，恢复库只重跑 check 和
fixture，不重新执行 migration，也不重跑会提交 synthetic 行的并发脚本。这样恢复测试不会把同一批并发写入重复导入恢复库。
验收结论只能说明降低披露风险，不宣称形式化不可重识别。

6AY（#183）只通过 0064 narrow bridge 和 Backend adapter 调用 0063 private read。bridge 使用 exact external
`issuer + subject`、显式 project／snapshot 和 active identity，不 bootstrap 或复用其他 report family；runtime 只有 bridge `EXECUTE`。
adapter 只执行一次固定 SQL，并严格解析 0063 envelope、十格兴趣 protected report 和 `suppressed = null`。6AY 不增加 HTTP、目录、导出、
Flutter、Drift、缓存、离线、同步或真人平台证据。

6AY 的 Docker 证据包括源库中的 0064 migration、check、fixture、第八条 Backend integration、既有 0063 并发和 checksum。dump／restore 后，恢复库只
重跑 check 和 fixture，不重新执行 migration，也不重跑会提交 synthetic 行的并发脚本。通过只能证明 runtime bridge、adapter parser 和 PostgreSQL ACL 的
DB-only 合同。

6AZ（#185）只把 6AY interest snapshot store 接到固定的
`GET /v1/projects/:projectId/management-interest-report-snapshots/:snapshotId`。handler 先认证，再验证 UUID、query、GET body 和 store，
只调用 6AY，不使用 `SessionContext`、通用 reader 或客户端查询。成功响应保留 6AX protected report；HTTP 只做固定 wire mapping，所有响应
使用 JSON 和 `Cache-Control: no-store`。6AZ 不增加 PostgreSQL migration、check、fixture、并发脚本或新的 Docker 数据库合同；新增证据是
Backend handler、route 和 composition 测试，CI 仍运行既有 6AY PostgreSQL suite。

6BA（#187）为 interest snapshot 增加独立的 metadata-only 有界目录。数据库重新验证 `view_anonymous_analytics`，只列出 6AW interest
release family 中 project、report、version、query fingerprint、lineage、报告时区、cutoff、previous pointer 和 source watermark
完全对齐的 approved 快照。目录通过独立 provenance、runtime bridge 和 value-free audit 返回最多 20 项固定 metadata，并按 cutoff、发布时间和
snapshot ID 稳定降序排列；第一项不表示 current、latest 或未被取代。6BA 不增加 Flutter、导出、缓存、离线、同步或真人平台证据。

6BB（#189）只为 6BA 目录和 6AZ 详情提供独立的 Flutter `InterestReportGateway`。DB-only directory envelope 有四项，包含内部
`access_contract_id`；HTTP 目录只发送 `access_event_id`、`project_id`、`snapshots` 三项，详情只发送 `access_event_id`、
`snapshot_id`、`report` 三项。gateway 从 `IdentitySession` 取得 token，最多刷新一次 `401`，严格解析固定目录和 6AV 十格报告，
保持最多 20 项服务端顺序，并把用户明确选择的 snapshot ID 传给详情。它只在内存保存不可变结果，不交付 UI、Drift、缓存、离线、同步、
导出或六平台真机证据；synthetic Flutter 测试不能替代 DB／Backend 授权证据。

6BC（#191）把独立 interest gateway 接入管理报告浏览器。渠道仍是默认 report family；用户明确选择 interest 后，
consumer 只用当前 `ManagementAnalysisContext.projectId` 读取目录，不回退到个人项目，不自动打开首项。独立 panel 只显示
用户明确选择的两期十格结果；隐藏格不显示为零。项目／family／返回／重试／dispose 使旧 generation 失效。该切片只增加
Flutter consumer、composition、中英文和小屏／大字号／键盘／语义模拟测试，不修改 Backend／DB，不增加持久化、导出或真机证据。

6BD（#193）只在 private PostgreSQL 固定原始区域城市保护报告。它使用保存的 original 来源和单一来源树，不读取 current target context，不做跨版本 mapping、
坐标重新解析、名称猜测或任意历史 `as-of`。来源缺失、漂移或混合时失败关闭，输出完整城市网格并执行三项阈值和互补隐藏。它不增加 snapshot、release、读取、
runtime、HTTP、Flutter、导出、retention 或真人平台证据。

6BE（#195）只登记已有 6J trusted-v2 渠道快照之间的直接 replacement lineage。数据库在锁后重新验证 `release_management_reports` 和两份快照的 provenance，
要求同项目、同 report／version／query／时区／lineage，以及新快照的 cutoff 和发布时间更晚。关系严格追加且不分叉、不循环，生命周期查询只返回 value-free 的
active／superseded 状态和直接 replacement ID。6BE 不生成快照，不改变既有目录、读取、HTTP、导出或 Flutter，也不执行删除、tombstone 或 retention。
Docker、fixture 和并发测试只证明 synthetic DB-only 合同。

6BF（#197）固定管理报告删除与保留边界。报告没有独立年龄 TTL；授权撤回、更正版取代、账号删除和组织删除保持不同语义。组织删除恢复期内只允许
已有授权者读取既有报告，禁止新发布、replacement 和导出；期满后由 Slice 7 清除全部 report family 和含业务内容的依赖。清除失败时组织保持不可访问，
恢复副本必须先重放已完成的删除事实。6BF 只交付产品、隐私和后续测试合同，不增加数据库或运行时行为，也不声称物理清除或生产备份清除已完成。

6BG（#199）为 6BD 原始区域报告增加独立的 DB-only snapshot／release lineage。它复用不可变 snapshot storage，但使用独立 writer role、RLS、release attempt、
provenance 和 request-claim family；首个有效候选建立 baseline，后续只能在同一 source tree tuple、报告上下文和可信时区 revision 下推进 cutoff，
保持 source watermark 不回退并链接当前 lineage head。来源树变化、来源不可用、固定上下文漂移、same／earlier cutoff、无共享期间或共享 protected 值／隐私状态变化时
失败关闭；blocked attempt 不保存候选报告值。6BG 不增加 authorized read、runtime、HTTP、Flutter、目录、导出、删除、retention、warehouse 或真实平台证据。
只有 0068 migration、check、fixture、并发、checksum 和 dump／restore 在 synthetic PostgreSQL 中实际通过后，才能报告该层证据成立。

6BH（#201）只在 private PostgreSQL 按显式 project／snapshot ID 读取一份 6BG 原始区域快照。数据库重新验证
`view_anonymous_analytics`，只信任 0068 approved attempt、original-region request claim 和完全对齐的 snapshot provenance，并在返回前
再次运行 6BD validator。unknown／cross-project 返回 `not_found`；同项目 foreign、legacy、blocked、缺失或漂移 provenance 返回
`untrusted_provenance`，两者都没有报告正文。每次已授权尝试追加 value-free、不可变访问审计，读取与撤权使用同一授权锁。
6BH 不增加 runtime bridge、HTTP、Flutter、目录、导出、缓存、离线、同步、删除、retention、生产身份或真人平台证据。

6BI（#203）通过 0070 exact identity bridge 把 6BH private read 接到 Backend runtime。Backend 先验证 external `issuer + subject`，bridge 只映射
现有 active identity，再把显式 project／snapshot UUID 传给 0069 private reader。它不 trim、bootstrap、读取 `SessionContext` 或接受内部用户、
capability、时区、截止点、source tuple、筛选和 SQL。runtime 只有 bridge `EXECUTE`，adapter 只执行一次固定 SQL，并严格解析 0069 envelope、17 个
original-region report keys、selected source tree tuple、完整两期城市网格、连续 `cell_order`、安全整数和 `suppressed = null`。0070 不增加 private
read 的并发脚本，且不增加 HTTP、目录、导出、Flutter、缓存、离线、删除、retention、生产身份或六平台真人证据。

6BJ（#205）把 6BI 专用 store 接到固定的
`GET /v1/projects/:projectId/management-original-region-report-snapshots/:snapshotId`。handler 先验证 Bearer identity，再验证两个 UUID、query、
GET body 的 `Content-Length`／`Transfer-Encoding` 和 store；认证失败先返回 `401`，认证通过后只传 verified identity 与显式资源 ID，并等待 Promise
完成后写响应。成功 wire 固定为 `access_event_id`、`snapshot_id`、`report`，错误固定映射为 `401`／`400`／`403`／`404`／`409`／`503`，所有结果使用
JSON 与 `Cache-Control: no-store`。它不增加数据库步骤，只以 Backend handler、route、composition 的 synthetic HTTP 测试证明顺序、wire、status 和
production wiring；不交付其他 report family、目录、latest、Flutter、导出、缓存、离线、生产身份或真人平台证据。

6BK（#207）为 6BG original-region snapshot 增加专用 metadata-only 有界目录。数据库每次重新授权并再次验证完整 original-region release provenance，
只返回最多 20 项固定 metadata，按 cutoff、release time 和 snapshot ID 降序；第一项不表示 current、latest 或未被取代。固定 HTTP collection route 先认证
再验证 project UUID、query、GET body 和专用 store。独立 value-free audit 只记录授权 lineage、project、时间和返回数量。0071、runtime integration、
Backend 测试和 Docker restore 只提供 synthetic 合同证据；本 Slice 不交付 Flutter、导出、缓存、离线、生产身份或真人平台证据。

6BL（#209）只为 6BK 目录和 6BJ 详情增加独立 Flutter `OriginalRegionReportGateway`。Dart 严格区分 DB 四字段 envelope、HTTP／Dart 三字段目录和
三字段详情，保留最多 20 项服务端排序，并只读取调用方明确选择的 project／summary。详情 parser 固定 original view、source tree tuple、两期完整城市网格、
连续 cell order 和隐藏语义。gateway 使用 `IdentitySession`、一次 `401` 刷新、JSON／`no-store` 和稳定 typed failure；结果只留在内存。本 Slice 不增加 UI、
composition、Backend／DB 行为、Drift、缓存、离线、导出、生产身份或真人平台证据。

6BN（#213）只登记两份已经通过 6BG 的 original-region approved snapshot 之间的直接 replacement。它要求同 project、report／version、query／privacy／source scope、
报告时区 revision、期间、release lineage 和精确 source tree tuple，并要求新 snapshot 的 cutoff 与发布时间更晚。该关系在共享 value-free request UUID ledger
中使用独立 replacement family claim，并使用 original-region 专用 provenance 和最小 ACL；release 与 replacement 共享 request lock，同一 UUID 双向互斥，且不复用 6BE 渠道 replacement ledger。关系追加不可变，生命周期查询只返回 value-free 的 active／superseded 状态和直接 replacement ID；
相同 request 精确幂等，载荷漂移、跨项目／跨 family、来源漂移、stale head 和并发冲突失败关闭。6BN 不生成 snapshot，不增加 runtime、HTTP、Flutter、目录、导出、缓存、
离线、删除、retention、parent／overlap、warehouse 或真人平台证据。只有 0072 migration、check、fixture、并发、checksum 和 dump／restore 在 synthetic PostgreSQL
中通过后，才能报告该 DB-only 合同成立。

6BO（#215）只为组织项目保存 `follow_up_consent_ratio@1` 的当前 opt-in 配置。它使用独立的 private 配置表，不复用个人 0048 表；数据库重新确认活动账号、
组织／项目 membership、项目状态和 `release_management_reports` capability。版本、request UUID、锁后授权、幂等、撤权并发、value-free 结果和最小 ACL 必须由
数据库测试固定。项目归档与 configure 共享 project lock，保证 archive↔configure 线性化；0030 resolver 不替代该归档锁。6BO 不读取 contact-target link，
不生成比例候选，不增加报告、runtime、HTTP、Flutter、目录、导出、缓存、离线或 UI。只有 0073 migration、check、fixture、并发、checksum 和 dump／restore 在
synthetic PostgreSQL 中通过后，才能报告该配置 DB-only 合同成立；这些证据不代表比例数学或披露风险控制完成。

6BP（#217）在 6BO enabled 后生成组织项目 `contact_target_follow_up_consent_ratio_two_periods@1` private release-candidate。
它固定 `follow_up_consent_ratio@1`、`contact_target_link`、两个相邻已结束完整 ISO 周、项目报告时区和数据库 cutoff；当前有效 contact revision 是唯一事实范围，
同一 contact 的多个 link 分别计数，`yes`／`no` 组成比例，`unknown`／`refused`／`not_applicable` 是独立 coverage。`yes` 和 `no` 分别执行 `N >= 10`、三位 contributor、
半数上限，二者都安全才返回比例数值；coverage 独立保护，两个期间独立，不返回趋势或差值。未启用或停用在读 source link 前返回 `not_enabled`，启用但不安全返回
`suppressed`，两者均不表示零。候选由 `release_management_reports` 和专用 closed role 保护，只提供 value-free／protected private 结果。
只有 0074 migration、check、fixture、并发、checksum 和 dump／restore 在 synthetic PostgreSQL 中通过后，才能报告该 DB-only 合同成立；这些证据不代表
snapshot、release、authorized read、runtime、HTTP、Backend、Flutter、生产身份或真人平台证据。

6BQ（#219）把 6BP completed protected candidate 固定为不可变 snapshot。它使用独立 consent-ratio release writer、attempt、request claim family、RLS policy 和 lineage，
由数据库在锁内重新授权、派生时区与 cutoff、读取 `change_feed` watermark，再调用 0074 executor。首份合法候选建立 baseline；后续发布只允许 cutoff 前进、固定上下文不变并链接 predecessor。
`not_enabled`、同期或更早 cutoff、无共享期间、共享 ratio／coverage 显示值或隐私状态变化，以及定义、时区或 watermark 漂移都只能写 value-free blocked attempt，不生成 snapshot。
只有 0075 migration、check、fixture、并发、checksum 和 dump／restore 在 synthetic PostgreSQL 中通过后，才能报告该 DB-only 发布合同成立；这些证据不代表
authorized read、runtime、HTTP、Backend、Flutter、生产身份或真人平台证据。

6BR（#221）按可信内部用户、显式 project 和 snapshot UUID 私有读取一份 6BQ 后续联系同意占比快照。数据库重新验证 `view_anonymous_analytics`，只接受 0075 consent-ratio claim／attempt／snapshot 的 exact provenance，并在返回前再次运行 6BQ validator。unknown／cross-project 返回 value-free `not_found`；同项目不可信 provenance 返回 value-free `untrusted_provenance`。每次已授权调用写入不可变、value-free audit。
只有 0076 migration、check、fixture、read／revoke 并发、checksum 和 dump／restore 在 synthetic PostgreSQL 中通过后，才能报告该 DB-only 读取合同成立；这些证据不代表 runtime、HTTP、Backend、目录、Flutter、导出、生产身份或真人平台证据。

6BS（#223）通过 0077 exact-identity bridge 把 6BR private read 接到 Backend runtime。bridge 只映射现有 active identity，runtime 只有 bridge `EXECUTE`。
Backend adapter 只执行一次固定 SQL，并 strict parse 固定 consent-ratio envelope、两个期间、ratio、coverage 和 `suppressed = null`。授权、provenance、validator、撤权锁和 audit 仍由 6BR 负责。
只有 0077 migration、check、fixture、Backend unit／integration、既有 0076 并发、checksum 和 dump／restore 通过后，才能报告该 synthetic runtime bridge 合同成立；6BS 当时不包含 HTTP，HTTP 证据由后续 6BT 单独提供，不能把两层证据合并。

6BT（#225）只把 6BS 专用 store 接到固定的
`GET /v1/projects/:projectId/management-follow-up-consent-ratio-report-snapshots/:snapshotId`。handler 在固定 path 命中后先验证 Bearer identity，再验证 UUID、query、GET body 和 store；认证失败始终先返回 `401`。认证通过后只传 verified identity 与显式 project／snapshot UUID，成功 wire 固定为 `access_event_id`、`snapshot_id`、`report` 三项，错误固定映射 `400`／`403`／`404`／`409`／`503` 并统一脱敏。所有响应使用 JSON 与 `Cache-Control: no-store`，handler 等待 store Promise 后才写响应。
6BT 不增加 PostgreSQL migration、reader、目录、latest／current 选择、分页、筛选、Flutter、Drift、导出、缓存、离线、同步、replacement、删除、retention、warehouse 或真人平台证据。只有 Backend handler、route 和 production composition 的 synthetic 测试可以证明 HTTP transport contract；不证明 production identity、部署端点、真实账号或客户端消费。

6BU（#227）在 0075 consent-ratio lineage 上增加 SQL-only private snapshot directory。canonical 函数
`app_private.list_authorized_management_follow_up_consent_snapshots_v1(uuid, uuid)` 每次重新确认 active user、组织／项目 membership、active project 和
`view_anonymous_analytics`，并沿 authorization／revoke lock order。它只纳入 `approved_baseline`／`approved` exact provenance，返回四项 root envelope，最多 20 项六字段 metadata，按 data cutoff、release time 和 snapshot ID 固定降序。第一项不表示 current、latest 或未被取代；空目录仍写 zero-count value-free audit。
6BU 的专用 audit 追加且不可变，不含 snapshot ID、报告内容、period、ratio、coverage、source、contributor、target、contact 或 PII。
structural check、rollback fixture、directory／revoke concurrency、checksum 和独立 dump／restore 只证明 synthetic PostgreSQL 授权、provenance、目录与 audit 合同。
这些证据不证明 runtime、Backend、HTTP、Flutter、部署服务、production identity 或 Android、iOS、macOS、Windows、Linux、Web 真人平台。
前序 6BS／6BT 已定义 runtime、Backend 和 HTTP；6BU 不修改这些边界。

6BV（#229）在 6BU directory 之上增加 0079 `app_data` exact-identity bridge 和独立 Backend directory store。bridge 只映射 existing active external `issuer + subject`，
只接受显式 project UUID，并只调用 0078 private directory；runtime 只有 bridge `EXECUTE`，不获得 `app_private`、identity、snapshot、attempt、claim、directory 或 audit 访问权。
Backend 只执行一次固定参数化 SQL，strict parser 只接受四项 root envelope 和六项 metadata，验证 project、UUID、UTC 时间、最多 20 项、去重和固定排序，只有 SQLSTATE `42501` 映射 typed `forbidden`。
0079 structural check、rollback fixture、Backend unit／integration、checksum 和 dump／restore 通过后，才能报告该 synthetic bridge／adapter 合同成立。6BV 不增加 HTTP、Flutter、Drift、缓存、离线、导出、分页、筛选或 current／latest 选择；这些证据不代表 production identity、HTTP、部署服务或真人平台。

6BW（#231）把 6BV 的 consent-ratio directory 接到固定的 HTTP collection route：
`GET /v1/projects/:projectId/management-follow-up-consent-ratio-report-snapshots`。handler 在固定 path 命中后先验证 Bearer identity，再验证显式 project UUID、
query、GET body 和 dedicated store；认证失败返回 `401`，无效请求返回 `400`，授权拒绝返回 `403`，其他 verifier／store／parser／数据库错误返回 `503`。
成功 `200` 的 wire 只有 `access_event_id`、`project_id` 和 `snapshots`，空目录返回空数组，第一项不表示 current 或 latest；collection 业务结果不映射详情读取的 `404` 或 `409`。
所有响应使用 JSON 与 `Cache-Control: no-store`，handler 等待 store Promise 完成后才写响应。
6BW 只增加 Backend handler、route、production composition 和 synthetic HTTP 测试，不增加 PostgreSQL、Flutter、缓存、离线、分页、筛选或真人平台证据。

6BX（#233）为 6BW collection 和 6BT detail 增加独立的 Flutter typed gateway。它分离 DB 四字段 directory envelope 与 HTTP／Dart 三字段 root，
只读取显式 project 和用户明确选择的 snapshot。目录 strict parser 接受最多 20 项六字段 metadata、空数组、无重复和固定服务端排序；详情 parser
接受固定 consent-ratio report 的两个完整期间、ratio、coverage、`suppressed = null` 和安全整数，并拒绝额外字段、错误绑定、PII、隐藏值和不安全整数。
gateway 使用 `IdentitySession`、第一次 `401` 后只刷新并重试一次，要求 JSON／`no-store`，把 HTTP、identity、timeout、network、parser 和 closed 状态映射为稳定
typed failure，结果只保存在不可修改的内存集合中。6BX 不增加 UI、ViewModel、composition、Backend、PostgreSQL、Drift、缓存、离线、导出或真人平台证据；
Dart synthetic 测试只证明 transport、parser 和内存边界。

### Slice 7：组织治理与数据可携带性

交付：组织创建、定向邀请、可转发申请链接、审批、所有权、成员与 capability 管理、账号／组织删除恢复期，以及推广对象资料的完整导入、导出、重复处理和可逆合并流程。固定匿名管理报告文件导出属于 Slice 6，不改变本 Slice 的 PII 边界。

当前状态：7A 已固定 request-scoped 组织创建资格。
7B Spec 在 5.7 节固定原子创建、首位 owner、幂等、锁、失败和删除边界。
现有 0084 组织创建 DB writer 与 0085 active-owner invariant 已提供基础实现。

7E 的 Issue #298 固定 `POST /v1/organizations` HTTP 合同。
Issue #300 实现 handler、Postgres adapter、真实 HTTP 和 production composition，并复用 0084／0085；它不增加 Flutter 或 Apple 行为。
Issue #302 增加独立 Flutter typed gateway。Issue #306 已将其接入 `AppDependencies` 生命周期：builder 与 `AppStartupReady` 使用同一个
`IdentitySession` 和同一个 gateway，启动后续失败、启动完成前移除 App 或正常 dispose 时只关闭一次。它仍未接入 controller、UI、route、Drift、
request UUID 生成或跨重启 durable retry，也未接入创建后的组织／项目上下文。
7G 的 Issue #304 固定 owner transfer 数据库合同：trusted exact identity、current owner 到同组织 active membership 的 handoff、独立 request claim、锁序、grant-before-close、固定 result／errors／audit 和 deletion boundary。
Issue #310 已交付 0086 DB-only migration、writer、identity bridge 及对应结构、回滚、并发、checksum 和 dump／restore 证据。
7J 的 Issue #309 固定 HTTP route、generic authentication、请求处理顺序、严格 body、store seam、成功／错误 wire、replay 和 non-enumeration。
#312／7K 已交付 Backend handler、store、route、composition 和 local synthetic PostgreSQL integration。Flutter、Drift 与 recovery 流程仍待后续工作单元。
7L 的 Issue #314 固定组织 owner transfer 的 Flutter typed gateway、immutable receipt、typed failure、IdentitySession、一次 401、deferred fallback、配置与 close 边界；#316 已交付 Dart gateway、HTTP adapter 和 focused tests。
7N 的 Issue #318 已将该 gateway 接入 `AppDependencies` 生命周期。
builder 与 `AppStartupReady` 使用同一个 `IdentitySession` 和同一个 gateway。
后续启动失败、启动完成前移除 App 或正常 dispose 时，已创建的 gateway 只关闭一次。
它不把 gateway 传入 controller、UI、route、context switch 或 `_ReadyApp`。
它不增加 Drift、缓存、离线队列、同步或 request UUID 生成。
本地 composition／widget tests 不证明 production identity、Backend、PostgreSQL 或部署。
它们也不证明真实组织、Apple 或真人平台运行时。

7O 的 Issue #320 固定已有 active 账号的定向 invitation／acceptance 合同。
只有 current owner 可创建，target 由 opaque internal `app_user_id` selector 指定，只有绑定 target 能在连续 168 小时内接受。
它固定 exact identity bridge、invitation claim／tombstone family、request lock、精确 replay 与 drift、接受只建立 organization membership、稳定错误、分开的五字段 receipts、value-free audit 和 recovery／purge 边界。
7O 不实现 revoke、邮箱或未注册账号邀请、可分享链接、加入申请、审批、成员目录、owner transfer、project membership、capability、通知、邮件、Backend、HTTP、Flutter 或 Apple 行为。Product Spec、ADR-0180、`MANUAL-057`、Markdown link、no-slop 和 diff 检查只证明文档合同一致，不证明数据库原子性、并发、真实 identity、部署、真实组织或真人平台。

7P／#322 已交付 0087 invitation DB writer、exact identity bridge、claim、audit、ACL 和本地事务／并发证据。
7Q／#324 的 0088 修复 owner transfer 等待锁后仍使用旧授权时间的问题，不改变 invitation 合同。
7R／#326 接通两个 invitation HTTP 操作、dedicated store、production composition 与 synthetic HTTP／runtime integration。
它不提供 Flutter、UI、邀请投递或账号目录，不能据此宣称邀请已可由普通用户在 App 中完成。

7S／#328 增加两操作 Flutter typed gateway，并接入 `AppDependencies` 与 App 启停生命周期。
它严格消费 7R、只保留内存 receipt，并在同一 identity session 下执行一次 401 刷新。
它仍未接入 `_ReadyApp`、controller、UI、账号目录、邀请投递或组织上下文，不能据此宣称用户邀请流程已经交付。

7T／#330 在现有项目菜单接通组织创建对话框，复用已交付 creation gateway，保护同意图重试并保持当前项目。
它不提供邀请页面、组织项目或上下文发现，也不提供跨重启请求恢复；不能据此宣称组织治理闭环已经完成。

7U／#332 增加当前账号的只读组织目录 DB reader 与 GET，包含尚无项目的组织，保持成员范围与项目权限分离。
它尚不提供 Flutter 列表、项目创建／选择、成员治理或恢复期操作。

7V／#333 接入同一合同的 Flutter gateway、App 生命周期与“我的组织”只读对话框。
它在开窗和显式刷新时读取，身份失效时清空，并保持当前项目；仍不提供组织项目、成员治理、邀请 UI 或恢复期操作。

7W／#336 增加无下游关系成员自助结束 membership 的 DB／HTTP 合同，保护锁后时间、同请求重放和 owner／依赖拒绝。
它尚无 Flutter UI，也不提供有项目或对象分配成员的完整退出、递归撤权或本地敏感缓存清除。

7X／#338 增加同一合同的 Flutter gateway 与 App 生命周期，固定输入、receipt、错误和单次 token 刷新中的相同请求意图。
它仍无 UI、目录操作或敏感缓存清除，不代表完整用户退出流程已完成。

7Z／#342 将无下游关系成员的确认退出、匹配本地缓存预清、同意图重试和目录重读接入“我的组织”。
它仍拒绝 7W 下游关系，不实现级联退出或生产配置；synthetic 通过不表示真机清除和完整组织治理已经验收。

7AA／#344 允许绑定收件人在“我的组织”输入已知 invitation UUID，在线核对组织名称与有效期后明确接受。
它只增加受限预览读取并复用既有接受合同；接受结果不确定时直接同 ID 重试，成功后重读目录但不切项目。
它不提供创建邀请页面、邀请投递、公开链接、收件箱或成员权限管理，仍不构成完整组织治理闭环。

7AB／#346 修复 organization creation 和 owner transfer 网关的跨登录请求竞态，并补齐 close 后不再发送或交付成功的边界。
它不新增所有权移交页面，也不改变服务端权限、账号编号展示或邀请投递方式。

7AC／#348 将同一监听清理与最终检查顺序用于 invitation 三操作和 membership self-leave，消除清理等待窗口及原始清理异常。它不增加业务功能或生产验证结论。

7AD／#350 的[组织生命周期接入准备](./research/organization-lifecycle-readiness.md)记录现有读写入口、锁与恢复期要求之间的接点，供后续删除／恢复合同使用。
它在 7AD 当时只是一份代码依据清单，不是生命周期实现，也没有新增执行合同、状态字段、writer、HTTP 或 UI；当时待定的申请与恢复授权现由 7CT／#486 和 ADR-0188 固定，实施仍待后续切片。

7AE／#351 在已有组织行接入按已知 target UUID 创建邀请的窗口，保留同窗口幂等重试，成功后由用户显式复制 invitation UUID 手工交给收件人。
该路径不提供本人账号编号展示或账号查询，也不等于邮箱邀请或完整的普通用户编号获取流程；邀请规则和服务端权限不变。

7AF／#354 在“我的组织”显示并复制当前 trusted session context 已有的本人内部账号编号，让收件人可以把编号交给邀请者。
它不增加数据库、Backend、账号搜索、其他用户资料或权限；登录失效或账号切换后立即隐藏旧编号。

7AG／#356 固定可分享加入链接、active actor 申请与 current owner 批准的数据库级合同。link 只开放已知 UUID 的最小预览，申请批准只建立 organization membership。
这是 spec-only 交付；migration、Backend、Flutter、分享 transport、申请目录、profile、reject、revoke 与通知仍未实现。

7AH／#358 用 0092 交付 shareable link 的 DB-only 创建与预览。application、approval、Backend、HTTP、Flutter、平台 deep link 和 purge writer 仍未实现。

7AI／#360 用 0093 交付 application submit 的 DB-only claim、audit、exact identity bridge 和并发边界。它不建立 membership。

7AJ／#362 用 0094 交付 owner approval 的 DB-only writer。首次批准原子建立普通 organization membership；精确重放仍要求 current active owner。

7AK／#364 接通 shareable link create／preview 的 Backend route、strict parser、PostgreSQL adapter 和 production composition。

7AL／#366 接通 application submit／approve 的 Backend route、strict parser、PostgreSQL adapter 和 production composition。Flutter、平台 deep link、申请列表、通知和 purge writer 仍未实现。

7AM／#368 增加 shareable join 四操作 Flutter typed gateway 与身份连续性边界，暂不接 `AppDependencies`、UI 或平台 deep link。

7AN／#370 将该 gateway 接入 `AppDependencies` 和 App 启停生命周期，并在“我的组织”为选定组织创建、显示和复制 opaque link UUID。Backend 仍判定 current owner；本切片不拼分享 URL，也不提供申请、审批或 deep link UI。

7AO／#372 在“我的组织”提供申请人入口：输入 link UUID 后先读取有界 preview，再用固定 application UUID 提交并显式复制给 owner。申请不会自动建立 membership、刷新目录或授予项目权限。

7AP／#374 在选定组织提供输入 application UUID、核对原渠道申请人后明确批准的入口。成功只交付历史 approval receipt；服务端仍判定 current owner，App 不添加项目权限或切换项目。

7AQ／#375 将已组合的 owner-transfer gateway 接到选定组织的交接窗口。已知 membership UUID 经本地核对后明确转让；固定意图重试和历史 receipt 不推导当前 owner，不增加成员目录、co-owner grant 或项目权限。

7AR／#377 在 0095 为创建请求补 value-free tombstone 和同 request lock 防重放检查。它保留全部 live 业务事实，不代表组织删除、恢复或终结清除已实现。

7AS／#379 修复四个既有组织窗口在窄屏高字号软键盘下的输入裁切，仅调整留白、标题滚动和简短动作，不改变请求或权限。

7AT／#381 固定 owner 明确安排普通项目成员的技术合同，仅默认推广者，不附带管理或 PII 权限；数据库与 transport 实现仍须独立验证。

7AU／#383 提供普通项目成员安排的 DB-only writer 与最小 runtime bridge，覆盖历史重放及真实归档／parent 竞态；Backend／HTTP／Flutter 另票交付。

7AV／#385 提供 strict Backend PostgreSQL adapter 与真实 runtime-role 对账；HTTP route 和 production composition 尚未接入。

7AW／#386 接入普通项目成员安排 HTTP 与共享 production composition，沿用 SQL 授权和历史 replay；Flutter 与生产部署另票交付。

7AX／#388 提供普通项目成员安排独立 Flutter gateway 与严格历史 receipt；App／UI 接线、当前访问资格与生产验证另票交付。

7AY／#390 把 shared gateway 接到固定组织的明确安排窗口，区分本地 review、unknown fixed retry 与历史 receipt，不自动授管理权限或切换项目；原生 batch 仍是 synthetic。

7AZ／#392 对实际本地 HTTP 200 做独立 runtime-role 提交观察，证明首次与精确重放的 membership／claim／audit 对账；verifier 与数据库均为 synthetic，不代表生产部署。

7BA／#395 从分享申请批准到明确项目安排做实际 HTTP 对账，确认入组只建 parent、安排才建默认推广者 child，不新增管理 capability；不实现自动项目加入。

7BB／#396 使首次 finite-parent owner transfer 在原锁后统一 forbidden，而不落入 containment unavailable；历史 replay 与既有无到期 grant 规则保持，未新增到期政策。

7BE／#402 在锁后同时检查区间能承载immutable handoff时间；等待期间才active的target或才成为owner的actor稳定forbidden，不把较早transaction time当成当前授权，也不阻断历史replay。

7BD／#400 同时修正 0093／0094 fixture 的并行全库计数假差异，四种受控无关提交保留本域零副作用检查；不改生产授权或隔离级别。

7BI／#412 接通 owner 的有界待审批申请目录与既有明确批准窗口，只列最早20条原pending记录，不识别申请人或保留批准资格；完整队列、资料、通知与生命周期政策不在此票。

7BK／#413 使定向邀请接受成功后能读取原五字段历史回执，并在关闭时沿用父目录的一次在线重读；不把历史 membership UUID 解释成当前成员资格或自动项目加入。

7BJ／#415 把批准历史回执连接到既有显式普通项目安排窗口，固定目标成员而不自动提交；安排仍独立重新授权，不增加成员／项目目录、管理能力或生命周期政策。

7CT／#486 固定组织删除申请与恢复合同：任一 current active owner 可提交申请或在数据库 UTC 首次申请后的连续 720 小时半开窗口内恢复；状态、exact replay、drift、deadline 不延长、恢复期写冻结、live replay／既有管理报告读取例外、普通目录隐藏、owner-only 窄恢复目录、期满不可恢复、purge 失败关闭和最小 value-free tombstone 均有文档定义。本票仅交付文档合同；#350 readiness 不是实现证据，也不证明 DB、HTTP、Flutter、清除、备份或真人平台。

7DN／#527 固定个人空间 CSV 导入 v1：当前 owner 上下文须明确包含 `import_target_pii`，文件绑定四列和有界大小／行数，必须先预览再确认。同空间精确电话／email 只提示，不自动合并；确认重验后整批写入或整批回滚。导入者成为创建者和初始跟进者，不生成接触、阶段或同意，审计不保存 CSV 内容。本票只交付文档合同，不证明导入已实现。

7DR／#535 固定个人空间 PII 导出 v1：当前 owner 上下文必须同时具有 `export_target_pii` 与 `view_assigned_target_pii`，并提供 15 分钟内的已验签 `password` AMR。导出覆盖当前账号在个人空间仍分配的全部 active 对象，使用固定 canonical JSON 与 value-free 审计。本票只交付文档合同，不证明 DB、Backend、Flutter、生产 AMR 或真实文件交付已实现。

7DV／#543 在个人空间 PII artifact 准备完成后提供第二次明确的 Web 浏览器下载请求。delivery 只传递已验证的原始 bytes、固定 MIME 和文件名；失败重试复用同一 artifact，不重新 GET、序列化或新增服务端审计。身份、上下文、权限、在线可信状态、页面或请求代次变化会清除 artifact 和交付状态；非 Web 为 unavailable。界面只表达“已请求下载”，不证明文件保存、打开或保留；原生保存／分享及生产 Supabase password AMR 仍未验证。

7DW／#545 固定个人空间疑似重复对象与可逆合并／拆分合同：两项 capability 和两端 active assignment 才能处理同空间、同类型的精确电话／email 候选。一次 active merge 只含两个对象，保留原事实并记录逐字段来源；全部相关 writer 绑定合并代次，拆分完整分配来源不明事实并原子生效。自动到期、来源分开的同项目关系和既有 PII 导出边界也已固定。本票只交付文档合同，不证明 DB、Backend、Flutter、生产授权、真实 PII 或部署。

7DX／#547 增加未向 runtime 开放的数据库双对象验证／预览原语：调用方必须给出两个已知 UUID；0113 在单 command snapshot 中绑定授权、两端 revision／assignment、精确匹配信号和 retention 截止，原子签发 15 分钟 receipt、访问记录与 value-free audit，并提供 private validator 和固定批量 cleanup。它不发现候选，也不交付调度、Backend／HTTP／Flutter、active merge 或 split。

7DZ／#550 增加 0114 private merge generation ledger 和 contact／项目关系事实代次 fence。trigger 以原 target ID 解析 active generation，并拒绝 caller 伪造或改写代次。activation 与三类 writer 共用 private 串行化边界。runtime 没有 activation 或 ledger 权限。其余 writer fence、receipt consumption、合并投影和 split 完成前，产品不得建立 active merge。

7EA／#552 将 0115 扩展到个人—机构关系。person 与 institution 两端分别绑定 generation。generation 固定单一 target type，因此两端只能都未绑定、仅一端绑定或分别绑定不同 generation。新关系和 created revision 绑定创建时两端代次；结束旧关系只让新 ended revision 记录结束时两端代次。历史不回填。

现有单端匿名化仅在被匿名化的 target 自身属于 active generation 时失败关闭。若被匿名化 target 不是 active member，即使关系另一端属于 active generation，仍可结束关系；ended revision 记录结束时另一端的代次。此 DB-only 边界仍不授予 runtime activation，也不开放用户功能。7EB／#554 已将新的 retention renewal 与 workspace policy update 纳入 0114 global fence；到期双端清除、独立 assignment end、receipt consumption、runtime merge、合并投影、split、Backend／Flutter／部署仍未交付。

7EB／#554 以 0116 在既有 private global fence 内串行化新 renewal 与 policy update。exact renewal replay 在 mutation advisory lock 后返回原历史结果，不要求 target 仍 active，也不进 fence；新 renewal 在锁后取时并重验，policy update 等待后重授权。current due 按当前 workspace policy 动态重算，历史 retention event 的 `review_due_at` 不改。runtime activation 仍关闭；本票不交付到期双端清除或独立 assignment end，也不开放产品 merge。

7EC／#556 以 0117 增加 private activation v2，并把 preview receipt consumption 纳入事务。

actor／request 的精确重放先返回历史 generation，即使 receipt 已清理；首次成功则锁定并消费 receipt、写 request／audit 与 generation，不同 request 不能再次消费。receipt 行锁与批量 cleanup 的 `SKIP LOCKED` 使 cleanup 先提交时 activation 失败关闭，activation 先提交时 cleanup 跳过锁定行，随后 exact replay 不依赖 receipt。

独立会话还验证等待 request lock 时的撤权，以及 activation 与现有 fenced writer 的两个顺序。runtime activation 与用户可用的 assignment end 仍关闭；到期双端清除、runtime merge、合并投影、split、Backend／Flutter／部署仍未交付。

7ED／#558 以 0118 增加独立的个人对象 assignment end DB writer。assignment UUID 是固定的一次性操作标识；精确重放返回原结束时间，身份／workspace／project 漂移拒绝。writer 在现有 0114 private generation fence 内，按 fence→target row→assignment row 的顺序锁定并重验。非 active merge member 的有效 assignment 可结束；active merge member 只有在仍保留另一活动 assignment 时可结束，否则必须先 split。value-free、append-only event 保存操作者、workspace、project、assignment、固定 `user_requested` 原因和结束时间。

并发合同覆盖同 assignment 双调用只产生一条 event 且回传相同时间；end 先行后，0117 activation 因绑定 assignment 已结束而失败且没有 activation 副作用；activation 先行后，最后 assignment end 失败且没有 end event。0117→0118 upgrade fixture 保留既有 target、assignment、retention、preview、generation 和 activation 数据；migration checksum 继续使用 runner 的现有自动验证流程。0118 只交付 DB-only 数据库合同，不授予 runtime 执行权，也不增加 Backend、HTTP、Flutter、生产身份或部署证据。只有 migration、check、fixture、并发、checksum 和独立 dump／restore 在 synthetic PostgreSQL 中通过后，才能报告该合同成立。

7EV／#593 在私有数据库内提供本人账号删除申请与期限内恢复。独立 cycle 固定连续 720 小时，只改变账号状态并保留原关系；旧请求不能改变新 cycle，sole owner 即使在组织恢复期也不能申请。四张 metadata 表与状态、claim、audit 原子提交。PUBLIC／runtime 保持关闭，不接 Backend／HTTP／UI、外部 Auth、scheduler 或生产部署；期满清除和组织作者去关联尚未交付，不勾选 ORG-005 的完整产品验收。

7EW／#595 在私有数据库内把本人明确预览与确认的个人历史接触复制为独立组织项目核心事实。预览绑定 revision 与 15 分钟期限；副本只保留五项核心字段，不改变个人来源，不接现有报告或 contributor 计数。三张 private 表同时纳入组织终结清除，新增 confirmation tombstone 防止清除后重用 UUID。PUBLIC／runtime 保持封闭，不接 Backend／HTTP／UI、scheduler 或生产部署；不称为完整历史贡献、公开匿名或账号期满清除。

7EX／#597 只在私有数据库为当前 due pending 账号解除历史贡献 preview／confirmation 的 actor／source 引用，以 cycle 和完成时间记录原子步骤。跨组织核心副本、个人原记录与成员事实保留；组织 purge 继续清除其副本。它不标记账号 deleted，不处理原生组织作者或统计 contributor，也不开放 runtime、Backend／HTTP／UI、scheduler 或生产。

验收：定向邀请与公开申请链接不能混用；组织始终保有所有者；删除与恢复状态可演练；PII 导出需要独立权限、近期重新认证和审计；合并不会丢失来源且可以拆分。

## 13. 每个切片的 Definition of Done

每个切片只有同时满足下列条件才算完成：

1. 对外模块接口有中文文档，说明用途、输入、输出、副作用、授权和失败；
2. Drift 与 PostgreSQL migration 包含约束、索引、从零初始化和真实旧版本 fixture 升级测试；
3. 领域行为、后端授权、事务、不变量和错误分类有自动测试；
4. 关键 Widget 同时覆盖成功、失败、离线、权限失效和恢复状态；
5. Android、iOS、Web、Windows、macOS、Linux 均通过 build smoke，相关真机能力通过有针对性的 integration test；
6. 重要 SQL 有命名示例、synthetic fixture、预期结果和公式／时区／缺失值说明；
7. `docs/manual/` 同步新增或更新相应章节，正式源码片段可追溯并可复制；
8. 文档、中文注释、测试和行为在同一个变更中同步更新；
9. formatter、静态分析、单元／Widget／integration 测试、migration 重建、生成文件检查、文档链接检查和 SQL 对账全部通过。

涉及 PII、认证、同步、权限或管理统计的切片还必须有负向测试：证明无权者、过期设备、重复请求、伪造客户端、被抑制统计和删除后缓存无法绕过边界。

## 14. 全局发布门槛

首个公开版本发布前必须全部满足：

- Supabase Auth 已在六平台验证登录、登出、token 刷新、恢复、deep link 和失败语义；否则已依据 ADR-0096 切换 Cognito；
- 正式路径没有 MD5、演示密码、硬编码账号、数据库直连凭据、service-role secret 或仓库中的真实 PII；
- 依 ADR-0097 对预计生产规模、备份恢复、区域、连接池、日志与成本重新评审 Supabase PostgreSQL；必要时迁移到 Cloud SQL；
- PostgreSQL 与 Drift 都完成备份、恢复、灾难演练，并记录可接受的 RPO／RTO；
- 六个平台都能构建，并通过登录、持久化、离线记录、同步恢复和会话恢复 smoke test；
- 管理统计只开放已批准的固定报告形状，并通过阈值、贡献者保护、完整网格、互补隐藏、审计和重识别测试；发布材料不声称形式化不可重识别；
- 权限撤销、成员退出、账号／组织删除、PII 保留到期和本地缓存清除完成演练；
- App 内置说明书与发布 commit／版本一致，章节、snippet、链接和复制功能检查通过。

## 15. 技术边界：已确认、必须验证与延后选择

### 15.1 已确认

- Flutter 是六平台正式客户端；Drift／SQLite 是 offline-first 本地事实与 SQL 学习载体；
- 客户端只连接自有 HTTPS API；Backend 负责授权、验证、幂等、冲突、隐私和审计；
- 当前阶段共享事务数据库是 Supabase PostgreSQL；认证优先 Supabase Auth，失败回退 AWS Cognito；
- 应用使用自己的 `app_user_id`、membership、capability 与审计，不把认证商 subject 或数据库角色当作业务权限；
- warehouse 只接收去身份化事实与维度，并通过标准 SQL／ETL 边界接入。

### 15.2 开工后先验证

- Supabase Auth 在 Windows、macOS、Linux 的 SDK／浏览器回调、安全存储和 session 恢复质量；
- Drift Web 在 OPFS、IndexedDB、隐私窗口、双标签和崩溃恢复下的可靠性；
- 原生平台的后台同步、系统通知、定位和安全存储能力及各自降级；
- Cloud Run 到 Supabase PostgreSQL 的区域延迟、连接池、IPv4／IPv6、TLS 和故障行为；
- PII 本地加密、密钥保护、七十二小时离线访问和远程撤销之间的可实现边界。

验证结论必须形成 spike 记录；若推翻已接受选择，新增或取代相应 ADR，不能只在实现代码里悄悄改变。

### 15.3 延后到相应切片决定

- Backend 语言与框架：Node.js／TypeScript 是当前建议，Go 是可接受备选；以团队学习成本、部署、类型安全和可维护性 spike 决定；
- 具体 state management、图表库、设计 token 工具、地图／geocoder 与通知插件；
- warehouse 厂商及 ETL／ELT 工具；
- 平均心率将来支持的设备和采样协议。

这些选择不得改变已确认的领域语义、API 边界、SQL 可读性、六平台合同、隐私规则和正式代码教学要求。

## 16. 批准状态与 GitHub Issues 输出

本文件 1.0 已于 2026-07-31 由用户整体确认。1.1 的 Outbox、早期闭环、平台证据、隐私查询面和 ADR 治理调整已于 2026-08-03 确认，状态为 `accepted`。

1.2 于 2026-08-05 依 ADR-0100 澄清 push 结果与 pull cursor 的不同事实。push 结果不推进 pull cursor。只有远端 batch 已在本地完整落盘才推进 pull cursor。

后续实现以 GitHub 父 Issue、Slice 0 至 7 子票和独立发布门槛控制范围。不以口头理解取代 requirement ID、测试和 Definition of Done。

GitHub 实施地图为 [#1](https://github.com/XavierOwen/tongxingzhe-app/issues/1)。当前主线为 [#9 Slice 7](https://github.com/XavierOwen/tongxingzhe-app/issues/9)。先按 §5.7 的 `ORG-005`、`ORG-050` 至 `ORG-059` 区分账号恢复、历史贡献来源去关联和期满清除，再按 §5.6.5 核对可逆拆分。组织历史事实须保留，个人空间须清除。账号删除和组织删除各用自己的期限与执行范围。

批准后的执行规则：

1. 在现有父票下按依赖拆分可独立验收的工作，引用适用的 requirement ID、ADR、测试和 Definition of Done。
2. 同一业务结果的关联变更可在同一 PR 交付。超出票据范围的变更单独评估。
3. 需求变化时，先判断应更新领域词汇、ADR、Spec、指标定义还是实现票，再同步修改测试、代码和说明书。

本次批准只授权按 Issues 组织后续实施，不授权跳过票据范围、隐私门槛或发布检查进行整库重写。

## 17. 追溯来源

- [领域上下文与统一语言](../CONTEXT.md)
- [架构决策记录](./adr/README.md)
- [当前代码差距审计](./research/current-code-gap-audit.md)
- [目标架构](./research/target-architecture-and-migration-plan.md)
- [Flutter／Drift 六平台研究](./research/flutter-drift-six-platform-constraints-2026.md)
- [认证方案比较](./research/flutter-auth-provider-comparison-2026.md)
- [Supabase PostgreSQL 与 Cloud SQL 比较](./research/supabase-postgres-vs-cloud-sql-2026.md)
- [历史后端与 SQL 方案研究](./research/operational-sql-backend-2026.md)

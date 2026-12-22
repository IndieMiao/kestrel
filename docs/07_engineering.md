# 07　工程实现与数据契约

## 技术默认

原型使用 Godot 4.8 stable、GDScript、2D Compatibility 渲染、Python 3.10+ 标准库工具。与现有工程集成时保留已有引擎和结构，在决策记录中说明映射。选择这套默认是为了让 Claude 可用文本场景、数据文件与无窗口测试迭代。像素与预渲染两条路线都输出贴图、动画元数据和挂点，替换画风不改战斗代码。

**包内已经有的内容。** game/project.godot、squad_lab.tscn、src/lab.gd、src/sim.gd、tests 组成独立跟随实验。它实际只读取 follow.json，使用 B/P/N 圆形标记和直线命中提示，24 个接近小队的目标，只测集结、索敌与冷却。攻击为即时、敌人不造成伤害，原地站立也能清场。没有加载完整关卡、英雄技能、美术与存档。其余 JSON 是接下来接入的合同。不要以通过实验宣称完成 M1。

## 建议分层

| 模块 | 所有权与入口 | 必须能单测的内容 |
|---|---|---|
| App / Flow | Boot、Camp、Prepare、Battle、Result、Roster、Forge、Tavern | 重复进入退出不重复订阅。退后台停止模拟并清输入。 |
| Content | 读取 game/data/*.json，按 schema 与内容版本校验，建立 ID 索引 | ID 唯一、引用存在、字段范围、池概率、时间升序；错误定位到文件与字段。 |
| BattleSim | 独立 RefCounted 状态。输入 tick、目标、强化选择；输出快照与事件队列 | 固定步长、队形、状态转换、伤害、奖励、胜负。不能依赖渲染帧或实际时钟。 |
| Presentation | Godot 场景显示地面、单位、特效、HUD、声音 | 只消费事件。动画结束不负责清账或掉落。显示端可切换几何、像素或预渲染资源。 |
| Meta / Wallet | 编队、库存、锻造、天赋、招募、奖励流水 | 同一 grant_id 或 request_id 仅入账一次。负余额、重复角色、非法池应被拒绝。 |
| SaveStore | 版本迁移、临时文件、备份、恢复和本地待提交事务 | 断写、双击、崩溃重放、配置更新、应用升级。 |
| Services | Clock、RNG、Analytics、RecruitService、BillingAdapter | M2 启用本地实现、注入测试随机数；M4 切换服务器和商店沙盒。 |

建议新增 game/src/{battle,meta,ui,services} 和 game/scenes。保留 squad_lab.tscn 作为开发回归场景，M1 有可玩的 1-1 后切换主场景。使用输入命令驱动模拟，移动、技能、伤害和结算只写一处。配置内时间单位秒，转为 round(sec × 60) 物理帧，至少 1 帧。分离波次、掉落、表现随机流。相同构建、设备和输入序列下重放比较事件，不承诺跨平台浮点逐位相等。

### 数据文件

- follow.json 给定投影、边界、速度、槽位与首发三人的普攻。将 stats 与位置拆开，补齐阿斯特拉，按编队 ID 取属性。battle.json 记录关卡与敌人数值，waves.units 展开顺序见 02。战斗框架按章、关 ID 可扩展。
- roster.json 是 12 人的设计清单。lead / assist 为人类可读描述，开发时为四位原型英雄建立明确 skill_id、数值表和触发器，禁止运行时解析自然语言。progression.json 的 gear 元组依次为 id、名称、槽位、说明；talents 为 id、名称、每阶效果。同样以 ID 分派，逐项写测试。
- tavern.json 给完整池规则，M2 独立配置实验卡池。game/data 不放音视频和密钥。导出时显式包含 *.json 等非资源文件，并在离线导出包中实读验证。用版本化迁移代替静默填入余额。
- 新增内容要同步更新 JSON、说明与测试。若公式与测试不匹配，先复现，记录假设和影响。优先级为用户最新确认、设计规则、当前配置数值、实验实现、旧图。不能为了通过测试随意重写预期。

### 持久化与异常

M2 使用 user:// 下版本化本地存档。示例为目标结构，字段可扩展，不是已经交付的运行时存档。

```json
{
  "schema": 1, "rev": 1, "content": "1.0.0",
  "team": {"lead":"bruno","aids":[],"level":1,"xp":0},
  "heroes":{"bruno":{"stars":1,"shards":0}},
  "wallet":{"coins":0,"scrap":0,"blue":0,"gold":0,"selector":0},
  "universal":{"SR":0,"SSR":0,"UR":0},
  "gear":{"owned":[],"preset":{}}, "talents":{}, "stars_by_stage":{},
  "flags":{}, "pity":{"standard":[0,0],"event":[0,0]},
  "ledger":[], "recruit_history":[], "active_run":null
}
```

1. 写入前克隆当前状态、检查版本和余额，按 request_id 去重。包含所有扣费、产出、计数、流水和结果后写临时文件，校验可重读，保留上一版，再原子替换。启动从有效文件中选最新完整 rev。坏档先隔离，不静默重置。
2. 每场唯一 run_id。临时战利品存 active_run，按 run_id / 波 / 敌人或奖励种类去重。结束后一次性结算 run_id，首通奖励另用 profile_id / stage_id / first。结算界面重开只读同一凭据。攻击结果与结算过程不由客户端展示回调触发。
3. 波前、强化后和切后台保存物理帧、中心、英雄和敌人、冷却、HP、生成器、机关、子弹、待发效果、随机状态、已领奖记录。优先精确恢复；损坏时回到最近完整波前快照，替换未提交的临时奖励。输入指针永不恢复。版本不兼容时结清已完成波次并退回营地。
**K07 开发入口与正式构建。** 开发测试池的界面与配置只放在 game/src/dev/ 和 game/data/dev_*.json；export_presets.cfg 的正式预设把两者写进 exclude_filter，BattleFlow 只在 ResourceLoader 能找到 src/dev/dev_tavern.gd 时显示战役图“酒馆”，且用 load() 而非 preload，缺文件不报错。tools/check.py 导出 .pck 后由 export_pack_probe.gd 确认包内没有这三个文件、仍有 battle_flow.gd，并从包启动一次。测试档文件名在 dev_tavern.json save_file，verify.py 要求它与 save.json 的 file 不同。

**K07b 正式酒馆（KES-C-35）。** 正式酒馆的流程、画面与配置不在 src/dev/：game/src/meta/tavern_flow.gd、game/src/ui/tavern_view.gd（battle_view 直接 preload）、game/data/recruit.json，战役图“酒馆”始终显示；开发测试池改为 src/dev/dev_tavern.gd 继承 tavern_flow.gd，入口改为战役图左下“测试池”，仍只在 dev 脚本存在时出现。export_pack_probe.gd 另外核对包内有这三个正式文件，并用包里的 battle_flow 打一局 1-1 胜利、进战役图“酒馆”、用结算发的招募券十连一次，确认没有测试池入口、标记、试玩和重置。招募券与抽卡结果写在同一份 profile.sav（wallet.blue 与可选的 tavern 小节，schema 仍为 3）。

**K06a 实现。** 存档在 user://save（game/data/save.json：dir、file、magic、content、ledger_keep、settled_keep），代码在 game/src/meta/save_store.gd（文件）与 profile.gd（内容与迁移，纯逻辑）。
- 文件 profile.sav：首行 `KESTREL-SAVE <正文 SHA-256> <正文字节数>`，其后为正文 JSON。schema 2 正文字段：schema、rev、content、profile_id、team {lead, aids}、xp、wallet {coins, …}、heroes {owned, loans}、gear {owned}、stages {关卡: {stars {clear, hp, time}, first}}、settled（已入账 run_id，保留最近 settled_keep 条）、ledger（收据 {run, stage, outcome, coins, xp, first, first_key}，保留最近 ledger_keep 条）。上方示例记为 schema 1（纯 JSON、无首行）。
- 提交：写 profile.tmp → 重读校验首行、哈希与 rev → 复制当前 profile.sav 为 profile.bak → 把 profile.tmp 改名覆盖 profile.sav。任一步被杀，磁盘上至少有一份完整文件；启动读 .sav、.tmp、.bak，取校验通过且 rev 最高的一份，完整的 .tmp 视为已提交并补完改名，半截 .tmp 直接删除（不算坏档）。写失败时文件保持上一版，内存中的进度保留，结算页显示“保存失败，下一局开始前会再试”，下一局开打前重写。未做 fsync，断电级别的持久性未保证。
- 坏档：.sav 首行、长度、哈希、JSON 或字段（负数、类型不对等）不通过即视为损坏，改名为 profile.sav.bad-n 保留，不删除；有完整的 .bak/.tmp 时用它并提示“已恢复到最近一次完整保存”，都不可用时新建档并提示“已另存旧文件并重新开始”。提示是开局前的面板，点“知道了”或返回键后才开始计时。存档里的编队不再合法（内容更新删了英雄等）时换回默认编队并提示，金币等其余内容照常读取。
- 版本：migrate() 逐级升级（目前 1 → 2），不认识的字段原样带过，不补余额；schema 1 的星章若只存数量，1 颗以上只能证明“通关”，3 颗为三项全有，2 颗只保留“通关”。原文件首次迁移时另存为 profile.schema1。存档 schema 高于本版本时不改动、不移动该文件，本次启动不保存并提示。
- **K06b schema 3**：正文增加 level（1～20）、wallet.scrap、gear.equipped {weapon, armor, badge}（装备必须已拥有）、talents {id: 阶}、ops（消费收据 {req, op, coins, scrap, xp, …}，保留最近 64 条，按 req 去重）；ledger 收据增加 drops [{gear, new, scrap}] 与 scrap。xp 改为未花的余额。migrate() 2 → 3：等级 1（schema 1 带来的 level 限制在 1～20 内保留）、经验与金币原样、锻材 0、不装备、无天赋（schema 1 带来的合法天赋表保留，否则移到 talents_v1）、ops 为空，不补任何余额。字段检查把“装备了未拥有的模板”“等级 0”等视为坏档。
- **KES-C-34 schema 4**：talents 改为天赋树已点亮的格 {格 ID: 1}（大于 1 视为坏档），新增 talent_refund（迁移退还的天赋点，非负整数）。migrate() 3 → 4：原九个天赋每一阶按 migrate_points_per_rank 计入 talent_refund，只认九个旧 ID、0～3 的整数阶，其余不计；talents 清空，原表另存 talents_v3；金币、等级、装备、收据原样，不补任何余额。schema 1 / 2 带来的天赋表按旧规则（九个 ID、上限 3 阶）判断后一并退点。迁移提交本身被打断时，重新打开仍只退一次（迁移后的正文 rev 更高，旧正文每次都从同一张旧表算）。
- **KES-C-47 schema 6**：新增 team_slots（已开的英雄位数，1～3，主将、左援、右援依次）。新档为 1，队伍取 team.json start.team（只有布鲁诺）；Profile.settle 首通 slot_unlock 里的关卡时抬高 team_slots，新槽若空，放进第一个能出战、不在队里的英雄，收据带 slots 与 slot_hero。migrate() 5 → 6：按已通关的关卡（first 为真或通关星已有）算 team_slots，队伍按槽位收（主将不动，援军往左挤，放不下的离队、仍拥有），其余字段原样，不补余额。原文件首次迁移时另存为 profile.schema5。字段检查把 team_slots 不在 1～3 视为坏档；英雄在未开的槽里由 TeamRules 判为 locked，存档里的队伍不合法时退回按槽位收过的队伍或新档队伍并提示。
- **KES-C-60 schema 7**：gear.equipped 换成 gear.worn {英雄: {槽: {id, q}}}（空槽不写），gear.stock 仍计全部件数（穿着的也算）；同一模板同一品质穿着的件数不能超过库存件数，否则视为坏档。ops 合成收据多一个 onto（合成用到一件穿着的，新件穿回谁身上）。migrate() 6 → 7：原来整队那一套按槽给当前主将（该模板品质最高的一件），援军按顺序各拿同模板还空闲的最好一件，其余留仓库；不认识的模板、槽位不对、库存里没有的不穿；旧槽位原样存 gear.equipped_v6；英雄、星级、库存、金币、锻材、招募券、天赋、等级、关卡原样，不补余额。原文件首次迁移时另存为 profile.schema6（先复制成 .part 再改名，迁移中途被杀也不会留下半份备份）。
- **KES-C-77 schema 8**：talents 改为新天赋树 {格 ID: 阶}（1～3，大于 3 视为坏档），新增 talent_free_reset（免费重置剩余次数，非负整数）和可选的 talent_notice（旧树投过的点数，第一次打开天赋树显示后删除）。migrate() 7 → 8：旧 talents 整表移到 talents_v7（不认识的 ID、异常阶数、非表值一样移走），talents 清空，talent_refund 原样，talent_free_reset 取 talent_tree.free_resets（1），talent_notice 按旧树每格价格算；金币、装备、英雄、关卡、收据原样。原文件首次迁移时另存为 profile.schema7。KES-C-74 若先合并占用 schema 8，本迁移顺延为下一号并在其后链式升级。
- **KES-C-80 schema 9**：新增 intros（还没放过的首次引导，功能 ID 数组，最早的在前）。哪些功能已开放不存档，由 game/src/meta/unlocks.gd 按 data/unlocks.json 从“已通关的关卡”（first 为真或通关星已有）现算，所以旧档升级后自动补齐它已通关的关卡打开的功能。Profile.settle 首通打开新功能时把有引导的功能排进 intros，收据带 unlocks（这次打开了什么）与 rated（这局是否评星）；关卡星章（unlocks.json stars）开放前只记通关星、不发星章券。引导放完、被跳过或中途离开页面时从 intros 移除并保存；结束前重启会再放一次。migrate() 8 → 9：intros 为空，其余原样——旧档已经用过的功能不再弹引导。字段检查把 intros 不是字符串数组视为坏档。原文件首次迁移时另存为 profile.schema8。KES-C-71、KES-C-74 若先合并占用 schema 9，本迁移顺延为下一号并在其后链式升级（迁移测试覆盖从 schema 1、8 直接升到最新）。
- **KES-C-71 schema 10**：新增 bestiary {敌人单位: 1}（图鉴里遇到过的敌人，值只能是 1，否则视为坏档）。Profile.settle 把本局在场上出现过的敌人（BattleSim.result().met：场上小怪、首领与首领召来的援兵）记进去，收据带 met_new（本局第一次遇到的）；只加不减，试玩不记。migrate() 9 → 10（排在 KES-C-77 的 7 → 8、KES-C-80 的 8 → 9 之后）：按已通关的关卡（first 为真或通关星已有）把这些关卡会出现的敌人（field.order、field.boss.unit 与首领招式召唤的单位）补进 bestiary，其余字段原样。原文件首次迁移时另存为 profile.schema9（更早的存档逐级升上来，另存的是原来的版本号）。
- **C-33 schema 5**：gear.owned 换成 gear.stock {模板: [白, 绿, 蓝, 紫, 金 各几件]}，gear.equipped 不变（槽里写模板，出战用库存最高品质的一件）；ops 增加 merge {gear, from, to, used, scrap} 与 dismantle {gear, q, gain}；ledger 收据的 drops 改为 [{gear, q, new, scrap: 0}]、scrap 恒为 0（旧收据原样保留）。migrate() 4 → 5：owned 里每个模板变成一件白色（不认识的模板也保留，防内容回滚丢装备），槽里装着的模板若在库存中就保持装备，否则卸下；锻材、金币、经验、等级、天赋、收据原样，不补余额。原文件首次迁移时另存为 profile.schema4。字段检查把“库存件数不是非负整数”“装备了库存里没有的模板”视为坏档。合成与拆解和其他消费一样带请求号，扣件、扣锻材与给件在同一次提交里。
- K06b 修正：文件夹里只有一份半截 .tmp（第一次提交就被杀）时不算坏档，删掉后按新档打开。
- 未做：上文第 3 条（波前 / 强化后 / 切后台的局内快照与 active_run）。局中被杀或退出时本局不入账，回到开局前的完整状态。

4. 招募在播放前持久化结果。取消演出不能取消已完成交易。未写成功时保留旧版本，提示重试。测试档与正式档分开；不可迁移调试货币至生产。

### 线上边界，仅 M4

服务端持有资产、招募随机数、保底、活动时间、订单与发奖权。建议关系库事务、唯一请求键、账本和版本化目录。离线原型的任意数值不可直接升级为线上钱包。服务器不可用时可保留训练模式，不能先垫付付费奖励。

| 方法与路径 | 关键语义 |
|---|---|
| GET /v1/profile | 当前档案、rev、服务器时间与活动版本。 |
| GET /v1/banners | 当前池、分项概率、目标、起止时间、保底、下一版本提示。 |
| POST /v1/recruits | request_id、pool_id、version、count 为 1 或 10。回传原顺序结果、碎片、升星、余额和两计数。请求冲突或池已变更不扣券。 |
| POST /v1/runs / POST /v1/runs/{id}/settle | 服务端分配场次、配置和种子；验关、限额、结算去重。掉落由服务端决定。 |
| POST /v1/orders/verify | 服务端核验平台凭据，与商店交易 ID 唯一绑定。待核验、成功、失败、撤销可追踪，恢复购买不得重复发货。 |

客户端断线后按原 ID 查询或重试，服务端验证账号归属、同 ID 相同载荷、余额非负、活动窗口与版本。并发同一账户需串行保护。支付沙盒覆盖重复回调、退款、跨设备、丢包与订单恢复。日志不存原始票据、密钥或个人敏感资料。

### 构建与测试环境

- Windows Worker 跑 Python 数据测试、Godot 无窗口回归和 Android 调试导出。优先先跑本地脚本，仓库接入后再配置 CI。自托管机器只执行可信分支任务，签名与生成密钥不得进入普通测试任务。
- Godot 无窗口回归按目录自动发现（KES-C-81，tools/engine_tests.py）：game/tests 顶层的 .gd 只要 extends SceneTree 并打印唯一的“<标记> failures=”，tools/check.py 与远程检查 test 步都会跑，新增测试只加文件；截图、写档子进程、报告等工具按文件名后缀或文件内 `# engine-tests: skip <原因>` 排除。做法见 docs/plans/C-81.md。
- Mac mini 用于 iOS 导出、Xcode 签名与真机回归。锁定 Godot 编辑器和匹配模板，安装目标平台构建工具后添加导出预设；包内无 APK、证书或已配置商店账号。
- 构建记录提交、引擎、资源清单、配置版本、设备、日志和产物位置。先做开发包，确认数据导入、断网启动、暂停恢复和屏幕适配。发布构建检查移除开发发券、调试面板、测试端点和未授权内容。

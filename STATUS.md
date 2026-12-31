# 当前快照 · 交接日 2026-12-20

K00 已在接手环境复测通过，K02 跟随模拟、K03a 1-1 战斗规则、K01 资产管线离线部分（validate / pack / 占位图集）已合入，K03b 1-1 可玩切片（画面与流程）已交付待审（见下方续作记录），K03c 修复 macOS 上界面字体读取失败（mac-mini 上 check.py 恢复通过），K05a 1-2 弓手关、K04 四人编队（阿斯特拉加入、拥有与借用分开、结算页换队、四人主将技与援技、阵营双人效果、命中序列回放）、K03d 内置开源中文字体与合成提示音（KES-C-24）与 K08a 战斗中四名英雄换上 PixelLab 八向精灵（KES-C-23，敌人与场景仍是占位）已合入，K05b 1-3 首领、星章与选关已交付待审（1-2 胜利后点“下一关”进入 1-3，结算页“选关”打开战役图，见下方续作记录），K06a 本地存档与结算入账（KES-C-19）已交付待审：金币、经验、首通、各关最佳星章、解锁与编队写入 user://save，原子提交、断写恢复、版本迁移与坏档提示。K07 酒馆试抽（KES-C-21）已交付待审：战役图“酒馆”进入开发测试池（蓝池、金池各四人，独立计数），单抽／十连、双保底、碎片与升星、跳过演出、替换主将／放入援军、试玩、招募记录，只写独立测试档 dev_tavern.sav，正式导出包剔除入口，没有真钱入口。K07b 正式酒馆（KES-C-35）已交付待审：正式包战役图“酒馆”打开正式存档上的“常驻招募”（同四人），招募券靠打关获得（胜利 1、首通 10、新星章 2，可配置），单抽／十连、双保底、碎片、招募记录与测试池一致，抽卡与编入立即写入 profile.sav；开发测试池改从战役图左下“测试池”进入，正式包仍不带。K06b 掉落、锻造、三槽装备、等级与天赋（KES-C-20）已交付待审：每波 30% 掉一件普通装备、胜利再掉一件，重复自动拆成锻材；结算页“成长”可锻造、穿戴三槽（武器、护甲、徽记）、花经验升级、花金币点九个天赋，余额不足说明原因且不扣；全部写进同一存档（schema 3），断写与重放不会扣费无物或双发。K09a Android 调试包（KES-C-25）已交付待审：`python3 tools/export_android.py` 在 cardigan-ci 导出调试 APK（57,769,643 字节，包名 dev.kestrel.debug），装机试玩由设备验证项完成，真机性能未测。0.1.0 录屏（KES-C-28）：`python3 tools/record_tour.py` 在有 Xvfb 的 Linux 机器上自动打 1-1、战前换队、1-2、1-3 并录成无声 mp4，已在 cardigan-ci 的 Xvfb 虚拟屏幕录出约 98.6 秒的无声 mp4（720×1280），上传到 KES-C-28，只给所有者看。天赋树（KES-C-34）已交付待审：结算页“成长”→“天赋树”，进攻、守备、技艺三枝各 6 格，天赋点来自远征团等级，三个大天赋改变打法，重置花 60 金币，旧档已点天赋迁移时退为天赋点。尚未完成 M0。启动 `godot --path game` 先进主页（KES-C-48），结算页“换队”可换主将与援军，进度退出后保留。下一步按 08 节依赖做 K09 余下部分（真机性能与可用性、iOS 工程）；K01 真实供应商部分待授权。工作项定义见 docs/08_delivery.md。

| 状态 | 范围 |
|---|---|
| 已运行 | Godot 4.8 stable 无窗口启动、模拟跟随与合成输入测试，Python 数据及概率参考测试，两个资产计划 dry-run。记录见 verification.txt。K01：资产清单校验、图集打包、程序占位图集、Godot 读取图集与动画元数据（tools/test_assets.py、game/tests/asset_pack_smoke.gd）。 |
| 仅作实验 | squad_lab.tscn（`godot --path game res://squad_lab.tscn`）：720×1280 的 B/P/N 三人物理位置与射程、触摸取消、自动接敌、归队、暂停与重开，24 个无伤目标。保留为跟随回归场景。 |
| 已运行（K02） | 60 Hz 整数帧模拟模块 game/src/battle/，分离、触摸取消、锁定缓冲、强制归队取消前摇；IN-01、IN-02、IN-03、COM-01 无窗口测试与反向急拖回放回归。 |
| 已运行（K03a） | game/src/battle/battle_sim.gd：pine_01 四波 27 敌、哥布林／盾兵／突袭兵预警与攻击、火药桶、三人普攻、布鲁诺回旋盾（含双翼回程）、佩妮挂弹、尼克破甲补雷、共用 300 生命与临时盾、第 2 波二选一、下一波、90 秒时限、胜负与金币经验结算；COM-02、COM-03、COM-05 与脚本对局无窗口测试。 |
| 已运行（K03b） | 主场景 game/scenes/battle.tscn：1-1 几何占位画面、红色斜纹预警（在接敌圈之上）、波次进度、共用生命与护盾、倒计时、暂停面板（继续、指尖模式、重试、退出，重试与退出需确认）、底部三头像冷却与被动进度、下一波按钮、第 2 波二选一面板、胜负结算与奖励预览、重试；无窗口合成触摸从开局打到结算再重试。Xvfb + llvmpipe 软件渲染截图已人工查看（非实体屏幕）。 |
| 已运行（K05a） | 1-2 pine_02：弓手瞄准线、开场与每第三箭的蓄力齐射、背击 ×1.5 与打断齐射、第 2 波两翼弓手；1-1 胜利后“下一关”进 1-2，失败重试；原地不动、绕后、撤退三种打法脚本对局（game/tests/k05_runs.gd）与弓手单元测试（k05_battle.gd）；1-1 脚本对局数值锁定在 k03_runs.gd。 |
| 已运行（K04） | game/src/meta/team_rules.gd、roster_state.gd：编队校验（重复、缺主将、未拥有未借用、未知英雄、超员均拒绝并给原因，状态不变）、拥有与教学借用／试用分开、阵营双人效果与队旗；battle_sim 按阵容出战，布鲁诺回旋盾／盾护、佩妮弹跳炸弹／挂弹、尼克弧光／破甲补雷、阿斯特拉雷锤／余电；结算页“换队”界面；固定阵容与三套换位阵容的命中序列回放；默认阵容 1-1 三条脚本对局与合并前逐事件一致。均为无窗口测试，画面未目视。 |
| 已运行（K03d） | 内置 Noto Sans SC 子集字体（OFL，系统字体退为后备），导出 .pck 含字体与授权文件；命中、受伤、破盾、波次开始、胜负六种程序合成提示音，暂停面板“音效”开关存入 user://settings.cfg。字形覆盖与 CPU 字形图检查，非实体屏幕；声音未试听。 |
| 已运行（K05b） | 1-3 pine_03：食人魔大锤、第 2／5／8 击铆钉试炼（减伤、两侧铆钉由集结点击碎、眩晕增伤、超时整场预警扣 45 一次）、半血余震；三关星章（通关、生命 ≥50%、用时 ≤75 秒）与本次启动内各项最佳；结算页“选关”与战役图（前关胜利解锁）；打断、不打断、原地三种打法脚本对局（game/tests/k05b_runs.gd）与单元测试（k05b_battle.gd）；k03b_autoplay 打到 1-3 胜利、原地失败与战役图。 |
| 已运行（K01b） | PixelLab 真实出图：布鲁诺、佩妮、尼克、阿斯特拉五动作八向共 1,088 帧，原件与哈希在 art/source/pixellab，报告 art/review/pixellab/report.md。K08a 已打包进 game/assets/sprites。 |
| 已运行（K08a） | 战斗中四名英雄用八向精灵：待机、跑动、急转逐格转向、出手（接触帧对齐命中逻辑帧）、受击、全灭倒地，脚点对齐模拟脚点，不翻转；缺图集的英雄退回几何占位并告警。无窗口测试与 CPU 合成图（非渲染器截图、非实体屏幕）；Xvfb 截图、真机手感未做。 |
| 已运行（K06a） | game/src/meta/save_store.gd、profile.gd：user://save/profile.sav（首行校验和 + JSON），写临时→重读校验→备份→改名提交；按 run_id 一次入账、首通按 profile/stage/first 一次；坏档隔离并提示，schema 1 迁移，新版本存档不动；k06a_save.gd 含 1-1 原地实打 ECO-01、三个断点的写入中断、8 次真实 SIGKILL 子进程。无窗口测试，提示面板画面未目视。 |
| 已运行（K07） | game/src/meta/tavern.gd（品质判定、双保底、重复转换、订单去重、编入）与 game/src/dev/（开发测试池界面，正式导出排除）；REC-01～04 GDScript 测试，并与 tools/verify.py 参照逐条比对（fixtures/rec_reference.json）；测试档与正式存档隔离、导出包不含入口。无窗口测试 + Xvfb 软件渲染截图（非实体屏幕）；真实立绘演出未做。 |
| 已交付待审（K07b） | 正式酒馆 game/src/meta/tavern_flow.gd（流程，测试池 src/dev/dev_tavern.gd 继承它）、game/src/ui/tavern_view.gd、game/data/recruit.json；Profile.settle 按 progression.json recruit_tickets 发招募券；game/tests/k07b_recruit.gd 与导出包探针（从包里打 1-1 → 酒馆 → 十连）。画面只在无窗口测试中绘制，未目视。 |
| 已运行（K06b） | game/src/meta/progression.gd（掉落入账、锻造、三槽、等级、天赋、进场属性快照）、profile.gd schema 3 与 2 → 3 迁移、battle_sim 接上 7 件装备与 9 个天赋效果和独立掉落随机流、结算页掉落行与“成长”面板；k06b_growth.gd：每件装备每个天赋在真实战斗模拟上的数值、掉落概率与确定性、ECO-02 各类拒绝不改档、三个断点的锻造中断与重放、6 次真实 SIGKILL 子进程锻造、1-1 连续 20 次（含 4 次暂停重试）账目逐次对齐。无窗口测试 + Xvfb 软件渲染截图（非实体屏幕）；手感与数值平衡未试玩。 |
| 已运行（K09a） | game/export_presets.cfg“Android Debug”预设与 tools/export_android.py（预检、导出、包内逐文件核对、apksigner 验签）；cardigan-ci 上已导出调试 APK（arm64-v8a、x86_64，调试签名）；check.py 导出该预设的 .pck 并核对全部正式 data JSON、字体与精灵，能从包启动。装机打完 1-1 由设备验证项完成，本记录未亲测；**真机性能未测**（本卡不测）。 |
| 已交付待审（C-27） | 0.1.0（代号 finger）三平台自用包：game/export_presets.cfg 新增 macOS（Apple 芯片、ad-hoc 签名、不公证）预设，版本号统一 0.1.0 并显示在战役图右下角；`python3 tools/export_release.py` 从同一提交导出 Linux、macOS、Android 三个包并逐包核对。三个包已导出；Linux 包在 Xvfb 虚拟屏幕上打完 1-1；macOS 启动与 Android 装机由设备验证项做。见下方 C-27 续作记录。 |
| 已运行（C-28） | game/tests/tour_record.gd（录屏用自动对局：1-1 →“下一关”→ 1-2 开局退出到结算页“换队”放入阿斯特拉 →“出战”打 1-2 →“下一关”打 1-3，片头与底条标“非实体屏幕”）与 tools/record_tour.py（xvfb-run + Movie Maker 逐帧渲染，ffmpeg 去音轨转 mp4，ffprobe 核对）；无窗口流程与录屏工具单元测试已跑；cardigan-ci 上已录出 98.6 秒 720×1280 无声 mp4 并逐段抽帧目视（Xvfb + llvmpipe 软件渲染，非实体屏幕）。 |
| 已交付待审（C-34） | 天赋树：进攻、守备、技艺三枝各 6 格（共 18 格，原九个天赋并入），同枝前一格亮了才能点下一格，每格花 1～3 天赋点（等级给点），三个大天赋殉爆、反震、游击各改一种打法；重置花 60 金币退全部点数；存档 schema 4，旧档已点天赋每阶退 1 点。game/tests/talent_tree.gd 无窗口测试（含 6 次真实 SIGKILL）；天赋树画面只做了无窗口绘制，未截图目视。见下方 C-34 续作记录。 |
| 已交付待审（C-30） | 玩法改正（KES-C-30）：三关改为场上玩法——怪原地不动、打掉就在离集结圈较远处持续刷新，手指圈就是攻击范围；1-1 60 秒击杀 45、1-2 75 秒击杀 50、1-3 90 秒打死首领即胜，超时或全队倒下为负；每局结算先发金币（打满的失败也有 10 保底，胜利更多），结算页写“本局获得”并立即存档。旧波次表移到 game/tests/fixtures/wave_stages.json 只供机制测试。见下方 C-30 续作记录。 |
| 已交付待审（C-31） | 1-3 首领技能、阶段与死亡演出（KES-C-31），续作记录与决定见 docs/plans/C-31.md。 |
| 已交付待审（C-32） | 局内升级（KES-C-32）：打怪攒经验、每升一级暂停三选一（面板拦截触摸），21 个强化各 4 级、1～3 级叠层、第 4 级进化，取代里程碑二选一；同一脚本手指只换选卡，1-2 用时 27.8～39.9 秒、1-1 剩余生命 265～340、1-3 剩余生命 210～294；满屏全进化在 Xvfb 虚拟屏幕 + llvmpipe 软件渲染下平均每帧 32.7 ms、最慢 75 ms、无停顿（非实体屏幕）。记录、数字与决定见 docs/plans/C-32.md。 |
| 已运行（C-38） | ElevenLabs 音效与背景乐：20 个音效 + 1 段 60 秒循环战斗背景乐已真实生成（21 次调用，全部一次通过机检），原件、哈希、账本和授权说明在 art/source/elevenlabs，逐字节装进 game/assets/audio；游戏优先放原件、缺失时退回合成音；按钮点击、选卡、抽卡、结算金币、首领事件、背景乐已接线，暂停面板“音效”开关统一管理。账本记 1.366 美元（背景乐按预留上限记）。带声音的录屏在 Xvfb 虚拟屏幕录制；**声音未经人试听**。 |
| 已交付待审（C-36） | 老派像素美术（32×32 样品与全量出图，PixelLab）：状态、续作记录与决定见 docs/plans/C-36.md。 |
| 已交付待审（C-37） | 像素美术接入与满场特效：状态、续作记录与决定见 docs/plans/C-37.md。 |
| 已交付待审（C-39） | 五关（新增 1-4 击杀关、1-5 首领关）与难度、成长金币调优：记录、脚本对局数据与决定见 docs/plans/C-39.md。 |
| 已交付待审（C-40） | 0.2.0 安卓调试包（本轮不出桌面包）与终版录屏：记录、包与录屏数字、决定见 docs/plans/C-40.md，版本说明 docs/release/0.2.0.md。 |
| 已交付待审（C-46） | 英雄、成长、装备设计文档（每人一条血、每人三格装备、成长线与商业化边界，三个方案待所有者定稿，未改游戏）：docs/design/heroes-growth-gear.html，记录见 docs/plans/C-46.md。 |
| 已交付待审（C-52） | 界面收尾：全队倒下先播完倒地动画再出结算，结算页、成长页、工坊文字和图标不出框：记录、决定与截图说明见 docs/plans/C-52.md。 |
| 已交付待审（C-45） | 节奏放慢与 1-1 新手友好（开局英雄、技能、怪都慢 1.5 倍左右，等级等成长再提速；1-1 改 60 秒 30 杀并有拖动引导；最后 10 秒倒计时；失败横幅写原因；首领死亡演出中退出提示与结算一致）：记录、对比数字与决定见 docs/plans/C-45.md。 |
| 已交付待审（C-47） | 英雄槽位逐步解锁（新档只有布鲁诺，首通 1-2、1-4 各开一个位，开位时自动补人并提示去编队；老档按已通关关卡开位，存档 schema 6；1-1、1-2 按单人重调）：记录、对局数字与决定见 docs/plans/C-47.md。 |
| 已交付待审（C-48） | 主页：启动先进主页（队伍、全队装备、等级、金币、招募券，出战／选关／编队／成长和装备／天赋／酒馆／设置），每局结算页“回主页”：记录与决定见 docs/plans/C-48.md。 |
| 已交付待审（C-55） | 像素风格应用图标（PixelLab 三个候选，选红隼加布鲁诺头盔的徽章；桌面图标与安卓启动图标、自适应图标，安卓包里各密度换成最近邻缩放）：选择理由、记录与决定见 docs/plans/C-55.md。 |
| 已交付待审（C-49） | 音乐重做：普通关、首领战、主页三首 ElevenLabs 循环音乐（共 0.41 美元），首领上场换曲、菜单放主题曲；记录、循环数据与决定见 docs/plans/C-49.md。**未经人试听**。 |
| 已交付待审（C-50） | 特效打击感与层次（停顿、震动、闪白、像素粒子与冲击环、伤害数字跳动，精简特效去掉旧几何装饰）：记录、前后对比与帧耗时、决定见 docs/plans/C-50.md。 |
| 已交付待审（C-51） | 首领站位下移与走位：1-3、1-5 首领开局站到场地中间，上方留出整支队伍能站下的空间，之后按固定路线在 3～4 个点之间慢慢走（先画路线和落点提示，走路时不出招、不追人），技能预警不变：记录、对局数字与决定见 docs/plans/C-51.md。 |
| 已交付待审（C-53） | 0.3.0 安卓调试包（versionCode 3，本轮不出桌面包）、录屏与版本说明：记录、包与录屏数字、决定见 docs/plans/C-53.md，版本说明 docs/release/0.3.0.md。 |
| 已交付待审（C-57） | 安卓包文字截断：导出包补上中文断行数据，升级卡片与编队页说明重新排版，最长几条描述在安卓模拟器上截图核对完整，加了放不下就失败的自动检查：原因、记录与决定见 docs/plans/C-57.md。 |
| 已交付待审（C-58） | 0.3.1 安卓调试包（versionCode 4，只修 KES-C-57 的中文截断，本轮不出桌面包、不录屏）与版本说明：记录、包的数字与决定见 docs/plans/C-58.md，版本说明 docs/release/0.3.1.md。 |
| 已交付待审（C-59） | 每个英雄各一条血（布鲁诺 160、阿斯特拉 115、佩妮 100、尼克 95，头顶与头像各显示自己的血）：被红圈罩住的人各自掉血，倒下的原地躺下，集结点停在旁边 2 秒扶起（带 30%，每人每局 1 次），全倒才输；星章“生命”改为“无人倒下”；首领、天赋、局内强化里的生命类数值按设计文档第 7 节重调：记录、前后对比与决定见 docs/plans/C-59.md。 |
| 已交付待审（C-60） | 每个英雄各自三格装备（武器、护甲、徽记），效果只管穿戴的人，换下场仍留在身上；英雄页换装与一键换装，主页显示每人的装备；掉率、合成手续费重调，徽记通关后可锻造；存档 schema 7（原来整队那套迁给主将，旧文件另存，中途被杀不丢档）：记录、对局数字与决定见 docs/plans/C-60.md。 |
| 已交付待审（C-61） | 星级接进战斗、远征团等级加生命（每星伤害、生命各 +3%，五星各 +12%，只加在该英雄身上；远征团每级每个英雄生命 +3%；编队页英雄卡与结算页显示星级加成）：记录、对局数字与决定见 docs/plans/C-61.md。 |
| 已交付待审（C-77） | 天赋树重做为方案甲·三翼星盘（25 格网状树、数值格多阶、连接格跨翼、每翼大天赋二选一，机制格和大天赋在战斗中生效；旧档天赋点全额返还并送一次免费重置，存档 schema 8）：记录、对局数字、截图说明与决定见 docs/plans/C-77.md。 |
| 已交付待审（C-62） | 英雄页显示星级加成（页签星级、“n★ · 星级加成 伤害+x% · 生命+y%”一行，与编队页、结算页同一来源），装备卡空闲件数按品质分开（“空闲 白2 蓝1”，按品质着色），生命等数值拆成两行：记录、截图说明与决定见 docs/plans/C-62.md。 |
| 已交付待审（C-71） | 怪物图鉴：据点底部“图鉴”页签进图鉴页（KES-C-79 的 L1 页），遇到过的四种小怪和食人魔首领显示像素形象、名字、小怪／首领、出没关卡、描述和应对，没遇到的显示剪影和“？？？”；每局结算把上过场的敌人记进存档（schema 10，排在 KES-C-77 的 schema 8、KES-C-80 的 schema 9 之后；图鉴页签按 KES-C-80 在 1-3 首通后开放），旧存档按已通关的关卡补齐：记录与决定见 docs/plans/C-71.md。 |
| 已交付待审（C-68） | 局内升级放慢：开局 20 秒内不升级（这段经验最多攒 1 级，第 20 秒弹第一次三选一）；改前改后对照表、记录与决定见 docs/plans/C-68.md。 |
| 已交付待审（C-79） | 界面框架（KES-C-72 方案 A 第 1 张）：主页改为“据点”，底部固定五个页签（英雄、天赋、据点、酒馆、图鉴），功能页统一页头、返回只回上一层，“成长和装备”拆进英雄页、天赋页和等级弹层，按钮／边框／状态条／提醒四组配色，图标一概念一个（20 个新画的程序化占位图标）：记录、截图命令与决定见 docs/plans/C-79.md。画面未目视（本机无图形会话），截图由 Linux 虚拟屏幕验证项补。 |
| 已交付待审（C-80） | 功能按关开放与首次引导（KES-C-72 方案 A 第 2 张）：新档只有据点、出战、选关，1-1 英雄 → 1-2 编队和星章 → 1-3 天赋和图鉴 → 1-4 酒馆和星级 → 1-5 工坊，没开放的页签置灰写关卡号；开放时结算写“新功能”、回据点弹一次可跳过的引导；星章开放前不评星、不发星章券，酒馆开放前招募券照攒不显示；旧档按已通关的关卡补齐、不弹旧引导（存档 schema 9）：记录、截图命令与决定见 docs/plans/C-80.md。画面未目视（本机无图形会话），截图由 Linux 虚拟屏幕验证项补。 |
| 已交付待审（C-69） | 音效重做：普通打击、暴击、受击、倒下、失败、胜利、破盾换成 8-bit 合成层叠 ElevenLabs 打击层的新音，闪电、火焰、陨星、冰冻、新星、掷盾、抛弹、盾护、扶起接上音效；全部音效统一响度、单个峰值 ≤ −3 dBFS，Sfx 与 Master 总线硬限幅（上限 −1.0 dBFS），四场脚本对局叠加峰值 −2.2～−3.1 dBFS；ElevenLabs 花 0.014 美元（Q-92 上限 3 美元）。**未经人试听**。记录、对照与决定见 docs/plans/C-69.md。 |
| 已交付待审（C-66） | 取消战斗时限（五关不再超时判负，站着不动由玩家退出），顶部改为正计时、过了用时星秒数变灰，1-3、1-5 首领从 30 秒起每 10 秒出招间歇缩短 8%、最低 0.5／0.45 倍并飘“加快”：记录、数值、前后对比与决定见 docs/plans/C-66.md。 |
| 已交付待审（C-64） | 操控改为全屏浮动轮盘（战区任意处按住出轮盘，方向与幅度控制大圈，松手即停；暂停面板与设置可切回手指跟随；电脑上方向键或 WASD；自动对局改用轮盘从 1-1 打到 1-5）：记录、对局数字与决定见 docs/plans/C-64.md。 |
| 已交付待审（C-67） | 首领关随机刷新的岩石：1-3、1-5 首领朝队伍一侧先出金色提示再立起巨石，首领放全屏弹幕或铆钉试炼超时时，躲在岩石背后（预警里挖出淡绿色区域）的英雄不受伤，原来的弹幕安全圈由岩石取代；不升级、不穿装备的布鲁诺 + 佩妮靠走位 24/24 通过 1-3（脚本手指）：记录、对局数字与决定见 docs/plans/C-67.md。**画面未目视**。 |
| 已交付待审（C-70） | 像素风转场：主页或菜单进战斗、结算或暂停开下一局、战斗进结算、回主页各一种像素方块图案（菱形、落雨、抖动、阶梯），每次约 0.4～0.45 秒，遮住的 0.2 秒内不响应点按、战斗计时停住；特效精简时减半（可配为关闭），时长在 game/data/transitions.json：记录、截图说明与决定见 docs/plans/C-70.md。 |
| 已交付待审（C-65） | 战斗反馈：敌方预警去掉满铺斜纹，改为浅红底加从中心长到边缘的倒计时填充和亮色前沿，前沿碰到红边后下一帧就是伤害；被打中的英雄闪白、泛红并抖动，头像套红边；受伤音几人同时受击只响一声：记录、截图命令与决定见 docs/plans/C-65.md（本机未截图）。 |
| 已交付待审（C-81） | 引擎测试按目录自动发现：game/tests 下新增测试只加文件，不再改 tools/check.py 和远程检查配置，本地与远程跑同一份清单（41 个，旧清单一个不少）；做法、排除规则与合并模拟见 docs/plans/C-81.md。 |
| 已交付待审（C-83） | 引擎测试超时修复：远程检查里超时的是 c68_levelup（超过 90 秒），按对照组拆成 c68_levelup（规则与 1-1～1-4、1-5 普通走位）、c68_boss（1-5 走位）、c68_grown（1-5 成长档走位），内容与对局数字不变；c67_cover 核实约 45 秒，不改；引擎测试逐个打印用时，失败或超时的也写出，超过上限 80% 的在最后列出：记录与决定见 docs/plans/C-83.md。 |
| 已交付待审（C-76） | 生成工具改按账户控制花费：PixelLab 以账户余额、ElevenLabs 以套餐剩余额度（给共用账号留 10,000）为上限，不再登记每张卡的所有者上限；真实调用必须带 `--card` 记账、按卡汇总，不够时停下输出“额度不足”（服务、剩余、本次所需），不充值；旧轮次记录保留。本卡无真实调用：记录与决定见 docs/plans/C-76.md。 |
| 已交付待审（C-82） | 检查脚本 k03b_autoplay 的首领试炼断言不再随机失败：脚本对局 1-3 的掩体石按固定种子摆放，每局结果相同；试炼按战斗事件逐次核对，首领倒下时还没结束的最后一次不计。记录、复跑与改坏验证见 docs/plans/C-82.md。 |
| 已交付待审（C-85） | 检查脚本 tour_record 的首领关岩石按固定种子摆放，连跑 20 次输出相同、都通过录屏日志核对；其它同类测试清单见 docs/plans/C-85.md。 |
| 已交付待审（C-87） | 0.3.2 安卓调试包（versionCode 5，本轮不出桌面包）、1-1～1-3 录屏与版本说明：记录、包与录屏数字、决定见 docs/plans/C-87.md，版本说明 docs/release/0.3.2.md。 |
| 已交付待审（C-91） | 0.3.3 安卓调试包（versionCode 6，本轮不出桌面包）、录屏与版本说明：记录、包与录屏数字、决定见 docs/plans/C-91.md，版本说明 docs/release/0.3.3.md。 |
| 已交付待审（C-89） | 战斗画面去掉底部角色栏：三个英雄的头像、血量、试用、倒下／可扶起和锁并到顶栏最下一行；战场一直到屏幕底部，原底栏位置按住也出轮盘；集结点能走到左右上下边，英雄不出屏、不进顶栏；跟随实验场不变。记录、默认数值、对局数字与截图命令见 docs/plans/C-89.md（本机没有图形会话，截图未截）。 |
| 已交付待审（C-74） | 关卡改为两章：选关上方“第一章 松林要塞”“第二章 下一轮开放”两个页签，第二章点了不能进入；章节与关卡顺序写在 battle.json chapters，加一章只加数据。局外成长放慢：升级经验递增、金币价目翻倍、各关金币约少三分之一、掉落约减半，参考玩家打完第一章 5 级 → 3 级；旧存档进度不变：记录、每关预期等级对照与决定见 docs/plans/C-74.md。 |
| 已交付待审（C-84） | 引擎测试留余量：c39_balance（远程约 85 秒）按对照组拆成 c39_balance（流程与 1-1～1-4 打法、1-3 成长）、c39_boss（1-5 打法与成长）、c39_builds（强化组合与装备），c67_cover 拆成 c67_cover、c67_hide、c67_open，内容与对局数字不变、上限不放宽；1-5 流程局的岩石种子随对局种子固定：记录与决定见 docs/plans/C-84.md。 |
| 已交付待审（C-90） | 小怪普通攻击：哥布林、盾兵、突袭兵近身物理，弓手远程法术（紫色法球），英雄进入距离就按间隔挨打，不画红圈；爪痕／紫环与红色技能命中分开，两种新音效多只同时命中只响一声；每关数值、改前改后掉血对照与决定见 docs/plans/C-90.md。**画面未目视**（本机无图形会话）。 |
| 已交付待审（C-103） | 局内“集合”按钮：右下角圆按钮（设置可换左下），点了三人 2.5 倍速靠到圈中心停 1 秒再回原位，照常攻击、能拖轮盘，冷却 8 秒，只剩一人置灰，首通 1-2 后出现并聚光引导一次：记录、默认数值与决定见 docs/plans/C-103.md。录屏在 Xvfb 虚拟屏幕（非实体屏幕）。 |
| 已交付待审（C-97） | 通用技能与 buff 系统（方案甲·冷却为主）：game/data 新增 combat.json（属性、伤害类型、结算规则、蓝量方案）、abilities.json（技能表）、buffs.json（buff 表），结算在 game/src/battle/combat.gd；小怪普攻和技能、弓手齐射、1-3／1-5 松林食人魔全部招式（含越战越急、铆钉试炼、倒地）改由技能行和 buff 驱动，同一种子对局逐事件不变；英雄技能、界面、存档未改。记录、换算对照、决定与对局核对见 docs/plans/C-97.md。 |
| 已交付待审（C-101） | 0.4.0（一）：战士／法师／祭祀三职业、12 个技能按技能格自动释放、每职业一棵技能天赋树（规则与数据）、每个英雄各自的等级与经验、旧存档改名保留后清档、第一章重标；主将技、援技、远征团等级、三翼星盘已取消。续作记录、默认数值与对局结果见 docs/plans/C-101.md。 |
| 已交付待审（C-99） | 0.5.0 装备系统（一）逻辑：8 槽位与双手武器、等级基础属性、五种品质与 28 条词条、霜纹秘仪／松林守望两套套装和 3 件橙装（在战斗里生效）、方案甲宝箱（胜利结算时入档、按局去重、首领保底与 40 次重刷保底）、40 格背包与暂存、一键卖出、赌博市场；全部用 gear.json `enabled` 开关接入、默认关闭（关着时三格装备、工坊、锻造与合成照旧；打开后取消锻造／合成／拆解，旧装备与锻材折金币）。界面只有开关打开时的过渡英雄页（KES-C-100 重做）。续作记录、默认数值与测试见 docs/plans/C-99.md。 |
| 已交付待审（C-102） | 0.4.0（二）界面：英雄页“概览 / 技能 / 装备”（十项属性、技能格拖动排序和换上）、技能天赋树大树页（拖动、双指缩放、小地图、常驻详情区、投点 / 改选 / 重置确认、不能点时写原因）、战斗顶栏每人三个技能图标（冷却秒数、缺蓝）和生命 / 蓝量条、伤害数字按类型上色、清档提示“开始新档”。续作记录、默认数值与决定见 docs/plans/C-102.md。截图在 Xvfb 虚拟屏幕（非实体屏幕），真机手感未测。 |
| 已交付待审（C-100） | 0.5.0 装备系统（二）界面（方案甲）：英雄页“装备”纸娃娃（8 槽围着英雄、双手武器占副手格、套装行、六项数字）、装备详情与对比（用不上的词条灰显、点一下写原因、锁定）、独立背包页（40 格、暂存、部位筛选与排序、一键卖出按品质）、赌博市场（刷新、买下揭晓、概率、卖出多选，入口替换“工坊”，打通 1-2 开放）、结算页宝箱未开 / 打开两态；新装备开关默认改为打开（工坊、锻材、首通徽记不再出现），并修掉 V-332 三处。续作记录、默认数值与决定见 docs/plans/C-100.md。截图在 Xvfb 虚拟屏幕（非实体屏幕），真机未看。 |
| 已交付待审（C-104） | 0.4.0 安卓调试包（versionCode 7，改版第一步：三职业与 12 个技能、技能天赋树、英雄各自等级、战斗顶栏、集合按钮、清档；新装备开关关着；本轮不出桌面包）与版本说明：记录、包的数字与决定见 docs/plans/C-104.md，版本说明 docs/release/0.4.0.md。 |
| 已交付待审（C-105） | 0.5.0 安卓调试包（versionCode 8，改版第一步和第二步：技能系统与三职业、清档，新装备系统打开；替代没发布的 0.4.0；本轮不出桌面包）与版本说明：记录、包的数字与决定见 docs/plans/C-105.md，版本说明 docs/release/0.5.0.md。 |
| 已交付待审（C-115） | 0.6.0 安卓调试包（versionCode 9，第一章五关为第四版地下城，不清档；本轮不出桌面包）与版本说明：记录、包的数字与决定见 docs/plans/C-115.md，版本说明 docs/release/0.6.0.md。 |
| 已交付待审（C-109） | 合并检查提速（一）：远程检查的 test 步和 lint 步各跑 tools/check.py 的一半（`--part test` / `--part lint`），每项 Python 测试和引擎测试只跑一次，lint 步照旧以 KESTREL BASELINE PASS 结尾；本地不带参数仍跑全量。记录、前后耗时与决定见 docs/plans/C-109.md。 |
| 已交付待审（C-110） | 合并检查提速（二）：引擎测试按 KESTREL_ENGINE_JOBS 个同时跑（不设时取本机 CPU 数，远程检查和本地 check.py 同一开关；=1 为改前的逐个运行），每个测试用自己的空用户数据目录，c32_perf 等计时测试最后单独跑，失败时点名并列出全部失败测试。记录、前后耗时与决定见 docs/plans/C-110.md。 |
| 实验（C-107，代码已由 C-114 并入） | 随机地下城与怪物警戒追击样品：种子生成房间加通道的大地图、镜头四向跟随、小地图与屏外箭头、怪群警戒追击绕墙并会脱离回家、清图判胜（有／无首领），实验包 dev.kestrel.dungeonlab；结论与数据见 docs/plans/C-107.md |
| 实验（C-111，代码已由 C-114 并入） | 地下城实验第二版：丛林和地下城两套 PixelLab 像素美术（可切换）、比一屏半宽的大房间加 2 格窄通道、房间里随机障碍物、手工固定的首领场地、只看周围的小地图、贴墙和转角能滑过去；实验包 dev.kestrel.dungeonlab 0.5.0-c111；结论与数据见 docs/plans/C-111.md |
| 实验（C-112，代码已由 C-114 并入） | 地下城实验第三版：小怪追击更快、怪群拆小分散、没发现玩家时在出生点附近游走；首领用整个场地（冲锋撞障碍会晕、跳砸、换位后横扫）；丛林树木重画（高树干加树冠，房间上沿一排树）；实验包 dev.kestrel.dungeonlab 0.5.0-c112；结论与数据见 docs/plans/C-112.md |
| 实验（C-113，代码已由 C-114 并入） | 地下城实验第四版：战争迷雾（视野半径可调，走过的地方保持打开但较暗）、小地图缩小到三分之二并显示已探开区域里的怪（红点）、树遮挡平滑淡化不闪烁（另有“显示轮廓”模式）、丛林边界改成层叠的树冠灌木、光影氛围 19 项各自可开关（游戏内“氛围”）；实验包 dev.kestrel.dungeonlab 0.5.0-c113；结论与数据见 docs/plans/C-113.md |
| 已交付待审（C-114） | 0.6.0 地下城转正（一）：第四版地下城实验的代码、数据和素材并入主线（scenes/dungeon.tscn，自动测试打通两关），正式游戏和选关页不变，实验导出脚本删除；记录和留给 C-116 的事项见 docs/plans/C-114.md。 |
| 已交付待审（C-116） | 0.6.0 地下城转正（二）：第一章五关改成第四版地下城（每局随机地图、清图判胜、存档队伍和正常结算，1-3、1-5 在首领场地打食人魔）；取值、脚本对局和改过前提的旧测试见 docs/plans/C-116.md。 |
| 已交付待审（C-117） | 0.6.0 修复：地下城环境音循环终点等于总帧数，回绕时越界读一帧，安卓上闪退；PCM 循环在数据末尾补 32 帧循环开头的副本，背景乐循环终点改为总帧数减 1，并加无窗口检查；根因、复现、音频清单见 docs/plans/C-117.md。 |
| 已交付待审（C-122） | 获得新英雄的演出与编队引导（按 KES-C-121 实验从主线重做）：首通送英雄和酒馆新卡按稀有度三档演出（UR 金门），可点击跳过；重复卡另一种演出写明碎片；新英雄一次性编队引导；存档格式不变，0.6.0 真实存档打开不丢数据；记录、默认值、证据和出包见 docs/plans/C-122.md。 |
| 已交付待审（C-138） | 第二批词条 10 条（刷子第二批 B4，P-A）：词条 28 → 38，暴击伤害、治疗效果、治疗暴击、灼烧伤害、冰冷减速、护盾强度只加数据，对精英和首领伤害、击杀回血、寻宝（全队上限 30%）、拾取金币（全队上限 50%）各一个小钩子；装备详情与比较的短名和百分比格式；原 28 条不变、不改存档。范围、上限、出现率和截图说明见 docs/plans/C-138.md。 |
| 已交付待审（C-141） | 第二批传奇 6 件、祭司套装林泉圣咏、每关偏好掉落（刷子第二批 B5，L-A）：裂地战靴、陨星法杖、寒渊指环、荆棘冠冕、寻宝者之戒、神龛行者各一条规则，林泉圣咏 2 件治疗效果 +15%、4 件治疗暴击溢出转护盾；每关两件偏好传奇出橙时权重 ×3，出橙率不变；现有传奇和套装不变、不改存档。数值、测试和截图脚本见 docs/plans/C-141.md。 |
| 已交付待审（C-132） | 可互动探索物、神龛与局内掉落（刷子方案 A4）：第一章五关地图上有树叶堆、营地垃圾堆、木箱木桶、骨堆和上锁宝箱，圈里没怪时英雄自动打开，掉落在地上发光、走过就捡；神龛给 30 秒加成；结算页“本局拾取”，失败也保留，满包自动卖；存档格式不变；默认值、脚本对局和证据见 docs/plans/C-132.md。 |
| 已交付待审（C-131） | 首批 4 种新小怪：哥布林萨满（给同伴护盾和狂怒）、炸药哥布林（脚下红圈后自爆，也炸到怪）、结网蜘蛛（瞄准线后吐网定身）、骸骨兵（倒下成骨堆 5 秒后站起，范围技能打碎）；进五关怪群和图鉴，存档格式不变；记录、默认值、对局数字和证据见 docs/plans/C-131.md。 |
| 已交付待审（C-130） | A2 精英怪群与首批 6 个词缀（狂暴、坚甲、火径、冰环、召唤、护主）：第一章五关按默认数量出现精英（体型 1.3 倍、金色描边、名牌“词缀的 怪名”），血 ×4、伤害 ×1.3，死后必掉 1 件装备（普通宝箱升一档）和 15 金币，胜负都入账；记录、默认值、脚本对局数字与决定见 docs/plans/C-130.md。画面只在 Xvfb 软件渲染下截图，未上真机。 |
| 已交付待审（C-136） | 英雄身上的加成按时结束（刷子第二批 B0）：战吼、祝福、盾墙、疾驰、守护、愈合之环减伤、不屈的无敌到时摘掉（原来留到局末，不屈原来触发后整局无敌）；强度、技能、天赋数值不变，存档格式不变；第一章五关十局改前改后对照（主线 2938ccf）和默认值见 docs/plans/C-136.md。 |
| 已交付待审（C-135） | 分场景背景音乐与音量分开调（按 KES-C-120 实验第 5 版从主线重做：丛林放候选一、不放环境音，地下城曲和环境音、首领曲、据点曲照实验；设置里音乐、音效两条音量，重启保留）：记录、默认音量与决定见 docs/plans/C-135.md。**未经人试听**。 |
| 已交付待审（C-129） | 刷子方案 A1：第一章五关不再弹局内三选一、不显示局内经验条（upgrades.json main_line 开关，卡和代码保留）；击杀给英雄经验，升级顶部飘字不暂停，天赋点回据点投；胜利结算经验总量与 0.6.0 相同；1-2 脚本胜率降到 1/10，留给 A5（KES-C-133）重调；记录、默认值和对局见 docs/plans/C-129.md。 |
| 已交付待审（C-133） | 刷子方案 A5 前期难度重调：第一章五关的红圈伤害、怪群组成和精英分布按“走位”“原地”两种脚本手指十局对照重调（1-1 每个房间两只炸药哥布林、1-2 第一个房间有萨满和盾兵；首领护卫精英另算），英雄、装备、天赋数值不变、不清档；数值、对照表和决定见 docs/plans/C-133.md。 |
| 已交付待审（C-137） | 刷子第二批 B1（方案 G-A）：装备分（按职业把属性折成输出、生存、治疗的提高，套装和传奇算进去），英雄页槽位、英雄头像、背包和槽位列表、结算页对更好的装备标绿色上三角，详情写「综合 +x%」；一键换装改用装备分（不再给战士换魔杖），新增全队换装；换算表在 gear.json score，存档格式不变；默认值、决定和证据见 docs/plans/C-137.md。 |
| 已交付待审（C-140） | 刷子第二批 B3（方案 R-A）：精英死时就掷出它的装备（同一存档同一局和原来结算时掷的一样），掉在地上发光、走过就捡，没捡到也照旧入账；局内捡到对上阵英雄更好的装备，飘字后面跟绿色「▲英雄名」，不暂停、不改本局属性；结算页「本局拾取」下面「▲ n 件比身上好 · 全部换上」，只用本局得到的装备做一次全队换装并马上存档；存档格式不变；默认值、决定和录屏截图命令见 docs/plans/C-140.md。 |
| 已交付待审（C-139） | 刷子第二批 B2（方案 F-A）：一键卖出多一行「保留更好的 n 件」（默认勾上，对任何英雄更好的白蓝黄装不卖，取消勾选按旧规则）；设置加「结算自动卖」关／白装／白蓝装（默认关，存在 settings.cfg，不进存档），结算时本局新来的、对谁都不更好的对应品质换成金币，本局拾取灰格斜线并单写一行；满包卖出规则不变；存档格式不变。默认值、决定和证据见 docs/plans/C-139.md。 |
| 已交付待审（C-142） | 刷子第二批 B6（方案 N-A）第一章噩梦：普通 1-5 首通后选关页出现「普通 / 噩梦」切换，噩梦五关（pine_0x_nm，由普通关加噩梦块生成，只改数值）按顺序解锁、各自记星和首通；怪更硬、精英更多（新怪也能当精英），掉落等级 11～15、噩梦宝箱品质、金币和首通经验 ×1.5；存档格式不变。记录、最终数值、走位脚本对局表和决定见 docs/plans/C-142.md。 |
| 已交付待审（C-144） | 0.7.0 安卓调试包（versionCode 10，对照 0.6.0：新英雄演出、刷子第一批和第二批、分场景配乐；不清档；本轮不出桌面包）与版本说明：记录、包的数字与决定见 docs/plans/C-144.md，版本说明 docs/release/0.7.0.md。 |
| 待开发 | AI 视觉复核。局内断点续玩（07 第 3 条）、营地、正式招募（M3 常驻／活动池）、正式音效与音乐、支付均未接入运行时。正式美术、动画、渲染插值未做。 |
| 未验证 | macOS arm64 上基线检查曾因系统字体 PingFang 读取失败而不通过（见 K00c），K03c 已修复，mac-mini 上 check.py 通过；macOS 上中文实际画面未目视。实体屏幕显示、Android / iOS 包、真机手感、低端机性能、资产成本、AI 供应商与立绘插件、真实样品画质、留存与收入。 |

续作记录格式：日期 / 任务 ID / 改动 / 已跑命令与结果 / 仍待验证 / 下一步。禁止把设计目标当作已完成项。

## 续作记录

- 2026-12-21 / C-33 / 装备合成（五品质、工坊三合一、掉落可重复、存档 schema 5）：记录与决定见 docs/plans/C-33.md。

### 2026-12-21 / C-34 / 天赋树：三条分支 18 个节点（KES-C-34）

- **启动**：`godot --path game` 进 1-1，打完后结算页“成长”→ 三张枝卡（或右下“天赋树 · n 点”）→ 天赋树。无窗口测试：`"$GODOT_BIN" --headless --path game --script res://tests/talent_tree.gd`。
- **改动**：
  - game/data/progression.json（schema 3）：talents 扩到 18 格（id、名称、说明），新增 talent_tree（branches 三枝各 6 格、costs 1/1/1/2/2/3、points_start 1、points_per_level 1、migrate_points_per_rank 1、reset_coins 60），talent_fx 改为每格一次的效果并新增 anchor_add、start_shield、taken_mult、乘法 interval_mult / lead_cd_mult 与三个大天赋 kill_blast、thorns、moving；删去 cost_per_rank。原九个天赋数值按“一格顶原来两阶”。
  - game/src/meta/progression.gd：talent_table 带枝、格序、点数、前一格；新增 branches、lit、points_total / spent / free、talent_block、unlock（扣天赋点，不扣金币）；reset_talents 改为扣 60 金币、熄灭全部格、退回全部点数；rank_up、talent_cost、max_rank 删除；battle_mods 接上新效果。
  - game/src/meta/profile.gd：schema 4（talents 为已点亮格 {id: 1}、talent_refund），3 → 4 迁移把旧天赋每阶退 1 点、旧表留 talents_v3，金币不退；schema 1/2 的天赋表按旧规则判断。
  - game/src/battle/battle_sim.gd：开局护盾、受伤系数、殉爆（倒下下一拍原地爆炸，可连锁）、反震（受击 3 倍反弹给出手者）、游击（集结点本拍移动时普攻间隔 ×0.7，停住 ×1.2）。
  - 界面：battle_flow.gd 新增“tree”层（open_tree、tree_tap、tree_reset、tree_model），成长面板天赋区换成三张枝卡、右下按钮换成“天赋树 · n 点”；battle_view.gd 画天赋树（三列六行、连线、已点亮 / 可点 / 点数不够 / 被挡住四种样子、大天赋双边框）、游击加速时集结圈外的金圈；battle_fx.gd 反震火花与“反震”字。ui.json 加 grow_branches、grow_tree、tree_* 布局与文字，去掉 grow_talents、grow_reset 与旧天赋文字。
  - 测试：新增 game/tests/talent_tree.gd 与 talent_writer.gd（真实 SIGKILL 子进程）；k06b_growth.gd 去掉旧天赋用例，账目核对、锻造、20 次连打改用天赋树；tools/verify.py 新增 test_talent_tree 与天赋树布局检查；tools/check.py 与 .github/workflows/cardigan-check.yml 的 test 步加上 talent_tree。
  - 文档：docs/03 天赋表换成天赋树并写实现说明，docs/07 记 schema 4，DECISIONS 记 10 条 C-34。
- **已跑命令与结果**（mac-mini，macOS arm64，`GODOT_BIN=/opt/godot-4.8/Godot.app/Contents/MacOS/Godot`，4.8.stable）：
  - `"$GODOT_BIN" --headless --path game --script res://tests/talent_tree.gd`：TALENT_TREE failures=0。首轮 4 项失败并已修：一处测试把等级写错；“游击”起初按集结点离手指的距离判断，慢拖时集结点贴着手指算成“停住”，绕圈脚本反而攻击更少，改为按集结点本拍移动距离判断后通过。TALENT_KILL：6 次 SIGKILL，各子目录都打开成“未提交 / 初始 / 已点亮 / 已重置”之一，杀在提交中途留下 .tmp 的 2 次也一样。
  - 脚本 1-1（合入 KES-C-30 新玩法后重跑；等级 20、各点满一枝 10 点；“走位”用 tests/lib/scripted_finger.gd 躲红圈、走向最近的怪，“停驻”每 2 秒只走 0.5 秒其余松手）：走位无天赋 27.10 秒胜 270/300；进攻（殉爆）20.83 秒胜 293/300，44 次爆炸、爆炸伤害 645；守备（反震）26.52 秒胜 368/375，反震伤害 211；技艺 24.75 秒胜。只点游击时普攻频率走位 ×1.12、停驻 ×1.00。停驻无天赋 48.40 秒胜，进攻 28.48 秒胜（爆炸伤害 1058）。脚本手指不代表真人，难度留给 KES-C-39。
  - `"$GODOT_BIN" --headless --path game --script res://tests/k06b_growth.gd`：K06B_GROWTH failures=0（20 次连打途中点亮技艺枝，账目逐次对齐）。
  - `python3 tools/verify.py`：19 项 OK。`python3 tools/check.py`：退出码 0，KESTREL BASELINE PASS（含 k06a_save、tour_record 与三平台导出包探针）。
- **合入基线 36f83833（KES-C-35 正式酒馆）**：冲突在 STATUS.md、profile.gd（文件头说明、SCHEMA 常量）、battle_flow.gd（文件头说明）、tools/check.py（测试列表），两边都保留；schema 升为 4，C-35 的招募券与 tavern 小节随 3 → 4 迁移原样带过（talent_tree.gd 新增用例）。talent_tree.gd 的测试目录改为按进程号分开，同机并发运行不互相覆盖。合入后 `python3 tools/check.py` 退出码 0，KESTREL BASELINE PASS（含 K07B_RECRUIT、TALENT_TREE、K06B_GROWTH）。
- **合入基线 77c8d6b8（KES-C-38 ElevenLabs 音效）**：只有 STATUS.md、DECISIONS.md 两边各自追加的行冲突，两边都保留；代码无冲突。
- **合入基线 d4923c88（KES-C-30 玩法改正、KES-C-42 开源许可）**：冲突在检查工作流、check.py、verify.py（测试列表与关卡断言，两边保留）、progression.json（保留天赋树，加上 C-30 的 defeat_gold）、STATUS.md、DECISIONS.md。C-30 把波次改成击杀里程碑，救援、赏金按里程碑结算，代码无需改。新玩法下怪按网格刷新（同排间距 120），殉爆半径 80 一个邻居都炸不到（44 次爆炸、伤害 0），改为 150（DECISIONS 记一条）；talent_tree.gd 的打法脚本改用走位手指，测试用的空场关掉自动刷新。合入后 `python3 tools/check.py` 退出码 0。
- **仍待验证**：天赋树与成长面板的画面只做了无窗口绘制（不报错），本机没有图形会话，未截图目视；手感、数值平衡、大天赋在 KES-C-30 新玩法下的表现待 KES-C-39 调；KES-C-33（装备合成）也会动存档版本与精炼天赋，合并时需对齐。
- **下一步**：KES-C-30 合入后，在新玩法下复跑 talent_tree 的打法脚本；KES-C-39 按成长节奏调格价、点数与大天赋数值。

### 2026-12-21 / C-30 / 玩法改正：怪不动、持续刷新、手指圈即攻击范围、战后发金币（KES-C-30）

- **改动**：battle_sim.gd 新增 field 模式（关卡带 field 与 goal 即启用）：敌人永不移动，突袭兵原地沿红线突刺，近战怪只打贴身英雄，弓手与首领原地放红色预警；开局 initial 只、之后每 respawn_sec 补 1 只直到 cap，出生点为 36 个网格点中离集结点 ≥230、离英雄 ≥100、离其他怪 ≥70 的下一个空位；胜负为击杀数（1-1 45、1-2 50）或打死首领（1-3，本关 2400 生命），限时 60／75／90 秒；“波”改为击杀里程碑（发波奖、掉落、救援回血、第 2 个后二选一），没有“下一波”。金币：击杀 2、里程碑 15、胜利 50，超时或全队倒下另发 10（主动退出不发）；结算页“本局获得 金币 +n（共 m）”，结算即存档。用时星按关卡 star_time（45／60／70 秒）。顶栏写“击杀 n/45”或“首领 xx%”。battle.json 三关改写，旧波次表移到 game/tests/fixtures/wave_stages.json（tests/lib/wave_content.gd 换入），机制测试与 k04 回放仍在旧波次上跑、数字不变；实打流程测试（k03b_autoplay、k03b_ui 顶栏、k03d_av、k04_team 画面、k05_runs、tour_record）改到新关卡；新增 game/tests/c30_field.gd。docs/01、02、03 与 DECISIONS 同步。数值取值见 DECISIONS C-30。
- **已跑命令与结果**（cardigan-ci，Godot 4.8 stable）：`python3 tools/verify.py` 18 项通过；`python3 tools/test_record_tour.py` 通过；全部 Godot 测试逐个无窗口运行，failures=0（含新 c30_field）。c30_field 脚本对局（脚本手指不代表真人）：站着不动 1-1 超时负（0 杀，金币 10）、1-2 被弓手打空负（54.7 秒，金币 10）、1-3 超时负（金币 10）；走位 1-1 28.4 秒胜（300/300，185 金币）、1-2 40.4 秒胜（297/300，195 金币）、1-3 37.7 秒胜（210/300，首领死）；每帧核对敌人位置不变、场上非首领怪始终 ≥1、新刷的怪不在集结圈清空半径内、英雄目标都在圈内（R+16）；同输入同结果；金币入账后新开流程（模拟重启）仍在，失败的 10 金币也入账。k03b_autoplay 用合成触摸实打：1-1 30.1 秒胜 185 金币、站着不动超时 10 金币、1-2 41.4 秒胜 195 金币、站着不动被弓手打败、1-3 27.6 秒胜（铆钉试炼击破 1 次）。k05_runs：站着不动 0/4、两种走位各 12/12 通关。
- **录屏**：`python3 tools/record_tour.py --machine cardigan-ci` 在 cardigan-ci 的 Xvfb 虚拟屏幕（llvmpipe 软件渲染，非实体屏幕）录出无声 mp4，720×1280，片头与底条标“非实体屏幕”，字幕写明“怪原地不动、打掉就刷新，手指圈即攻击范围”和每关结算金币；上传到 KES-C-30。
- **仍待验证**：实体屏幕与真机手感、真人难度（脚本手指偏强，1-3 首领偏弱）；数值只求“最薄可玩”，留给 KES-C-31（首领机制）、KES-C-39（难度调优）。
- **合入基线**：合入 main 36f8383（含 KES-C-35 正式酒馆），解冲突：battle_flow.gd 结算模型同时保留 end_gold 与 tickets；tools/check.py 同时跑 k07b_recruit 与 c30_field，.github/workflows/cardigan-check.yml 补上 c30_field；STATUS 两条续作记录都保留。k07b_recruit 的速胜捷径改为 40 秒（1-1 用时星现为 45 秒），其余不变；导出包探针打 1-1 胜利的那一局超过 45 秒，所以包内招募券为 15（无用时星），探针不断言该数。合入后 `python3 tools/check.py` 退出码 0。
- **再合入基线**：合入 main 77c8d6b（含 KES-C-38 ElevenLabs 音效），解冲突：k03d_av.gd 战斗提示音用例同时用旧波次内容与 tones_cfg()；STATUS、DECISIONS 两边都保留。另按审核 V-82 建议把场上关卡二选一标题改为“击杀 30 · 二选一”。合入后 `python3 tools/check.py` 退出码 0。
- **下一步**：KES-C-31 首领技能与阶段、KES-C-32 局内升级（取代里程碑二选一）。
### 2026-12-21 / C-38 / ElevenLabs 音效真实生成、入库与接入（KES-C-38，续）

- **启动**：游戏照常 `godot --path game`。重新装原件：`python3 tools/elevenlabs.py install`；核对：`python3 tools/elevenlabs.py verify`、`report`；带声音录屏：`python3 tools/record_tour.py --audio --out build/tour/kestrel-tour-audio.mp4`（Linux + Xvfb）。
- **前置**：H-15 由张良放好密钥。复用所有者在 sensen-godot 开的 Starter 账号：每月 40,000 额度，本月开工前已用 12,788，不允许超额。读 /v1/user/subscription 得月费 6.59 美元（next_invoice），写入 art/elevenlabs.json 的 plan；本卡另设 max_credits 12,000，给 sensen 留余量。
- **已跑命令与结果**（cardigan-ci，`GODOT_BIN=/opt/godot-4.8/godot`，4.8.stable.official.6b1d9928d）：
  - 先单独 `python3 tools/elevenlabs.py run --cue hit --live --takes 1` 实测：5 额度（character-cost 头），0.55 秒，峰值 −0.03 dBFS，账户计数当时没变（滞后）。据此把音效预留从最少 200 降到 50（每秒 40 不变），音乐预留为每分钟 8,000；没有响应头且计数没动的调用按预留上限记账。
  - `python3 tools/elevenlabs.py run --live`：其余 19 个音效和背景乐全部一次通过（共 21 次生成调用，0 次失败，0 次退回）。音效 5～30 额度一个，合计 294 额度；背景乐 60.03 秒，没有响应头、计数没动，按 8,000 额度记账。账本合计 1.366435 美元（上限 15 美元）。生成后账户计数 13,072（+284，背景乐的扣费还没显示）。
  - `python3 tools/elevenlabs.py install`：21 个原件装进 game/assets/audio/sfx 与 music（keep 导入），写 game/data/audio_clips.json；`verify` ok（21 个原件、哈希、账本、LICENSE.md 一致）。仓库与临时目录里用密钥文件内容做 `grep -rlF`：无命中。
  - `python3 tools/test_elevenlabs.py` 19 项 OK；`python3 tools/test_record_tour.py` OK；`python3 tools/verify.py` OK；k03d_av K03D_AV failures=0、clips=21、silent 为空；`python3 tools/check.py` 退出码 0，KESTREL BASELINE PASS，三个预设 EXPORT_PACK clips=21。
  - `python3 tools/record_tour.py --audio --out build/tour/kestrel-tour-audio.mp4`：退出码 0，98.63 秒，720×1280，H.264 + AAC，14,980,713 字节；三局胜利与 C-28 相同。音轨每 2 秒 RMS：开场 0 秒静音，之后 −16～−34 dB，全程有声，结束时静音。虚拟屏幕、软件渲染，非实体屏幕；录屏上传到 KES-C-38。
- **仍待验证**：声音没有人试听过（Agent 不能听），响度、音色、背景乐循环接缝都要所有者试听；不满意的单个音可用 `run --cue <id> --live` 加 `accept` 重出。升级三选一、强化进化、首领三种技能要等 KES-C-31、C-32 发出同名事件才会响。真机声音未测。
- **审核建议跟进**（V-80、V-81，均通过、无必改项）：生成请求超时不自动重发并按计数差或预留上限记账；调用后查不到账户计数时照样记账并保存音频；每条记录写 http_attempts；报错先脱敏再截断；新增 `adjust` 更正命令。账户计数 13,832（+1,044）后，背景乐用 adjust 从 8,000 改按 750 额度记，账本合计 0.171997 美元。test_elevenlabs.py 23 项 OK。
- **合入基线**：合入 main 36f8383（KES-C-35 正式酒馆），STATUS.md 两段续作记录都保留；正式酒馆抽到 SSR 或 UR 时改放 gacha_rare（sfx.json rare_tiers），k03d_av 加对应测试。
- **下一步**：交审；所有者试听后按反馈重出个别音。

### 2026-12-21 / C-38 / ElevenLabs 音效：不花钱的接入准备（KES-C-38，未真实调用）

- **启动**：`python3 tools/elevenlabs.py plan` 看调用清单与额度估算（不联网）；所有者放好密钥并在 art/elevenlabs.json 填上套餐价格后，在 cardigan-ci 上 `python3 tools/elevenlabs.py run --live` 生成、`python3 tools/elevenlabs.py install` 装进游戏、`python3 tools/elevenlabs.py verify` / `report` 核对。
- **改动**：
  - 新增 art/elevenlabs.json（20 个音效提示词与时长、1 段 60 秒战斗背景乐、模型、输出格式、预算 15 美元、预留额度、验收阈值）与 tools/elevenlabs.py（plan / run / accept / install / verify / report / apicheck）。密钥只从文件读，只进 xi-api-key 请求头；每次尝试写 art/source/elevenlabs/ledger.json；超预算或超套餐额度前停下；首次收件写 LICENSE.md。
  - game/data/sfx.json schema 2 与新文件 game/data/audio_clips.json（目前为空）；src/ui/sfx.gd 优先放原件（MP3、keep 导入、核对哈希），否则退回合成音；按单位对应首领事件；界面音与背景乐接口。battle_view.gd 接上按钮点击、选卡、抽卡、结算金币与背景乐（随暂停面板“音效”开关）。
  - k03d_av.gd 增加原件、回退、首领事件、界面音与背景乐测试（用 game/tests/fixtures/tone.mp3，ffmpeg 生成的 0.37 秒正弦音）；export_pack_probe.gd 核对包内原件哈希与解码；verify.py test_sfx 核对每个提示音都在生成清单里；新增 tools/test_elevenlabs.py（17 项，假传输）；check.py 与工作流 test 步运行它和 `install --check`。docs/05、06、DECISIONS（5 条 C-38）同步。
- **已跑命令与结果**（cardigan-ci，`GODOT_BIN=/opt/godot-4.8/godot`，4.8.stable.official.6b1d9928d）：
  - `python3 tools/elevenlabs.py apicheck` 的检查逻辑对 2026-12-21 下载的公开接口说明（SHA-256 1308427a…）通过：两个端点、output_format、请求字段、模型名、character-cost 响应头、/v1/user/subscription 都在。
  - `python3 tools/elevenlabs.py plan`：21 次调用（最多 42 次），预留 16,000～32,000 额度，套餐价格未知所以美元估算为空。
  - `python3 tools/test_elevenlabs.py` 17 项 OK；`python3 tools/verify.py` 18 项 OK；`"$GODOT_BIN" --headless --path game --script res://tests/k03d_av.gd` K03D_AV failures=0（clips=0，无原件的 15 个提示音列为 silent）；`python3 tools/check.py` 退出码 0，KESTREL BASELINE PASS，三个预设 EXPORT_PACK clips=0。
- **仍待验证**：真实生成、花费、原件入库与授权说明都等 H-15；游戏里还听不到新音效。声音未试听（Agent 无法试听），手感未测。升级三选一、强化进化、首领技能、稀有抽卡的事件要等 KES-C-31、C-32、C-35 发出。
- **下一步**：拿到密钥与套餐价格后真实生成、入库、安装，再交付。

### 2026-12-21 / K07b / 正式酒馆：招募券靠打关获得（KES-C-35）

- **启动**：`godot --path game` 打完 1-1，结算页显示“招募券 +17”（胜利 1、首通 10、三个新星章各 2）；点“选关”，战役图底部“酒馆”进入“常驻招募 · 第 1 期”，单抽 1 券、十连 10 券。开发版战役图左下另有“测试池”（原 K07 测试档）；正式导出包没有。
- **改动**：
  - 新增 game/src/meta/tavern_flow.gd：K07 酒馆流程（主屏、演出、十格、详情编入、招募记录、返回键）移到正式目录，作用于传入的存档，存盘走 commit 回调；game/src/dev/dev_tavern.gd 改为它的子类，只保留独立测试档、试玩、重置与红底标记。game/src/dev/tavern_view.gd 移到 game/src/ui/tavern_view.gd，按流程给的按钮列表画，标记只在有 label 时画。
  - 新增 game/data/recruit.json（正式池：布鲁诺 SR、佩妮和尼克 SSR、阿斯特拉 UR，family standard，券种 blue，界面叫“招募券”；布局与文案，无试玩、重置、标记）。progression.json 加 recruit_tickets {ticket: blue, victory: 1, first_clear: 10, star: 2}。
  - profile.gd：settle() 按 recruit_tickets 发券进 wallet.blue，收据记 tickets；首胜一律标记首通（徽记仍要有奖励）；check() 在有 tavern 小节时用 Tavern.check 校验。schema 仍为 3。
  - battle_flow.gd：战役图“酒馆”始终打开正式酒馆（open_tavern，每次带上当前存档）；_tavern_commit 用同一 SaveStore 提交，成功后刷新阵容与编队；“测试池”（map_dev_tavern）在 dev 脚本存在时出现；试玩只从测试池发起；结果模型加 tickets。battle_view.gd：结算页“招募券 +N”，战役图“测试池”按钮，酒馆画面直接 preload。ui.json 加 map_dev_tavern、dev_tavern、tickets_gain。
  - 测试：新增 game/tests/k07b_recruit.gd（K07B_RECRUIT），接入 tools/check.py 与 .github/workflows/cardigan-check.yml；k07_tavern.gd 改为从“测试池”进入，去掉 dev 脚本时仍有正式酒馆、无测试池；export_pack_probe.gd 核对三份正式酒馆文件在包里，并用包内 battle_flow 打 1-1 胜利 → 选关 → 酒馆 → 十连。tools/verify.py 新增 test_recruit（池与可上场英雄、family 与测试池分开、券种一致、首通至少一次十连、布局 ≥48 dp 不重叠、文案、无真钱字样、正式文件不在 src/dev）。
  - 文档：docs/04、05、07 的 K07b 段，README 酒馆说明，DECISIONS 5 条 K07b。
- **测试内容**（k07b_recruit.gd）：首通三星 17 券、重打 1 券、同 run_id 不重复、失败无新星章 0 券、后补星章补 2 券、无徽记关首通券也只发一次、K06a 式无 data 调用不发券、退出与试玩局不发券、重启后券还在；战役图“酒馆”打开正式酒馆，无标记、试玩、重置；0 券单抽拒绝“招募券不足 1 张，未扣券”；单抽阿斯特拉先入账再演出、试用借用标记清除；十连九张布鲁诺升星／碎片、第十抽 SSR 保底；券不足十连整笔拒绝；重启后券、英雄、保底计数与招募记录相同；连续五次十连第 10/20/30/40 抽 SSR、第 50 抽 UR 保底、计数清零；写入失败不出卡、存档不变；“替换主将”后存档编队变、下一局主将阿斯特拉且无“试用”、能打；抽到阿斯特拉选“稍后”后从结算页“换队”编入主将并出战结算；坏 tavern 小节判坏档；正式与界面文案无真钱字样、无购买布局；战斗场景逐屏绘制正式酒馆。
- **已跑命令与结果**：
  - `python3 tools/verify.py`：19 项 OK（新增 test_recruit）。
  - `$GODOT_BIN --headless --path game --script res://tests/k07b_recruit.gd`：K07B_RECRUIT failures=0（写入失败用例按预期打印 save failed 警告）；`…/k07_tavern.gd`：K07_TAVERN failures=0。
  - `python3 tools/check.py`：退出码 0，KESTREL BASELINE PASS；全部 Godot 测试 failures=0（含 K06A_SAVE、K06B_GROWTH、TOUR_RECORD）；Linux、Android Debug、macOS 三个预设的 .pck 探针 EXPORT_PACK failures=0，包内实打一局后 tickets=17、十连后 7。
- **失败与恢复**：首版结算页券数字符串缺显式类型导致 battle_view 解析失败，补类型；测试里胜利后的结算页是三按钮布局，改用 result_buttons() 取“选关”；单抽 UR 后十连的保底计数应为 (0,10)，测试期望改正。
- **仍待验证**：本机没有 Xvfb，正式酒馆与结算页新行的画面未目视，只验证了无窗口绘制不报错；真机、手感未测；发券数量是否合适待试玩；M3 常驻／活动池、自选 UR 凭证、通用碎片补差额、固定试炼关仍未做。
- **下一步**：KES-C-40 0.2.0 三平台包与终版录屏（录屏可加一段酒馆）。

### 2026-12-21 / C-27 / 0.1.0（代号 finger）三平台自用安装包（KES-C-27）

- **启动**：`python3 tools/export_release.py --check` 列出本机缺什么；齐了以后 `python3 tools/export_release.py` 在 build/release/0.1.0/ 生成 kestrel-0.1.0-linux-x86_64.tar.gz、kestrel-0.1.0-macos-arm64.zip、kestrel-0.1.0-android-debug.apk、manifest.json、SHA256SUMS 与版本说明 0.1.0-finger.md。复核已导出的包：`python3 tools/export_release.py --verify build/release/0.1.0`。
- **改动**：
  - game/project.godot 加 `application/config/version="0.1.0"`；Android 预设 version/name 由 0.1.0-dev 改为 0.1.0（包名、应用名、调试签名不变）；新增 macOS 预设（arm64、bundle id dev.kestrel.finger、short_version / version 0.1.0、内置 ad-hoc 签名、不公证、证书与团队字段全空，包含与排除规则同另两个预设）。
  - 战役图右下角显示“版本 0.1.0”（ui.json map_version，BattleFlow.version_line() 读 project.godot）；verify.py 核对它在屏内且不与关卡节点、金币行、酒馆按钮重叠；k06a_save.gd 核对文字。
  - 新增 tools/export_release.py：`git archive` 取提交里的 game/，依次导出 Linux（发布模板）、macOS（发布模板）、Android（复用 export_android.export_apk，调试签名）；逐包核对版本号、无开发文件、Linux ELF x86_64 与执行权限、macOS Info.plist 版本与 arm64 与 ad-hoc 签名、APK 版本名（aapt2）与 apksigner；桌面包的 .pck 跑 export_pack_probe.gd，Linux 可执行文件无窗口启动 4 帧。export_android.py 拆出 export_apk() 供它复用，并用 aapt2 核对 APK 包名与版本。
  - export_pack_probe.gd 增可选第 7 个参数：包内 project.binary 里的 application/config/version 必须等于它；check.py 对 Linux、Android Debug、macOS 三个预设都导出 .pck 并带版本号探针。
  - 新增 tools/test_export_release.py（11 项，离线）；check.py 与远程检查 test 步都运行它。
  - 版本说明 docs/release/0.1.0-finger.md；README 加一段；DECISIONS 记 5 条 C-27。
- **已跑命令与结果**（cardigan-ci，Linux x86_64，`GODOT_BIN=/opt/godot-4.8/godot`，4.8.stable.official.6b1d9928d，Python 3.12.3）：
  - `python3 tools/export_release.py --check`：退出码 2，只缺 ~/.local/share/godot/export_templates/4.8.stable/ 下 linux_debug.x86_64、linux_release.x86_64、macos.zip（Android 所需齐全）。直接 `--export-release Linux` / `--export-release macOS` 报同样的模板缺失，没有其它配置错误；`--export-pack macOS` 成功。
  - `python3 tools/export_release.py --only android`（临时目录）：退出码 0，APK 57,769,643 字节，versionName 0.1.0，包名 dev.kestrel.debug，apksigner 通过（CN=Android Debug）。
  - 版本号探针变异：传 0.2.0 → `FAIL pack's application/config/version is 0.2.0, got 0.1.0`，failures=1。
  - `python3 tools/test_export_release.py` 11 项 OK；`python3 tools/test_export_android.py` OK；`python3 tools/check.py` 退出码 0，KESTREL BASELINE PASS，三个预设 EXPORT_PACK 均 version=0.1.0 failures=0。
  - H-14（张良）装好 linux_debug.x86_64、linux_release.x86_64、macos.zip 后，`python3 tools/export_release.py`：退出码 0，从提交 f7fe27f（game/ 树 a166903）导出，Godot 4.8.stable.official.6b1d9928d：
    - kestrel-0.1.0-linux-x86_64.tar.gz：33,353,063 字节，SHA-256 f25479cdad509d31bb94829ce24104e44fb86c05718f7ff1634c1ad049cdefc0（Kestrel.x86_64 可执行、x86_64 ELF，Kestrel.pck；探针 failures=0，版本 0.1.0；可执行文件无窗口启动 4 帧无错误）。
    - kestrel-0.1.0-macos-arm64.zip：31,373,349 字节，SHA-256 6a89a1993bd2d041e1f400a03603474a9396c40845dd5ef9381368a1afacd1b3（Kestrel.app，arm64，CFBundleShortVersionString / CFBundleVersion 0.1.0，dev.kestrel.finger，最低 macOS 11.0，_CodeSignature 为 ad-hoc；可执行文件在 zip 里带执行位；探针 failures=0）。
    - kestrel-0.1.0-android-debug.apk：57,769,643 字节，SHA-256 01be95ff400716c2252a318b166c552977fa13b7021749758c744c1bac06d4da（dev.kestrel.debug，versionName 0.1.0，arm64-v8a 与 x86_64，apksigner 通过，CN=Android Debug）。
    - 三个包里都没有 tests/、src/dev/、data/dev_*（脚本逐条核对；`unzip -l` 手工复核 macOS 包 0 条）。
  - Linux 包实跑（**虚拟屏幕**：cardigan-ci 上 Xvfb 720×1280×24，Mesa 软件渲染，无声卡）：解压 tar.gz，运行 Kestrel.x86_64 `--resolution 720x1280`，xdotool 每 1.5 秒点一下第 2 波面板“整队”卡的位置（没面板时点在场地上，队伍原地附近打），其余不操作。1-1 胜利，用时 1:06.3，剩余生命 266/300，击杀 27/27，三星，首通双翼徽记；点“选关”进入战役图，右下角显示“版本 0.1.0”，没有“酒馆”按钮（正式包剔除开发入口）。存档写入 XDG_DATA_HOME 下 godot/app_userdata/Kestrel/save/profile.sav。日志唯一的 ERROR 是 ALSA 打不开声卡（Xvfb 没有音频设备，回退哑驱动）。录屏 134 秒与截图附在 KES-C-27。
- **设备验证（D-61 的审核结果，测的是同一批附件）**：W-79（V-66）在安卓**模拟器** Kestrel_Int（Android 17 / API 37，x86_64，SwiftShader）上 `adb install -r` 成功，启动进 1-1、打完三星胜利、进关卡选择，右下角“版本 0.1.0”，中文正常，无酒馆入口；KES-C-25 留在 Sensen_Int 的旧包已卸载。W-80（V-68）在 mac-mini（Apple M4，macOS 26.5.2）上核对 arm64 与 ad-hoc 签名，导出程序以无头模式（**非实体屏幕**）启动正常，挂包打完 1-1、进战役图、版本 0.1.0。W-82 独立复核（V-62）、W-74 代码审核（V-63）通过。
- **合入基线**：合入 main 5046c50（含 KES-C-28 自动对局录屏），解冲突：.github/workflows/cardigan-check.yml、tools/check.py 同时保留 test_export_release.py 与 test_record_tour.py；README 两段都保留；STATUS 状态表与续作记录两边都保留。合入只改了 game/tests/（三个预设都排除 tests/*），三个包内容不受影响，见交付说明里的核对。
- **仍待验证**：macOS 包没在实体屏幕上亲眼看过，也没走过右键“打开”（mac-mini 的 worker 用户没有图形会话），作为合并后跟进，所有者第一次打开时即是这一步；Linux 包只在虚拟屏幕上跑过；真机（安卓只测了模拟器）、手感、声音、性能未测。
- **下一步**：K09 余下的真机性能与可用性、iOS 工程。
### 2026-12-21 / C-28 / 0.1.0 录屏：虚拟屏幕自动对局 1-1～1-3 加一次换队（KES-C-28）

- **启动（录屏）**：在有 Xvfb 与 ffmpeg 的 Linux 机器（例如 cardigan-ci）上，仓库根目录运行
  - `python3 tools/record_tour.py --check`：列出缺的东西（xvfb-run、ffmpeg、ffprobe、GODOT_BIN、非 Linux）。
  - `GODOT_BIN=/opt/godot-4.8/godot python3 tools/record_tour.py`（cardigan-ci 的 worker 环境已设 GODOT_BIN 时可省略）：输出 build/tour/kestrel-tour.mp4（720×1280、30 帧／秒、无音轨），最后打印 JSON 报告：时长、分辨率、编码、字节数、SHA-256、提交号（工作区有改动时带 +dirty）、机器名、GL 适配器、Godot 版本、三局结果。`--out <路径>` 换输出位置，`--fps 30|60|20` 换帧率。
  - 只看流程不录：`"$GODOT_BIN" --headless --path game --script res://tests/tour_record.gd`。
- **改动**：
  - 新增 game/tests/tour_record.gd：加载主场景（内存存档，不碰玩家存档），只用合成触摸按原速逐帧操作：片头 4 秒 → 1-1 打到结算（第 2 波面板点“重整”、可用时点“下一波”）→“下一关”→ 1-2 开局点暂停、“退出”、确认，到 1-2 结算页 →“换队”→ 点左援位、点阿斯特拉（换下佩妮）→“出战”用新编队打 1-2 →“下一关”打 1-3 → 结算页停 4 秒后退出。片头写“非实体屏幕”、虚拟屏幕、GL 适配器名、提交号、录制机器；全程底部 36 像素条写“非实体屏幕”和当前步骤；点按处画渐隐圆环，拖动的手指画白点。任何一步不符（没打赢、换队没生效、流程走偏）都记失败，退出码 1。
  - 新增 tools/record_tour.py：预检 → 把 game/ 复制到临时目录（不带 .godot），副本 project.godot 的窗口覆盖改成 720×1280 → `xvfb-run -a -s "-screen 0 1080x1920x24" "$GODOT_BIN" --path <临时>/game --resolution 720x1280 --fixed-fps 30 --write-movie <临时>/tour.avi --script res://tests/tour_record.gd -- --fps 30 --commit <sha> --machine <host> --screen "Xvfb 虚拟屏幕 720×1280"` → 核对日志（failures=0、三关依次胜利、有换队）→ ffprobe 核对原始 AVI 是 720×1280 → `ffmpeg -an` 转 H.264（无 libx264 时 MPEG-4 Part 2）→ ffprobe 核对只有一路 720×1280 视频、没有音轨、时长 60～150 秒。只写本地文件，不上传、不发布。
  - k03b_autoplay.gd 的屏幕操作策略移到 game/tests/lib/screen_policy.gd 供两者共用，行为不变（k03b_autoplay 三关六局数值与改前逐项相同）。
  - 新增 tools/test_record_tour.py（10 项：预检、帧率、Godot 命令行、项目分辨率、副本窗口覆盖改写与仓库 project.godot 不变、日志核对的正反例、ffprobe 核对的正反例、编码器选择、真实 ffmpeg 把带声音的合成片段转成无声 mp4）；tools/check.py 运行它，并无窗口跑 tour_record.gd、把输出交给 record_tour.parse_log 核对；工作流 test 步同样加上这两项。
  - DECISIONS 记 4 条 C-28（流程、Movie Maker、帧率与标记、从副本录制）。玩法与数值未改。
- **已跑命令与结果**（mac-mini，macOS 26.5 arm64，`GODOT_BIN=/opt/godot-4.8/Godot.app/Contents/MacOS/Godot`，4.8.stable.official.6b1d9928d）：
  - `"$GODOT_BIN" --headless --path game --script res://tests/tour_record.gd`：TOUR_RECORD failures=0，约 21 秒；1-1 胜利 19.70 秒 284/300（编队布鲁诺、佩妮、尼克），1-2 胜利 23.57 秒 300/300、1-3 胜利 27.48 秒 300/300（编队布鲁诺、阿斯特拉、尼克）；共 2959 帧，按 30 帧／秒约 98.6 秒。
  - `python3 tools/test_record_tour.py`：8 项 OK（含本机 ffmpeg 真实转码）。
  - `python3 tools/check.py`：退出码 0，KESTREL BASELINE PASS；TOUR_RECORD failures=0、TOUR_LOG recorder check OK runs=3；K03B_AUTOPLAY 数值与改前相同（1-1 19.70 秒 284/300、66.27 秒 266/300，1-2 22.72 秒、38.78 秒失败，1-3 24.83 秒三星、36.28 秒失败）。
  - `python3 tools/record_tour.py --check`：退出码 1，缺 xvfb-run，且平台是 Darwin。
  - 带窗口启动 Godot（`"$GODOT_BIN" --path game --quit-after 10`）：本机会话没有图形界面，20 秒无输出后被结束，所以本机录不了。
- **已跑命令与结果**（cardigan-ci，Ubuntu 24.04 x86_64，`GODOT_BIN=/opt/godot-4.8/godot`，4.8.stable.official.6b1d9928d，Mesa 25.2.8 llvmpipe）：
  - 合入 agent/C-28/W-76 的 96fa4d7（快进，无冲突）。`python3 tools/record_tour.py --check`：ok，无缺项。
  - 首次 `python3 tools/record_tour.py` **失败**：Godot 打完三关（failures=0），但 Movie Maker 按 project.godot 的窗口覆盖录成 405×720，`--resolution 720x1280` 只改窗口不改录制尺寸；转码时 libx264 报“width not divisible by 2 (405x720)”退出。**恢复**：改为从临时副本录制、副本窗口覆盖设为 720×1280，并在转码前核对原始帧尺寸（提交 b42f696）；仓库 project.godot 不变，玩法与数值不变。
  - 再跑 `python3 tools/record_tour.py`：退出码 0，约 55 秒；Movie Maker 720×1280 @ 30 帧，2959 帧，渲染速度为实时的 217%；输出 build/tour/kestrel-tour.mp4：H.264、720×1280、30 帧／秒、98.63 秒、无音轨、13,347,660 字节，SHA-256 4a40b1e047333ee9a023c8c0e7bfd7ed9e77cbfd915e5fc7a705d08fc38ee06d，画面里的提交号 b42f696b027e；三局：1-1 胜利 19.70 秒 284/300，1-2 胜利 23.57 秒 300/300，1-3 胜利 27.48 秒 300/300（后两局编队布鲁诺、阿斯特拉、尼克），与 mac-mini 无窗口结果相同。
  - 每 3 秒抽一帧拼图目视：片头写“红隼 0.1.0 自动对局录屏／非实体屏幕”、Xvfb 虚拟屏幕 720×1280、llvmpipe、提交号、cardigan-ci；1-1 开场、波次、二选一、胜利结算；1-2 开局退出确认、编队页（阿斯特拉换下佩妮）；1-2 新编队开场到胜利结算；1-3 开场、首领血条、胜利结算；每帧底条写“非实体屏幕”。没有黑屏、花屏、卡住。
  - `python3 tools/test_record_tour.py`：10 项 OK（含本机 ffmpeg 真实转码）。`python3 tools/check.py`：退出码 0，KESTREL BASELINE PASS。
- **仍待验证**：录屏是软件渲染、非实体屏幕，不代表真机画面、手感或帧率；视频只给所有者看，未对外发布。
- **下一步**：游戏有营地或关前编队入口后，录屏流程改为从那里换队（见 DECISIONS C-28）。

### 2026-12-20 / K09a / Android 调试包，只供自己装机试玩（KES-C-25）

- **启动**：`python3 tools/export_android.py --check` 列出本机缺的东西；齐了以后 `python3 tools/export_android.py` 导出 build/android/kestrel-debug.apk 并打印大小、SHA-256 与核对结果；`adb install -r build/android/kestrel-debug.apk` 装机。
- **改动**：
  - game/export_presets.cfg 新增“Android Debug”预设：官方模板（不用 Gradle），arm64-v8a 与 x86_64，包名 dev.kestrel.debug、版本 0.1.0-dev、应用名“红隼 开发版”，不申请任何权限；包含与排除规则与 Linux 正式预设相同（data/*.json、字体授权在内，tests/、src/dev/、data/dev_*.json 排除）；密钥库字段全部留空。
  - game/project.godot：`application/config/quit_on_go_back=false`，设备返回键走 BattleFlow.back()（暂停、关面板），不直接退出。
  - 新增 tools/export_android.py：预检 Godot 版本与对应导出模板、Android SDK（adb、apksigner）、JDK（keytool）；调试密钥库用 GODOT_ANDROID_KEYSTORE_DEBUG_* 或在 ~/.local/share/kestrel/android/ 生成，拒绝仓库内路径；导出后核对 APK 的 assets/ 里每个正式 data JSON、字体与 OFL 与仓库逐字节一致，没有多余数据文件、开发酒馆、测试脚本和密钥证书文件，apksigner verify 验签；`--verify <apk>` 只核对已有 APK。
  - game/tests/export_pack_probe.gd 增可选第 6 个参数（{res 路径: sha256} 清单），逐个核对 data JSON 并能解析，包里不能有清单外的数据文件。tools/check.py 对 Linux 与 Android Debug 两个预设各导出一次 .pck、跑探针、`--main-pack` 启动；新增 tools/test_export_android.py（9 项：预设内容与 Linux 过滤一致、密钥字段为空、返回键设置、模板目录名、密钥库位置、APK 核对的正常／缺文件／改文件／开发文件与密钥文件、仓库已跟踪文件里没有密钥或证书），check.py 与工作流 test 步都运行它。
  - 装模板后首次导出又暴露两项 Godot 安卓导出的硬要求：project.godot 开 `rendering/textures/vram_compression/import_etc2_astc=true`（项目没有 VRAM 压缩纹理，不改现有导入），并加程序化占位图标 game/icon.svg（`application/config/icon`，深蓝底橙色翼形，非正式美术）与其 .import。
  - export_android.py 改为从 game/ 的临时副本导出（首次在仓库内导出时编辑器给全部脚本生成了 .uid 文件，已删除，未提交）。
  - README 增 Android 调试包一段；DECISIONS 记 6 条 K09a。
- **已跑命令与结果**（cardigan-ci，Linux x86_64，`GODOT_BIN=/opt/godot-4.8/godot`，4.8.stable.official.6b1d9928d，Python 3）：
  - 改前 `python3 tools/check.py`：KESTREL BASELINE PASS。
  - 改后 `env -u ANDROID_HOME python3 tools/check.py`：退出码 0，KESTREL BASELINE PASS；两个预设的 EXPORT_PACK 均 failures=0（sprites heroes=4 atlases=20，data files=11），两次 `--main-pack` 启动无错误、无精灵回退告警。
  - `python3 tools/test_export_android.py`：9 项 OK。
  - `python3 tools/export_android.py --check`：退出码 2，只缺 ~/.local/share/godot/export_templates/4.8.stable/android_debug.apk 与 android_release.apk；SDK /opt/android-sdk（build-tools 37.0.0 apksigner）、JDK 17 已有。
  - 直接 `godot --headless --export-debug "Android Debug"`：报同样两个模板缺失，没有其它配置错误。
  - 变异检查（临时副本）：Android 预设去掉 dev 排除 → 探针 5 项失败（含“多出 dev_tavern.json”）。去掉 include 里的 data/*.json 探针仍通过：Godot 把 .json 当资源类型照常导出，include 只是保险；缺文件、改文件由逐字节核对抓到（test_export_android 覆盖）。
  - 失败与恢复：首版探针要求每个 data JSON 是对象，roster.json 是数组而失败，改为“能解析为 JSON”。
  - H-12（主机操作员）装好 ~/.local/share/godot/export_templates/4.8.stable/ 后：`python3 tools/export_android.py --check` → ok:true。首次 `python3 tools/export_android.py` 退出码 1，Godot 报“需要 ETC2/ASTC 纹理压缩”；开启后再报“未指定项目图标”；加占位图标后退出码 0，problems 为空：
    - 首版 build/android/kestrel-debug.apk 57,744,908 字节，SHA-256 8a1fb9d6…（基于 3945d90）。合入 90012df（K06b）后重新导出：**57,769,643 字节，SHA-256 ee1afa78f96bb602b740449c51de46c4547ebb914277c9136263acdfa46190ef**，problems 为空、apksigner 通过，作为新版附件上传到 KES-C-25。
    - 包内 11 个正式 data JSON、字体与 OFL 逐字节一致，无 dev 酒馆、测试脚本、密钥证书文件；native-code arm64-v8a、x86_64；apksigner verify 通过，签名 CN=Android Debug, O=Android, C=US（密钥库在 ~/.local/share/kestrel/android/，不在仓库）。
    - aapt2 dump badging：package dev.kestrel.debug，versionCode 1，versionName 0.1.0-dev，应用名“红隼 开发版”，无 uses-permission。
  - 安装：`adb install -r build/android/kestrel-debug.apk`；启动：`adb shell monkey -p dev.kestrel.debug 1` 或点桌面“红隼 开发版”。
- **仍待验证**：本记录作者没有设备，未在模拟器或真机安装、启动、进关卡选择、打完 1-1（由验证项 W-70 在有安卓设备的机器上做）；设备上中文实际画面未看（包内字体与数据已逐字节核对）；触摸手感、返回键行为未在设备上试；**真机性能未测**（本卡不测）；导出模板只装在 cardigan-ci。
- **下一步**：W-70 装机试玩结果回填；K09 余下的真机性能与可用性、iOS 工程。
- **合入基线**：3945d90（含 K07 酒馆试抽）；early merge 冲突后合入 90012df（含 K06b 掉落、锻造与装备，KES-C-20），解冲突：STATUS 快照、状态表与续作记录两边都保留，DECISIONS 两组记录都保留。

### 2026-12-20 / K06b / 掉落、锻造、三槽装备、等级与天赋（KES-C-20）

- **启动**：`godot --path game` 进 1-1。打完一局，结算页奖励下一行写本局掉落（“掉落：重甲（新）、锋刃→锻材 +6”），点“成长”打开成长面板：点装备卡装上或卸下，未拥有的普通装备点按锻造（24 锻材，1-1 通关后），点槽位卸下，点天赋升一阶，“升级”花 100 经验升 1 级，“重置天赋”全额退金币，“返回”回结算页；改动从下一局生效（装上重甲后战斗顶部血条变 360）。战役图底部显示等级、经验、金币、锻材。
- **改动**：
  - 新增 game/src/meta/progression.gd：装备 / 天赋表、普通模板池、徽记来源（battle.json reward）、equipped_ids / loadout、craft / rank_up / level_up / reset_talents（带请求号、同号重提取回原收据、拒绝原样返回并给原因码与参数）、equip / unequip、book_drops（新模板收下、已有拆成 6 + 精炼阶数锻材）、battle_mods（加法百分比先相加，三枚徽记按出战技能判断）。
  - progression.json（schema 2）：新增 slots、normal_slots、craft_unlock_stage、gear_fx、talent_fx，原中文说明不变。
  - profile.gd schema 3：level、wallet.scrap、gear.equipped、talents、ops，收据加 drops 与 scrap；_v2_to_v3 迁移（不补余额）；字段检查扩充；settle() 接 data 时入账掉落。
  - battle_sim.gd：开局按 opts.gear / talents / level 生成快照 mods（集结半径、集结点速度复制一份配置再改，不动共享内容），英雄速度、生命上限、破甲时长、跳距、主将技冷却、普攻间隔、三类伤害系数、弹跳炸弹半径、引信补爆、线圈多跳、救援回血、赏金整波金币；独立掉落随机流 _roll_loot（wave:i 30%、win:k 必掉），result().drops。
  - battle_flow.gd：开局带 Progression.loadout 与 run 种子；结算入账掉落；结果模型 drops / drops_line；“grow”覆盖层与 grow_model、各操作、拒绝原因文案；战役图底行改为等级、经验、金币、锻材；K07 试玩局也带上装备天赋，仍不入账。battle_view.gd：结算页掉落行与“成长”按钮、成长面板。battle_fx.gd：掉落与救援回血飘字。
  - save_store.gd：只有半截 .tmp（第一次提交被杀）时按新档处理，不再提示坏档（K06b 真实 kill 测试发现的 K06a 边界问题）。
  - ui.json：result_team 缩为 270 宽、旁边加 result_grow；grow_* 布局与文案；map_wallet 四项。tools/verify.py 新增 test_progression，test_ui 校验成长面板布局（≥48 dp、不重叠）与文案（verify.py 现为 18 项，含 K07 的两项）。
  - 测试：新增 game/tests/k06b_growth.gd（K06B_GROWTH）与子进程 k06b_writer.gd，接入 tools/check.py 与远程检查 test 步；k04_default 对比基线时略去新的 loot 事件（另查它与 result().drops 一致）；k06a_save 按掉落、schema 3、新地图底行更新断言。
  - 文档：docs/03 K06b 实现、docs/07 schema 3、docs/05 成长面板、DECISIONS 16 条 K06b、README 掉落与成长。
- **测试内容**（k06b_growth.gd）：数据表与 docs/03 一致；4000 次掉落抽样掉率 0.27～0.33、四件各约 1/4、胜利必掉、同键只掷一次、换种子战斗命中序列不变；结算入账（新收下、重复拆 6、精炼加成、同 run_id 不重复、失败保留整波掉落）；掉落装进槽后下一局生命 360、属性行变化、卸下复原；7 件装备与 9 个天赋各自在真实模拟上生效（锋刃 24→28、发条冷却 ×0.85、重甲 360、疾行靴速度、双翼三种主将、引信 0.6 秒原地 24 伤补爆且不连锁 / 无炸弹时回旋盾 28→31、线圈 4 跳 42/34/27/16 / 无雷电时间隔 ×0.92、锋利、强攻、破盾、强健、行军、救援末波不回、赏金、精炼、探路），20 级伤害 24→33；ECO-02：锻材、金币、经验不足，已拥有、徽记、未通关、满阶、满级、无天赋可重置、未拥有装备，全部拒绝且存档与文件逐字段不变，面板显示原因；三个徽记由三关首通获得、四件普通由掉落与锻造获得、九天赋满阶；schema 2 → 3 迁移；SAVE-01 锻造在三个断点中断，重开为前或后完整状态，同请求重放只锻造一次；6 次真实 SIGKILL：子进程在新文件夹里不停“写档 → 锻造”，每个文件夹只会是没写、已写未锻造、已锻造已扣费三种之一；1-1 连续 20 局（16 胜、4 次暂停重试）中间穿插锻造、装备、升阶、升级：每局只入账一次、rev 逐次 +1、金币锻材经验与收据逐项对齐、文件与内存一致、重启读回同一份。
- **已跑命令与结果**（本机 local，Linux，Godot 4.7.2.stable.official.ed1daf0bf；远程检查用 4.8）：
  - `python3 tools/verify.py`：18 项 OK。
  - `godot --headless --path game --script res://tests/k06b_growth.gd` 在最终代码上连续 5 次 failures=0、无 ERROR 行（check.py 内另 1 次）；示例输出 `K06B_RETRIES runs=20 wins=16 coins=2868 …`、`K06B_KILL kills=6 … tmp_left_at_kill=3`（杀在提交过程中 0～3 次，全部为完整档）。
  - 其余 Godot 测试（smoke、input_smoke、k02_*、k03_*、k03b_*、k04_*、k05_*、k05b_*、k03d_av、k08_sprites、k06a_save、k07_tavern）全部 failures=0。
  - `python3 tools/check.py`：本机在 k07_tavern 一步停下，测试本身 failures=0，但 Godot 4.7.2 退出时打印 `ERROR: 2 resources still in use at exit`；合入前的 main（3945d90）在本机同样如此，与本卡无关，远程 4.8 检查已通过该项。用只放宽这一项 ERROR 判定的临时副本跑完其余步骤：退出码 0，KESTREL BASELINE PASS，约 2 分 7 秒（含 K06B_GROWTH failures=0）。
  - 变异检查（临时改代码后复原）：锻造不扣锻材 → 80 项失败；去掉请求号去重 → 3 项；重复掉落不加锻材 → 11 项；天赋不查余额 → 5 项。
  - Xvfb + llvmpipe 软件渲染截图并人工查看：1-1 胜利结算页（金币经验合一行、首通、掉落行、换队与成长并排）、成长面板（重甲与双翼已装备、锻造结果行、赏金 1 阶与说明行、升级按钮可用）。非实体屏幕。
- **失败与恢复**：首版成长面板一处类型推断写法让 battle_flow 解析失败，K06a 的写入子进程因此不退出、测试挂住，改为显式类型；K04 默认阵容逐事件基线多出 loot 事件，改为对比时略去并单独核对；K06a 测试里首胜后 owned == ["twin"]、地图底行、schema 3 等断言按新行为更新；真实 kill 测试发现“第一次提交被杀只剩半截 .tmp 时提示坏档并新建”，修 save_store；成长面板测试原先固定锻造“发条”，遇到本局正好掉了发条就失败，改为挑一件未拥有的；合入 main 的 K07 后解决 battle_flow / battle_view / ui.json / check.py / 工作流冲突（试玩局带装备天赋但不入账）。
- **仍待验证**：实体屏幕与真机上成长面板是否好点、是否看得懂“打法改变”；掉率、锻造价格、天赋价格与升级节奏的实际体验（docs/03“第三次普通全通前应能试两种天赋”只按数值估算：1-1 一局约 164 金币，第三局前可点两项一阶）；徽记效果画面（引信补爆、线圈多跳）只有占位圈与数字；首通徽记未做一键装备弹窗（在成长面板一点即可）；局内断点续玩仍未做。
- **下一步**：K09 Android 开发包与真机；营地主界面做好后把成长入口移过去；试玩后按 08 的危险信号调掉率与价格。

### 2026-12-20 / K07 / 酒馆试抽，只用测试券（KES-C-21）

- **启动**：`godot --path game` 进 1-1，打完一局在结算页点“选关”，战役图底部点“酒馆”。顶部红底“开发测试池”；蓝券池／金券池切换，单抽 1 券、十连 10 券；“招募记录”看历史，“试玩”用测试编队打一局 1-1（不结算），“重置测试档”确认后清空并重发蓝券、金券各 100。测试档在 user://save/dev_tavern.sav，删掉即从头；正式进度 profile.sav 不受影响。
- **改动**：
  - 新增 game/src/meta/tavern.gd（纯逻辑：品质判定与双保底、下一抽概率／各英雄概率／最多几抽、重复转换 20/40/60/80 与满星 +5 通用碎片、按订单号去重的单抽／十连、赠卡不动计数、新卡编入主将或援军、测试档字段检查）。
  - 新增 game/src/dev/dev_tavern.gd（测试档、主屏、演出计时与跳过、十格、详情、记录、重置确认、返回键）与 game/src/dev/tavern_view.gd（占位绘制），game/data/dev_tavern.json（标签、蓝金券各 100、两个池、记录保留、演出时长、试玩关、布局与文案）。
  - battle_flow.gd：战役图“酒馆”（dev 脚本存在时）、tavern 浮层与返回键、试玩局（测试编队，不入账、不记星章、无下一关，重试保持试玩，头像标“试用”）；battle_view.gd 画酒馆按钮、酒馆浮层（动态加载 tavern_view.gd）与结算页“试玩局，不结算”。ui.json 加 map_tavern、tavern、trial_result。
  - export_presets.cfg 正式预设 exclude_filter 加 src/dev/*、data/dev_*.json；export_pack_probe.gd 核对包内没有这三个文件。
  - tools/verify.py：`--write-rec` 生成参照用例，新增 test_rec_reference（固定文件与参照一致）与 test_dev_tavern（四人与品质、两池分开计数、100/100、独立存档文件名、演出时长、点击区 ≥96 且互不重叠、文案全、无真钱字样、正式预设排除）；现为 17 项。
  - 新增 game/tests/k07_tavern.gd（K07_TAVERN）与 game/tests/fixtures/rec_reference.json，接入 tools/check.py 与远程检查 test 步。
  - 文档：docs/04 K07 实现、docs/05 酒馆画面、docs/07 开发入口与正式构建、DECISIONS 9 条 K07、README 酒馆说明。
- **测试内容**（k07_tavern.gd）：与 verify.py 参照逐条一致（400 次单抽、15 组 392 抽，连抽与逐次单抽各一遍，14 张同名卡）；REC-01 九连 SR 后 9999 出 SSR、49 次无 UR 后出 UR、两者同在 UR 优先，三种计数下全 10000 个 roll 的分布等于 04 表格，界面显示同值；REC-02 (8,48) 十次 9999 第 2 抽 UR、结束 (8,8)，十次单抽与十连卡、英雄、碎片、计数完全相同，50 次 9999 每第十抽 SSR、第 50 抽 UR；REC-03 蓝池不动金池计数、各扣各券、同 family 换期继承、新 family 从零、赠卡不动计数与券、9 张蓝券十连零扣券不写档并显示“蓝券不足 10 张，未扣券”、跳过演出后卡全在、重开测试档仍是同一单、同订单号重提不再抽、返回键跳过演出不丢卡；REC-04 连续 12 张阿斯特拉星级 1,2,2,3,3,3,4,4,4,4,5,5，第 12 张 +5 UR 通用碎片；替换主将／放入援军／已在队伍不变／稍后、编队存盘；演出 2.5／1.2／0.6 秒到时自结束；招募记录新在前；重置需确认；测试档损坏提示并另存；正式 profile.sav 在重置、抽取、编入、试玩前后逐字节相同，试玩结算 0 金币 0 经验无首通无下一关；所有文案无真钱字样；去掉 dev 脚本时战役图没有酒馆入口；战斗场景逐屏绘制。
- **已跑命令与结果**（cardigan-ci，Linux，`GODOT_BIN=/opt/godot-4.8/godot`，4.8.stable.official.6b1d9928d）：
  - `python3 tools/check.py`：退出码 0，KESTREL BASELINE PASS，约 44 秒；verify.py 17 项 OK，全部 Godot 测试 failures=0（含 K07_TAVERN、K06A_SAVE），EXPORT_PACK failures=0。
  - `godot --headless --path game --script res://tests/k07_tavern.gd` 另跑 3 次：都为 failures=0、无 ERROR 行。
  - 导出反证：去掉 exclude 中的 dev 两项导出，探针 4 项失败；恢复后通过。
  - 变异检查（临时改代码后复原）：先判 SSR 保底再判 UR → 10 项失败；试玩局照常入账 → 2 项失败；券不足仍扣成部分十连 → 6 项失败。
  - Xvfb + llvmpipe 软件渲染截图（非实体屏幕）并人工查看：战役图酒馆按钮、主屏、UR 演出、新卡详情、十连十格、券不足提示、招募记录。截图作为交付附件。
- **失败与恢复**：首版测试把 REC-02 第 1 抽写成 SSR（实为 SR，(8,48) 第 1 抽 roll 9999 只到 (9,49)），按参照改正；招募记录页“返回”与主屏“返回”同名，导致从记录页直接退出酒馆，主屏改返回 close；读配置里的 100 是浮点，字典整体比较失败，改为逐项转整数；导出探针列不存在的 src/dev 目录会打印引擎 ERROR，先判断目录存在。
- **仍待验证**：卡面与演出是占位（04 的 SR 翻牌、SSR 眨眼、UR 金光开门未做），实体屏幕和真机触摸未测；04 的固定试炼关（单体、密集、散怪）未做，试玩复用 1-1；测试档星级不影响试玩伤害；通用碎片补差额与自选 UR 凭证未做；M3 常驻／活动池（tavern.json pools）未接入运行时。
- **下一步**：K06b 掉落、锻造、三槽装备、等级与天赋（KES-C-20）；K09a Android 调试包（KES-C-25）若要在自用包里带酒馆，需另建开发导出预设，正式预设保持排除。

### 2026-12-20 / K06a / 本地存档与结算入账（KES-C-19）

- **启动**：`godot --path game` 进 1-1。打完任一局，结算即写入 user://save/profile.sav（Linux 为 ~/.local/share/godot/app_userdata/Kestrel/save/）；退出再启动，战役图底部显示累计金币与经验，星章、解锁、首通与编队都在。删掉该 save 文件夹即从头开始。
- **改动**：
  - 新增 game/data/save.json（dir、file、magic、content、ledger_keep 64、settled_keep 64）、game/src/meta/profile.gd（schema 2 正文、settle 按 run_id 入账、首通 profile_id/stage_id/first、逐项最佳星章、编队、schema 1→2 迁移、字段检查，纯逻辑）、game/src/meta/save_store.gd（文件格式、四步提交、启动恢复、坏档隔离、新版本只读、故障注入）。
  - battle_flow.gd：开局读档（编队、拥有与借用、各关最佳星章），每局 run_id，结算页打开时入账一次，首通显示改为存档收据；删去会话内首通标记（ui.json first_clear_once_per_session）；暂停“重试”“退出”按失败结算并保留击杀与整波金币；换队后保存；写失败保留进度、结算页提示、下一局前重写；坏档、新版本、编队失效时开局显示 notice 面板。battle_view.gd：save_dir（默认 user://save，测试设为空即内存）、提示面板、战役图金币经验行、结算页写失败行。
  - ui.json 新增 layout notice_panel、notice_ok、map_wallet 与 text map_wallet、notice_ok、save_recovered／reset／newer／team／failed。tools/verify.py 新增 test_save（save.json 字段与取值），test_ui 校验新字段与提示面板布局；verify.py 现为 15 项。
  - 文档：docs/03 K06a 实现、docs/07 K06a 实现（文件格式、提交顺序、坏档、迁移、未做项）、docs/05 存档提示、DECISIONS 10 条 K06a 并更新 K03b 首通一行、README 存档说明。
  - 测试：新增 game/tests/k06a_save.gd（K06A_SAVE）与子进程 k06a_writer.gd；接入 tools/check.py 与远程检查 test 步。用到战斗场景的 7 个旧测试设 `view.save_dir = ""`，不会写进玩家存档。
- **测试内容**（k06a_save.gd）：新档默认值；ECO-01 在真实 1-1 原地打法（无装备，第 2 波选急速）上：首场 164 金币、20 经验、双翼徽记，结算页重开／去战役图再回来／同 run_id 再结算都不再入账、不再写文件，第二场 164、20、无徽记，本局预览伪造首通也不发第二枚；失败只给击杀与整波金币、不给经验、不消耗首通；暂停重试按失败入账；重启后金币、经验、首通、星章逐项最佳、解锁、编队都在（流程与战斗场景两层）；SAVE-01 写入停在半截临时文件／完整临时文件／已复制备份三处，重开分别为提交前、提交后、提交后，重放同一局后都只入账两局；.sav 截断、插入字符、同长度改一位（只有校验和能发现）、乱码、负金币五种损坏都改用备份、提示并保留 .bad-1；两份都坏时新建档、提示、坏档保留，提示面板挡住计时、吞掉其它点击、“知道了”或返回键关闭；残留半截 .tmp 不算坏档；schema 9 存档不改不动、本次只在内存；schema 1 迁移（余额原样、星章数量只还原可证明的项、旗标与旧账本保留、原件另存）；编队失效换默认并提示；写失败（注入磁盘写错误）时文件仍是上一版、下一局前补写；8 次真实 SIGKILL：子进程不停入账 1-1 胜利，父进程随机时刻 kill，每次重开都是完整档，金币 = 164 × 胜场 = 每胜一个 rev，经验同步，徽记一次，已提交的不丢。
- **已跑命令与结果**（cardigan-ci，Linux，`GODOT_BIN=/opt/godot-4.8/godot`，4.8.stable.official.6b1d9928d）：
  - `python3 tools/check.py`：退出码 0，KESTREL BASELINE PASS，约 43 秒；verify.py 15 项 OK，全部 Godot 测试 failures=0，K06A_SAVE failures=0。
  - `godot --headless --path game --script res://tests/k06a_save.gd` 连续 5 次：都为 failures=0、无 ERROR 行；真实 kill 每轮 8 次中有 1～4 次留下了 .tmp（即杀在提交过程中），全部恢复为完整档（示例输出 `K06A_KILL kills=8 wins=370 rev=370 tmp_left_at_kill=3`）。
  - 变异检查（临时改代码后复原）：去掉 run_id 去重 → 12 项失败；去掉校验和比对 → 同长度改一位的 3 项失败。
- **失败与恢复**：首版测试用捷径胜利（无击杀）却按 164 金币断言，改为只算胜利金 50；坏档用 JSON.parse_string 解析乱码会打印引擎 ERROR（远程检查视为失败），改用 JSON 实例静默解析；写失败测试原本把目录指到文件下面，make_dir 打印 ERROR，改为注入写错误；kill 后 is_process_running 报“不是子进程”（OS.kill 已回收），删去该等待；子进程每次提交间隔 1 毫秒时 8 次 kill 都落在提交之外，去掉间隔后才真正打断提交过程。
- **仍待验证**：提示面板、战役图金币行、结算页写失败行只做了无窗口绘制，未目视；未做 fsync，断电（而非进程被杀）时的持久性未测；Windows／Android／iOS 上改名覆盖与 user:// 路径未实测（Windows 若改名前先删目标，启动会取完整的 .tmp，逻辑已覆盖但未实跑）；局中被杀时本局不入账（07 第 3 条局内快照未做）。
- **下一步**：K06b 掉落、锻造、三槽装备、等级与天赋（KES-C-20），在 profile.gd 上加字段与 schema 3 迁移；K07 酒馆试抽写入同一存档。

### 2026-12-20 / K05b / 1-3 首领、星章与关卡选择（KES-C-17）

- **启动**：`godot --path game` 进 1-1；1-1、1-2 胜利后点“下一关”依次进 1-2、1-3「攻陷松林要塞」。任一结算页点“选关”打开战役图，点已解锁的关卡开打；星章与解锁只在本次启动内有效。
- **改动**：
  - 食人魔（battle.json ogre 新增 trial、aftershock，02 表内数值未改）：第 2、5、8 击改为铆钉试炼（trial.first 2、every 3）。试炼 5 秒内首领站定不攻击、受伤 ×0.3；(180,360)、(540,360) 两枚铆钉，集结点在 70 内累计 0.3 秒击碎一枚，顺序任意；两枚都碎立即结束并眩晕 3 秒、受伤 ×1.5；超时整场红色预警 0.5 秒后扣 45 一次（不可躲，护盾先扣）；之后冷却重计。大锤结算时首领生命 ≤50% 则同点留 0.65 秒余震，伤害 27。首领在试炼中死亡不扣血。
  - 星章：battle_sim.stars() 按 progression.json stage_stars（hp_ratio 0.5、time_sec 75）判定通关、生命、用时三项，失败 0 星；game/src/meta/campaign.gd 逐项保留各关最佳并判断解锁（第一关或前关胜利过）。
  - 流程与画面：ui.json stage_order 加 pine_03、stage_clear 加“要塞攻陷”；结算页加高，统计行下三颗星（本局得到亮金、之前得过暗金）与条件文字、“最佳 n/3”，按钮为“重试”“选关”（有下一关再加“下一关”）；新 overlay "map" 战役图（三关自下而上，胜利旗转蓝，未解锁变暗加锁，显示最佳星章）；首领宽血条（试炼蓝、眩晕金、50% 刻度）、试炼倒计时环、蓝色铆钉与停留进度环、“击碎”“眩晕”飘字、整场预警。食人魔失败建议改为“大锤红圈出现就整队撤开，铆钉出现时带队去两侧击碎”。
  - 校验与文档：tools/verify.py 校验 ogre 表行不变、trial／aftershock 字段与可达性（铆钉在集结点可达范围内、两枚相距 ≥300、5 秒内可破两枚）、其他敌人不带这两个字段、stage_stars、1-3 共 25 敌 160 金币、stage_order 为三关、map_nodes 与新按钮布局；docs/02 改食人魔行并增“K05b 实现与新增字段”，docs/03 增星章实现，docs/05 增 K05b 画面，DECISIONS 记 7 条 K05b，README 补 1-3 与选关。
  - 测试：新增 game/tests/k05b_battle.gd（19 组：1-3 布局、试炼出现次序、先出大锤、试炼站定与减伤、铆钉任意顺序、累计停留、只认集结点、击碎→眩晕增伤与冷却重计与第 3 击回到大锤、超时整场预警扣 45 一次（COM-04）、只破一枚仍超时、余震阈值与躲避、试炼中击杀首领、1-3 首领战 COM-05（模拟与流程两层：胜利、奖励与首通只发一份）、星章边界（150/300、75.00 秒）、最佳保留与解锁、流程与战役图、布局、视图绘制）与 game/tests/k05b_runs.gd（三种打法脚本对局）；k03b_autoplay.gd 加 1-2 胜利→1-2 原地失败→选关→战役图→1-3 走位局（击碎铆钉）→重试原地局→战役图→回 1-1；k05_battle 改为 1-2 胜利后提供 1-3。均接入 tools/check.py 与远程检查 test 步。
- **脚本对局结果**（`godot --headless --path game --script res://tests/k05b_runs.gd`，pine_03，合入 K04 基线 b16a9de 后、默认阵容，同构建重复运行一致；合入前在 f923f76 上为打断 28.43 秒 268/300、不打断 31.50 秒 231/300，首领用时 9.18／12.25 秒）。打断、不打断各 12 组 = 反应延迟 0／0.15／0.3 秒 × 第 2 波急速／重整 × 无装备／双翼徽记，原地 4 组：

  | 打法 | 通关 | 胜局平均用时 | 胜局平均剩余生命 | 首领出现到死亡（平均） | 试炼／击碎／超时 | 首领造成伤害（合计） | 星章 | 最差一局 |
  |---|---|---|---|---|---|---|---|---|
  | 原地不动 | 0 / 4 | — | — | 未见首领 | 0 / 0 / 0 | 0 | 0 / 12 | 4 组都在 36.28 秒全队倒下，击杀 11/25 |
  | 打断（试炼时去击碎铆钉） | 12 / 12 | 28.16 秒 | 275 / 300 | 9.20 秒 | 12 / 12 / 0 | 0 | 36 / 36 | 0.3 秒延迟、急速、双翼：27.73 秒、232/300 |
  | 不打断（同一手指，忽略铆钉） | 12 / 12 | 31.18 秒 | 238 / 300 | 12.21 秒 | 12 / 0 / 11 | 495（11 × 45） | 36 / 36 | 0.3 秒延迟、急速、双翼：30.58 秒、187/300 |

  如实说明：打断比不打断首领平均早死约 3 秒、少掉 45 生命（每次超时），且全部 12 局首领没打中过队伍；有 1 局不打断时首领在试炼中被打死，没有超时。按 02 原文“每第三击”实测（首版），24 组走位局首领都在 8.6～11.3 秒内被打死、只出 2 次大锤，试炼一次也没出现，故把首次试炼提前到第 2 击（DECISIONS）。脚本手指完美或只有固定延迟，1-3 全程约 28～33 秒，远低于 75 秒的用时星，真人是否同样轻松需试玩；1-3 难度未调。
- **1-1、1-2 数值未变**：k03_runs、k05_runs 与 k03b_autoplay 中 1-1 走位 19.70 秒 284/300、原地 66.27 秒 266/300，1-2 走位 22.72 秒 300/300、原地 38.78 秒失败，k05_runs 绕后 24.95 秒、撤退 30.02 秒，与合入基线 b16a9de 上单独运行的结果逐项相同（1-2 走位局与 K05a 记录的 22.75 秒差异来自 K04 的金翼双人破甲 4 秒）。k03b_autoplay 中 1-3 走位局 24.83 秒 300/300、25/25、金币 160、经验 20、首通“感应线圈”、三星、试炼 1 次击碎 1 次；1-3 原地局 36.28 秒失败、0 星、最佳保持 3/3。
- **已跑命令与结果**（本机 Linux，Godot 4.7.2.stable.official，`/usr/local/bin/godot`）：
  - `python3 tools/check.py`：退出码 0；verify.py 11 项 OK，ASSET_PLAN、ASSET_PIPELINE OK，SQUAD_LAB、INPUT_LAB、K02_FOLLOW、K02_REPLAY、K03_BATTLE、K03_RUNS、K03B_UI、K03B_AUTOPLAY、K05_BATTLE、K05_RUNS、K05B_BATTLE、K05B_RUNS、两条 ASSET_PACK 均 failures=0，`--quit-after 4` 无错误，KESTREL BASELINE PASS。Godot 4.8 上的结果以远程预检为准。
  - 变异检查（临时改代码后复原）：试炼改回每第三击、去掉眩晕增伤、去掉试炼减伤、改成看英雄脚点、不眩晕、超时扣两次、余震不看半血、生命星改成严格大于、失败也给星、最佳被覆盖、取消锁定，各被 k05b_battle／k05b_runs 至少一项抓到。
  - 失败与恢复：首版按 02 每第三击，试炼从不出现（见上）；单元测试首版把直接开启的试炼当成第 1 击，计数与实际（第 2 击）不符，改为试炼自己计击数、测试按第 2 击开启；k03b_autoplay 原来点 (360,1000) 验证结算页吞点击，新布局下该点落在“选关”上，改为 (360,900)。
  - Xvfb + llvmpipe 软件渲染（非实体屏幕）截图并人工查看：1-3 试炼（一枚已击碎、另一枚蓝圈、首领蓝色血条与倒计时环）、眩晕（金色血条与金星）、1-3 胜利三星结算、1-3 失败 0 星与暗金最佳、战役图（1-1、1-2 蓝旗与最佳星，1-3 解锁）与未解锁时的加锁战役图。截图作为交付附件。
- **仍待验证**：实体屏幕与真机上铆钉、整场预警、星章与战役图是否易读；真人能否在 5 秒内击碎两枚铆钉、是否理解“集结点”要停在铆钉上；第 2 击就进试炼是否太早；1-3 真人通关率与用时（脚本远低于 75 秒）；星章与解锁未持久化（K06a）；感应线圈效果未接入。
- **下一步**：K06a 本地存档与结算入账（KES-C-19，星章与解锁持久化）；阿斯特拉 1-3 试用入口（K04 记录留给 K05，本卡未做）；真机试玩 1-1～1-3 记录手感。
- **合入基线**：b16a9de（含 K04 四人编队）。合并冲突：结算页同时要放 K04 的“换队”和本卡的“选关”与星章，改为两行按钮（重试／选关／下一关一行，换队另起一行），结算面板改为 [60,140,600,1000]；战役图按返回键回到结算页，与换队界面一致；k03b_ui、k03b_autoplay 中“点结算页空白处被吞掉”的测试点改到 (360,860)。合并后 `python3 tools/check.py` 退出码 0，verify.py 12 项 OK，K04_DEFAULT、K04_SKILLS、K04_HITS、K04_TEAM、K05B_BATTLE、K05B_RUNS 等全部 failures=0，KESTREL BASELINE PASS。
- **再合入基线**：4f4ebeb（含 K03d 内置字体与合成提示音，KES-C-24）。解冲突：工作流 test 步与 check.py 同时保留 K03D_AV 与 K05B_BATTLE、K05B_RUNS；verify.py 文案键合并（map、map_title、star_clear 与 sfx_on、sfx_off）；BattleFlow 返回值注释、battle_view 文件头两边都保留；STATUS、DECISIONS 两边的记录都保留。K03d 的内置子集字体覆盖本卡新增的全部界面字符（k03b_ui 的覆盖检查扫描 data 与 src 全部字符，通过）。合并后 `python3 tools/check.py` 退出码 0，verify.py 13 项 OK，K03D_AV、EXPORT_PACK、K04 四项、K05B_BATTLE、K05B_RUNS 等全部 failures=0，KESTREL BASELINE PASS；1-1、1-2、1-3 脚本对局数值与上一次合并后相同。
- **三合入基线**：77571f3（含 K01b 四名英雄出图 KES-C-22、K08a 英雄精灵 KES-C-23）。解冲突：工作流 test 步与 check.py 同时保留 K05B_BATTLE、K05B_RUNS 与 K08_SPRITES；STATUS 状态表保留 K05b、K01b、K08a 三行，“待开发”合并为两边都未做的项；DECISIONS 两边记录都保留；battle_view.gd 自动合并（精灵只替换英雄绘制，首领血条、铆钉、整场预警等 K05b 画面不受影响）。合并后本机 Linux Godot 4.7.2 `python3 tools/check.py` 退出码 0，verify.py 14 项、test_assets.py 37 项、test_pixellab.py 29 项 OK，K05B_BATTLE、K05B_RUNS、K08_SPRITES、六条 ASSET_PACK、EXPORT_PACK（heroes=4 atlases=20）等全部 failures=0，0 处 SCRIPT ERROR，正常启动与导出包启动无精灵退回告警（3 条 WARNING 来自 k08_sprites 故意制造的缺配置与缺图集），KESTREL BASELINE PASS；k03b_autoplay 中 1-3 走位局 24.83 秒 300/300、三星，原地局 36.28 秒失败 0 星，与上次合并后相同。Xvfb 下精灵与首领画面同框未重新截图。

### 2026-12-20 / K08a / 战斗画面换上英雄精灵（KES-C-23）

- **启动**：`godot --path game` 照常进 1-1，四名英雄（换队后的阿斯特拉也是）显示 PixelLab 精灵；敌人、场景、底部头像仍是几何占位。
- **改动**：
  - 打包：tools/assets.py 新增 `install [--hero] [--check]`，按新文件 art/install.json 把 art/source/pixellab 的四套帧打包进 game/assets/sprites/<英雄>/（每人 5 张图集 + anim.json，共约 1.5 MB），元数据 `review` 写 K01b 人工复核记录，PNG 的 .import 为 keep。pack 新增逐条豁免 `accept`：布鲁诺 run.SW 第 1 帧翼尖贴边（3 px）豁免后打包，豁免匹配不到即报错。
  - 运行时：新增 game/src/ui/hero_sprites.gd 与 game/data/sprites.json。动作优先级：倒地（共用生命归零）> 出手（普攻、主将技）> 受击（脚点在该次预警里的英雄）> 跑／待机。普攻前摇 6 帧映射到第 1～4 帧，命中那一帧显示接触帧。移动转向每 2 帧转一个八分方向，急转经过中间朝向；出手直接转向目标；扇区边界 8° 回差。脚点 pivot 取整对齐模拟脚点，1 倍最近邻，不翻转。尼克自带烘焙阴影，不再叠画。缺资源时整名英雄退回 K03b 占位并 push_warning 一次。
  - 视图：battle_view.gd 画英雄时改用精灵（无精灵时保持原占位代码），归队时脚下圈为橙色；模拟、数值、关卡数据未改。
  - 检查：tools/check.py 新增 `assets.py install --check`（已入库图集必须等于从 art/source 重新打包的结果）、k08_sprites.gd、对四套已安装图集跑 asset_pack_smoke.gd，正常启动与导出包启动输出里不得出现精灵退回告警；export_pack_probe.gd 核对导出包里 20 张图集的 SHA-256。远程检查 test 步加 K08_SPRITES，e2e 步同样拒绝退回告警。asset_pack_smoke.gd 改为读字节解码（与游戏一致，避免 res:// 图片警告）。
  - 校验与文档：verify.py 新增 test_sprites；test_assets.py 新增豁免与安装比较 2 项；docs/05 增“K08a 英雄精灵”，docs/06 增 install，DECISIONS 记 7 条 K08a，README 更新启动说明。
- **测试**：新增 game/tests/k08_sprites.gd（K08_SPRITES）：四套加载无告警、最近邻、复核记录与豁免；绘制矩形让 pivot 落在脚点（≤0.5 px）且不翻转；idle／run 每行中位脚点距 pivot ≤2 px（实测 0.45～0.48 px）；八个方向跑动各自朝向并使用本行，停下转待机；东→西急转逐格经过 SE、S、SW，6 帧完成；回差；出手立即面向目标、命中帧显示第 4 帧、播完回待机、帧号不回退；归队打断出手、主将技播出手；圆形与冲锋预警只让被罩住的英雄受击；超时不倒地、全灭倒地并在模拟停止后播完停在末帧、新战斗重置；脚本手指打 1-1：布鲁诺 24、佩妮 14、尼克 17 次普攻命中全部落在接触帧，三人都播过待机／跑／出手、各朝过 ≥5 个方向；同一脚本对局有无精灵旁观，结果与全部事件逐条相同；删掉佩妮的 run 图集后战斗场景照常运行 240 帧，佩妮退回占位、只有一条告警指名佩妮。新增 game/tests/k08_sheet.gd（取证工具，不在 check.py）：CPU 合成 1-1 四个时刻与急转、四人八向待机对照图。
- **已跑命令与结果**（mac-mini，macOS 26.5.2 arm64，`GODOT_BIN=/opt/godot-4.8/Godot.app/Contents/MacOS/Godot`，4.8.stable.official.6b1d9928d，Python 3.14）：
  - 改前 `python3 tools/check.py`：KESTREL BASELINE PASS。
  - `python3 tools/assets.py install`：四人各 5 张图集，布鲁诺 1 条豁免生效；`install --check`：四人无差异。
  - 改后 `python3 tools/check.py`：退出码 0，约 34 秒，0 处 ERROR；verify.py 14 项、test_assets.py 37 项、test_pixellab.py 29 项 OK；ASSET_INSTALL 一致；K08_SPRITES 与原有各项 failures=0；六条 ASSET_PACK（两条占位 + 四套已安装）failures=0；EXPORT_PACK sprites heroes=4 atlases=20、failures=0；正常启动与导出包启动无退回告警。输出中 3 条 WARNING 都来自 k08_sprites 故意制造的缺配置与缺图集。
  - 1-1 数值不变：K03_RUN 原地 66.27 秒 266/300、走位 19.70 秒 284/300、不按下一波 55.00 秒 300/300，金币 164、经验 20；K03B、K04_DEFAULT、K05 全部对局行与改前逐行相同。
  - 变异检查（临时改代码后复原）：永远用 S 行 → 7 项失败；去掉接触帧映射 → 2；转向一步到位 → 1；不按 pivot 放置 → 4；去掉回差 → 1；受击给所有英雄 → 2。
  - `godot --headless --path game --script res://tests/k08_sheet.gd -- <目录>`：生成 CPU 合成图（附在卡片上），已人工查看：脚点洋红点都在两脚之间，急转格 SE→S→SW→W。
  - 失败与恢复：首版测试在第 2 波二选一处死循环（模拟暂停等选择），补上选择后通过；首版 asset_pack_smoke 读 res:// 图片报“导出后不可用”警告，改为读字节；子进程自审指出缺 sprites.json 时每帧报脚本错误、冲锋受击判断整条路径，已改为默认参数并只看本帧扫过的一段，补了测试。
- **仍待验证**：
  - Xvfb 截图：本机是 macOS，没有 Xvfb，也没有可用的图形会话（Godot 开窗口失败），渲染器画面未截到；附上的是 CPU 合成图（非渲染器截图、非实体屏幕）。有 Xvfb 的 Linux 机器上用 `xvfb-run "$GODOT_BIN" --path game --script res://tests/k03b_autoplay.gd -- --shots <目录>` 即可补。
  - 真机手感：逐帧对齐后的 run 微抖、急转速度、1 倍大小在小屏上的可读性、帧耗时都未测。
  - 美术本身：各英雄 E／SE 行看起来偏向正面、W 行偏背面（PixelLab 八向旋转的取向），K01b 报告第 5 节的画面问题（阿斯特拉攻击力度弱、布鲁诺 down.NE 只塌一半等）未处理；尼克比其他人矮约 15 px；AI 视觉复核未做（docs/06 要求，art/install.json 已注明）。
  - 跑动动画速度不随移速变化；受伤没有按英雄分摊，hit 只是表现。
- **下一步**：有 Linux Xvfb 的机器补渲染器截图；真机看手感；美术复核卡判定第 5 节问题后重出单行，`tools/assets.py install` 重新安装即可。

### 2026-12-20 / K01b / 四名英雄出图与骨架动画试验（KES-C-22）

- **改动**：
  - tools/pixellab.py 从实验版改为正式工具，配置移到 art/pixellab.json；`tools/assets.py generate --provider pixellab` 交给它。
  - 覆盖四名英雄 × 五动作 × 八朝向，支持断点续跑、并发 4、预算闸门（在途调用先预留上限）。
  - 新增骨架动画试验 `trial`、缓存 `cache`、校验 `verify`。
  - 修了两处测量：整行对锚和逐帧对齐都改在 96 格上量脚点，与 validate 一致。
  - 盾牌像素规则降为 warning；内容重试加上贴边，种子编号接着上次往后排。
  - 密钥只读专用文件，不读普通环境变量。
  - docs/06 记接口与规则，DECISIONS 记 K01b 共 10 条，tools/test_pixellab.py 共 29 项（假接口 + 已入库缓存校验）。
- **已跑命令与结果**（cardigan-ci）：
  - `python3 tools/pixellab.py trial --hero bruno --live`：骨架试验 6 行。idle 骨架写出动作漂移 0～0.24 px；run 骨架写出 2.9～9.3 px、钉脚 3.0～10.5 px，都超 2 px，见报告第 3 节。
  - `python3 tools/pixellab.py run --hero bruno|penny|nick|astra --live`：加上佩妮看图退回的 2 行重出（`--redo hit.SW,hit.NW`），共 217 次调用全部成功，0 传输重试，5 次内容重试，花费 $2.5962，余额 4.7613 → 2.1651。
  - `tools/assets.py validate`（完整合同）：佩妮、尼克、阿斯特拉 0 错误；布鲁诺 1 个 edge_pixels（run.SW 第 1 帧翼尖，已重试 2 次）。
  - `python3 tools/pixellab.py verify`：2,527 个文件哈希一致，原件全部能对上账本。
  - `python3 tools/test_pixellab.py`、`python3 tools/test_assets.py`：全部通过。
  - `python3 tools/assets.py pack --manifest art/source/pixellab/penny/manifest.json` 后，Godot 4.8 asset_pack_smoke.gd 读取真实图集：ASSET_PACK failures=0。布鲁诺的打包被 validate 拦下（1 帧贴边）。
  - `GODOT_BIN=/opt/godot-4.8/godot python3 tools/check.py`：退出码 0，KESTREL BASELINE PASS，约 25 秒。
- **失败与恢复**：
  - 本机起初没有密钥，主机操作员按 H-10 放置后继续。
  - 假接口测试暴露两个问题，均已修复：账本编号在并发时重复；假接口自身死锁。
  - 布鲁诺第一轮 3 帧贴边，重试后剩 1 帧。
  - 佩妮 hit.SW 头发变黄，validate 查不出，看图退回后重出。
  - 阿斯特拉 idle.SW 因对锚测量带宽不一致偏 2.1 px，改测量后全部重新规范化。
- **仍待验证**：
  - 打包进游戏与真机：逐帧对齐后的 run 手感、小屏 1×/2× 可读性、显存与帧耗时；
  - 尼克脚下的多色调烘焙阴影未去除；
  - 报告第 5 节列出的画面问题待复核判定；
  - AI 视觉复核未做，本卡是人工看图。
- **下一步**：KES-C-23 打包接入战斗画面，换下几何占位。
- **合入基线**：4f4ebeb（含 K04 四人编队、K05a 1-2 弓手关、K03d 内置字体与提示音）。


### 2026-12-20 / K03d / 内置开源中文字体与合成提示音（KES-C-24）

- **字体**：
  - 新增 game/assets/fonts/：NotoSansSC-Medium.subset.ttf（google/fonts a85815a 的 NotoSansSC[wght].ttf，SHA-256 a3041811…，固定字重 500 后裁子集：ASCII、GB2312 全部 7,445 字、仓库数据与脚本里的其它字符，共 7,543 个码位，去 hinting，2,430,896 字节，SHA-256 fe653133…）、OFL.txt（授权原文）、README.md（来源、哈希、重建命令）、.import（keep，原样导出）。tools/font_subset.py 可重建（需 fonttools，不在 check.py 里跑；同一来源两次输出逐字节一致）。
  - ui_font.gd：`make(names, file)` 先读 ui.json 新增的 font_file，系统字体选择（K03c 逻辑不变）退为第一后备、Godot 默认字体最后；内置文件缺失时与 K03c 相同。battle_view 传入 font_file。
  - 导出：新增 game/export_presets.cfg（Linux 预设，include_filter 带 assets/fonts/*.txt 与 data/*.json，排除 tests/）。check.py 在 `--quit-after 4` 之后新增：复制 game/ 到临时目录 `--export-pack Linux`，在空工程里跑 game/tests/export_pack_probe.gd 挂载 .pck，核对包内字体与 OFL.txt 和仓库 SHA-256 一致、包内 ui.json 指向它、字体可读且覆盖 ui.json 全部文字（EXPORT_PACK failures=0），再 `--main-pack` 启动导出包 4 帧。无需导出模板。
- **提示音**：新增 game/data/sfx.json 与 game/src/ui/sfx.gd，运行时合成 16 位单声道 PCM，不带音频文件。damage→命中，team_damage→受伤，sunder→破盾，wave_start→波次开始，结算面板打开→胜利／失败（主动退出按失败）。同批有破盾时不放命中，命中 80 ms 内合并，8 路轮流。暂停面板新增“音效：开／关”（面板改为 [100,320,520,680]，五个按钮间距 112），关闭立即停音；BattleFlow 把开关写进 user://settings.cfg 的 [audio] sfx_on，重开流程或重建战斗场景仍为关闭；ui.json 新增 sfx_default、text.sfx_on／sfx_off。无窗口 Dummy 音频驱动下只装音不调用 play（该驱动不混音，开始的播放退出时报泄漏）。
- **测试**：
  - 新增 game/tests/k03d_av.gd（K03D_AV）：六个音逐个合成，长度、峰值（>0.05 且 ≤1）、首尾近静音、两次合成字节一致、AudioStreamWAV 格式与缓存；事件映射；命中合并（2 帧合并、5 帧再响）、破盾吞命中、关闭后无音；原地 1-1 对局出现命中、受伤、破盾、波次开始四类，胜利音，命中最小间隔 ≥5 帧；退出→失败音；设置文件：默认开、只在暂停面板生效、关闭后新流程仍关、重试仍关、再开后新流程为开、保存不丢其它段；战斗场景：8 路播放器、首个音为波次开始、关闭后 10 秒对局与退出均无音、新场景读到关闭、再开后退出放失败音且只放一次、重试清空记录。接入 check.py 与远程检查 test 步。
  - k03b_ui.gd：面板按钮含 sfx 且不重叠；新增 test_bundled_font：字体与 OFL、keep 导入存在，内置字体单独（无后备）覆盖 game/data/*.json 与 game/src/**/*.gd 里全部 458 个字符，测量中文宽度，make() 返回内置字体、后备顺序为系统选择→Godot 默认，内置缺失时退回 K03c；战斗场景用内置字体绘制；面板遍历加 sfx 一步。
  - tools/verify.py：test_ui 校验 sfx_default、font_file（TrueType 文件头）、OFL、keep；新增 test_sfx（六个音、段字段与范围、重叠段增益和 ≤1、≤12 路）。共 12 项。
  - 新增 game/tests/font_sheet.gd（取证工具，不在 check.py）：只用内置字体在 CPU 上把 ui.json 全部文字、敌人名、提示与 12 名英雄名栅格化成 PNG，并统计会变方框的字（字形号 0）。
- **已跑命令与结果**（mac-mini-2，macOS 27.0 arm64，`GODOT_BIN=/opt/godot-4.8/Godot.app/Contents/MacOS/Godot`，4.8.stable.official.6b1d9928d，Python 3.14.11）：
  - `python3 tools/check.py`：退出码 0，输出 0 处 ERROR、0 处 WARNING，verify.py 12 项 OK，SQUAD_LAB、INPUT_LAB、K02_FOLLOW、K02_REPLAY、K03_BATTLE、K03_RUNS、K03B_UI、K03B_AUTOPLAY、K03D_AV、两条 ASSET_PACK、EXPORT_PACK 均 failures=0，`--quit-after 4` 与 `--main-pack` 启动无错误，KESTREL BASELINE PASS（约 10 秒）。K03D_FONT bundled=Noto Sans SC Medium covers=458 fallback=Hiragino Sans GB。
  - 数值未变：K03a 三局与 K03b 自动对局的用时、剩余生命、金币 164、经验 20 与既有记录一致（见 check 输出）。
  - `godot --headless --path game --script res://tests/font_sheet.gd -- <png>`：49 行、687 个字形、0 个方框；图片已人工查看，全部中文正常（附在卡片上）。
  - 变异检查（临时改代码后复原）：make() 不用内置字体 → k03b_ui 3 项失败；命中不合并 → k03d_av 3 项失败；开关不写文件 → 5 项失败；视图不同步开关 → 2 项失败；导出预设去掉 OFL → EXPORT_PACK 3 项失败。
  - 失败与恢复：首版视图在无窗口下调用 play，退出时报 AudioStreamPlaybackWAV 泄漏（WARNING），改为 Dummy 驱动下不调用 play；verify 的“段增益和 ≤1”误把先后排列的音符也相加，改为只算重叠段。
- **仍待验证**：声音没有试听（无窗口、无音频设备），音色与音量是否刺耳、是否过密需在有声设备上听；cardigan-ci 上未亲自运行（覆盖检查只依赖内置字体本身，与机器无关，Linux 以远程预检为准）；mac-mini（非 -2）未运行；实体屏幕画面、Android/iOS 导出包未验证；切后台静音、分总线、其余提示音事件未做。
- **下一步**：K09a 加 Android 预设时沿用 export_presets 的 include_filter；K06a 做设置页或存档时并入 settings.cfg。
- **合入基线**：f923f76（含 K05a 1-2 弓手关，KES-C-16）。解冲突：工作流 test 步与 check.py 同时保留 K05_BATTLE、K05_RUNS 与 K03D_AV；verify.py 文案键合并；BattleFlow 同时保留关卡字段与音效设置。合入后 mac-mini-2 上 `python3 tools/check.py` 退出码 0、0 处 ERROR／WARNING，K05_BATTLE、K05_RUNS、K03D_AV、EXPORT_PACK 均 failures=0，KESTREL BASELINE PASS；内置字体覆盖字符数随 1-2 文案由 458 增至 459，无缺字；1-1 数值不变。
- **再合入基线**：b16a9de（含 K04 四人编队，KES-C-18）。解冲突：check.py 同时保留 K04 四项与 K03D_AV；BattleFlow 文件头注释与常量两边都保留（RosterState、TeamRules、SLOT_KEYS 与 SETTINGS_PATH）；K04 未改工作流，test 步仍为 K05 两项加 K03D_AV（K04 四项由 lint 步的 check.py 覆盖）。合入后 mac-mini-2 上 `python3 tools/check.py` 退出码 0、0 处 ERROR／WARNING，K04_DEFAULT、K04_SKILLS、K04_HITS、K04_TEAM、K05_BATTLE、K05_RUNS、K03D_AV、EXPORT_PACK 均 failures=0，KESTREL BASELINE PASS；内置字体覆盖字符数随 K04 文案增至 479，无缺字；1-1 数值不变。

### 2026-12-20 / K04 / 四人编队：阿斯特拉加入、战前换队、主将与援技（KES-C-18）

- **启动**：`godot --path game` 仍直接进 1-1（默认布鲁诺主将、佩妮左援、尼克右援，佩妮与尼克头像标“试用”）。打完或在暂停里退出后，结算页点“换队”：上方三格为左援、主将、右援，点一格再点另一格交换；点一格再点英雄卡放入，点格里已有的同一人清空该格；“出战”用新阵容重开 1-1，“返回”放弃修改。
- **改动**：
  - 数据：follow.json 拆成 `slots`（位置）、`heroes`（四人普攻属性，补阿斯特拉 400 / 165 / 18 / 0.70 秒）与 `team`（默认阵容）；skills.json 补齐 bruno_guard、penny_bounce_bomb、nick_arc、astra_hammer、astra_aftershock，各带 name，主将技带 tags；新增 team.json（援军上限、阵营双人效果、队旗门槛、开局拥有与借用、可选英雄）；ui.json 增换队界面布局与文字、结算页“换队”按钮（“重试”左移）。
  - 模拟：squad_sim.gd 按阵容把英雄属性放进槽位（空援军格不出人）；battle_sim.gd 接受 options.team，主将技按 kind 分派（boomerang、bounce_bomb、chain），新增援技 guard_shield、aftershock，伤害公式加连锁衰减（最后乘），临时盾改为可叠加的限时盾 + 不限时盾，金翼双人把破甲改为 4 秒、风暴双人让连锁跳距 ×1.2，result() 带 team。原有回旋盾、挂弹、补雷逻辑与 root 编号顺序未变。
  - 局外：新增 game/src/meta/team_rules.gd（校验与阵营，纯函数）与 roster_state.gd（拥有、借用、当前阵容、按 grant_id 发放英雄并清借用标志；无存档）。
  - 界面：battle_flow.gd 增 prepare 面板与模型、头像按槽位排、空格与“试用”标记；battle_view.gd 画阿斯特拉占位（靛色五边形、金肩、雷锤）、换队界面、连锁闪电、盾护光圈与“+18 盾”；battle_fx.gd 接 chain、guard_shield、余电事件。
  - 测试：k04_default.gd（基线文件在合并前的 K03 代码上录制，比较默认阵容三条脚本对局的结果与全部事件）、k04_skills.gd（13 组：槽位与属性、空援军、四人普攻、四个主将技、风暴跳距、余电及其触发条件、盾护与限时盾扣减、金翼破甲、队旗、主将技开局就绪与 4 秒冷却与无目标不放）、k04_hits.gd（fixed、penny_lead、nick_lead、astra_lead 四份命中序列回放，每份连放两遍并比对文件）、k04_team.gd（校验原因码、阵营与“当前无受益技能”、拥有与借用、换队界面合成点击全流程与各种拒绝、头像、视图绘制）。k03_runs.gd 的脚本手指移到 tests/lib/scripted_finger.gd 共用，行为不变。check.py 接入四个新测试；verify.py 改槽位与英雄校验，新增 test_team 与换队布局、文字检查（12 项）。
  - 文档：02 增“K04 实现与数据变更”，DECISIONS 记 11 条 K04。
- **已跑命令与结果**（steamdeck，Linux，`GODOT_BIN=/home/cardigan-tools/godot-4.8/Godot_v4.8-stable_linux.x86_64`，4.8.stable.official.6b1d9928d）：
  - 改前 `python3 tools/check.py`：KESTREL BASELINE PASS。
  - 改后 `python3 tools/check.py`：退出码 0，verify.py 12 项 OK，SQUAD_LAB、INPUT_LAB、K02_FOLLOW、K02_REPLAY、K03_BATTLE、K03_RUNS、K03B_UI、K03B_AUTOPLAY、K04_DEFAULT、K04_SKILLS、K04_HITS、K04_TEAM、两条 ASSET_PACK 均 failures=0，`--quit-after 4` 无错误，KESTREL BASELINE PASS，约 21 秒。新测试无 GDScript 警告。
  - 默认阵容 1-1（与合并前逐事件一致）：原地 victory 66.27 秒 266/300，走位 19.70 秒 284/300，不按下一波 55.00 秒 300/300，均 27/27、金币 164、经验 20。K02 回放 ticks=720 events=82 returns=6 kills=3 不变。
  - 命中序列（脚本手指走位，全部 victory 27/27）：fixed 布鲁诺／佩妮／尼克 18.12 秒 300/300 命中 70 次（回旋盾 10、挂弹 4、补雷 3、火药桶 2）；penny_lead 佩妮／阿斯特拉／布鲁诺 20.28 秒 300/300 命中 68 次（弹跳炸弹 5、余电 2，盾护出现）；nick_lead 尼克／佩妮／阿斯特拉 19.58 秒 300/300 命中 80 次（弧光 10、挂弹 6）；astra_lead 阿斯特拉／尼克／布鲁诺 16.62 秒 300/300 命中 69 次（雷锤 15、补雷 4，盾护出现）。
  - 变异检查（临时改代码后复原）：去掉重复编入检查 → K04_TEAM 10 项失败；去掉连锁衰减 → K04_SKILLS 2、K04_HITS 8；去掉风暴跳距 → K04_SKILLS 1；余电不看命中数 → K04_SKILLS 1；默认阵容左右援互换 → K04_DEFAULT 15；拒绝的阵容也写入 → K04_TEAM 2。盾护“每次施放一次”的标记被冷却覆盖、测不到，已删去。
  - 失败与恢复：首版技能测试把首目标放在接敌圈外（主将在圆心上方 72），改到圈内后通过；换队界面放入英雄后仍保留选中格，下一次点格会意外交换，改为放入后取消选中。
- **仍待验证**：本机没有 Xvfb，唯一的 X 显示是掌机实体屏幕，未在上面开窗口，换队界面、阿斯特拉占位与新技能特效的画面均未目视（只验证了无窗口绘制不报错）；手感、真机、帧率未测；四人强度是否平衡未评估（四套阵容脚本对局都满血通关，1-1 难度不足以区分）；“拖换槽位”“长按预览”以点选和说明文字代替；阿斯特拉 1-3 试用入口与“结束后恢复原队”、存档、酒馆发放未做；赤獠击退加成无对应技能；队旗只有文字。
- **下一步**：K05 1-2 弓手、1-3 首领与阿斯特拉试用入口；K06 存档后把拥有与借用写入档案；K08 阿斯特拉立绘样片。

### 2026-12-20 / K05a / 1-2 弓手关，处理“站着不动一样赢”（KES-C-16）

- **启动**：`godot --path game` 进 1-1，胜利后结算页点“下一关”进入 1-2「突破盾墙」；1-2 失败或胜利后点“重试”重打 1-2。
- **改动**：
  - 弓手（battle.json archer，只加在弓手上，1-1 没有弓手）：预警时画从弓手到落点的瞄准线（warn 事件带 from）；出箭时面向所瞄英雄，预警期间及之后 0.6 秒不转向；开场第一箭和此后每第三箭是蓄力齐射（1.5 秒、半径 110、伤害 30，普通箭 0.8 秒、68、15 不变），落点固定、走出圈即躲开；背后 180° 来的攻击 ×1.5，背击打断正在蓄力的齐射（不扣血，冷却重计）。生命、移速、射程等 02 表内数值未改。
  - 侧翼弓手：波次支持 extra 组，pine_02 第 2 波由“城门盾兵 ×3 + 后排弓手 ×2”改为“城门盾兵 ×3 + 两翼弓手 ×2”，总数 28、波次时间不变；未抬任何敌人血量或伤害。第 1 波仍是 1-1 的双列阵型。
  - 流程：ui.json 新增 stage_order（pine_01、pine_02）、stage_clear、result_retry_pair／result_next；胜利且有下一关时结算页并排“重试”“下一关”，失败只给“重试”，重试留在当前关；结算页第二行写“1-2 突破盾墙 · 盾墙已破”；首通奖励按关卡记录（会话内，1-2 为延时引信，效果未接入）。
  - 画面：弓手为紫色圆身，弓画在朝向一侧；瞄准线为红色虚线，齐射虚线更粗并在红圈内加金色描边。
  - 校验与文档：tools/verify.py 校验 extra 组、弓手字段（含齐射可在预警内躲开的距离估算）、其他敌人不带新字段、1-2 共 28 敌 166 金币、stage_order；docs/02 增“K05a 实现与新增字段”并改关卡表，docs/05 增“K05a 1-2 与弓手画面”，DECISIONS 记 5 条 K05a，README 补 1-2 说明。
  - 测试：新增 game/tests/k05_battle.gd（10 组：1-2 布局与两翼弓手生成、1-1 不受影响、弓手走到 320 站定与瞄准线、齐射节奏与站桩挨打、走位躲开、背击加伤与弧度、背击打断齐射、出箭转向与锁定、1-1→1-2 流程与按需显示“下一关”、视图画弓手预警）与 game/tests/k05_runs.gd（三种打法脚本对局）；k03b_autoplay.gd 加 1-1 胜利→下一关→1-2 走位局→重试→1-2 原地局→重试；k03_runs.gd 加 1-1 数值断言。均接入 tools/check.py 与远程检查 test 步。
- **脚本对局结果**（`godot --headless --path game --script res://tests/k05_runs.gd`，pine_02，同构建重复运行结果一致）。走位打法各 12 组 = 反应延迟 0／0.15／0.3 秒 × 第 2 波急速／重整 × 无装备／双翼徽记；原地不动没有输入、延迟不起作用，只跑 4 组（选择 × 装备）：

  | 打法 | 通关 | 通关率 | 胜局平均用时 | 胜局平均剩余生命 | 最差一局 | 齐射：命中／躲开（共出现） | 背击／打断 |
  |---|---|---|---|---|---|---|---|
  | 原地不动 | 0 / 4 | 0% | — | — | 4 组都在 38.78 秒全队倒下，击杀 13/28 | 28 / 0（28） | 0 / 0 |
  | 绕后（先打弓手，从背后接近弓手和举盾的盾兵，踩桶） | 12 / 12 | 100% | 25.16 秒 | 247 / 300 | 0.3 秒延迟、急速、无装备：26.35 秒、127/300 | 7 / 81（96） | 65 / 2 |
  | 撤退（有预警或被 3 人围住就往下方退，其余正面打最近的敌人） | 12 / 12 | 100% | 30.31 秒 | 252 / 300 | 0.3 秒延迟、急速、无装备：32.23 秒、149/300 | 5 / 88（98） | 13 / 0 |

  如实说明：原地不动时弓手站在接敌圈外（320 u），英雄打不到，4 组共受伤 1344 点，其中 1200 点来自弓手；原地不动在 1-2 是“打不过”，不是“慢一点”。两种走位都能通关，绕后比撤退快约 5 秒，背击多 5 倍；“打断齐射”在脚本对局里只出现 2 次（都在带双翼徽记的绕后组），是否值得保留看真机试玩。脚本手指反应完美或只加固定延迟，不代表真人通关率。
- **1-1 数值未变**：k03_runs 原地 66.27 秒 266/300、走位 19.70 秒 284/300、不按下一波 55.00 秒 300/300，金币 164、经验 20（现在为断言）；k03b_autoplay 走位 19.70 秒 284/300、原地 66.27 秒 266/300，与合并前一致。k03b_autoplay 中 1-2 走位局 22.75 秒 300/300、28/28、金币 166、经验 20、首通“延时引信”；1-2 原地局 38.78 秒失败，受伤最多“弓手 300 点”，建议“主动靠近弓手，别站桩”。
- **已跑命令与结果**：
  - `GODOT_BIN=/opt/godot-4.8/godot python3 tools/check.py`（cardigan-ci，Linux）：退出码 0；verify.py 11 项 OK，ASSET_PLAN、ASSET_PIPELINE OK，SQUAD_LAB、INPUT_LAB、K02_FOLLOW、K02_REPLAY、K03_BATTLE、K03_RUNS、K03B_UI、K03B_AUTOPLAY、K05_BATTLE、K05_RUNS、两条 ASSET_PACK 均 failures=0，`--quit-after 4` 无错误，KESTREL BASELINE PASS，约 11 秒。K02 回放签名未变。
  - 变异检查（临时改代码后复原）：齐射改成第 3 箭起、去掉背击加伤、去掉打断、出箭不转向、忽略 extra 组、不显示“下一关”、背击弧改成 360°，各被 k05_battle／k05_runs／k03b_autoplay 至少一项抓到（“不显示下一关”时 autoplay 脚本报错卡住，check.py 有 90 秒超时兜底）。
  - 失败与恢复：首版齐射放在第 3 箭，走位打法几乎在第 3 箭前清掉弓手，齐射只打到原地不动，改为开场第一箭即齐射；首版只在出箭时设朝向、没有重计转向锁，测试中残留的长锁让弓手不再转身，改为出箭同时重计 0.6 秒；瞄准线首版误画到突袭兵的直线预警上（也带 from），改为只画圆形预警。
  - Xvfb + llvmpipe 软件渲染（非实体屏幕）截图并人工查看：1-1 结算页并排“重试／下一关”、1-2 两翼弓手同时瞄准布鲁诺的齐射（粗虚线 + 金圈）与普通箭（细虚线）可区分。截图作为交付附件。
- **仍待验证**：实体屏幕与真机上瞄准线、齐射金圈是否易读；1.5 秒齐射对真人是否好躲、背击是否容易做到（脚本是完美或固定延迟的手指）；1-2 的真人通关率和用时；延时引信的效果、星章、选关未做（K05b、K06）。
- **下一步**：K05b 1-3 首领弱点、星章与选关（KES-C-17）；真机试玩 1-1、1-2 记录手感。
- **合入基线**：首次交付 fbca9cb；合并冲突修复后合入 f923f76（含 K05a 1-2 弓手关）。
- **与 K05a 合并（修复轮）**：冲突在 README、STATUS、DECISIONS、ui.json、battle_sim（破甲时长与 K05a 背击三元返回合并）、battle_flow（按关卡开局并带阵容）、battle_view、check.py、verify.py（弓手齐射可躲校验改用 `heroes` 的最低移速，仍为佩妮 370）。结算页布局保留 K05a 的“重试”／“重试 + 下一关”一行，“换队”移到下方单独一行（160,1070,400,96），结算面板加高到 900；k03b_ui 中“结算页其他位置吞掉点击”的点 (360,1050) 不落在任何按钮上。合并后 `python3 tools/check.py` 全过（含 K05_BATTLE、K05_RUNS），K04_DEFAULT 仍与合并前逐事件一致。
  - 金翼双人（默认阵容布鲁诺 + 佩妮）在 1-2 也让破甲变 4 秒：K05a 的 32 行脚本对局里，原地不动 4 组不变，绕后与撤退共 9 组数值变化（破甲次数 7→6，部分用时与剩余生命变化，例如绕后 0.30 秒／急速／双翼 25.05 秒 203/300 → 23.55 秒 273/300），全部仍胜利，两种走位通关率仍为 12/12；平均胜利用时绕后 25.16→24.95 秒、撤退 30.31→30.02 秒。这是 03 阵营规则的预期效果；K04 验收第 4 条只约束 1-1，未改 K05a 记录的原数。

### 2026-12-20 / K03c / macOS 界面字体读取失败（KES-C-10）

- **原因**：macOS 26.5 上 `OS.get_system_font_path("PingFang SC")` 解析到 /System/Library/PrivateFrameworks/FontServices.framework/Resources/Reserved/PingFangUI.ttc。这个集合的 32 个字形集只有 Apple 新的 hvgl 轮廓表，没有 glyf、CFF 或 CFF2，Godot 4.8 的 FreeType 每次绘制都报 `FreeType: Error loading font: 'unknown file format'`，k03b_ui、k03b_autoplay 和 `--quit-after 4` 因此输出 ERROR:，check.py 判失败（KES-C-9#12、V-18）。前面的 Noto、思源、微软雅黑在 mac-mini 上都不存在，所以原候选表只命中苹方。
- **改动**：
  - 新增 game/src/ui/ui_font.gd：按 ui.json `font_names` 的顺序取第一个系统能解析到文件、且文件内每个字形集都带 glyf／CFF／CFF2 的名字（只读文件头，支持 TTC 集合，WOFF 视为可读），返回只绑定这一个名字的 SystemFont，后备为 Godot 默认字体；全部不可用时直接返回 Godot 默认字体。battle_view.gd 改用它，删除原 `_make_font`。
  - game/data/ui.json 新增 `font_names`：原 7 个候选顺序不变，在苹方之后补冬青黑体简体（Hiragino Sans GB）、黑体-简（Heiti SC）、宋体-简（Songti SC），sans-serif 之前补 Arial Unicode MS。tools/verify.py 的 test_ui 校验它为非空、不重复的字符串列表。docs/05 增“K03c 界面字体”，DECISIONS 记 1 条 K03c。不内置字体文件，未改战斗规则、数值、关卡数据、.github/ 与 check.py。
  - 测试：k03b_ui.gd 新增 test_font：14 种合成字体文件头（glyf、OTTO+CFF、CFF2、Apple true、只有 hvgl、TTC 全可读／混合／全 hvgl／0 个字形集、表数越界、无表、乱码、过短、WOFF）与缺失文件的判定；本机若有 PingFangUI.ttc 则必须判为不可读；无候选时返回 Godot 默认字体且能量字；ui.json 候选里排在选中项之前的都是“解析不到或不可读”；选中的是中文字体时，ui.json 的 text、unit_names、hints 里每个字都在该字体本身里（不靠系统回退，不出方框）。
- **已跑命令与结果**：
  - mac-mini（macOS 26.5.2 arm64，`GODOT_BIN=/opt/godot-4.8/Godot.app/Contents/MacOS/Godot`，4.8.stable.official.6b1d9928d）`python3 tools/check.py`：改前退出码 1，k03b_ui 输出 407 行 ERROR（FreeType unknown file format）；改后退出码 0，输出中 0 处 ERROR，verify.py 11 项 OK，SQUAD_LAB、INPUT_LAB、K02_FOLLOW、K02_REPLAY、K03_BATTLE、K03_RUNS、K03B_UI、K03B_AUTOPLAY、两条 ASSET_PACK 均 failures=0，`--quit-after 4` 无错误，KESTREL BASELINE PASS；K03C_FONT picked=Hiragino Sans GB（/System/Library/Fonts/Hiragino Sans GB.ttc）。
  - 数值未变：K02 回放 ticks=720 events=82 returns=6 kills=3；K03a 脚本对局原地 66.27 秒 266/300、走位 19.70 秒 284/300、不按下一波 55.00 秒 300/300；K03b 自动对局 19.70 秒 284/300 与 66.27 秒 266/300，金币 164、经验 20，与 K03a／K03b 记录一致。
  - 变异检查（临时改代码后复原）：读文件头不查轮廓表 → test_font 8 项失败且重新出现 674 行 ERROR；pick 不调用可读检查 → 2 项失败（选中 PingFang SC）。
  - Linux：本机为 macOS，Linux 以本卡远程预检为准（ubuntu-latest，.github/workflows/cardigan-check.yml 六步，lint 步即 `python3 tools/check.py` 且要求 KESTREL BASELINE PASS）。提交 3a99df9（候选 342a842，基线 4a0364f，GitHub 运行 50584193737，workflow_sha 4a0364f）：install、build、test、lint、deps、e2e 六步全部 success，install 1 秒、test 9 秒、lint 11 秒，按 KES-C-3#64 口径通过；检查日志不收步骤输出，Linux 上选中的字体名未核。Linux 上第一个候选仍是 Noto Sans CJK SC，选择顺序与原 SystemFont 相同。
- **仍待验证**：mac-mini 当前会话没有图形界面，非 headless 截图未能运行，macOS 上中文实际画面未目视（以字形覆盖检查代替）；Windows、Android、iOS 与导出包的字体未验证；文件头正常但 FreeType 仍读不了的其它字体格式未覆盖。
- **下一步**：同 K03b。
- **合入基线**：4a0364f（含 K00c macOS 复测记录）。

### 2026-12-20 / K00c / macOS arm64 复测基线（KES-C-9）

- **机器**：mac-mini（Apple M4，macOS 26.5.2 / 25F84，arm64），账号 cg_kestrel。引擎用 worker 环境里的 `GODOT_BIN=/opt/godot-4.8/Godot.app/Contents/MacOS/Godot`（未覆盖，未用 PATH 里的 /opt/homebrew/bin/godot 4.7.2）；Python 3.14.7（只有 python3）。基线 b6b220e（含 K00、K00b、K01、K02、K03a、K03b）。
- **改动**：只写本条记录。未改 game/、tools/、.github/、数据与主机配置。
- **已跑命令与结果**：
  - `"$GODOT_BIN" --version`：4.8.stable.official.6b1d9928d。
  - `python3 tools/check.py`：**未通过，退出码 1，没有输出 KESTREL BASELINE PASS**（约 6 秒）。verify.py 11 项 OK，ASSET_PLAN OK，test_assets.py 26 项 OK，ASSET_PIPELINE offline validate+pack OK；SQUAD_LAB、INPUT_LAB、K02_FOLLOW、K02_REPLAY、K03_BATTLE、K03_RUNS 均 failures=0，K02 回放签名（ticks=720 events=82 returns=6）与 K03a 三局脚本对局数值和 Linux 记录逐项一致。在 k03b_ui.gd 一步停下：测试本身 K03B_UI failures=0，但输出含 407 行 `ERROR:`，check.py 见 `ERROR:` 即判失败。
  - 报错：`FreeType: Error loading font: 'unknown file format' (face_index=0..31)`，随后 `_ensure_cache_for_size` / `hb_font is null` 连锁，回溯指向 game/src/ui/battle_view.gd:47 `_make_font` 与 117 `center_label`。原因：SystemFont 候选名里本机只匹配到 “PingFang SC”，系统解析到 /System/Library/PrivateFrameworks/FontServices.framework/Resources/Reserved/PingFangUI.ttc（32 个字面），Godot 4.8 的 FreeType 读不了这个文件（一次性脚本 `FontFile.load_dynamic_font` 返回 0 但字高 0）。同一脚本下 Hiragino Sans GB、Heiti SC（STHeiti Light.ttc）、Songti SC、Arial Unicode MS 均可正常读取（字高 17～23）。
  - check.py 停下后的余下步骤逐条手动跑（同一 GODOT_BIN，仅供参考，不代替 check.py）：k03b_autoplay.gd K03B_AUTOPLAY failures=0、退出码 0，走位局 19.70 秒 284/300、原地局 66.27 秒 266/300，与 Linux 一致，但含 1067 行同类字体 `ERROR:`；pixel、render 两路 asset_pack_smoke.gd 均 ASSET_PACK failures=0 且无 `ERROR:`；`--headless --path game --quit-after 4` 退出码 0，含 322 行同类字体 `ERROR:`。
- **结论**：macOS arm64 上模拟、战斗规则、资产管线与界面逻辑测试结果与 Linux 一致；唯一差异是 1-1 主场景的系统字体解析，导致基线检查不通过。按本卡范围未改游戏代码。
- **仍待验证**：macOS 上 1-1 实际显示的中文是否缺字（无窗口，未观察画面）；字体修复（例如候选名把 Hiragino Sans GB / Heiti SC 排在 PingFang SC 前、读取失败时跳过，或随包附带字体）需另开卡并补 macOS 回归；远程预检在 Linux 上跑，不覆盖本差异。
- **下一步**：另开卡修 macOS 字体解析后在 mac-mini 复跑 `python3 tools/check.py` 到 KESTREL BASELINE PASS；其余按原计划 K04 / K05。

### 2026-12-20 / K00b / 检查工作流 Godot 下载重试（KES-C-7）

- **改动**：.github/workflows/cardigan-check.yml 的 install 步下载参数由 `curl -fsSL --retry 3` 改为 `curl -fsSL --retry 5 --retry-all-errors --retry-delay 3 --connect-timeout 30`，使连接中断、HTTP/2 流中断（退出码 92）等网络错误也会重试。SHA-512 校验值与校验逻辑、全部步骤名称与顺序（含 Setup Node）、permissions、固定版本 action、persist-credentials 均未改。未改玩法、数据和 tools/。
- **已跑命令与结果**：
  - 本地模拟（一次性脚本，按工作流原文提取 install 步，指向本机故意中断连接的服务）：前 2 次连接重置后第 3 次成功并写入 GODOT_BIN；每次都中断时共请求 6 次后以退出码 56 失败且不写 GODOT_BIN；校验值被篡改时 sha512sum 失败且不写 GODOT_BIN；重试后成功但校验值被篡改仍失败；旧参数遇 1 次中断即失败（对照）。
  - `GODOT_BIN=/srv/cardigan-agent/tools/godot-4.8/godot python3 tools/check.py`：KESTREL BASELINE PASS。
- **仍待验证**：HTTP/2 流中断未在本地复现（本地服务为 HTTP/1.1，以连接重置代替；--retry-all-errors 对任何传输错误生效）；远程 install 实际耗时与日志以远程预检为准。
- **下一步**：同上，K01 → K02 → K03。

### 2026-12-20 / K00 / 导入起步包并接通真实检查

- **改动**：起步包 v1.0（Project_Kestrel_Claude_Code_v1.0.zip 解压后的 Kestrel/）原样导入仓库根目录；4 张参考图逐字节一致（SHA-256 已核对）。根目录 README.md 由起步包版本替换（原文件只有标题）。保留 .github/workflows/cardigan-check.yml，并把其中 install / build / test / lint / deps / e2e 六步换成真实检查：install 下载 Godot 4.8 stable 官方 Linux 包并按发布页 SHA-512 校验；build 打印 Python 与 Godot 版本；test 跑 tools/verify.py、smoke.gd、input_smoke.gd；lint 跑 tools/check.py 并要求输出 KESTREL BASELINE PASS；deps 要求 Godot 版本为 4.8.stable；e2e 跑 --quit-after 4。Godot 步骤输出含 `ERROR:` 或缺少 `failures=0` 标记即失败。未改玩法和数据。
- **已跑命令与结果**：
  - `GODOT_BIN=/srv/cardigan-agent/tools/godot-4.8/godot python3 tools/check.py`：退出码 0，verify.py 7 项 OK、ASSET_PLAN offline preflight OK、Godot 4.8.stable.official.6b1d9928d、SQUAD_LAB failures=0、INPUT_LAB failures=0、--quit-after 4 无错误，最后输出 KESTREL BASELINE PASS，与 verification.txt 一致。
  - 本地按工作流六步脚本逐步模拟（从 GitHub 下载官方 4.8 包并校验 SHA-512）：六步全部退出码 0。
  - 反向验证：用假 Godot 输出 `failures=1`、`SCRIPT ERROR:` 和 4.7.2 版本号，test、lint、deps、e2e 四步均失败。
  - 按下、取消、暂停、重开由 input_smoke.gd 无窗口合成输入覆盖并通过；已对照 reference/01_follow_squad.png 的跟随圈布局。
- **环境差异**：接手机 PATH 中的 godot 为 4.7.2，未使用，检查一律经 GODOT_BIN 指定 4.8；本机只有 python3（3.14），按 CLAUDE.md 替换命令名；远程检查使用 ubuntu-latest 自带 python3。
- **仍待验证**：远程检查首次实跑结果以合并检查为准；实体屏幕显示、真机手感与帧率未观察（无窗口环境）。
- **下一步**：K01 资产管线离线部分（KES-C-3），K02 跟随模拟与视图分离（KES-C-4）。

### 2026-12-20 / K02 / 跟随模拟与视图分离（KES-C-4）

- **改动**：
  - 新增 game/src/battle/：squad_sim.gd（RefCounted 模拟，整数 tick_count，step() 固定一步，advance(秒) 累加为整帧；事件队列 events/drain_events，事件含 tick、type、hero、target）、rally_input.gd（首指归属、第二指不接管、松手/取消、暂停清指针、上移或直接模式、录制）、ground.gd（投影与集结点内缩裁剪）、replay.gd（回放读写与播放）。
  - 规则补齐：分离 34 u／单步 4 u／归队者不被推；锁定缓冲 R..R+16 最多 15 帧；新目标只从 R 内选，同距按实体 ID；强制归队 >224 进入、≤96 解除，归队期间不选敌不出手，命中帧前进入归队取消前摇；近战进射程停步，远程在射程内回槽；脚点按 edge_margin 裁剪。
  - src/sim.gd 改为兼容外壳（tick/aim/stop/screen/rays/t 不变，射线只由 attack_hit 事件生成）；lab.gd 只负责绘制与把触摸交给 rally_input，暂停按钮持指时也优先；白点虚线按 goal_line_min 24 u 才画；F9 重开并录制，再按 F9 存到 user://replays/。
  - follow.json 新增字段（见 02 节“K02 实现与 follow.json 字段”），verify.py 新增 test_follow 校验；DECISIONS.md 记 6 条 K02 决策。
  - 新增测试 game/tests/k02_follow.gd（12 组：帧换算与冷却节奏、确定性、不同帧率等价、IN-01、IN-02、IN-03 跟随与暂停、COM-01、强制归队取消、锁定缓冲、同距排序、分离）和 game/tests/k02_replay.gd + tests/replays/reverse_drag.json（720 帧反向急拖，含上拖接敌、急速折返、右边缘与左边缘横甩），接入 tools/check.py 与远程检查 test 步。
- **已跑命令与结果**：
  - `GODOT_BIN=/srv/cardigan-agent/tools/godot-4.8/godot python3 tools/check.py`：退出码 0；verify.py 8 项 OK，ASSET_PLAN OK，SQUAD_LAB、INPUT_LAB、K02_FOLLOW、K02_REPLAY 均 failures=0，--quit-after 4 无错误，KESTREL BASELINE PASS。原 smoke.gd、input_smoke.gd 未改动。
  - 回放：`godot --headless --path game --script res://tests/k02_replay.gd` 输出 ticks=720 events=82 returns=6；重新录制用 `-- --record`。
  - 变异检查（临时改代码后复原）：锁定缓冲多 1 帧、去掉分离单步上限、单阈值归队、归队中仍选敌，各至少被一个测试抓到；“归队中仍出手”的守卫与清目标重复，单独去掉不改变行为。
  - 失败与恢复：首次把投影模块命名为 Projection 与 Godot 内建类型冲突，解析失败导致无窗口进程不退出（check.py 有 90 秒超时兜底），改名 ground.gd 后恢复；回放首版脚本英雄全在追怪、未触发归队，改为“上拖接敌停留→急速折返并按住”后触发 6 次。
  - Xvfb + Mesa llvmpipe 下实跑 squad_lab 并截图 150 帧：集结圈、白点、三名英雄、假目标与 HUD 正常绘制（仅软件渲染，非实体屏幕）。
- **仍待验证**：实体屏幕与真机手感、帧率；前摇 0.1 秒、锁定缓冲和分离参数的手感；回放签名在远程检查平台上是否与本机一致（以预检结果为准）。受阻 0.5 秒寻路、八向朝向未做（M1 只在边缘阻挡）。follow.json 的属性与槽位尚未拆开、未补阿斯特拉（07 要求，留给 K04）。
- **下一步**：K03 1-1 战斗规则（KES-C-5），在 squad_sim 上接 battle.json 的敌人、伤害与波次。

### 2026-12-20 / K03a / 1-1 战斗规则（模拟层，KES-C-5）

- **改动**：
  - 新增 game/src/battle/battle_sim.gd（继承 squad_sim.gd，整数帧 RefCounted，不读渲染与时钟）与 battle_content.gd（读取 game/data、按 guard→goblin→archer→runner→ogre 顺序展开 lanes／flanks／gate／boss 阵型）。
  - 规则：敌人锁最近英雄、进 reach 站定预警、落点固定、结算看脚点、冷却从结算起算；哥布林半径 55、盾兵半径 70 且正面 120° 承伤 30%、朝向锁 1.2 秒；突袭兵 190×60 直线预警后冲锋、整次只扣一次、撞边停；火药桶脚点 55 或友方扫掠点燃，0.3 秒后半径 165 对敌 70 并破甲，可连锁；破甲 3 秒，破甲那一击全额、之后 ×1.15；布鲁诺回旋盾 4 秒（开局就绪，优先圈内盾兵，去回各 0.3 秒，回程无视正面并破甲；装双翼时回程两道窄盾各 75%，同一目标至多一道）；佩妮挂弹（主将普攻第 3 次命中落点，0.5 秒后半径 90 炸 22，冷却 3 秒）；尼克补雷（主将直接破甲时对目标与其 130 内最近一人各 18，冷却 2 秒；本波无盾兵时每 6 秒对主将目标补 18）；援助结果不再触发援助；共用 300 生命，临时盾先扣，同一敌方攻击按 attack_id 只扣一次；生成点离英雄不足 100 u 先 0.8 秒安全预警；第 2 波清空暂停二选一（急速 ×0.85／重整 +25% 生命 +25 盾），未选不走帧；“下一波”按钮逻辑；90 秒时限；胜利优先于同帧的全灭与到时；金币按 kill／wave／win 分条去重记账。
  - 数据：新增 game/data/skills.json（三项技能按 skill_id 配置）；battle.json 补敌人形状、盾兵与生成规则、波间选择参数、火药桶触发距离；progression.json 补 damage_per_level、star_damage。tools/verify.py 新增 test_battle_rules、test_stage_reward（27 敌 → 164 金币、20 经验）。docs/02_combat.md 增“K03a 实现与新增字段”，docs/DECISIONS.md 记 14 条 K03 决策。
  - 测试：game/tests/k03_battle.gd（24 组：关卡与阵型、哥布林、盾兵朝向、突袭兵冲锋与撞边、火药桶连锁与技能点燃、三人普攻与事件字段、等级系数、COM-02 正面／背面／回程、补雷不递归、COM-02 双翼、挂弹、无盾补雷、COM-03、临时盾、COM-05、波间选择、时限、下一波、生成安全、暂停、奖励与确定性、失败保留奖励）；game/tests/k03_runs.gd（脚本对局）。两者接入 tools/check.py 与远程检查 test 步。
- **脚本对局结果**（`godot --headless --path game --script res://tests/k03_runs.gd`，pine_01，无装备天赋，第 2 波都选“重整”，同构建重复运行结果一致）：

  | 对局 | 结果 | 用时 | 剩余生命 | 受伤（盾后） | 被击中／躲开 | 火药桶 | 破甲／补雷／挂弹 |
  |---|---|---|---|---|---|---|---|
  | 原地不动（全程无输入） | 通关 | 66.27 秒 | 266 / 300 | 49 | 7 / 0 | 未点燃 | 3 / 4 / 5 |
  | 主动走位（接敌、躲红区、绕盾、踩桶、按“下一波”） | 通关 | 19.70 秒 | 284 / 300 | 16 | 5 / 8 | 点燃 1 次 | 4 / 2 / 4 |
  | 主动走位，不按“下一波” | 通关 | 55.00 秒 | 300 / 300 | 0 | 2 / 7（2 次被重整护盾吸收） | 点燃 1 次 | 4 / 3 / 3 |

  如实说明：原地不动也能在 66 秒、剩 89% 生命通关，属于 08 节“站着不动一样赢”的危险信号；主动走位的用时优势大半来自“下一波”按钮，不按时缩短约 17%（66.27 → 55.00 秒），未达到 20% 的目标。没有调数值，留给 K03b 实际手感后与 K05 弓手一起处理。重整回血会把生命补回上限，剩余生命差距因此被压小。
- **已跑命令与结果**：
  - `GODOT_BIN=/srv/cardigan-agent/tools/godot-4.8/godot python3 tools/check.py`：退出码 0；verify.py 10 项 OK，ASSET_PLAN OK，SQUAD_LAB、INPUT_LAB、K02_FOLLOW、K02_REPLAY、K03_BATTLE、K03_RUNS 均 failures=0，--quit-after 4 无错误，KESTREL BASELINE PASS。K02 回放签名未变（ticks=720 events=82 returns=6）。
  - 耗时：k03_battle 1.6 秒，k03_runs 1.2 秒（check.py 单项超时 90 秒）。
  - 变异检查（临时改代码后复原）：胜负判定顺序对调、去掉敌方攻击去重、双翼两道不共用命中集合、去掉正面减伤、去掉英雄靠近点桶、佩妮把技能命中也计数，各至少被一个测试抓到；“援助结果再派发援助”因援助命中本身不带主将标记、且尼克 2 秒冷却兜底，单独去掉不改变行为，另补“补雷击破第二名盾兵不再补雷”用例。
  - 失败与恢复：首版 GDScript 两处类型推断报错（解析失败时无窗口进程不退出，用 timeout 兜底）后改为显式类型；首轮 10 项失败均为用例布置（回旋盾目标须在集结圈内、双翼两道中线本来留空、急速观察窗口太短、闪避用例中布鲁诺仍在追敌、低血失败局被重整救回），另修一处实现：回旋盾发射当帧不前进，去回程正好各 18 帧。
- **仍待验证**：画面、手感、真机帧率都没有（本卡只有逻辑）。预警时长与冲锋速度是否可读、盾兵绕后窗口是否合适、原地挂机是否过易，需 K03b 接上画面后实测。装备掉落（每波 30%）、首通以外的局外入账、存档未做（K06）。弓手、食人魔只有数值与形状。主将换人、佩妮／尼克主将技能、布鲁诺援助未实现（K04）。
- **下一步**：K03b 1-1 可玩切片（KES-C-6）：战斗场景读取 battle_sim 状态与事件，画预警、HUD、波间选择、结算与重试。

### 2026-12-20 / K01 / 资产管线离线部分（KES-C-3）

- **改动**：
  - 新增 art/contract.json，集中 06 角色资产合同（八向行序 S、SW、W、NW、N、NE、E、SE，五动作帧数与帧率，脚点 0.5,0.82，留边 2 px，attack 第 4 帧接触点，帧文件命名）。plan 改为读取它，输出与改动前逐字节一致。
  - tools/assets.py 新增 `validate --manifest`、`pack --manifest [--out]`、`synth`；`generate` 默认 dry-run，`--live` 在无供应商时拒绝。全部只用标准库（新增 tools/pngio.py 读写 PNG），不联网、不读凭据，报告均带 `provider_requests: 0`。
  - validate 检出尺寸不符、全透明帧、贴边像素、缺帧／缺行／缺动作、ID 格式与重复、朝向顺序、帧文件名与槽位不符、重复文件与像素重复、非 RGBA／损坏 PNG、帧数帧率循环接触帧锚点留边与合同不符；每条错误给出文件、字段路径（如 `assets[2].rows[1].frames[3]`）与代码，失败退出码 1。
  - pack 先校验，失败不写文件；通过后每动作一张图集（列帧、行朝向）与 `<hero>.<route>.anim.json`（行序、格尺寸、pivot、帧率、循环、时长、contact_frame 4 与 contact_time_s、哈希、`review: pending`），默认写到不入库的 art/work/pack/。
  - 新增 game/src/anim_atlas.gd（表现层读取元数据：格矩形、按时间取帧、接触时间、朝向向量转八向行）和 game/tests/asset_pack_smoke.gd（真实 GDScript 测试，加载 pack 产出的 PNG 图集逐格检查）。
  - tools/check.py 接入 test_assets.py 与 pixel、render 两条路线的 synth → validate → pack → Godot 读取，临时目录用完即删。docs/06、DECISIONS、README 同步。
- **已跑命令与结果**：
  - `python3 tools/test_assets.py`：26 项全部通过（PNG 五种滤波往返、截断与 CRC 损坏、各类错误定位、pack 图集逐像素与留边、CLI 默认 dry-run 与 --live 拒绝、退出码）。人为关掉全透明检查后对应测试失败，已恢复。
  - `GODOT_BIN=/srv/cardigan-agent/tools/godot-4.8/godot python3 tools/check.py`：退出码 0，输出 ASSET_PIPELINE offline validate+pack OK、两条路线 ASSET_PACK failures=0、SQUAD_LAB / INPUT_LAB failures=0，最后 KESTREL BASELINE PASS，约 15 秒。
  - 反向：asset_pack_smoke.gd 不带路径时 failures=1；把元数据 S/N 行号互换后 failures=16。
  - 已查看 synth 生成的 attack 与 down 图集：八行朝向、左手盾、第 4 帧接触亮点符合合同。
- **未测（标明未测，不得视为通过）**：真实 AI 供应商调用、授权与成本核算（无凭据、未授权，未发生任何外部请求或费用）；真实样品画质、身份一致性与 AI 视觉复核（八向接触表、动画循环）；96 px 基准下脚点漂移 ≤2 px 与武器截断的自动判定（目前只查贴边像素）；渲染路线真实 Blender 输出；图集在真机上的显示与性能；art/benchmark.csv 两行仍为 not_run。
- **下一步**：K03b 1-1 可玩切片（KES-C-6）。拿到授权与样品后用 validate / pack 补跑 M0，并补脚点漂移检查。
- **合入基线**：9027586（含 K02、K03a）。check.py 同时跑 K02、K03a 的 Godot 测试与 K01 测试。

### 2026-12-20 / K03b / 1-1 可玩切片（画面与流程，KES-C-6）

- **启动**：`godot --path game`（Windows 用 `& $env:GODOT_BIN --path game`，或项目管理器导入 game/project.godot 后按 F5）直接进入 1-1「冲出营道」。鼠标左键或单指按住战区拖动集结点；右上暂停；Esc／设备返回键只退一层。跟随实验：`godot --path game res://squad_lab.tscn`。
- **改动**：
  - 主场景改为 game/scenes/battle.tscn（project.godot 的 run/main_scene，工程名改为 Kestrel）。squad_lab.tscn、lab.gd、sim.gd 未改，仍是跟随回归场景，smoke 与 input_smoke 照旧通过。
  - 新增 game/src/ui/：battle_flow.gd（无 Node 流程层：一局 BattleSim + RallyInput、面板状态与触摸分派、HUD／头像／二选一／结算模型）、battle_view.gd（Node2D，只画状态与事件、转发鼠标与触摸）、battle_fx.gd（由事件生成的闪白、伤害数字、射线、补雷、爆炸、金币、躲开，按模拟帧计龄，暂停即冻结）、shapes.gd（地面圆投影成椭圆、冲锋线框、红斜纹裁剪、盾弧）。战斗规则一行未改。
  - 画面：几何占位区分三名英雄（布鲁诺蓝方块持金盾、佩妮橙圆带炸弹、尼克青菱形带闪电，写 B/P/N）、三类敌人（哥布林黄绿圆带刀、盾兵六边形加朝向红盾弧、突袭兵橙三角指向冲锋方向）、火药桶、白色集结点与薄荷接敌圈（四刻度、静止 0.8 秒变暗、拖动时画虚线与落点）。敌方预警为危险底色 + 45° 红斜纹 + 进度填充 + 红描边，绘制顺序在接敌圈之上；生成安全预警用黄色进度环。
  - 界面：顶部波次进度（四段）、共用生命条与临时护盾、倒计时、暂停按钮；暂停面板（继续、指尖上移／直控、重试、退出，重试与退出需确认，确认框写“按失败结算，保留金币 N”）；底部三头像（佩妮、布鲁诺、尼克）冷却环与佩妮挂弹进度点；清场后出现“下一波”；第 2 波清空弹出二选一面板（文字数值取自 battle.json）。所有面板拦截触摸并清指针。结算页显示胜负、原因、用时、剩余生命、击杀，奖励预览（金币、经验、首通奖励），失败时写受伤最多的敌人和一句建议；“重试”重新开局。
  - 数据：新增 game/data/ui.json（启动关卡、布局、特效时长、界面文字、敌人名称与失败建议），tools/verify.py 新增 test_ui；docs/05 增“K03b 实现与 ui.json”，docs/DECISIONS.md 记 12 条 K03b 决策；README 更新启动说明。
  - 测试：game/tests/k03b_ui.gd（14 组：开局 HUD、布局边界与 96 px 按钮、暂停拦截与持指时暂停优先、返回键与失焦、指尖模式切换、二选一拦截与清指针、退出确认与保留金币、重试确认、HP／时限失败建议、头像冷却与被动进度、下一波按钮、特效合并与过期、斜纹裁剪与 45°、视图层级与各面板绘制）；game/tests/k03b_autoplay.gd（加载主场景，只用合成触摸：手指 0 拖动、手指 1 点按钮，从开局打到结算，面板上点“重整”、点“下一波”，结算后点“重试”再原地不动打一局）。两者接入 tools/check.py 与远程检查 test 步。
- **已跑命令与结果**：
  - `GODOT_BIN=/srv/cardigan-agent/tools/godot-4.8/godot python3 tools/check.py`：退出码 0；verify.py 11 项 OK（含 test_ui），ASSET_PLAN OK，SQUAD_LAB、INPUT_LAB、K02_FOLLOW、K02_REPLAY、K03_BATTLE、K03_RUNS、K03B_UI、K03B_AUTOPLAY 均 failures=0，`--quit-after 4`（现为 1-1 主场景）无错误，KESTREL BASELINE PASS。K02 回放签名与 K03a 脚本对局数值未变。
  - 无窗口自动对局（经屏幕坐标与合成触摸）：走位局 victory 19.70 秒、剩余 284/300、27/27、金币 164、经验 20、首通“双翼徽记”，按下一波 3 次；重试后原地局 victory 66.27 秒、266/300、无首通。与 K03a 直接驱动模拟的结果逐项一致，说明屏幕坐标、上移 96 与触摸分派没有改变战斗。
  - 变异检查（临时改代码后复原）：接敌圈画在斜纹之后、二选一面板不拦截、二选一不清指针、结算“重试”失效、首通每局都给、去掉暂停按钮，各被至少一个测试抓到。
  - Xvfb + Mesa llvmpipe（软件渲染，非实体屏幕）下 `godot --path game --resolution 720x1280 --script res://tests/k03b_autoplay.gd -- --shots <目录>` 截取战斗中、暂停、二选一、结算各帧并人工查看：预警斜纹在圈上、HUD 与面板布局正常、中文字体正常（本机 Noto Sans CJK）。截图作为交付附件。
  - 失败与恢复：首版护盾文字写在生命文字后面，与血条重叠，改为画在血条内右侧；首版测试把“战区按下”的点放在结算页“重试”按钮上，改点后通过。
- **仍待验证**：实体屏幕显示、真机手感（拖动跟手、上移 96 是否合适、按钮大小）、画面观感（几何占位是否易读、斜纹是否遮挡单位）、真机与低端机帧率均未实测；渲染未插值，高刷屏表现未知；导出包与无中文字体设备的文字显示未验证；无声音。站着不动仍能 66 秒剩 89% 生命通关（K03a 已记录），未调数值。
- **下一步**：真机或实体屏幕试玩 1-1，记录手感与可读性；K04 编队与四人主将援技、K05 1-2 弓手与 1-3 首领（同时处理“站着不动一样赢”）；K01 拿到授权与样品后补跑 M0。
- **合入基线**：68d3737（含 K01 资产管线离线部分）。合入后 check.py 同时跑 K01、K02、K03a、K03b 全部测试。

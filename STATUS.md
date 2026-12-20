# 当前快照 · 交接日 2026-12-20

K00 已在接手环境复测通过，K02 跟随模拟与视图分离已交付待审（见下方续作记录），尚未完成 M0。下一步 **K01 离线校验（KES-C-3）→ K03**。工作项定义见 docs/08_delivery.md。

| 状态 | 范围 |
|---|---|
| 已运行 | Godot 4.8 stable 无窗口启动、模拟跟随与合成输入测试，Python 数据及概率参考测试，两个资产计划 dry-run。记录见 verification.txt。 |
| 仅作实验 | 720×1280 的 B/P/N 三人物理位置与射程、触摸取消、自动接敌、归队、暂停与重开。角色无正式动画，24 个目标没有伤害，停着也能清场。 |
| 已运行（K02） | 60 Hz 整数帧模拟模块 game/src/battle/，分离、触摸取消、锁定缓冲、强制归队取消前摇；IN-01、IN-02、IN-03、COM-01 无窗口测试与反向急拖回放回归。 |
| 待开发 | K01 真实资产验证、K03 首关。完整战斗、关卡、经济、酒馆、存档、音频、支付均未接入运行时。 |
| 未验证 | 实体屏幕显示、Android / iOS 包、真机手感、低端机性能、资产成本、AI 供应商与立绘插件、留存与收入。 |

续作记录格式：日期 / 任务 ID / 改动 / 已跑命令与结果 / 仍待验证 / 下一步。禁止把设计目标当作已完成项。

## 续作记录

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

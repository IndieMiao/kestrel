# 当前快照 · 交接日 2026-12-20

K00 已在接手环境复测通过，K01 离线部分已交付（validate / pack / 占位图集，见下方续作记录），尚未完成 M0。下一步 **K02 → K03**；K01 真实供应商部分待授权。工作项定义见 docs/08_delivery.md。

| 状态 | 范围 |
|---|---|
| 已运行 | Godot 4.8 stable 无窗口启动、模拟跟随与合成输入测试，Python 数据及概率参考测试，两个资产计划 dry-run。记录见 verification.txt。K01：资产清单校验、图集打包、程序占位图集、Godot 读取图集与动画元数据（tools/test_assets.py、game/tests/asset_pack_smoke.gd）。 |
| 仅作实验 | 720×1280 的 B/P/N 三人物理位置与射程、触摸取消、自动接敌、归队、暂停与重开。角色无正式动画，24 个目标没有伤害，停着也能清场。 |
| 待开发 | K01 真实供应商生成与 AI 视觉复核、K02 完整跟随与锁定、K03 首关。完整战斗、关卡、经济、酒馆、存档、音频、支付均未接入运行时。 |
| 未验证 | 实体屏幕显示、Android / iOS 包、真机手感、低端机性能、资产成本、AI 供应商与立绘插件、真实样品画质、留存与收入。 |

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
- **下一步**：K02 跟随模拟与视图分离（KES-C-4）。拿到授权与样品后用 validate / pack 补跑 M0，并补脚点漂移检查。

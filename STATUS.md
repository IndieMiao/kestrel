# 当前快照 · 交接日 2026-12-20

K00 已在接手环境复测通过（见下方续作记录），尚未完成 M0。下一步 **K01 离线校验 → K02 → K03**。工作项定义见 docs/08_delivery.md。

| 状态 | 范围 |
|---|---|
| 已运行 | Godot 4.8 stable 无窗口启动、模拟跟随与合成输入测试，Python 数据及概率参考测试，两个资产计划 dry-run。记录见 verification.txt。 |
| 仅作实验 | 720×1280 的 B/P/N 三人物理位置与射程、触摸取消、自动接敌、归队、暂停与重开。角色无正式动画，24 个目标没有伤害，停着也能清场。 |
| 待开发 | K01 真实资产验证、K02 完整跟随与锁定、K03 首关。完整战斗、关卡、经济、酒馆、存档、音频、支付均未接入运行时。 |
| 未验证 | 实体屏幕显示、Android / iOS 包、真机手感、低端机性能、资产成本、AI 供应商与立绘插件、留存与收入。 |

续作记录格式：日期 / 任务 ID / 改动 / 已跑命令与结果 / 仍待验证 / 下一步。禁止把设计目标当作已完成项。

## 续作记录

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

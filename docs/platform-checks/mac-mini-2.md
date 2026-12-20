# mac-mini-2 平台复测记录

各机器的复测记录分文件存放，不写 STATUS.md，避免并行复测卡互相冲突。

## 2026-12-20 / K00e / 复测当前 main 基线（KES-C-13）

- **日期**：2026-12-20（UTC+8；本机时区 -0800，本地为 2026-12-19 21:4x）。
- **机器**：mac-mini-2（Apple M5 Pro，64 GB，macOS 27.0 / 26A425，arm64），账号 cg_kestrel，后台会话无图形界面。
- **引擎**：worker 环境里的 `GODOT_BIN=/opt/godot-4.8/Godot.app/Contents/MacOS/Godot`，未覆盖；PATH 里没有 `godot`。`"$GODOT_BIN" --version` 输出 `4.8.stable.official.6b1d9928d`。Python 3.14.11（只有 python3）。
- **基线**：main bddc8b6（含 K00、K00b、K00c、K01 离线部分、K02、K03a、K03b、K03c）。
- **改动**：只新增本文件。未改 game/、tools/、.github/、STATUS.md、数据与主机配置。

### 已跑命令与结果

- `"$GODOT_BIN" --version`：`4.8.stable.official.6b1d9928d`，以 4.8.stable 开头。
- `python3 tools/check.py`：**通过，退出码 0，末行 KESTREL BASELINE PASS**（约 8 秒）。
  - 输出中 `ERROR:` 0 处、`WARNING:` 0 处，**没有字体相关的 ERROR:**（KES-C-9 在 mac-mini 上见到的 `FreeType: Error loading font: 'unknown file format'` 未出现）。
  - verify.py 11 项 OK，ASSET_PLAN offline preflight OK；test_assets.py 26 项 OK，ASSET_PIPELINE offline validate+pack OK。
  - SQUAD_LAB、INPUT_LAB、K02_FOLLOW、K02_REPLAY、K03_BATTLE、K03_RUNS、K03B_UI、K03B_AUTOPLAY、pixel 与 render 两路 ASSET_PACK 均 failures=0；`--headless --path game --quit-after 4` 无错误输出。
  - 数值与已有记录一致：K02 回放 ticks=720 events=82 returns=6 kills=3；K03a 脚本对局原地 66.27 秒 266/300、走位 19.70 秒 284/300、不按下一波 55.00 秒 300/300；K03b 自动对局 19.70 秒 284/300 与 66.27 秒 266/300，金币 164、经验 20。
  - 字体：`K03C_FONT picked=Hiragino Sans GB path=/System/Library/Fonts/Hiragino Sans GB.ttc`，与 mac-mini（macOS 26.5.2）上 K03c 的结果相同。
- 一次性探针（临时脚本，未入库，仅供参考）：macOS 27.0 上 `OS.get_system_font_path("PingFang SC")` 仍解析到 /System/Library/PrivateFrameworks/FontServices.framework/Resources/Reserved/PingFangUI.ttc，`ui_font.gd` 判为不可读并跳过；Hiragino Sans GB、Heiti SC（STHeiti Light.ttc）判为可读。即 KES-C-10 的跳过逻辑在第二台 Mac、新一版系统上同样生效。

### 结论

mac-mini-2 上当前 main 基线检查通过；KES-C-10 的 macOS 字体修复在第二台 Mac（macOS 27.0）上复测有效。本卡未修改游戏代码。

### 仍待验证

- 后台会话无窗口，未运行非 headless 画面；macOS 上 1-1 中文实际显示未目视（以 k03b_ui 的字形覆盖检查代替）。
- Linux 以本卡远程预检为准，口径见 KES-C-3#64。
- Windows、Android、iOS 与导出包的字体与运行未验证；真机手感、帧率未验证。

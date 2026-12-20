# cardigan-ci 平台复测记录

## 2026-12-20 · K00f 基线复测（KES-C-14）

- 执行人：赵云（A-30，Run R-124）
- 机器：cardigan-ci，Ubuntu 24.04.5 LTS，Linux 7.0.0-42-generic x86_64，12 核，Python 3.12.3
- 引擎：worker 环境自带 `GODOT_BIN=/opt/godot-4.8/godot`（未 export 覆盖），`"$GODOT_BIN" --version` 输出 `4.8.stable.official.6b1d9928d`
- 被测代码：main `bddc8b6`（Merge C-10/W-24 delivery D-20），未改游戏代码、数据和工具脚本

### 已跑命令与结果

| 命令 | 结果 |
| --- | --- |
| `"$GODOT_BIN" --version` | `4.8.stable.official.6b1d9928d` |
| `python3 tools/check.py` | 退出码 0，输出中 0 处 `ERROR`，末行 `KESTREL BASELINE PASS` |

`tools/check.py` 各步：

- `tools/verify.py`：11 项 OK；资产计划离线预检 `ASSET_PLAN offline preflight OK`
- `tools/test_assets.py`：26 项 OK；pixel、render 两条路线 synth → validate → pack 无警告，`ASSET_PIPELINE offline validate+pack OK`
- Godot 无头测试全部 `failures=0`：SQUAD_LAB、INPUT_LAB、K02_FOLLOW、K02_REPLAY、K03_BATTLE、K03_RUNS、K03B_UI、K03B_AUTOPLAY，两条 ASSET_PACK（pixel、render）
- `--headless --path game --quit-after 4` 无错误
- K03_RUNS 战报：still 66.27s 胜、active 19.70s 胜、active_no_call 55.00s 胜，三条均 kills=27/27，与其它机器记录一致

### 观察

- K03C_FONT 在本机输出 `no Chinese glyphs in sans-serif`，选中 `/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf`。本机装有 `DroidSansFallbackFull.ttf`（`fc-list :lang=zh` 可见），但字体选择没有选中它；测试不以此判失败。无头运行看不到画面，中文是否显示为方框未核。

### 仍待验证

- 本机界面中文字形的实际显示（需有画面的运行，或在本机字体选择里核对是否应选中 Droid Sans Fallback；属游戏代码改动，不在本卡范围）
- 画面、手感、帧率：无头运行无法观察，未测
- 远程预检结果以卡片 KES-C-14 上的预检记录为准

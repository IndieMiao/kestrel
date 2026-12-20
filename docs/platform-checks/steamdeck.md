# steamdeck 基线复测（K00d · KES-C-12）

- 日期：2026-12-20
- 执行人：孙悟空（A-28，Run R-133）
- 被测提交：`bddc8b640e7f27b6e3f5ea7f3ec9ece2f48ad987`（当时的 origin/main，Merge C-10/W-24 delivery D-20）
- 结论：**KESTREL BASELINE PASS**，`tools/check.py` 退出码 0，全程约 21 秒

## 机器与环境

| 项目 | 值 |
| --- | --- |
| 机器 | steamdeck（Cardigan worker，账号 cg_kestrel） |
| 系统 | SteamOS 3.8.16（holo，BUILD_ID 20260716.1，ID_LIKE=arch） |
| 内核 | Linux 6.16.12-valve24.5-1-neptune-616-gb2f7cfe85e45 x86_64 |
| CPU / 内存 | AMD Custom APU 0405，8 线程；内存 14 GiB |
| 显示 | 无 DISPLAY / WAYLAND_DISPLAY，worker 会话为纯无头 |
| Python | `/usr/bin/python`，3.13.5 |
| GODOT_BIN | `/home/cardigan-tools/godot-4.8/Godot_v4.8-stable_linux.x86_64`（环境自带的值，未 export 覆盖；不是软链接） |
| `"$GODOT_BIN" --version` | `4.8.stable.official.6b1d9928d` |

## 已跑命令与结果

```sh
"$GODOT_BIN" --version        # 4.8.stable.official.6b1d9928d
python tools/check.py          # exit 0，KESTREL BASELINE PASS
```

`tools/check.py` 各步结果：

| 步骤 | 结果 |
| --- | --- |
| `tools/verify.py` | 11 个测试 OK；ASSET_PLAN offline preflight OK |
| `tools/test_assets.py` | 26 个测试 OK |
| `assets.py synth/validate/pack`（pixel、render 两条路线） | 离线模式，provider_requests=0；pixel 路线 272 帧校验无错误无警告；ASSET_PIPELINE offline validate+pack OK |
| `--version` | 4.8.stable.official.6b1d9928d |
| `tests/smoke.gd` | SQUAD_LAB failures=0 |
| `tests/input_smoke.gd` | INPUT_LAB failures=0 |
| `tests/k02_follow.gd` | K02_FOLLOW failures=0 |
| `tests/k02_replay.gd` | K02_REPLAY failures=0 |
| `tests/k03_battle.gd` | K03_BATTLE failures=0 |
| `tests/k03_runs.gd` | K03_RUNS failures=0；still / active / active_no_call 三局均 victory，27/27 击杀 |
| `tests/k03b_ui.gd` | K03B_UI failures=0；界面字体选中 Noto Sans CJK SC（`/usr/share/fonts/noto-cjk/NotoSansCJK-Regular.ttc`） |
| `tests/k03b_autoplay.gd` | K03B_AUTOPLAY failures=0 |
| `tests/asset_pack_smoke.gd`（pixel、render 两个包） | ASSET_PACK failures=0 |
| `--headless --path game --quit-after 4` | 正常退出 |

没有失败，也没有重试。本卡没有改 game/、tools/、.github/ 和 STATUS.md。

## 仍待验证

- 只跑了无头模式。没有在 Steam Deck 屏幕上开窗口，所以真实渲染、画面、帧率、手感都没有观察。
- 没测 Steam Deck 触屏和手柄输入；input_smoke 只是无头脚本模拟的输入。
- 没测掌机续航和发热。
- 远程预检（KES-C-3#64 的口径）结果以卡片上的预检记录为准，不在本文件里写。

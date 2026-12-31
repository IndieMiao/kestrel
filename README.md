# Project Kestrel · 红隼

Claude Code 开发包 v1.0　｜　王冠远征队（暂名）　｜　2026-12-20

**把本目录整体作为 Claude Code 工作区打开，然后复制 START_HERE.md 里的任务。** 普通 Claude 对话可上传单独的完整 Markdown 方案。要实际读取和修改项目文件，请在有仓库访问能力的环境里使用受控工作目录。

## 先跑实验

安装或使用可用的 Godot 4.x 标准版（本包使用 4.8 stable 验证）及 Python 3.10+。不需要 Python 第三方依赖。进入本文件所在目录。

~~~sh
python tools/check.py
godot --path game
~~~

Windows 下如果 Godot 未加入 PATH，可在 PowerShell 把 $env:GODOT_BIN 设为 Godot 可执行文件的绝对路径，然后运行 python tools/check.py 和 & $env:GODOT_BIN --path game。也可以从 Godot 项目管理器导入 game/project.godot，按 F5。

- 启动直接进入 1-1「冲出营道」（K03b；K08a 起四名英雄为八向精灵，敌人与场景仍是几何占位，缺图集的英雄自动退回几何占位）。按住并拖动战区移动集结点，B 为布鲁诺（主将），P 为佩妮，N 为尼克。薄荷色圈自动接敌，红色斜纹是敌方预警，橙色外框表示强制回归。鼠标和单指都可控制。
- 右上暂停（继续、指尖上移／直控、重试、退出），Esc 或设备返回键只退一层。打怪攒经验，每升一级暂停弹出三选一强化（约 20 种，可叠层，满层进化），打完显示胜负和奖励预览，可重试。
- 1-1 胜利后结算页点“下一关”进入 1-2「突破盾墙」（K05a）：紫色弓手在后排和两翼射箭，红色虚线是瞄准线，带金圈的是蓄力齐射；走出红圈即可躲开，从弓手背后打伤害更高并能打断齐射。失败可重试。
- 结算页“换队”（K04）：从布鲁诺、佩妮、尼克、阿斯特拉（A）里选主将和两名援军。点一格再点另一格交换，点一格再点英雄卡放入；同一人不能编两次，被拒时显示原因。“出战”用新阵容重开 1-1。
- 1-2 胜利后点“下一关”进入 1-3「攻陷松林要塞」（K05b）：第 4 波要塞食人魔把第 2、5……次攻击换成铆钉试炼，两侧出现蓝色铆钉，把集结点带到每枚铆钉上停 0.3 秒击碎；两枚都碎则首领眩晕 3 秒、受伤加重，5 秒未碎则全场预警后扣 45 生命。结算页显示三颗星章（通关、生命 ≥50%、用时 ≤75 秒），重打保留各项最佳；点“选关”打开战役图，可选 1-1～1-5（KES-C-39 新增 1-4「夜袭伐木场」击杀 60、1-5「食人魔王座」首领关），前一关胜利后才解锁下一关。
- 掉落与成长（K06b）：每清一波有 30% 掉一件普通装备，胜利再掉一件；同名装备也会重复掉，全部入库（C-33 起不再自动拆解）。结算页点“成长”：三个装备槽（武器、护甲、徽记，整队共享）、24 锻材锻造普通装备（1-1 通关后）、100 经验升 1 级、金币点九个天赋（三阶 60 / 120 / 240，可全额重置）。余额不够时面板写明原因、什么都不扣。改动从下一局生效，生命上限等变化在战斗顶部血条上就能看到。三枚徽记分别来自 1-1、1-2、1-3 的首通。
- 装备合成（C-33）：装备分白、绿、蓝、紫、金五个品质，品质越高数值越高，紫、金多一条特效。成长面板点“工坊”：选一格，三件同名同品质加少量锻材合成一件高一品的，金色不能再合；也可把多余的一件拆成锻材。装备槽自动用该装备品质最高的一件。
- 本地存档（K06a）：每局结算把金币、经验、首通徽记和各关最佳星章写进 user://save/profile.sav（换队后的阵容也会保存），退出再启动后都还在；战役图底部显示累计金币与经验。暂停里“重试”“退出”按失败结算，保留已得的击杀与整波金币。存档损坏时启动先弹出提示（恢复到最近一次完整保存，或另存坏档后重新开始），坏档不会被删除。想从头玩可删除 Godot 用户数据目录下的 save 文件夹（Linux 为 ~/.local/share/godot/app_userdata/Kestrel/save）。
- 酒馆（K07b，正式包里就有）：任一局结算页点“选关”，战役图下方点“酒馆”。打关获得招募券（每场胜利 1 张、每关首通 10 张、每个新星章 2 张，结算页显示“招募券 +N”），在“常驻招募”单抽 1 券、十连 10 券，双保底、碎片升星、招募记录与测试池相同；抽到的英雄可“替换主将／放入援军”，或在结算页“换队”编入。券、英雄与记录都存在正式存档里。没有任何购买入口。
- 开发测试池（K07，开发版专用，只用虚拟测试券）：战役图左下点“测试池”。可在蓝券池、金券池单抽或十连，查看含保底的下一抽概率和招募记录；新卡可“替换主将／放入援军”，“试玩”用测试编队打一局 1-1（不结算）。“重置测试档”清空测试进度并重发蓝券、金券各 100。测试档单独存在 user://save/dev_tavern.sav，不影响正式进度；正式导出包不含测试池入口。游戏里没有任何真钱购买。
- Android 调试包（K09a，只供自己装机试玩，不签发布证书、不上商店）：`python3 tools/export_android.py` 用 game/export_presets.cfg 的“Android Debug”预设无窗口导出 build/android/kestrel-debug.apk（arm64-v8a 与 x86_64，含 game/data 全部正式 JSON 与内置字体，不含开发酒馆与测试），导出后逐个核对包内文件并用 apksigner 验签，打印大小与 SHA-256。先跑 `python3 tools/export_android.py --check` 看本机缺什么：需要 Godot 4.8 的 Android 导出模板（export_templates/4.8.stable/android_debug.apk 与 android_release.apk）、Android SDK（platform-tools 与 build-tools）和 JDK 17。调试密钥库用 GODOT_ANDROID_KEYSTORE_DEBUG_* 环境变量指定，未指定时首次运行用 keytool 在 ~/.local/share/kestrel/android/debug.keystore 生成，不进仓库。安装：`adb install -r build/android/kestrel-debug.apk`，包名 dev.kestrel.debug，桌面名“红隼 开发版”。设备返回键只退一层（暂停／关面板），不直接退出游戏。
- 0.1.0 版本包（代号 finger，KES-C-27，只给所有者自用）：`python3 tools/export_release.py` 从同一个提交（`git archive HEAD`，不读工作区）导出 Linux x86_64、macOS Apple 芯片、Android 调试 APK 三个包到 build/release/0.1.0/，逐包核对版本号 0.1.0、无 tests/、src/dev/、data/dev_*，桌面包的 .pck 跑 export_pack_probe.gd，Linux 可执行文件无窗口启动 4 帧，写 manifest.json（提交、game/ 树哈希、大小、SHA-256）与 SHA256SUMS，并附版本说明 docs/release/0.1.0-finger.md。先 `python3 tools/export_release.py --check`：除 Android 所需外还要 export_templates/4.8.stable/ 下的 linux_debug.x86_64、linux_release.x86_64、macos.zip。macOS 包只用 Godot 自带的 ad-hoc 签名，不用证书、不公证；已导出的包可用 `--verify build/release/0.1.0` 复核。
- 0.2.0 安卓调试包（KES-C-40，只给所有者自用，按 KES-C-41 本轮不出桌面包）：`python3 tools/export_release.py --only android` 导出 build/release/0.2.0/kestrel-0.2.0-android-debug.apk（包名 dev.kestrel.debug，versionCode 2，可覆盖升级 0.1.0），附 manifest.json、SHA256SUMS 与版本说明 docs/release/0.2.0.md；`adb install -r <apk>` 装机。终版录屏：`python3 tools/record_tour.py --audio --out build/tour/kestrel-0.2.0-tour.mp4`（1-3 先不躲技能全队倒下、重试走位打过三个阶段到首领倒下，最后是标明“测试布置”的满场特效演示）。
- 0.3.0 安卓调试包（KES-C-53，只给所有者自用，本轮仍不出桌面包）：`python3 tools/export_release.py --only android` 导出 build/release/0.3.0/kestrel-0.3.0-android-debug.apk（包名 dev.kestrel.debug，versionCode 3，可覆盖升级 0.2.0），附 manifest.json、SHA256SUMS 与版本说明 docs/release/0.3.0.md；`adb install -r <apk>` 装机。录屏：`python3 tools/record_tour.py --audio --out build/tour/kestrel-0.3.0-tour.mp4`（主页、新节奏、第二个英雄位解锁与编队、1-3 首领走位、打击感特效、回主页，最后是标明“测试布置”的满场特效演示）。记录见 docs/plans/C-53.md。
- 0.3.1 安卓调试包（KES-C-58，0.3.0 的修正版，只修安卓上中文说明截断；本轮不出桌面包、不录屏）：`python3 tools/export_release.py --only android` 导出 build/release/0.3.1/kestrel-0.3.1-android-debug.apk（包名 dev.kestrel.debug，versionCode 4，可覆盖升级 0.3.0），附 manifest.json、SHA256SUMS 与版本说明 docs/release/0.3.1.md；`adb install -r <apk>` 装机。记录见 docs/plans/C-58.md。
- 0.3.2 安卓调试包（KES-C-87，收进 0.3.1 之后的全屏轮盘、预警圈倒计时、首领关岩石、据点五页签、天赋星盘、图鉴等；本轮不出桌面包）：`python3 tools/export_release.py --only android` 导出 build/release/0.3.2/kestrel-0.3.2-android-debug.apk（包名 dev.kestrel.debug，versionCode 5，可覆盖升级 0.3.1，存档自动升到第 10 版），附 manifest.json、SHA256SUMS 与版本说明 docs/release/0.3.2.md；`adb install -r <apk>` 装机。录屏：`python3 tools/record_tour.py --audio --out build/tour/kestrel-0.3.2-tour.mp4`（据点、1-1 轮盘、1-2 开第二个英雄位、编队、1-3 预警圈倒计时与岩石、回据点，最后是标明“测试布置”的满场特效演示）。记录见 docs/plans/C-87.md。
- 0.3.3 安卓调试包（KES-C-91，0.3.2 手测反馈第一轮：去掉战斗底栏、头像并到顶栏、队伍和轮盘到屏幕边（KES-C-89），小怪近身物理与远程法术普攻（KES-C-90）；本轮不出桌面包）：`python3 tools/export_release.py --only android` 导出 build/release/0.3.3/kestrel-0.3.3-android-debug.apk（包名 dev.kestrel.debug，versionCode 6，可覆盖升级 0.3.2，存档格式不变），附 manifest.json、SHA256SUMS 与版本说明 docs/release/0.3.3.md；`adb install -r <apk>` 装机。录屏：`python3 tools/record_tour.py --audio --out build/tour/kestrel-0.3.3-tour.mp4`（拇指在原底栏处按出轮盘，1-1 开头走到左下角和右下角，1-1、1-2 小怪普攻的爪痕和紫色法球，1-3 顶部头像条看血量和倒下）。记录见 docs/plans/C-91.md。
- 0.4.0 安卓调试包（KES-C-104，改版第一步：三职业与 12 个技能自动释放、蓝量、技能天赋树、英雄各自等级、英雄页、新战斗顶栏、集合按钮；新装备开关 gear.json enabled 关着；本轮不出桌面包）：`python3 tools/export_release.py --only android` 导出 build/release/0.4.0/kestrel-0.4.0-android-debug.apk（包名 dev.kestrel.debug，versionCode 7，可覆盖安装 0.3.3，但存档重置：旧文件改名为 profile.sav.old-v10 保留、新档从布鲁诺 1 级开始），附 manifest.json、SHA256SUMS 与版本说明 docs/release/0.4.0.md；`adb install -r <apk>` 装机。要能覆盖 0.3.3，必须在 0.3.3 出包的同一台机器（同一调试密钥）上导出。记录见 docs/plans/C-104.md。
- 0.5.0 安卓调试包（KES-C-105，改版第一步和第二步：三职业与 12 个技能、技能天赋树、英雄各自等级、战斗顶栏、集合按钮，以及新装备系统打开——8 个槽位、随机词条、套装橙装、宝箱、背包、赌博市场，工坊和锻造合成去掉；替代没发布的 0.4.0；本轮不出桌面包）：`python3 tools/export_release.py --only android` 导出 build/release/0.5.0/kestrel-0.5.0-android-debug.apk（包名 dev.kestrel.debug，versionCode 8，可覆盖安装 0.3.3，但存档重置：旧文件改名为 profile.sav.old-v10 保留、新档从布鲁诺 1 级开始），附 manifest.json、SHA256SUMS 与版本说明 docs/release/0.5.0.md；`adb install -r <apk>` 装机。要能覆盖 0.3.3，必须在 cardigan-ci（0.3.3 出包的同一调试密钥）上导出。记录见 docs/plans/C-105.md。
- 0.6.0 安卓调试包（KES-C-115，第一章五关重做成第四版地下城：随机地图、怪群警戒追击、清图判胜、迷雾、小地图红点、树遮挡、两套美术、19 项氛围开关，用存档队伍照常结算；不清档；本轮不出桌面包）：在 cardigan-ci 上 `python3 tools/export_release.py --only android` 导出 build/release/0.6.0/kestrel-0.6.0-android-debug.apk（包名 dev.kestrel.debug，versionCode 9，可覆盖升级 0.5.0，存档全部保留），附 manifest.json、SHA256SUMS 与版本说明 docs/release/0.6.0.md；`adb install -r <apk>` 装机。记录见 docs/plans/C-115.md。
- 0.7.0 安卓调试包（KES-C-144，新英雄演出和编队引导、刷子第一批和第二批（主线打怪给英雄经验、精英和词缀、4 种新怪、可互动物和神龛、装备分和“更好”提示、全队换装、满包优化、精英掉落落地和“全部换上”、新词条、新传奇和祭司套装、第一章噩梦）、分场景配乐和两条音量；不清档；本轮不出桌面包）：在 cardigan-ci 上 `python3 tools/export_release.py --only android` 导出 build/release/0.7.0/kestrel-0.7.0-android-debug.apk（包名 dev.kestrel.debug，versionCode 10，可覆盖升级 0.6.0，存档全部保留），附 manifest.json、SHA256SUMS 与版本说明 docs/release/0.7.0.md；`adb install -r <apk>` 装机。记录见 docs/plans/C-144.md。
- 自动对局录屏（KES-C-28，只给所有者自己看）：在有 Xvfb 与 ffmpeg 的 Linux 机器上运行 `python3 tools/record_tour.py`，在虚拟屏幕里自动打 1-1、战前换队、1-2、1-3，输出无声 build/tour/kestrel-tour.mp4 并打印时长、分辨率、SHA-256 与提交号；`--check` 只列本机缺什么。画面标“非实体屏幕”。
- 跟随实验仍可单独启动：`godot --path game res://squad_lab.tscn`（24 个无伤目标，右下切换指尖模式，左下重开）。
- 只有 Python 时运行 python tools/verify.py 和 python tools/assets.py plan --hero bruno。前者核对配置及招募参考规则，后者打印两条路线的任务，不生成图像、不扣费。资产校验与打包见 docs/06：`python tools/assets.py synth`、`validate --manifest <path>`、`pack --manifest <path>`，测试为 `python tools/test_assets.py`。

## 许可

- 代码（源码、脚本、工具、配置、测试）按 Apache License 2.0 授权，全文见根目录 [LICENSE](LICENSE)。
- 美术、音效、音乐等素材（PixelLab、ElevenLabs 生成的和手绘的图片、动画、音频，以及 reference/ 参考图）保留所有权利，不适用 Apache-2.0，未经许可不得使用。具体目录见 [ASSETS-LICENSE](ASSETS-LICENSE)：reference/、art/source/、game/assets/（字体除外）、game/icon.png，以及仓库中其它位置的图片、音频、视频文件，以后在这些目录新增的素材同样适用。
- 第三方文件保持原授权：game/assets/fonts 的 Noto Sans SC 子集按 SIL Open Font License 1.1，原文见 game/assets/fonts/OFL.txt。

## 文件导航

| 入口 | 用途 |
|---|---|
| START_HERE.md / CLAUDE.md | 第一条指令与持续工作规则 |
| STATUS.md / docs/DECISIONS.md | 实现状态、未决事项与续作位置 |
| docs/01 至 04 | 产品边界、战斗、养成、酒馆与商业化 |
| docs/05 至 08 | 画面声音、AI 生产、技术方案、工作单与验收 |
| docs/09_sources.md | 参考入口、工具与适用范围 |
| reference/ | 4 张概念图，仅 01 指导当前战斗布局 |
| art/ | 文本设定、资产元数据示例和实测成本空表 |
| game/ | 可运行原型、JSON 设计数据、Godot 测试 |
| tools/ | 配置和经济参考、资产任务生成、综合检查 |
| verification.txt | 打包前运行的无窗口测试记录 |
| LICENSE / ASSETS-LICENSE | 代码的 Apache-2.0 全文；素材保留所有权利的目录清单与第三方授权 |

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

- 按住并拖动战区。B 为布鲁诺，P 为佩妮，N 为尼克。蓝绿色圈自动接敌，橙色外框表示强制回归。鼠标和单指都可控制。
- 右下角在 96 像素上移和指尖直控间切换。右上暂停，左下重开。当前是 24 个无伤目标的实验，尚无完整游戏循环。
- 只有 Python 时运行 python tools/verify.py 和 python tools/assets.py plan --hero bruno。前者核对配置及招募参考规则，后者打印两条路线的任务，不生成图像、不扣费。资产校验与打包见 docs/06：`python tools/assets.py synth`、`validate --manifest <path>`、`pack --manifest <path>`，测试为 `python tools/test_assets.py`。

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

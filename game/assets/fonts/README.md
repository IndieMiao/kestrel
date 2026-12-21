# 界面字体

| 文件 | 说明 |
|---|---|
| NotoSansSC-Medium.subset.ttf | Noto Sans SC（思源黑体的 Google 发行版）字重 500 的子集，2,430,896 字节，SHA-256 `fe6531339023bea42ecde3ea9bc6b9663f94e641a7bbdfa6523bfa46aece0dbb` |
| OFL.txt | SIL Open Font License 1.1 原文，与字体一起分发（导出包也带上，见 game/export_presets.cfg） |
| NotoSansSC-Medium.subset.ttf.import | 导入方式 keep：编辑器不转换，导出时原样打包，运行时按 res:// 路径直接读取 |

- 来源：google/fonts 提交 a85815a42757630ce188fdad368c2dfc444d4773 的 `ofl/notosanssc/NotoSansSC[wght].ttf`（可变字体，17,772,300 字节，SHA-256 `a3041811a78c361b1de50f953c805e0244951c21c5bd412f7232ef0d899af0da`）与同目录 OFL.txt。
- 授权：SIL Open Font License 1.1，可随游戏免费分发、可裁子集；保留原字体名与版权声明，不单独出售字体。
- 子集：ASCII、GB2312 全部 7,445 个字符（含 6,763 个汉字）以及 game/data/*.json、game/src/**/*.gd 里出现的其它字符；去掉 hinting，保留排版特性。共 7,543 个码位。
- 重建：`pip install fonttools` 后运行 `python3 tools/font_subset.py --source <下载的 NotoSansSC[wght].ttf>`，同一来源输出逐字节一致。新增界面文字超出子集时，k03b_ui 的覆盖检查会失败，按此重建即可。

## KES-C-37 像素字体（fusion/）

界面主字体改为 fusion/fusion-pixel-12px-proportional-zh_hans.subset.ttf（Fusion Pixel Font 2026.11.10，12 像素比例宽度简体，SIL OFL 1.1，原文 fusion/OFL.txt），上面的 Noto Sans SC 退为它的后备（像素字体缺的字）。来源、SHA-256 与子集说明见 art/source/pixelart/font/font.json（KES-C-36 入库）；由 `python3 tools/assets.py install` 按 art/install.json 复制进来，`install --check` 核对与源文件逐字节一致。

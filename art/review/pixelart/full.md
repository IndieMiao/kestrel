# 老派像素全量出图（KES-C-36 第二步）

赵云，2026-12-21，mac-mini-2。所有者在 Q-35 选了 32×32 颗粒度（grain_32）：英雄和怪 32×32、首领 64×64，显示都放大 3 倍。本卡只出图和入库，不接进游戏（接入在 KES-C-37）。总览图（`full_characters.png`、`full_characters.gif`、`full_props.png`）和每个角色的接触表只作卡片附件、不入库，可用下面的命令从入库原件重建。

## 做了什么

| 类别 | 内容 | 画布 | 出图方式 |
|---|---|---|---|
| 英雄 4 名 | 布鲁诺、佩妮、尼克、阿斯特拉；八向 × idle 6、run 8、attack 8、hit 4、down 8 帧，每人 272 帧 | 32×32（路线 pixel32） | pixen 出 28×28 朝南基准图，居中补成 32×32、脚踩第 30 行；generate-8-rotations-v3 出八向；animate-with-text-v3 逐行出动画 |
| 怪 6 类 | goblin、guard、archer、runner（battle.json 现有）与预留的 shaman、bomber；只朝左（W），idle、attack、hit、down，每类 26 帧 | 32×32（pixel32） | pixen 直接出朝左基准图，不旋转；朝右由引擎镜像（C-29#16） |
| 首领 1 个 | ogre；朝左，idle、attack、cast、hit、down，34 帧 | 64×64（pixel64） | pixen 出 56×56 基准图补成 64×64 |
| 背景 3 张 | pine_01 营道、pine_02 盾墙路口、pine_03 要塞城门前 | 240×427（pixen 出 240×428 裁掉最下一行） | pixen 不透明底，高俯视 |
| 界面 24 件 | panel、button、button_pressed、banner、slot、bar_frame、card，图标 17 个（金币、招募券、星、心、剑、盾、闪电、炸弹、首领骷髅、经验、铁砧、天赋、锁、暂停、计时、酒馆、宝箱） | 24×24～128×32 | pixen 透明底 |
| 飞行物 5 件 | arrow、bomb、keg、hex_orb、rivet | 16×16、24×24 | pixen 透明底 |
| 特效 21 个 | 命中（hit_slash、hit_impact、hit_crit）、技能（shield_spin、guard_bubble、bomb_blast、fuse_spark、arc_bolt、arc_spark、hammer_strike、aftershock_ring）、强化类（freeze_burst、burn、poison_cloud、heal_up、level_up）、战场（death_poof、spawn_portal、coin_burst、boss_slam、warn_ring） | 24～64 见方，5～20 帧 | POST /vfx（lite），下载精灵表 PNG + JSON 切帧 |
| 像素字体 | Fusion Pixel Font 12 像素简体（SIL OFL 1.1）子集，7,474 个码位 | — | 不生成，开源字体裁子集（理由见 docs/plans/C-36.md） |

所有图都离线切成透明度 0／255、每个像素换到固定 32 色调色板 kestrel32（与样品同一套）。角色整行脚点对锚（0.5, 0.94），idle、run 行超出容差再逐帧对齐。

## 命令

```
python3 tools/pixelart.py full-plan                        # 不联网：调用清单、预估、工作上限
python3 tools/pixelart.py full-run --live                  # 真实调用（读专用密钥文件），可断点续跑
python3 tools/pixelart.py full-run --live --redo 'ogre=<原因>' --redo 'penny:idle.N=<原因>' --redo 'fx.burn=<原因>'
python3 tools/pixelart.py full-process                     # 原件 → 调色板、透明度、脚点；角色 validate、道具 validate-props
python3 tools/pixelart.py full-sheet                       # 接触表、总览 PNG 与 GIF，写到 art/work/pixelart/full（不入库）
python3 tools/pixelart.py full-hash && python3 tools/pixelart.py full-verify
python3 tools/pixelart.py font --source <fusion-pixel-12px-proportional-zh_hans.ttf>   # 需要 fontTools
python3 tools/assets.py validate --manifest art/source/pixelart/full/heroes/bruno/manifest.json
python3 tools/assets.py validate-props --manifest art/source/pixelart/full/fx/manifest.json
```

## 花费与记账

| 项 | 数 |
|---|---|
| 真实调用 | 295 次，全部成功（animate-with-text-v3 220、create-image-pixen 46、vfx 25、generate-8-rotations-v3 4）；0 次失败、0 次预算拦截 |
| 账本折算 | 全量 2.4027 美元，连同样品 0.2720 共 2.6747 美元（art/source/pixelart/ledger.json，按接口返回的 generations × 0.008 美元） |
| 实际扣费 | 订阅剩余 1966 → 1665.66 次（四次运行前后的 GET /balance），美元余额 2.1651 不变 |
| 上限 | Q-34 批准本卡 30 美元；全量阶段工作上限 10 美元（phases.full.cap_usd），开跑前预估 2.95 美元 |
| 用时 | 四次运行共约 48 分钟（101.6 + 2482.0 + 240.2 + 55.3 秒），角色逐个跑、每个角色 4 路并发 |
| 重试 | 内容重试 26 次（贴边、脚点、重复帧，自动）；看图退回 10 项（见下） |

## 校验结果

角色用 `tools/assets.py validate`（尺寸、透明帧、缺帧、朝向、贴边、重复帧、脚点、调色板、透明度只有 0／255），道具用新增的 `validate-props`。

| 对象 | 帧 | 结果 | 调用 | 折算美元 | 用色 |
|---|---|---|---|---|---|
| bruno | 272 | 通过；盾牌握持侧 52 条提示（只作提示，看图未见换手） | 44 | 0.352 | 28 |
| penny | 272 | **1 条错误**：idle.N 第 4 帧马尾碰到画布上边（edge_pixels），单行重出两次仍贴边，保留原行 | 52 | 0.416 | 27 |
| nick | 272 | 通过 | 47 | 0.376 | 28 |
| astra | 272 | 通过 | 45 | 0.360 | 22 |
| goblin / guard / archer / runner / shaman / bomber | 各 26 | 全部通过 | 5～6 | 0.04～0.048 | 12～21 |
| ogre | 34 | 通过（第 2 套，见下） | 17 | 0.136 | 11 |
| 背景 3 张 | 3 | 通过 | 3 | 0.024 | — |
| 界面 24 件 | 24 | 通过；4 件贴边提示（按钮、框体本来就画满画布） | 26 | 0.208 | — |
| 飞行物 5 件 | 5 | 通过；2 件贴边提示 | 5 | 0.040 | — |
| 特效 21 个 | 190 帧 | 通过；14 条重复帧提示（特效里定格的帧）、2 条贴边提示 | 25 | 0.2427 | — |

`full-verify`：art/source/pixelart/full 下 3,480 个文件哈希一致，每个原件都出自账本里一次成功调用；样品目录 289 个文件仍一致。仓库、账本、报告和临时输出里搜不到密钥。

## 看图退回

| 对象 | 原因 | 处理 |
|---|---|---|
| ogre | 锤头被 60 格画布左边切掉，26 帧贴边 | 改成锤子扛在肩上、基准图缩到 56 格，整套重出；旧的一套在 boss/ogre/rejected/take0 |
| penny:idle.N、penny:down.SW | 马尾、倒地末帧贴边 | 单行重出；down.SW 已过，idle.N 仍贴边（见上） |
| nick:down.NE | 倒地最后两帧完全相同 | 单行重出，已过 |
| ui.button_pressed | 画成几块拼贴 | 改提示词重出 |
| ui.icon_ticket | 像一张脸 | 改成带红星印章的票根 |
| fx.hit_slash、fx.hammer_strike、fx.death_poof、fx.coin_burst | 太小、太细、像石头、金币太小 | 特效总提示加“粗、填满画布”，逐个改提示词重出；hammer_strike、death_poof、coin_burst 好一些，hit_slash 仍偏小 |

## 没做到的和要注意的

- penny idle.N 一帧贴边，未修；接入时可以在打包豁免里写明，或手工抹掉那一个像素。
- 特效整体偏小偏淡（/vfx 的特效师倾向少量像素），满场华丽的效果要靠 KES-C-37 叠加、放大或改用 pro 重出。
- 首领 ogre 的皮肤偏灰甲色，绿色不明显；cast（吼叫召唤）动作幅度小。
- 字体：游戏文本里的“≤”“≥”两个字在 Fusion Pixel 里没有，接入时回退到 Noto Sans SC 或改写文案；子集另缺 65 个生僻字和数学符号（游戏文本未用）。
- guard 的盾把身体挡住大半，朝向能看出是朝左；archer、runner、shaman、bomber 都朝左。
- shaman、bomber 是预留怪，battle.json 里还没有，用不用由 KES-C-31、C-39 决定。
- 只看了接触表和总览图，没有接进游戏、没有在真机上看；动画手感、脚点在游戏里的对齐由 KES-C-37 验证。

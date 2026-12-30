# 06　全 AI 制作与资产验收

**制作原则。** 由 AI 与脚本负责需求拆解、代码、美术、动作、音效、测试和构建。用户负责方向、预算和体验验收。生成服务只在开发期调用，游戏离线运行不依赖在线生成。每一步都保留输入、输出和失败原因。遇到缺少的供应商、额度或许可证，先用程序占位跑通链路，记录哪些仍是占位。

## M0 对照：同一名布鲁诺，两条路线

锁定同一张角色设定图、相机、测试场景和技能表现。八向角色不是八个独立设计。先比较正面、左前、背面各自的移动和举盾，再扩大到五动作。两条路线均保留版本，测试全套成本按实际次调用、失败重试、渲染时间、清理时间和占用空间核算。

| 项目 | A · 像素精灵 | B · 3D 转 2D |
|---|---|---|
| 生成 | 用 AI 先出标准角色和调色板，PixelLab 或同类 API 尝试八方向、骨架或动作模板。 | AI 从多视图生成低复杂度模型，Meshy 或同类工具做绑定试验。盾、人、披风分件，骨骼和握点单独验证。 |
| 批处理 | 原始单格 96×96，整数倍显示检查，最近邻采样，限定色板。禁止将整幅场景缩小当作像素角色。 | Blender 后台正交渲染，相机俯角 45°，角色每次转 45°，单格 192×192，光照、相机与脚底锚点固定。影子在运行时统一绘制。 |
| 主要失败 | 盾牌换手、背面纹章消失、步伐闪烁、色板污染。 | 大头短腿骨架扭曲，盾牌与小臂穿插，披风遮住脚点，渲染轮廓过小。 |
| 备用 | 严重漂移时以参考姿势和骨架重生成单方向，复用已通过方向。 | 自动绑定失败时换标准化身体和共用骨架，头盔、武器、肩甲独立挂点，保留 3D 源文件。 |

测试同一台真机，记录首次产出、第二名角色增量成本、动作复用率、每套重生成次数、峰值内存与 p95 帧耗时。先淘汰有严重穿模、身份漂移或无法还原输出的方案。其余按动作稳定 30%、小屏可读 25%、可自动复现 20%、实际成本 15%、性能 10% 评分。未完成一条路线就标记未测，不能凭概念图宣布胜者。若不分胜负，先用 A 完成 M1 的美术替换，B 留作复测。保留纯 2D 作为构图参考和第三备选。

### 角色资产合同

- 八向统一按 S、SW、W、NW、N、NE、E、SE 排行。S 面对屏幕下方。idle 6 帧 × 8 fps，run 8 帧 × 12 fps，attack 8 帧 × 16 fps，hit 4 帧 × 12 fps，down 8 帧 × 12 fps。前两种循环，后三种一次。每英雄 272 帧，12 人 3,264 帧；这是冻结后的实际规划，不沿用早期每动作一律 8 帧的粗估。倒地仅在全队失败时播。
- 透明背景 RGBA PNG，每动作一张图集，列为帧、行为朝向，建议每格外扩 2 px，脚点归一坐标 (0.5,0.82)。在同一相机设定下统一逻辑高度，标准英雄约 92 设计像素。盾牌左手，不通过水平翻转交换左右武器。默认兵身阴影由引擎独立绘制。
- 框架动作标记 attack 第 4 帧为接触点（从 1 开始）。逻辑决定命中，动画对齐逻辑，不从回调二次发伤害。不同帧率下攻击次数保持一致。
- 以 96 px 为测量基准，脚点非预期漂移 ≤2 px，武器、手指与剪影不截断。自动检查尺寸、全透明帧、边缘像素、缺帧、ID、顺序、重复文件。AI 视觉复核八向接触表和动画循环，每一项分别判定。失败最多重试 2 次，再改用简化骨骼、几何占位或其他路线，不能静默通过。

### 立绘与动效

抽卡表现与战斗精灵独立。设定母图确认后，生成 2048×3072 半身或全身角色、512×512 头像、独立背景和武器特写。优先验证用户希望的 Live2D 动态立绘，同时测试 Spine 或引擎分层骨骼作为备选。不能把“可自动网格”视为已完成可用绑定。

阿斯特拉样片拆分眉、眼白、瞳孔、眼皮、嘴、头发前后层、披风、躯干、双臂、握柄、锤头、雷光和背景。遮挡处补绘。眨眼 3–6 秒随机，呼吸 3 秒循环，披风和白发滞后摆动，举锤入场一次。验收睁闭眼、头转、发丝边界与手锤连接。先验证所选运行时能在目标引擎和移动端构建；若无法集成，保留源分层，在开发机渲染短入场与透明循环序列，或先使用静态立绘和原生粒子。不得把静态动效标为已完成 Live2D。

### M0 交付与脚本接口

1. 读取 art/briefs.json、参考图和 art/manifest.example.json。按 hero、动作、方向、variant、版本分离。通过 API 或已配置的本地工具生成。prompt、seed（如有）、模型版本、输入与输出哈希、成本、授权记录、审核结果写入 manifest。生成不承诺跨服务逐像素复现，已验收原件要缓存。
2. 离线命令（K01 已实现，全部零开销、不联网、不读凭据，输出 JSON 且带 `provider_requests: 0`）：
   - `python tools/assets.py plan --hero bruno`、`generate --route pixel`：打印工作单。`generate` 默认即 dry-run（`--dry-run` 保留兼容），`--live` 在没有配置供应商时直接拒绝。
   - `generate --provider pixellab --route pixel --hero <id> [--live --card KES-C-<n>] [--only idle.S,...]`（K01b，KES-C-22）：交给 tools/pixellab.py（配置 art/pixellab.json）。不带 `--live` 打印调用清单和预估花费；带 `--live` 才真实调用：80×80 生成 pixen 朝南基准 → 八向旋转 → 五动作 × 八朝向各一行动画（idle 用 estimate-skeleton + animate-with-skeleton-v3 写出动作，其余用 animate-with-text-v3；按动作在 `animator` 里切换），规范化为 96 格（去平涂地面阴影、整行脚点对锚，idle／run 整行对锚后仍漂移超过 2 px 时逐帧对齐，对齐前后的漂移都写进清单 `normalize`），按完整合同 validate，可修错误最多换种子重试 1 次；validate 通过但看图退回的行用 `run --redo <行>` 重出一次（新结果的 validate 错误不多于旧的才保留）。中断后重跑会跳过已完成的行。其他子命令：`pixellab.py trial`（骨架动画试验：estimate-skeleton + animate-with-skeleton-v3 写出动作，再把同一动作的脚踝钉住重发，与文字动画比较脚点漂移）、`cache`（把验收原件、规范帧、清单和报告复制进 art/source/pixellab/<hero>，写 hashes.json）、`verify`（重算哈希，并核对每个原件都出自账本里一次成功调用）、`report`、`apicheck`。
   - 记账与花费（KES-C-76 起，所有者在 KES-C-75 定）：不再每张卡开工前批花费上限，也不在配置里登记。`--live` 必须带 `--card KES-C-<n>`，每次尝试（含失败、额度拦截）写进 art/source/pixellab/ledger.json：卡号、端点、模型、接口说明哈希、提示词、种子、请求／输入／输出哈希、usage 原文、折算美元、耗时；账本头和 `report` 的 `spent_by_card` 按卡汇总（KES-C-76 之前的记录没有卡号，算账本头的卡）。上限就是账户本身：开跑时读 GET /balance（免费），余额加订阅剩余次数（每次按 `usd_per_generation` 折算）减 `stop_margin_usd`（0.25 美元）是本次运行能用的；本次已花 + 在途上限 + 这次调用的上限超出就不发，停下并输出“额度不足 / low credit: PixelLab 剩余 $…（账户 − 本次运行已花 − 进行中 − 留底），本次所需 $…（模型 上限）”，状态 `budget_stop`、退出码 3；余额读不到时同样停下。工具不充值、不改订阅；停下后报 PM，由 PM 发待办请所有者处理并在卡上提醒。旧轮次的上限（KES-C-22 的 4.76 美元工作上限与 C-15#3 的 10 美元）留在旧账本头里。
   - 密钥：只从 `PIXELLAB_API_KEY_FILE` 指向的文件或 `~/.config/kestrel/pixellab-api-key`（root:cg_kestrel 0440）读取，不读普通环境变量；只放进发往 api.pixellab.ai 的请求头，报错先脱敏，不写盘、不打印（项目记忆 art/character-sprites 第 5 条）。
   - ElevenLabs 音效与背景乐（KES-C-38，配置 art/elevenlabs.json）：`python3 tools/elevenlabs.py plan` 打印每个提示音的调用、额度上限和美元估算（不联网）；`--card KES-C-<n> run [--cue <id>] --live` 才真实调用：音效走 POST /v1/sound-generation（eleven_text_to_sound_v2，指定时长，mp3_44100_128），背景乐走 POST /v1/music（music_v2，纯器乐）。每个提示音最多 `takes`（2）次，第一次通过验收（MP3 帧完整、时长在范围内、峰值不低于 −30 dBFS、开头静音不超过 0.25 秒；有 ffmpeg 时解码测）就收进 art/source/elevenlabs/<id>.mp3，中断重跑跳过已收的。`--card KES-C-<n> accept --cue <id> --take <n>` 换成另一次（例如所有者试听后），`install [--check]` 复制进 game/assets/audio/ 并写 game/data/audio_clips.json，`verify`、`report`、`apicheck` 同 PixelLab。
   - 记账：每次尝试（含失败、额度拦截）写进 art/source/elevenlabs/ledger.json：卡号（`--card`）、端点、模型、提示词、请求与输出哈希、额度（音效取响应头 character-cost，背景乐取调用前后账户 character_count 之差）、折算美元（套餐月价 ÷ 月额度，所有者回复 H-15 后填进 `plan`；未填时 `--live` 拒绝）；`report` 的 `spent_by_card`、`credits_by_card` 按卡汇总。花费（KES-C-76 起）：不再按卡设上限，上限是套餐剩余额度：/v1/user/subscription 的 character_limit − 已用 − `account_reserve_credits`（给共用账号的 sensen-godot 留的 10,000 额度）；已用取最新计数，计数滞后时取开跑时计数加本次运行已记的额度。这次调用的预留上限超出就不发，停下并输出“额度不足 / low credit: ElevenLabs 剩余 … 额度（套餐 − 已用 − 给共用账户留），本次所需 … 额度（提示音与第几次）”；套餐额度读不到时同样停下。不走超额计费，工具不充值、不改订阅，停下后报 PM 转所有者。没有响应头且账户计数没动的调用按预留上限记账。生成请求遇到超时不自动重发（可能已扣费），按账户计数差记账，计数没动就按预留上限记；调用后查不到账户计数时同样按响应头或预留上限记账并保存音频。每条记录写 http_attempts。报错正文先脱敏再截断。`adjust --cue <id> --credits <n> --note <说明>` 追加一条带符号的更正（原记录不动），用于账户计数更新后修正按上限记的调用。首次收件时写 LICENSE.md（授权依据与套餐）。
   - 密钥：只从 `ELEVENLABS_API_KEY_FILE` 指向的文件或 `~/.config/kestrel/elevenlabs-api-key`（root:cg_kestrel 0440）读取，不读普通环境变量；只放进发往 api.elevenlabs.io 的 xi-api-key 请求头，报错先脱敏，不写盘、不打印。
   - KES-C-49 三段音乐（当时的花费上限拍板 KES-Q-59：10 美元）：每条记录写 `card`（之前的算 KES-C-38）；`rounds` 留着 KES-C-76 之前各卡所有者批的上限（KES-C-38 15 美元 / Q-34，KES-C-49 10 美元 / Q-59）作记录，`verify` 仍按这些上限查那几张卡，之后的卡没有轮次也不查上限；音乐调用后账户计数没动时按 `music_counter_wait_s` 再读几次。`retired` 里的旧原件（battle_bgm）留档、不再生成也不再装。`loop [--cue <id>]`（不联网；要 ffmpeg 或 macOS afconvert 解码、GODOT_BIN）从已收的音乐原件里找响度与起音包络最相像、整乐句长的起止点，末尾 0.25 秒与起点前交叉淡化，Godot 存成 QOA 循环资源 game/assets/audio/music/<id>.res，结果（来源哈希、剪切点、测出速度、接缝电平与原曲同位置对照、gain_db、产物哈希）写 art/source/elevenlabs/loops.json；`install` 对有循环段的音乐装 .res 而不是 MP3。
   - KES-C-69 音效重做（KES-C-76 之前生成，当时的花费上限拍板 KES-Q-92：3 美元，实花 0.014 美元，记在 `rounds`）：art/elevenlabs.json 里标 `layer` 的十个打击实体层（hit_body_a／b、hurt_body、shield_break_body、zap_body、thunder_body、fire_body、meteor_body、freeze_body、defeat_body）用 `layer_style`（写实、近距、干声，不写 16-bit）代替 `style` 生成，不直接放进游戏；`install` 不装它们，也不装 art/sfx_mix.json `retired` 里的旧原件（hit）。所有音效改由 `python3 tools/sfx_mix.py build`（不联网）按 art/sfx_mix.json 混成 44.1 kHz 单声道 16 位 WAV：带限方波／脉冲／三角／正弦／锯齿（滑音、琶音、降位与采样保持）、白噪声或 NES 15 位 LFSR 噪声、ElevenLabs 原件层（ffmpeg 或 afconvert 解码，去开头静音）叠加，滤波、轻度饱和、可选小混响，然后按最响 100 ms 的 K 加权响度（BS.1770 滤波，LUFS 刻度）调到 `target_db`，再用前视限幅器压到 `peak_db`（−3 dBFS）以下，产物与测量写 art/source/sfx_mix/mixes.json，`install` 把这些 WAV 装进 game/assets/audio/sfx/。`check` 在内存里重混并与已提交的 WAV 逐样本比（容差 0.004，各机器解码器不同），`compare --out <目录>` 出每个音效的改前／改后／对照试听文件、四场脚本对局的整局混音与 report.md，`burst` 混一份音效时间线并给出限幅前峰值。tools/test_sfx_mix.py 测 DSP、响度刻度（997 Hz 满幅正弦读 −3.0）、限幅、渲染确定性、安装交接和已提交的文件。
   - 盾牌握持侧像素规则（`shield_side` / `shield_missing`）在 art/contract.json `checks.shield.level` 设为 warning，只作提示，握持手以看图复核为准。
   - `validate --manifest <path>`：按 art/contract.json 检查帧清单，错误逐条给出 `file`（帧文件或清单）、`field`（如 `assets[2].rows[1].frames[3]`）、`code` 和说明，有错误时退出码 1。检出项：帧尺寸不符（frame_size）、全透明帧（transparent_frame）、贴边像素（edge_pixels）、缺帧／缺行／缺动作（missing_frame / missing_row / missing_action）、多帧（extra_frame）、ID 格式或与 hero / action / route 不符（asset_id）、ID 重复（asset_id_duplicate）、朝向顺序（direction_order）、帧文件名与槽位不符（frame_order）、同一文件重复登记（duplicate_file）、不同文件像素完全相同（duplicate_frame）、非 8 位 RGBA 或损坏的 PNG（png_not_rgba / png_corrupt）、帧数／帧率／循环／接触帧／锚点／留边与合同不符（*_contract / contact_frame）。K01b 起另查：同一行逐帧脚点偏离行中位数超过 2 px（foot_drift）、行中位脚点偏离锚点 (48, 78.72) 超过 2 px（foot_anchor），只查 idle、run（及试验动作 block），脚点取最低不透明行下沿加最低 12 行不透明像素的平均 x；盾牌握持侧（shield_side / shield_missing / shield_unchecked，只对布鲁诺，warning）。报告的 `measurements` 列出每行脚点中位数与最大漂移。`--directions` / `--actions` 可只验一个子集。
   - `pack --manifest <path> [--out <dir>]`：先校验，有错误则不写任何文件。通过后每动作输出一张图集（列为帧，行为 S、SW、W、NW、N、NE、E、SE），每格四周留 `padding_px` 透明边；另写 `<hero>.<route>.anim.json`，含行序、格尺寸、帧数、帧率、循环、时长、脚点 anchor (0.5,0.82) 与格内像素 pivot、attack 的 `contact_frame: 4`（从 1 开始）与 `contact_time_s`、图集与源帧哈希，`review: pending`。默认输出到 art/work/pack/（不入库），通过 AI 与人工复核后才复制进 game/assets。运行时由 game/src/anim_atlas.gd 读取。
   - `install [--hero a,b] [--check]`（K08a，KES-C-23）：按 art/install.json 把复核过的整套帧打包进 game/assets/sprites/<英雄>/，元数据的 `review` 写复核记录，并为每张 PNG 写 importer="keep" 的 .import。art/install.json 的 `accept` 可豁免复核后接受的单条 validate 错误（field 与 code 必须完全匹配，匹配不到即报 `accept_unused` 并拒绝打包），被豁免的条目写进元数据 `accepted`。`--check` 只打包到临时目录并与已安装的副本比较（解码后像素、元数据逐字段、atlas_sha256 与文件一致、.import 存在），tools/check.py 每次都跑。
   - KES-C-37：`install` 同时装 art/install.json 的 `mobs`（六类怪与首领：只打包清单里的朝向和动作，W 一行、首领多 cast，元数据 directions 只有 W）、`props`（bg、ui、proj、fx 四组，每件一张 PNG，特效的帧横排成一条，元数据 game/assets/pixel/<组>/<组>.pixel.json 记尺寸、帧数、帧率、循环、原点和 SHA-256）和 `font`（Fusion Pixel 子集与 OFL.txt，先按 font.json 核对 SHA-256）。英雄改用 KES-C-36 的 32 像素全量（佩妮 idle.N 第 4 帧贴边写进 accept）。`--hero` 只装指定的英雄或怪，不碰道具和字体；`--check` 对全部比较。
   - `synth [--hero] [--route] [--out]`：程序生成几何占位帧与清单（帧号圆点、动作配色、朝向标记、左手盾、attack 第 4 帧亮色接触点），用于在没有真实样品时跑通 validate → pack → 引擎读取。占位只验证链路，不代表画风。
   
   **帧清单格式**：顶层 `schema: 1`、`hero`、`route`、`directions`（必须与合同同序）、`content_px`、`padding_px`、`anchor`、`frames_root`（相对清单目录），`assets` 为每动作一项，含 `asset_id`（`hero.<hero>.<action>.<route>.v###`）、`action`、`frame_count_per_view`、`fps`、`loop`、`contact_frame`（仅 attack 为 4，其余 null）、`rows`（按合同朝向顺序的 `{dir, frames}`），可附 manifest.example.json 中的生成与授权字段。帧文件名固定为 `<action>_<dir>_<NN>.png`（NN 从 01 起），用于发现行内乱序。数值合同集中在 art/contract.json，修改时同步本节、DECISIONS 与 tools/test_assets.py。

   默认 dry-run 和零开销。真实调用以账户余额或套餐剩余额度为上限（KES-C-76），设置并发、超时和重试去重。凭据放在执行机器上专用的只读文件里（见上），不放环境变量。不要把密钥、未获授权的角色资源或付费 API 调用放入客户端。
3. 目录约定为 art/source 存设定、分层和模型，art/work 存待验收中间件，art/review 存对照和成本；仅把通过验收的贴图、动画、字体、音频和清单复制入 game/assets。原始模型、PSD、失败版本及参考图不进包。
4. M0 样品覆盖布鲁诺、持刀兵、红盾兵、草地要塞、飞盾／破甲／金币三种特效及一个抽卡样片。再用佩妮或尼克复用模板验证单个新增英雄的成本。没有真实样品时，只提交 dry-run 日志和未完成清单。
5. 主场景独立生成可平铺草地、道路、城门、三种墙段、角塔、松树、旗帜、火药桶和散件，按网格与独立碰撞层组装。特效优先程序粒子、渐变、短序列帧和 Shader。UI 背板九宫格拉伸，计数与文案用真字体；所有正式素材留存使用依据。

### 老派像素（KES-C-36）

所有者在 KES-C-29 要求全部美术换成更粗颗粒的老派像素，先看颗粒度样品再铺开。第一步样品由 tools/pixelart.py 生成（配置 art/pixelart.json，接口与价格沿用 art/pixellab.json）：布鲁诺、佩妮和哥布林持刀兵、红盾兵、弓手各出 32×32 与 24×24 两种画布，pixen 按目标尺寸直接出基准图，animate-with-text-v3 出英雄朝南待机、跑动与怪朝左待机；离线把透明度切成 0／255、每个像素就近换到固定 32 色调色板 kestrel32、整行脚点对齐基准图。对照图按同一屏幕尺寸（32 ×3、24 ×4，都是 96 像素）并排，只作卡片附件。原件、帧、清单、账本与 hashes.json 在 art/source/pixelart，报告 art/review/pixelart/sample.md。所有者选定颗粒度之前不批量生成；选定后英雄八向、怪和首领只出向左（向右镜像）、背景、特效、界面元素与像素字体按选定尺寸出，80→96 的角色合同随之改写。

第二步全量（所有者在 Q-35 选 32×32）：art/contract.json 新增 pixel32（32×32）与 pixel64（首领 64×64）两条路线，锚点 (0.5, 0.94)，显示时放大 3 倍；原 pixel（96）与 render 路线不变。`tools/pixelart.py full-run --live` 依次处理：四名英雄走 tools/pixellab.py 的 run_live（pixen 出 28×28 基准图，居中补成 32×32、脚踩第 30 行，再八向旋转、五动作 × 八朝向文字动画），六类怪（goblin、guard、archer、runner 与预留的 shaman、bomber）和首领 ogre 只出朝左，怪做 idle、attack、hit、down，首领多一个 cast；处理时切成 0／255 透明度、换到 kestrel32 调色板、整行对锚，idle／run 漂移超限逐帧对齐，再按合同校验和内容重试。之后用 pixen 出三关背景（240×428 裁成 240×427）、界面元素与飞行物，用 POST /vfx 出命中与技能特效（精灵表 PNG + JSON）。`full-process` 离线重做全部处理和校验（角色走 validate，道具走新增的 `assets.py validate-props`），`full-sheet` 在 art/work/pixelart/full 出接触表、总览图和 GIF（卡片附件，不入库），`full-hash` / `full-verify` 管 art/source/pixelart/full 的哈希与账本对账。像素字体不生成：`font --source` 把开源的 Fusion Pixel Font 12 像素简体（SIL OFL 1.1）裁成与 tools/font_subset.py 相同的字符集，放在 art/source/pixelart/font。看图退回用 `--redo`：`bruno=原因` 整个角色重出一套（旧的移到 rejected/take<N>），`bruno:attack.N=原因` 重出单行，`fx.burn=原因` 重出单项。账本与样品共用 art/source/pixelart/ledger.json，本阶段当时的工作上限 10 美元（Q-34 批准 30 美元）。KES-C-76 起 tools/pixelart.py 的 `sample`、`full-run`、`icon-run` 不再有阶段或卡片上限：`--live` 必须带 `--card KES-C-<n>`，开跑前账户余额加订阅剩余要够本次预估加 `stop_margin_usd`，不够就“额度不足”停下（状态 `low_credit`），之后每次调用按 tools/pixellab.py 的账户上限检查。报告 art/review/pixelart/full.md。本卡只出图入库，接进游戏由 KES-C-37 做。KES-C-131 补出结网蜘蛛 spider、骸骨兵 skeleton 两类怪（同一路线，`full-run --live --only spider,skeleton --card KES-C-131`），并让 art/pixelart.json 的 subject 可以用 `prompts {动作: 文案}` 改写单个动作的说法（骸骨兵倒下要散成骨堆），其余动作仍用共用文案；记录见 docs/plans/C-131.md。

### 应用图标（KES-C-55）

`tools/pixelart.py icon-run --live` 用 PixelLab pixen 出三个红隼加布鲁诺的候选徽章（28×28 透明底，补成 32×32，kestrel32 调色板），账本单独记在 art/source/pixelart/icon/ledger.json（当时的上限 Q-60）。`icon-process` 在整格上拼出桌面／旧版图标（48 格圆角底板）和安卓自适应图标的前景、背景、单色层（54 格，1 格 = 2 dp），并检查主体在 66 dp 安全区和 72 dp 圆形、圆角方形遮罩内；`icon-sheet` 出候选对照与遮罩预览（卡片附件）；`icon-install` 把 art/pixelart.json `icon.pick` 选中的候选只用最近邻放大装进 game/icon.png 与 game/assets/icon/。Godot 安卓导出会用 Lanczos 把图标缩到各屏幕密度，tools/export_android.py 导出后把它们换成最近邻缩放的无损 WebP 并重签。选择理由与决定见 docs/plans/C-55.md。

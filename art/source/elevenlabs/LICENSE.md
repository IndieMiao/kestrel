# ElevenLabs 音效与音乐原件 · 授权说明（KES-C-38、KES-C-49、KES-C-69）

- 来源：本目录的 .mp3 由 tools/elevenlabs.py 调用 ElevenLabs 接口生成（音效 /v1/sound-generation，模型 eleven_text_to_sound_v2；
  音乐 /v1/music，KES-C-38 的 battle_bgm 用 music_v2，KES-C-49 的 stage_bgm、boss_bgm、home_bgm 用 music_v2_5）。每个文件的提示词、模型、请求与输出哈希、花费见 ledger.json，哈希见 hashes.json。
- 账号：项目所有者本人的 ElevenLabs 账号（拍板 KES-Q-34；与 sensen-godot 共用，见 KES-C-38 H-15），首次生成时套餐 starter，记录于 2026-12-21T03:14:01Z。KES-C-49 一轮（拍板 KES-Q-59）用同一账号，生成前读到套餐仍为 starter（2026-12-21）。
- 授权依据：ElevenLabs 服务条款规定付费套餐的生成内容可以商用；免费套餐只可非商用并须署名。本项目要求使用付费套餐
  （KES-C-38 H-15）。条款原文未存档于仓库，以 ElevenLabs 当时的条款为准；如套餐降为免费，这些原件不得用于对外发布的版本。
- 未使用第三方游戏的原始音频，也没有上传任何私有素材作为输入；提示词只描述声音。
- 游戏内用的是 game/assets/audio/ 下的逐字节副本（tools/elevenlabs.py install），不依赖重新生成。音乐（KES-C-49）另用
  tools/elevenlabs.py loop 从原件剪出可无缝循环的一段（loops.json 记来源哈希、剪切点与产物哈希），属于对原件的剪辑，
  游戏里放的是 game/assets/audio/music/<id>.res。battle_bgm.mp3（KES-C-38）已停用，原件与账本留档，不再装进游戏。
- KES-C-69 一轮（拍板 KES-Q-92，上限 3 美元）用同一账号，生成前读到套餐仍为 starter（2026-12-22）：十个 `*_body.mp3`、`hit_body_a/b.mp3` 是打击实体层，不直接放进游戏，
  由 tools/sfx_mix.py 与程序合成的 8-bit 层混成 WAV、统一响度后装进 game/assets/audio/sfx/（art/source/sfx_mix/mixes.json 记来源哈希与产物哈希），
  属于对原件的剪辑；其余原有音效原件也改为经它统一响度后装入。hit.mp3（KES-C-38）已停用，原件与账本留档，不再装进游戏。

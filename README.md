# Genesis · 林间宅地

在 PowerShell 中启动宅地。窗口独立运行，终端可以继续交给 Codex 建造。

```powershell
cd E:\Genesis
.\genesis.cmd play
```

首次打开「宅地」会按 `baseline.json` 建立主宅、东宅、门前路、行道树和木长椅。后续启动读取上次存档。单击窗口捕获鼠标，WASD 行走，Shift 加速，Esc 释放鼠标，F 切换飞行，E 上升，Q 下降，R 返回出生点。主宅在正前方，沿中间小径可进一楼。二楼用飞行视角查看。关闭窗口保存视角，世界在每次编辑成功时已经落盘。

按 `T` 或点击右上角时钟，拖动滑条调整时间，也可以在窗口运行时执行 `.\genesis.cmd time 18:30`。太阳从东边升起，月亮与太阳相对。时间停在所选分钟，正常退出后随视角保存，下次打开同一版本的世界时恢复。

### 画质与加载

默认 `play` 以 1920 × 1080 打开窗口，优先使用 **DLSS 超分＋帧生成＋Reflex**，关闭路径追踪。引擎在前台最多渲染 60 FPS，失去焦点后上限为 15 FPS。RTX 4060 在宅地实测约 60 渲染帧/秒，开启帧生成后屏幕中央区域约每秒更新 120 次。[测试条件与 4K 对照](docs/宅地渲染与加载验收.md)

加载屏完成当前视角的植被与首帧预热后淡出。近景保留三维模型，远景树木和花丛使用从模型正面、侧面、上方预渲染的贴图。远草逐渐淡出到约 98 米。

有窗口运行时，Godot 在本机 `user://` 缓存长椅、树木和草地模型，按素材内容、引擎版本和导入规则复用。`status --json` 的 `model_cache` 中，`built` 表示新建，`hit` 表示命中。`load_ms` 从场景初始化计到可操作，启动引擎的时间另计。

新机器先执行 `.\init.cmd` 完成基础安装，再用 `.\init.cmd --rtx` 安装支持 DLSS 的引擎。仅安装标准 Godot 时，`play` 自动使用原生画质。显卡支持超分但缺少帧生成或 Reflex 时，默认使用 `dlss`。切换模式时先执行 `.\genesis.cmd close`，再选择一条启动命令。[社区 RTX Godot 4.8](https://github.com/bailaiOWO/rtx-godot/releases/tag/rtx-4.8-stable)

| 启动命令 | 渲染方式 |
| --- | --- |
| `.\genesis.cmd play --graphics balanced` | 标准 Godot，原生分辨率、2× MSAA |
| `.\genesis.cmd play --graphics dlss` | 光栅渲染，宽高各按 2/3 渲染后用 DLSS 超分 |
| `.\genesis.cmd play` 或 `.\genesis.cmd play --graphics dlss-fg` | 光栅渲染，DLSS 超分、帧生成和 Reflex，适用于支持帧生成的 RTX 40 系及以上显卡 |
| `.\genesis.cmd play --graphics rtx` | 硬件路径追踪，宽高各按 1/2 渲染后用 DLSS 光线重建与超分 |

在 `status --json` 检查实际启用的 `graphics`、`scale_3d`、`frame_generation`、`pathtracing` 和 `fps_limit`。光追模式还会显示 `rt_instances`。设备缺少所需的图形能力时可在 `warning` 查看回退原因。

`dlss-fg` 关闭引擎垂直同步，在两帧之间插入生成帧。右上角的 `Render FPS` 和 `status` 的 `fps` 只统计引擎渲染的帧。帧生成可以改善高刷新率屏幕上的运动流畅度，游戏输入和物理仍按原有频率更新。

## 从中文开始

在 Codex 直接说“把主宅的屋顶改成绿色，阳台再向外延伸一米”。项目助手约定见 `AGENTS.md`。也可独立使用终端的离线规则。

```powershell
.\genesis.cmd show
.\genesis.cmd ask "把主宅的屋顶改成绿色，阳台再向外延伸一米。" --preview
.\genesis.cmd ask "把主宅的屋顶改成绿色，阳台再向外延伸一米。" --request roof-01
.\genesis.cmd status
.\genesis.cmd capture --view front
.\genesis.cmd undo
.\genesis.cmd redo
.\genesis.cmd history
.\genesis.cmd save
```

每个独立意图用新的 `--request`。重复同一次请求须传相同 ID 和内容，服务会返回 `duplicate` 及原版本。比较版本用 `--expect 版本号`，写入时再次校验。`--preview` 返回预测版本和完整结果，存档保持在 `base_version`。加 `--json` 可取结构化输出，失败退出码为非零。`status` 是当前窗口的场景回执，窗口关闭后需先 `play`。`close` 可以从终端关闭窗口。

### 在新世界逐句演示

```powershell
.\genesis.cmd --world "山麓 01" new
.\genesis.cmd --world "山麓 01" play
.\genesis.cmd --world "山麓 01" ask "创建一平方公里的开阔平原，远处有山。"
.\genesis.cmd --world "山麓 01" ask "在平原中央建一栋两层住宅，门朝南，二楼阳台深一米。"
.\genesis.cmd --world "山麓 01" ask "把刚才那栋房子的屋顶改成红色，阳台再向外延伸两米。"
.\genesis.cmd --world "山麓 01" ask "在门前十米处修一条东西向、六米宽的路，两侧种树。"
.\genesis.cmd --world "山麓 01" ask "在门旁放一张木长椅。"
.\genesis.cmd --world "山麓 01" ask "撤销刚才的操作，再重做。"
.\genesis.cmd --world "山麓 01" ask "保存世界，关闭并重新打开。"
```

`worlds` 列出所有名字。`plain` 会清空宅地并保留平原，`sample` 重新执行基线。两者都可撤销。小样的 `python world.py play/show/plain/sample/set/undo/ask/test` 入口可继续使用，例如 `python world.py set --floors 2 --roof red --road 6 --trees on`。运行数据采用新格式，原始小样在 `.stage\Genesis`。

### 精确建造

坐标为米，Y 向上，+X 东、−X 西、+Z 南、−Z 北。中心为原点，边界 ±500。住宅中心到门槛 4 米，`gap` 从门槛量到道路中心线。门前直路垂直于出门方向，南北门配 `ew`，东西门配 `ns`。每栋住宅关联一条门前路和一张木椅，重复布置会更新原对象。房屋 1–4 层，二楼阳台 0–5 米，0 关闭阳台。道路宽 3–12 米、长 12–900 米，树距 5–30 米，实际还需符合地界和净空条件。

```powershell
.\genesis.cmd house --alias 西宅 --x -35 --z -30 --floors 2 --facing east --balcony 1
.\genesis.cmd select --target 西宅
.\genesis.cmd edit --target selected --extend 2 --roof green
.\genesis.cmd road --target 西宅 --direction ns --width 5 --length 60 --gap 10 --trees on --spacing 8
.\genesis.cmd bench --target 西宅
.\genesis.cmd remove --target 西宅 --kind bench --preview
.\genesis.cmd --help
.\genesis.cmd road --help
```

多操作数组示例可另存为 `runs\plan.json`，用 `.\genesis.cmd apply .\runs\plan.json --preview` 检查。操作名对应子命令。一个数组共用一个撤销点，任何一步失败都会取消整笔写入。

```json
[
  {"op":"edit","target":"主宅","roof":"green","extend":1},
  {"op":"road","target":"主宅","width":7,"spacing":9,"trees":true}
]
```

## 初始化、诊断和本地组件

本机已准备好。新环境使用 Windows、Python 3.13、Git 和系统 curl。程序只依赖 Python 标准库以及独立可执行程序。`init.cmd` 读取 `config.example.json`，首次复制为 `local.json`。所有相对配置都按工程根解析。已有工具可以在本地配置中指定完整路径。默认资产和备份在根目录的同级文件夹。便携工具位于 `.tools`，安装包缓存位于 `.stage`。安装器核对固定 SHA-256，复用已有可执行文件。

```powershell
.\init.cmd
.\init.cmd --all
.\genesis.cmd doctor --json
.\genesis.cmd serve
.\genesis.cmd ask "把主宅的屋顶改成绿色" --model --preview
```

基础安装包括 Godot、Blender、长椅和一张可选草地贴图。`--all` 另装 whisper.cpp、多语言 base 和 Ollama，下载约 2.5 GB 的 Qwen3 权重。Ollama 默认监听本机 11434，项目启动的服务使用 `Genesis-Assets\models\ollama`。若 Ollama 拉取时遇到本机网络重定向问题，可先执行 `.\init.cmd --cache-qwen` 从官方 registry 校验各层，再执行 `.\init.cmd --all`。已有独立服务沿用其缓存。重启电脑后用 `serve` 启动模型服务。

`ask` 默认规则模式。`--model` 仅访问本机 Ollama，模型可生成建房、修改、修路和放椅的受限操作数组。目标由程序绑定，输出经字段、范围、关系、版本和空间校验。服务不可用时提示规则模式，非法响应会失败。语音通过本地文件输入，推荐 16 kHz 单声道 PCM WAV。语音识别可能有同音字，先检查转录或预览。

```powershell
.\genesis.cmd voice "E:\录音\建造.wav" --transcribe
.\genesis.cmd voice "E:\录音\建造.wav" --preview
.\genesis.cmd voice "E:\录音\建造.wav" --model --preview
.\genesis.cmd asset list
.\genesis.cmd asset search grass
.\genesis.cmd asset fetch aerial_grass_rock
.\genesis.cmd asset verify aerial_grass_rock
.\genesis.cmd asset bench
.\genesis.cmd asset verify bench
```

Poly Haven 的 `aerial_grass_rock` 为 CC0 1K 漫反射贴图，加载后使用 mipmap 和各向异性过滤。下载按上游长度与 MD5 校验，本地按 SHA-256 验证。`asset-manifest.json` 提供基线，运行清单为资产目录的 `manifest.json`。`bench.py` 可传 `--width`、`--height`、`--depth`，默认 1.8 × 0.9 × 0.56 米。`asset bench` 在源脚本或缓存变化时调用 Blender 后台导出。缺素材时引擎使用噪声草地或程序木椅，回执中的 `grass` 和 `bench.loaded` 可区分实际来源。

## 存档、快照和恢复

`worlds\<名字>\world.json` 为唯一世界状态，包含 schema、版本、对象、撤销和重做栈、请求记录与历史。Windows 文件锁串行写入，同目录临时文件刷新后原子替换。外部手改会破坏校验。`live` 下为窗口回执和独立视角。每日第一次成功落盘自动归档。手动和里程碑快照使用独立时间戳，保留历史。快照同时保存 Git 版本、工作区变更列表、实际生成器源码、素材清单、可用贴图与 GLB、文件校验值。同一 E 盘上的快照无法防止整盘损坏。

```powershell
.\genesis.cmd snapshot
$snap = .\genesis.cmd snapshot --milestone --json | ConvertFrom-Json
$restored = "恢复-" + (Get-Date -Format yyyyMMdd-HHmmss)
.\genesis.cmd --world $restored restore $snap.path
.\genesis.cmd --world $restored show
.\genesis.cmd --world $restored play
```

`restore` 校验全部文件，只允许新世界名。恢复目录内含独立素材副本。若需历史版本代码，核对 `snapshot.json` 中的 `git` 和 `changes`，使用 `source` 下随存档归档的源码在独立目录重建。

## 验收与版本管理

```powershell
.\genesis.cmd test --json
.\genesis.cmd demo --json
git status -sb
git remote -v
```

`test` 启用真实无界面物理引擎，`demo` 另开 1080p 窗口、拍摄并重启。二者均依次建立独立 CLI 与中文规则世界，数据和报告保存在 `worlds`、`runs\<时间>\cli` 与 `runs\<时间>\rules`。`report.json` 记录步骤、ID、版本、断言、回执、快照及截图路径。人工检查 `before.png`、`after.png`、`inside.png`、`bench.png`、`two-houses.png`。模型和语音使用上面的独立复测命令。进度见 `docs/第一版验收.md`。

本机「宅地」v2 已启用写实树木和草地。窗口右上角每秒更新帧率、整机 CPU 和渲染显卡占用率。`.\genesis.cmd capture --view hud` 可保留读数，`--view garden` 可查看花草近景。[实机对照、素材要求和验收结果](docs/宅地植被与性能验收.md)

项目使用 [GitHub 私有仓库的 main 分支](https://github.com/ArthurUdy/Genesis)。仓库保留源码、基线、素材清单和验收记录。要在另一台机器重现本机宅地，请复制包含世界数据和 GLB 的里程碑快照，按上面的步骤恢复到新世界。

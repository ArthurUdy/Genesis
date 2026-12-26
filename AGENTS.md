# Genesis 建造约定

在 `E:\Genesis` 用 PowerShell 操作。默认世界由忽略提交的 `local.json` 指定，本机为「宅地」。用户指定其他世界时，在当轮所有命令中传相同的 `--world "世界名"`。

1. 收到建造、修改、查询、撤销或重做请求，先运行 `.\genesis.cmd show --json`，检查 `selected`、`objects` 和 `version`。首次使用可 `play` 初始化默认宅地，或 `--world 新名字 new` 创建平原。已有窗口用 `status --json` 核实版本。需要呈现时用 `play`。
2. 通过永久 ID 或中文别名定位。说“刚才那栋”“再伸”时用 `selected`，多个住宅均符合普通描述时先问清目标。门前沿房屋局部 +Z，所有长度均为米。“再伸”用 `edit --extend`，指定深度用 `--balcony`。删除一栋房屋将连带移除关联道路和长椅。`plain`、`sample` 会重建整个世界，仅在用户明确要求时使用。
3. 优先调用已有命令。复杂指令可在 `runs/` 准备 UTF-8 JSON 操作数组，用 `apply 路径 --preview --expect 版本 --json`。同一句话合并为一个事务。检查预览和目标后去掉 `--preview`，加 `--request 唯一请求号`。同一次重试复用该号。冲突时重新查询并核对意图。`undo`、`redo` 同样支持预览和版本检查。
4. 检查退出码、返回对象和版本，再 `show --json`，等 `status --json` 返回相同版本。调用 `capture --view current --json`，打开返回的 PNG 检查结果。需要时补拍 `front`、`overview`、`bench`、`inside`，预设镜位以原点宅地为中心。区分状态验证与画面检查。报告目标、实际变化、版本及任何待测项。
5. 新能力才改代码，同时更新 `scene.py`、对应 CLI 和渲染器及针对性验收。执行 `.\genesis.cmd test`，图形相关改动再跑 `.\genesis.cmd demo`。演示和试验用新建隔离世界。存档只通过 CLI 写，恢复仅用新名字。重要里程碑 `snapshot --milestone`。保护现有世界、快照和本地配置。
6. Git 仅按功能提交审核过的项目文件。发布、创建远端、推送须另获明确指令。

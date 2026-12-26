"""Genesis · 本地 3D 宅地。米制，+X 东、+Z 南、+Y 上。"""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import time

import assets
from common import CFG, ROOT, ASSETS, read, lock, local_api
import language
import runtime
import scene
import store


class Parser(argparse.ArgumentParser):
    def error(self, message):
        raise ValueError(message + "，详见 --help")


def parse_args(argv):
    global_options = Parser(add_help=False, allow_abbrev=False)
    global_options.add_argument("--world", default=CFG["default_world"], help="命名世界")
    global_options.add_argument("--json", action="store_true", help="结构化输出")
    global_options.add_argument("--preview", action="store_true", help="仅预览编辑")
    global_options.add_argument("--expect", type=int, help="预期世界版本")
    global_options.add_argument("--request", help="请求 ID，重试时复用")
    opts, rest = global_options.parse_known_args(argv)
    p = Parser(description=__doc__, parents=[global_options], allow_abbrev=False)
    sub = p.add_subparsers(dest="cmd", required=True)
    for key, desc in {
        "new":"创建空白世界", "doctor":"环境诊断",
        "worlds":"列出世界", "show":"查询对象和版本", "history":"操作记录",
        "plain":"重置为平原", "sample":"重建示例", "undo":"撤销", "redo":"重做",
        "meadow":"铺设写实草地和混合植被",
        "save":"保存", "status":"检查窗口、帧率和 CPU/GPU 占用率", "close":"关闭窗口", "serve":"启动本机 Ollama",
        "test":"隔离世界自动验收", "demo":"有窗口双流程验收"
    }.items():
        sub.add_parser(key, help=desc)
    play = sub.add_parser("play", help="启动窗口，首次创建示例宅地")
    play.add_argument("--graphics", choices=scene.GRAPHICS_MODES,
                      help=f"默认 {scene.DEFAULT_GRAPHICS} 超分与帧生成，balanced 原生分辨率，dlss 超分，rtx 路径追踪与 DLSS")
    sub.add_parser("time", help="设置窗口内的时间").add_argument("minutes", type=scene.clock_minutes, metavar="HH:MM")
    sub.add_parser("restore", help="校验快照并恢复到新世界").add_argument("path", type=Path)
    sub.add_parser("snapshot", help="归档快照").add_argument("--milestone", action="store_true")
    sub.add_parser("capture", help="窗口截图").add_argument("--view", default="current",
        choices=["current","hud","front","inside","overview","bench","garden","plain"],
        help="hud 保留当前画面的操作提示和性能读数")
    sub.add_parser("apply", help="运行本地 JSON 操作数组").add_argument("path", type=Path)
    for kind in ("house", "edit", "road", "bench", "select", "remove"):
        child = sub.add_parser(kind, help="参数化操作 " + kind, allow_abbrev=False)
        for key in scene.FIELDS[kind]:
            settings = {"required": key == "kind" or kind == "select"}
            if key in scene.RANGES:
                settings.update(type=int if key == "floors" else float, help=str(scene.RANGES[key]))
            elif key in scene.ENUMS:
                settings.update(choices=scene.ENUMS[key])
            elif key == "trees":
                settings.update(choices=["on","off"])
            child.add_argument("--" + key, **settings)
    legacy = sub.add_parser("set", help="小样兼容入口")
    legacy.add_argument("--floors", type=int, choices=range(5))
    legacy.add_argument("--roof", choices=scene.ROOFS)
    legacy.add_argument("--road", type=int)
    legacy.add_argument("--trees", choices=["on","off"])
    legacy.add_argument("--target")
    for key in ("ask", "voice"):
        child = sub.add_parser(key, help="中文指令" if key == "ask" else "本地转录和中文指令")
        child.add_argument("--model", action="store_true", help="调用本机 Ollama，默认规则模式")
        if key == "voice":
            child.add_argument("audio", type=Path)
            child.add_argument("--transcribe", action="store_true")
        else:
            child.add_argument("text")
    asset = sub.add_parser("asset", help="素材清单、检索、下载、校验、生成")
    asset.add_argument("action", choices=["list","search","fetch","verify","bench"])
    asset.add_argument("key", nargs="?")
    args = p.parse_args(rest)
    vars(args).update(vars(opts))
    return args


def public(data):
    result = {k: data[k] for k in ("version","schema_version","preview","base_version","warning",
                                    "duplicate","applied_version") if k in data}
    result.update(data["state"])
    if data["history"]:
        result["last"] = data["history"][-1]
    return result


def legacy_ops(args, state):
    target = args.target or state["selected"]
    if args.floors == 0:
        return [dict(op="remove", kind="house", target=target)] if target else [dict(op="plain")]
    ops = []
    patch = {k: v for k, v in vars(args).items() if k in ("floors","roof") and v is not None}
    if not target:
        ops.append(dict(op="house", **patch))
        target = "selected"
    elif patch:
        ops.append(dict(op="edit", target=target, **patch))
    if args.road == 0:
        ops.append(dict(op="remove", target=target, kind="road"))
    elif args.road is not None or args.trees is not None:
        road = dict(op="road", target=target)
        if args.road is not None:
            road["width"] = args.road
        if args.trees is not None:
            road["trees"] = args.trees == "on"
        ops.append(road)
    return ops


def doctor():
    info = dict(python=sys.version.split()[0], executable=sys.executable, root=str(ROOT),
                git=store.git("--version"), files={k: str(v) for k, v in CFG.items()})
    for key in ("godot","blender","ollama","whisper"):
        if not CFG[key].is_file():
            info[key] = "缺失，请执行 init.cmd --all"
            continue
        if key == "whisper":
            info[key] = dict(cli=True, model=(ASSETS / "models/ggml-base.bin").exists())
            continue
        out = subprocess.run([CFG[key], "--version"], capture_output=True, timeout=20)
        info[key] = (out.stdout or out.stderr).decode(errors="replace").strip().splitlines()[:2]
    try:
        info["models"] = [m["name"] for m in local_api("tags", timeout=3)["models"]]
    except OSError:
        info["models"] = "本机模型服务离线，使用规则模式"
    info["assets"] = {}
    for key in ("bench", assets.GRASS):
        try:
            info["assets"][key] = assets.verify(key)["sha256"]
        except ValueError as exc:
            info["assets"][key] = str(exc)
    return info


def run(args):
    cmd = args.cmd
    folder = store.directory(args.world)
    live = folder / "live"
    if args.preview and cmd not in {*scene.FIELDS, "set", "sample", "ask", "voice", "apply"}:
        raise ValueError("--preview 仅适用于世界编辑")
    if cmd == "doctor":
        return doctor()
    if cmd in ("demo", "test"):
        import acceptance
        return acceptance.run(window=cmd == "demo")
    if cmd == "worlds":
        return dict(worlds=sorted(p.parent.name for p in CFG["worlds"].glob("*/world.json")))
    if cmd == "serve":
        from setup_local import serve
        return serve()
    if cmd == "asset":
        if args.action == "list":
            return assets.catalog()
        if args.action == "bench":
            return assets.bench()
        if not args.key:
            raise ValueError("需要素材 ID 或搜索词")
        return {"fetch": assets.fetch, "verify": assets.verify, "search": assets.search}[args.action](args.key)
    if cmd == "new":
        return public(store.create(folder))
    if cmd == "restore":
        return public(store.restore(args.path, folder))
    if cmd == "snapshot":
        with lock(folder / "write.lock"):
            return dict(path=str(store.snapshot(folder, "milestone" if args.milestone else "manual")))
    if cmd == "play":
        if not (folder / "world.json").exists():
            store.create(folder, baseline=True)
        return runtime.play(folder, args.graphics)
    if cmd in ("status", "capture", "close", "time"):
        if not (live / "receipt.json").exists():
            raise ValueError("请先 play")
        if cmd == "close":
            runtime.command(live, "status", timeout=3)
        if cmd == "time":
            return runtime.command(live, cmd, minutes=args.minutes, timeout=8)
        return runtime.command(live, cmd, getattr(args, "view", "current"), 8) or dict(closing=True)
    metadata = {}
    if cmd == "voice":
        args.text = language.transcribe(args.audio)
        metadata["transcript"] = args.text
        if args.transcribe:
            return metadata
    if cmd in ("plain","sample","set") and not (folder / "world.json").exists() and not args.preview:
        store.create(folder)
    data = store.load(folder)
    if cmd == "show":
        return public(data)
    if cmd == "history":
        return dict(version=data["version"], history=data["history"])
    expected = args.expect if args.expect is not None else data["version"]
    fingerprint = None
    reopen = False
    if cmd in ("ask","voice"):
        ops, metadata["mode"] = language.parse(args.text, data["state"], args.model)
        fingerprint = args.text
        reopen = "关闭并重新打开" in args.text and ops == [{"op":"save"}]
    elif cmd == "set":
        ops = legacy_ops(args, data["state"])
    elif cmd in ("apply","sample"):
        ops = read(args.path if cmd == "apply" else ROOT / "baseline.json")
    else:
        op = {k: v for k, v in vars(args).items() if k in scene.FIELDS[cmd] and v is not None}
        if "trees" in op:
            op["trees"] = op["trees"] == "on"
        ops = [dict(op=cmd, **op)]
    result = store.transaction(folder, ops, expected, args.request, args.preview, fingerprint)
    if reopen and not args.preview and not result.get("duplicate"):
        if (live / "receipt.json").exists():
            runtime.command(live, "close")
            time.sleep(.6)
        metadata["reopened"] = runtime.play(folder)
    return dict(public(result), **metadata)


def main(argv):
    args = parse_args(argv)
    result = run(args)
    if args.json:
        print(json.dumps(result, ensure_ascii=False))
    elif "objects" in result:
        mode = result.get("mode", "")
        label = "预览" if result.get("preview") else "当前"
        print(f"{args.world} · {label} v{result['version']} · 选中 {result['selected']} {mode}")
        for item in result["objects"].values():
            desc = {k: item[k] for k in ("position","facing","size","floors","roof","balcony",
                                         "width","gap","spacing","trees","planting") if k in item}
            print(item["id"], item["alias"], json.dumps(desc, ensure_ascii=False))
        for key in ("last","warning","duplicate","transcript","reopened"):
            if key in result:
                print(key, json.dumps(result[key], ensure_ascii=False))
    else:
        print(json.dumps(result, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    if not os.environ.get("PYTHONUTF8"):
        sys.stdout.reconfigure(encoding="utf-8")
        sys.stderr.reconfigure(encoding="utf-8")
    try:
        main(sys.argv[1:])
    except (ValueError, OSError, KeyError, TypeError, subprocess.SubprocessError, AssertionError) as exc:
        msg = str(exc) or type(exc).__name__
        if "--json" in sys.argv:
            print(json.dumps(dict(error=msg), ensure_ascii=False))
        else:
            print("错误：" + msg, file=sys.stderr)
        sys.exit(1)

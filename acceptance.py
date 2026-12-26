"""Black-box CLI exercises plus live Godot probes in disposable named worlds."""
from datetime import datetime
import json
from pathlib import Path
import subprocess
import sys
from unittest.mock import patch

from common import ASSETS, CFG, ROOT, RUNS, atomic, lock, sha
import assets
import runtime
import store

STEPS = [
    ("plain", ["plain"], "创建一平方公里的开阔平原，远处有山。"),
    ("before", ["house","--floors","2","--facing","south","--balcony","1"],
     "在平原中央建一栋两层住宅，门朝南，二楼阳台深一米。"),
    ("after", ["edit","--target","selected","--roof","red","--extend","2"],
     "把刚才那栋房子的屋顶改成红色，阳台再向外延伸两米。"),
    ("road", ["road","--direction","ew","--gap","10","--width","6","--trees","on"],
     "在门前十米处修一条东西向、六米宽的路，两侧种树。"),
    ("bench", ["bench"], "在门旁放一张木长椅。"),
    ("undo", ["undo"], "撤销刚才的操作。"),
    ("redo", ["redo"], "重做。"),
    ("save", ["save"], "保存世界。")
]


def require(ok, reason):
    if not ok:
        raise AssertionError(reason)


def cli(name, *args, fail=False):
    proc = subprocess.run([sys.executable, "-X", "utf8", ROOT / "world.py", "--json",
                           "--world", name, *args], capture_output=True, encoding="utf8", timeout=90)
    require((proc.returncode != 0) == fail, f"{name} {args} {proc.stderr} {proc.stdout[:350]}")
    result = json.loads(proc.stdout)
    require(("error" in result) == fail, str(args))
    return result


def check_step(key, objects, saved):
    require(objects["land"]["size"] == [1000,.2,1000], "平原尺寸")
    if key == "plain":
        require(len(objects) == 1, "平原初始对象")
        return "1000 × 1000 m"
    home = objects["house-0001"]
    require(home["floors"] == 2 and home["facing"] == "south" and home["position"] == [0,0,0], "住宅参数")
    if key == "before":
        require(home["balcony"] == 1 and home["roof"] == "slate", "初始阳台")
        return "两层、朝南、阳台 1 m"
    require(home["balcony"] == 3 and home["roof"] == "red", "增量与屋顶")
    if key == "after":
        return "同一 ID、红顶、阳台 3 m"
    road = objects["road-0002"]
    require(road["position"] == [0,0,14] and road["width"] == 6 and road["direction"] == "ew", "道路中心")
    require(len(road["tree_positions"]) == 28 and all(
        abs(x) >= 10 and abs(z - 14) == 5 for x, _, z in road["tree_positions"]), "树列净空")
    if key == "road":
        return "门前 10 m，路宽 6 m，28 棵树避让入口"
    if key == "undo":
        require(objects == saved["road"], "撤销必须只影响长椅")
        return "仅移除长椅"
    require(objects["bench-0003"]["asset"]["url"] == "project:bench.py", "缺少长椅来源")
    if key in ("redo","save"):
        require(objects == saved["bench"], "重做或保存改变了核心对象")
    return "长椅 ID、引用及其余对象一致"


def stop(proc, session):
    if proc.poll() is None:
        runtime.command(session, "close")
        try:
            proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            proc.terminate()
            raise
    log = (session / "godot.log").read_text(encoding="utf8")
    require(proc.returncode == 0 and "ERROR:" not in log, log[-1200:])


def shot(session, tag, angle):
    result = runtime.command(session, "capture", angle)
    file = session / (tag + ".png")
    Path(result["screenshot"]).replace(file)
    require(file.stat().st_size > 40000, "截图为空")
    return str(file)


def check_physics(session):
    probe = runtime.command(session, "physics")
    checks = probe["checks"]
    require(checks["reset"] and checks["flight_height"] > 20, "飞行与复位")
    require(all(checks[key][3] for key in ["entry","wall","bench"]), "地面碰撞")
    require(checks["entry"][2] < 2 and .12 < checks["entry"][1] < .2, "无法从门进入")
    require(4.25 < checks["wall"][2] < 4.45, "穿墙")
    require(5.6 < checks["bench"][2] < 5.85, "长椅碰撞")
    bench = probe["bench"]
    require(bench["loaded"] and len(bench["materials"]) == 2 and abs(bench["bottom"]) < .01, "GLB 材质或悬空")
    require(all(abs(x-y) < .01 for x,y in zip(bench["size"], [1.8,.9,.56])), "长椅比例")
    return probe


def check_daylight(session, initial, window):
    samples = {}
    for minutes in (0, 360, 720, 1080, 1439):
        state = runtime.command(session, "time", minutes=minutes)
        label = f"{minutes // 60:02d}:{minutes % 60:02d}"
        require(state["time"] == label and state["version"] == initial["version"], "时钟或世界版本异常")
        require(all(abs(a+b) < .001 for a,b in zip(state["sun"], state["moon"])), "日月位置不同步")
        samples[label] = state["sun"]
        if window and minutes == 0:
            shot(session, "night", "current")
    require(samples["00:00"][1] < 0 < samples["12:00"][1], "昼夜高度错误")
    require(samples["06:00"][0] > .99 and samples["18:00"][0] < -.99, "日出日落方位错误")
    hour, minute = map(int, initial["time"].split(":"))
    runtime.command(session, "time", minutes=hour*60+minute)
    return samples


def check_dlss(folder, session, mode=None):
    proc, _ = runtime.launch(folder, session, testing=True, graphics=mode)
    try:
        state = runtime.command(session, "status")
        requested = mode or "dlss-fg"
        require(not state["pathtracing"], "DLSS 光栅模式误开了路径追踪")
        require(state["graphics"] in ("balanced", "dlss", requested), "DLSS 模式异常")
        require(state["frame_generation"] == (state["graphics"] == "dlss-fg"), "帧生成状态异常")
        if state["graphics"] != requested:
            require(state.get("warning"), "图形模式回退缺少原因")
        if state["graphics"] != "balanced":
            require(abs(state["scale_3d"] - 2 / 3) < .001, "DLSS 超分比例异常")
        return state
    finally:
        stop(proc, session)


def reject_cases(folder, session):
    name = folder.name
    path = folder / "world.json"
    digest = sha(path)
    batch = session / "invalid.json"
    atomic(batch, [{"op":"edit","target":"主宅","roof":"green"},{"op":"road","target":"主宅","width":23}])
    cases = [["road","--target","主宅","--width","23"], ["edit","--roof","green"],
             ["edit","--roof","green","--target","主宅","--expect","1"],
             ["house","--x","499"], ["house"], ["ask","把房子复制到任意路径"], ["apply",batch],
             ["edit","--target","主宅","--extend","1","--request","after"]]
    failures = [cli(name,*args,fail=True)["error"] for args in cases]
    with lock(folder / "write.lock"):
        failures.append(cli(name,"undo",fail=True)["error"])
    require(sha(path) == digest, "失败操作改动了世界")
    cardinal = name + "-east"
    cli(cardinal,"new")
    cli(cardinal,"house","--facing","east","--x","3","--z","11")
    rotated = cli(cardinal,"road","--direction","ns","--length","60","--spacing","8")
    road = rotated["objects"]["road-0002"]
    require(road["position"] == [17,0,11] and len(road["tree_positions"]) == 12, "朝东门前的南北路")
    require(all(abs(x-17) == 5 and abs(z-11) >= 8 for x,_,z in road["tree_positions"]), "旋转后树列净空")
    corrupt = store.directory(name + "-damaged")
    atomic(corrupt / "world.json", path.read_bytes()[:-9])
    before = sha(corrupt / "world.json")
    failures.append(cli(corrupt.name,"undo",fail=True)["error"])
    require(sha(corrupt / "world.json") == before, "损坏的存档被覆盖")
    return failures


def check_trees(name, session, proc, previous, window):
    args = ["road","--target","house-0001","--planting","natural","--expect",str(previous["version"])]
    preview = cli(name,*args,"--preview")
    result = cli(name,*args,"--request","natural-trees")
    road = result["objects"]["road-0002"]
    require(preview["objects"] == result["objects"], "树木预览与实景布局不一致")
    models = {entry["model"] for entry in road["tree_instances"]}
    require(len(road["tree_positions"]) == 28 and len(models) == 25, "写实树木数量或变体错误")
    require(len({z for x,_,z in road["tree_positions"]}) > 10, "路边树木未错落分布")
    initial = runtime.wait_file(session/"receipt.json",lambda r:r["version"] == result["version"],proc)
    require(initial["trees"]["loaded"] == 28 and initial["changed"] == ["road-0002"], "写实树木加载失败")
    for command in ["undo","redo"]:
        updated = cli(name,command)
        expected = previous if command == "undo" else result
        require(updated["objects"] == expected["objects"], "树木撤销或重做不一致")
        receipt = runtime.wait_file(session/"receipt.json",lambda r:r["version"] == updated["version"],proc)
        require(receipt["trees"]["loaded"] == (0 if command == "undo" else 28), "树木热更新失败")
    require(receipt["trees"]["models"] == 25 and receipt["trees"]["woodland"] > 0, "远景或树种缺失")
    if window:
        require(receipt["trees"]["impostors"] == 3, "远景树贴图缺失")
        shot(session,"trees","overview")
        shot(session,"trees-current","current")
    return updated


def check_meadow(name, session, proc, previous, window):
    args = ["meadow","--expect",str(previous["version"])]
    preview = cli(name,*args,"--preview")
    result = cli(name,*args,"--request","meadow")
    require(preview["objects"] == result["objects"] and previous["selected"] == result["selected"],
            "草地预览或选中对象错误")
    changed = [k for k,v in previous["objects"].items() if result["objects"][k] != v]
    require(changed == ["land"], "铺设草地影响其他对象")
    for action in ["apply","undo","redo"]:
        if action != "apply":
            result = cli(name,action)
        receipt = runtime.wait_file(session/"receipt.json",lambda r:r["version"] == result["version"],proc)
        require(receipt["changed"] == ["land"], "草地热更新影响其他对象")
        if action == "undo":
            require(not receipt["meadow"] and result["objects"] == previous["objects"], "草地撤销错误")
        else:
            cover = receipt["meadow"]
            require(cover["surfaces"] == 3 and cover["border_plants"] > 0 and cover["local_plants"] > 0,
                    "地表或花草未加载")
    if window:
        require(cover["impostors"] >= cover["species_groups"] and cover["field_radius"] >= 90, "远景花草缺失")
        shot(session,"garden","garden")
        shot(session,"garden-overview","overview")
    return result


def pipeline(base, name, chinese, window):
    session = base / ("rules" if chinese else "cli")
    folder = store.directory(name)
    cli(name,"new")
    proc, initial = runtime.launch(folder,session,True,not window,graphics="balanced")
    steps, saved = [], {}
    report = dict(world=name, initial=initial, steps=steps)
    try:
        for index,(key,command,text) in enumerate(STEPS,1):
            args = ["ask",text] if chinese else command
            args += ["--request",key,"--expect",str(index-1)]
            if key == "after":
                original = sha(folder / "world.json")
                preview = cli(name,*args,"--preview")
                require(preview["preview"] and sha(folder / "world.json") == original, "预览发生写入")
            result = cli(name,*args)
            if chinese:
                require(result["mode"] == "规则模式", "中文入口错误")
            require(result["version"] == index, "场景版本错误")
            if key == "after":
                retry = cli(name,*args)
                require(retry["duplicate"] and retry["version"] == index and
                        retry["objects"] == preview["objects"], "重试重复应用了增量")
            saved[key] = result["objects"]
            assertion = check_step(key,saved[key],saved)
            receipt = runtime.wait_file(session / "receipt.json",lambda r: r["version"] == index,proc)
            require(set(receipt["nodes"]) == set(saved[key]), "渲染对象不一致")
            require(receipt["nodes"]["land"] == initial["nodes"]["land"] and
                    receipt["camera"] == initial["camera"] and receipt["player"] == initial["player"],
                    "热更新重置了场景或角色")
            item = dict(command=args, version=index, ids=list(saved[key]), assertion=assertion, changed=receipt["changed"])
            if window:
                angle = {"plain":"plain","road":"overview","bench":"bench"}.get(key,"front")
                item["screenshot"] = shot(session,key,angle)
            steps.append(item)
            atomic(session / "report.json",report)
        report["physics"] = check_physics(session)
        report["daylight"] = check_daylight(session, report["physics"], window)
        cli(name,"time","24:00",fail=True)
        if window:
            metrics = runtime.command(session, "status")
            require(metrics["fps_limit"] == 60 and metrics["graphics"] == "balanced", "原生图形模式异常")
            require(not metrics["frame_generation"] and not metrics["pathtracing"], "原生图形特性异常")
            require(metrics["fps"] > 0, "帧率读数缺失")
            for field in ("cpu_percent", "gpu_percent"):
                value = metrics[field]
                if field == "gpu_percent" and not metrics["device"].startswith("NVIDIA"):
                    require(value is None, "未支持的显卡应显示缺测")
                else:
                    require(isinstance(value, (int, float)) and 0 <= value <= 100, f"{field} 读数异常")
            report["hud"] = shot(session,"hud","hud")
            report["inside"] = shot(session,"inside","inside")
        if chinese:
            both = cli(name,"ask","撤销刚才的操作，再重做。")
            require(both["objects"] == saved["save"], "复合撤销重做")
        second = cli(name,"house","--alias","东宅","--x","24","--z","-6")
        before = runtime.wait_file(session / "receipt.json",lambda r: r["version"] == second["version"],proc)
        edited = cli(name,"edit","--target","东宅","--roof","green")
        after = runtime.wait_file(session / "receipt.json",lambda r: r["version"] == edited["version"],proc)
        require(after["changed"] == ["house-0004"] and all(
            before["nodes"][k] == after["nodes"][k] for k in saved["save"]), "无关物体发生重建")
        require(all(edited["objects"][k] == v for k,v in saved["save"].items()), "局部编辑影响其他对象")
        report["local_edit"] = after
        if window:
            report["overview"] = shot(session,"two-houses","overview")
        report["rejections"] = reject_cases(folder,session)
        if not chinese and (ASSETS / assets.TREE_PACK).exists():
            edited = check_trees(name,session,proc,edited,window)
            report["trees"] = edited["objects"]["road-0002"]["tree_asset"]
        if not chinese and (ASSETS / assets.MEADOW_PACK).exists():
            edited = check_meadow(name,session,proc,edited,window)
            report["meadow"] = edited["objects"]["land"]["meadow_asset"]
    finally:
        stop(proc,session)
    reopened, receipt = runtime.launch(folder,session / "reopened",True,not window,graphics="balanced")
    try:
        require(cli(name,"show")["objects"] == edited["objects"] and receipt["bench"]["loaded"]
                and set(receipt["nodes"]) == set(edited["objects"]), "重启不一致")
        report["reopened"] = receipt
        if window:
            require(receipt["model_cache"].get("bench.glb") == "hit", "长椅缓存未复用")
            if "meadow" in report:
                require(receipt["model_cache"].get("meadow.glb") == "hit" and
                        receipt["meadow"]["field_plants"] > 0, "草地缓存或进场预加载失败")
            if "trees" in report:
                require(receipt["model_cache"].get("trees.glb") == "hit", "树木缓存未复用")
    finally:
        stop(reopened,session / "reopened")
    if window and not chinese:
        report["default_graphics"] = check_dlss(folder, session / "default")
        if CFG["rtx"].is_file():
            report["dlss"] = check_dlss(folder, session / "dlss", "dlss")
        with patch.dict(CFG, rtx=session / "missing-rtx.exe"):
            fallback = check_dlss(folder, session / "standard-only")
            require(fallback["graphics"] == "balanced", "缺少 RTX 引擎时应回退到原生模式")
            report["standard_only"] = fallback
    snap = cli(name,"snapshot","--milestone")["path"]
    restored = store.directory(name + "-restore")
    restored_state = cli(restored.name,"restore",snap)
    require(restored_state["objects"] == edited["objects"] and
            sha(restored / "world.json") == sha(folder / "world.json"), "恢复校验失败")
    check, receipt = runtime.launch(restored,session / "restored",True,True)
    stop(check,session / "restored")
    require(receipt["bench"]["loaded"] and receipt["version"] == edited["version"], "恢复后无法加载资产")
    if "trees" in report:
        require(receipt["trees"]["loaded"] == 28, "恢复后树木丢失")
    if "meadow" in report:
        require(receipt["meadow"]["surfaces"] == 3, "恢复后草地丢失")
    report.update(snapshot=snap, restored=str(restored))
    missing = session / "missing"
    missing.mkdir()
    check, receipt = runtime.launch(restored,session / "fallback",True,True,missing)
    stop(check,session / "fallback")
    require(not receipt["bench"]["loaded"] and not receipt["grass"] and
            sha(restored / "world.json") == sha(folder / "world.json"), "缺失资产回退出错")
    report["fallback"] = receipt
    atomic(session / "report.json",report)
    return dict(name=name, steps=len(steps), path=str(session / "report.json"), snapshot=snap,
                rejected=len(report["rejections"]), restored=str(restored))


def run(window=False):
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S-%f")
    base = RUNS / stamp
    results = []
    for mode in ("cli","rules"):
        results.append(pipeline(base,mode+"-"+stamp,mode=="rules",window))
    return dict(window=window, runs=results)

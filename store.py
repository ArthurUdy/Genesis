from copy import deepcopy
from datetime import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
from uuid import uuid4

import assets
from common import ROOT, CFG, ASSETS, read, atomic, lock, sha
import scene


def directory(name):
    if not re.fullmatch(r"[\w -]{1,60}", name) or name != name.strip() or os.path.isreserved(name):
        raise ValueError("世界名请用中英文、数字、空格、横线或下划线")
    return CFG["worlds"] / name


def encode(data):
    body = json.dumps(data, ensure_ascii=False, indent=2, allow_nan=False)
    digest = hashlib.sha256(body.encode()).hexdigest()
    return (body[:-2] + ',\n  "integrity": "' + digest + '"\n}').encode()


def load(folder):
    path = folder / "world.json"
    if not path.is_file():
        raise ValueError("世界不存在，请运行 new 或 play")
    try:
        raw = path.read_bytes()
        data = json.loads(raw)
        data.pop("integrity")
        if data["schema_version"] != 1 or raw != encode(data):
            raise ValueError("版本或校验值错误")
        scene.validate(data["state"])
        return data
    except (ValueError, TypeError, KeyError, AttributeError) as exc:
        raise ValueError("存档损坏，请用 restore 恢复至新世界：" + str(exc)) from exc


def git(*args):
    result = subprocess.run(["git", *args], cwd=ROOT, capture_output=True)
    return result.stdout.decode("utf8", "replace").strip() if not result.returncode else "未提交"


def snapshot(folder, tag="manual"):
    data = load(folder)
    now = datetime.now()
    base = CFG["backups"] / folder.name
    name = now.strftime("%Y-%m-%d") + "-" + tag
    if tag != "daily":
        name += now.strftime("-%H%M%S-%f")
    dest = base / name
    if dest.exists() and tag == "daily":
        return dest
    base.mkdir(parents=True, exist_ok=True)
    temp = Path(tempfile.mkdtemp(dir=base))
    shutil.copyfile(folder / "world.json", temp / "world.json")
    sources = [*ROOT.glob("*.py"), *ROOT.glob("*.cmd"), *ROOT.glob("demo/*.gd*"),
               *ROOT.glob("demo/*.tscn"), ROOT / "demo/project.godot", ROOT / "demo/wallpaper.jpg", ROOT / "baseline.json",
               ROOT / "config.example.json", ROOT / "asset-manifest.json"]
    for path in sources:
        if path.is_file():
            dst = temp / "source" / path.relative_to(ROOT)
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(path, dst)
    local = folder / "assets/manifest.json"
    catalog = read(local) if local.is_file() else assets.catalog()
    atomic(temp / "assets.json", catalog)
    # Include the exact GLB, even if a future Blender export changes its bytes.
    files = {"bench": "models/bench.glb", assets.GRASS: "textures/aerial_grass_rock.jpg"}
    for key, field, relative in (("trees","tree_asset",assets.TREE_PACK),
                                 ("meadow","meadow_asset",assets.MEADOW_PACK)):
        digests = {obj[field]["sha256"] for state in [data["state"], *data["undo"], *data["redo"]]
                   for obj in state["objects"].values() if field in obj}
        if digests:
            if digests != {catalog.get(key, {}).get("sha256")}:
                raise ValueError("快照需要的素材包版本与清单不符 " + key)
            files[key] = relative
    for key, relative in files.items():
        ref = catalog.get(key)
        if not ref:
            continue
        if ref["path"] != relative:
            raise ValueError("资产清单路径与生成器不匹配")
        source = (local.parent if local.is_file() else ASSETS) / relative
        if not source.is_file() or sha(source) != ref["sha256"]:
            if key in ("trees", "meadow"):
                raise ValueError("素材包丢失或已损坏 " + key)
            continue
        dest_file = temp / "assets" / relative
        dest_file.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, dest_file)
    info = dict(world=folder.name, version=data["version"], git=git("rev-parse", "HEAD"),
                changes=git("status", "--porcelain"), created=now.isoformat(),
                files={p.relative_to(temp).as_posix(): sha(p) for p in temp.rglob("*") if p.is_file()})
    atomic(temp / "snapshot.json", info)
    temp.rename(dest)
    return dest


def restore(src, folder):
    src = Path(src).resolve()
    info = read(src / "snapshot.json")
    if "world.json" not in info["files"] or "assets.json" not in info["files"]:
        raise ValueError("快照索引不完整")
    for key, digest in info["files"].items():
        path = (src / key).resolve()
        if not path.is_relative_to(src) or sha(path) != digest:
            raise ValueError("快照校验失败 " + key)
    data = load(src)
    if data["version"] != info["version"]:
        raise ValueError("快照版本不一致")
    with lock(folder / "write.lock"):
        ensure_new(folder)
        for key in ("models/bench.glb", "textures/aerial_grass_rock.jpg", assets.TREE_PACK, assets.MEADOW_PACK):
            if "assets/" + key in info["files"]:
                atomic(folder / "assets" / key, (src / "assets" / key).read_bytes())
        atomic(folder / "assets/manifest.json", (src / "assets.json").read_bytes())
        atomic(folder / "world.json", encode(data))
        return load(folder)


def ensure_new(folder):
    if (folder / "world.json").exists():
        raise ValueError("世界已存在，请换一个 --world 名称")


def fresh():
    return dict(schema_version=1, version=0, next_id=1, state=scene.empty(),
                undo=[], redo=[], history=[], requests={})


def create(folder, baseline=False):
    with lock(folder / "write.lock"):
        ensure_new(folder)
        data = fresh()
        if baseline:
            for op in read(ROOT / "baseline.json"):
                scene.apply(data, op, folder)
        scene.validate(data["state"])
        atomic(folder / "world.json", encode(data))
        daily(folder, data)
        return data


def daily(folder, data):
    try:
        snapshot(folder, "daily")
    except (OSError, ValueError) as exc:
        data["warning"] = f"存档已写入，每日快照失败，请手动 snapshot：{exc}"


def transaction(folder, ops, expected=None, request=None, preview=False, fingerprint=None):
    if not isinstance(ops, list) or not 1 <= len(ops) <= 16:
        raise ValueError("请提供 1 到 16 个有效操作")
    request = request or uuid4().hex
    signature = json.dumps(fingerprint or ops, ensure_ascii=False, sort_keys=True)
    with lock(folder / "write.lock"):
        data = load(folder)
        previous = data["requests"].get(request)
        if previous:
            if previous["signature"] != signature:
                raise ValueError("请求 ID 已被另一操作使用")
            return dict(data, duplicate=True, applied_version=previous["version"])
        if expected is not None and data["version"] != expected:
            raise ValueError(f"版本冲突，当前 v{data['version']}，请重新 show")
        for op in ops:
            scene.check(op)
        kinds = {op["op"] for op in ops}
        if kinds & {"undo", "redo"} and kinds - {"undo", "redo"}:
            raise ValueError("请将撤销或重做与建造分开")
        old = deepcopy(data["state"])
        for op in ops:
            scene.apply(data, op, folder)
        scene.validate(data["state"])
        if not kinds & {"undo", "redo"} and old != data["state"]:
            data["undo"].append(old)
            data["redo"].clear()
        data["version"] += 1
        data["history"].append(dict(version=data["version"], request=request, ops=ops,
                                    at=datetime.now().isoformat(timespec="seconds")))
        data["requests"][request] = dict(signature=signature, version=data["version"])
        if preview:
            return dict(data, preview=True, base_version=data["version"] - 1)
        atomic(folder / "world.json", encode(data))
        daily(folder, data)
        return data

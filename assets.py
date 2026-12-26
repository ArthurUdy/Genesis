import hashlib
import json
import re
import subprocess
import tempfile
from pathlib import Path

from common import ASSETS, CFG, ROOT, atomic, download, lock, read, sha

CATALOG = ASSETS / "manifest.json"
GRASS = "aerial_grass_rock"
TREE_PACK = "models/trees.glb"
MEADOW_PACK = "models/meadow.glb"


def catalog():
    return read(CATALOG) if CATALOG.is_file() else {}


def record(key, path, **metadata):
    with lock(ASSETS / "catalog.lock"):
        entries = catalog()
        entries[key] = dict(path=path.relative_to(ASSETS).as_posix(), sha256=sha(path), **metadata)
        atomic(CATALOG, entries)
        return entries[key]


def verify(key):
    entry = catalog().get(key)
    if not entry:
        raise ValueError(f"未登记资产 {key}，请运行 init.cmd")
    path = (ASSETS / entry["path"]).resolve()
    if not path.is_relative_to(ASSETS) or not path.is_file() or sha(path) != entry["sha256"]:
        raise ValueError(f"资产 {key} 缺失或损坏，请运行 init.cmd 或 asset fetch {key}")
    return entry


def pack_reference(folder, key):
    relative = {"trees": TREE_PACK, "meadow": MEADOW_PACK}[key]
    private = folder / "assets"
    if private.is_dir():
        entry = read(private / "manifest.json").get(key)
        path = private / relative
        if not entry or not path.is_file() or sha(path) != entry["sha256"]:
            raise ValueError("该世界的独立素材库缺少素材包 " + key)
    else:
        entry = verify(key)
    if entry["path"] != relative:
        raise ValueError("素材包路径与清单不符 " + key)
    return entry


def bench_reference(folder):
    private = folder / "assets/manifest.json"
    if private.is_file():
        entry = read(private).get("bench")
        model = private.parent / "models/bench.glb"
        if entry and model.is_file() and sha(model) == entry["sha256"]:
            return entry
    try:
        return verify("bench")
    except ValueError:
        return read(ROOT / "asset-manifest.json")["bench"]


def search(text):
    local = [k for k in catalog() if text.lower() in k]
    try:
        data = json.loads(download("https://api.polyhaven.com/assets?t=textures"))
    except OSError:
        return dict(local=local, offline=True)
    return dict(local=local, polyhaven=[k for k in data if text.lower() in k][:50])


def fetch(key):
    if not re.fullmatch("[a-z0-9_]+", key):
        raise ValueError("请输入 Poly Haven 资产 ID")
    if key in catalog():
        try:
            return verify(key)
        except ValueError:
            pass
    info = json.loads(download("https://api.polyhaven.com/files/" + key))["Diffuse"]["1k"]["jpg"]
    if not info["url"].startswith("https://dl.polyhaven.org/"):
        raise ValueError("素材来源不匹配")
    data = download(info["url"])
    if len(data) != info["size"] or hashlib.md5(data).hexdigest() != info["md5"]:
        raise ValueError("上游文件校验未通过")
    path = ASSETS / "textures" / (key + ".jpg")
    atomic(path, data)
    return record(key, path, url=info["url"], license="CC0-1.0", spec="Diffuse 1K JPEG",
                  version=info["md5"], source="https://polyhaven.com/a/" + key)


def bench():
    source = ROOT / "bench.py"
    if catalog().get("bench", {}).get("version") == sha(source):
        try:
            return verify("bench")
        except ValueError:
            pass
    ASSETS.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ASSETS) as temp:
        output = Path(temp) / "bench.glb"
        result = subprocess.run([CFG["blender"], "-b", "--factory-startup", "--python-exit-code",
                                 "1", "-P", source, "--", output], capture_output=True)
        if result.returncode or not output.exists():
            raise ValueError((result.stdout + result.stderr).decode(errors="replace")[-1500:])
        path = ASSETS / "models/bench.glb"
        atomic(path, output.read_bytes())
    return record("bench", path, url="project:bench.py", license="本项目原创",
                  version=sha(source), spec="GLB 1.8 × 0.9 × 0.56 m / oak + steel")

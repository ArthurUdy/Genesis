import hashlib
import json
import os
from pathlib import Path
import tempfile
import time
import urllib.request
from contextlib import contextmanager

ROOT = Path(__file__).resolve().parent


def read(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def atomic(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    if not isinstance(data, bytes):
        data = json.dumps(data, ensure_ascii=False, indent=2, allow_nan=False).encode()
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
        tmp = Path(f.name)
        try:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        except Exception:
            f.close()
            tmp.unlink(missing_ok=True)
            raise
    try:
        for i in range(20):
            try:
                os.replace(tmp, path)
                return
            except PermissionError:
                if i == 19:
                    raise
                time.sleep(.025)
    finally:
        tmp.unlink(missing_ok=True)


@contextmanager
def lock(path):
    import msvcrt
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a+b") as f:
        f.seek(0)
        try:
            msvcrt.locking(f.fileno(), msvcrt.LK_NBLCK, 1)
        except OSError:
            raise ValueError("已有写入者，请稍后重试")
        try:
            yield
        finally:
            f.seek(0)
            msvcrt.locking(f.fileno(), msvcrt.LK_UNLCK, 1)


def sha(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def download(url):
    request = urllib.request.Request(url, headers={"User-Agent": "Genesis/1.0 local desktop"})
    with urllib.request.urlopen(request, timeout=45) as response:
        return response.read()


def local_api(route, body=None, timeout=120):
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    req = urllib.request.Request("http://127.0.0.1:11434/api/" + route,
                                 json.dumps(body).encode() if body else None,
                                 {"Content-Type": "application/json"})
    with opener.open(req, timeout=timeout) as response:
        result = json.load(response)
    if "error" in result:
        raise ValueError(result["error"])
    return result


CFG = read(ROOT / "config.example.json")
if (ROOT / "local.json").exists():
    CFG.update(read(ROOT / "local.json"))
for key in ("assets", "backups", "worlds", "godot", "rtx", "blender", "ollama", "whisper"):
    CFG[key] = (ROOT / CFG[key]).resolve()
ASSETS = CFG["assets"]
RUNS = ROOT / "runs"

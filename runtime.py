import subprocess
import sys
import time
from uuid import uuid4

from common import ROOT, ASSETS, CFG, atomic, read, lock
from store import load


def wait_file(path, accept, proc=None, timeout=35):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        if proc and proc.poll() is not None:
            break
        if path.is_file():
            try:
                value = read(path)
                if accept(value):
                    return value
            except (OSError, ValueError):
                pass
        time.sleep(.08)
    raise ValueError(f"引擎未响应，请检查 {path.parent / 'godot.log'} 或重新 play")


def launch(folder, session, testing=False, headless=False, asset_root=None):
    data = load(folder)
    session.mkdir(parents=True, exist_ok=True)
    for key in ["receipt", "response", "command", "performance"]:
        (session / (key + ".json")).unlink(missing_ok=True)
    log = session / "godot.log"
    if asset_root is None:
        asset_root = folder / "assets" if (folder / "assets").is_dir() else ASSETS
    args = [CFG["godot"], "--path", ROOT / "demo", "--log-file", log]
    if headless:
        args += ["--headless", "--max-fps", "120"]
    args += ["--", folder / "world.json", asset_root, session]
    if testing:
        args.append("test")
    proc = subprocess.Popen(args, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                            stderr=subprocess.DEVNULL, creationflags=subprocess.CREATE_NO_WINDOW)
    try:
        receipt = wait_file(session / "receipt.json",
                            lambda r: r["pid"] == proc.pid and r["version"] >= data["version"], proc, 75)
        if not headless:
            try:
                subprocess.Popen([sys.executable, ROOT / "performance.py", session, str(proc.pid), receipt["device"]],
                                 stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                 creationflags=subprocess.CREATE_NO_WINDOW)
            except OSError as exc:
                receipt["warning"] = f"无法启动性能采样：{exc}"
        return proc, receipt
    except Exception:
        if proc.poll() is None:
            proc.terminate()
        raise


def command(session, mode, view="current", timeout=35):
    with lock(session / "control.lock"):
        token = "shot_" + uuid4().hex
        atomic(session / "command.json", dict(id=token, mode=mode, view=view))
        if mode != "close":
            return wait_file(session / "response.json", lambda r: r["id"] == token, timeout=timeout)


def play(folder):
    session = folder / "live"
    with lock(folder / "play.lock"):
        if (session / "receipt.json").exists():
            try:
                return command(session, "status", timeout=1.5)
            except ValueError:
                pass
        return launch(folder, session)[1]

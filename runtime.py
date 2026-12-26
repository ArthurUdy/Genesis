import subprocess
import sys
import time
from uuid import uuid4

from common import ROOT, ASSETS, CFG, atomic, read, lock
from scene import DEFAULT_GRAPHICS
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


def launch(folder, session, testing=False, headless=False, asset_root=None, graphics=None):
    data = load(folder)
    mode = graphics or ("balanced" if headless else DEFAULT_GRAPHICS)
    engine = CFG["godot"] if mode == "balanced" else CFG["rtx"]
    if graphics is None and not engine.is_file():
        # Keep the requested mode so the renderer reports why it fell back.
        engine = CFG["godot"]
    if not engine.is_file():
        setup = "init.cmd" if engine == CFG["godot"] else "init.cmd --rtx"
        raise ValueError(f"缺少引擎 {engine}，请运行 {setup}")
    session.mkdir(parents=True, exist_ok=True)
    for key in ["receipt", "response", "command", "performance"]:
        (session / (key + ".json")).unlink(missing_ok=True)
    log = session / "godot.log"
    if asset_root is None:
        asset_root = folder / "assets" if (folder / "assets").is_dir() else ASSETS
    args = [engine, "--path", ROOT / "demo", "--log-file", log]
    if headless:
        args += ["--headless", "--max-fps", "120"]
    args += ["--", folder / "world.json", asset_root, session, mode]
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


def command(session, mode, view="current", timeout=35, minutes=None):
    with lock(session / "control.lock"):
        token = "shot_" + uuid4().hex
        atomic(session / "command.json", dict(id=token, mode=mode, view=view, minutes=minutes))
        if mode != "close":
            return wait_file(session / "response.json", lambda r: r["id"] == token, timeout=timeout)


def play(folder, graphics=None):
    session = folder / "live"
    with lock(folder / "play.lock"):
        if (session / "receipt.json").exists():
            try:
                active = command(session, "status", timeout=1.5)
            except ValueError:
                pass
            else:
                mode = active.get("graphics", "balanced")
                if graphics and graphics != mode:
                    raise ValueError(f"窗口正在使用 {mode}，请先 close 再 play --graphics {graphics}")
                return active
        return launch(folder, session, graphics=graphics)[1]

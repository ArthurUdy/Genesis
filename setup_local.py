"""Portable Windows tools pinned to the publishers' SHA-256 checksums."""
import argparse
import json
import os
import shutil
import subprocess
import time
import zipfile

from common import ASSETS, CFG, ROOT, atomic, download, local_api, sha

PACKAGES = {
    "rtx": ("https://github.com/bailaiOWO/rtx-godot/releases/download/rtx-4.8-stable/rtx-godot_v4.8-stable_win64.zip",
            "01aa5ffdeb5c33523b17a654781b4e5104cb93229358cb07846f35cfadf2ebb4"),
    "godot": ("https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_win64.exe.zip",
              "a7e86c1dcbf8a1846f5f26c3d35a2bdd222459b5fc74c52f13f4422941e38001"),
    "blender": ("https://download.blender.org/release/Blender4.5/blender-4.5.9-windows-x64.zip",
                "41da973b9bf95bb312cbeff4d1982feb13259b43c821686b9bafea4dfe5477cf"),
    "whisper": ("https://github.com/ggml-org/whisper.cpp/releases/download/v1.8.2/whisper-bin-x64.zip",
                "b1514ebc099765e39fa37eb780b92a140a94c86bb0b3b3d98226b38825979732"),
    "ollama": ("https://github.com/ollama/ollama/releases/download/v0.40.26/ollama-windows-amd64.zip",
               "29af00634c3e9122d0c48bc4973b96b5a1fd62ce359b0a25043c36c522bfc891"),
    "base": ("https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.bin",
             "60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe")
}


def install(name):
    url, digest = PACKAGES[name]
    target = ASSETS / "models/ggml-base.bin" if name == "base" else CFG[name]
    if target.is_file() and (name != "base" or sha(target) == digest):
        return
    stage = ROOT / ".stage"
    stage.mkdir(exist_ok=True)
    package = stage / (name + (".bin" if name == "base" else ".zip"))
    if not package.exists() or sha(package) != digest:
        subprocess.run(["curl.exe", "-fL", "--retry", "3", "-o", package, url], check=True)
    if sha(package) != digest:
        raise ValueError(f"{package} 校验失败")
    if name == "base":
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(package, target)
    else:
        with zipfile.ZipFile(package) as archive:
            archive.extractall(ROOT / ".tools" / name)
    if not target.is_file():
        raise ValueError(f"请检查 local.json 中 {name} 的路径")


def cache_qwen():
    base = "https://registry.ollama.ai/v2/library/qwen3/"
    manifest = download(base + "manifests/4b-instruct")
    spec = json.loads(manifest)
    store = ASSETS / "models/ollama"
    (store / "blobs").mkdir(parents=True, exist_ok=True)
    for layer in [*spec["layers"], spec["config"]]:
        digest = layer["digest"].removeprefix("sha256:")
        if len(digest) != 64 or not all(c in "0123456789abcdef" for c in digest):
            raise ValueError("无效的模型摘要")
        dest = store / "blobs" / ("sha256-" + digest)
        if dest.is_file() and sha(dest) == digest:
            continue
        part = dest.with_suffix(".download")
        subprocess.run(["curl.exe", "-fsSL", "--proto", "=https", "--retry", "2", "-o",
                        part, base + "blobs/sha256:" + digest], check=True)
        if part.stat().st_size != layer["size"] or sha(part) != digest:
            raise ValueError("模型分层校验失败")
        part.replace(dest)
    atomic(store / "manifests/registry.ollama.ai/library/qwen3/4b-instruct", manifest)


def serve():
    try:
        return local_api("version", timeout=3)
    except OSError:
        env = dict(os.environ, OLLAMA_MODELS=str(ASSETS / "models/ollama"),
                   OLLAMA_NO_CLOUD="1", OLLAMA_HOST="127.0.0.1:11434")
        subprocess.Popen([CFG["ollama"], "serve"], env=env, creationflags=subprocess.CREATE_NO_WINDOW,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL)
        for _ in range(20):
            time.sleep(.5)
            try:
                return local_api("version", timeout=2)
            except OSError:
                continue
        raise ValueError("Ollama 启动失败，请检查端口 11434")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--rtx", action="store_true", help="安装可选的社区 RTX Godot 4.8 和 Streamline")
    parser.add_argument("--all", action="store_true", help="安装语音和本地模型")
    parser.add_argument("--cache-qwen", action="store_true", help="从官方仓库校验并缓存便携版模型")
    args = parser.parse_args()
    if args.rtx:
        install("rtx")
        print("RTX 引擎已安装。运行 genesis.cmd play，默认启用 DLSS 超分与帧生成。")
        if not (args.all or args.cache_qwen):
            raise SystemExit()
    if args.cache_qwen:
        cache_qwen()
        raise SystemExit()
    if not (ROOT / "local.json").exists():
        shutil.copyfile(ROOT / "config.example.json", ROOT / "local.json")
    for path in (CFG["worlds"], ASSETS, CFG["backups"]):
        path.mkdir(parents=True, exist_ok=True)
    for name in ("godot", "blender"):
        install(name)
    import assets
    assets.bench()
    try:
        assets.fetch("aerial_grass_rock")
    except (OSError, ValueError) as error:
        print("采用程序材质", error)
    if args.all:
        for name in ("whisper", "base", "ollama"):
            install(name)
        print(serve())
        if CFG["model"] not in [m["name"] for m in local_api("tags")["models"]]:
            print(local_api("pull", {"model": CFG["model"], "stream": False}, 3600))
    print("初始化完成。运行 genesis.cmd play")

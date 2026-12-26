import json
import re
import subprocess
import tempfile
from pathlib import Path

from common import ASSETS, CFG, RUNS, local_api
from scene import ENUMS, FIELDS, RANGES, check

NUMBERS = {"零": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5,
           "六": 6, "七": 7, "八": 8, "九": 9}
COLORS = {"红": "red", "深灰": "slate", "灰": "slate", "绿": "green"}
DIRECTIONS = {"东": "east", "西": "west", "南": "south", "北": "north"}


def numeral(match):
    text = match.group()
    if "十" in text:
        a, b = text.split("十")
        return str(NUMBERS.get(a, 1) * 10 + NUMBERS.get(b, 0))
    return "".join(str(NUMBERS[c]) for c in text)


def normalize(text):
    table = str.maketrans("頂紅綠層東長陽臺門剛棟兩樹寬處張復銷將換開閉", "顶红绿层东长阳台门刚栋两树宽处张复销将换开闭")
    return re.sub(r"[\s。！？!?.]+$", "", text.strip().translate(table))


def rules(text, state):
    text = normalize(text)
    target = {}
    matches = [h for h in state["objects"].values() if h["type"] == "house" and
               (h["alias"] in text or h["id"] in text)]
    if len(matches) > 1:
        raise ValueError("请一次指定一栋住宅")
    if matches:
        target["target"] = matches[0]["id"]
        text = text.replace(matches[0]["alias"], "房子").replace(matches[0]["id"], "房子")
    elif "刚才" in text or "选中" in text:
        target["target"] = "selected"
    text = re.sub("[零一二两三四五六七八九十]+", numeral, text.replace("，", ",").replace(" ", ""))
    if re.fullmatch(r"再(?:向外)?伸(?:出)?\d+(?:\.\d+)?米", text):
        target["target"] = "selected"
        text = "阳台" + text
    if re.fullmatch("创建1平方公里的开阔平原,远处有山|创建平原|新建平原", text):
        return [{"op": "plain"}]
    if re.fullmatch("保存世界(,关闭并重新打开)?|保存", text):
        return [{"op": "save"}]
    if re.fullmatch("撤销(刚才的操作)?(,?再重做)?", text):
        return [{"op": "undo"}] + ([{"op": "redo"}] if "重做" in text else [])
    if text == "重做":
        return [{"op": "redo"}]
    m = re.fullmatch(r"(?:在平原中央)?(?:新建|建造|建)1?栋?(\d+)层(?:住宅|房子)"
                     r"(?:,门朝([东南西北]))?(?:,2楼阳台深(\d+(?:\.\d+)?)米)?", text)
    if m:
        op = dict(op="house", floors=int(m[1]), facing=DIRECTIONS[m[2] or "南"])
        if m[3]:
            op["balcony"] = float(m[3])
        return [op]
    m = re.fullmatch(r"在(?:房子)?门前(\d+)米处修1条(东西|南北)向[、,](\d+)米宽的路(,两侧种树|,2侧种树)?", text)
    if m:
        return [dict(op="road", gap=int(m[1]), direction="ew" if m[2] == "东西" else "ns",
                     width=int(m[3]), trees=bool(m[4]), **target)]
    if re.fullmatch(r"在(?:房子)?门旁放1张木(?:质)?长椅", text):
        return [dict(op="bench", **target)]
    text = re.sub("^(?:请)?(?:把|将)?(?:刚才那栋|选中的|这栋)?(?:房子|住宅)?的?", "", text)
    op = dict(op="edit", **target)
    for clause in re.split(",|并且|同时", text):
        roof = re.fullmatch("屋顶(?:改成|改为|换成|变成|设为)(深灰|灰|红|绿)色?", clause)
        depth = re.fullmatch(r"阳台(?:再)?(?:向外)?(延伸|伸出|伸|改为|改成|加深)(\d+(?:\.\d+)?)米", clause)
        floor = re.fullmatch(r"(?:改为|改成)(\d+)层", clause)
        if roof and "roof" not in op:
            op["roof"] = COLORS[roof[1]]
        elif depth and not {"extend", "balcony"} & op.keys():
            op["balcony" if depth[1].startswith("改") else "extend"] = float(depth[2])
        elif floor and "floors" not in op:
            op["floors"] = int(floor[1])
        else:
            raise ValueError("规则模式无法完整理解，请指定对象和参数，或使用 ask --model --preview")
    return [op]


def model_ops(text, state):
    allowed = ["house", "edit", "road", "bench"]
    houses = [dict(id=h["id"], alias=h["alias"]) for h in state["objects"].values() if h["type"] == "house"]
    props = {"trees": {"type": "boolean"}}
    for key, (lo, hi) in RANGES.items():
        props[key] = dict(type="integer" if key == "floors" else "number", minimum=lo, maximum=hi)
    for key in ("direction", "roof", "facing"):
        props[key] = dict(type="string", enum=ENUMS[key])
    variants = []
    for kind in allowed:
        fields = {"op": {"type": "string", "const": kind}}
        fields.update({k: props[k] for k in FIELDS[kind] if k in props})
        variants.append(dict(type="object", properties=fields, required=["op"], additionalProperties=False))
    schema = dict(type="object", required=["operations"], additionalProperties=False,
                  properties=dict(operations=dict(type="array", maxItems=8, items=dict(anyOf=variants))))
    instruction = ("将中文指令转换为 operations 数组。只能添加住宅 house、修改住宅 edit、铺路 road、放木椅 bench。"
                   "只输出明确指定的字段。红色屋顶 roof=red，深灰 slate，绿色 green。延伸用 extend 增量，"
                   "绝对深度 balcony。程序另行绑定目标，请省略目标。东西方向 ew，南北 ns。"
                   '例如换成红色屋顶输出 {"operations":[{"op":"edit","roof":"red"}]}。'
                   "未知、越权、不明确或无法完整执行时返回空数组。各操作允许字段及现有房屋：" +
                   json.dumps([{k: [v for v in FIELDS[k] if v in props] for k in allowed}, houses, state["selected"]], ensure_ascii=False))
    response = local_api("chat", dict(model=CFG["model"], stream=False, format=schema,
                                      options={"temperature": 0, "num_predict": 600},
                                      messages=[dict(role="system", content=instruction),
                                                dict(role="user", content=text)]))
    plan = json.loads(response["message"]["content"])
    if not isinstance(plan, dict) or set(plan) != {"operations"}:
        raise ValueError("模型响应结构错误")
    ops = plan["operations"]
    if not isinstance(ops, list) or not 1 <= len(ops) <= 8:
        raise ValueError("模型没有返回可用操作")
    for op in ops:
        check(op)
        if op["op"] not in allowed or not op.keys() <= props.keys() | {"op"}:
            raise ValueError("模型无权执行该操作")
        if len(houses) > 1 and op["op"] != "house":
            named = [h for h in houses if h["id"] in text or h["alias"] in text]
            explicit = named[0]["id"] if len(named) == 1 else None
            if not explicit and ("刚才" in text or "选中" in text):
                explicit = state["selected"]
            if not explicit:
                raise ValueError("住宅有歧义，请指定别名")
            op["target"] = explicit
    return ops


def parse(text, state, model):
    if model:
        try:
            return model_ops(text, state), "Ollama/" + CFG["model"]
        except OSError:
            return rules(text, state), "规则模式（本机 Ollama 不可用）"
    return rules(text, state), "规则模式"


def transcribe(path):
    if not path.is_file():
        raise ValueError("请提供本地音频文件")
    RUNS.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=RUNS) as tmp:
        output = Path(tmp) / "transcript"
        proc = subprocess.run([CFG["whisper"], "-m", ASSETS / "models/ggml-base.bin",
                               "-l", "zh", "-f", path.resolve(), "-t", "4", "-nf",
                               "--prompt", "住宅，房子，屋顶，阳台。", "-otxt", "-of", output],
                              capture_output=True, timeout=300)
        if proc.returncode or not output.with_suffix(".txt").exists():
            raise ValueError("转录失败，请检查 init.cmd --all 和 16kHz 单声道 WAV")
        return output.with_suffix(".txt").read_text(encoding="utf-8-sig").strip()

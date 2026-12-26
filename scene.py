"""Domain rules. Geometry is expressed in metres, +X east, +Z south."""
import re
import math
import assets

FRONT = {"south": (0, 1), "east": (1, 0), "north": (0, -1), "west": (-1, 0)}
ROOFS = ["slate", "red", "green"]
# Launch preferences are independent of versioned world objects.
GRAPHICS_MODES = ("balanced", "dlss", "dlss-fg", "rtx")
DEFAULT_GRAPHICS = "dlss-fg"


def clock_minutes(value):
    if not re.fullmatch(r"(?:[01]?[0-9]|2[0-3]):[0-5][0-9]", value):
        raise ValueError("时间格式为 HH:MM，范围 00:00 至 23:59")
    hour, minute = value.split(":")
    return int(hour) * 60 + int(minute)


FIELDS = {
    "meadow": [],
    "plain": [], "house": ["alias", "x", "z", "floors", "roof", "balcony", "facing"],
    "edit": ["target", "floors", "roof", "balcony", "extend"],
    "road": ["target", "gap", "direction", "width", "length", "spacing", "trees", "planting"],
    "bench": ["target"], "select": ["target"], "undo": [], "redo": [], "save": [],
    "remove": ["target", "kind"],
}
RANGES = {"x": (-500, 500), "z": (-500, 500), "floors": (1, 4), "balcony": (0, 5),
          "extend": (-5, 5), "gap": (3, 450), "length": (12, 900),
          "spacing": (5, 30), "width": (3, 12)}
ENUMS = {"roof": ROOFS, "facing": list(FRONT), "direction": ["ew", "ns"],
         "planting": ["regular", "natural"],
         "kind": ["house", "road", "bench"]}

# Outwards from the entrance, in groups of four (left near/far, right near/far).
# Each entry specifies a mesh, offset in spacing units, verge depth in metres,
# scale and yaw. Repeat the pattern along longer roads.
PLANTING = [
    ("island_tree_01", -.14, 4.5, 1.18, -22), ("island_tree_02", -.26, 4.3, 1.12, 125),
    ("tree_small_02", -.17, 3.5, 1.16, 58), ("jacaranda_tree", -.02, 8.3, .72, -35),
    ("fir_tree_01_a", -.32, 8.3, .91, 73), ("pine_tree_01_b", -.61, 9.2, .98, 32),
    ("fir_sapling_medium_c", -.56, 5.8, 1.12, 163), ("island_tree_01", -.16, 2.9, .93, 84),
    ("fir_sapling_a", -.68, 2.3, 1.23, 33), ("pine_sapling_small_a", -.54, 2.8, 1.17, 146),
    ("island_tree_02", .15, 3.5, 1.16, -47), ("fir_sapling_medium_b", -.11, 6.1, 1.05, 11),
    ("fir_sapling_medium_a", -.48, 6.3, .94, -7), ("fir_tree_01_c", -.72, 7.5, 1.02, 110),
    ("island_tree_03", -.37, 7.5, 1.1, 24), ("fir_sapling_c", .07, 3.1, 1.2, 87),
    ("pine_sapling_medium_c", -.94, 3.2, 1.1, 123), ("quiver_tree_01", -.43, 5.2, 1.26, 95),
    ("pine_sapling_medium_a", -.2, 5.8, .94, 73), ("pine_tree_01_c", .45, 5.5, .87, -62),
    ("pine_tree_01_a", -.3, 7.2, .91, -20), ("quiver_tree_02", -1.07, 2.6, 1.2, -32),
    ("fir_tree_01_b", .12, 9.2, 1.06, 92), ("pine_sapling_small_c", .15, 7.3, 1.2, 60),
    ("pine_sapling_small_b", -.18, 2.7, 1.2, -46), ("pine_sapling_medium_b", -.03, 5.1, 1.11, 46),
    ("fir_sapling_b", -.51, 2.9, 1.17, 7), ("tree_small_02", -.04, 3.6, .93, -47),
]


def check(op):
    if not isinstance(op, dict) or op.get("op") not in FIELDS:
        raise ValueError("未知操作，请查看 --help")
    for key in op.keys() - {"op"}:
        value = op[key]
        if key not in FIELDS[op["op"]]:
            raise ValueError("不允许的字段 " + key)
        if key in RANGES:
            lo, hi = RANGES[key]
            if type(value) not in (float, int) or not lo <= value <= hi:
                raise ValueError(f"{key} 应在 {lo} 到 {hi} 之间")
            if key == "floors" and type(value) is not int:
                raise ValueError("楼层必须为整数")
        elif key in ENUMS and value not in ENUMS[key]:
            raise ValueError(f"{key} 可选 {ENUMS[key]}")
        elif key == "trees" and type(value) is not bool:
            raise ValueError("trees 应为布尔值")
        elif key in ("alias", "target") and (not isinstance(value, str) or
                                            not re.fullmatch(r"[\w -]{1,40}", value) or not value.strip()):
            raise ValueError("别名或目标无效")
    if "extend" in op and "balcony" in op:
        raise ValueError("阳台绝对深度与增量冲突")
    if op["op"] == "edit" and not op.keys() & {"extend", "balcony", "roof", "floors"}:
        raise ValueError("请指定要修改的字段")


def obj(uid, alias, kind, pos, size, material, facing="south", parent=None, **kwargs):
    return dict(id=uid, alias=alias, type=kind, position=pos, size=size, facing=facing,
                material=material, relations={"house": parent} if parent else {},
                generator=1, seed=145, overrides={}, **kwargs)


def empty():
    ground = obj("land", "平原", "plain", [0, 0, 0], [1000, .2, 1000], assets.GRASS)
    return dict(objects={"land": ground}, selected=None)


def target_house(state, target=None):
    houses = [o for o in state["objects"].values() if o["type"] == "house"]
    if target == "selected":
        target = state["selected"]
        if not target:
            raise ValueError("尚未选中住宅")
    matches = [o for o in houses if not target or target in (o["id"], o["alias"])]
    if len(matches) != 1:
        raise ValueError("请指定唯一住宅 --target，可选 " + str([(h["id"], h["alias"]) for h in houses]))
    return matches[0]


def point(house, front, right=0):
    x, _, z = house["position"]
    dx, dz = FRONT[house["facing"]]
    return [x + dx * front + dz * right, 0, z + dz * front - dx * right]


def bounds(o):
    x, _, z = o["position"]
    w, _, d = o["size"]
    if o["type"] == "house":
        extra = max(1.5, o["balcony"])
        x, _, z = point(o, extra / 2)
        d += extra
        w += 1.2
    if o["facing"] in ("east", "west"):
        w, d = d, w
    return x - w / 2, z - d / 2, x + w / 2, z + d / 2


def validate(state):
    seen = {}
    aliases = set()
    objects = state["objects"]
    land = objects["land"].copy()
    if "meadow_asset" in land:
        ref = land.pop("meadow_asset")
        if (ref["path"] != assets.MEADOW_PACK or not re.fullmatch("[0-9a-f]{64}", ref["sha256"])
                or land["material"] != "meadow"):
            raise ValueError("草地素材包引用无效")
        land["material"] = assets.GRASS
    if land != empty()["objects"]["land"]:
        raise ValueError("地形数据损坏")
    if state["selected"] is not None:
        target_house(state, state["selected"])
    for uid, o in objects.items():
        if uid != o["id"] or o["alias"] in aliases or o["alias"] in objects or o["alias"] == "selected":
            raise ValueError("ID 或别名重复 " + o["alias"])
        aliases.add(o["alias"])
        if uid == "land":
            continue
        if o["type"] == "house":
            check(dict(op="house", alias=o["alias"], floors=o["floors"], balcony=o["balcony"],
                       facing=o["facing"], roof=o["roof"]))
            if o["floors"] == 1 and o["balcony"]:
                raise ValueError("二楼阳台需要至少两层")
        elif o["type"] in ("road", "bench"):
            target_house(state, o["relations"]["house"])
        else:
            raise ValueError("不支持的对象类型")
        a, b, c, d = bounds(o)
        if not (-500 <= a < c <= 500 and -500 <= b < d <= 500):
            raise ValueError(o["alias"] + " 越界")
        for other, (l, t, r, bottom) in seen.items():
            if o["type"] == "bench" and objects[o["relations"]["house"]]["alias"] == other:
                # The bench stands below the balcony, to the side of the steps.
                continue
            if max(l, a) < min(r, c) and max(t, b) < min(bottom, d):
                raise ValueError(f"{other} 和 {o['alias']} 重叠")
        seen[o["alias"]] = (a, b, c, d)
    for road in objects.values():
        if road["type"] != "road":
            continue
        if road.get("planting") == "natural" and road["trees"]:
            if len(road["tree_instances"]) != len(road["tree_positions"]):
                raise ValueError("树木实例与坐标数量不匹配")
            if road["tree_asset"]["path"] != assets.TREE_PACK:
                raise ValueError("树木包路径无效")
        for x, _, z in road["tree_positions"]:
            if max(abs(x), abs(z)) > 498:
                raise ValueError("树木越界")
            for name, (l, t, r, b) in seen.items():
                if l - 1.6 < x < r + 1.6 and t - 1.6 < z < b + 1.6:
                    raise ValueError(f"行道树与 {name} 冲突，请调整间隔或距离")


def make_road(uid, h, options, folder):
    direction = "ew" if h["facing"] in ("north", "south") else "ns"
    params = dict(direction=direction, width=6, gap=10, length=160, spacing=10, trees=True)
    params.update({k: options[k] for k in params.keys() & options.keys()})
    gap, length, width, spacing = (params[k] for k in ("gap", "length", "width", "spacing"))
    if params["direction"] != direction:
        raise ValueError("门前道路需与正门平行，请调整方向或选择另一住宅")
    if gap - width / 2 < 2:
        raise ValueError("门前净距不足两米")
    trees = []
    if options.get("planting") == "natural":
        params["planting"] = "natural"
    if params["trees"]:
        count = math.floor((length / 2 - 1.6) / spacing)
        if not count:
            raise ValueError("道路太短，无法按指定间隔种树")
        if params.get("planting") == "natural":
            pack = assets.pack_reference(folder, "trees")
            instances = []
            for j in range(count * 4):
                name, offset, depth, scale, yaw = PLANTING[j % len(PLANTING)]
                if name not in pack["models"]:
                    raise ValueError("树木包缺少模型 " + name)
                side = -1 if j % 2 == 0 else 1
                direction_sign = -1 if j % 4 < 2 else 1
                along = min(length / 2 - 1.6, (j // 4 + 1 + offset) * spacing)
                trees.append(point(h, 4 + gap + side * (width / 2 + depth), direction_sign * along))
                instances.append(dict(model=name, scale=scale, yaw=yaw))
            params["tree_instances"] = instances
            params["tree_asset"] = dict(path=pack["path"], sha256=pack["sha256"])
        else:
            for i in range(-count, count + 1):
                if i:
                    for side in (-1, 1):
                        trees.append(point(h, 4 + gap + side * (width / 2 + 2), i * spacing))
    return obj(uid, h["alias"] + "前路", "road", point(h, 4 + gap), [length, .04, width],
               "asphalt", h["facing"], h["id"], tree_positions=trees, **params)


def apply(data, op, folder):
    check(op)
    state = data["state"]
    objects = state["objects"]
    kind = op["op"]
    if kind == "meadow":
        pack = assets.pack_reference(folder, "meadow")
        objects["land"].update(material="meadow", meadow_asset=dict(path=pack["path"], sha256=pack["sha256"]))
        return
    if kind == "plain":
        data["state"] = empty()
        return
    if kind in ("undo", "redo"):
        other = "redo" if kind == "undo" else "undo"
        if not data[kind]:
            raise ValueError("没有可用的 " + kind)
        data[other].append(state)
        data["state"] = data[kind].pop()
        return
    if kind == "save":
        return
    uid = f"{kind}-{data['next_id']:04d}"
    if kind == "house":
        floors = op.get("floors", 2)
        h = obj(uid, op.get("alias", "主宅" if not state["selected"] else "住宅" + str(data["next_id"])),
                kind, [op.get("x", 0), 0, op.get("z", 0)], [10, floors * 3.1, 8],
                "plaster/oak", op.get("facing", "south"), floors=floors,
                roof=op.get("roof", "slate"), balcony=op.get("balcony", 1 if floors > 1 else 0))
        objects[uid] = h
        state["selected"] = uid
        data["next_id"] += 1
        return
    h = target_house(state, op.get("target"))
    state["selected"] = h["id"]
    if kind == "select":
        return
    if kind == "edit":
        changes = {k: op[k] for k in ("floors", "roof", "balcony") if k in op}
        if "extend" in op:
            changes["balcony"] = h["balcony"] + op["extend"]
        if changes.get("floors") == 1:
            changes.setdefault("balcony", 0)
        h.update(changes)
        h["overrides"].update(changes)
        h["size"][1] = h["floors"] * 3.1
        return
    related = {o["type"]: k for k, o in objects.items() if o["relations"].get("house") == h["id"]}
    if kind == "remove":
        if op["kind"] == "house":
            for key in related.values():
                del objects[key]
            del objects[h["id"]]
            state["selected"] = None
        elif op["kind"] in related:
            del objects[related[op["kind"]]]
        return
    if kind in related:
        uid = related[kind]
    else:
        data["next_id"] += 1
    if kind == "road":
        objects[uid] = make_road(uid, h, {**objects.get(uid, {}), **op}, folder)
    elif kind == "bench":
        asset = assets.bench_reference(folder)
        objects[uid] = obj(uid, h["alias"] + "木椅", kind, point(h, 5.15, 2.8), [1.8, .9, .56],
                           "oak/steel", h["facing"], h["id"], asset=asset)

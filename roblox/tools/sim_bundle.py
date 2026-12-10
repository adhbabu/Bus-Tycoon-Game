#!/usr/bin/env python3
"""Sahte Roblox denemesi (tests/sim) için kaynak paketini üretir.

default.project.json ağacını Rojo kurallarıyla gezer; her betiği tests/sim/gen/mN.luau içinde bir işleve sarar
(Roblox'un genel adları yerel değişken olarak verilir) ve ağacı tests/sim/gen/tree.luau olarak yazar.
Satır numaraları korunur: hata iletileri kaynak dosyadaki satırı gösterir (gen/index.txt eşlemeyi tutar).

    python3 tools/sim_bundle.py            # roblox/ içinden
    luau tests/sim/main.luau
"""
import json
import os
import re
import shutil
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "tests", "sim", "gen")

# Oyun kodunun gördüğü Roblox adları (tests/sim/Roblox.luau içindeki Sim.env() ile aynı alanlar)
ENV = [
    "game", "workspace", "Instance", "Vector3", "Vector2", "CFrame", "Color3", "UDim", "UDim2", "Enum", "Random",
    "TweenInfo", "NumberRange", "NumberSequence", "NumberSequenceKeypoint", "ColorSequence", "ColorSequenceKeypoint",
    "Rect", "Region3", "Ray", "RaycastParams", "OverlapParams", "Font", "BrickColor", "PhysicalProperties",
    "DateTime", "task", "typeof", "warn", "tick", "time", "elapsedTime", "wait", "spawn", "delay", "shared", "os",
]
HEADER = (
    "return function(script, require, E) local "
    + ", ".join(ENV)
    + " = "
    + ", ".join("E." + name for name in ENV)
    + "; "
)

SERVICES = {
    "Workspace", "Players", "Lighting", "ReplicatedFirst", "ReplicatedStorage", "ServerScriptService",
    "ServerStorage", "StarterGui", "StarterPack", "StarterPlayer", "SoundService", "Chat", "Teams",
    "LocalizationService", "TestService", "HttpService", "TextChatService", "MaterialService",
}

modules = []  # (kimlik, kaynak yolu)


def lua_string(text):
    return json.dumps(text, ensure_ascii=False)


def lua_value(value):
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        return repr(value)
    if isinstance(value, str):
        return lua_string(value)
    # karmaşık özellikler (ör. {"Vector3": [...]}) denemede kullanılmıyor
    return "nil"


def add_module(path):
    ident = "m%d" % (len(modules) + 1)
    with open(path, encoding="utf-8") as handle:
        source = handle.read()
    # "export type" yalnız dosyanın en üst düzeyinde geçerli; işlev içinde düz "type" olur
    source = re.sub(r"(?m)^export type ", "type ", source)
    with open(os.path.join(OUT, ident + ".luau"), "w", encoding="utf-8") as handle:
        handle.write(HEADER + source + "\nend\n")
    modules.append((ident, os.path.relpath(path, ROOT)))
    return ident


def script_kind(filename):
    """(ad, sınıf) ya da None"""
    for suffix, class_name in ((".server.luau", "Script"), (".client.luau", "LocalScript"), (".luau", "ModuleScript"),
                               (".server.lua", "Script"), (".client.lua", "LocalScript"), (".lua", "ModuleScript")):
        if filename.endswith(suffix):
            return filename[: -len(suffix)], class_name
    return None


def node_from_path(name, path):
    if os.path.isfile(path):
        kind = script_kind(os.path.basename(path))
        if not kind:
            return None
        return {"name": name, "class": kind[1], "src": add_module(path), "path": os.path.relpath(path, ROOT),
                "children": []}
    node = {"name": name, "class": "Folder", "children": []}
    entries = sorted(os.listdir(path))
    for entry in entries:
        kind = script_kind(entry)
        if kind and kind[0] == "init":
            full = os.path.join(path, entry)
            node["class"] = kind[1]
            node["src"] = add_module(full)
            node["path"] = os.path.relpath(full, ROOT)
    for entry in entries:
        full = os.path.join(path, entry)
        if os.path.isdir(full):
            node["children"].append(node_from_path(entry, full))
            continue
        kind = script_kind(entry)
        if kind and kind[0] != "init":
            child = node_from_path(kind[0], full)
            if child:
                node["children"].append(child)
    return node


def node_from_project(name, spec):
    if "$path" in spec:
        node = node_from_path(name, os.path.join(ROOT, spec["$path"]))
    else:
        node = {"name": name, "class": spec.get("$className") or (name if name in SERVICES else "Folder"),
                "children": []}
    if "$className" in spec:
        node["class"] = spec["$className"]
    if "$properties" in spec:
        node["props"] = spec["$properties"]
    for key, value in spec.items():
        if not key.startswith("$"):
            node["children"].append(node_from_project(key, value))
    return node


def write_node(node, indent, out):
    pad = "\t" * indent
    out.append(pad + "{")
    out.append("%s\tname = %s," % (pad, lua_string(node["name"])))
    out.append("%s\tclass = %s," % (pad, lua_string(node["class"])))
    if "src" in node:
        out.append('%s\tsrc = require("./%s"),' % (pad, node["src"]))
        out.append("%s\tpath = %s," % (pad, lua_string(node["path"])))
    if node.get("props"):
        fields = ", ".join("[%s] = %s" % (lua_string(key), lua_value(value)) for key, value in node["props"].items())
        out.append("%s\tprops = { %s }," % (pad, fields))
    if node["children"]:
        out.append(pad + "\tchildren = {")
        for child in node["children"]:
            write_node(child, indent + 2, out)
        out.append(pad + "\t},")
    out.append(pad + "},")


def main():
    project_path = os.path.join(ROOT, sys.argv[1] if len(sys.argv) > 1 else "default.project.json")
    with open(project_path, encoding="utf-8") as handle:
        project = json.load(handle)
    shutil.rmtree(OUT, ignore_errors=True)
    os.makedirs(OUT)
    tree = node_from_project("game", project["tree"])
    lines = ["-- Üretilmiş dosya (tools/sim_bundle.py): elle düzenlemeyin.", "return {"]
    lines.append('\tname = "game",')
    lines.append('\tclass = "DataModel",')
    lines.append("\tchildren = {")
    for child in tree["children"]:
        write_node(child, 2, lines)
    lines.append("\t},")
    lines.append("}")
    with open(os.path.join(OUT, "tree.luau"), "w", encoding="utf-8") as handle:
        handle.write("\n".join(lines) + "\n")
    with open(os.path.join(OUT, "index.txt"), "w", encoding="utf-8") as handle:
        for ident, path in modules:
            handle.write("%s %s\n" % (ident, path))
    print("sim paketi: %d betik → %s" % (len(modules), os.path.relpath(OUT, ROOT)))


if __name__ == "__main__":
    main()

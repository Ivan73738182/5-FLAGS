#!/usr/bin/env python3
"""Static checks for the 5 FLAGS Godot 4 project. Godot itself is not needed.

Checks
  1. every res:// path in .gd, .tscn and project.godot exists;
  2. GDScript brackets ( ) [ ] { } are balanced outside strings and comments;
  3. GDScript indentation uses tabs (lines indented with spaces are reported);
  4. Events.<name>, GameSettings.<name>, Sfx.<name>, Teams.<name> used in code are defined;
  5. Sfx.play("<name>") uses a sound that sfx.gd synthesises;
  6. class_name is unique, and every scene's root node type matches its script's base class;
  7. autoloads and the main scene in project.godot exist;
  8. viewmodel.json parses; every rigged GLB has a glTF 2.0 JSON chunk with a skin;
  9. a script that extends SceneTree (run with `godot --script`) never names an autoload directly.

Usage:  python3 -I tools/validate_project.py [project_root]
Exit code is 1 when any error is found.
"""
import json
import os
import re
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else os.path.abspath(os.path.join(HERE, ".."))
SKIP_DIRS = {".git", ".godot", ".import", "build", "source"}  # "source" = assets/source originals

errors: list[str] = []
warnings: list[str] = []


def err(msg: str) -> None:
    errors.append(msg)


def warn(msg: str) -> None:
    warnings.append(msg)


def rel(path: str) -> str:
    return os.path.relpath(path, ROOT)


def walk(exts: tuple[str, ...]):
    for d, dirs, files in os.walk(ROOT):
        dirs[:] = [x for x in dirs if x not in SKIP_DIRS and not x.startswith(".")]
        for f in files:
            if f.endswith(exts):
                yield os.path.join(d, f)


def read(path: str) -> str:
    with open(path, "r", encoding="utf-8") as fh:
        return fh.read()


def strip_strings_and_comments(text: str) -> str:
    """Replace string contents and # comments with spaces, keeping line breaks."""
    out: list[str] = []
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if c == "#":
            while i < n and text[i] != "\n":
                i += 1
            continue
        if c in "\"'":
            triple = text[i:i + 3] == c * 3
            if triple:
                j = text.find(c * 3, i + 3)
                end = n if j == -1 else j + 3
                out.append("".join("\n" if ch == "\n" else " " for ch in text[i:end]))
                i = end
                continue
            j = i + 1
            while j < n and text[j] not in (c, "\n"):
                j += 2 if text[j] == "\\" else 1
            out.append('""')
            i = j + 1
            continue
        out.append(c)
        i += 1
    return "".join(out)


# ----------------------------------------------------------------- 1. res:// paths

RES_RE = re.compile(r"res://[^\s\"')\]]+")


def check_res_paths() -> int:
    count = 0
    for path in list(walk((".gd", ".tscn", ".tres"))) + [os.path.join(ROOT, "project.godot")]:
        if not os.path.exists(path):
            continue
        for match in RES_RE.findall(read(path)):
            count += 1
            target = os.path.join(ROOT, match[len("res://"):])
            if not os.path.exists(target):
                err(f"{rel(path)}: missing resource {match}")
    return count


# ----------------------------------------------------------------- 2 and 3. syntax-level checks

def check_gdscript_syntax(path: str) -> None:
    text = read(path)
    code = strip_strings_and_comments(text)
    pairs = {")": "(", "]": "[", "}": "{"}
    stack: list[tuple[str, int]] = []
    line_no = 1
    for ch in code:
        if ch == "\n":
            line_no += 1
        elif ch in "([{":
            stack.append((ch, line_no))
        elif ch in ")]}":
            if not stack or stack[-1][0] != pairs[ch]:
                err(f"{rel(path)}:{line_no}: unbalanced '{ch}'")
                return
            stack.pop()
    if stack:
        ch, ln = stack[-1]
        err(f"{rel(path)}:{ln}: '{ch}' is never closed")
    for number, line in enumerate(text.split("\n"), 1):
        if line.startswith(" ") and line.strip():
            warn(f"{rel(path)}:{number}: indented with spaces (project style uses tabs)")
            break


# ----------------------------------------------------------------- 4 to 6. names used in code

def class_names() -> dict[str, str]:
    found: dict[str, str] = {}
    for path in walk((".gd",)):
        for m in re.finditer(r"^class_name\s+(\w+)", read(path), re.M):
            if m.group(1) in found:
                err(f"class_name {m.group(1)} is declared twice ({rel(found[m.group(1)])}, {rel(path)})")
            found[m.group(1)] = path
    return found


def signal_names(path: str) -> set[str]:
    return set(re.findall(r"^signal\s+(\w+)", read(path), re.M))


def member_names(path: str) -> set[str]:
    text = read(path)
    names = set(re.findall(r"^(?:static\s+)?(?:var|const|func|signal|enum)\s+(\w+)", text, re.M))
    names |= set(re.findall(r"^\t(?:static\s+)?(?:var|const|func)\s+(\w+)", text, re.M))
    return names


def check_autoload_usage() -> None:
    events = signal_names(os.path.join(ROOT, "scripts/core/events.gd"))
    game_settings = member_names(os.path.join(ROOT, "scripts/core/game_settings.gd"))
    sfx_members = member_names(os.path.join(ROOT, "scripts/core/sfx.gd"))
    teams = member_names(os.path.join(ROOT, "scripts/core/teams.gd"))
    sfx_src = read(os.path.join(ROOT, "scripts/core/sfx.gd"))
    sounds = set(re.findall(r'_sounds\["(\w+)"\]', sfx_src))

    for path in walk((".gd",)):
        text = read(path)
        for name in re.findall(r"\bEvents\.(\w+)", text):
            if name not in events:
                err(f"{rel(path)}: Events.{name} is not a signal in events.gd")
        for name in re.findall(r"\bGameSettings\.(\w+)", text):
            if name not in game_settings:
                err(f"{rel(path)}: GameSettings.{name} is not defined")
        for name in re.findall(r"\bSfx\.(\w+)", text):
            if name not in sfx_members:
                err(f"{rel(path)}: Sfx.{name} is not defined")
        for name in re.findall(r"\bTeams\.(\w+)", text):
            if name not in teams:
                err(f"{rel(path)}: Teams.{name} is not defined")
        for sound in re.findall(r'\bSfx\.play\(\s*"(\w+)"', text):
            if sound not in sounds:
                err(f'{rel(path)}: Sfx.play("{sound}") — no such sound in sfx.gd')


def check_class_references(known: dict[str, str]) -> None:
    godot_classes = {
        "AnimationLibrary", "AnimationNodeStateMachine", "AnimationNodeStateMachinePlayback", "AnimationPlayer",
        "AnimationTree", "Area3D", "ArrayMesh", "AudioStreamPlayer", "AudioStreamWAV", "BaseMaterial3D",
        "BoneAttachment3D", "BoxMesh", "BoxShape3D", "Button", "CanvasLayer", "CapsuleShape3D", "CenterContainer",
        "CharacterBody3D", "CheckBox", "Color", "ColorRect", "ConcavePolygonShape3D", "ConfigFile", "Control",
        "CollisionShape3D", "CylinderMesh", "CylinderShape3D", "DirectionalLight3D", "Environment", "FastNoiseLite",
        "HBoxContainer", "HSlider", "InputEventKey", "InputEventScreenDrag", "InputEventScreenTouch", "Label",
        "Label3D", "MeshInstance3D", "MultiMesh", "MultiMeshInstance3D", "Node", "Node3D", "OptionButton",
        "PackedFloat32Array", "PackedStringArray", "PackedVector2Array", "PanelContainer", "PhysicsRayQueryParameters3D",
        "PlaneMesh", "ProceduralSkyMaterial", "ProgressBar", "RandomNumberGenerator", "RenderingServer",
        "SphereMesh", "SphereShape3D", "StandardMaterial3D", "StaticBody3D", "StyleBoxFlat", "Sky",
        "SurfaceTool", "Skeleton3D", "Transform3D", "Vector2", "Vector2i", "Vector3", "Viewport", "VBoxContainer",
        "WorldEnvironment", "Camera3D", "Basis", "Rect2", "Quaternion", "Mesh", "ThemeDB", "Input",
        "InputEvent", "Animation", "AnimationNodeAnimation", "AnimationNodeStateMachineTransition", "Tween",
        "DisplayServer", "JSON", "FileAccess", "CapsuleMesh", "Engine", "OS", "Time", "PI",
        "Array", "Dictionary", "PackedScene", "String",
    }
    names_in_use: set[str] = set()
    for path in walk((".gd",)):
        text = read(path)
        names_in_use |= set(re.findall(r"\b([A-Z][A-Za-z0-9]+)\.(?:new|instantiate|create)\b", text))
        names_in_use |= set(re.findall(r"\bas\s+([A-Z][A-Za-z0-9]+)\b", text))
        names_in_use |= set(re.findall(r":\s*([A-Z][A-Za-z0-9]+)\s*(?:=|$|\))", text, re.M))
    for name in sorted(names_in_use):
        if name not in known and name not in godot_classes:
            warn(f"class '{name}' is used but is neither a project class_name nor in the known Godot list")


def check_scenes(known: dict[str, str]) -> None:
    for path in walk((".tscn",)):
        text = read(path)
        ext_paths = dict(re.findall(r'\[ext_resource[^\]]*path="(res://[^"]+)"[^\]]*id="([^"]+)"', text))
        ext_paths = {v: k for k, v in ext_paths.items()}
        root = re.search(r'^\[node name="[^"]+" type="(\w+)"', text, re.M)
        script_ref = re.search(r'^script = ExtResource\("([^"]+)"\)', text, re.M)
        if root is None:
            err(f"{rel(path)}: no root node found")
            continue
        if script_ref is None:
            continue
        script_path = ext_paths.get(script_ref.group(1))
        if script_path is None:
            err(f"{rel(path)}: script reference {script_ref.group(1)} is not an ext_resource")
            continue
        target = os.path.join(ROOT, script_path[len("res://"):])
        if not os.path.exists(target):
            continue  # already reported by check_res_paths
        extends = re.search(r"^extends\s+(\w+)", read(target), re.M)
        base = extends.group(1) if extends else "Object"
        if base != root.group(1):
            err(f"{rel(path)}: root type {root.group(1)} does not match {rel(target)} (extends {base})")


def check_project_godot() -> None:
    path = os.path.join(ROOT, "project.godot")
    text = read(path)
    main = re.search(r'run/main_scene="(res://[^"]+)"', text)
    if main and not os.path.exists(os.path.join(ROOT, main.group(1)[len("res://"):])):
        err(f"project.godot: main scene {main.group(1)} does not exist")
    for name, target in re.findall(r'^(\w+)="\*(res://[^"]+)"', text, re.M):
        if not os.path.exists(os.path.join(ROOT, target[len("res://"):])):
            err(f"project.godot: autoload {name} points to missing {target}")


# ----------------------------------------------------------------- 7. data files

def check_json_and_glb() -> None:
    viewmodel = os.path.join(ROOT, "assets/player_arms/viewmodel.json")
    if os.path.exists(viewmodel):
        try:
            json.loads(read(viewmodel))
        except ValueError as exc:
            err(f"assets/player_arms/viewmodel.json does not parse: {exc}")
    rigged = [
        "assets/characters/white_soldier/white_soldier_rigged.glb",
        "assets/characters/yellow_soldier/yellow_soldier_rigged.glb",
        "assets/player_arms/player_arms_rigged.glb",
        "assets/weapons/ak_rifle.glb",
    ]
    for item in rigged:
        path = os.path.join(ROOT, item)
        if not os.path.exists(path):
            err(f"missing model {item}")
            continue
        with open(path, "rb") as fh:
            header = fh.read(20)
            if len(header) < 20 or header[:4] != b"glTF":
                err(f"{item}: not a GLB file")
                continue
            _, version, _length = struct.unpack("<4sII", header[:12])
            chunk_len, chunk_type = struct.unpack("<II", header[12:20])
            if version != 2 or chunk_type != 0x4E4F534A:
                err(f"{item}: expected glTF 2.0 with a JSON chunk first")
                continue
            gltf = json.loads(fh.read(chunk_len).decode("utf-8"))
        if gltf.get("asset", {}).get("version") != "2.0":
            err(f"{item}: asset.version is not 2.0")
        if item.endswith("_rigged.glb") and not gltf.get("skins"):
            err(f"{item}: no skin found")


# ----------------------------------------------------------------- 9. --script files

def check_script_mode_files() -> None:
    """A script that extends SceneTree is started with `godot --script`. Godot compiles that file before
    the autoload singletons are registered, so a bare autoload name in it fails with "Identifier not found".
    Such a file has to look autoloads up through root.get_node_or_null("<name>") instead."""
    for path in walk((".gd",)):
        text = read(path)
        if not re.search(r"^extends\s+SceneTree\b", text, re.M):
            continue
        code = strip_strings_and_comments(text)
        for name in ("Events", "GameSettings", "Sfx"):
            for m in re.finditer(rf"\b{name}\b", code):
                line = code.count("\n", 0, m.start()) + 1
                err(f"{rel(path)}:{line}: autoload {name} is used by name in a --script file; "
                    f'use root.get_node_or_null("{name}") instead')


def main() -> int:
    known = class_names()
    res_count = check_res_paths()
    gd_count = 0
    for path in walk((".gd",)):
        gd_count += 1
        check_gdscript_syntax(path)
    check_autoload_usage()
    check_script_mode_files()
    check_class_references(known)
    check_scenes(known)
    check_project_godot()
    check_json_and_glb()

    print(f"checked {gd_count} GDScript files, {len(known)} class_name declarations, {res_count} res:// references")
    for w in warnings:
        print("WARNING:", w)
    for e in errors:
        print("ERROR:", e)
    if errors:
        print(f"FAILED: {len(errors)} error(s), {len(warnings)} warning(s)")
        return 1
    print(f"OK: 0 errors, {len(warnings)} warning(s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Audit native scope assemblies from the SSS vanilla extraction cache.

No WolvenKit invocation, game session or installed mod assets are needed.
This is a developer export, not a runtime recipe format.
"""
import argparse
import importlib.util
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SSS = ROOT / "res-packs/sss"
spec = importlib.util.spec_from_file_location("scope_pack", SSS / "generate-scope-pack.py")
pack = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pack)

RECIPE_FIELDS = (
    "id", "name", "mesh", "meshAppearance", "appearancePath", "appearanceName",
    "chunkMask", "skinning", "parentTransform", "localTransform", "LODMode",
    "isEnabled", "renderingPlane", "visibilityAnimationParam", "isVisible",
)


def app_paths(cache, model):
    filename = f"w_att__scope_{model}"
    relative = Path("weapons/firearms/attachments/scope") / filename / f"{filename}.app.json"
    return [cache / base / relative for base in ("base", "ep1")
            if (cache / base / relative).is_file()]


def select_cache(path):
    candidates = [path, *sorted(p for p in path.iterdir() if p.is_dir())] if path.is_dir() else []
    complete = [p for p in candidates if all(len(app_paths(p, m)) == 1 for m in pack.MODELS)]
    if len(complete) != 1:
        raise ValueError(f"Expected one complete vanilla cache (16 scope apps); found {complete}. "
                         "Pass --cache with the exact fingerprint directory.")
    return complete[0]


def describe_component(component):
    # Keep raw typed scalar/binding/transform representations intact. Do not
    # infer CRUIDs, transform defaults or runtime appearance paths.
    fields = {key: component[key] for key in RECIPE_FIELDS if key in component}
    if "mesh" not in fields or "meshAppearance" not in fields:
        return None
    path = (component["mesh"] or {}).get("DepotPath") or {}
    mesh_hash = (str(pack.fnv(pack.resource(component["mesh"])))
                 if path.get("$storage") == "string" and path.get("$value")
                 else str(path.get("$value", "")))
    return {
        "class": component.get("$type", ""),
        "mesh_hash": mesh_hash,
        "field_names": sorted(component),
        "fields": fields,
    }


def describe_components(components):
    result = []
    other = []
    for c in components:
        descriptor = describe_component(c)
        if descriptor is not None:
            result.append(descriptor)
        else:
            other.append({"class": c.get("$type", ""), "name": c.get("name")})
    return {"meshes": result, "other": other}


def export_model(cache, model):
    app_file, = app_paths(cache, model)
    app_path = app_file.relative_to(cache).with_suffix("")
    app = pack.read_json(app_file)
    _, mesh_path, base_appearance = pack.housing_component(app, model)
    mesh_json = cache / Path(str(mesh_path) + ".json")
    mesh = pack.read_json(mesh_json)
    mesh_names = [pack.value(a["Data"]["name"]) for a in pack.root(mesh)["appearances"]]
    looks = []
    for appearance in pack.root(app)["appearances"]:
        data = appearance["Data"]
        tag = pack.value(data["name"])
        components = data["components"]
        compiled = ((data.get("compiledData") or {}).get("Data") or {}).get("Chunks")
        housing = [
            pack.value(c["meshAppearance"]) for c in components
            if "meshAppearance" in c and "mesh" in c
            and (c["mesh"] or {}).get("DepotPath", {}).get("$storage") == "string"
            and pack.resource(c["mesh"]) == mesh_path
        ]
        looks.append({
            "name": tag,
            "housing_appearances": housing,
            "missing_housing_appearances": sorted(set(housing) - set(mesh_names)),
            "components": describe_components(components),
            "compiled": describe_components(compiled) if isinstance(compiled, list) else None,
        })
    return {
        "model": model,
        "app_path": pack.depot(app_path),
        "app_hash": str(pack.fnv(app_path)),
        "housing_path": pack.depot(mesh_path),
        "housing_hash": str(pack.fnv(mesh_path)),
        "housing_default": base_appearance,
        "housing_mesh_appearances": mesh_names,
        "looks": looks,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=SSS / ".scope-cache")
    parser.add_argument("--output", type=Path, default=ROOT / "dist/native-scope-recipe-audit.json")
    args = parser.parse_args()
    cache = select_cache(args.cache)
    models = [export_model(cache, model) for model in pack.MODELS]
    document = {"schema": 1, "cache_fingerprint": cache.name, "models": models}
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(document, indent=2) + "\n", encoding="utf-8")
    print(f"{len(models)} models, {sum(len(m['looks']) for m in models)} looks: {args.output}")
    for m in models:
        for look in m["looks"]:
            if look["missing_housing_appearances"]:
                print(f"Unmatched housing appearance: {m['model']} / {look['name']}: "
                      + ", ".join(look["missing_housing_appearances"]))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError) as exc:
        raise SystemExit(f"Scope recipe audit failed: {exc}") from exc

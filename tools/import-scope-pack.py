"""Repackage an existing compiled SkinChangerPlus custom scope add-on for Skin Shaker."""
import argparse
from datetime import datetime
from pathlib import Path
import re
from zipfile import ZipFile, ZIP_DEFLATED

from package import ROOT, NEXUS_MOD_ID, git_version, meta_ini

LEGACY_ARCHIVE = "archive/pc/mod/SCP_CustomScopes.archive"
LEGACY_PATCH = LEGACY_ARCHIVE + ".xl"
LEGACY_RECORDS = "r6/tweaks/scp_custom_scopes.yaml"
ARCHIVE = "archive/pc/mod/SSS_CustomScopes.archive"
PATCH = ARCHIVE + ".xl"
RECORDS = "r6/tweaks/sss_custom_scopes.yaml"
MANIFEST = "r6/tweaks/zzzz_skinshaker_custom_scope_names.yaml"
THUMBS = "archive/pc/mod/SkinChangerPlus_ScopeThumbs.archive"
ICON_ALIASES = "r6/tweaks/sss_scope_stock_icons.yaml"
STOCK_ICONS = ROOT / "res-packs/sss/stock-icons"
STOCK_MODELS = {"long_05", "long_06", "short_04", "short_05", "short_06", "short_07", "sniper_01", "sniper_03"}
MODELS = {f"{kind}_{i:02}" for kind, count in (("long", 6), ("short", 7), ("sniper", 3)) for i in range(1, count + 1)}
TIER5 = {"long_04", "long_05", "short_06", "short_07", "sniper_01", "sniper_03"}


def parse_records(source):
    """Read only the exact cosmetic record subset emitted by the old generator."""
    records = []
    fields = {}
    current = None
    ids = set()

    def finish():
        if current is None:
            return
        model, tier, tag = current.groups()
        if model not in MODELS or (tier and model not in TIER5):
            raise ValueError(f"Unknown scope model: {model}{tier or ''}")
        base = f"Items.w_att_scope_{model}{tier or ''}"
        name = f"Items.SCP_w_att_scope_{model}{tier or ''}__{tag}"
        if name in ids:
            raise ValueError(f"Duplicate record: {name}")
        if (set(fields) != {"$base", "visualTags", "iconPath"}
                or fields["$base"] != base
                or not re.fullmatch(r"\[\s*" + re.escape(tag) + r"\s*\]", fields["visualTags"])
                or not re.fullmatch(r"[A-Za-z0-9_]+", fields["iconPath"])):
            raise ValueError(f"Non-cosmetic or invalid record: {name}")
        ids.add(name)
        records.append((name, base, tag, fields["iconPath"]))

    for line in source.splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if not line.startswith(" "):
            finish()
            current = re.fullmatch(r"Items\.SCP_w_att_scope_([a-z]+_\d\d)(_legendary)?__(scp_custom_[a-z0-9_]+):", line)
            if not current:
                raise ValueError(f"Unexpected record: {line}")
            fields = {}
        else:
            field = re.fullmatch(r"  (\$base|visualTags|iconPath):\s*(.+)", line)
            if not current or not field or field[1] in fields:
                raise ValueError(f"Unexpected field: {line}")
            fields[field[1]] = field[2].strip()
    finish()
    if not records or len(records) > 2048:
        raise ValueError("Invalid custom scope record count")
    return records


def validate_patch(text, records):
    lines = [line.rstrip() for line in text.splitlines() if line.strip()]
    if lines[:2] != ["resource:", "  patch:"] or (len(lines) - 2) % 2:
        raise ValueError("Unexpected ArchiveXL resource patch")
    expected = set()
    for _, base, tag, _ in records:
        model = base.removeprefix("Items.w_att_scope_").removesuffix("_legendary")
        expected.update((model, tag, ext) for ext in ("app", "mesh"))
    found = set()
    for i in range(2, len(lines), 2):
        source = re.fullmatch(r"    scp_custom_scopes/([a-z]+_\d\d)/(scp_custom_[a-z0-9_]+)/scope\.(app|mesh):",
                              lines[i].replace(chr(92), "/"))
        if not source or not lines[i+1].startswith("      - "):
            raise ValueError("Unexpected ArchiveXL patch entry")
        model, tag, ext = source.groups()
        target = lines[i+1][8:].replace(chr(92), "/")
        folder = rf"(?:base|ep1)/weapons/firearms/attachments/scope/w_att__scope_{model}/"
        filename = rf"w_att__scope_{model}\.app" if ext == "app" else rf"entities/meshes/w_att__scope_{model}(?:_01)?\.mesh"
        if not re.fullmatch(folder + filename, target) or source.groups() in found:
            raise ValueError("Unrelated or duplicate ArchiveXL patch")
        found.add(source.groups())
    if found != expected:
        raise ValueError("Scope records and ArchiveXL patches differ")


def convert(source, output, version, mod_id, stock_icons=STOCK_ICONS):
    if source.resolve() == output.resolve():
        raise ValueError("Choose a different output path")
    if source.is_dir():
        read = lambda name: (source / name).read_bytes()
        archive, patch, records = (read(name) for name in (LEGACY_ARCHIVE, LEGACY_PATCH, LEGACY_RECORDS))
    else:
        with ZipFile(source) as old:
            for name in (LEGACY_ARCHIVE, LEGACY_PATCH, LEGACY_RECORDS):
                if old.namelist().count(name) != 1:
                    raise ValueError(f"Missing or duplicate required member: {name}")
            archive, patch, records = (old.read(name) for name in (LEGACY_ARCHIVE, LEGACY_PATCH, LEGACY_RECORDS))
    if archive[:4] != b"RDAR" or len(archive) < 64:
        raise ValueError("Not a compiled REDengine archive")
    parsed = parse_records(records.decode("utf-8-sig"))
    # Check that every declared model/tag has an appearance and housing patch.
    # Reject unrelated game-resource patches before reusing the supplied file.
    validate_patch(patch.decode("utf-8-sig"), parsed)
    # Rename the TweakDB IDs only. The compiled archive references its original
    # visual tag and depot paths, which cannot be renamed without rebuilding.
    parsed = [(name.replace("Items.SCP_", "Items.SSS_", 1), base, tag, icon)
              for name, base, tag, icon in parsed]
    # Legacy SCP aliases now use equivalent, independently shipped SSS IDs.
    aliases = {f"scp_scope_{model}_default": f"sss_scope_{model}_default" for model in STOCK_MODELS}
    cosmetic = "".join(
        f"{name}:\n  $base: {base}\n  visualTags: [ {tag} ]\n  iconPath: {aliases.get(icon, icon)}\n\n"
        for name, base, tag, icon in parsed
    )
    thumbs = stock_icons / Path(THUMBS).name
    icon_yaml = stock_icons / Path(ICON_ALIASES).name
    with thumbs.open("rb") as f:
        if f.read(4) != b"RDAR":
            raise ValueError("Missing compiled stock scope atlas")
    manifest = "SkinShaker.customScopeLookNames:\n" + "".join(f'  - !append-once n"{name}"\n' for name, *_ in parsed)
    output.parent.mkdir(parents=True, exist_ok=True)
    with ZipFile(output, "w", ZIP_DEFLATED) as new:
        new.writestr(ARCHIVE, archive)
        new.writestr(PATCH, patch)
        new.writestr(RECORDS, cosmetic)
        new.writestr(MANIFEST, manifest)
        new.write(thumbs, THUMBS)
        new.write(icon_yaml, ICON_ALIASES)
        new.writestr("meta.ini", meta_ini(version, mod_id))
    return len(parsed)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Old compiled ZIP or directory containing archive/ and r6/")
    parser.add_argument("--version", help="Override Git version (dYYYY.MM.DD.N)")
    parser.add_argument("--mod-id", type=int, default=NEXUS_MOD_ID)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--stage", action="store_true", help="Stage the verified install files in res-packs/sss/build instead of writing a release ZIP")
    args = parser.parse_args()
    version = args.version or ("d2000.01.01.1" if args.stage else git_version(ROOT))
    if not re.fullmatch(r"d[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[0-9]+", version) or args.mod_id < 0:
        parser.error("Invalid version or mod ID")
    datetime.strptime(version[1:11], "%Y.%m.%d")
    if args.stage:
        import tempfile
        output = args.output or ROOT / "res-packs/sss/build"
        with tempfile.TemporaryDirectory() as temp:
            checked = Path(temp) / "checked.zip"
            count = convert(args.source, checked, version, args.mod_id)
            with ZipFile(checked) as pack:
                for name in (ARCHIVE, PATCH, RECORDS, MANIFEST, THUMBS, ICON_ALIASES):
                    target = output / name
                    target.parent.mkdir(parents=True, exist_ok=True)
                    target.write_bytes(pack.read(name))
            for name in (LEGACY_ARCHIVE, LEGACY_PATCH, LEGACY_RECORDS):
                (output / name).unlink(missing_ok=True)
    else:
        output = args.output or ROOT / "dist" / f"SkinShaker-sss-{version}.zip"
        count = convert(args.source, output, version, args.mod_id)
    print(f"{output}: {count} custom cosmetic records; existing binary archive reused")


if __name__ == "__main__":
    main()

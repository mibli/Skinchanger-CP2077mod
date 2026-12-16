"""Build the install ZIP from the Plus mod's deployable files only."""
from pathlib import Path
import sys
import zipfile

ROOT = Path(__file__).resolve().parents[1]
GROUPS = (
    "archive/pc/mod/SkinChangerPlus*.archive",
    "archive/pc/mod/SkinChangerPlus*.archive.xl",
    "r6/scripts/cp77skinchangerplus/**/*.reds",
    "r6/tweaks/*skinchangerplus*.yaml",
    "bin/x64/plugins/cyber_engine_tweaks/mods/SkinChangerPlus/**/*.lua",
    "bin/x64/plugins/cyber_engine_tweaks/mods/SkinChangerPlus/localization/*.json",
    "bin/x64/plugins/cyber_engine_tweaks/mods/GiveEmGuns/Data/Undiscover/SkinChangerPlus.list",
)
REQUIRED = (
    "r6/tweaks/skinchangerplus_record_names.yaml",
    "r6/scripts/cp77skinchangerplus/core/WeaponSkinChanger.reds",
    "bin/x64/plugins/cyber_engine_tweaks/mods/SkinChangerPlus/init.lua",
    "archive/pc/mod/SkinChangerPlus_Thumbs.archive",
)

def build(destination: Path) -> None:
    for path in REQUIRED:
        if not (ROOT / path).is_file():
            raise SystemExit(f"Missing required build input: {path}")
    files = sorted({
        p for pattern in GROUPS for p in ROOT.glob(pattern)
        if p.is_file()
    })
    destination = destination.resolve()
    destination.parent.mkdir(parents=True, exist_ok=True)
    temporary = destination.with_suffix(destination.suffix + ".tmp")
    try:
        with zipfile.ZipFile(temporary, "w", compression=zipfile.ZIP_DEFLATED,
                             compresslevel=6) as archive:
            for path in files:
                data = path.read_bytes()
                if data.startswith(b"version https://git-lfs.github.com/spec/v1\n"):
                    raise SystemExit(f"Unresolved Git LFS pointer: {path.relative_to(ROOT)}")
                # Stable order, timestamps and permissions for reproducible builds.
                info = zipfile.ZipInfo(path.relative_to(ROOT).as_posix(), (2020, 1, 1, 0, 0, 0))
                info.compress_type = zipfile.ZIP_DEFLATED
                info.external_attr = 0o100644 << 16
                archive.writestr(info, data, compresslevel=6)
        temporary.replace(destination)
    finally:
        temporary.unlink(missing_ok=True)
    print(f"Packaged {len(files)} files: {destination}")

if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: package-mod.py OUTPUT.zip")
    build(Path(sys.argv[1]))

"""Build two installable archives without bundling the other mod's code."""
import argparse
from datetime import datetime, timezone
from pathlib import Path
import re
import subprocess
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[1]
# Nexus assigns a real mod ID when the project is created.
NEXUS_MOD_ID = 0


def git_version(root):
    def git(*args):
        return subprocess.check_output(["git", "-C", str(root), *args], text=True).strip()

    if git("rev-parse", "--is-shallow-repository") == "true":
        raise ValueError("shallow checkout: fetch the complete history or supply --version")
    # Use UTC committer dates, not the current time or local machine time.
    # First-parent history counts releases on this branch, including merges.
    days = [
        datetime.fromisoformat(value).astimezone(timezone.utc).date()
        for value in git("log", "--first-parent", "--format=%cI", "HEAD").splitlines()
    ]
    if not days:
        raise ValueError("no commits found")
    day = days[0]
    return f"d{day:%Y.%m.%d}.{days.count(day)}"


def meta_ini(version, mod_id):
    # Only release metadata, never personal installation / tracking state.
    return ("[General]\n"
            "gameName = cyberpunk2077\n"
            f"modid = {mod_id}\n"
            "fileid = 0\n"
            f"version = {version}\n")


def validate_resources(folder):
    # Cosmetic definitions only; reject accidental reintroduction of gameplay records.
    for p in folder.rglob("*.yaml"):
        text = p.read_text(encoding="utf-8")
        for key in re.findall(r"^([^# \s][^:]*):", text, re.M):
            if not (key.startswith(("Items.SCP_", "Items.SCPI_", "UIIcon."))
                    or key in ("$dlc", "SkinShaker.shippedLookNames", "SkinShaker.customScopeLookNames")):
                raise RuntimeError(f"Unexpected resource key {key} in {p}")
        if re.search(r"^\s*statModifierGroups:|KrausserBonusStats|SCP_ExtraMod", text, re.M):
            raise RuntimeError(f"Gameplay definition in {p}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--version", help="Override the Git version (dYYYY.MM.DD.N)")
    parser.add_argument("--mod-id", type=int, default=NEXUS_MOD_ID,
                        help="Nexus mod ID (0 before publication)")
    args = parser.parse_args()
    if args.mod_id < 0:
        parser.error("mod ID must be non-negative")
    try:
        version = args.version or git_version(ROOT)
        if not re.fullmatch(r"d[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[0-9]+", version):
            raise ValueError("version must be dYYYY.MM.DD.N")
        datetime.strptime(version[1:11], "%Y.%m.%d")
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        parser.error(str(error) + "; use --version dYYYY.MM.DD.N when building outside Git")

    # Validate both components before writing either archive.
    components = []
    for foldername, label in (("runtime", "runtime"), ("resource-pack", "resources")):
        folder = ROOT / foldername
        files = [p for p in folder.rglob("*") if p.is_file() and p != folder / "meta.ini"]
        if not files:
            raise RuntimeError(f"No {foldername} files found")
        if foldername == "resource-pack":
            validate_resources(folder)
        components.append((folder, label, files))

    dist = ROOT / "dist"
    dist.mkdir(exist_ok=True)
    for folder, label, files in components:
        filename = dist / f"SkinShaker-{label}-{version}.zip"
        with ZipFile(filename, "w", compression=ZIP_DEFLATED) as archive:
            for p in sorted(files):
                archive.write(p, p.relative_to(folder).as_posix())
            archive.writestr("meta.ini", meta_ini(version, args.mod_id))
        print(filename)


if __name__ == "__main__":
    main()

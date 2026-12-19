"""Package the runtime and independently selectable resource packs."""
import argparse
from datetime import datetime, timezone
from pathlib import Path
import re
import subprocess
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[1]
# Nexus assigns a real mod ID when the project is created.
NEXUS_MOD_ID = 0
COMPONENTS = {"runtime": "runtime", "scp": "res-packs/scp", "sss": "res-packs/sss/build"}
SSS_MEMBERS = {
    "archive/pc/mod/SSS_CustomScopes.archive",
    "archive/pc/mod/SSS_CustomScopes.archive.xl",
    "archive/pc/mod/SkinChangerPlus_ScopeThumbs.archive",
    "r6/tweaks/sss_scope_stock_icons.yaml",
    "r6/tweaks/sss_custom_scopes.yaml",
    "r6/tweaks/zzzz_skinshaker_custom_scope_names.yaml",
}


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
            if not (key.startswith(("Items.SCP_", "Items.SCPI_", "Items.SSS_w_att_scope_", "UIIcon."))
                    or key in ("$dlc", "SkinShaker.shippedLookNames", "SkinShaker.customScopeLookNames")):
                raise RuntimeError(f"Unexpected resource key {key} in {p}")
        if re.search(r"^\s*statModifierGroups:|KrausserBonusStats|SCP_ExtraMod", text, re.M):
            raise RuntimeError(f"Gameplay definition in {p}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--component", action="append", choices=COMPONENTS, help="Repeat to select install ZIPs (default: runtime and scp; sss requires a generated/imported build)")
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

    # Validate every requested component before writing any archive.
    components = []
    for label in dict.fromkeys(args.component or ("runtime", "scp")):
        folder = ROOT / COMPONENTS[label]
        files = [p for p in folder.rglob("*") if p.is_file() and p.relative_to(folder).parts[0] in ("archive", "r6", "bin")]
        if not files:
            parser.error(f"No {label} install files in {folder}; build or import SSS first if selected")
        if label != "runtime":
            validate_resources(folder)
        if label == "sss":
            if {p.relative_to(folder).as_posix() for p in files} != SSS_MEMBERS:
                parser.error("Incomplete or unexpected SSS installation tree")
            for name in ("SSS_CustomScopes.archive", "SkinChangerPlus_ScopeThumbs.archive"):
                with (folder / "archive/pc/mod" / name).open("rb") as f:
                    if f.read(4) != b"RDAR":
                        parser.error(f"SSS build does not contain a valid {name}")
            records = (folder / "r6/tweaks/sss_custom_scopes.yaml").read_text()
            names = (folder / "r6/tweaks/zzzz_skinshaker_custom_scope_names.yaml").read_text()
            expected = re.findall(r"^Items\.SSS_w_att_scope_[^:\n]+(?=:)", records, re.M)
            actual = re.findall(r'!append-once n"([^"]+)"', names)
            if not expected or sorted(expected) != sorted(actual) or len(set(actual)) != len(actual):
                parser.error("SSS record catalogue does not match the generated records")
            aliases = (folder / "r6/tweaks/sss_scope_stock_icons.yaml").read_text()
            defined = set(re.findall(r"^UIIcon\.(sss_scope_[^:\n]+):", aliases, re.M))
            required = set(re.findall(r"^  iconPath: (sss_scope_\w+)$", records, re.M))
            if not required <= defined:
                parser.error("SSS records reference missing stock icon aliases")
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

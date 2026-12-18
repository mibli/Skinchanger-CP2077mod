"""Build two installable archives without bundling the other mod's code."""
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED
import argparse
from datetime import date, datetime
import re

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--version", default=date.today().strftime("d%Y%m%d"),
                    help="Nexus archive version: dYYYYMMDD or dYYYYMMDD.N")
args = parser.parse_args()
version = args.version
if not re.fullmatch(r"d[0-9]{8}(?:\.[1-9][0-9]*)?", version):
    parser.error("version must be dYYYYMMDD or dYYYYMMDD.N (positive revision)")
try:
    datetime.strptime(version[1:9], "%Y%m%d")
except ValueError:
    parser.error("version contains an invalid calendar date")

root=Path(__file__).resolve().parents[1]
dist=root/"dist";dist.mkdir(exist_ok=True)
for component,filename in (("runtime",f"SkinShaker-runtime-{version}.zip"),("resource-pack",f"SkinShaker-resources-{version}.zip")):
    folder=root/component
    files=[p for p in folder.rglob("*") if p.is_file()]
    if not files:
        raise RuntimeError(f"No {component} files found")
    if component=="resource-pack":
        # Cosmetic definitions only; reject accidental reintroduction of gameplay records.
        for p in folder.rglob("*.yaml"):
            text=p.read_text(encoding="utf-8")
            for key in re.findall(r"^([^# \s][^:]*):",text,re.M):
                if not (key.startswith(("Items.SCP_","Items.SCPI_","UIIcon.")) or key in ("$dlc","SkinShaker.shippedLookNames")):
                    raise RuntimeError(f"Unexpected resource key {key} in {p}")
            if re.search(r"^\s*statModifierGroups:|KrausserBonusStats|SCP_ExtraMod",text,re.M):
                raise RuntimeError(f"Gameplay definition in {p}")
    with ZipFile(dist/filename,"w",compression=ZIP_DEFLATED) as z:
        for p in sorted(files):
            z.write(p,p.relative_to(folder).as_posix())
    print(dist/filename)

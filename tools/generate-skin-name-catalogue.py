"""Regenerate the shipped weapon look catalogue from the Plus tweak files."""
from pathlib import Path
import re

tweaks = Path(__file__).resolve().parents[1] / "r6" / "tweaks"
sources = (
    "skinchangerplus.yaml",
    "^skinchangerplus_records.yaml",
    "^skinchangerplus_records_ep1.yaml",
    "_skinchangerplus_iconic.yaml",
    "_skinchangerplus_iconic_ep1.yaml",
    "_skinchangerplus_secret_looks.yaml",
)
pattern = re.compile(
    r"^(Items\.SCP(?:_|[BIJKN]\d*_)[A-Za-z0-9_]+__[A-Za-z0-9_]+):\s*(?:#.*)?$",
    re.MULTILINE,
)
names = sorted({
    name
    for source in sources
    for name in pattern.findall((tweaks / source).read_text(encoding="utf-8"))
})
if not names:
    raise RuntimeError("No skin records found")
out = (
    "# Generated from the shipped Skin Changer Plus weapon-look YAML definitions.\n"
    "# Runtime name lookup must not depend on CET's debug name table.\n"
    "SkinChangerPlus.shippedLookNames:\n"
    + "".join(f'  - n"{name}"\n' for name in names)
)
(tweaks / "skinchangerplus_record_names.yaml").write_text(out, encoding="utf-8")
print(f"Wrote {len(names)} record names")

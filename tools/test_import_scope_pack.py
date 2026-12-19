"""The legacy archive is copied verbatim; only cosmetic records are admitted."""
import importlib.util
from pathlib import Path
import tempfile
from zipfile import ZipFile

spec = importlib.util.spec_from_file_location("scope_import", Path(__file__).with_name("import-scope-pack.py"))
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
records = """Items.SCP_w_att_scope_short_01__scp_custom_graphite:
  $base: Items.w_att_scope_short_01
  visualTags: [ scp_custom_graphite ]
  iconPath: gimleteye_default

Items.SCP_w_att_scope_sniper_01_legendary__scp_custom_matte_black:
  $base: Items.w_att_scope_sniper_01_legendary
  visualTags: [ scp_custom_matte_black ]
  iconPath: scp_scope_sniper_01_default
"""
archive = b"RDAR" + bytes(range(128))
patch = ("resource:\n  patch:\n" + "".join(
    f"    scp_custom_scopes/{model}/{tag}/scope.{ext}:\n"
    f"      - base/weapons/firearms/attachments/scope/w_att__scope_{model}/{path}\n"
    for model, tag in (("short_01", "scp_custom_graphite"), ("sniper_01", "scp_custom_matte_black"))
    for ext, path in (("app", f"w_att__scope_{model}.app"),
                      ("mesh", f"entities/meshes/w_att__scope_{model}_01.mesh"))
)).encode()

with tempfile.TemporaryDirectory() as temp:
    root = Path(temp)
    old, new = root / "old.zip", root / "new.zip"
    with ZipFile(old, "w") as f:
        f.writestr(module.LEGACY_ARCHIVE, archive)
        f.writestr(module.LEGACY_PATCH, patch)
        f.writestr(module.LEGACY_RECORDS, records)
        f.writestr("r6/scripts/cp77skinchangerplus/core/SkinScopeCatalogue.reds", "legacy")
    icons = root / "stock-icons"
    icons.mkdir()
    (icons / Path(module.THUMBS).name).write_bytes(archive)
    (icons / Path(module.ICON_ALIASES).name).write_text("UIIcon.sss_scope_sniper_01_default: {}\n")
    assert module.convert(old, new, "d2026.12.18.1", 0, icons) == 2
    with ZipFile(new) as f:
        assert set(f.namelist()) == {module.ARCHIVE, module.PATCH, module.RECORDS, module.MANIFEST, module.THUMBS, module.ICON_ALIASES, "meta.ini"}
        assert f.read(module.ARCHIVE) == archive and f.read(module.PATCH) == patch
        assert module.parse_records(f.read(module.RECORDS).decode().replace("Items.SSS_", "Items.SCP_")) == module.parse_records(records.replace("scp_scope_sniper_01_default", "sss_scope_sniper_01_default"))
        assert f.read(module.THUMBS) == archive
        assert b'Items.SSS_w_att_scope_short_01__scp_custom_graphite' in f.read(module.MANIFEST)
        assert b'Items.SSS_w_att_scope_sniper_01_legendary__scp_custom_matte_black' in f.read(module.MANIFEST)
        assert b"version = d2026.12.18.1" in f.read("meta.ini")
    for bad in (records.replace("gimleteye_default", 'evil/path'),
                records.replace("Items.w_att_scope_short_01", "Items.w_att_scope_short_02"),
                records + "  statModifierGroups: []\n",
                records + records,
                records.replace("scp_custom_graphite ]", "default ]")):
        try:
            module.parse_records(bad)
            raise AssertionError("invalid legacy records accepted")
        except ValueError:
            pass
print("custom scope pack import tests passed")

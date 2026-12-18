"""Exercise the release naming and cosmetic-only package guard in isolation."""
from datetime import date
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from zipfile import ZipFile

with tempfile.TemporaryDirectory() as temp:
    root = Path(temp)
    (root / "tools").mkdir()
    shutil.copyfile(Path(__file__).with_name("package.py"), root / "tools/package.py")
    (root / "runtime/r6/scripts").mkdir(parents=True)
    (root / "runtime/r6/scripts/sample.reds").write_text("// sample")
    (root / "resource-pack/r6/tweaks").mkdir(parents=True)
    tweak = root / "resource-pack/r6/tweaks/sample.yaml"
    tweak.write_text("Items.SCP_Test:\n  appearanceName: test\n")

    def build(*args):
        return subprocess.run([sys.executable, str(root / "tools/package.py"), *args],
                              capture_output=True, text=True)

    for args, version in [((), date.today().strftime("d%Y%m%d")),
                          (("--version", "d20261218.1"), "d20261218.1")]:
        result = build(*args)
        assert result.returncode == 0, result.stderr
        for component, member in [("runtime", "r6/scripts/sample.reds"),
                                  ("resources", "r6/tweaks/sample.yaml")]:
            with ZipFile(root / "dist" / f"SkinShaker-{component}-{version}.zip") as archive:
                assert archive.namelist() == [member]
    for version in ("20261218", "d20260230", "d20261218.0", "d20261218/1"):
        assert build("--version", version).returncode != 0
    tweak.write_text("Items.UnwantedGameplayRecord:\n  statModifierGroups: []\n")
    assert build("--version", "d20261218.2").returncode != 0

print("package tests passed")

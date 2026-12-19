"""Exercise Git-derived versions, metadata and the cosmetic resource guard."""
import configparser
import os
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
    (root / "res-packs/sss").mkdir(parents=True)
    shutil.copyfile(Path(__file__).resolve().parents[1] / "res-packs/sss/scope-icons.json", root / "res-packs/sss/scope-icons.json")
    (root / "runtime/r6/scripts").mkdir(parents=True)
    (root / "runtime/r6/scripts/sample.reds").write_text("// sample")
    (root / "res-packs/scp/r6/tweaks").mkdir(parents=True)
    tweak = root / "res-packs/scp/r6/tweaks/sample.yaml"
    tweak.write_text("Items.SCP_Test:\n  appearanceName: test\n")

    def git(*args, env=None):
        return subprocess.run(["git", "-C", str(root), *args], check=True,
                              capture_output=True, text=True, env=env)

    def commit(date):
        env = dict(os.environ, GIT_AUTHOR_DATE=date, GIT_COMMITTER_DATE=date)
        git("commit", "--allow-empty", "-m", date, env=env)

    def build(*args):
        return subprocess.run([sys.executable, str(root / "tools/package.py"), *args],
                              capture_output=True, text=True)

    def verify(version, mod_id):
        for component, member in [("runtime", "r6/scripts/sample.reds"),
                                  ("scp", "r6/tweaks/sample.yaml")]:
            with ZipFile(root / "dist" / f"SkinShaker-{component}-{version}.zip") as archive:
                assert set(archive.namelist()) == {member, "meta.ini"}
                config = configparser.ConfigParser()
                config.read_string(archive.read("meta.ini").decode())
                assert config["General"] == {
                    "gamename": "cyberpunk2077", "modid": str(mod_id),
                    "fileid": "0", "version": version,
                }

    # Building outside Git requires an explicit version.
    assert build().returncode != 0
    git("init")
    git("config", "user.name", "Package Test")
    git("config", "user.email", "package-test@example.invalid")
    git("add", ".")
    commit("2026-12-17T20:00:00+00:00")
    commit("2026-12-18T10:00:00+00:00")
    commit("2026-12-18T12:00:00+00:00")
    # This commit's local calendar date is 19th; in UTC it is still 18th.
    commit("2026-12-19T00:30:00+02:00")
    result = build()
    assert result.returncode == 0, result.stderr
    verify("d2026.12.18.3", 0)
    # Rebuilding HEAD preserves its version.
    assert build().returncode == 0
    verify("d2026.12.18.3", 0)
    git("checkout", "--detach", "HEAD~2")
    result = build()
    assert result.returncode == 0, result.stderr
    verify("d2026.12.18.1", 0)
    result = build("--version", "d2026.12.18.12", "--mod-id", "12345")
    assert result.returncode == 0, result.stderr
    verify("d2026.12.18.12", 12345)
    for version in ("20261218", "d2026.02.30.1", "d2026.12.18", "d2026.12.18/1"):
        assert build("--version", version).returncode != 0
    assert build("--mod-id", "-1").returncode != 0
    # A runtime-only request does not read or package either optional pack.
    assert build("--component", "runtime", "--version", "d2026.12.18.97").returncode == 0
    assert (root / "dist/SkinShaker-runtime-d2026.12.18.97.zip").exists()
    assert not (root / "dist/SkinShaker-scp-d2026.12.18.97.zip").exists()
    assert build("--component", "sss", "--version", "d2026.12.18.96").returncode != 0
    scope = root / "res-packs/sss/build"
    (scope / "archive/pc/mod").mkdir(parents=True)
    (scope / "r6/tweaks").mkdir(parents=True)
    (scope / "archive/pc/mod/SSS_CustomScopes.archive").write_bytes(b"RDAR")
    (scope / "archive/pc/mod/SSS_CustomScopes.archive.xl").write_text("resource: {}")
    rec = "Items.SSS_w_att_scope_short_04__sss_custom_matte_black"
    (scope / "r6/tweaks/sss_custom_scopes.yaml").write_text(rec + ":\n  visualTags: [ sss_custom_matte_black ]\n  iconPath: kanone_mini_default\n")
    (scope / "r6/tweaks/zzzz_skinshaker_custom_scope_names.yaml").write_text('SkinShaker.customScopeLookNames:\n  - !append-once n"' + rec + '"\n')
    assert build("--component", "sss", "--version", "d2026.12.18.96").returncode == 0
    with ZipFile(root / "dist/SkinShaker-sss-d2026.12.18.96.zip") as archive:
        assert len(archive.namelist()) == 5
    assert not (root / "dist/SkinShaker-runtime-d2026.12.18.96.zip").exists()
    (scope / "r6/tweaks/sss_custom_scopes.yaml").write_text(rec + ":\n  visualTags: [ sss_custom_matte_black ]\n  iconPath: scp_scope_short_04_default\n")
    assert build("--component", "sss", "--version", "d2026.12.18.95").returncode != 0
    tweak.write_text("Items.UnwantedGameplayRecord:\n  statModifierGroups: []\n")
    assert build("--version", "d2026.12.18.99").returncode != 0
    assert not list((root / "dist").glob("*d2026.12.18.99.zip"))

print("package tests passed")

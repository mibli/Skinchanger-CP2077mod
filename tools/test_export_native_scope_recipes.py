"""Audit format tests without game files."""
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("scope_recipes", Path(__file__).with_name("export-native-scope-recipes.py"))
audit = importlib.util.module_from_spec(spec)
spec.loader.exec_module(audit)
pack = audit.pack


def write_json(path, chunk):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps({"Data": {"RootChunk": chunk}}))


class ScopeRecipeAuditTests(unittest.TestCase):
    def test_components_and_missing_mesh_look(self):
        with tempfile.TemporaryDirectory() as work:
            cache = Path(work)
            model = "short_06"
            stem = Path("base/weapons/firearms/attachments/scope/w_att__scope_short_06")
            mesh = stem / "entities/meshes/w_att__scope_short_06_01.mesh"

            def look(name):
                component = {"$type": "entSkinnedMeshComponent", "name": pack.cname("housing"),
                             "mesh": pack.ref(mesh), "meshAppearance": pack.cname(name),
                             "id": 17446744073709551615, "chunkMask": 18446744073709551615,
                             "skinning": {"bindName": pack.cname("scope")}}
                return {"Data": {"name": pack.cname(name), "components": [component],
                                 "compiledData": {"Data": {"Chunks": [component]}}}}

            write_json(cache / stem / "w_att__scope_short_06.app.json",
                       {"appearances": [look("default"), look("neon3")]})
            write_json(cache / Path(str(mesh) + ".json"),
                       {"appearances": [{"Data": {"name": pack.cname("default")}}]})
            result = audit.export_model(cache, model)
            self.assertEqual(result["app_hash"], "9219498060280857075")
            self.assertEqual(result["looks"][1]["missing_housing_appearances"], ["neon3"])
            self.assertEqual(result["looks"][0]["compiled"]["meshes"][0]["fields"]["chunkMask"],
                             18446744073709551615)
            self.assertEqual(result["looks"][0]["components"]["meshes"][0]["mesh_hash"],
                             str(pack.fnv(mesh)))

    def test_cache_selection_fails_for_ambiguity(self):
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            for fingerprint in ("first", "second"):
                for m in pack.MODELS:
                    name = f"w_att__scope_{m}"
                    path = root / fingerprint / "base/weapons/firearms/attachments/scope" / name / (name + ".app.json")
                    write_json(path, {})
                if fingerprint == "first":
                    self.assertEqual(audit.select_cache(root), root / fingerprint)
            with self.assertRaises(ValueError):
                audit.select_cache(root)
            self.assertEqual(audit.select_cache(root / "second"), root / "second")


if __name__ == "__main__":
    unittest.main()

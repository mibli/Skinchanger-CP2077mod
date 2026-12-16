import copy
import importlib.util
import tempfile
import unittest
from unittest.mock import patch
from pathlib import Path

spec = importlib.util.spec_from_file_location("scope_pack", Path(__file__).with_name("generate-scope-pack.py"))
pack = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pack)

def doc(root):
    return {"Header":{"WKitJsonVersion":"0.0.9"}, "Data":{"RootChunk":root,"EmbeddedFiles":[]}}

def template():
    return doc({"$type":"Multilayer_LayerTemplate","overrides":{
        "colorScale":[{"n":pack.cname("vanilla"),"v":{"Elements":[1,1,1]}},{"n":pack.cname("other"),"v":{"Elements":[0,1,0]}}],
        "roughLevelsOut":[{"n":pack.cname("vanilla"),"v":{"Elements":[1,0]}}],
        "metalLevelsOut":[{"n":pack.cname("vanilla"),"v":{"Elements":[1,0]}}]
    }, "defaultOverrides":{}})

class ScopeTests(unittest.TestCase):
    def setUp(self):
        self.specs = pack.load_config(pack.ROOT / "tools/scope-presets.yaml")
    def test_config(self):
        graphite = self.specs["short_01"]["scp_custom_graphite"]
        self.assertEqual(len(self.specs), 16)
        self.assertEqual(graphite["roughness"], .75)
        self.assertEqual(graphite["metalness"], .35)
        self.assertEqual(graphite["layers"], [0,1,2,3,4,5,6,10,11,12,17,18])
    def test_template(self):
        original = template()
        clone = pack.tint_template(original, self.specs["short_01"]["scp_custom_graphite"], ("vanilla",)*3)
        self.assertEqual(clone["overrides"]["roughLevelsOut"][0]["v"], {"Elements": [0,.75]})
        self.assertEqual(clone["overrides"]["metalLevelsOut"][0]["v"], {"Elements": [0,.35]})
        self.assertEqual(clone["overrides"]["colorScale"][0]["v"], {"Elements": [52/255,54/255,58/255]})
        self.assertEqual(original, template())
        self.assertEqual(clone["overrides"]["colorScale"][1], pack.root(original)["overrides"]["colorScale"][1])
        self.assertEqual(pack.value(clone["overrides"]["colorScale"][0]["n"]), "vanilla")
    def test_setup_only_selected_layer(self):
        layer = {"material":pack.ref("base/material.mltemplate"), **{field:pack.cname("vanilla") for field in pack.TINT_FIELDS},"overrides":pack.cname("None")}
        setup = doc({"layers":[copy.deepcopy(layer), copy.deepcopy(layer)]})
        class Assets:
            def get(self, p):
                return copy.deepcopy(setup if p.suffix == ".mlsetup" else template())
        with tempfile.TemporaryDirectory() as d:
            src = Path(d)
            out, files = pack.recolor_setup(Assets(), src, Path("base/example.mlsetup"), Path("test"), {**self.specs["short_01"]["scp_custom_graphite"], "layers":[0]},"scp_custom_graphite")
            result = pack.root(pack.read_json(src / (str(out)+".json")))
            self.assertEqual(result["layers"][1], layer)
            self.assertEqual(pack.value(result["layers"][0]["colorScale"]), "vanilla")
            self.assertNotEqual(result["layers"][0]["material"], layer["material"])
            self.assertEqual(len(files), 2)
    def test_distinct_existing_presets_get_distinct_private_templates(self):
        base = {"material":pack.ref("base/material.mltemplate"), **{field:pack.cname("vanilla") for field in pack.TINT_FIELDS}, "overrides":pack.cname("None")}
        other = {**base, "colorScale":pack.cname("other")}
        setup = doc({"layers":[copy.deepcopy(base), copy.deepcopy(other), copy.deepcopy(base), copy.deepcopy(other)]})
        class Assets:
            def get(self, p):
                return copy.deepcopy(setup if p.suffix == ".mlsetup" else template())
        with tempfile.TemporaryDirectory() as d:
            src = Path(d)
            out, files = pack.recolor_setup(Assets(), src, Path("base/example.mlsetup"), Path("test"),
                {**self.specs["short_01"]["scp_custom_graphite"], "layers":[0,1,2]}, "scp_custom_graphite")
            layers = pack.root(pack.read_json(src / (str(out)+".json")))["layers"]
            self.assertEqual(len(files), 3)
            self.assertEqual(layers[0]["material"], layers[2]["material"])
            self.assertNotEqual(layers[0]["material"], layers[1]["material"])
            self.assertEqual(layers[3], other)
    def test_auto_layer_selection_and_report(self):
        def layer(path, opacity=1, combined="None"):
            return {"material":pack.ref(path), "colorScale":pack.cname("vanilla"),
                "overrides":pack.cname(combined), "opacity":opacity}
        layers = [
            layer("base/surfaces/materials/plastic/body.mltemplate"),
            layer("base/surfaces/materials/metal/frame.mltemplate"),
            layer("base/surfaces/materials/glass/glass.mltemplate"),
            layer("base/surfaces/materials/plastic/overlay.mltemplate", .5),
            layer("base/surfaces/materials/metal/hidden.mltemplate", 0),
            layer("base/surfaces/materials/plastic/combined.mltemplate", 1, "preset"),
            layer("base/surfaces/materials/special/unused.mltemplate"),
        ]
        self.assertEqual(pack.suggest_layers(layers), [0,1])
        self.assertEqual(pack.layer_info(layers[2], 2)["family"], "glass")
        self.assertFalse(pack.layer_info(layers[3], 3)["suggested"])
        specs = pack.load_config(pack.ROOT / "tools/scope-presets.yaml", ["long_01"])
        self.assertIn(4, specs["long_01"]["scp_custom_graphite"]["layers"])
    def test_material_library_and_legacy_config(self):
        with tempfile.TemporaryDirectory() as d:
            config = Path(d) / "config.yaml"
            config.write_text("""models: [short_01]
materials:
  body: {color: '#123456', roughness: 0.6, metalness: 0.2}
  trim: {color: '#303030', roughness: 0.9, metalness: 0.0}
presets:
  two_tone:
    material: body
    layers: [0]
    layer_materials: {1: trim}
  legacy: {color: '#111111', roughness: 0.3, metalness: 0.4}
""")
            result = pack.load_config(config)["short_01"]
            two = result["scp_custom_two_tone"]
            self.assertEqual(two["color"], "#123456")
            self.assertEqual(two["layer_materials"][1]["color"], "#303030")
            self.assertEqual(result["scp_custom_legacy"]["layers"], "auto")
            base = {"material":pack.ref("base/material.mltemplate"), **{field:pack.cname("vanilla") for field in pack.TINT_FIELDS},"overrides":pack.cname("None")}
            setup = doc({"layers":[copy.deepcopy(base), copy.deepcopy(base)]})
            class Assets:
                def get(self, p):
                    return copy.deepcopy(setup if p.suffix == ".mlsetup" else template())
            src = Path(d)
            out, files = pack.recolor_setup(Assets(), src, Path("base/example.mlsetup"), Path("test"), two, "scp_custom_two_tone")
            layers = pack.root(pack.read_json(src / (str(out)+".json")))["layers"]
            self.assertNotEqual(layers[0]["material"], layers[1]["material"])
            self.assertEqual(len(files), 3)
    def test_batch_compiles_by_output_directory(self):
        with tempfile.TemporaryDirectory() as d:
            base = Path(d)
            source, staging = base / "source", base / "staging"
            sources = [source / p for p in ("a/one.mi.json", "a/two.mi.json", "b/three.mesh.json")]
            for f in sources:
                f.parent.mkdir(parents=True, exist_ok=True)
                f.touch()
            calls = []
            def fake_run(cli, *args):
                calls.append(args)
                folder = args[-1]
                for f in args[2:-2]:
                    (folder / f.with_suffix("").name).write_bytes(b"CR2W")
            with patch.object(pack, "run", fake_run):
                pack.compile_sources("wolvenkit-cli", sources, source, staging)
            self.assertEqual(len(calls), 2)
            self.assertTrue((staging / "a/two.mi").is_file())
    def test_catalogue_and_tweaks(self):
        # Exercise all supported model branches and legendary records.
        specs = {m:self.specs["short_01"] for m in pack.MODELS}
        old = (pack.ROOT / pack.CAT).read_text()
        new = pack.patch_catalogue(old,specs)
        self.assertEqual(new.count('return "scp_custom_graphite";'),16)
        self.assertEqual(new.count('return "scp_custom_matte_black";'),16)
        self.assertEqual(new.count('return "Graphite";'),1)
        record = pack.tweak_records((pack.ROOT / pack.RECORDS).read_text(),specs)
        self.assertEqual(record.count("visualTags: [ scp_custom_graphite ]"),22)
        self.assertIn("Items.SCP_w_att_scope_long_04_legendary__scp_custom_graphite:",record)
        self.assertIn("$base: Items.w_att_scope_long_04_legendary",record)
    def test_fnv(self):
        self.assertEqual(pack.fnv(Path("scp_darkgrey/scopes/short_01.mlsetup")),12999651508205695114)

if __name__ == "__main__":
    unittest.main()

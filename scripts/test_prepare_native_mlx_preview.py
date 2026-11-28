import plistlib
import shutil
import tempfile
import unittest
from pathlib import Path

from prepare_native_mlx_preview import BASE, PREVIEW, SCHEME, prepare, render_project

ROOT = Path(__file__).resolve().parents[1]


class NativeMLXPreviewTests(unittest.TestCase):
    def fixture(self, root):
        source = ROOT / "app" / "iGenticDiagnostics"
        destination = root / "app" / "iGenticDiagnostics"
        shutil.copytree(source / BASE, destination / BASE)
        (destination / "iGenticDiagnostics").mkdir()
        shutil.copyfile(source / "iGenticDiagnostics" / "Info.plist",
                        destination / "iGenticDiagnostics" / "Info.plist")
        return destination

    def test_isolated_preview_and_base_bytes_unchanged(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            directory = self.fixture(root)
            base = directory / BASE / "project.pbxproj"
            info = directory / "iGenticDiagnostics" / "Info.plist"
            original = base.read_bytes(), info.read_bytes()
            output = prepare(root)
            self.assertEqual(output, directory / PREVIEW)
            self.assertEqual((base.read_bytes(), info.read_bytes()), original)
            generated = (output / "project.pbxproj").read_text()
            self.assertEqual(generated.count("IGENTIC_LOCAL_MLX_PREVIEW"), 2)
            self.assertEqual(generated.count("PRODUCT_BUNDLE_IDENTIFIER = org.example.iGenticDiagnostics.mlxpreview;"), 2)
            self.assertNotIn("PRODUCT_BUNDLE_IDENTIFIER = org.example.iGenticDiagnostics;", generated)
            self.assertIn("relativePath = ../../Tools/MLXModelLab;", generated)
            self.assertIn("productName = MLXProbe;", generated)
            preview = plistlib.loads((output / "PreviewInfo.plist").read_bytes())
            self.assertEqual(preview["CFBundleDisplayName"], "iGentic MLX Preview")
            self.assertNotIn("CFBundleURLTypes", preview)
            self.assertEqual(preview["CFBundleIdentifier"], "$(PRODUCT_BUNDLE_IDENTIFIER)")
            scheme = (output / "xcshareddata" / "xcschemes" / SCHEME).read_text()
            self.assertNotIn(f"container:{BASE}", scheme)
            self.assertEqual(scheme.count(f"container:{PREVIEW}"), 4)
            with self.assertRaises(FileExistsError):
                prepare(root)
            self.assertEqual((output / "project.pbxproj").read_text(), generated)

    def test_project_drift_fails_before_generation(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            directory = self.fixture(root)
            base = directory / BASE / "project.pbxproj"
            base.write_text(base.read_text().replace("PRODUCT_BUNDLE_IDENTIFIER = org.example.iGenticDiagnostics;", "PRODUCT_BUNDLE_IDENTIFIER = custom.id;"))
            with self.assertRaises(ValueError):
                prepare(root)
            self.assertFalse((directory / PREVIEW).exists())

    def test_duplicate_preview_and_symlink_are_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            directory = self.fixture(root)
            base = directory / BASE / "project.pbxproj"
            with self.assertRaises(ValueError):
                render_project(render_project(base.read_text()))
            output = directory / PREVIEW
            output.symlink_to(directory / BASE, target_is_directory=True)
            with self.assertRaises(FileExistsError):
                prepare(root)
            self.assertTrue(output.is_symlink())


if __name__ == "__main__":
    unittest.main()

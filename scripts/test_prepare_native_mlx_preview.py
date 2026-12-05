import plistlib
import shutil
import tempfile
import unittest
from pathlib import Path

from prepare_native_mlx_preview import BASE, PREVIEW, PRIMARY, SCHEME, prepare, render_project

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

    def test_primary_links_mlx_without_changing_app_identity_or_handoff(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            directory = self.fixture(root)
            base = directory / BASE / "project.pbxproj"
            info = directory / "iGenticDiagnostics" / "Info.plist"
            original = base.read_bytes(), info.read_bytes()
            output = prepare(root, primary=True)
            self.assertEqual(output, directory / PRIMARY)
            self.assertEqual((base.read_bytes(), info.read_bytes()), original)
            generated = (output / "project.pbxproj").read_text()
            self.assertEqual(generated.count("IGENTIC_LOCAL_MLX_PRIMARY"), 2)
            self.assertEqual(generated.count("ENABLE_DEBUG_DYLIB = NO;"), 2)
            self.assertNotIn("IGENTIC_LOCAL_MLX_PREVIEW", generated)
            self.assertEqual(generated.count("PRODUCT_BUNDLE_IDENTIFIER = org.example.iGenticDiagnostics;"), 2)
            self.assertEqual(generated.count("PRODUCT_BUNDLE_IDENTIFIER = org.example.iGenticDiagnosticsUITests;"), 2)
            self.assertEqual(generated.count("INFOPLIST_FILE = iGenticDiagnostics/Info.plist;"), 2)
            self.assertNotIn(".mlxpreview", generated)
            self.assertIn("productName = MLXProbe;", generated)
            self.assertIn("CFBundleURLTypes", plistlib.loads(info.read_bytes()))
            self.assertFalse((output / "PreviewInfo.plist").exists())
            scheme = (output / "xcshareddata" / "xcschemes" / SCHEME).read_text()
            self.assertEqual(scheme.count(f"container:{PRIMARY}"), 4)
            self.assertNotIn(f"container:{BASE}", scheme)
            with self.assertRaises(FileExistsError):
                prepare(root, primary=True)
            self.assertEqual((output / "project.pbxproj").read_text(), generated)
            # Both modes can be generated without overwriting each other.
            self.assertEqual(prepare(root), directory / PREVIEW)
            self.assertEqual((output / "project.pbxproj").read_text(), generated)

    def test_primary_preserves_shortcuts_and_only_enables_bounded_runtime(self):
        source = (ROOT / "app/iGenticDiagnostics/iGenticDiagnostics/iGenticDiagnosticsApp.swift").read_text()
        self.assertEqual(source.count("#if IGENTIC_LOCAL_MLX_PREVIEW || IGENTIC_LOCAL_MLX_PRIMARY"), 2)
        self.assertIn("#if !IGENTIC_LOCAL_MLX_PREVIEW\nstruct iGenticDiagnosticsShortcuts", source)
        self.assertIn("MLXProbe.runInstalledQwenDiagnostic()", source)
        self.assertIn("MLXProbe.runInstalledQwenDecisionProbe()", source)

    def test_primary_refuses_drift_and_existing_symlink(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            directory = self.fixture(root)
            base = directory / BASE / "project.pbxproj"
            with self.assertRaises(ValueError):
                render_project(render_project(base.read_text(), primary=True), primary=True)
            with self.assertRaises(ValueError):
                render_project(base.read_text().replace("PRODUCT_BUNDLE_IDENTIFIER = org.example.iGenticDiagnostics;", "PRODUCT_BUNDLE_IDENTIFIER = custom.id;"), primary=True)
            output = directory / PRIMARY
            output.symlink_to(directory / BASE, target_is_directory=True)
            with self.assertRaises(FileExistsError):
                prepare(root, primary=True)
            self.assertTrue(output.is_symlink())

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

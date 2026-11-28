import hashlib
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from verify_open_weight_artifact import ArtifactRejected, verify


class OpenWeightArtifactVerificationTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.directory = self.root / "models"
        self.directory.mkdir()
        self.model = self.directory / "synthetic.gguf"
        self.model.write_bytes(b"synthetic fixture only; not executable weights")
        self.manifest_path = self.root / "manifest.json"
        self.manifest = {
            "model_id": "fixture/local-model",
            "filename": self.model.name,
            "sha256": hashlib.sha256(self.model.read_bytes()).hexdigest(),
            "size_bytes": self.model.stat().st_size,
            "source_revision": "a" * 40,
            "license_reviewed": True,
        }
        self.save()

    def save(self):
        self.manifest_path.write_text(json.dumps(self.manifest))

    def check_rejected(self):
        self.save()
        with self.assertRaises(ArtifactRejected):
            verify(self.manifest_path, self.directory)

    def test_verified_fixture(self):
        self.assertTrue(verify(self.manifest_path, self.directory)["verified"])

    def test_rejects_modified_bytes_at_same_size(self):
        self.model.write_bytes(b"x" * self.model.stat().st_size)
        self.check_rejected()

    def test_rejects_wrong_size(self):
        self.manifest["size_bytes"] += 1
        self.check_rejected()

    def test_rejects_absolute_and_traversal_paths(self):
        for filename in ("../secret.gguf", "/tmp/foo.gguf", "subdir/file.gguf"):
            self.manifest["filename"] = filename
            self.check_rejected()

    def test_rejects_symlink_file(self):
        self.model.unlink()
        self.model.symlink_to(self.manifest_path)
        self.check_rejected()

    def test_rejects_noncanonical_model_identity(self):
        for model_id in (
            "publisher/../private", "publisher//model",
            "publisher/model/extra", "publisher/.", "/model",
            "model-without-publisher",
        ):
            with self.subTest(model_id=model_id):
                self.manifest["model_id"] = model_id
                self.check_rejected()

    def test_rejects_unpinned_revision(self):
        self.manifest["source_revision"] = "main"
        self.check_rejected()

    def test_rejects_missing_license_review(self):
        self.manifest["license_reviewed"] = False
        self.check_rejected()

    def test_rejects_bool_size(self):
        self.manifest["size_bytes"] = True
        self.check_rejected()

    def test_rejects_duplicate_manifest_fields_even_if_values_match(self):
        # JSON allows duplicate object members syntactically, but a pinned
        # artifact manifest must not depend on the parser\'s last-key policy.
        encoded = json.dumps(self.manifest)
        duplicate = encoded.replace(
            '"license_reviewed": true',
            '"license_reviewed": true, "license_reviewed": true',
        )
        self.assertNotEqual(encoded, duplicate)
        self.manifest_path.write_text(duplicate)
        with self.assertRaisesRegex(ArtifactRejected, "duplicate manifest field"):
            verify(self.manifest_path, self.directory)

    def test_manifest_fifo_and_symlink_are_rejected_without_hanging(self):
        self.manifest_path.unlink()
        os.mkfifo(self.manifest_path)
        self.assert_cli_rejects_promptly()
        self.manifest_path.unlink()
        actual = self.root / "actual-manifest.json"
        actual.write_text(json.dumps(self.manifest))
        self.manifest_path.symlink_to(actual)
        self.assert_cli_rejects_promptly()

    def test_model_fifo_is_rejected_without_hanging(self):
        self.model.unlink()
        os.mkfifo(self.model)
        self.assert_cli_rejects_promptly()

    def test_manifest_size_bound(self):
        self.manifest_path.write_bytes(json.dumps(self.manifest).encode("utf-8") + b" " * 16_385)
        with self.assertRaisesRegex(ArtifactRejected, "manifest size"):
            verify(self.manifest_path, self.directory)

    def assert_cli_rejects_promptly(self):
        result = subprocess.run([sys.executable, str(Path(__file__).with_name("verify_open_weight_artifact.py")),
                                 "--manifest", str(self.manifest_path), "--model-directory", str(self.directory)],
                                capture_output=True, text=True, timeout=3)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIs(json.loads(result.stdout)["verified"], False)

    def test_rejects_undeclared_manifest_fields(self):
        self.manifest["download_url"] = "https://example.org/evil"
        self.check_rejected()


if __name__ == "__main__":
    unittest.main()

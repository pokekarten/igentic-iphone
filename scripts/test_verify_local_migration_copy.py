import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

import verify_local_migration_copy as verifier


class MigrationCopyTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.source = self.root / "source"
        self.destination = self.root / "destination"
        self.source.mkdir()
        (self.source / "weights").mkdir()
        (self.source / "weights" / "model.bin").write_bytes(b"abc")
        (self.source / "measurements.json").write_bytes(b"{}")
        (self.source / "empty").mkdir()
        shutil.copytree(self.source, self.destination)

    def reject(self, reason):
        with self.assertRaisesRegex(verifier.Rejected, reason):
            verifier.compare(self.source, self.destination)

    def test_equal_nested_data_without_writes_or_deletion_authority(self):
        before = (self.source / "measurements.json").stat().st_mtime_ns
        result = verifier.compare(self.source, self.destination)
        self.assertEqual(result["files"], 2)
        self.assertEqual(result["bytes"], 5)
        self.assertFalse(result["deletion_authorized"])
        self.assertFalse(result["model_admission"])
        self.assertFalse(result["backup_completeness"])
        self.assertEqual((self.source / "measurements.json").stat().st_mtime_ns, before)

    def test_same_size_corruption(self):
        (self.destination / "weights" / "model.bin").write_bytes(b"xyz")
        self.reject("content_mismatch")

    def test_missing_and_extra_entries(self):
        (self.destination / "measurements.json").unlink()
        self.reject("content_mismatch")
        (self.destination / "measurements.json").write_bytes(b"{}")
        (self.destination / "extra").mkdir()
        self.reject("content_mismatch")

    def test_links_and_fifo_rejected(self):
        path = self.destination / "measurements.json"
        path.unlink()
        path.symlink_to(self.source / "measurements.json")
        self.reject("unsupported_entry")
        path.unlink()
        os.link(self.source / "measurements.json", path)
        self.reject("unsupported_entry")
        path.unlink()
        os.mkfifo(path)
        self.reject("unsupported_entry")

    def test_same_and_nested_roots(self):
        with self.assertRaisesRegex(verifier.Rejected, "overlapping_roots"):
            verifier.compare(self.source, self.source)
        with self.assertRaisesRegex(verifier.Rejected, "overlapping_roots"):
            verifier.compare(self.source, self.source / "weights")

    def test_empty_and_limit(self):
        with patch.object(verifier, "MAX_BYTES", 2):
            self.reject("limit_exceeded")
        with patch.object(verifier, "MAX_ENTRIES", 1):
            self.reject("limit_exceeded")
        shutil.rmtree(self.source)
        shutil.rmtree(self.destination)
        self.source.mkdir()
        self.destination.mkdir()
        self.reject("empty_inventory")

    def test_symlink_root_is_rejected(self):
        alias = self.root / "alias"
        alias.symlink_to(self.destination, target_is_directory=True)
        with self.assertRaises(OSError):
            verifier.compare(self.source, alias)

    def test_cli_mismatch_does_not_disclose_paths_or_hashes(self):
        (self.destination / "measurements.json").write_bytes(b"no")
        result = subprocess.run([sys.executable, str(Path(verifier.__file__)),
                                 str(self.source), str(self.destination)],
                                capture_output=True, text=True, timeout=5)
        self.assertEqual(result.returncode, 2)
        self.assertEqual(json.loads(result.stdout), {"status": "rejected", "reason": "content_mismatch"})
        self.assertEqual(result.stderr, "")


if __name__ == "__main__":
    unittest.main()

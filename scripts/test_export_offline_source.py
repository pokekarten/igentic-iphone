import hashlib
import os
from pathlib import Path
import tempfile
import unittest
import zipfile

from export_offline_source import export, git


class ExportSourceTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        original = Path.cwd()
        self.addCleanup(os.chdir, original)
        os.chdir(self.root)
        git("init", "-q")
        git("config", "user.name", "Synthetic Test")
        git("config", "user.email", "test@example.invalid")
        self.output = self.root / "out"

    def commit(self):
        git("add", "--all")
        git("commit", "-qm", "fixture")
        return git("rev-parse", "HEAD").decode().strip()

    def test_exact_commit_excludes_dirty_and_untracked(self):
        Path("run.sh").write_text("#!/bin/sh\n")
        Path("run.sh").chmod(0o755)
        Path("file").write_text("original")
        first = self.commit()
        Path("file").write_text("newer")
        self.commit()
        Path("file").write_text("dirty")
        Path("untracked").write_text("not exported")
        manifest = export(first, self.output)
        self.assertEqual(manifest["source_commit"], first)
        self.assertEqual(manifest["tracked_files"], 2)
        archive = self.output / "source.zip"
        self.assertEqual(manifest["archive_sha256"], hashlib.sha256(archive.read_bytes()).hexdigest())
        with zipfile.ZipFile(archive) as z:
            prefix = f"igentic-iphone-{first}/"
            self.assertEqual(z.read(prefix + "file"), b"original")
            self.assertEqual(z.getinfo(prefix + "run.sh").external_attr >> 16, 0o100755)
            self.assertNotIn(prefix + "untracked", z.namelist())
        with self.assertRaises(FileExistsError):
            export(first, self.output)
        self.assertTrue(archive.exists())

    def test_export_ignore_fails_closed(self):
        Path(".gitattributes").write_text("file export-ignore\n")
        Path("file").write_text("tracked")
        first = self.commit()
        with self.assertRaisesRegex(ValueError, "omits tracked files"):
            export(first, self.output)
        self.assertFalse(self.output.exists())

    def test_non_commit_ref_and_symlink_rejected(self):
        Path("file").write_text("tracked")
        self.commit()
        with self.assertRaises(ValueError):
            export("HEAD", self.output)
        Path("link").symlink_to("file")
        latest = self.commit()
        with self.assertRaisesRegex(ValueError, "unsupported tracked entry"):
            export(latest, self.output)
        self.assertFalse(self.output.exists())


if __name__ == "__main__":
    unittest.main()

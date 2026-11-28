import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import zipfile

from export_offline_source import export, git
from restore_offline_source import restore, sha256


class RestoreSourceTests(unittest.TestCase):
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
        Path("file").write_text("original")
        Path("dir.ext").write_text("sort before directory")
        Path("dir").mkdir()
        Path("dir/run.sh").write_text("#!/bin/sh\n")
        Path("dir/run.sh").chmod(0o755)
        git("add", "--all")
        git("commit", "-qm", "fixture")
        self.source = git("rev-parse", "HEAD").decode().strip()
        self.export = self.root / "export"
        self.manifest = export(self.source, self.export)
        self.tree = self.manifest["tree"]
        self.output = self.root / "restored"

    def bundle(self, transform=None):
        data = (self.export / "source.zip").read_bytes()
        manifest = dict(self.manifest)
        if transform:
            with zipfile.ZipFile(io.BytesIO(data)) as original:
                buffer = io.BytesIO()
                with zipfile.ZipFile(buffer, "w") as modified:
                    modified.comment = original.comment
                    for info in original.infolist():
                        payload = original.read(info)
                        if not info.is_dir() and info.create_system == 0 and info.external_attr == 0:
                            info.create_system = 3
                            info.external_attr = 0o100644 << 16
                        modified.writestr(info, transform(info, payload))
            data = buffer.getvalue()
            manifest["archive_sha256"] = sha256(data)
        path = self.root / "artifact.zip"
        with zipfile.ZipFile(path, "w") as z:
            z.writestr("source.zip", data)
            z.writestr("source-manifest.json", json.dumps(manifest))
        return path, sha256(path.read_bytes())

    def test_roundtrip(self):
        path, digest = self.bundle()
        self.assertEqual(restore(path, digest, self.source, self.tree, self.output), 3)
        self.assertEqual((self.output / "file").read_text(), "original")
        self.assertEqual((self.output / "dir/run.sh").stat().st_mode & 0o777, 0o755)
        with self.assertRaises(FileExistsError):
            restore(path, digest, self.source, self.tree, self.output)

    def test_wrong_trusted_identity(self):
        path, digest = self.bundle()
        for args in [("a"*64, self.source, self.tree), (digest, "b"*40, self.tree),
                     (digest, self.source, "c"*40)]:
            with self.assertRaises(ValueError):
                restore(path, *args, self.output)
            self.assertFalse(self.output.exists())

    def test_rehashed_modified_blob_is_rejected(self):
        path, digest = self.bundle(lambda info, data: b"changed" if info.filename.endswith("/file") else data)
        with self.assertRaisesRegex(ValueError, "tree mismatch"):
            restore(path, digest, self.source, self.tree, self.output)
        self.assertFalse(self.output.exists())

    def test_traversal_and_executable_mode_tampering(self):
        def traversal(info, data):
            if info.filename.endswith("/file"):
                info.filename = info.filename.replace("/file", "/../escaped")
            return data

        def mode(info, data):
            if info.filename.endswith("/run.sh"):
                info.external_attr = 0o100644 << 16
            return data

        for transform in (traversal, mode):
            path, digest = self.bundle(transform)
            with self.assertRaises(ValueError):
                restore(path, digest, self.source, self.tree, self.output)
            self.assertFalse(self.output.exists())
        self.assertFalse((self.root / "escaped").exists())


    def test_redirected_parent_cannot_write_outside_destination(self):
        outside = self.root / "outside"
        outside.mkdir()
        original_mkdir = Path.mkdir

        def mkdir(path, *args, **kwargs):
            original_mkdir(path, *args, **kwargs)
            if path == self.output and not kwargs.get("exist_ok", False):
                (path / "dir").symlink_to(outside, target_is_directory=True)

        path, digest = self.bundle()
        with patch.object(Path, "mkdir", mkdir), self.assertRaises(ValueError):
            restore(path, digest, self.source, self.tree, self.output)
        self.assertEqual(list(outside.iterdir()), [])
        self.assertFalse(self.output.exists())


if __name__ == "__main__":
    unittest.main()

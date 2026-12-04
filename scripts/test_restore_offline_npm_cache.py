import io
from pathlib import Path
import tarfile
import tempfile
import unittest
from unittest.mock import patch
import zipfile

from restore_offline_npm_cache import digest, restore


class RestoreTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.lock = self.root / "package-lock.json"
        self.lock.write_bytes(b"fixture lock")
        self.cache = self.root / "cache"

    def bundle(self, extra=None, platform="linux-x64", lock=b"fixture lock"):
        stream = io.BytesIO()
        with tarfile.open(fileobj=stream, mode="w:gz") as archive:
            entry = tarfile.TarInfo("_cacache/content-v2/file")
            entry.size = 3
            archive.addfile(entry, io.BytesIO(b"npm"))
            if extra:
                archive.addfile(extra)
        tar = stream.getvalue()
        path = self.root / "bundle.zip"
        with zipfile.ZipFile(path, "w") as archive:
            archive.writestr("npm-cache.tar.gz", tar)
            archive.writestr("npm-cache.tar.gz.sha256", f"{digest(tar)}  npm-cache.tar.gz\n")
            archive.writestr("package-lock.sha256", f"{digest(lock)}  package-lock.json\n")
            archive.writestr("environment.txt", f"source={'a'*40}\nnode=v22.16.0\nnpm=10.9.2\nplatform={platform}\n")
        return path, digest(path.read_bytes())

    def run_restore(self, **kwargs):
        path, checksum = self.bundle(**kwargs)
        return restore(path, checksum, self.lock, self.cache, "linux-x64")

    def test_valid_and_existing_cache(self):
        self.assertIn("platform=linux-x64", self.run_restore())
        self.assertEqual((self.cache / "_cacache/content-v2/file").read_bytes(), b"npm")
        with self.assertRaises(FileExistsError):
            self.run_restore()
        self.assertEqual((self.cache / "_cacache/content-v2/file").read_bytes(), b"npm")

    def test_wrong_digest_platform_or_lock(self):
        path, _ = self.bundle()
        with self.assertRaises(ValueError):
            restore(path, "b"*64, self.lock, self.cache, "linux-x64")
        for kwargs in ({"platform": "darwin-arm64"}, {"lock": b"wrong"}):
            with self.subTest(kwargs=kwargs), self.assertRaises(ValueError):
                self.run_restore(**kwargs)
            self.assertFalse(self.cache.exists())

    def test_traversal_links_and_duplicate_members_fail_closed(self):
        link = tarfile.TarInfo("_cacache/link")
        link.type = tarfile.SYMTYPE
        link.linkname = "/tmp"
        for entry in (tarfile.TarInfo("_cacache/../escape"), tarfile.TarInfo("/absolute"),
                      link, tarfile.TarInfo("_cacache/content-v2/file")):
            with self.subTest(name=entry.name), self.assertRaises(ValueError):
                self.run_restore(extra=entry)
            self.assertFalse(self.cache.exists())
        self.assertFalse((self.root / "escape").exists())


    def test_redirected_parent_cannot_write_outside_destination(self):
        outside = self.root / "outside"
        outside.mkdir()
        original_mkdir = Path.mkdir

        def mkdir(path, *args, **kwargs):
            original_mkdir(path, *args, **kwargs)
            if path == self.cache and not kwargs.get("exist_ok", False):
                (path / "_cacache").symlink_to(outside, target_is_directory=True)

        with patch.object(Path, "mkdir", mkdir), self.assertRaises(ValueError):
            self.run_restore()
        self.assertEqual(list(outside.iterdir()), [])
        self.assertFalse(self.cache.exists())


if __name__ == "__main__":
    unittest.main()

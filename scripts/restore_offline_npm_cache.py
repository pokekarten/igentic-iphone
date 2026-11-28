#!/usr/bin/env python3
"""Restore a reviewed GitHub npm artifact into a new private cache, without networking."""
import argparse
import hashlib
import io
from pathlib import Path, PurePosixPath
import re
import shutil
import subprocess
import tarfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
MAX_BYTES = 128 * 1024 * 1024
FILES = {"environment.txt", "npm-cache.tar.gz", "npm-cache.tar.gz.sha256", "package-lock.sha256"}


def digest(data):
    return hashlib.sha256(data).hexdigest()


def check_sum(record, filename, data):
    if record != f"{digest(data)}  {filename}\n".encode():
        raise ValueError(f"checksum mismatch: {filename}")


def restore(bundle, expected_sha, lockfile, cache, platform):
    if not re.fullmatch(r"[0-9a-f]{64}", expected_sha):
        raise ValueError("a trusted artifact SHA-256 is required")
    with bundle.open("rb") as source:
        raw = source.read(MAX_BYTES + 1)
    if len(raw) > MAX_BYTES or digest(raw) != expected_sha:
        raise ValueError("artifact digest or size mismatch")
    with zipfile.ZipFile(io.BytesIO(raw)) as archive:
        entries = archive.infolist()
        if len(entries) != len(FILES) or {e.filename for e in entries} != FILES:
            raise ValueError("unexpected artifact inventory")
        if sum(e.file_size for e in entries) > MAX_BYTES:
            raise ValueError("artifact uncompressed size limit")
        metadata = archive.read("environment.txt").decode("ascii")
        if not re.fullmatch(r"source=[0-9a-f]{40}\nnode=v[0-9.]+\nnpm=[0-9.]+\nplatform=[a-z0-9_-]+\n", metadata):
            raise ValueError("invalid environment metadata")
        if metadata.splitlines()[-1] != f"platform={platform}":
            raise ValueError("incompatible artifact platform")
        check_sum(archive.read("package-lock.sha256"), "package-lock.json", lockfile.read_bytes())
        payload = archive.read("npm-cache.tar.gz")
        check_sum(archive.read("npm-cache.tar.gz.sha256"), "npm-cache.tar.gz", payload)
    # No pre-existing path, no symlinks, no special files; only npm cache members.
    cache.mkdir(mode=0o700, exist_ok=False)
    try:
        root = cache.resolve(strict=True)
        seen = set()
        total = 0
        with tarfile.open(fileobj=io.BytesIO(payload), mode="r|gz") as archive:
            for entry in archive:
                path = PurePosixPath(entry.name)
                total += entry.size
                if (len(seen) >= 10000 or total > MAX_BYTES or path in seen
                        or not path.parts or path.parts[0] != "_cacache"
                        or ".." in path.parts or "\\" in entry.name
                        or not (entry.isfile() or entry.isdir())):
                    raise ValueError("unsafe or oversized cache member")
                seen.add(path)
                candidate = root.joinpath(*path.parts)
                target = candidate.resolve()
                if target != candidate or target == root or not target.is_relative_to(root):
                    raise ValueError("unsafe resolved archive destination")
                if entry.isdir():
                    target.mkdir(mode=0o700, parents=True, exist_ok=True)
                else:
                    target.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
                    with archive.extractfile(entry) as source, target.open("xb") as output:
                        shutil.copyfileobj(source, output)
        if not (cache / "_cacache/content-v2").is_dir():
            raise ValueError("missing npm content cache")
    except BaseException:
        shutil.rmtree(cache)
        raise
    return metadata


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle", type=Path)
    parser.add_argument("--sha256", required=True, help="Artifact digest from reviewed GitHub run")
    parser.add_argument("--cache", required=True, type=Path, help="New directory; must not exist")
    args = parser.parse_args()
    platform = subprocess.check_output(["node", "-p", 'process.platform + "-" + process.arch'], text=True).strip()
    print(restore(args.bundle, args.sha256, ROOT / "plugins/iphone-connect/package-lock.json", args.cache, platform), end="")
    print("OFFLINE_NPM_CACHE=verified")

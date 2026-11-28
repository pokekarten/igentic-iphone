#!/usr/bin/env python3
"""Strict offline verification of a pinned on-device open-weight artifact.

The verifier never downloads or executes a model. It accepts a manifest plus a
model directory, and exits nonzero unless the file matches the pinned identity.
"""

import argparse
import hashlib
import json
import os
import re
import stat
from pathlib import Path

REQUIRED_FIELDS = {"model_id", "filename", "sha256", "size_bytes", "source_revision", "license_reviewed"}
HASH_RE = re.compile(r"[0-9a-f]{64}\Z")
REV_RE = re.compile(r"[0-9a-f]{40}\Z")
MAX_MANIFEST_BYTES = 16_384


class ArtifactRejected(ValueError):
    """Non-actionable artifact; no inference is authorized."""


def stable_metadata(value):
    return (value.st_dev, value.st_ino, value.st_mode, value.st_size,
            value.st_mtime_ns, value.st_ctime_ns)


def open_regular(path):
    # Never block on a FIFO or follow a replaced symlink. Inspect the opened
    # descriptor, not a path that may have changed between lstat and open.
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC)
    try:
        opened = os.fstat(fd)
        if not stat.S_ISREG(opened.st_mode):
            raise ArtifactRejected("not a regular file")
        return fd, opened
    except BaseException:
        os.close(fd)
        raise


def read_manifest(path):
    fd, opened = open_regular(path)
    with os.fdopen(fd, "rb") as source:
        if not 0 < opened.st_size <= MAX_MANIFEST_BYTES:
            raise ArtifactRejected("invalid manifest size")
        data = source.read(MAX_MANIFEST_BYTES + 1)
        if (len(data) != opened.st_size or
                stable_metadata(os.fstat(source.fileno())) != stable_metadata(opened)):
            raise ArtifactRejected("manifest changed while reading")
    return data.decode("utf-8")


def verify(manifest_path: Path, model_directory: Path) -> dict:
    def reject_duplicate_keys(pairs):
        manifest_object = {}
        for key, value in pairs:
            if key in manifest_object:
                raise ArtifactRejected("duplicate manifest field")
            manifest_object[key] = value
        return manifest_object

    try:
        manifest = json.loads(
            read_manifest(manifest_path),
            object_pairs_hook=reject_duplicate_keys,
        )
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        raise ArtifactRejected("unreadable manifest") from exc
    if not isinstance(manifest, dict) or set(manifest) != REQUIRED_FIELDS:
        raise ArtifactRejected("invalid manifest fields")
    model_id = manifest["model_id"]
    filename = manifest["filename"]
    sha256 = manifest["sha256"]
    size_bytes = manifest["size_bytes"]
    revision = manifest["source_revision"]
    # Source identities follow publisher/model, never file-system paths.
    # In particular refuse empty, dot and nested traversal segments.
    if (not isinstance(model_id, str)
            or len(model_id) > 128
            or len(model_id.split("/")) != 2
            or any(not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,63}", segment)
                   for segment in model_id.split("/"))):
        raise ArtifactRejected("invalid model identity")
    if not isinstance(filename, str) or filename in (".", "..") or Path(filename).name != filename or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,255}", filename):
        raise ArtifactRejected("invalid artifact filename")
    if not isinstance(sha256, str) or not HASH_RE.fullmatch(sha256):
        raise ArtifactRejected("invalid sha256")
    if not isinstance(revision, str) or not REV_RE.fullmatch(revision):
        raise ArtifactRejected("source revision must be a pinned 40-character commit")
    if type(size_bytes) is not int or not 0 < size_bytes <= 20_000_000_000:
        raise ArtifactRejected("invalid artifact size")
    if manifest["license_reviewed"] is not True:
        raise ArtifactRejected("model license review required")
    if model_directory.is_symlink() or not model_directory.is_dir():
        raise ArtifactRejected("invalid model directory")
    file_path = model_directory / filename
    try:
        digest = hashlib.sha256()
        fd, opened = open_regular(file_path)
        with os.fdopen(fd, "rb") as model_file:
            if opened.st_size != size_bytes:
                raise ArtifactRejected("not a regular file of expected size")
            remaining = size_bytes
            while remaining:
                chunk = model_file.read(min(remaining, 1024 * 1024))
                if not chunk:
                    raise ArtifactRejected("artifact truncated while verifying")
                digest.update(chunk)
                remaining -= len(chunk)
            if model_file.read(1) or stable_metadata(os.fstat(model_file.fileno())) != stable_metadata(opened):
                raise ArtifactRejected("artifact changed while verifying")
            # Refuse a pathname replacement while hashing. This is a bounded
            # verification observation, not an immutable runtime lease.
            if stable_metadata(file_path.lstat()) != stable_metadata(opened):
                raise ArtifactRejected("artifact replaced while verifying")
    except OSError as exc:
        raise ArtifactRejected("artifact inaccessible") from exc
    if digest.hexdigest() != sha256:
        raise ArtifactRejected("artifact SHA-256 mismatch")
    return {"model_id": model_id, "sha256": sha256, "size_bytes": size_bytes, "verified": True}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", required=True, type=Path)
    parser.add_argument("--model-directory", required=True, type=Path)
    args = parser.parse_args()
    try:
        result = verify(args.manifest, args.model_directory)
    except ArtifactRejected as exc:
        print(json.dumps({"verified": False, "reason": str(exc)}))
        return 1
    print(json.dumps(result, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

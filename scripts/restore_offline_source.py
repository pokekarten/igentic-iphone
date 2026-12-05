#!/usr/bin/env python3
"""Verify a reviewed GitHub source artifact and extract its exact tracked tree."""
import argparse
import hashlib
import io
import json
from pathlib import Path
import re
import shutil
import zipfile

MAX_BYTES = 64 * 1024 * 1024
MAX_ENTRIES = 10000


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def git_object(kind, data):
    return hashlib.sha1(f"{kind} {len(data)}\0".encode() + data).digest()


def tree_hash(files):
    root = {}
    for path, (mode, data) in files.items():
        parts = path.split("/")
        node = root
        for part in parts[:-1]:
            node = node.setdefault(part, {})
            if not isinstance(node, dict):
                raise ValueError("file/directory collision")
        if parts[-1] in node:
            raise ValueError("file/directory collision")
        node[parts[-1]] = (mode, git_object("blob", data))

    def encode(node):
        entries = []
        for name, value in node.items():
            raw = name.encode("utf-8")
            directory = isinstance(value, dict)
            mode, oid = (0o40000, encode(value)) if directory else value
            entries.append((raw + (b"/" if directory else b""),
                            f"{mode:o} ".encode() + raw + b"\0" + oid))
        return git_object("tree", b"".join(v for _, v in sorted(entries)))

    return encode(root).hex()


def read_artifact(artifact, expected_sha, source, tree):
    for value, length in ((expected_sha, 64), (source, 40), (tree, 40)):
        if not re.fullmatch(rf"[0-9a-f]{{{length}}}", value):
            raise ValueError("trusted digest and exact Git identities required")
    with artifact.open("rb") as stream:
        raw = stream.read(MAX_BYTES + 1)
    if len(raw) > MAX_BYTES or sha256(raw) != expected_sha:
        raise ValueError("artifact digest or size mismatch")
    with zipfile.ZipFile(io.BytesIO(raw)) as outer:
        entries = outer.infolist()
        if (len(entries) != 2 or {e.filename for e in entries} != {"source.zip", "source-manifest.json"}
                or sum(e.file_size for e in entries) > MAX_BYTES):
            raise ValueError("unexpected artifact inventory or size")
        manifest = json.loads(outer.read("source-manifest.json"))
        archive = outer.read("source.zip")
    if (not isinstance(manifest, dict) or set(manifest) != {"source_commit", "tree", "tracked_files", "archive_sha256"}
            or manifest["source_commit"] != source or manifest["tree"] != tree
            or manifest["archive_sha256"] != sha256(archive)
            or type(manifest["tracked_files"]) is not int):
        raise ValueError("source manifest mismatch")
    prefix = f"igentic-iphone-{source}/"
    files = {}
    seen = set()
    with zipfile.ZipFile(io.BytesIO(archive)) as inner:
        entries = inner.infolist()
        if (inner.comment != source.encode("ascii") or len(entries) > MAX_ENTRIES
                or sum(e.file_size for e in entries) > MAX_BYTES):
            raise ValueError("invalid source archive identity or size")
        for entry in entries:
            name = entry.filename
            if name in seen or name != entry.orig_filename or not name.startswith(prefix):
                raise ValueError("unexpected archive path")
            seen.add(name)
            path = name[len(prefix):]
            if entry.is_dir():
                path = path[:-1] if path else path
            if path and (len(path.split("/")) > 32 or "\\" in path or any(
                    part in ("", ".", "..") or part.casefold() == ".git" for part in path.split("/"))):
                raise ValueError("unsafe source path")
            if entry.is_dir():
                continue
            mode = entry.external_attr >> 16
            if entry.create_system == 0 and entry.external_attr == 0:
                mode = 0o100644
            if not path or mode not in (0o100644, 0o100755):
                raise ValueError("unsupported source file mode")
            files[path] = (mode, inner.read(entry))
    if len(files) != manifest["tracked_files"] or tree_hash(files) != tree:
        raise ValueError("source Git tree mismatch")
    return files


def restore(artifact, expected_sha, source, tree, output):
    files = read_artifact(artifact, expected_sha, source, tree)
    output.mkdir(mode=0o700, exist_ok=False)
    try:
        root = output.resolve(strict=True)
        for path, (mode, data) in files.items():
            candidate = root.joinpath(*path.split("/"))
            target = candidate.resolve()
            if target != candidate or target == root or not target.is_relative_to(root):
                raise ValueError("unsafe resolved archive destination")
            target.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
            with target.open("xb") as stream:
                stream.write(data)
            target.chmod(mode & 0o777)
    except BaseException:
        shutil.rmtree(output)
        raise
    return len(files)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("artifact", type=Path)
    parser.add_argument("--sha256", required=True)
    parser.add_argument("--source", required=True)
    parser.add_argument("--tree", required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    print(json.dumps({"source_commit": args.source, "tree": args.tree, "tracked_files":
                      restore(args.artifact, args.sha256, args.source, args.tree, args.output)}, sort_keys=True))

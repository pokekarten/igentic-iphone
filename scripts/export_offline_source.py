#!/usr/bin/env python3
"""Export only the tracked tree of an exact public Git commit for offline tests."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import zipfile


def git(*args):
    return subprocess.check_output(["git", *args])


def export(source, output):
    if not re.fullmatch(r"[0-9a-f]{40}", source):
        raise ValueError("exact commit SHA required")
    if git("rev-parse", source + "^{commit}").decode().strip() != source:
        raise ValueError("source identity mismatch")
    tree = git("rev-parse", source + "^{tree}").decode().strip()
    tracked = {}
    for record in git("ls-tree", "-r", "-z", source).split(b"\0"):
        if not record:
            continue
        metadata, raw_path = record.split(b"\t", 1)
        mode, kind, oid = metadata.decode("ascii").split()
        path = raw_path.decode("utf-8")
        if kind != "blob" or mode not in ("100644", "100755") or any(
                part in ("", ".", "..", ".git") for part in path.split("/")) or "\\" in path:
            raise ValueError("unsupported tracked entry")
        tracked[path] = (int(mode, 8), oid)
    prefix = f"igentic-iphone-{source}/"
    output.mkdir(mode=0o700, exist_ok=False)
    archive = output / "source.zip"
    try:
        with archive.open("xb") as stream:
            subprocess.run(["git", "archive", "--format=zip", "--prefix=" + prefix, source],
                           stdout=stream, check=True)
        with zipfile.ZipFile(archive) as zipped:
            if zipped.comment != source.encode("ascii") or zipped.testzip() is not None:
                raise ValueError("invalid source ZIP")
            seen = set()
            for entry in zipped.infolist():
                if not entry.filename.startswith(prefix):
                    raise ValueError("unexpected archive root")
                if entry.is_dir():
                    continue
                path = entry.filename[len(prefix):]
                if path in seen or path not in tracked:
                    raise ValueError("unexpected archive member")
                mode, oid = tracked[path]
                data = zipped.read(entry)
                actual = hashlib.sha1(f"blob {len(data)}\0".encode() + data).hexdigest()
                # git archive uses DOS attributes for ordinary 0644 files
                # and Unix attributes for executable files.
                zip_mode = entry.external_attr >> 16
                if entry.create_system == 0 and entry.external_attr == 0:
                    zip_mode = 0o100644
                if zip_mode != mode or actual != oid:
                    raise ValueError("archive differs from tracked blob or mode")
                seen.add(path)
            if seen != set(tracked):
                raise ValueError("archive omits tracked files")
        manifest = {"source_commit": source, "tree": tree, "tracked_files": len(tracked),
                    "archive_sha256": hashlib.sha256(archive.read_bytes()).hexdigest()}
        (output / "source-manifest.json").write_text(json.dumps(manifest, sort_keys=True) + "\n")
    except BaseException:
        archive.unlink(missing_ok=True)
        (output / "source-manifest.json").unlink(missing_ok=True)
        output.rmdir()
        raise
    return manifest


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    print(json.dumps(export(args.source, args.output), sort_keys=True))

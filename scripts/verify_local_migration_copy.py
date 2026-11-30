#!/usr/bin/env python3
"""Compare two explicitly selected local migration directories, without writes.

Private, quiescent, owner-controlled roots only; not a model admission check,
backup completeness proof, device attestation, or permission to delete an app.
"""
import argparse
import hashlib
import json
import os
import stat
from pathlib import Path

MAX_ENTRIES = 10000
MAX_BYTES = 64 * 1024**3
MAX_DEPTH = 32
DIR_FLAGS = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC
FILE_FLAGS = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC


class Rejected(Exception):
    pass


def metadata(st):
    return (st.st_dev, st.st_ino, st.st_mode, st.st_nlink, st.st_size,
            st.st_mtime_ns, st.st_ctime_ns)


def fingerprint(fd, before):
    digest = hashlib.sha256()
    count = 0
    while True:
        data = os.read(fd, 1024 * 1024)
        if not data:
            break
        count += len(data)
        if count > before.st_size:
            raise Rejected("changed_during_read")
        digest.update(data)
    if count != before.st_size or metadata(os.fstat(fd)) != metadata(before):
        raise Rejected("changed_during_read")
    return count, digest.hexdigest()


def inventory(root_fd):
    entries = {}
    total = 0
    files = 0

    def visit(fd, prefix):
        nonlocal total, files
        if len(prefix) > MAX_DEPTH:
            raise Rejected("limit_exceeded")
        before = os.fstat(fd)
        with os.scandir(fd) as children:
            for entry in children:
                if len(entries) >= MAX_ENTRIES:
                    raise Rejected("limit_exceeded")
                path = prefix + (entry.name,)
                observed = entry.stat(follow_symlinks=False)
                if stat.S_ISDIR(observed.st_mode):
                    child = os.open(entry.name, DIR_FLAGS, dir_fd=fd)
                    try:
                        if metadata(os.fstat(child)) != metadata(observed):
                            raise Rejected("changed_during_read")
                        entries[path] = ("directory",)
                        visit(child, path)
                    finally:
                        os.close(child)
                elif stat.S_ISREG(observed.st_mode) and observed.st_nlink == 1:
                    child = os.open(entry.name, FILE_FLAGS, dir_fd=fd)
                    try:
                        opened = os.fstat(child)
                        if metadata(opened) != metadata(observed):
                            raise Rejected("changed_during_read")
                        if opened.st_size < 0 or total + opened.st_size > MAX_BYTES:
                            raise Rejected("limit_exceeded")
                        size, digest = fingerprint(child, opened)
                        total += size
                        files += 1
                        entries[path] = ("file", size, digest)
                    finally:
                        os.close(child)
                else:
                    raise Rejected("unsupported_entry")
        if metadata(os.fstat(fd)) != metadata(before):
            raise Rejected("changed_during_read")

    visit(root_fd, ())
    return entries, files, total


def compare(source, destination):
    # Reject the same or nested roots. Trusted ancestors are a precondition;
    # final roots and all descendants are opened without following symlinks.
    src = Path(source).resolve(strict=True)
    dst = Path(destination).resolve(strict=True)
    if src == dst or src in dst.parents or dst in src.parents:
        raise Rejected("overlapping_roots")
    left = os.open(source, DIR_FLAGS)
    try:
        right = os.open(destination, DIR_FLAGS)
        try:
            ls, rs = os.fstat(left), os.fstat(right)
            if (ls.st_dev, ls.st_ino) == (rs.st_dev, rs.st_ino):
                raise Rejected("overlapping_roots")
            a, files, size = inventory(left)
            b, other_files, _ = inventory(right)
            if not files or not other_files:
                raise Rejected("empty_inventory")
            if a != b:
                raise Rejected("content_mismatch")
            if metadata(os.fstat(left)) != metadata(ls) or metadata(os.fstat(right)) != metadata(rs):
                raise Rejected("changed_during_read")
            return {"status": "verified_equal", "files": files, "bytes": size,
                    "backup_completeness": False, "model_admission": False,
                    "deletion_authorized": False}
        finally:
            os.close(right)
    finally:
        os.close(left)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    try:
        result = compare(args.source, args.destination)
    except Rejected as exc:
        print(json.dumps({"status": "rejected", "reason": str(exc)}))
        return 2
    except (OSError, RuntimeError, ValueError):
        print(json.dumps({"status": "rejected", "reason": "unreadable_directory"}))
        return 2
    print(json.dumps(result, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

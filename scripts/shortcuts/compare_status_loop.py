#!/usr/bin/env python3
"""Compare a private readable Shortcut plist with the generated five-action candidate.

No import, signing, device access, export, execution or library modification.
A match is a strict parsed-definition comparison, not Apple signature or runtime proof.
"""
import argparse
import json
from pathlib import Path
import plistlib
import uuid

from setup_manager import read_artifact
from status_loop_factory import NAME


class UniqueDict(dict):
    def __setitem__(self, key, value):
        if key in self:
            raise ValueError("duplicate key")
        super().__setitem__(key, value)


def load(path):
    return plistlib.loads(read_artifact(path), dict_type=UniqueDict)


def action_ids(value):
    if not isinstance(value, dict) or value.get("WFWorkflowName") != NAME:
        raise ValueError("wrong workflow")
    actions = value.get("WFWorkflowActions")
    if not isinstance(actions, list) or len(actions) != 5:
        raise ValueError("wrong action count")
    ids = []
    for action in actions:
        ident = action["WFWorkflowActionParameters"]["UUID"]
        if not isinstance(ident, str) or str(uuid.UUID(ident)).lower() != ident.lower():
            raise ValueError("invalid action UUID")
        ids.append(ident.lower())
    if len(set(ids)) != 5:
        raise ValueError("duplicate action UUID")
    return ids


def same(expected, observed, expected_ids, observed_ids, key=None):
    # Match the entire parsed candidate, allowing only equivalent action UUID
    # renaming. Compare types explicitly: a plist integer 0 is not false.
    # Recursion follows the bounded expected shape, not an arbitrary export.
    if isinstance(expected, dict):
        return (isinstance(observed, dict) and expected.keys() == observed.keys()
                and all(same(v, observed[k], expected_ids, observed_ids, k)
                        for k, v in expected.items()))
    if isinstance(expected, list):
        return (isinstance(observed, list) and len(expected) == len(observed)
                and all(same(a, b, expected_ids, observed_ids) for a, b in zip(expected, observed)))
    if type(expected) is not type(observed):
        return False
    if key in {"UUID", "OutputUUID"} and isinstance(expected, str):
        return (expected.lower() in expected_ids and
                observed.lower() == observed_ids[expected_ids.index(expected.lower())])
    return expected == observed


def compare(expected, observed):
    try:
        a, b = action_ids(expected), action_ids(observed)
        return same(expected, observed, a, b)
    except (ValueError, KeyError, TypeError, AttributeError):
        return False


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--candidate", required=True, type=Path,
                        help="Fresh unsigned five-action factory candidate")
    parser.add_argument("--observed", required=True, type=Path,
                        help="Owner-authorized local readable plist, not an opaque signed wrapper")
    args = parser.parse_args()
    report = {"parsedDefinitionMatches": False, "physicalVerified": False,
              "signatureVerified": False, "libraryModified": False,
              "executionAttempted": False, "status": "unreadable"}
    try:
        expected, observed = load(args.candidate), load(args.observed)
        report["parsedDefinitionMatches"] = compare(expected, observed)
        report["status"] = "match" if report["parsedDefinitionMatches"] else "differentOrUnsupported"
    except Exception:
        # Never print the local path, payload, signer, or parser error.
        pass
    print(json.dumps(report))
    return 0 if report["parsedDefinitionMatches"] else 2


if __name__ == "__main__":
    raise SystemExit(main())

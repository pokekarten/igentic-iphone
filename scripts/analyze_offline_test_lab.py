#!/usr/bin/env python3
"""Read and compare iGentic Offline Test Lab schema-1 exports, locally."""
import argparse
import datetime as dt
import json
from pathlib import Path
import re
import sys
import uuid

CASES = (
    "navigation", "ambiguousNavigation", "resourceStop", "journalFixture",
    "rejectedProposal", "deviceDiagnostic",
)
MAX_BYTES = 65536


class InvalidReport(ValueError):
    pass


def require(condition):
    if not condition:
        raise InvalidReport("invalid schema-1 report")


def unique_object(pairs):
    obj = {}
    for key, value in pairs:
        require(key not in obj)
        obj[key] = value
    return obj


def valid_version(value):
    return isinstance(value, str) and (value == "unknown" or
        re.fullmatch(r"[0-9.]{1,32}", value) is not None)


def validate(report):
    require(isinstance(report, dict) and set(report) == {
        "schema", "run", "date", "environment", "osVersion", "appBuild", "measurements"})
    require(type(report["schema"]) is int and report["schema"] == 1)
    run = report["run"]
    require(isinstance(run, str) and re.fullmatch(
        r"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}", run) is not None)
    require(str(uuid.UUID(run)) == run.lower())
    date = report["date"]
    require(isinstance(date, str) and re.fullmatch(
        r"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z", date) is not None)
    try:
        dt.datetime.fromisoformat(date.replace("Z", "+00:00"))
    except ValueError:
        raise InvalidReport("invalid schema-1 date") from None
    require(report["environment"] in ("host", "simulator", "ios"))
    require(valid_version(report["osVersion"]) and valid_version(report["appBuild"]))
    rows = report["measurements"]
    require(isinstance(rows, list) and len(rows) == len(CASES))
    for case, row in zip(CASES, rows):
        require(isinstance(row, dict) and set(row) == {"test", "outcome", "microseconds"})
        require(row["test"] == case and row["outcome"] in ("passed", "failed", "unavailable"))
        require(type(row["microseconds"]) is int and 0 <= row["microseconds"] <= 3_600_000_000)
    require(report["environment"] != "host" or rows[-1]["outcome"] == "unavailable")
    return report


def load(path):
    with Path(path).open("rb") as handle:
        data = handle.read(MAX_BYTES + 1)
    require(len(data) <= MAX_BYTES)
    reports = json.loads(data.decode("utf-8"), object_pairs_hook=unique_object)
    require(isinstance(reports, list) and 1 <= len(reports) <= 10)
    for report in reports:
        validate(report)
    require(len({report["run"].lower() for report in reports}) == len(reports))
    return reports


def summarize(report):
    validate(report)
    return {"environment": report["environment"], "osVersion": report["osVersion"],
            "appBuild": report["appBuild"], "run": report["run"],
            "counts": {status: sum(row["outcome"] == status for row in report["measurements"])
                       for status in ("passed", "failed", "unavailable")},
            "measurements": report["measurements"]}


def compare(baseline, candidate):
    validate(baseline)
    validate(candidate)
    require(baseline["run"].lower() != candidate["run"].lower())
    if any(baseline[key] != candidate[key] for key in ("environment", "osVersion")):
        raise InvalidReport("different environment or OS; comparison refused")
    rows = []
    for before, after in zip(baseline["measurements"], candidate["measurements"]):
        old, new = before["outcome"], after["outcome"]
        row = {"test": before["test"], "before": old, "after": new,
               "change": "unchanged" if old == new else (
                   "regression" if old == "passed" else "improved" if new == "passed" else "changed")}
        if old == new == "passed":
            row["durationDeltaMicroseconds"] = after["microseconds"] - before["microseconds"]
        rows.append(row)
    return {"baseline": summarize(baseline), "candidate": summarize(candidate),
            "changes": rows, "regressions": sum(row["change"] == "regression" for row in rows),
            "limitations": "Self-reported metadata; no source SHA, device identity, radio state or comparable workload proof. Single-run durations are descriptive only."}


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", help="exported JSON array; first entry is newest")
    parser.add_argument("--baseline", help="separate baseline export; first entry used")
    args = parser.parse_args(argv)
    try:
        candidate = load(args.report)[0]
        if args.baseline:
            result = compare(load(args.baseline)[0], candidate)
        else:
            result = summarize(candidate)
        print(json.dumps(result, indent=2, sort_keys=True))
        return 1 if result.get("regressions", 0) else 0
    except (OSError, ValueError, UnicodeError, RecursionError):
        # Never echo arbitrary report content or personal paths on rejection.
        print("Report rejected or unreadable; check schema, size and comparison environment.", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())

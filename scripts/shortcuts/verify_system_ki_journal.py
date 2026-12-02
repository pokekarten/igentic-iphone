#!/usr/bin/env python3
"""Independent host readback for the isolated simulator's fixed reply fixture.

This never establishes ChatGPT origin and is not the physical acceptance tool.
"""
import argparse
import re
import time
import uuid

from verify_ki_loop import APPLE_EPOCH, MAX_AGE, finite_number, journal

TASK = "Synthetischer Systemtest der KI-Rückgabe."
ANSWER = "IGENTIC-SYSTEM-REPLY"
MARKER = re.compile(r"IGENTIC_SYSTEM_KI_TASK_ID=([0-9a-f-]{36})(?![0-9a-f-])")


def verify(state, log, start, end):
    start, end = map(finite_number, (start, end))
    ids = set(MARKER.findall(log))
    if len(ids) != 1:
        raise ValueError("missing or ambiguous system ticket evidence")
    task_id = ids.pop()
    if str(uuid.UUID(task_id)) != task_id or str(uuid.UUID(state["id"])) != task_id:
        raise ValueError("journal correlation mismatch")
    if state["task"] != TASK or state.get("answer") != ANSWER:
        raise ValueError("unexpected task or answer")
    created = finite_number(state["createdAt"])
    answered = finite_number(state.get("answeredAt"))
    if not start <= created + APPLE_EPOCH <= answered + APPLE_EPOCH <= end:
        raise ValueError("journal outside test window")
    if not 0 <= answered - created <= MAX_AGE:
        raise ValueError("expired answer")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--journal", required=True)
    parser.add_argument("--log", required=True)
    parser.add_argument("--start", required=True, type=float)
    args = parser.parse_args()
    try:
        # Only the disposable simulator's test log; no user library access.
        with open(args.log, encoding="utf-8") as handle:
            log = handle.read(16 * 1024 * 1024 + 1)
        if len(log) > 16 * 1024 * 1024:
            raise ValueError("test log too large")
        verify(journal(args.journal), log, args.start, time.time())
    except (OSError, ValueError, TypeError, KeyError, AttributeError, OverflowError, RecursionError):
        print("syntheticSystemJournal=FAIL providerOrigin=NOT_TESTED")
        return 1
    print("syntheticSystemJournal=PASS providerOrigin=NOT_TESTED")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

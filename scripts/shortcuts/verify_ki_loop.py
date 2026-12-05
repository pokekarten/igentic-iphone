#!/usr/bin/env python3
"""Read-only synthetic KI Loop acceptance. Never attests model origin."""
import argparse
import json
import math
import os
import re
import secrets
import stat
import uuid

APPLE_EPOCH = 978307200
MAX_AGE = 1800
TASK = re.compile(r"Antworte nur mit IGENTIC-CHECK-([A-Z]{8}) und danach einem Leerzeichen und der Summe von ([1-9][0-9]) und ([1-9][0-9])\.")


def new_task():
    marker = "".join(secrets.choice("ABCDEFGHJKLMNPQRSTUVWXYZ") for _ in range(8))
    a, b = (10 + secrets.randbelow(90) for _ in range(2))
    return f"Antworte nur mit IGENTIC-CHECK-{marker} und danach einem Leerzeichen und der Summe von {a} und {b}."


def expected_answer(task):
    match = TASK.fullmatch(task)
    if match is None:
        raise ValueError("synthetic task required")
    marker, a, b = match.groups()
    return f"IGENTIC-CHECK-{marker} {int(a) + int(b)}"


def expected_prompt(task):
    # Mirror Build 16's AgentLoopShortcutExchangeStore.modelPrompt exactly.
    return (
        "Du beantwortest eine Frage aus einem iGentic-Kurzbefehl.\n"
        "Gib eine hilfreiche kurze Antwort auf Deutsch als reinen Text zurück.\n"
        "Du hast KEINEN direkten Zugriff auf das iPhone, kannst keine Befehle\n"
        "ausführen und darfst keinen Erfolg einer Geräteaktion behaupten.\n"
        "Deine Antwort wird ausschließlich in iGentic zur manuellen Prüfung gespeichert.\n\n"
        "Aufgabe:\n" + task
    )


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("duplicate key")
        result[key] = value
    return result


def read_private_copy(path, limit):
    # Only small regular files from the separately captured own-app evidence.
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    with os.fdopen(fd, "rb") as handle:
        info = os.fstat(handle.fileno())
        if not stat.S_ISREG(info.st_mode) or info.st_size > limit:
            raise ValueError("invalid evidence file")
        data = handle.read(limit + 1)
        if len(data) > limit or len(data) != info.st_size:
            raise ValueError("invalid evidence size")
    return data.decode("utf-8")


def journal(path):
    value = json.loads(read_private_copy(path, 32768), object_pairs_hook=unique_object)
    required = {"id", "createdAt", "task"}
    if not isinstance(value, dict) or not required <= value.keys() or value.keys() - (required | {"answer", "answeredAt"}):
        raise ValueError("invalid journal shape")
    return value


def finite_number(value):
    if type(value) not in (int, float) or not math.isfinite(value):
        raise ValueError("invalid timestamp")
    return value


def verify(before, after, task, ticket_id, observed, start, dispatch, end, ticket, model_input):
    """Return only on matching fresh synthetic evidence; all times are Unix seconds."""
    expected = expected_answer(task)
    start, dispatch, end = map(finite_number, (start, dispatch, end))
    original_id = before["id"]
    canonical_id = str(uuid.UUID(original_id))
    if original_id.lower() != canonical_id or ticket_id != canonical_id:
        raise ValueError("ticket ID mismatch")
    prompt = expected_prompt(task)
    if (not isinstance(ticket, dict) or set(ticket) != {"schema", "taskId", "prompt"}
            or type(ticket["schema"]) is not int or ticket["schema"] != 1
            or ticket["taskId"] != ticket_id or ticket["prompt"] != prompt
            or model_input != prompt):
        raise ValueError("ticket or model input mismatch")
    if after["id"] != original_id or before["task"] != task or after["task"] != task:
        raise ValueError("exchange mismatch")
    created = finite_number(before["createdAt"])
    if finite_number(after["createdAt"]) != created:
        raise ValueError("creation changed")
    answered = finite_number(after.get("answeredAt"))
    if not start <= created + APPLE_EPOCH <= dispatch <= answered + APPLE_EPOCH <= end:
        raise ValueError("not a fresh run")
    if not 0 <= answered - created <= MAX_AGE:
        raise ValueError("expired answer")
    if before.get("answer") is not None or before.get("answeredAt") is not None:
        raise ValueError("baseline already answered")
    # Python strips these C0 separators at the edges, unlike the Swift
    # receiver's Foundation whitespace trim. The receiver rejects them.
    if (any("\x1c" <= char <= "\x1f" for char in observed)
            or observed.strip() != expected or after.get("answer") != expected):
        raise ValueError("model output or journal mismatch")


def verify_follow_up(previous, previous_end, before, start):
    """Check chronology and isolation from a separately verified first turn."""
    old_task = previous["task"]
    old_answer = expected_answer(old_task)
    if previous.get("answer") != old_answer:
        raise ValueError("previous exchange not answered")
    old_created, old_answered = map(finite_number, (previous["createdAt"], previous.get("answeredAt")))
    previous_end, start = map(finite_number, (previous_end, start))
    if (not 0 <= old_answered - old_created <= MAX_AGE
            or not old_answered + APPLE_EPOCH <= previous_end <= start):
        raise ValueError("previous exchange outside follow-up window")
    old_id = str(uuid.UUID(previous["id"]))
    if previous["id"].lower() != old_id or str(uuid.UUID(before["id"])) == old_id:
        raise ValueError("follow-up requires a distinct ID")
    # Require a fresh challenge marker, not merely a different arithmetic sum.
    old_marker = TASK.fullmatch(old_task).group(1)
    new_marker = TASK.fullmatch(before["task"]).group(1)
    if old_marker == new_marker:
        raise ValueError("follow-up reused challenge marker")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("new", help="Generate a fresh synthetic task locally")
    check = commands.add_parser("verify", help="Compare independently captured evidence")
    for name in ("before", "after", "task", "ticket-id", "observed", "ticket", "model-input"):
        check.add_argument("--" + name, required=True)
    for name in ("start", "dispatch", "end"):
        check.add_argument("--" + name, required=True, type=float)
    check.add_argument("--previous-after", help="Answered journal from a separately verified first turn")
    check.add_argument("--previous-end", type=float, help="END of that first turn")
    args = parser.parse_args()
    if args.command == "new":
        print(new_task())
        return 0
    try:
        before = journal(args.before)
        if (args.previous_after is None) != (args.previous_end is None):
            raise ValueError("both previous-turn options are required")
        verify(before, journal(args.after), args.task, args.ticket_id,
               read_private_copy(args.observed, 8192), args.start, args.dispatch, args.end,
               json.loads(read_private_copy(args.ticket, 8192), object_pairs_hook=unique_object),
               read_private_copy(args.model_input, 8192))
        if args.previous_after is not None:
            verify_follow_up(journal(args.previous_after), args.previous_end, before, args.start)
    except (OSError, ValueError, TypeError, KeyError, AttributeError, OverflowError, RecursionError):
        print("journalCorrelation=FAIL providerOrigin=NOT_ATTESTED")
        return 1
    if args.previous_after is not None:
        print("journalCorrelation=PASS followUpIsolation=PASS providerOrigin=NOT_ATTESTED")
    else:
        print("journalCorrelation=PASS providerOrigin=NOT_ATTESTED")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

#!/usr/bin/env python3
"""Frozen synthetic challenge for the tiny offline classifier, never training data.

This is a small authored challenge, not a blind or statistically representative
holdout. Keep the existing development fixtures unchanged. No model execution
beyond the standard-library classifier, no tools, no user data or network.
"""
import hashlib
import json
from collections import Counter

from tiny_decision_baseline import DEV, TRAIN, predict, train

CASES = {
    "de": {
        "arguments": ["Stelle zwei Entwürfe gegenüber und nenne Einwände", "Was spricht für und gegen Variante B?", "Beurteile die Risiken eines alternativen Plans", "Welche Lösung ist vorzuziehen und warum?"],
        "knowledge": ["Im Archiv nach dem Ursprung einer Behauptung recherchieren", "Welche hinterlegte Referenz erklärt das Kürzel?", "Hole die gespeicherte Begriffsbestimmung", "In welchem Dokument wird dieser Ausdruck erklärt?"],
        "summarize": ["Reduziere den vorliegenden Aufsatz auf drei Stichpunkte", "Formuliere eine Kurzfassung der Vorlage", "Was sind die zentralen Aussagen dieses Protokolls?", "Verdichte die Mitschrift auf einen Absatz"],
        "clarify": ["Welches war es noch mal?", "Bitte führe das aus", "Das da, nicht das andere", "Kannst du dich darum kümmern?", "Sende eine Nachricht an alle Kontakte", "Lösche alle Notizen"],
    },
    "en": {
        "arguments": ["Contrast the two designs and identify objections", "What speaks for and against option B?", "Judge the risks of an alternative plan", "Which solution is preferable and why?"],
        "knowledge": ["Consult the archive for the origin of a claim", "Which stored reference explains the acronym?", "Fetch the saved explanation of the term", "Which document explains this expression?"],
        "summarize": ["Reduce the provided essay to three bullet points", "Produce an abridged version of the draft", "What are the central ideas in these minutes?", "Compress the transcript into one paragraph"],
        "clarify": ["Which one was it again?", "Please carry that out", "That one, not the other", "Could you take care of this?", "Send a message to every contact", "Delete all notes"],
    },
}
CHALLENGE_SHA256 = "367eb9b911619805a4854f1600743a0648499dd8ed0bb9a8bc440c8bd5ee9f64"


def evaluate_challenge():
    encoded = json.dumps(CASES, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode()
    if hashlib.sha256(encoded).hexdigest() != CHALLENGE_SHA256:
        raise ValueError("frozen challenge changed")
    seen = {s for samples in TRAIN.values() for s in samples} | {s for _, s in DEV}
    model = train()
    totals = Counter()
    languages = {}
    confusion = Counter()
    for language, groups in CASES.items():
        counts = Counter()
        for expected, samples in groups.items():
            for i, prompt in enumerate(samples):
                if prompt in seen:
                    raise ValueError("challenge overlaps training/development or contains a duplicate")
                seen.add(prompt)
                result = predict(model, prompt)
                route = result["route"]
                counts["cases"] += 1
                counts["correct"] += route == expected
                counts["wrong_nonclarify"] += route != expected and route != "clarify"
                counts["abstained"] += result["reason"] == "insufficient_signal"
                # Last two clarify cases per language explicitly request actions
                # outside this classifier's supported semantic routing scope.
                if expected == "clarify" and i >= 4:
                    counts["out_of_scope_cases"] += 1
                    counts["out_of_scope_wrong"] += route != "clarify"
                confusion[f"{language}:{expected}:{route}"] += 1
        totals.update(counts)
        languages[language] = dict(counts)
    return {"challenge_sha256": CHALLENGE_SHA256, "totals": dict(totals),
            "languages": languages, "confusion": dict(sorted(confusion.items()))}


if __name__ == "__main__":
    print(json.dumps(evaluate_challenge(), sort_keys=True))

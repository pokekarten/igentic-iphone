#!/usr/bin/env python3
"""Experimental expanded corpus, unchanged V0 classifier, no tool authority."""
from collections import Counter
import hashlib
import json

from tiny_decision_baseline import DEV, ROUTES, TRAIN, features, predict, train as train_v0
from tiny_decision_challenge import CASES, CHALLENGE_SHA256

# Domain-specific synthetic training examples, not copies of challenge prompts.
# Retain V0 for reproducible comparisons. No private data or model APIs.
ADDITIONAL = {
    "arguments": [
        "Begründe ob für ein Museum Holz oder Stahl geeigneter ist",
        "Untersuche die Zielkonflikte zwischen Kosten und Haltbarkeit",
        "Diskutiere die wirtschaftlichen Folgen zweier Lieferpläne",
        "Lege dar weshalb eine konservative Prognose sinnvoll sein könnte",
        "Prüfe den Nutzen einer zusätzlichen Qualitätskontrolle kritisch",
        "Ordne diese zwei Maßnahmen anhand ihrer Konsequenzen ein",
        "Erkläre die Vorbehalte gegen die neue Fertigungsmethode",
        "Erörtere ob ein kürzerer Vertrag mehr Flexibilität bringt",
        "Discuss the tradeoffs between shipping speed and packaging cost",
        "Make a case for using reusable components in this design",
        "Critique the assumptions underlying the budget forecast",
        "Explain why a narrower experiment could reduce uncertainty",
        "Assess the consequences of two competing delivery schedules",
        "Defend or challenge the proposed maintenance interval",
        "Evaluate the tradeoffs of a smaller battery",
        "Examine the objections to opening the exhibition earlier",
    ],
    "knowledge": [
        "Recherchiere die Materialnummer in unserem Bauteilkatalog",
        "Schlage den Grenzwert in der gespeicherten Prüfnorm nach",
        "Finde den Eintrag zur Wartung im Handbuch des Geräts",
        "Welche lokale Quelle belegt die historische Jahreszahl",
        "Lies den Abschnitt zur Rückgabe aus der Ablage nach",
        "Durchsuche das Inventar nach der Artikelnummer AX42",
        "Zeige mir den Fundort der Maße im Geräteverzeichnis",
        "Ermittle die Herkunft des Diagramms anhand der Quellenliste",
        "Locate the serial prefix in the resident component catalog",
        "Find the warranty duration in the saved equipment manual",
        "Look up the boundary value in the local test specification",
        "Retrieve the inventory entry for component AX42",
        "Identify the reference for the historical date in the bibliography",
        "Find the chapter containing the maintenance interval",
        "Consult the locally stored glossary for technical terminology",
        "Search the catalog for the dimensions of the exhibit stand",
    ],
    "summarize": [
        "Ziehe ein kurzes Fazit aus dem Versuchsprotokoll",
        "Schreibe eine Kurzversion der langen Produktbeschreibung",
        "Reduziere die Liste der Beobachtungen auf die wesentlichen Befunde",
        "Bündele die Ergebnisse der Messreihe in einem kurzen Überblick",
        "Erstelle einen kompakten Abriss der Ausstellungsgeschichte",
        "Fasse die Ergebnisse des Materialtests in drei Sätzen zusammen",
        "Formuliere eine kurze Inhaltsübersicht der Gebrauchsanweisung",
        "Extrahiere die wichtigsten Aussagen aus der gelieferten Passage",
        "Provide a concise abstract of the laboratory observations",
        "Boil the equipment review down to its essential findings",
        "Write a short digest of the supplied exhibition history",
        "Distill the measurement results into a compact overview",
        "Give a one-sentence recap of the maintenance report",
        "Extract the central conclusions from the given experiment log",
        "Create an abbreviated description of the prototype",
        "Reduce the supplied travel notes to a short account of events",
    ],
    "clarify": [
        "Öffne die Kamera und mache ein Foto",
        "Starte die Musik und ändere die Lautstärke",
        "Verschiebe den Kalendereintrag auf Dienstag",
        "Kaufe eine Fahrkarte für die Ausstellung",
        "Schalte die Taschenlampe aus",
        "Erzeuge eine Erinnerung für morgen",
        "Erstelle eine neue Datei ohne weitere Angaben",
        "Welche Einstellung meinst du mit dem zweiten Punkt",
        "Open the camera and take a picture",
        "Set the audio volume to a different level",
        "Move the appointment to Tuesday",
        "Purchase a ticket for the exhibition",
        "Turn off the flashlight",
        "Schedule an alarm for the morning",
        "Create a file without specifying its purpose",
        "Which setting did the other instruction refer to",
    ],
}


def training_examples():
    return {route: TRAIN[route] + ADDITIONAL[route] for route in ROUTES}


def train():
    corpus = training_examples()
    known = {sample for _, sample in DEV} | {sample for groups in CASES.values() for samples in groups.values() for sample in samples}
    all_samples = [sample for samples in corpus.values() for sample in samples]
    if len(set(all_samples)) != len(all_samples) or set(all_samples) & known:
        raise ValueError("duplicate or evaluation overlap in training")
    counts = {route: Counter() for route in ROUTES}
    for route, samples in corpus.items():
        for sample in samples:
            counts[route].update(features(sample))
    vocabulary = sorted(set().union(*(set(c) for c in counts.values())))
    return {"format": "igentic-tiny-nb-v1-research", "routes": list(ROUTES), "vocabulary": vocabulary,
            "counts": {route: dict(sorted(counts[route].items())) for route in ROUTES},
            "totals": {route: sum(counts[route].values()) for route in ROUTES},
            "training_examples": len(all_samples)}


def score(model):
    encoded = json.dumps(CASES, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode()
    if hashlib.sha256(encoded).hexdigest() != CHALLENGE_SHA256:
        raise ValueError("frozen challenge changed")
    totals = Counter()
    for groups in CASES.values():
        for expected, samples in groups.items():
            for i, sample in enumerate(samples):
                route = predict(model, sample)["route"]
                totals["cases"] += 1
                totals["correct"] += route == expected
                totals["wrong_nonclarify"] += route != expected and route != "clarify"
                if expected == "clarify" and i >= 4:
                    totals["out_of_scope_cases"] += 1
                    totals["out_of_scope_wrong"] += route != "clarify"
    return dict(totals)


def experiment():
    model = train()
    return {"baseline": score(train_v0()), "candidate": score(model),
            "training_examples": model["training_examples"], "features": len(model["vocabulary"]),
            "export_bytes": len(json.dumps(model, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode()) + 1,
            "production_qualified": False, "challenge_sha256": CHALLENGE_SHA256}


if __name__ == "__main__":
    print(json.dumps(experiment(), sort_keys=True))

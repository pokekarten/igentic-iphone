#!/usr/bin/env python3
"""Unsigned, local-only KI Loop editor scaffold; never calls a model or receives an answer."""
import argparse
import json
import plistlib
import re
import uuid
from pathlib import Path

READ = "iGenticReadAILoopTicketIntent"
RECEIVE = "iGenticReceiveAILoopAnswerIntent"
NAME = "iGentic KI Loop Vorlage"


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("duplicate metadata key")
        result[key] = value
    return result


def string_type(value):
    try:
        kind = value["primitive"]["wrapper"]["typeIdentifier"]
        return type(kind) is int and kind == 0
    except (KeyError, TypeError):
        return False


def check_metadata(metadata):
    for identifier, expected in ((READ, set()), (RECEIVE, {"answer", "taskID"})):
        try:
            intent = metadata["actions"][identifier]
            params = intent["parameters"]
            if (intent["identifier"] != identifier or intent["isDiscoverable"] is not True
                    or type(intent["supportedModes"]) is not int or intent["supportedModes"] != 1
                    or not string_type(intent["outputType"]) or not isinstance(params, list)):
                raise ValueError("intent contract mismatch")
            names = []
            for param in params:
                name = param.get("name", param.get("identifier"))
                if (not isinstance(name, str) or not string_type(param["valueType"])
                        or param["isOptional"] is not False):
                    raise ValueError("parameter contract mismatch")
                names.append(name)
            if set(names) != expected or len(names) != len(expected):
                raise ValueError("parameter contract mismatch")
        except (KeyError, TypeError, AttributeError) as exc:
            raise ValueError("missing or malformed intent contract") from exc


def action(identifier, **parameters):
    return {"WFWorkflowActionIdentifier": identifier, "WFWorkflowActionParameters": parameters}


def attachment(output, name):
    return {"WFSerializationType": "WFTextTokenAttachment",
            "Value": {"Type": "ActionOutput", "OutputUUID": output, "OutputName": name}}


def workflow(metadata, bundle, team):
    check_metadata(metadata)
    if not re.fullmatch(r"[A-Za-z0-9.-]+", bundle) or not re.fullmatch(r"[A-Z0-9]{10}", team):
        raise ValueError("invalid app identity")
    ticket, dictionary, task_id, prompt = [str(uuid.uuid5(uuid.NAMESPACE_URL, f"igentic:ki-scaffold:v1:{n}")).upper()
                                          for n in ("ticket", "dictionary", "id", "prompt")]
    title = "iGentic KI-Auftragspaket lesen"
    def extract(key, name, output):
        return action("is.workflow.actions.getvalueforkey", UUID=output, CustomOutputName=name,
                      WFDictionaryKey=key, WFGetDictionaryValueType="Value",
                      WFInput=attachment(dictionary, "Dictionary"))
    return {"WFWorkflowName": NAME, "WFWorkflowClientVersion": "2700.0.4",
            "WFWorkflowMinimumClientVersion": 900, "WFWorkflowMinimumClientVersionString": "900",
            "WFWorkflowIcon": {"WFWorkflowIconGlyphNumber": 59511, "WFWorkflowIconStartColor": 4282601983},
            "WFWorkflowTypes": [], "WFWorkflowImportQuestions": [],
            "WFWorkflowInputContentItemClasses": [], "WFWorkflowOutputContentItemClasses": [],
            "WFWorkflowActions": [
                action(bundle + "." + READ, UUID=ticket,
                       AppIntentDescriptor={"BundleIdentifier": bundle, "TeamIdentifier": team,
                                            "AppIntentIdentifier": READ, "Name": title}),
                action("is.workflow.actions.detect.dictionary", UUID=dictionary, WFInput=attachment(ticket, title)),
                extract("taskId", "Auftrags-ID", task_id),
                extract("prompt", "Modell-Prompt", prompt),
            ]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--metadata", type=Path, help="Preflight only")
    source.add_argument("--app", type=Path, help="Existing signed iGentic app")
    parser.add_argument("--output", type=Path, help="New unsigned .shortcut, never overwritten")
    args = parser.parse_args()
    if args.output and (not args.app or args.output.suffix != ".shortcut"):
        parser.error("--output requires --app and .shortcut")
    try:
        path = args.metadata or args.app / "Metadata.appintents/extract.actionsdata"
        metadata = json.loads(path.read_text(), object_pairs_hook=unique_object)
        check_metadata(metadata)
        if args.output:
            # Reuse the repository's existing strict codesign and private
            # exclusive publication helpers; no alternate signing path.
            from status_loop_factory import app_identity, write_private_candidate
            bundle, team = app_identity(args.app)
            write_private_candidate(args.output, plistlib.dumps(workflow(metadata, bundle, team), fmt=plistlib.FMT_BINARY))
    except (OSError, ValueError, KeyError, TypeError, RuntimeError, ImportError):
        print(json.dumps({"metadataReady": False, "candidateCreated": False, "physicalVerified": False}))
        return 2
    except Exception:
        # codesign subprocess failures must not expose signer details.
        print(json.dumps({"metadataReady": False, "candidateCreated": False, "physicalVerified": False}))
        return 2
    print(json.dumps({"metadataReady": True, "candidateCreated": bool(args.output),
                      "modelIncluded": False, "receiverIncluded": False, "physicalVerified": False}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

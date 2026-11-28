import copy
import stat
import tempfile
from pathlib import Path
import plistlib
import unittest
import json
import sys
from unittest.mock import patch
import status_loop_factory as factory
from status_loop_factory import ADVANCE, START, check_metadata, workflow, write_private_candidate, AGENT, agent_result_workflow, attachment_token, text_token


def primitive(kind):
    return {"primitive": {"wrapper": {"typeIdentifier": kind}}}


def param(name):
    return {"name": name, "isOptional": False,
            "valueType": primitive(1 if name == "finishAfterRead" else 0)}


def fixture():
    common = {"isDiscoverable": True, "outputType": primitive(0), "supportedModes": 1}
    return {"actions": {
        START: {**common, "identifier": START, "parameters": []},
        ADVANCE: {**copy.deepcopy(common), "identifier": ADVANCE,
                  "parameters": [param(n) for n in ("taskID", "modelReply", "finishAfterRead")]},
    }}


class FactoryTests(unittest.TestCase):
    def test_metadata_root_must_be_object(self):
        for value in (None, [], "invalid", 42, True):
            with self.subTest(value=value):
                with self.assertRaisesRegex(ValueError, "Invalid App Intents metadata"):
                    check_metadata(value)

    def test_missing_stale_intent(self):
        data = fixture()
        del data["actions"][START]
        with self.assertRaisesRegex(ValueError, "Missing intent"):
            check_metadata(data)

    def test_schema_drift_or_duplicate(self):
        for names in (["taskID", "modelReply"], ["taskID", "modelReply", "finishAfterRead", "taskID"]):
            data = fixture()
            data["actions"][ADVANCE]["parameters"] = [param(n) for n in names]
            with self.assertRaisesRegex(ValueError, "Parameter contract"):
                check_metadata(data)

    def test_discoverability(self):
        data = fixture()
        data["actions"][START]["isDiscoverable"] = False
        with self.assertRaisesRegex(ValueError, "not discoverable"):
            check_metadata(data)

    def test_exact_two_turns_and_same_task(self):
        result = workflow(fixture(), "example.test", "AAAAAAAAAA")
        actions = plistlib.loads(plistlib.dumps(result, fmt=plistlib.FMT_BINARY))["WFWorkflowActions"]
        self.assertEqual(len(actions), 5)
        p = [a["WFWorkflowActionParameters"] for a in actions]
        self.assertEqual(p[2]["WFDictionaryKey"], "taskId")
        self.assertEqual(p[3]["taskID"], p[4]["taskID"])
        self.assertEqual(p[3]["taskID"], {"WFSerializationType": "WFTextTokenString",
            "Value": {"string": "\uFFFC", "attachmentsByRange": {"{0, 1}": {
                "Type": "ActionOutput", "OutputUUID": p[2]["UUID"],
                "OutputName": "Auftrags-ID"}}}})
        self.assertEqual(p[3]["modelReply"], '{"action":"status.read"}')
        self.assertEqual(p[4]["modelReply"], '{"action":"finish"}')
        self.assertIs(p[3]["finishAfterRead"], False)
        self.assertIs(p[4]["finishAfterRead"], False)
        self.assertEqual(len({entry["UUID"] for entry in p}), 5)
        self.assertEqual(p[1]["WFInput"], attachment_token(p[0]["UUID"], "iGentic Status-Loop starten"))
        self.assertEqual(p[2]["WFInput"], attachment_token(p[1]["UUID"], "Dictionary"))
        self.assertEqual(p[2]["WFGetDictionaryValueType"], "Value")
        self.assertEqual(p[2]["CustomOutputName"], "Auftrags-ID")
        self.assertEqual([a["WFWorkflowActionIdentifier"] for a in actions],
                         ["example.test."+START, "is.workflow.actions.detect.dictionary",
                          "is.workflow.actions.getvalueforkey", "example.test."+ADVANCE,
                          "example.test."+ADVANCE])
        self.assertEqual(result, workflow(fixture(), "example.test", "AAAAAAAAAA"))

    def test_optional_visible_status_result_uses_final_output_only(self):
        metadata = fixture()
        original = workflow(metadata, "example.test", "AAAAAAAAAA")
        candidate = factory.status_loop_result_workflow(metadata, "example.test", "AAAAAAAAAA")
        restored = plistlib.loads(plistlib.dumps(candidate, fmt=plistlib.FMT_BINARY))
        actions = restored["WFWorkflowActions"]
        self.assertNotEqual(candidate["WFWorkflowName"], original["WFWorkflowName"])
        self.assertEqual(actions[:5], original["WFWorkflowActions"])
        self.assertEqual(len(actions), 6)
        self.assertEqual(actions[5]["WFWorkflowActionIdentifier"], "is.workflow.actions.showresult")
        finish = actions[4]["WFWorkflowActionParameters"]
        self.assertEqual(actions[5]["WFWorkflowActionParameters"], {"Text": {
            "WFSerializationType": "WFTextTokenString", "Value": {
                "string": "\uFFFC", "attachmentsByRange": {"{0, 1}": {
                    "Type": "ActionOutput", "OutputUUID": finish["UUID"],
                    "OutputName": "iGentic Status-Loop fortsetzen"}}}}})
        self.assertEqual(candidate, factory.status_loop_result_workflow(metadata, "example.test", "AAAAAAAAAA"))
        self.assertEqual(workflow(metadata, "example.test", "AAAAAAAAAA"), original)
        with self.assertRaises(ValueError):
            factory.status_loop_result_workflow({}, "example.test", "AAAAAAAAAA")

    def test_visible_variant_cli_selects_only_explicit_kind(self):
        with tempfile.TemporaryDirectory() as directory:
            app = Path(directory) / "fixture.app"
            meta = app / "Metadata.appintents" / "extract.actionsdata"
            meta.parent.mkdir(parents=True)
            meta.write_text(json.dumps(fixture()))
            for kind, expected in (("status-loop", 5), ("status-loop-result", 6)):
                output = Path(directory) / (kind + ".shortcut")
                argv = ["factory", "--app", str(app), "--output", str(output), "--kind", kind]
                with patch.object(sys, "argv", argv), patch.object(factory, "app_identity", return_value=("example.test", "AAAAAAAAAA")), patch("builtins.print") as printed:
                    self.assertEqual(factory.main(), 0)
                data = plistlib.loads(output.read_bytes())
                self.assertEqual(len(data["WFWorkflowActions"]), expected)
                report = json.loads(printed.call_args.args[0])
                self.assertFalse(report["signed"])
                self.assertFalse(report["imported"])
                self.assertFalse(report["physicalVerified"])

    def test_agent_result_uses_text_slot_and_exact_source_uuid(self):
        data = {"actions": {AGENT: {"identifier": AGENT, "isDiscoverable": True,
                "outputType": primitive(0), "supportedModes": 1, "parameters": []}}}
        candidate = agent_result_workflow(data, "example.test", "AAAAAAAAAA")
        actions = plistlib.loads(plistlib.dumps(candidate, fmt=plistlib.FMT_BINARY))["WFWorkflowActions"]
        self.assertEqual([a["WFWorkflowActionIdentifier"] for a in actions],
                         ["example.test." + AGENT, "is.workflow.actions.showresult"])
        p, q = [a["WFWorkflowActionParameters"] for a in actions]
        source = p["UUID"]
        self.assertEqual(q["Text"], {"WFSerializationType": "WFTextTokenString",
            "Value": {"string": "\uFFFC", "attachmentsByRange": {"{0, 1}": {
                "Type": "ActionOutput", "OutputUUID": source, "OutputName": "iGentic Lokaler KI-Agent"}}}})
        self.assertEqual(attachment_token(source, "result")["WFSerializationType"], "WFTextTokenAttachment")
        self.assertEqual(text_token(source, "result")["Value"]["attachmentsByRange"]["{0, 1}"],
                         attachment_token(source, "result")["Value"])
        self.assertEqual(candidate, agent_result_workflow(data, "example.test", "AAAAAAAAAA"))
        for changes in ({"outputType": primitive(1)}, {"isDiscoverable": False},
                        {"supportedModes": 2}, {"parameters": [param("taskID")]}):
            bad = copy.deepcopy(data)
            bad["actions"][AGENT].update(changes)
            with self.assertRaises(ValueError):
                agent_result_workflow(bad, "example.test", "AAAAAAAAAA")
        with self.assertRaises(ValueError):
            agent_result_workflow(fixture(), "example.test", "AAAAAAAAAA")

    def test_type_mode_and_optional_drift(self):
        for mutate in (
            lambda d: d[START].update(outputType=primitive(1)),
            lambda d: d[START].update(supportedModes=2),
            lambda d: d[ADVANCE]["parameters"][0].update(valueType=primitive(1)),
            lambda d: d[ADVANCE]["parameters"][1].update(isOptional=True),
            lambda d: d[ADVANCE]["parameters"][2].update(valueType=primitive(True)),
        ):
            data = fixture()
            mutate(data["actions"])
            with self.assertRaisesRegex(ValueError, "Invalid"):
                check_metadata(data)

    def test_private_exclusive_output(self):
        with tempfile.TemporaryDirectory() as directory:
            p = Path(directory) / "candidate.shortcut"
            write_private_candidate(p, b"candidate")
            self.assertEqual(stat.S_IMODE(p.stat().st_mode), 0o600)
            with self.assertRaises(FileExistsError):
                write_private_candidate(p, b"overwrite")
            self.assertEqual(p.read_bytes(), b"candidate")
            symlink = Path(directory) / "link.shortcut"
            symlink.symlink_to(p)
            with self.assertRaises(FileExistsError):
                write_private_candidate(symlink, b"overwrite")
            self.assertEqual(p.read_bytes(), b"candidate")

    def test_no_unsigned_identity(self):
        with self.assertRaisesRegex(ValueError, "signing identity"):
            workflow(fixture(), "example.test", "not-signed")


if __name__ == "__main__":
    unittest.main()

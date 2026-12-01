import copy
import json
import plistlib
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import ki_loop_scaffold as scaffold


def primitive(kind=0):
    return {"primitive": {"wrapper": {"typeIdentifier": kind}}}


def fixture():
    common = {"isDiscoverable": True, "outputType": primitive(), "supportedModes": 1}
    return {"actions": {scaffold.READ: {**common, "identifier": scaffold.READ, "parameters": []},
                        scaffold.RECEIVE: {**copy.deepcopy(common), "identifier": scaffold.RECEIVE,
                        "parameters": [{"name": n, "isOptional": False, "valueType": primitive()}
                                       for n in ("answer", "taskID")]}}}


class ScaffoldTests(unittest.TestCase):
    def test_exact_local_actions(self):
        result = scaffold.workflow(fixture(), "example.test", "AAAAAAAAAA")
        self.assertEqual(result["WFWorkflowName"], scaffold.NAME)
        actions = plistlib.loads(plistlib.dumps(result, fmt=plistlib.FMT_BINARY))["WFWorkflowActions"]
        self.assertEqual([a["WFWorkflowActionIdentifier"] for a in actions], [
            "example.test." + scaffold.READ, "is.workflow.actions.detect.dictionary",
            "is.workflow.actions.getvalueforkey", "is.workflow.actions.getvalueforkey"])
        ticket, dictionary, task, prompt = [a["WFWorkflowActionParameters"] for a in actions]
        self.assertEqual(len({p["UUID"] for p in (ticket, dictionary, task, prompt)}), 4)
        self.assertEqual(dictionary["WFInput"], scaffold.attachment(ticket["UUID"], "iGentic KI-Auftragspaket lesen"))
        self.assertEqual(task["WFInput"], prompt["WFInput"])
        self.assertEqual(task["WFInput"], scaffold.attachment(dictionary["UUID"], "Dictionary"))
        self.assertEqual((task["WFDictionaryKey"], prompt["WFDictionaryKey"]), ("taskId", "prompt"))
        self.assertEqual(ticket["AppIntentDescriptor"]["AppIntentIdentifier"], scaffold.READ)
        self.assertEqual(result, scaffold.workflow(fixture(), "example.test", "AAAAAAAAAA"))

    def test_missing_receive_and_drift(self):
        for mutate in (lambda d: d.pop(scaffold.RECEIVE),
                       lambda d: d[scaffold.READ].update(isDiscoverable=False),
                       lambda d: d[scaffold.READ].update(supportedModes=True),
                       lambda d: d[scaffold.RECEIVE].update(outputType=primitive(1)),
                       lambda d: d[scaffold.RECEIVE]["parameters"][0].update(isOptional=True),
                       lambda d: d[scaffold.RECEIVE]["parameters"][0].update(valueType=primitive(False)),
                       lambda d: d[scaffold.RECEIVE]["parameters"][0].update(name="taskID")):
            data = fixture()
            mutate(data["actions"])
            with self.assertRaises(ValueError):
                scaffold.check_metadata(data)

    def test_bad_identity(self):
        for bundle, team in (("example.test", "not-signed"), ("bad bundle", "AAAAAAAAAA")):
            with self.assertRaises(ValueError):
                scaffold.workflow(fixture(), bundle, team)

    def test_duplicate_metadata(self):
        with self.assertRaises(ValueError):
            json.loads('{"actions":{},"actions":{}}', object_pairs_hook=scaffold.unique_object)

    def test_preflight_cli(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "metadata.json"
            for content, code in ((json.dumps(fixture()), 0), ('{"actions":{},"actions":{}}', 2), ('{}', 2)):
                path.write_text(content)
                with patch("sys.argv", ["scaffold", "--metadata", str(path)]), patch("builtins.print") as output:
                    self.assertEqual(scaffold.main(), code)
                    report = json.loads(output.call_args.args[0])
                    self.assertEqual(report["metadataReady"], code == 0)
                    self.assertFalse(report["candidateCreated"])
                    self.assertFalse(report["physicalVerified"])

    def test_candidate_cli_publishes_private_file_without_overwrite(self):
        with tempfile.TemporaryDirectory() as tmp:
            app = Path(tmp) / "fixture.app"
            metadata = app / "Metadata.appintents" / "extract.actionsdata"
            metadata.parent.mkdir(parents=True)
            metadata.write_text(json.dumps(fixture()))
            target = Path(tmp) / "candidate.shortcut"
            argv = ["scaffold", "--app", str(app), "--output", str(target)]
            with patch("sys.argv", argv), patch("status_loop_factory.app_identity",
                    return_value=("example.test", "AAAAAAAAAA")), patch("builtins.print") as output:
                self.assertEqual(scaffold.main(), 0)
                report = json.loads(output.call_args.args[0])
                self.assertTrue(report["candidateCreated"])
                self.assertFalse(report["modelIncluded"])
                self.assertFalse(report["receiverIncluded"])
                self.assertFalse(report["physicalVerified"])
                original = target.read_bytes()
                self.assertEqual(stat.S_IMODE(target.stat().st_mode), 0o600)
                self.assertEqual(plistlib.loads(original), scaffold.workflow(fixture(), "example.test", "AAAAAAAAAA"))
                self.assertEqual(scaffold.main(), 2)
                self.assertEqual(target.read_bytes(), original)
                target.unlink()
                with patch("status_loop_factory.app_identity", side_effect=subprocess.CalledProcessError(1, "codesign")):
                    self.assertEqual(scaffold.main(), 2)
                    self.assertFalse(target.exists())


if __name__ == "__main__":
    unittest.main()

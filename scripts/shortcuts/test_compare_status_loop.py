import copy
import json
import plistlib
import tempfile
import unittest
import uuid
from pathlib import Path
from unittest.mock import patch

import compare_status_loop as comparator
from status_loop_factory import workflow
from test_status_loop_factory import fixture


class CompareTests(unittest.TestCase):
    def setUp(self):
        self.expected = workflow(fixture(), "example.test", "AAAAAAAAAA")

    def test_exact_and_renamed_ids(self):
        self.assertTrue(comparator.compare(self.expected, copy.deepcopy(self.expected)))
        ids = comparator.action_ids(self.expected)
        renamed = dict(zip(ids, [str(uuid.uuid4()) for _ in ids]))
        def rename(value):
            if isinstance(value, dict):
                return {k: rename(v) for k, v in value.items()}
            if isinstance(value, list):
                return [rename(v) for v in value]
            return renamed.get(value.lower(), value) if isinstance(value, str) else value
        self.assertTrue(comparator.compare(self.expected, rename(self.expected)))

    def test_contract_mutations(self):
        def params(w, i):
            return w['WFWorkflowActions'][i]['WFWorkflowActionParameters']
        mutations = [
            lambda w: params(w, 0)['AppIntentDescriptor'].update(BundleIdentifier='wrong.app'),
            lambda w: params(w, 0)['AppIntentDescriptor'].update(TeamIdentifier='BBBBBBBBBB'),
            lambda w: params(w, 2).update(WFDictionaryKey='taskID'),
            lambda w: params(w, 1)['WFInput']['Value'].update(OutputUUID=params(w, 2)['UUID']),
            lambda w: params(w, 3)['taskID'].update(WFSerializationType='WFTextTokenAttachment'),
            lambda w: params(w, 4)['taskID']['Value']['attachmentsByRange']['{0, 1}'].update(OutputUUID=params(w, 3)['UUID']),
            lambda w: params(w, 4).update(modelReply='{"action":"status.read"}'),
            lambda w: params(w, 3).update(finishAfterRead=0),
            lambda w: params(w, 3).update(finishAfterRead=True),
            lambda w: params(w, 4).update(UUID=params(w, 3)['UUID']),
            lambda w: w['WFWorkflowActions'].append(w['WFWorkflowActions'][0]),
            lambda w: w.update(WFWorkflowImportQuestions=[{'private': 'synthetic'}]),
            lambda w: params(w, 0).update(UnknownParameter='synthetic'),
        ]
        for i, mutate in enumerate(mutations):
            with self.subTest(case=i):
                other = copy.deepcopy(self.expected)
                mutate(other)
                self.assertFalse(comparator.compare(self.expected, other))

    def test_duplicate_xml_keys_and_opaque_wrapper(self):
        with tempfile.TemporaryDirectory() as d:
            p = Path(d) / 'observed.shortcut'
            wire = plistlib.dumps(self.expected, fmt=plistlib.FMT_XML)
            p.write_bytes(wire.replace(b'<key>WFWorkflowName</key>', b'<key>WFWorkflowName</key><string>duplicate</string><key>WFWorkflowName</key>'))
            with self.assertRaises(ValueError):
                comparator.load(p)
            p.write_bytes(b'opaque signed fixture')
            with self.assertRaises(plistlib.InvalidFileException):
                comparator.load(p)

    def test_cli_minimized_result_and_no_write(self):
        with tempfile.TemporaryDirectory() as d:
            a, b = Path(d) / 'candidate', Path(d) / 'observed'
            a.write_bytes(plistlib.dumps(self.expected, fmt=plistlib.FMT_BINARY))
            b.write_bytes(plistlib.dumps(self.expected, fmt=plistlib.FMT_XML))
            before = (a.read_bytes(), b.read_bytes())
            with patch('sys.argv', ['compare', '--candidate', str(a), '--observed', str(b)]), patch('builtins.print') as output:
                self.assertEqual(comparator.main(), 0)
                report = json.loads(output.call_args.args[0])
                self.assertTrue(report['parsedDefinitionMatches'])
                for key in ('physicalVerified', 'signatureVerified', 'libraryModified', 'executionAttempted'):
                    self.assertFalse(report[key])
                self.assertNotIn('example.test', str(report))
            self.assertEqual(before, (a.read_bytes(), b.read_bytes()))
            b.write_bytes(b'private unsupported fixture')
            with patch('sys.argv', ['compare', '--candidate', str(a), '--observed', str(b)]), patch('builtins.print') as output:
                self.assertEqual(comparator.main(), 2)
                self.assertEqual(json.loads(output.call_args.args[0])['status'], 'unreadable')
                self.assertNotIn('private unsupported fixture', str(output.call_args))


if __name__ == '__main__':
    unittest.main()

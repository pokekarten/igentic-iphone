#!/usr/bin/env python3
"""Check a private, synthetic reminder acceptance record; not device attestation."""
import argparse
import json
from pathlib import Path
import re
import sys

STAGES = ('request', 'approval', 'execution', 'readback')
METHODS = ('owner-visible-request', 'owner-visible-approval',
           'native-save', 'apple-reminders-independent')
FIELDS = {'stage', 'status', 'source_commit', 'build_sha256', 'task_token', 'method'}


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def hex_value(value, length):
    return isinstance(value, str) and re.fullmatch('[0-9a-f]{%d}' % length, value) is not None


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result, 'duplicate-field')
        result[key] = value
    return result


def validate(record, expected_commit, expected_build):
    require(hex_value(expected_commit, 40) and hex_value(expected_build, 64), 'invalid-expected-identity')
    require(isinstance(record, dict) and set(record) == {
        'schema', 'environment', 'synthetic_only', 'build_identity', 'stages',
        'matching_before', 'matching_after', 'write_attempts'}, 'invalid-record-fields')
    require(record['schema'] == 'igentic.physical.reminder.review.v1', 'invalid-schema')
    require(record['environment'] == 'physical-iphone' and record['synthetic_only'] is True, 'not-synthetic-physical')
    identity = record['build_identity']
    require(isinstance(identity, dict) and set(identity) == {'source_commit', 'build_sha256', 'method'}, 'invalid-build-fields')
    require(identity['source_commit'] == expected_commit and identity['build_sha256'] == expected_build, 'build-mismatch')
    require(identity['method'] == 'observed-signed-install-and-launch', 'build-identity-unverified')
    stages = record['stages']
    require(isinstance(stages, list) and len(stages) == len(STAGES), 'missing-or-extra-stages')
    token = None
    for step, stage, method in zip(stages, STAGES, METHODS):
        require(isinstance(step, dict) and set(step) == FIELDS, 'invalid-stage-fields')
        require(step['stage'] == stage and step['method'] == method, 'stage-or-method-mismatch')
        require(step['status'] == 'PASS', 'non-pass-stage')
        require(step['source_commit'] == expected_commit and step['build_sha256'] == expected_build, 'mixed-build')
        require(hex_value(step['task_token'], 64), 'invalid-task-token')
        if token is None:
            token = step['task_token']
        require(step['task_token'] == token, 'mixed-task')
    for field, expected in (('matching_before', 0), ('matching_after', 1), ('write_attempts', 1)):
        require(type(record[field]) is int and record[field] == expected, 'not-exactly-one-new-write')
    return {'record_consistency': 'PASS', 'physical_attestation': False, 'release_approval': False}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('record', type=Path)
    parser.add_argument('--expected-commit', required=True)
    parser.add_argument('--expected-build-sha256', required=True)
    args = parser.parse_args()
    try:
        with args.record.open('rb') as handle:
            raw = handle.read(16385)
        require(len(raw) <= 16384, 'record-too-large')
        record = json.loads(raw, object_pairs_hook=unique_object)
        result = validate(record, args.expected_commit, args.expected_build_sha256)
    except (OSError, ValueError, RecursionError):
        # Never echo record contents, paths, identifiers or parse errors.
        print('RECORD_CONSISTENCY=FAIL; physical acceptance not established', file=sys.stderr)
        return 1
    print(json.dumps(result, sort_keys=True))
    return 0


if __name__ == '__main__':
    sys.exit(main())

import test from 'node:test';
import assert from 'node:assert/strict';
import { writeFile } from 'node:fs/promises';
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { InMemoryTransport } from '@modelcontextprotocol/sdk/inMemory.js';
import { createServer } from '../src/server.mjs';
import { PhoneService } from '../src/service.mjs';
import { NativeCoreDeviceBackend } from '../src/native-coredevice.mjs';

const original = '5fd452bc-6815-48da-9a5b-02f555553d05';
const replacement = '5fd452bc-6815-48da-9a5b-02f555553d06';
const row = (id, stage = 'finished') => ({ schema: 1, id: id.toUpperCase(), createdAt: 123, stage });
const expected = taskId => ({ taskId, stage: 'finished', evidence: 'physical-own-app-journal' });

async function fixture(t) {
  const backend = new NativeCoreDeviceBackend({
    deviceId: '1'.repeat(24), bundleId: 'org.example.iGenticDiagnostics', policyPath: process.execPath
  });
  let wire = JSON.stringify(row(original));
  let reads = 0;
  backend.policy = async operation => assert.equal(operation, 'observe-diagnostics');
  backend.core = async args => {
    assert.deepEqual(args.slice(0, 3), ['device', 'copy', 'from']);
    assert.equal(args[args.indexOf('--source') + 1], 'Library/Application Support/iGentic/shortcuts-status-loop-v1.json');
    reads++;
    await writeFile(args[args.indexOf('--destination') + 1], wire);
  };
  const server = createServer(new PhoneService({ backend }));
  const client = new Client({ name: 'shortcut-result-fixture', version: '1' });
  const [clientTransport, serverTransport] = InMemoryTransport.createLinkedPair();
  t.after(async () => { await client.close(); await server.close(); });
  await server.connect(serverTransport);
  await client.connect(clientTransport);
  return {
    call: taskId => client.callTool({ name: 'iphone_shortcut_result', arguments: { taskId } }),
    setWire: value => { wire = value; },
    reads: () => reads
  };
}

test('MCP Shortcut lookup is repeatable and never confirms a replaced or uncertain task', async t => {
  const f = await fixture(t);
  const success = async id => assert.deepEqual((await f.call(id)).structuredContent, { data: expected(id.toLowerCase()) });
  const denied = async id => {
    const response = await f.call(id);
    assert.equal(response.isError, true);
    assert.equal(response.structuredContent, undefined);
    assert.equal(response.content[0].text, 'shortcutCompletionUnverified');
  };
  await success(original);
  await success(original.toUpperCase());
  f.setWire(JSON.stringify(row(original, 'readAttempted')));
  await denied(original);
  f.setWire(JSON.stringify(row(replacement)));
  await denied(original);
  await success(replacement);
  assert.equal(f.reads(), 5);
});

for (const [label, wire] of [
  ['conflicting stage', JSON.stringify(row(original)).replace('"stage":"finished"', '"stage":"readAttempted","stage":"finished"')],
  ['conflicting ID', JSON.stringify(row(original)).replace('"id":', `"id":"${replacement}","id":`)],
  ['escaped duplicate stage', JSON.stringify(row(original)).replace('"stage":"finished"', '"st\\u0061ge":"awaitingFinish","stage":"finished"')]
]) {
  test(`MCP Shortcut lookup rejects ambiguous journal: ${label}`, async t => {
    const f = await fixture(t);
    f.setWire(wire);
    const reply = await f.call(original);
    assert.equal(reply.isError, true);
    assert.equal(reply.structuredContent, undefined);
    assert.equal(reply.content[0].text, 'shortcutCompletionUnverified');
    assert.doesNotMatch(JSON.stringify(reply), new RegExp(replacement));
    assert.equal(f.reads(), 1);
    f.setWire(JSON.stringify(row(original)));
    assert.deepEqual((await f.call(original)).structuredContent, { data: expected(original) });
  });
}

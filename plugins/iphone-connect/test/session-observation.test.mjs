import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { PhoneService } from '../src/service.mjs';
import { PluginError } from '../src/process.mjs';

async function lab(t, driver = 'coredevice-native') {
  const stateDir = await mkdtemp(join(tmpdir(), 'igentic-session-observation-'));
  const diagnostics = { elementCount: 2, markers: ['iGentic Diagnostics', 'Open local discovery'] };
  let reads = 0, sends = 0;
  const backend = {
    kind: 'fixture', driver,
    async list() { return [{ id: 'iphone-1', available: true }]; },
    async open() { return diagnostics; },
    async observe() { reads++; return diagnostics; },
    async launchOwnApp() { return { foreground: 'not-verified', viewNavigation: 'not-verified' }; },
    async discovery() { sends++; return { elementCount: 2, markers: ['Explore', 'Topics'] }; }
  };
  const service = new PhoneService({ backend, stateDir });
  t.after(async () => { await service.close(); await rm(stateDir, { recursive: true, force: true }); });
  const { sessionId: id } = await service.start('iphone-1');
  const first = await service.open(id);
  const proposal = service.prepare(id, first.observationId, 'open-discovery');
  return { service, backend, id, first, proposal, reads: () => reads, sends: () => sends };
}
const stale = e => e.code === 'staleObservation';
const unknown = e => e.code === 'nativeStateUnknown';

test('native session cannot reuse a previous session view receipt', async t => {
  const f = await lab(t);
  await f.service.stop(f.id);
  const { sessionId: next } = await f.service.start('iphone-1');
  await assert.rejects(f.service.observe(next), unknown);
  assert.equal(f.reads(), 0);
  const fresh = await f.service.open(next);
  const proposal = f.service.prepare(next, fresh.observationId, 'open-discovery');
  assert.equal((await f.service.execute(next, proposal.proposalId)).status, 'verified');
  assert.equal(f.sends(), 1);
});

test('failed replacement open invalidates session observation and proposal', async t => {
  const f = await lab(t);
  f.backend.open = async () => { throw new PluginError('backendFailed'); };
  await assert.rejects(f.service.open(f.id), /backendFailed/);
  assert.throws(() => f.service.prepare(f.id, f.first.observationId, 'open-discovery'), stale);
  await assert.rejects(f.service.execute(f.id, f.proposal.proposalId), stale);
  await assert.rejects(f.service.observe(f.id), unknown);
  assert.equal(f.sends(), 0);
});

test('failed observation cannot leave the older proposal executable', async t => {
  const f = await lab(t);
  const observe = f.backend.observe;
  f.backend.observe = async () => { throw new PluginError('backendFailed'); };
  await assert.rejects(f.service.observe(f.id), /backendFailed/);
  f.backend.observe = observe;
  await assert.rejects(f.service.execute(f.id, f.proposal.proposalId), stale);
  await assert.rejects(f.service.observe(f.id), unknown);
  assert.equal(f.sends(), 0);
});

test('process-only launch never preserves an executable view proposal', async t => {
  const f = await lab(t);
  assert.equal((await f.service.nativeLaunch(f.id)).viewNavigation, 'not-verified');
  await assert.rejects(f.service.execute(f.id, f.proposal.proposalId), stale);
  await assert.rejects(f.service.observe(f.id), unknown);
  assert.equal(f.sends(), 0);
});

test('legacy read-only observation before opening remains supported', async t => {
  const f = await lab(t, 'legacy-or-fixture');
  await f.service.stop(f.id);
  const { sessionId: next } = await f.service.start('iphone-1');
  const observation = await f.service.observe(next);
  assert.ok(observation.markers.includes('Open local discovery'));
});

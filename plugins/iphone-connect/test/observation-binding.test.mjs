import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { PhoneService } from '../src/service.mjs';

async function lab(t) {
  const stateDir = await mkdtemp(join(tmpdir(), 'igentic-observation-binding-'));
  let now = 100;
  let sends = 0;
  const diagnostics = { elementCount: 2, markers: ['iGentic Diagnostics', 'Open local discovery'] };
  const backend = {
    kind: 'fixture',
    async list() { return [{ id: 'iphone-1', available: true }]; },
    async open() { return diagnostics; },
    async observe() { return diagnostics; },
    async discovery() { sends++; return { elementCount: 2, markers: ['Explore', 'Topics'] }; }
  };
  const service = new PhoneService({ backend, stateDir, now: () => now, observationMs: 100 });
  t.after(async () => { await service.close(); await rm(stateDir, { recursive: true, force: true }); });
  const { sessionId: id } = await service.start('iphone-1');
  const first = await service.open(id);
  const proposal = service.prepare(id, first.observationId, 'open-discovery');
  return { service, backend, id, first, proposal, advance: ms => { now += ms; }, sends: () => sends };
}
const stale = e => e.code === 'staleObservation';

test('new identical observation cannot refresh an older proposal', async t => {
  const f = await lab(t);
  f.advance(101);
  const latest = await f.service.observe(f.id);
  assert.notEqual(latest.observationId, f.first.observationId);
  await assert.rejects(f.service.execute(f.id, f.proposal.proposalId), stale);
  assert.equal(f.sends(), 0);
  const next = f.service.prepare(f.id, latest.observationId, 'open-discovery');
  assert.equal((await f.service.execute(f.id, next.proposalId)).status, 'verified');
  assert.equal(f.sends(), 1);
});

test('observation expiring during independent read cannot dispatch', async t => {
  const f = await lab(t);
  const original = f.backend.observe;
  f.backend.observe = async () => { f.advance(101); return original(); };
  await assert.rejects(f.service.execute(f.id, f.proposal.proposalId), stale);
  assert.equal(f.sends(), 0);
});

test('clock rollback cannot extend observation validity', async t => {
  const f = await lab(t);
  f.advance(-1);
  await assert.rejects(f.service.execute(f.id, f.proposal.proposalId), stale);
  assert.equal(f.sends(), 0);
});

test('clock rollback during independent read cannot dispatch', async t => {
  const f = await lab(t);
  f.advance(50);
  const original = f.backend.observe;
  f.backend.observe = async () => { f.advance(-1); return original(); };
  await assert.rejects(f.service.execute(f.id, f.proposal.proposalId), stale);
  assert.equal(f.sends(), 0);
});

test('valid original observation still dispatches once', async t => {
  const f = await lab(t);
  f.advance(50);
  assert.equal((await f.service.execute(f.id, f.proposal.proposalId)).status, 'verified');
  assert.equal(f.sends(), 1);
  await assert.rejects(f.service.execute(f.id, f.proposal.proposalId), e => e.code === 'invalidProposal');
});

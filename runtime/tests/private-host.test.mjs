import assert from 'node:assert/strict';
import { test } from 'node:test';
import { once } from 'node:events';
import { mkdtemp, readFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { setTimeout as wait } from 'node:timers/promises';

test('private distribution: SSH-only, read-only management, stable credentials', { timeout: 30000 }, async t => {
  const dir = await mkdtemp(join(tmpdir(), 'pocket-host-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const root = join(dir, 'release');
  const build = spawn('python3', [fileURLToPath(new URL('../../tooling/prepare_private_host.py', import.meta.url)), root]);
  assert.equal((await once(build, 'exit'))[0], 0);
  const data = join(dir, 'agents');
  const start = async () => {
    const child = spawn(process.execPath, [join(root, 'bin/private-host.js'), '--data-root', data, '--port', '0'],
      { env: { ...process.env, HOME: dir, DSH_GO_RELAY_URL: 'https://invalid.invalid' } });
    t.after(() => { if (child.exitCode === null && !child.killed) child.kill(); });
    for (let i = 0; i < 100; i++) {
      const info = await readFile(join(data, 'host.json'), 'utf8').then(JSON.parse).catch(() => null);
      if (info?.pid === child.pid) return { child, ...info };
      await wait(50);
    }
    throw new Error('host did not start');
  };
  const first = await start();
  try {
    assert.equal(new URL(first.url).hostname, '127.0.0.1');
    const get = (path, method = 'GET') => fetch(first.url + '/dsh-go/v1/' + path, {
      method, headers: { authorization: 'Bearer ' + first.token },
    });
    assert.equal((await fetch(first.url)).status, 401);
    for (const route of ['gateway', 'remote-account', 'dsh']) {
      assert.equal((await get(route)).status, 404);
      assert.equal((await get(route, 'POST')).status, 404);
    }
    assert.equal((await get('agent-host', 'POST')).status, 405);
    const list = await (await get('agent-backends?mode=fast')).json();
    assert.deepEqual(list.backends.map(b => b.id).sort(), ['acp:agy', 'acp:dsh', 'codex']);
    assert.ok(list.backends.every(b => !b.install));
    const ws = new WebSocket(first.url + '/dsh-go/v1/agent-backends/channel', {
      headers: { authorization: 'Bearer ' + first.token },
    });
    const ready = once(ws, 'message');
    await once(ws, 'open');
    assert.equal(JSON.parse((await ready)[0].data).op, 'ready');
    try {
      for (const [id, op, backend] of [[1, 'install', 'codex'], [2, 'custom-agent-add'], [3, 'auth', 'claude']]) {
        const response = once(ws, 'message');
        ws.send(JSON.stringify({ id, op, backend, action: 'status' }));
        const reply = JSON.parse((await response)[0].data);
        assert.equal(reply.id, id);
        assert.equal(reply.ok, false);
        assert.equal(reply.error.code, id === 3 ? 'unknown-backend' : 'unknown-op');
      }
    } finally { ws.close(); }
  } finally {
    first.child.kill();
    await once(first.child, 'exit');
  }
  const second = await start();
  try { assert.ok(second.token === first.token); }
  finally { second.child.kill(); await once(second.child, 'exit'); }
});

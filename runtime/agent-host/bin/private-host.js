// Loopback only. Service ownership, upgrades and restarts belong to the OS.
import { readFile, writeFile, mkdir } from 'node:fs/promises';
import { join } from 'node:path';
import { randomBytes } from 'node:crypto';
import { parseArgs } from 'node:util';
import { DEFAULT_DATA_ROOT, lastHost } from '../lib/instance.js';
import { startPrivateHost } from '../lib/private-server.js';

const { values } = parseArgs({ options: {
  port: { type: 'string', default: '3081' },
  'data-root': { type: 'string', default: DEFAULT_DATA_ROOT },
} });
const dataRoot = values['data-root'];
const port = Number(values.port);
if (!Number.isInteger(port) || port < 0 || port > 65535) throw new Error('Invalid port');
process.umask(0o077);
await mkdir(dataRoot, { recursive: true, mode: 0o700 });
// host.json is ephemeral. Carry the original credential over from the old service.
const tokenFile = join(dataRoot, 'private-host.token');
try {
  const initial = (await lastHost(dataRoot))?.token ?? randomBytes(32).toString('base64url');
  await writeFile(tokenFile, initial, { flag: 'wx', mode: 0o600 });
} catch (error) {
  if (error.code !== 'EEXIST') throw error;
}
const savedToken = (await readFile(tokenFile, 'utf8')).trim();
if (savedToken.length < 32) throw new Error('Invalid private host credential');
const service = await startPrivateHost({ port, dataRoot, savedToken, build: process.env.POCKET_HOST_BUILD });
const stop = () => service.close().catch(() => { process.exitCode = 1; });
process.on('SIGINT', stop);
process.on('SIGTERM', stop);
console.log('Pocket Agents host ready', service.url);

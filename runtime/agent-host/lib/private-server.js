import { randomBytes, timingSafeEqual } from 'node:crypto';
import { once } from 'node:events';
import { readFileSync } from 'node:fs';
import { mkdir } from 'node:fs/promises';
import { createServer } from 'node:http';
import { createDiagnosticLog } from './diagnostic-log.js';
import { createWebHive } from './web-hive.js';
import { claimHost, DEFAULT_DATA_ROOT, lastHost } from './instance.js';
import { AgentHub } from './agents/hub.js';
import { CliEnvironmentManager } from './agents/cli-env.js';
import { dshMcpServers } from './agents/dsh-ask.js';
import { AGENTS_CHANNEL_PATH, createAgentRoutes } from './agents/routes.js';

export const VERSION = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8')).version;
const SERVICE_PATH = '/dsh-go/v1/agent-host';
const COOKIE = 'dsh-go-agents-auth';

function send(res, status, body) {
  const bytes = Buffer.from(JSON.stringify(body));
  res.writeHead(status, {
    'content-type': 'application/json; charset=utf-8',
    'content-length': bytes.length,
    'cache-control': 'no-store',
  });
  res.end(bytes);
}

function error(res, status, code, message) { send(res, status, { error: { code, message } }); }

// The private distribution has no public gateway, remote account or package manager.
// Native DSH Web runs in a separate service and is forwarded independently.
export async function startPrivateHost({ port = 0, dataRoot = DEFAULT_DATA_ROOT, logger, build, savedToken } = {}) {
  const host = '127.0.0.1';
  await mkdir(dataRoot, { recursive: true });
  const last = await lastHost(dataRoot), lastPort = Number(last?.url?.split(':').at(-1));
  const token = savedToken ?? last?.token ?? randomBytes(32).toString('base64url');
  const expected = Buffer.from(token);
  const matches = value => {
    const actual = Buffer.from(value ?? '');
    return actual.length === expected.length && timingSafeEqual(actual, expected);
  };
  const authenticated = req => matches(req.headers.authorization?.match(/^Bearer (.+)$/i)?.[1])
    || (req.headers.cookie ?? '').split(';').some(part => {
      const cookie = part.trim();
      return cookie.startsWith(`${COOKIE}=`) && matches(cookie.slice(COOKIE.length + 1));
    });
  const diagnosticLog = createDiagnosticLog(dataRoot, logger);
  const cliEnv = new CliEnvironmentManager();
  const webHive = createWebHive(dataRoot);
  const hub = new AgentHub({ dataRoot, logger: diagnosticLog, appVersion: VERSION, mcpServers: dshMcpServers, peers: [webHive.driver], cliEnv, privateHost: true });
  const routes = createAgentRoutes({ send, getHub: () => hub });
  const startedAt = Date.now();
  let closing, release;

  const server = createServer((req, res) => {
    void handle(req, res).catch(() => {
      if (!res.headersSent) error(res, 500, 'failed', 'agent host request failed');
      else res.destroy();
    });
  });

  async function handle(req, res) {
    let url;
    try { url = new URL(req.url, 'http://localhost'); }
    catch { return error(res, 400, 'bad-request', 'invalid request URL'); }
    if (!authenticated(req)) return error(res, 401, 'unauthorized', 'authentication required');
    if (closing) return error(res, 503, 'disposed', 'agent host is closing');
    if (url.pathname === '/' && (req.method === 'GET' || req.method === 'HEAD')) {
      send(res, 200, { name: 'dsh-go-agent-host', version: VERSION });
      return;
    }
    if (url.pathname === SERVICE_PATH) {
      if (req.method !== 'GET') return error(res, 405, 'method-not-allowed', 'managed by systemd');
      return send(res, 200, { v: 1, version: VERSION, build, startedAt, restarting: false,
        autostart: { supported: false, on: true }, privateHost: true });
    }
    if (!await routes.handle(req, res, url.pathname, url)) error(res, 404, 'not-found', 'no such route');
  }

  server.on('upgrade', (req, socket, head) => {
    const reject = status => socket.end(`HTTP/1.1 ${status}\r\nConnection: close\r\nContent-Length: 0\r\n\r\n`);
    let url;
    try { url = new URL(req.url, 'http://localhost'); }
    catch { return reject('400 Bad Request'); }
    if (!authenticated(req)) return reject('401 Unauthorized');
    if (req.headers.origin !== undefined && req.headers.origin !== `http://${req.headers.host}`) return reject('403 Forbidden');
    if (url.pathname !== AGENTS_CHANNEL_PATH) return reject('404 Not Found');
    routes.upgrade(req, socket, head);
  });

  const listen = async at => { server.listen(at, host); await once(server, 'listening'); };
  // The port of the host before this one, unless something else took it.
  if (port === 0 && lastPort > 0) await listen(lastPort).catch(() => listen(0));
  else await listen(port);

  const close = () => closing ??= (async () => {
    routes.dispose();
    const hiveStopped = webHive.close();
    const stopped = new Promise((resolve, reject) => server.close(failure => failure ? reject(failure) : resolve()));
    server.closeIdleConnections?.();
    const forceClose = setTimeout(() => server.closeAllConnections?.(), 250);
    forceClose.unref?.();
    try { await Promise.all([hub.dispose().finally(() => diagnosticLog.close()), stopped.finally(() => clearTimeout(forceClose)), hiveStopped]); }
    finally {
      await release?.();
    }
  })();

  const address = server.address();
  const hostname = host, local = host;
  try {
    release = await claimHost(dataRoot, { v: 1, url: `http://${local}:${address.port}`, token, pid: process.pid, version: VERSION, build, program: process.execPath });
    await webHive.start(hub);
  } catch (failure) {
    await close();
    throw failure;
  }
  return { url: `http://${hostname}:${address.port}`, close, hub };
}

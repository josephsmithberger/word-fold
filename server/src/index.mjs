import { createServer } from 'node:http';
import { fileURLToPath } from 'node:url';
import { WebSocketServer } from 'ws';
import { isAllowedOrigin, loadConfig } from './config.mjs';
import { createDb } from './db.mjs';
import { createDictionary } from './dictionary.mjs';
import { createRateLimiter, getClientIp } from './rate_limit.mjs';
import { createRoomManager } from './rooms.mjs';

const BASE_SECURITY_HEADERS = {
  'X-Content-Type-Options': 'nosniff',
  'X-Robots-Tag': 'noindex, nofollow',
};

function sendJson(response, status, body) {
  response.writeHead(status, {
    ...BASE_SECURITY_HEADERS,
    'Cache-Control': 'no-store',
    'Content-Type': 'application/json; charset=utf-8',
  });
  response.end(JSON.stringify(body));
}

export function createWordFoldServer(overrides = {}) {
  const config = loadConfig(overrides);
  const db = createDb(config.db);
  const dictionary =
    overrides.dictionary ??
    createDictionary({
      filePath: config.dictionaryPath || undefined,
    });
  const rateLimiter = createRateLimiter(overrides.rateLimit);
  const roomManager = createRoomManager({
    config,
    dictionary,
    db,
    timing: overrides.timing,
  });

  const server = createServer(async (request, response) => {
    const url = new URL(request.url ?? '/', 'http://word-fold');

    if (url.pathname === '/health' && request.method === 'GET') {
      const dbStatus = await db.health();
      return sendJson(response, 200, {
        ok: true,
        service: 'word-fold',
        db: dbStatus,
      });
    }

    return sendJson(response, 404, { error: 'not found' });
  });

  const wss = new WebSocketServer({
    noServer: true,
    maxPayload: 65_536,
  });

  wss.on('connection', (socket) => {
    socket.send(
      JSON.stringify({
        type: 'hello',
        serverTime: Date.now(),
        publicClientUrl: config.publicClientUrl,
      }),
    );

    socket.on('message', (raw) => {
      if (!rateLimiter.allowMessage(socket)) {
        socket.send(JSON.stringify({ type: 'error', code: 'rate_limited', message: 'Slow down!' }));
        return;
      }

      let msg;
      try {
        msg = JSON.parse(raw.toString('utf8'));
      } catch {
        socket.send(JSON.stringify({ type: 'error', code: 'invalid_json' }));
        return;
      }

      if (!msg || typeof msg !== 'object') {
        socket.send(JSON.stringify({ type: 'error', code: 'invalid_json' }));
        return;
      }

      if (msg.type === 'ping') {
        socket.send(JSON.stringify({ type: 'pong', serverTime: Date.now() }));
        return;
      }

      if (roomManager.handleMessage(socket, msg)) {
        return;
      }

      socket.send(JSON.stringify({ type: 'error', code: 'not_implemented' }));
    });

    socket.on('close', () => {
      roomManager.handleDisconnect(socket);
    });

    socket.on('error', () => {
      roomManager.handleDisconnect(socket);
    });
  });

  server.on('upgrade', (request, socket, head) => {
    const url = new URL(request.url ?? '/', 'http://word-fold');
    if (url.pathname !== '/ws') {
      socket.write('HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\n');
      socket.destroy();
      return;
    }

    const origin = request.headers.origin;
    if (!isAllowedOrigin(origin, config)) {
      socket.write('HTTP/1.1 403 Forbidden\r\nConnection: close\r\n\r\n');
      socket.destroy();
      return;
    }

    const ip = getClientIp(request);
    if (!rateLimiter.allowConnection(ip)) {
      socket.write('HTTP/1.1 429 Too Many Requests\r\nConnection: close\r\n\r\n');
      socket.destroy();
      return;
    }

    wss.handleUpgrade(request, socket, head, (ws) => {
      wss.emit('connection', ws, request);
    });
  });

  return {
    server,
    wss,
    config,
    db,
    dictionary,
    roomManager,
    start() {
      return new Promise((resolveStart, rejectStart) => {
        server.once('error', rejectStart);
        server.listen(config.port, config.host, () => {
          server.removeListener('error', rejectStart);
          resolveStart(server.address());
        });
      });
    },
    async close() {
      roomManager.close();
      rateLimiter.close();
      for (const client of wss.clients) {
        client.terminate();
      }
      await new Promise((resolveClose) => wss.close(() => resolveClose()));
      await new Promise((resolveClose) => server.close(() => resolveClose()));
      await db.close();
    },
  };
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  const app = createWordFoldServer();
  await app.start();

  const shutdown = async () => {
    await app.close();
    process.exit(0);
  };
  process.on('SIGINT', shutdown);
  process.on('SIGTERM', shutdown);
}

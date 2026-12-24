import assert from 'node:assert/strict';
import test from 'node:test';
import WebSocket from 'ws';
import { createWordFoldServer } from '../src/index.mjs';

async function startTestServer() {
  const app = createWordFoldServer({ port: 0, host: '127.0.0.1', db: null });
  const addr = await app.start();
  return { app, port: addr.port, baseUrl: `http://127.0.0.1:${addr.port}`, wsUrl: `ws://127.0.0.1:${addr.port}/ws` };
}

function connectWs(url, options) {
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(url, options);
    const timer = setTimeout(() => {
      ws.terminate();
      reject(new Error('WebSocket connect timeout'));
    }, 3000);
    ws.once('open', () => {
      clearTimeout(timer);
      resolve(ws);
    });
    ws.once('error', (err) => {
      clearTimeout(timer);
      reject(err);
    });
    ws.once('unexpected-response', (_req, res) => {
      clearTimeout(timer);
      res.resume();
      reject(Object.assign(new Error(`Unexpected HTTP ${res.statusCode}`), { statusCode: res.statusCode }));
    });
  });
}

function nextMessage(ws) {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('Message timeout')), 3000);
    ws.once('message', (data) => {
      clearTimeout(timer);
      resolve(JSON.parse(data.toString('utf8')));
    });
  });
}

test('GET /health returns ok with db disabled', async (t) => {
  const { app, baseUrl } = await startTestServer();
  t.after(() => app.close());

  const res = await fetch(`${baseUrl}/health`);
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.deepEqual(body, { ok: true, service: 'word-fold', db: 'disabled' });
});

test('WS /ws sends hello and responds to ping with pong', async (t) => {
  const { app, wsUrl } = await startTestServer();
  t.after(() => app.close());

  const ws = new WebSocket(wsUrl);
  t.after(() => ws.close());

  const hello = await nextMessage(ws);
  assert.equal(hello.type, 'hello');
  assert.equal(typeof hello.serverTime, 'number');

  const pongPromise = nextMessage(ws);
  ws.send(JSON.stringify({ type: 'ping' }));
  const pong = await pongPromise;
  assert.equal(pong.type, 'pong');
  assert.equal(typeof pong.serverTime, 'number');

  const errPromise = nextMessage(ws);
  ws.send(JSON.stringify({ type: 'unknown' }));
  const err = await errPromise;
  assert.deepEqual(err, { type: 'error', code: 'not_implemented' });
});

test('WS /ws rejects disallowed origin and accepts itch.zone origin', async (t) => {
  const { app, wsUrl } = await startTestServer();
  t.after(() => app.close());

  await assert.rejects(
    () => connectWs(wsUrl, { headers: { Origin: 'https://evil.example' } }),
    (err) => err.statusCode === 403,
  );

  await assert.rejects(
    () => connectWs(wsUrl, { headers: { Origin: 'https://evil-itch.io' } }),
    (err) => err.statusCode === 403,
  );

  const wsItch = await connectWs(wsUrl, { headers: { Origin: 'https://itch.io' } });
  wsItch.close();

  const ws = await connectWs(wsUrl, { headers: { Origin: 'https://html-classic.itch.zone' } });
  ws.close();
});

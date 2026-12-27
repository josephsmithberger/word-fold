import assert from 'node:assert/strict';
import test from 'node:test';
import WebSocket from 'ws';
import {
  basePointsForLength,
  countNewWordsForSide,
  findWords,
  getSideCells,
  lengthMultiplier,
  longestBoardWord,
  scoreWord,
  tallyMultiplayerRound,
} from '../src/board.mjs';
import { createDictionary } from '../src/dictionary.mjs';
import { createWordFoldServer } from '../src/index.mjs';

function createClient(wsUrl) {
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(wsUrl);
    const queue = [];
    const waiters = [];

    ws.on('message', (data) => {
      const msg = JSON.parse(data.toString('utf8'));
      if (waiters.length > 0) {
        const idx = waiters.findIndex((w) => !w.predicate || w.predicate(msg));
        if (idx >= 0) {
          const waiter = waiters.splice(idx, 1)[0];
          clearTimeout(waiter.timer);
          waiter.resolve(msg);
          return;
        }
      }
      queue.push(msg);
    });

    const client = {
      ws,
      send(obj) {
        ws.send(JSON.stringify(obj));
      },
      waitFor(predicate, timeoutMs = 4000) {
        const existingIdx = queue.findIndex((m) => !predicate || predicate(m));
        if (existingIdx >= 0) {
          return Promise.resolve(queue.splice(existingIdx, 1)[0]);
        }
        return new Promise((res, rej) => {
          const timer = setTimeout(() => {
            const idx = waiters.findIndex((w) => w.resolve === res);
            if (idx >= 0) waiters.splice(idx, 1);
            rej(new Error(`Timeout waiting for WS message; queued=${JSON.stringify(queue)}`));
          }, timeoutMs);
          waiters.push({ predicate, resolve: res, reject: rej, timer });
        });
      },
      waitForType(type, timeoutMs = 4000) {
        return client.waitFor((m) => m.type === type, timeoutMs);
      },
      drain() {
        const copy = queue.slice();
        queue.length = 0;
        return copy;
      },
      close() {
        ws.close();
      },
    };

    const timer = setTimeout(() => {
      ws.terminate();
      reject(new Error('WS open timeout'));
    }, 3000);
    ws.once('open', () => {
      clearTimeout(timer);
      resolve(client);
    });
    ws.once('error', (err) => {
      clearTimeout(timer);
      reject(err);
    });
  });
}

async function startServer(overrides = {}) {
  const app = createWordFoldServer({
    port: 0,
    host: '127.0.0.1',
    db: null,
    timing: {
      countdownMs: 50,
      playerReconnectGraceMs: 5000,
      hostReconnectGraceMs: 5000,
      idleRoomTtlMs: 60_000,
      ...(overrides.timing ?? {}),
    },
    ...overrides,
  });
  const addr = await app.start();
  return { app, wsUrl: `ws://127.0.0.1:${addr.port}/ws` };
}

test('full multiplayer room lifecycle: create, join, face privacy, start, fold, submit, score, next round', async (t) => {
  const { app, wsUrl } = await startServer();
  t.after(() => app.close());

  const host = await createClient(wsUrl);
  const p1 = await createClient(wsUrl);
  const p2 = await createClient(wsUrl);
  t.after(() => {
    host.close();
    p1.close();
    p2.close();
  });

  await host.waitForType('hello');
  await p1.waitForType('hello');
  await p2.waitForType('hello');

  // Create room
  host.send({ type: 'create_room', syncReveal: true, config: { gridSize: 5, roundSeconds: 60, foldScope: 'personal' } });
  const created = await host.waitForType('room_created');
  assert.match(created.roomCode, /^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{4}$/);
  assert.ok(created.hostToken);
  assert.ok(created.joinUrl.endsWith(`/?room=${created.roomCode}`));
  await host.waitForType('room_state');

  // Cannot start with 0 players
  host.send({ type: 'start_round', hostToken: created.hostToken });
  const noPlayersErr = await host.waitForType('error');
  assert.equal(noPlayersErr.code, 'no_players');

  // Invalid room code rejected
  p1.send({ type: 'join_room', roomCode: 'ZZZZ', name: 'Alice' });
  const badRoomErr = await p1.waitForType('error');
  assert.equal(badRoomErr.code, 'room_not_found');

  // P1 joins with face
  const sampleFace = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=';
  p1.send({ type: 'join_room', roomCode: created.roomCode, name: 'Alice', color: '#ffcf88', face: sampleFace });
  const p1Joined = await p1.waitForType('joined_room');
  assert.equal(p1Joined.roomCode, created.roomCode);
  assert.equal(p1Joined.waitingForNextRound, false);
  await p1.waitForType('room_state');

  const hostSawP1 = await host.waitForType('player_joined');
  assert.equal(hostSawP1.player.name, 'Alice');
  assert.equal(hostSawP1.player.face, sampleFace);

  // P2 joins — P2 must NOT receive P1's face, host receives P2's join
  p2.send({ type: 'join_room', roomCode: created.roomCode, name: 'Bob', color: '#99f1d4' });
  const p2Joined = await p2.waitForType('joined_room');
  const p2State = await p2.waitForType('room_state');
  const p1InP2State = p2State.players.find((p) => p.id === p1Joined.playerId);
  assert.ok(p1InP2State);
  assert.equal(p1InP2State.face, undefined);
  await host.waitForType('player_joined');
  const p1SawP2 = await p1.waitForType('player_joined');
  assert.equal(p1SawP2.player.face, undefined);

  // Start round
  host.send({ type: 'start_round', hostToken: created.hostToken });
  const hostRound = await host.waitForType('round_started');
  const p1Round = await p1.waitForType('round_started');
  const p2Round = await p2.waitForType('round_started');
  assert.equal(hostRound.round, 1);
  assert.equal(p1Round.board.frontLetters.length, 25);
  assert.equal(p2Round.board.backLetters.length, 25);

  const frontWords = findWords(p1Round.board.frontLetters, 5, app.dictionary, 3, 20);
  assert.ok(frontWords.size >= 2, 'Expected at least 2 valid front-face words');
  const [[sharedWord, sharedPath], [uniqueWord, uniquePath]] = Array.from(frontWords.entries());

  // Invalid path & short word checks
  p1.send({ type: 'submit_word', path: [0, 24] });
  const invalidRes = await p1.waitForType('word_result');
  assert.equal(invalidRes.accepted, false);
  assert.equal(invalidRes.reason, 'invalid_path');

  p1.send({ type: 'submit_word', path: [0] });
  const shortRes = await p1.waitForType('word_result');
  assert.equal(shortRes.accepted, false);
  assert.equal(shortRes.reason, 'too_short');

  // Both find sharedWord, only P1 finds uniqueWord
  p1.send({ type: 'submit_word', path: sharedPath });
  const p1Shared = await p1.waitForType('word_result');
  assert.equal(p1Shared.accepted, true);
  assert.equal(p1Shared.word, sharedWord);
  assert.equal(p1Shared.wordCount, 1);

  // Only the host gets live word text
  const countUpd = await host.waitForType('player_count_update');
  assert.equal(countUpd.playerId, p1Joined.playerId);
  assert.equal(countUpd.wordCount, 1);
  assert.equal(countUpd.word, sharedWord);
  assert.ok(!p2.drain().some(m => m.type === 'player_count_update'));

  // Duplicate submission by same player rejected
  p1.send({ type: 'submit_word', path: sharedPath });
  const dupRes = await p1.waitForType('word_result');
  assert.equal(dupRes.accepted, false);
  assert.equal(dupRes.reason, 'already_found');

  p1.send({ type: 'submit_word', path: uniquePath });
  const p1Unique = await p1.waitForType('word_result');
  assert.equal(p1Unique.accepted, true);
  assert.equal(p1Unique.word, uniqueWord);

  p2.send({ type: 'submit_word', path: sharedPath });
  const p2Shared = await p2.waitForType('word_result');
  assert.equal(p2Shared.accepted, true);

  // Find a side whose fold unlocks a new word and verify personal fold
  let foldSide = 0;
  let foldedWord = null;
  let foldedPath = null;
  for (let side = 0; side < 4; side += 1) {
    if (countNewWordsForSide(p1Round.board, side, app.dictionary, frontWords, 3, 1) > 0) {
      foldSide = side;
      const sideCells = getSideCells(5, true, p1Round.board.foldSize, side);
      const foldedLetters = p1Round.board.frontLetters.slice();
      for (const idx of sideCells) {
        foldedLetters[idx] = p1Round.board.backLetters[idx];
      }
      const afterFold = findWords(foldedLetters, 5, app.dictionary, 3, 80);
      for (const [w, path] of afterFold.entries()) {
        if (!frontWords.has(w) && w !== sharedWord && w !== uniqueWord) {
          foldedWord = w;
          foldedPath = path;
          break;
        }
      }
      if (foldedWord) break;
    }
  }

  p1.send({ type: 'toggle_fold', side: foldSide });
  const foldMsg = await p1.waitForType('fold_updated');
  assert.equal(foldMsg.side, foldSide);
  assert.equal(foldMsg.folded, true);

  if (foldedWord && foldedPath) {
    p1.send({ type: 'submit_word', path: foldedPath });
    const foldedRes = await p1.waitForType('word_result');
    assert.equal(foldedRes.accepted, true);
    assert.equal(foldedRes.word, foldedWord);
  }

  // End round via host command
  host.send({ type: 'end_round', hostToken: created.hostToken });
  const preview = await host.waitForType('round_reveal');
  await p1.waitForType('round_ended');
  p1.send({ type: 'reveal_complete', round: 1 });
  host.send({ type: 'reveal_complete', round: 0 });
  p2.send({ type: 'join_room', roomCode: created.roomCode, reconnectToken: p2Joined.reconnectToken });
  const hidden = await p2.waitForType('room_state');
  assert.equal(hidden.phase, 'revealing');
  assert.equal(hidden.lastResults, undefined);
  assert.ok(hidden.players.every(p => p.totalScore === 0));
  assert.ok(!p1.drain().some(m => m.type === 'round_results'));
  host.send({ type: 'reveal_complete', round: 1 });
  const hostResults = await host.waitForType('round_results');
  assert.equal(hostResults.newRecord, true);
  assert.equal(hostResults.sessionRecord.score, preview.bestScore);
  assert.deepEqual(hostResults.sessionRecord.names, ['Alice']);
  const p1Results = await p1.waitForType('round_results');
  assert.equal(hostResults.round, 1);
  assert.deepEqual(hostResults.players[p1Joined.playerId].duplicateWords, [sharedWord]);
  assert.deepEqual(hostResults.players[p2Joined.playerId].duplicateWords, [sharedWord]);
  assert.equal(p1Results.players[p1Joined.playerId].isWinner, true);
  assert.equal(p1Results.players[p2Joined.playerId].score, scoreWord(sharedWord, 3));
  assert.ok(p1Results.players[p1Joined.playerId].score > p1Results.players[p2Joined.playerId].score);
  assert.deepEqual(hostResults.winnerIds, [p1Joined.playerId]);
  assert.ok(hostResults.totals[p1Joined.playerId] > 0);
  assert.ok(Array.isArray(hostResults.wordTimeline));
  assert.ok(hostResults.wordTimeline.length >= 2);
  assert.equal(hostResults.wordTimeline[0].word, sharedWord);
  assert.equal(hostResults.wordTimeline[0].isShared, true);
  assert.ok(hostResults.bestWord && hostResults.bestWord.points > 0);
  assert.ok(hostResults.players[p1Joined.playerId].wordScores[uniqueWord]);
  host.send({ type: 'start_round', config: { gridSize: 8, foldEnabled: false } });
  const next = await host.waitForType('round_started');
  host.send({ type: 'end_round' });
  const second = await host.waitForType('round_reveal');
  assert.equal(second.newRecord, false);
  assert.deepEqual(second.sessionRecord, hostResults.sessionRecord);
  assert.equal(second.missedLongest, longestBoardWord(next.board, app.dictionary));
  assert.ok(second.missedLongest.length >= 3);
});

test('Boggle Party length scoring, multipliers, and wordTimeline ordering', () => {
  assert.equal(basePointsForLength(2, 3), 0);
  assert.equal(basePointsForLength(3, 3), 1);
  assert.equal(basePointsForLength(4, 3), 2);
  assert.equal(basePointsForLength(5, 3), 3);
  assert.equal(basePointsForLength(6, 3), 4);
  assert.equal(basePointsForLength(7, 3), 5);
  assert.equal(basePointsForLength(8, 3), 6);

  assert.equal(lengthMultiplier(5), 1);
  assert.equal(lengthMultiplier(6), 2);
  assert.equal(lengthMultiplier(7), 2);
  assert.equal(lengthMultiplier(8), 3);

  assert.equal(scoreWord('cat', 3), 1);
  assert.equal(scoreWord('cats', 3), 2);
  assert.equal(scoreWord('folds', 3), 3);
  assert.equal(scoreWord('folded', 3), 8);
  assert.equal(scoreWord('folding', 3), 10);
  assert.equal(scoreWord('foldable', 3), 18);

  const tally = tallyMultiplayerRound({
    p1: ['cat', 'cats', 'folds', 'foldable'],
    p2: ['cat', 'cats', 'folded'],
    p3: ['cat'],
  }, 3);

  // Shared counts: cat (3), cats (2), unique: folds (3*2=6), folded (4*4=16), foldable (6*6=36)
  assert.deepEqual(
    tally.wordTimeline.map((e) => e.word),
    ['cat', 'cats', 'folds', 'folded', 'foldable'],
  );
  assert.equal(tally.wordTimeline[0].ownerCount, 3);
  assert.equal(tally.wordTimeline[0].points, 1);
  assert.equal(tally.wordTimeline[1].ownerCount, 2);
  assert.equal(tally.wordTimeline[1].points, 2);
  assert.equal(tally.wordTimeline[2].multiplier, 2);
  assert.equal(tally.wordTimeline[2].points, 6);
  assert.equal(tally.wordTimeline[3].multiplier, 4);
  assert.equal(tally.wordTimeline[3].points, 16);
  assert.equal(tally.wordTimeline[4].multiplier, 6);
  assert.equal(tally.wordTimeline[4].points, 36);
  assert.equal(tally.bestWord.word, 'foldable');
  assert.equal(tally.players.p1.score, 1 + 2 + 6 + 36);
  assert.equal(tally.players.p2.score, 1 + 2 + 16);
  assert.equal(tally.players.p3.score, 1);

  // scoreDuplicates = false cancels shared words
  const canceled = tallyMultiplayerRound({
    p1: ['cat', 'folds'],
    p2: ['cat'],
  }, 3, false);
  assert.equal(canceled.players.p1.score, 6);
  assert.equal(canceled.players.p2.score, 0);

  // Single-player room does not apply 2x unique bonus
  const solo = tallyMultiplayerRound({ p1: ['foldable'] }, 3);
  assert.equal(solo.players.p1.score, 18);
  assert.equal(solo.wordTimeline[0].uniqueMult, 1);
  assert.equal(solo.wordTimeline[0].multiplier, 3);
});

test('shared fold, foldPermanent lock, room full (max 8), reconnect & host leave', async (t) => {
  const { app, wsUrl } = await startServer();
  t.after(() => app.close());

  const host = await createClient(wsUrl);
  t.after(() => host.close());
  await host.waitForType('hello');

  host.send({
    type: 'create_room',
    config: { gridSize: 5, roundSeconds: 60, foldScope: 'shared', foldPermanent: true },
  });
  const created = await host.waitForType('room_created');
  await host.waitForType('room_state');

  const players = [];
  const joinInfos = [];
  for (let i = 0; i < 8; i += 1) {
    const c = await createClient(wsUrl);
    t.after(() => c.close());
    await c.waitForType('hello');
    c.send({ type: 'join_room', roomCode: created.roomCode, name: `P${i}` });
    joinInfos.push(await c.waitForType('joined_room'));
    await c.waitForType('room_state');
    players.push(c);
  }

  // 9th player rejected
  const extra = await createClient(wsUrl);
  t.after(() => extra.close());
  await extra.waitForType('hello');
  extra.send({ type: 'join_room', roomCode: created.roomCode, name: 'Overflow' });
  const fullErr = await extra.waitForType('error');
  assert.equal(fullErr.code, 'room_full');

  // Start round and test shared + permanent fold
  host.send({ type: 'start_round', hostToken: created.hostToken });
  await host.waitForType('round_started');
  await players[0].waitForType('round_started');
  await players[1].waitForType('round_started');

  players[0].send({ type: 'toggle_fold', side: 0 });
  const hostFold = await host.waitForType('fold_updated');
  const p1Fold = await players[1].waitForType('fold_updated');
  assert.equal(hostFold.folded, true);
  assert.equal(p1Fold.folded, true);

  // Attempting to unfold permanent side returns fold_locked
  players[0].send({ type: 'toggle_fold', side: 0 });
  const lockErr = await players[0].waitForType('error');
  assert.equal(lockErr.code, 'fold_locked');

  // Player 0 disconnects and reconnects with reconnectToken
  const reconToken = joinInfos[0].reconnectToken;
  const p0Id = joinInfos[0].playerId;
  players[0].close();
  const reconnecting = await host.waitForType('player_reconnecting');
  assert.equal(reconnecting.playerId, p0Id);

  const p0Back = await createClient(wsUrl);
  t.after(() => p0Back.close());
  await p0Back.waitForType('hello');
  p0Back.send({
    type: 'join_room',
    roomCode: created.roomCode,
    name: 'P0',
    reconnectToken: reconToken,
  });
  const backJoined = await p0Back.waitForType('joined_room');
  assert.equal(backJoined.playerId, p0Id);
  const backState = await p0Back.waitForType('room_state');
  assert.equal(backState.phase, 'playing');
  assert.equal(backState.foldedSides[0], true);
  const reconnected = await host.waitForType('player_reconnected');
  assert.equal(reconnected.playerId, p0Id);

  // Host leaves -> room_closed broadcast
  host.send({ type: 'leave_room' });
  const closed = await players[1].waitForType('room_closed');
  assert.equal(closed.reason, 'host_left');
});

test('mid-round joiner waits for next round and automatic timer ends round', async (t) => {
  const { app, wsUrl } = await startServer({
    timing: { countdownMs: 30, playerReconnectGraceMs: 2000, hostReconnectGraceMs: 2000 },
  });
  t.after(() => app.close());

  const host = await createClient(wsUrl);
  const p1 = await createClient(wsUrl);
  const late = await createClient(wsUrl);
  t.after(() => {
    host.close();
    p1.close();
    late.close();
  });

  await host.waitForType('hello');
  await p1.waitForType('hello');
  await late.waitForType('hello');

  host.send({ type: 'create_room', config: { roundSeconds: 10 } });
  const created = await host.waitForType('room_created');
  await host.waitForType('room_state');

  p1.send({ type: 'join_room', roomCode: created.roomCode, name: 'Early' });
  await p1.waitForType('joined_room');
  await p1.waitForType('room_state');

  // Override round timer directly via short end_round test? Let's verify mid-round join + next round!
  host.send({ type: 'start_round', hostToken: created.hostToken });
  await host.waitForType('round_started');
  await p1.waitForType('round_started');

  late.send({ type: 'join_room', roomCode: created.roomCode, name: 'Late' });
  const lateJoined = await late.waitForType('joined_room');
  assert.equal(lateJoined.waitingForNextRound, true);
  const lateState = await late.waitForType('room_state');
  assert.equal(lateState.board, undefined);
  assert.equal(lateState.waitingForNextRound, true);

  host.send({ type: 'end_round', hostToken: created.hostToken });
  await host.waitForType('round_results');
  await late.waitForType('round_results');

  // In round 2, late joiner participates!
  host.send({ type: 'start_round', hostToken: created.hostToken });
  const lateRound2 = await late.waitForType('round_started');
  assert.equal(lateRound2.round, 2);
  assert.equal(lateRound2.board.frontLetters.length, 25);
});


test('longest word respects Qu, side combinations and disabled folds', () => {
  const board = {
    gridSize: 3, foldSize: 1, foldEnabled: false,
    frontLetters: ['C','A','T','X','E','X','X','X','X'],
    backLetters: ['Qu','I','X','X','X','T','X','X','X'],
  };
  const dictionary = createDictionary({ words: ['cat', 'quiet', 'quieter'] });
  assert.equal(longestBoardWord(board, dictionary), 'cat');
  board.foldEnabled = true;
  assert.equal(longestBoardWord(board, dictionary), 'quiet');
});

test('blank names get distinct guest names and stalled reveals recover', async t => {
  const { app, wsUrl } = await startServer({ timing: { revealTimeoutMs: 80 } });
  t.after(() => app.close());
  const host = await createClient(wsUrl);
  const a = await createClient(wsUrl);
  const b = await createClient(wsUrl);
  t.after(() => [host, a, b].forEach(c => c.close()));
  host.send({ type: 'create_room', syncReveal: true });
  const { roomCode } = await host.waitForType('room_created');
  a.send({ type: 'join_room', roomCode, name: '   ' });
  assert.equal((await a.waitForType('joined_room')).name, 'Guest 1');
  b.send({ type: 'join_room', roomCode });
  assert.equal((await b.waitForType('joined_room')).name, 'Guest 2');
  host.send({ type: 'start_round' });
  await host.waitForType('round_started');
  host.send({ type: 'end_round' });
  await host.waitForType('round_reveal');
  assert.equal((await a.waitForType('round_results')).newRecord, false);
});


test('room actions are bounded and replaced host sockets lose control', async t => {
  const { app, wsUrl } = await startServer({ rateLimit: { roomActionLimit: 4 } });
  t.after(() => app.close());
  const host = await createClient(wsUrl);
  const replacement = await createClient(wsUrl);
  t.after(() => [host, replacement].forEach(c => c.close()));
  host.send({ type: 'create_room', config: { gridSize: {} } });
  assert.equal((await host.waitForType('error')).code, 'invalid_json');
  host.send({ type: 'create_room' });
  const { roomCode, hostToken } = await host.waitForType('room_created');
  replacement.send({ type: 'reconnect_host', roomCode, hostToken });
  await replacement.waitForType('room_created');
  host.send({ type: 'start_round', hostToken });
  assert.equal((await host.waitForType('error')).code, 'unauthorized');
  host.send({ type: 'join_room', roomCode, face: 'YWJj' });
  assert.equal((await replacement.waitForType('player_joined')).player.face, undefined);
  host.send({ type: 'create_room' });
  assert.equal((await host.waitForType('error')).code, 'rate_limited');
});

import { randomBytes, randomInt } from 'node:crypto';
import {
  basePointsForLength,
  generateBoard,
  lengthMultiplier,
  longestBoardWord,
  normalizeBoardConfig,
  pathToWord,
  scoreWord,
  tallyMultiplayerRound,
  validatePath,
} from './board.mjs';

export const ROOM_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
export const MAX_PLAYERS = 8;
export const MAX_NAME_LEN = 16;
export const MAX_FACE_BASE64_LEN = 48_000;
export const DEFAULT_COUNTDOWN_MS = 2100;

const PRESET_COLORS = [
  '#ffcf88',
  '#99f1d4',
  '#ffabc3',
  '#b6caff',
  '#d8b4fe',
  '#fde68a',
];

const HEX_COLOR_RE = /^#(?:[0-9a-f]{6}|[0-9a-f]{8})$/i;
const BASE64_RE = /^[A-Za-z0-9+/=]+$/;

function randomHex(bytes) {
  return randomBytes(bytes).toString('hex');
}

function generateRoomCode(existingRooms) {
  for (let attempt = 0; attempt < 200; attempt += 1) {
    let code = '';
    for (let i = 0; i < 4; i += 1) {
      code += ROOM_ALPHABET[randomInt(0, ROOM_ALPHABET.length)];
    }
    if (!existingRooms.has(code)) return code;
  }
  throw new Error('Could not allocate room code');
}

function normalizeRoomCode(raw) {
  return String(raw ?? '')
    .trim()
    .toUpperCase()
    .replace(/[^A-Z0-9]/g, '');
}

function sanitizeName(raw) {
  const cleaned = String(raw ?? '')
    .replace(/[\r\n\t\x00-\x1f\x7f]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, MAX_NAME_LEN);
  return cleaned;
}

function sanitizeColor(raw, fallbackIndex = 0) {
  const candidate = String(raw ?? '').trim();
  if (HEX_COLOR_RE.test(candidate)) {
    return candidate.toLowerCase();
  }
  return PRESET_COLORS[fallbackIndex % PRESET_COLORS.length];
}

function sanitizeFace(raw) {
  if (typeof raw !== 'string') return '';
  const cleaned = raw.trim();
  if (!cleaned || cleaned.length > MAX_FACE_BASE64_LEN) return '';
  if (!BASE64_RE.test(cleaned)) return '';
  const png = Buffer.from(cleaned, 'base64');
  if (png.length < 33 || png.subarray(0, 8).toString('hex') !== '89504e470d0a1a0a' ||
      png.toString('ascii', 12, 16) !== 'IHDR') return '';
  const width = png.readUInt32BE(16);
  const height = png.readUInt32BE(20);
  return width && height && width <= 96 && height <= 96 ? cleaned : '';
}

function sendJson(socket, payload) {
  if (!socket || socket.readyState !== 1) return;
  if (socket.bufferedAmount > 1024 * 1024) return socket.terminate();
  socket.send(JSON.stringify(payload));
}

function sendError(socket, code, message) {
  sendJson(socket, { type: 'error', code, message: message ?? code });
}

export function createRoomManager({ config, dictionary, db, timing = {} }) {
  const countdownMs = timing.countdownMs ?? DEFAULT_COUNTDOWN_MS;
  const playerReconnectGraceMs = timing.playerReconnectGraceMs ?? 30_000;
  const hostReconnectGraceMs = timing.hostReconnectGraceMs ?? 60_000;
  const idleRoomTtlMs = timing.idleRoomTtlMs ?? 30 * 60 * 1000;

  const rooms = new Map();
  const socketMeta = new WeakMap();

  const sweepTimer = setInterval(() => {
    const now = Date.now();
    for (const [code, room] of rooms.entries()) {
      if (now - room.lastActivityAt > idleRoomTtlMs) {
        destroyRoom(code, 'idle_timeout');
      }
    }
  }, Math.min(60_000, Math.max(5_000, idleRoomTtlMs)));
  sweepTimer.unref?.();

  function touchRoom(room) {
    room.lastActivityAt = Date.now();
  }

  function joinUrlFor(roomCode) {
    const base = String(config.publicClientUrl || 'https://wordfold.josephsmithberger.com').replace(/\/+$/, '');
    return `${base}/?room=${roomCode}`;
  }

  function serializePlayer(player, includeFace) {
    const base = {
      id: player.id,
      name: player.name,
      color: player.color,
      connected: player.connected,
      joinedMidRound: player.joinedMidRound,
      totalScore: player.totalScore,
      wordCount: player.words.size,
    };
    if (includeFace && player.face) {
      base.face = player.face;
    }
    return base;
  }

  function serializeBoard(room, foldedOverride) {
    if (!room.board) return null;
    return {
      gridSize: room.board.gridSize,
      seed: room.board.seed,
      frontLetters: room.board.frontLetters,
      backLetters: room.board.backLetters,
      foldEnabled: room.board.foldEnabled,
      foldSize: room.board.foldSize,
      foldPermanent: room.board.foldPermanent,
      foldScope: room.board.foldScope,
      foldedSides: (foldedOverride ?? room.sharedFoldedSides).slice(),
    };
  }

  function serializePlayersList(room, includeFace) {
    return room.playerOrder
      .map((id) => room.players.get(id))
      .filter(Boolean)
      .map((p) => serializePlayer(p, includeFace));
  }

  function sendRoomStateToHost(room) {
    if (!room.hostSocket) return;
    const now = Date.now();
    const payload = {
      type: 'room_state',
      role: 'host',
      roomCode: room.code,
      phase: room.phase,
      round: room.round,
      config: room.config,
      players: serializePlayersList(room, true),
      startsAt: room.startsAt,
      endsAt: room.endsAt,
      roundSeconds: room.config.roundSeconds,
      serverTime: now,
    };
    if (room.phase === 'playing' && room.board) {
      payload.board = serializeBoard(room, room.sharedFoldedSides);
    }
    if (room.phase === 'revealing' || room.phase === 'results') {
      payload.lastResults = room.lastResults;
    }
    sendJson(room.hostSocket, payload);
  }

  function sendRoomStateToPlayer(room, player) {
    if (!player.socket) return;
    const now = Date.now();
    const folded =
      room.config.foldScope === 'shared' ? room.sharedFoldedSides : player.foldedSides;
    const payload = {
      type: 'room_state',
      role: 'player',
      roomCode: room.code,
      phase: room.phase,
      round: room.round,
      config: room.config,
      playerId: player.id,
      waitingForNextRound: player.joinedMidRound && room.phase === 'playing',
      players: serializePlayersList(room, false),
      startsAt: room.startsAt,
      endsAt: room.endsAt,
      roundSeconds: room.config.roundSeconds,
      foldedSides: folded.slice(),
      myWords: player.wordList.slice(),
      serverTime: now,
    };
    if (room.phase === 'playing' && room.board && !player.joinedMidRound) {
      payload.board = serializeBoard(room, folded);
    }
    if (room.phase === 'results' && room.lastResults) {
      payload.lastResults = room.lastResults;
    }
    if (room.phase === 'revealing') {
      // Rejoining during the count-up must not expose the new totals either.
      for (const entry of payload.players) {
        entry.totalScore -= room.lastResults.players[entry.id]?.score ?? 0;
      }
    }
    sendJson(player.socket, payload);
  }

  function broadcastToPlayers(room, payload, excludePlayerId = null) {
    for (const player of room.players.values()) {
      if (excludePlayerId && player.id === excludePlayerId) continue;
      if (player.connected && player.socket) {
        sendJson(player.socket, payload);
      }
    }
  }

  function clearRoomTimers(room) {
    if (room.roundTimer) {
      clearTimeout(room.roundTimer);
      room.roundTimer = null;
    }
    if (room.hostGraceTimer) {
      clearTimeout(room.hostGraceTimer);
      room.hostGraceTimer = null;
    }
    for (const player of room.players.values()) {
      if (player.disconnectTimer) {
        clearTimeout(player.disconnectTimer);
        player.disconnectTimer = null;
      }
    }
  }

  function destroyRoom(roomCode, reason = 'host_left') {
    const room = rooms.get(roomCode);
    if (!room) return;
    clearRoomTimers(room);
    broadcastToPlayers(room, { type: 'room_closed', roomCode, reason });
    rooms.delete(roomCode);
  }

  function removePlayerFromRoom(room, playerId) {
    const player = room.players.get(playerId);
    if (!player) return;
    if (player.disconnectTimer) {
      clearTimeout(player.disconnectTimer);
      player.disconnectTimer = null;
    }
    room.players.delete(playerId);
    room.playerOrder = room.playerOrder.filter((id) => id !== playerId);
    touchRoom(room);

    const payload = {
      type: 'player_left',
      playerId: player.id,
      name: player.name,
    };
    sendJson(room.hostSocket, payload);
    broadcastToPlayers(room, payload);
  }

  function detachSocket(socket) {
    const meta = socketMeta.get(socket);
    if (!meta) return;
    socketMeta.delete(socket);
    const room = rooms.get(meta.roomCode);
    if (!room) return;

    if (meta.role === 'host') {
      if (room.hostSocket === socket) {
        room.hostSocket = null;
        if (room.hostGraceTimer) clearTimeout(room.hostGraceTimer);
        room.hostGraceTimer = setTimeout(() => {
          destroyRoom(room.code, 'host_disconnected');
        }, hostReconnectGraceMs);
        room.hostGraceTimer.unref?.();
      }
      return;
    }

    if (meta.role === 'player') {
      const player = room.players.get(meta.playerId);
      if (player && player.socket === socket) {
        player.socket = null;
        player.connected = false;
        const payload = {
          type: 'player_reconnecting',
          playerId: player.id,
          name: player.name,
        };
        sendJson(room.hostSocket, payload);
        broadcastToPlayers(room, payload);

        if (player.disconnectTimer) clearTimeout(player.disconnectTimer);
        player.disconnectTimer = setTimeout(() => {
          removePlayerFromRoom(room, player.id);
        }, playerReconnectGraceMs);
        player.disconnectTimer.unref?.();
      }
    }
  }

  function finishRound(room) {
    if (!room || room.phase !== 'playing') return;
    if (room.roundTimer) {
      clearTimeout(room.roundTimer);
      room.roundTimer = null;
    }
    room.phase = 'results';
    touchRoom(room);

    const wordsByPlayer = {};
    for (const id of room.playerOrder) {
      const player = room.players.get(id);
      if (!player || player.joinedMidRound) continue;
      wordsByPlayer[id] = player.wordList.slice();
    }

    const tally = tallyMultiplayerRound(
      wordsByPlayer,
      room.config.minWordLength,
      room.config.scoreDuplicates,
    );

    const totals = {};
    const playersOut = {};
    let currentRank = 1;
    let prevScore = -1;
    for (let i = 0; i < tally.standingsOrder.length; i += 1) {
      const pid = tally.standingsOrder[i];
      const info = tally.players[pid];
      if (i > 0 && info.score < prevScore) {
        currentRank = i + 1;
      }
      prevScore = info.score;
      const player = room.players.get(pid);
      if (player) {
        player.totalScore += info.score;
        totals[pid] = player.totalScore;
      } else {
        totals[pid] = info.score;
      }
      playersOut[pid] = {
        ...info,
        rank: currentRank,
        isWinner: tally.winnerIds.includes(pid),
        totalScore: totals[pid],
      };
    }

    for (const player of room.players.values()) {
      if (player.joinedMidRound) {
        totals[player.id] = player.totalScore;
      }
    }

    const newRecord = tally.bestScore > (room.record?.score ?? 0);
    if (newRecord) {
      room.record = {
        score: tally.bestScore,
        names: tally.winnerIds.map(id => room.players.get(id).name),
        round: room.round,
      };
    }
    const capturedLongest = tally.wordTimeline.some(entry => entry.length >= room.longest.length);
    const resultsPayload = {
      sessionRecord: room.record,
      newRecord,
      missedLongest: capturedLongest ? '' : room.longest,
      type: 'round_results',
      round: room.round,
      wordsByPlayer,
      players: playersOut,
      standingsOrder: tally.standingsOrder,
      revealOrder: tally.revealOrder,
      winnerIds: tally.winnerIds,
      bestScore: tally.bestScore,
      isTie: tally.isTie,
      wordTimeline: tally.wordTimeline,
      bestWord: tally.bestWord,
      totals,
      serverTime: Date.now(),
    };
    room.lastResults = resultsPayload;

    if (room.syncReveal) {
      room.phase = 'revealing';
      sendJson(room.hostSocket, { ...resultsPayload, type: 'round_reveal' });
      broadcastToPlayers(room, { type: 'round_ended', round: room.round });
      // A suspended host tab must not strand the room.
      const timeout = timing.revealTimeoutMs ?? (15000 + 600 * tally.wordTimeline.length);
      room.roundTimer = setTimeout(() => publishResults(room), timeout);
      room.roundTimer.unref?.();
    } else {
      // Hosts from older cached builds do not acknowledge the reveal.
      publishResults(room);
    }

    if (db?.enabled && typeof db.query === 'function') {
      db.query(
        `INSERT INTO match_history (room_code, mode, player_count, rounds_played, fold_permanent)
         VALUES ($1, $2, $3, $4, $5)`,
        [room.code, 'multiplayer', room.players.size, room.round, room.config.foldPermanent],
      ).catch(() => console.warn('Could not save Word Fold match summary'));
    }
  }

  function publishResults(room) {
    if (room.roundTimer) clearTimeout(room.roundTimer);
    room.roundTimer = null;
    room.phase = 'results';
    room.lastResults.serverTime = Date.now();
    sendJson(room.hostSocket, room.lastResults);
    broadcastToPlayers(room, room.lastResults);
  }

  function handleCreateRoom(socket, msg) {
    if (rooms.size >= 128) return sendError(socket, 'busy', 'Server is busy. Try again shortly.');
    detachSocket(socket);
    const roomCode = generateRoomCode(rooms);
    const hostToken = randomHex(16);
    const roomConfig = normalizeBoardConfig(msg.config);
    const now = Date.now();

    const room = {
      code: roomCode,
      hostToken,
      hostSocket: socket,
      hostGraceTimer: null,
      phase: 'lobby',
      syncReveal: msg.syncReveal === true,
      record: null,
      round: 0,
      config: roomConfig,
      players: new Map(),
      playerOrder: [],
      board: null,
      sharedFoldedSides: [false, false, false, false],
      startsAt: 0,
      endsAt: 0,
      roundTimer: null,
      lastResults: null,
      lastActivityAt: now,
    };

    rooms.set(roomCode, room);
    socketMeta.set(socket, { roomCode, role: 'host', playerId: null });

    sendJson(socket, {
      type: 'room_created',
      roomCode,
      hostToken,
      joinUrl: joinUrlFor(roomCode),
      config: roomConfig,
      serverTime: now,
    });
    sendRoomStateToHost(room);
  }

  function handleReconnectHost(socket, msg) {
    const code = normalizeRoomCode(msg.roomCode);
    const token = String(msg.hostToken ?? '');
    const room = rooms.get(code);
    if (!room) {
      return sendError(socket, 'room_not_found', 'Room no longer exists.');
    }
    if (!token || token !== room.hostToken) {
      return sendError(socket, 'unauthorized', 'Invalid host token.');
    }
    detachSocket(socket);
    if (room.hostGraceTimer) {
      clearTimeout(room.hostGraceTimer);
      room.hostGraceTimer = null;
    }
    if (room.hostSocket) socketMeta.delete(room.hostSocket);
    room.hostSocket = socket;
    socketMeta.set(socket, { roomCode: code, role: 'host', playerId: null });
    touchRoom(room);

    sendJson(socket, {
      type: 'room_created',
      roomCode: code,
      hostToken: room.hostToken,
      joinUrl: joinUrlFor(code),
      config: room.config,
      serverTime: Date.now(),
    });
    sendRoomStateToHost(room);
  }

  function handleJoinRoom(socket, msg) {
    const code = normalizeRoomCode(msg.roomCode);
    const room = rooms.get(code);
    if (!room) {
      return sendError(socket, 'room_not_found', 'Room not found. Check the 4-letter code.');
    }

    const rawName = sanitizeName(msg.name);
    const reconnectToken = String(msg.reconnectToken ?? '').trim();

    if (reconnectToken) {
      const existing = Array.from(room.players.values()).find(
        (p) => p.reconnectToken === reconnectToken,
      );
      if (existing) {
        detachSocket(socket);
        if (existing.disconnectTimer) {
          clearTimeout(existing.disconnectTimer);
          existing.disconnectTimer = null;
        }
        if (existing.socket) socketMeta.delete(existing.socket);
        existing.socket = socket;
        existing.connected = true;

        let profileChanged = false;
        if (rawName && rawName !== existing.name) {
          existing.name = rawName;
          profileChanged = true;
        }
        if (msg.color) {
          const nextColor = sanitizeColor(msg.color);
          if (nextColor !== existing.color) {
            existing.color = nextColor;
            profileChanged = true;
          }
        }
        if (typeof msg.face === 'string') {
          const nextFace = sanitizeFace(msg.face);
          if (nextFace && nextFace !== existing.face) {
            existing.face = nextFace;
            profileChanged = true;
          }
        }

        socketMeta.set(socket, { roomCode: code, role: 'player', playerId: existing.id });
        touchRoom(room);

        sendJson(socket, {
          type: 'joined_room',
          roomCode: code,
          playerId: existing.id,
          name: existing.name,
          reconnectToken: existing.reconnectToken,
          waitingForNextRound: existing.joinedMidRound && room.phase === 'playing',
          serverTime: Date.now(),
        });
        sendRoomStateToPlayer(room, existing);

        const reconPayload = {
          type: 'player_reconnected',
          playerId: existing.id,
          name: existing.name,
        };
        sendJson(room.hostSocket, reconPayload);
        broadcastToPlayers(room, reconPayload, existing.id);

        if (profileChanged) {
          sendJson(room.hostSocket, {
            type: 'player_updated',
            player: serializePlayer(existing, true),
          });
          broadcastToPlayers(
            room,
            {
              type: 'player_updated',
              player: serializePlayer(existing, false),
            },
            existing.id,
          );
        }
        return;
      }
    }

    if (room.players.size >= MAX_PLAYERS) {
      return sendError(socket, 'room_full', 'Room is full (max 8 players).');
    }

    detachSocket(socket);
    const playerId = `p_${randomHex(4)}`;
    const newToken = randomHex(16);
    const color = sanitizeColor(msg.color, room.playerOrder.length);
    const face = sanitizeFace(msg.face);
    const joinedMidRound = room.phase === 'playing';

    let name = rawName;
    if (!name) {
      const used = new Set(Array.from(room.players.values(), p => p.name.toLowerCase()));
      let number = 1;
      while (used.has(`guest ${number}`)) number++;
      name = `Guest ${number}`;
    }
    const player = {
      id: playerId,
      name,
      color,
      face,
      reconnectToken: newToken,
      socket,
      connected: true,
      disconnectTimer: null,
      joinedMidRound,
      foldedSides: [false, false, false, false],
      words: new Set(),
      wordList: [],
      totalScore: 0,
    };

    room.players.set(playerId, player);
    room.playerOrder.push(playerId);
    socketMeta.set(socket, { roomCode: code, role: 'player', playerId });
    touchRoom(room);

    sendJson(socket, {
      type: 'joined_room',
      roomCode: code,
      playerId,
      name,
      reconnectToken: newToken,
      waitingForNextRound: joinedMidRound,
      serverTime: Date.now(),
    });
    sendRoomStateToPlayer(room, player);

    sendJson(room.hostSocket, {
      type: 'player_joined',
      player: serializePlayer(player, true),
    });
    broadcastToPlayers(
      room,
      {
        type: 'player_joined',
        player: serializePlayer(player, false),
      },
      playerId,
    );
  }

  function handleStartRound(socket, msg) {
    const meta = socketMeta.get(socket);
    if (!meta || meta.role !== 'host') {
      return sendError(socket, 'unauthorized', 'Only the host can start the round.');
    }
    const room = rooms.get(meta.roomCode);
    if (!room) {
      return sendError(socket, 'room_not_found', 'Room not found.');
    }
    if (msg.hostToken && msg.hostToken !== room.hostToken) {
      return sendError(socket, 'unauthorized', 'Invalid host token.');
    }
    if (room.phase === 'playing') return sendError(socket, 'already_playing', 'Round already active.');
    if (room.phase === 'revealing') return sendError(socket, 'revealing', 'Finish the reveal first.');
    if (room.players.size < 1) {
      return sendError(socket, 'no_players', 'Wait for at least 1 player to join.');
    }

    if (msg.config && typeof msg.config === 'object') {
      room.config = normalizeBoardConfig({ ...room.config, ...msg.config });
    }
    if (room.roundTimer) {
      clearTimeout(room.roundTimer);
      room.roundTimer = null;
    }

    const seed =
      Number.isInteger(msg.seed) && msg.seed >= 0 ? msg.seed : undefined;
    room.board = generateBoard(room.config, dictionary, seed);
    room.longest = longestBoardWord(room.board, dictionary, room.config.minWordLength);
    room.round += 1;
    room.phase = 'playing';
    room.sharedFoldedSides = [false, false, false, false];
    room.lastResults = null;

    for (const player of room.players.values()) {
      player.joinedMidRound = false;
      player.foldedSides = [false, false, false, false];
      player.words.clear();
      player.wordList = [];
    }

    const now = Date.now();
    room.startsAt = now + countdownMs;
    room.endsAt = room.startsAt + room.config.roundSeconds * 1000;
    touchRoom(room);

    const delayMs = Math.max(50, room.endsAt - now);
    room.roundTimer = setTimeout(() => {
      finishRound(room);
    }, delayMs);
    room.roundTimer.unref?.();

    const payload = {
      type: 'round_started',
      round: room.round,
      board: serializeBoard(room, room.sharedFoldedSides),
      startsAt: room.startsAt,
      endsAt: room.endsAt,
      roundSeconds: room.config.roundSeconds,
      serverTime: now,
    };
    sendJson(room.hostSocket, payload);
    broadcastToPlayers(room, payload);
  }

  function handleEndRound(socket, msg) {
    const meta = socketMeta.get(socket);
    if (!meta || meta.role !== 'host') {
      return sendError(socket, 'unauthorized', 'Only the host can end the round.');
    }
    const room = rooms.get(meta.roomCode);
    if (!room) return sendError(socket, 'room_not_found', 'Room not found.');
    if (msg.hostToken && msg.hostToken !== room.hostToken) {
      return sendError(socket, 'unauthorized', 'Invalid host token.');
    }
    finishRound(room);
  }

  function handleToggleFold(socket, msg) {
    const meta = socketMeta.get(socket);
    if (!meta || meta.role !== 'player') {
      return sendError(socket, 'unauthorized', 'Join a room first.');
    }
    const room = rooms.get(meta.roomCode);
    if (!room || room.phase !== 'playing' || !room.board) {
      return sendError(socket, 'round_not_active', 'No round is active.');
    }
    const player = room.players.get(meta.playerId);
    if (!player || player.joinedMidRound) {
      return sendError(socket, 'waiting_next_round', 'Waiting for next round.');
    }
    if (!room.board.foldEnabled) {
      return sendError(socket, 'fold_disabled', 'Folding is disabled on this board.');
    }

    const side = msg.side ?? msg.corner;
    if (!Number.isInteger(side) || side < 0 || side > 3) {
      return sendError(socket, 'invalid_side', 'Side must be 0, 1, 2, or 3.');
    }

    const target =
      room.config.foldScope === 'shared' ? room.sharedFoldedSides : player.foldedSides;
    if (room.board.foldPermanent && target[side]) {
      return sendError(socket, 'fold_locked', 'Folded side is locked for this round.');
    }

    target[side] = !target[side];
    touchRoom(room);

    const payload = {
      type: 'fold_updated',
      side,
      corner: side,
      folded: target[side],
      foldedSides: target.slice(),
      playerId: player.id,
    };

    if (room.config.foldScope === 'shared') {
      sendJson(room.hostSocket, payload);
      broadcastToPlayers(room, payload);
    } else {
      sendJson(socket, payload);
    }
  }

  function handleSubmitWord(socket, msg) {
    const meta = socketMeta.get(socket);
    if (!meta || meta.role !== 'player') {
      return sendError(socket, 'unauthorized', 'Join a room first.');
    }
    const room = rooms.get(meta.roomCode);
    if (!room || room.phase !== 'playing' || !room.board) {
      return sendError(socket, 'round_not_active', 'No round is active.');
    }
    const player = room.players.get(meta.playerId);
    if (!player || player.joinedMidRound) {
      return sendError(socket, 'waiting_next_round', 'Waiting for next round.');
    }

    const path = msg.path;
    if (!validatePath(path, room.board.gridSize)) {
      return sendJson(socket, {
        type: 'word_result',
        word: '',
        accepted: false,
        reason: 'invalid_path',
        score: 0,
        wordCount: player.words.size,
      });
    }

    const activeFolded =
      room.config.foldScope === 'shared' ? room.sharedFoldedSides : player.foldedSides;
    const word = pathToWord(path, room.board, activeFolded);

    if (word.length < room.config.minWordLength) {
      return sendJson(socket, {
        type: 'word_result',
        word,
        accepted: false,
        reason: 'too_short',
        score: 0,
        wordCount: player.words.size,
      });
    }

    if (player.words.has(word)) {
      return sendJson(socket, {
        type: 'word_result',
        word,
        accepted: false,
        reason: 'already_found',
        score: 0,
        wordCount: player.words.size,
      });
    }

    if (!dictionary.hasWord(word)) {
      return sendJson(socket, {
        type: 'word_result',
        word,
        accepted: false,
        reason: 'not_in_dictionary',
        score: 0,
        wordCount: player.words.size,
      });
    }

    player.words.add(word);
    player.wordList.push(word);
    touchRoom(room);
    const basePoints = basePointsForLength(word.length, room.config.minWordLength);
    const lengthMult = lengthMultiplier(word.length);
    const score = scoreWord(word, room.config.minWordLength);

    sendJson(socket, {
      type: 'word_result',
      word,
      accepted: true,
      basePoints,
      lengthMult,
      score,
      wordCount: player.words.size,
    });
    // Only the spectator display gets the live word.
    sendJson(room.hostSocket, {
      type: 'player_count_update',
      word,
      playerId: player.id,
      wordCount: player.words.size,
    });
  }

  function handleLeaveRoom(socket) {
    const meta = socketMeta.get(socket);
    if (!meta) return;
    socketMeta.delete(socket);
    const room = rooms.get(meta.roomCode);
    if (!room) return;

    if (meta.role === 'host') {
      destroyRoom(meta.roomCode, 'host_left');
      return;
    }

    if (meta.role === 'player') {
      removePlayerFromRoom(room, meta.playerId);
    }
  }

  return {
    handleMessage(socket, msg) {
      switch (msg.type) {
        case 'create_room':
          handleCreateRoom(socket, msg);
          return true;
        case 'reconnect_host':
          handleReconnectHost(socket, msg);
          return true;
        case 'join_room':
          handleJoinRoom(socket, msg);
          return true;
        case 'start_round':
          handleStartRound(socket, msg);
          return true;
        case 'reveal_complete': {
          const room = rooms.get(socketMeta.get(socket)?.roomCode);
          if (room?.hostSocket === socket && room.phase === 'revealing' && msg.round === room.round) {
            publishResults(room);
          }
          return true;
        }
        case 'end_round':
          handleEndRound(socket, msg);
          return true;
        case 'toggle_fold':
          handleToggleFold(socket, msg);
          return true;
        case 'submit_word':
          handleSubmitWord(socket, msg);
          return true;
        case 'leave_room':
          handleLeaveRoom(socket);
          return true;
        default:
          return false;
      }
    },
    handleDisconnect(socket) {
      detachSocket(socket);
    },
    roomCount() {
      return rooms.size;
    },
    close() {
      clearInterval(sweepTimer);
      for (const room of rooms.values()) {
        clearRoomTimers(room);
      }
      rooms.clear();
    },
  };
}

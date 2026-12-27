export const SIDE_TOP = 0;
export const SIDE_RIGHT = 1;
export const SIDE_BOTTOM = 2;
export const SIDE_LEFT = 3;

export const MAX_GENERATION_ATTEMPTS = 12;

export const DICE_5X5 = [
  'AAAFRS', 'AAEEEE', 'AAFIRS', 'ADENNN', 'AEEEEM',
  'AEEGMU', 'AEGMNN', 'AFIRSY', 'BJKQXZ', 'CCNSTW',
  'CEIILT', 'CEILPT', 'CEIPST', 'DHHLOR', 'DHHNOT',
  'DHLNOR', 'EIIITT', 'EMOTTT', 'ENSSSU', 'FIPRSY',
  'GORRVW', 'IPSSYY', 'NOOTUW', 'OOOTTU', 'TVWWRY',
];

function createRng(seed) {
  let a = seed >>> 0;
  return () => {
    a |= 0;
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function randInt(rng, min, max) {
  return min + Math.floor(rng() * (max - min + 1));
}

function clampInt(value, min, max, fallback) {
  const num = Number(value);
  if (!Number.isFinite(num)) return fallback;
  return Math.max(min, Math.min(max, Math.round(num)));
}

function parseBool(value, fallback) {
  if (typeof value === 'boolean') return value;
  return fallback;
}

export function formatFace(ch) {
  return ch === 'Q' ? 'Qu' : ch;
}

function shuffleStrings(arr, rng) {
  for (let i = arr.length - 1; i > 0; i -= 1) {
    const j = randInt(rng, 0, i);
    const tmp = arr[i];
    arr[i] = arr[j];
    arr[j] = tmp;
  }
}

function buildDicePool(cellCount, rng) {
  const pool = [];
  const baseCount = DICE_5X5.length;
  const fullCopies = Math.floor(cellCount / baseCount);
  const remainder = cellCount % baseCount;

  for (let c = 0; c < fullCopies; c += 1) {
    for (const die of DICE_5X5) {
      pool.push(die);
    }
  }

  if (remainder > 0) {
    const extra = [...DICE_5X5];
    shuffleStrings(extra, rng);
    for (let i = 0; i < remainder; i += 1) {
      pool.push(extra[i]);
    }
  }

  shuffleStrings(pool, rng);
  return pool;
}

function minBaseWords(gridSize) {
  if (gridSize === 5) return 50;
  if (gridSize === 6) return 65;
  if (gridSize === 7) return 75;
  return 85;
}

export function normalizeBoardConfig(raw = {}) {
  const input = raw && typeof raw === 'object' ? raw : {};
  const scopeRaw = String(input.foldScope ?? input.fold_scope ?? 'personal').toLowerCase();
  const foldScope = scopeRaw === 'shared' ? 'shared' : 'personal';

  return {
    gridSize: clampInt(input.gridSize ?? input.grid_size, 5, 8, 5),
    roundSeconds: clampInt(input.roundSeconds ?? input.round_seconds, 10, 300, 90),
    minWordLength: clampInt(input.minWordLength ?? input.min_word_length, 3, 5, 3),
    foldEnabled: parseBool(input.foldEnabled ?? input.fold_enabled, true),
    foldPermanent: parseBool(input.foldPermanent ?? input.fold_permanent, false),
    foldScope,
    foldSize: clampInt(input.foldSize ?? input.fold_size, 1, 3, 1),
    scoreDuplicates: parseBool(input.scoreDuplicates ?? input.score_duplicates, true),
  };
}

export function getSideCells(gridSize, foldEnabled, foldSize, side) {
  const cells = [];
  if (!foldEnabled || side < 0 || side >= 4) return cells;
  const fs = Math.max(1, Math.min(foldSize, Math.max(1, Math.floor(gridSize / 2))));
  if (side === SIDE_TOP) {
    for (let y = 0; y < fs; y += 1) {
      for (let x = 0; x < gridSize; x += 1) {
        cells.push(y * gridSize + x);
      }
    }
  } else if (side === SIDE_RIGHT) {
    for (let y = 0; y < gridSize; y += 1) {
      for (let x = gridSize - fs; x < gridSize; x += 1) {
        cells.push(y * gridSize + x);
      }
    }
  } else if (side === SIDE_BOTTOM) {
    for (let y = gridSize - fs; y < gridSize; y += 1) {
      for (let x = 0; x < gridSize; x += 1) {
        cells.push(y * gridSize + x);
      }
    }
  } else if (side === SIDE_LEFT) {
    for (let y = 0; y < gridSize; y += 1) {
      for (let x = 0; x < fs; x += 1) {
        cells.push(y * gridSize + x);
      }
    }
  }
  return cells;
}

export function getCellSides(gridSize, foldEnabled, foldSize, cellIndex) {
  const sides = [];
  const count = gridSize * gridSize;
  if (!foldEnabled || cellIndex < 0 || cellIndex >= count) return sides;
  const x = cellIndex % gridSize;
  const y = Math.floor(cellIndex / gridSize);
  const fs = Math.max(1, Math.min(foldSize, Math.max(1, Math.floor(gridSize / 2))));
  if (y < fs) sides.push(SIDE_TOP);
  if (x >= gridSize - fs) sides.push(SIDE_RIGHT);
  if (y >= gridSize - fs) sides.push(SIDE_BOTTOM);
  if (x < fs) sides.push(SIDE_LEFT);
  return sides;
}

export function isCellFolded(gridSize, foldEnabled, foldSize, foldedSides, cellIndex) {
  if (!foldEnabled) return false;
  const sides = getCellSides(gridSize, foldEnabled, foldSize, cellIndex);
  for (const side of sides) {
    if (foldedSides && foldedSides[side]) return true;
  }
  return false;
}

export function getLetterAt(board, foldedSides, cellIndex) {
  if (!board || cellIndex < 0 || cellIndex >= board.frontLetters.length) return '';
  if (
    isCellFolded(board.gridSize, board.foldEnabled, board.foldSize, foldedSides, cellIndex) &&
    cellIndex < board.backLetters.length
  ) {
    return board.backLetters[cellIndex];
  }
  return board.frontLetters[cellIndex];
}

export function getActiveLetters(board, foldedSides) {
  const count = board.gridSize * board.gridSize;
  const letters = new Array(count);
  for (let i = 0; i < count; i += 1) {
    letters[i] = getLetterAt(board, foldedSides, i);
  }
  return letters;
}

export function isAdjacent(gridSize, indexA, indexB) {
  const count = gridSize * gridSize;
  if (indexA < 0 || indexA >= count || indexB < 0 || indexB >= count) return false;
  if (indexA === indexB) return false;
  const ax = indexA % gridSize;
  const ay = Math.floor(indexA / gridSize);
  const bx = indexB % gridSize;
  const by = Math.floor(indexB / gridSize);
  return Math.abs(ax - bx) <= 1 && Math.abs(ay - by) <= 1;
}

export function validatePath(path, gridSize) {
  if (!Array.isArray(path) || path.length === 0) return false;
  const count = gridSize * gridSize;
  const seen = new Set();
  for (let i = 0; i < path.length; i += 1) {
    const idx = path[i];
    if (!Number.isInteger(idx) || idx < 0 || idx >= count) return false;
    if (seen.has(idx)) return false;
    seen.add(idx);
    if (i > 0 && !isAdjacent(gridSize, path[i - 1], idx)) return false;
  }
  return true;
}

export function pathToWord(path, board, foldedSides) {
  let out = '';
  for (const idx of path) {
    out += getLetterAt(board, foldedSides, idx).toLowerCase();
  }
  return out;
}

function buildNeighbors(gridSize) {
  const count = gridSize * gridSize;
  const neighbors = new Array(count);
  for (let y = 0; y < gridSize; y += 1) {
    for (let x = 0; x < gridSize; x += 1) {
      const idx = y * gridSize + x;
      const list = [];
      for (let dy = -1; dy <= 1; dy += 1) {
        const ny = y + dy;
        if (ny < 0 || ny >= gridSize) continue;
        for (let dx = -1; dx <= 1; dx += 1) {
          if (dx === 0 && dy === 0) continue;
          const nx = x + dx;
          if (nx < 0 || nx >= gridSize) continue;
          list.push(ny * gridSize + nx);
        }
      }
      neighbors[idx] = list;
    }
  }
  return neighbors;
}

function dfsFind(
  idx,
  prefix,
  letters,
  neighbors,
  visited,
  path,
  dictionary,
  minLength,
  maxWords,
  results,
  excludedWords,
) {
  if (maxWords > 0 && results.size >= maxWords) return;
  const current = prefix + letters[idx];
  if (!dictionary.hasPrefix(current)) return;

  visited[idx] = true;
  path.push(idx);

  if (current.length >= minLength && !results.has(current) && !(excludedWords && excludedWords.has(current))) {
    if (dictionary.hasWord(current)) {
      results.set(current, path.slice());
      if (maxWords > 0 && results.size >= maxWords) {
        path.pop();
        visited[idx] = false;
        return;
      }
    }
  }

  for (const nextIdx of neighbors[idx]) {
    if (!visited[nextIdx]) {
      dfsFind(
        nextIdx,
        current,
        letters,
        neighbors,
        visited,
        path,
        dictionary,
        minLength,
        maxWords,
        results,
        excludedWords,
      );
      if (maxWords > 0 && results.size >= maxWords) break;
    }
  }

  path.pop();
  visited[idx] = false;
}

export function findWords(letters, gridSize, dictionary, minLength = 3, maxWords = 0) {
  const results = new Map();
  if (!dictionary || dictionary.size() === 0) return results;
  const count = gridSize * gridSize;
  if (!Array.isArray(letters) || letters.length < count) return results;

  const lowerLetters = new Array(count);
  for (let i = 0; i < count; i += 1) {
    lowerLetters[i] = String(letters[i]).toLowerCase();
  }

  const neighbors = buildNeighbors(gridSize);
  const visited = new Array(count).fill(false);
  const path = [];

  for (let start = 0; start < count; start += 1) {
    if (maxWords > 0 && results.size >= maxWords) break;
    dfsFind(start, '', lowerLetters, neighbors, visited, path, dictionary, minLength, maxWords, results, null);
  }
  return results;
}

// A path must be possible in one consistent board state, including shared corners.
export function longestBoardWord(board, dictionary, minLength = 3) {
  let longest = '';
  const states = board.foldEnabled ? 16 : 1;
  for (let mask = 0; mask < states; mask++) {
    const folded = [1, 2, 4, 8].map(bit => Boolean(mask & bit));
    const letters = getActiveLetters(board, folded);
    for (const word of findWords(letters, board.gridSize, dictionary, minLength).keys()) {
      if (word.length > longest.length) longest = word;
    }
  }
  return longest;
}

export function countNewWordsForSide(board, side, dictionary, baseWords, minLength = 3, stopAt = 0) {
  if (!board || !board.foldEnabled || !dictionary || dictionary.size() === 0) return 0;
  const sideCells = getSideCells(board.gridSize, board.foldEnabled, board.foldSize, side);
  if (sideCells.length === 0) return 0;

  const letters = getActiveLetters(board, board.foldedSides);
  for (const cellIdx of sideCells) {
    if (cellIdx >= 0 && cellIdx < board.backLetters.length) {
      letters[cellIdx] = board.backLetters[cellIdx];
    }
  }

  const count = board.gridSize * board.gridSize;
  const lowerLetters = new Array(count);
  for (let i = 0; i < count; i += 1) {
    lowerLetters[i] = String(letters[i]).toLowerCase();
  }

  const neighbors = buildNeighbors(board.gridSize);
  const visited = new Array(count).fill(false);
  const path = [];
  const results = new Map();

  for (const start of sideCells) {
    if (stopAt > 0 && results.size >= stopAt) break;
    dfsFind(start, '', lowerLetters, neighbors, visited, path, dictionary, minLength, stopAt, results, baseWords);
  }
  return results.size;
}

function rollCandidate(config, seedValue, rng) {
  const { gridSize, foldEnabled, foldSize, foldPermanent, foldScope } = config;
  const count = gridSize * gridSize;
  const pool = buildDicePool(count, rng);

  const frontLetters = new Array(count);
  const backLetters = new Array(count);

  for (let i = 0; i < count; i += 1) {
    const die = pool[i];
    const frontFace = formatFace(die[randInt(rng, 0, die.length - 1)]);
    const backOptions = [];
    for (let f = 0; f < die.length; f += 1) {
      const candidate = formatFace(die[f]);
      if (candidate !== frontFace) {
        backOptions.push(candidate);
      }
    }
    const backFace = backOptions.length > 0 ? backOptions[randInt(rng, 0, backOptions.length - 1)] : 'E';
    frontLetters[i] = frontFace;
    backLetters[i] = backFace;
  }

  return {
    gridSize,
    seed: seedValue,
    frontLetters,
    backLetters,
    foldEnabled,
    foldSize,
    foldPermanent,
    foldScope,
    foldedSides: [false, false, false, false],
  };
}

export function generateBoard(rawConfig, dictionary = null, seedValue = undefined) {
  const config = normalizeBoardConfig(rawConfig);
  const actualSeed =
    Number.isInteger(seedValue) && seedValue >= 0
      ? seedValue
      : Math.floor(Math.random() * 0x7fffffff);
  const rng = createRng(actualSeed);

  if (!dictionary || dictionary.size() === 0) {
    return rollCandidate(config, actualSeed, rng);
  }

  const minBase = minBaseWords(config.gridSize);
  const minPerSide = 4;
  let bestBoard = null;
  let bestScore = -1;

  for (let attempt = 0; attempt < MAX_GENERATION_ATTEMPTS; attempt += 1) {
    const candidate = rollCandidate(config, actualSeed, rng);
    const baseWords = findWords(
      candidate.frontLetters,
      config.gridSize,
      dictionary,
      config.minWordLength,
      minBase + 15,
    );
    const baseCount = baseWords.size;
    let sideBonus = 0;
    let allSidesOk = !config.foldEnabled;

    if (config.foldEnabled && baseCount >= minBase) {
      allSidesOk = true;
      for (let side = 0; side < 4; side += 1) {
        const added = countNewWordsForSide(
          candidate,
          side,
          dictionary,
          baseWords,
          config.minWordLength,
          minPerSide,
        );
        sideBonus += added;
        if (added < minPerSide) {
          allSidesOk = false;
        }
      }
    }

    const qualityScore = Math.min(baseCount, minBase) * 10 + sideBonus;
    if (qualityScore > bestScore) {
      bestScore = qualityScore;
      bestBoard = candidate;
    }

    if (baseCount >= minBase && allSidesOk) {
      return candidate;
    }
  }

  return bestBoard;
}

export function basePointsForLength(length, minLength = 3) {
  if (length < minLength) return 0;
  return Math.max(1, length - 2);
}

export function lengthMultiplier(length) {
  if (length >= 8) return 3;
  if (length >= 6) return 2;
  return 1;
}

export function scoreWord(word, minLength = 3) {
  const length = String(word).length;
  return basePointsForLength(length, minLength) * lengthMultiplier(length);
}

export function scoreMultiplayerWord(
  word,
  ownerCount,
  playerCount,
  minLength = 3,
  scoreDuplicates = true,
) {
  const length = String(word).length;
  const basePoints = basePointsForLength(length, minLength);
  const lengthMult = lengthMultiplier(length);
  const isUnique = ownerCount === 1;
  const isShared = ownerCount > 1;
  let uniqueMult = 0;
  if (isUnique) {
    uniqueMult = playerCount > 1 ? 2 : 1;
  } else if (isShared && scoreDuplicates) {
    uniqueMult = 1;
  }
  const multiplier = lengthMult * uniqueMult;
  const points = basePoints * multiplier;
  let tier = 'unique';
  if (isShared) {
    tier = 'shared';
  } else if (length >= 8) {
    tier = 'epic';
  } else if (length >= 6) {
    tier = 'long';
  }
  return {
    word: String(word),
    length,
    basePoints,
    lengthMult,
    uniqueMult,
    multiplier,
    points,
    isUnique,
    isShared,
    tier,
  };
}

export function tallyMultiplayerRound(wordsByPlayer, minLength = 3, scoreDuplicates = true) {
  const normalizedByPlayer = new Map();
  const wordOwners = new Map();

  for (const [rawPid, rawWords] of Object.entries(wordsByPlayer ?? {})) {
    const pid = String(rawPid);
    const seen = new Set();
    const cleanWords = [];
    if (Array.isArray(rawWords)) {
      for (const rawW of rawWords) {
        const w = String(rawW).trim().toLowerCase();
        if (!w || seen.has(w)) continue;
        seen.add(w);
        cleanWords.push(w);
        if (!wordOwners.has(w)) {
          wordOwners.set(w, []);
        }
        wordOwners.get(w).push(pid);
      }
    }
    normalizedByPlayer.set(pid, cleanWords);
  }

  const playerCount = normalizedByPlayer.size;
  const wordInfoMap = new Map();
  const wordTimeline = [];

  for (const [w, owners] of wordOwners.entries()) {
    const scored = scoreMultiplayerWord(w, owners.length, playerCount, minLength, scoreDuplicates);
    const entry = {
      ...scored,
      owners: owners.slice(),
      ownerCount: owners.length,
    };
    wordInfoMap.set(w, entry);
    wordTimeline.push(entry);
  }

  wordTimeline.sort((a, b) => {
    if (a.ownerCount !== b.ownerCount) return b.ownerCount - a.ownerCount;
    if (a.points !== b.points) return a.points - b.points;
    if (a.length !== b.length) return a.length - b.length;
    return a.word < b.word ? -1 : a.word > b.word ? 1 : 0;
  });

  let bestWord = null;
  for (const entry of wordTimeline) {
    if (!bestWord) {
      bestWord = { ...entry, owners: entry.owners.slice() };
      continue;
    }
    if (entry.points > bestWord.points) {
      bestWord = { ...entry, owners: entry.owners.slice() };
    } else if (entry.points === bestWord.points) {
      if (entry.length > bestWord.length) {
        bestWord = { ...entry, owners: entry.owners.slice() };
      } else if (entry.length === bestWord.length) {
        const aUniq = entry.isUnique ? 1 : 0;
        const bUniq = bestWord.isUnique ? 1 : 0;
        if (aUniq > bUniq) {
          bestWord = { ...entry, owners: entry.owners.slice() };
        }
      }
    }
  }

  const players = {};
  const playerIds = [];
  let bestScore = 0;

  for (const [pid, cleanWords] of normalizedByPlayer.entries()) {
    playerIds.push(pid);
    const uniqueWords = [];
    const duplicateWords = [];
    const wordScores = {};
    let totalScore = 0;
    let longestWord = '';

    for (const w of cleanWords) {
      if (w.length > longestWord.length) {
        longestWord = w;
      }
      const entry = wordInfoMap.get(w);
      if (entry.isUnique) {
        uniqueWords.push(w);
      } else {
        duplicateWords.push(w);
      }
      totalScore += entry.points;
      wordScores[w] = {
        basePoints: entry.basePoints,
        lengthMult: entry.lengthMult,
        uniqueMult: entry.uniqueMult,
        multiplier: entry.multiplier,
        points: entry.points,
        isUnique: entry.isUnique,
      };
    }

    if (totalScore > bestScore) {
      bestScore = totalScore;
    }

    players[pid] = {
      score: totalScore,
      words: cleanWords,
      uniqueWords,
      duplicateWords,
      wordScores,
      longestWord,
    };
  }

  const standingsOrder = [...playerIds].sort((a, b) => {
    const sa = players[a].score;
    const sb = players[b].score;
    if (sa !== sb) return sb - sa;
    const wa = players[a].words.length;
    const wb = players[b].words.length;
    if (wa !== wb) return wb - wa;
    return a < b ? -1 : a > b ? 1 : 0;
  });

  const revealOrder = [...standingsOrder].reverse();
  const winnerIds = standingsOrder.filter((pid) => players[pid].score === bestScore);

  return {
    players,
    standingsOrder,
    revealOrder,
    bestScore,
    winnerIds,
    isTie: winnerIds.length > 1,
    wordTimeline,
    bestWord,
  };
}

import { existsSync, readFileSync } from 'node:fs';

const DEFAULT_CANDIDATE_PATHS = [
  new URL('../data/enable1.txt', import.meta.url),
  new URL('../../data/dictionaries/enable1.txt', import.meta.url),
];

function lowerBound(sortedWords, target) {
  let lo = 0;
  let hi = sortedWords.length;
  while (lo < hi) {
    const mid = (lo + hi) >>> 1;
    if (sortedWords[mid] < target) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo;
}

export function createDictionary(options = {}) {
  let rawWords = [];

  if (Array.isArray(options.words)) {
    rawWords = options.words;
  } else {
    const candidate =
      options.filePath && String(options.filePath).trim()
        ? [options.filePath]
        : DEFAULT_CANDIDATE_PATHS;
    const foundPath = candidate.find((p) => existsSync(p));
    if (!foundPath) {
      throw new Error('Dictionary file not found (expected server/data/enable1.txt)');
    }
    const raw = readFileSync(foundPath, 'utf8').replace(/\r/g, '');
    rawWords = raw.split('\n');
  }

  const wordSet = new Set();
  for (const entry of rawWords) {
    const cleaned = String(entry).trim().toLowerCase();
    if (cleaned.length > 0) {
      wordSet.add(cleaned);
    }
  }

  const sortedWords = Array.from(wordSet).sort();

  return {
    size() {
      return sortedWords.length;
    },
    hasWord(word) {
      if (typeof word !== 'string') return false;
      const target = word.toLowerCase();
      if (!target) return false;
      return wordSet.has(target);
    },
    hasPrefix(prefix) {
      if (typeof prefix !== 'string') return false;
      const target = prefix.toLowerCase();
      if (!target) return sortedWords.length > 0;
      if (sortedWords.length === 0) return false;
      const idx = lowerBound(sortedWords, target);
      return idx < sortedWords.length && sortedWords[idx].startsWith(target);
    },
  };
}

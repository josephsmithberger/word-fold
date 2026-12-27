export function getClientIp(request) {
  const cfIp = request.headers['cf-connecting-ip'];
  if (typeof cfIp === 'string' && cfIp.trim()) {
    return cfIp.trim();
  }
  return request.socket?.remoteAddress || 'unknown';
}

export function createRateLimiter(options = {}) {
  const connectLimit = options.connectLimit ?? 60;
  const connectWindowMs = options.connectWindowMs ?? 60_000;
  const msgPerSecond = options.msgPerSecond ?? 40;
  const msgBurst = options.msgBurst ?? 80;

  const ipWindows = new Map();
  const socketBuckets = new WeakMap();

  const cleanupTimer = setInterval(() => {
    const now = Date.now();
    for (const [ip, timestamps] of ipWindows.entries()) {
      const kept = timestamps.filter((ts) => now - ts < connectWindowMs);
      if (kept.length === 0) {
        ipWindows.delete(ip);
      } else {
        ipWindows.set(ip, kept);
      }
    }
  }, Math.max(10_000, connectWindowMs));
  cleanupTimer.unref?.();

  return {
    allowRoomAction(ip) {
      // Shared by reconnects from the same network, including a whole family.
      return this.allowConnection('room:' + ip, options.roomActionLimit ?? 60);
    },
    allowConnection(ip, limit = connectLimit) {
      const key = ip || 'unknown';
      const now = Date.now();
      const existing = ipWindows.get(key) ?? [];
      const recent = existing.filter((ts) => now - ts < connectWindowMs);
      if (recent.length >= limit) {
        ipWindows.set(key, recent);
        return false;
      }
      recent.push(now);
      ipWindows.set(key, recent);
      return true;
    },
    allowMessage(socket) {
      const now = Date.now();
      let bucket = socketBuckets.get(socket);
      if (!bucket) {
        bucket = { tokens: msgBurst, lastRefill: now };
        socketBuckets.set(socket, bucket);
      }
      const elapsedSec = Math.max(0, (now - bucket.lastRefill) / 1000);
      bucket.tokens = Math.min(msgBurst, bucket.tokens + elapsedSec * msgPerSecond);
      bucket.lastRefill = now;
      if (bucket.tokens < 1) {
        return false;
      }
      bucket.tokens -= 1;
      return true;
    },
    close() {
      clearInterval(cleanupTimer);
      ipWindows.clear();
    },
  };
}

import pg from 'pg';

const { Pool } = pg;

export function createDb(dbConfig) {
  if (!dbConfig) {
    return {
      enabled: false,
      query: null,
      async health() {
        return 'disabled';
      },
      async close() {},
    };
  }

  const pool = new Pool({
    ...dbConfig,
    max: 10,
    idleTimeoutMillis: 30_000,
    connectionTimeoutMillis: 5_000,
  });

  pool.on('error', error => console.warn('Word Fold database connection error', error.code ?? 'unknown'));

  return {
    enabled: true,
    query: (text, params) => pool.query(text, params),
    async health() {
      try {
        await pool.query('SELECT 1');
        return 'ok';
      } catch {
        return 'error';
      }
    },
    async close() {
      await pool.end();
    },
  };
}

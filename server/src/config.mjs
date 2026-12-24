import { existsSync, readFileSync } from 'node:fs';

function readSecretFile(filePath) {
  if (!filePath || !existsSync(filePath)) return '';
  return readFileSync(filePath, 'utf8').trim();
}

function parseBool(value, fallback) {
  if (value === undefined || value === '') return fallback;
  return ['1', 'true', 'yes', 'on'].includes(String(value).trim().toLowerCase());
}

function parseOrigins(value) {
  if (!value) return [];
  return String(value)
    .split(',')
    .map((item) => item.trim().replace(/\/+$/, ''))
    .filter(Boolean);
}

export function loadConfig(overrides = {}) {
  const env = process.env;
  const dbPasswordFile = env.DB_PASSWORD_FILE ?? '/run/secrets/wordfold_db_password';
  const dbPassword = env.DB_PASSWORD ?? readSecretFile(dbPasswordFile);
  const databaseUrl = overrides.databaseUrl ?? env.DATABASE_URL ?? '';

  const dbHost = env.DB_HOST ?? '';
  const dbConfig =
    databaseUrl
      ? { connectionString: databaseUrl }
      : dbHost && dbPassword
        ? {
            host: dbHost,
            port: Number(env.DB_PORT ?? 5432),
            database: env.DB_NAME ?? 'wordfold',
            user: env.DB_USER ?? 'wordfold',
            password: dbPassword,
          }
        : null;

  const defaultAllowed = [
    'https://wordfold.josephsmithberger.com',
    'https://josephsmithberger.com',
    'https://games.xogot.com',
    'http://localhost:8060',
    'http://127.0.0.1:8060',
  ];

  return {
    port: overrides.port ?? Number(env.PORT ?? 8080),
    host: overrides.host ?? env.HOST ?? '0.0.0.0',
    db: overrides.db === undefined ? dbConfig : overrides.db,
    allowedOrigins: overrides.allowedOrigins ?? (env.ALLOWED_ORIGINS ? parseOrigins(env.ALLOWED_ORIGINS) : defaultAllowed),
    allowItchOrigins: overrides.allowItchOrigins ?? parseBool(env.ALLOW_ITCH_ORIGINS, true),
    allowLocalhostOrigins:
      overrides.allowLocalhostOrigins ??
      parseBool(env.ALLOW_LOCALHOST_ORIGINS, env.NODE_ENV !== 'production'),
    dictionaryPath: overrides.dictionaryPath ?? env.DICTIONARY_PATH ?? '',
    publicClientUrl: overrides.publicClientUrl ?? (env.PUBLIC_CLIENT_URL || 'https://wordfold.josephsmithberger.com'),
  };
}

const ITCH_ORIGIN_RE = /^https:\/\/(?:[a-z0-9-]+\.)*itch\.(?:zone|io)$/i;
const LOCALHOST_ORIGIN_RE = /^http:\/\/(?:localhost|127\.0\.0\.1)(?::\d+)?$/i;

export function isAllowedOrigin(origin, config) {
  if (!origin) return true;
  const normalized = String(origin).trim().replace(/\/+$/, '');
  if (config.allowedOrigins.includes(normalized)) return true;
  if (config.allowItchOrigins && ITCH_ORIGIN_RE.test(normalized)) return true;
  if (config.allowLocalhostOrigins && LOCALHOST_ORIGIN_RE.test(normalized)) return true;
  return false;
}

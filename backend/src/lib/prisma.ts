import 'dotenv/config';
import { PrismaClient } from '@prisma/client';

function buildDatabaseUrl(): string | undefined {
  const raw = process.env.DATABASE_URL;
  if (!raw) return undefined;
  if (raw.includes('connection_limit=')) return raw;
  const limit = Number(process.env.PRISMA_CONNECTION_LIMIT) || 5;
  const sep = raw.includes('?') ? '&' : '?';
  return `${raw}${sep}connection_limit=${limit}&pool_timeout=20`;
}

const dbUrl = buildDatabaseUrl();

export const prisma = new PrismaClient({
  ...(dbUrl ? { datasources: { db: { url: dbUrl } } } : {}),
  log: process.env.NODE_ENV === 'development' ? ['query', 'error', 'warn'] : ['error'],
});

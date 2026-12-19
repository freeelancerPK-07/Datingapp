import type { Request, Response, NextFunction } from 'express';
import jwt from 'jsonwebtoken';
import { prisma } from './prisma.js';
import { isFirebaseAdminConfigured, verifyFirebaseIdToken } from './firebaseAdmin.js';

export const JWT_SECRET = process.env.JWT_SECRET || 'linkup_jwt_secret_key';

export const DEFAULT_COIN_PACKS = [
  { name: 'Starter', priceInr: 49, coins: 50, bonusLabel: '0% Bonus', isActive: true, showOnHome: false, sortOrder: 1 },
  { name: 'Basic', priceInr: 99, coins: 105, bonusLabel: '5% Bonus', isActive: true, showOnHome: true, sortOrder: 2 },
  { name: 'Popular', priceInr: 199, coins: 215, bonusLabel: '8% Bonus', isActive: true, showOnHome: true, sortOrder: 3 },
  { name: 'Value', priceInr: 499, coins: 550, bonusLabel: '10% Bonus', isActive: true, showOnHome: true, sortOrder: 4 },
  { name: 'Pro', priceInr: 999, coins: 1150, bonusLabel: '15% Bonus', isActive: true, showOnHome: true, sortOrder: 5 },
  { name: 'Mega', priceInr: 1999, coins: 2400, bonusLabel: '20% Bonus', isActive: true, showOnHome: false, sortOrder: 6 },
];

export function logStructured(category: 'WALLET' | 'CALL' | 'PAYMENT' | 'CREATOR' | 'ADMIN' | 'PROFILE' | 'SAFETY' | 'PUSH', event: string, data: Record<string, unknown>) {
  console.log(JSON.stringify({
    ts: new Date().toISOString(),
    category,
    event,
    ...data,
  }));
}

let _cachedSettings: Awaited<ReturnType<typeof prisma.adminSetting.findUnique>> | null = null;
let _cachedSettingsAt = 0;
const SETTINGS_CACHE_TTL_MS = 15_000;

export function invalidateAppSettingsCache() {
  _cachedSettings = null;
  _cachedSettingsAt = 0;
}

export async function getAppSettings() {
  const now = Date.now();
  if (_cachedSettings && now - _cachedSettingsAt < SETTINGS_CACHE_TTL_MS) {
    return _cachedSettings;
  }
  let settings = await prisma.adminSetting.findUnique({ where: { id: 1 } });
  if (!settings) {
    settings = await prisma.adminSetting.create({ data: { id: 1 } });
  }
  _cachedSettings = settings;
  _cachedSettingsAt = now;
  return settings;
}

export async function ensureDefaultCoinPacks() {
  const count = await prisma.coinPack.count();
  if (count === 0) {
    await prisma.coinPack.createMany({ data: DEFAULT_COIN_PACKS });
    logStructured('ADMIN', 'SEED_DEFAULT_COIN_PACKS', { count: DEFAULT_COIN_PACKS.length });
  }
}

export async function clampExistingCreatorRates() {
  const settings = await getAppSettings();
  const minRate = settings.minCallRate;
  const maxRate = settings.maxCallRate;

  const creators = await prisma.creator.findMany({
    where: {
      OR: [
        { videoCallPrice: { gt: maxRate } },
        { videoCallPrice: { lt: minRate } },
        { voiceCallPrice: { gt: maxRate } },
        { voiceCallPrice: { lt: minRate } },
      ],
    },
  });

  for (const c of creators) {
    const clampedVideo = Math.min(Math.max(c.videoCallPrice, minRate), maxRate);
    const clampedVoice = Math.min(Math.max(c.voiceCallPrice, minRate), maxRate);
    await prisma.creator.update({
      where: { id: c.id },
      data: { videoCallPrice: clampedVideo, voiceCallPrice: clampedVoice },
    });
  }

  if (creators.length > 0) {
    logStructured('ADMIN', 'CLAMPED_CREATOR_RATES', { count: creators.length, minRate, maxRate });
  }
}

export function extractBearerUserId(req: Request): string | null {
  const authHeader = req.headers.authorization || '';
  const token = authHeader.startsWith('Bearer ') ? authHeader.slice(7).trim() : '';
  if (!token) return null;
  try {
    const decoded: any = jwt.verify(token, JWT_SECRET);
    return decoded?.userId ? String(decoded.userId) : null;
  } catch {
    return null;
  }
}

export function requireAuth(req: Request, res: Response, next: NextFunction) {
  const userId = extractBearerUserId(req);
  if (!userId) {
    return res.status(401).json({ success: false, error: 'Authentication required' });
  }
  (req as any).authUserId = userId;
  (req as any).userId = userId;
  return next();
}

export async function requireAdmin(req: Request, res: Response, next: NextFunction) {
  const adminKey = (process.env.ADMIN_API_KEY || '').trim();
  const headerKey = (req.headers['x-admin-key'] || '').toString().trim();
  if (adminKey && headerKey && headerKey === adminKey) {
    (req as any).adminActor = { id: null, email: 'admin-api-key' };
    return next();
  }

  const authHeader = req.headers.authorization || '';
  const token = authHeader.startsWith('Bearer ') ? authHeader.slice(7).trim() : '';
  if (token) {
    try {
      let decoded: any;
      try {
        decoded = jwt.verify(token, JWT_SECRET);
      } catch {
        return res.status(401).json({ success: false, error: 'Invalid or expired token' });
      }
      if (decoded?.role === 'ADMIN') {
        (req as any).adminActor = {
          id: decoded?.userId ? String(decoded.userId) : null,
          email: decoded?.email ? String(decoded.email) : 'admin',
        };
        return next();
      }
      if (decoded?.userId) {
        try {
          const user = await prisma.user.findUnique({ where: { id: String(decoded.userId) } });
          if (user?.role === 'ADMIN') {
            (req as any).adminActor = { id: user.id, email: user.email || 'admin' };
            return next();
          }
        } catch {
          // If DB lookup fails for a non-admin JWT, fall through to 403
        }
      }
      return res.status(403).json({ success: false, error: 'Admin access required' });
    } catch {
      // Fallback: check Firebase ID token if configured
      if (isFirebaseAdminConfigured()) {
        const fbDecoded = await verifyFirebaseIdToken(token);
        if (fbDecoded?.email) {
          const fbEmail = fbDecoded.email.trim().toLowerCase();
          const envEmail = (process.env.ADMIN_EMAIL || '').trim().toLowerCase();
          if (envEmail && fbEmail === envEmail) {
            (req as any).adminActor = { id: null, email: fbEmail };
            return next();
          }
          const dbUser = await prisma.user.findUnique({ where: { email: fbEmail } });
          if (dbUser?.role === 'ADMIN' && dbUser.isActive) {
            (req as any).adminActor = { id: dbUser.id, email: fbEmail };
            return next();
          }
          return res.status(403).json({ success: false, error: 'Admin access required' });
        }
      }
      return res.status(401).json({ success: false, error: 'Invalid admin token' });
    }
  }

  const hasEnvAdminCreds = Boolean(
    (process.env.ADMIN_EMAIL || '').trim() && (process.env.ADMIN_PASSWORD || '').trim(),
  );
  // Allow open access only in local dev when neither ADMIN_API_KEY nor ADMIN_EMAIL/PASSWORD is configured
  if (!adminKey && !hasEnvAdminCreds && process.env.NODE_ENV !== 'production') {
    (req as any).adminActor = { id: null, email: 'local-dev-admin' };
    return next();
  }
  return res.status(401).json({ success: false, error: 'Admin authentication required' });
}

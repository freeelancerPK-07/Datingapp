import { Router } from 'express';
import crypto from 'crypto';
import jwt from 'jsonwebtoken';
import { z } from 'zod';
import { prisma } from '../lib/prisma.js';
import { JWT_SECRET, extractBearerUserId, getAppSettings, logStructured, requireAuth } from '../lib/settings.js';
import { getBlockedUserIds, isBlockedBetween } from '../lib/profileHelpers.js';
import { generateAgoraTokens } from '../lib/agora.js';
import { callBillingManager } from '../services/call-billing.manager.js';
import { notify } from '../services/notification.service.js';

export const creatorRouter = Router();

let _creatorsCache: any[] | null = null;
let _creatorsCacheAt = 0;
const CREATORS_CACHE_TTL_MS = 10_000;

export function invalidateCreatorsCache() {
  _creatorsCache = null;
  _creatorsCacheAt = 0;
}

function deriveCreatorGender(tags?: string[] | null): string {
  const lower = (tags || []).map((t) => String(t).trim().toLowerCase());
  if (lower.includes('male')) return 'Male';
  if (lower.includes('other')) return 'Other';
  return 'Female';
}

function computeEffectiveRate(baseRate: number, happyHourUntil: Date | null | undefined, discountPercent: number): {
  isHappyHour: boolean;
  effectiveRatePerMin: number;
  originalRatePerMin: number;
  happyHourEndsAt: string | null;
} {
  const now = new Date();
  const isHappyHour = Boolean(happyHourUntil && happyHourUntil > now);
  const effectiveRatePerMin = isHappyHour
    ? Math.max(1, Math.ceil((baseRate * (100 - discountPercent)) / 100))
    : baseRate;
  return {
    isHappyHour,
    effectiveRatePerMin,
    originalRatePerMin: baseRate,
    happyHourEndsAt: isHappyHour ? happyHourUntil!.toISOString() : null,
  };
}

const sanitizeUrl = (url: string) => {
  if (!url) return '';
  const trimmed = url.trim();
  if (trimmed.startsWith('https://')) {
    return trimmed;
  }
  if (trimmed.startsWith('http://')) {
    if (!trimmed.includes('localhost') && !trimmed.includes('127.0.0.1')) {
      return trimmed.replace('http://', 'https://');
    }
    return trimmed;
  }
  return trimmed;
};

/**
 * GET /api/v1/creators
 * Get all active, approved creators for the home feed
 */
creatorRouter.get('/', async (req, res) => {
  try {
    const viewerId = extractBearerUserId(req);
    const blockedIds = viewerId ? await getBlockedUserIds(viewerId) : new Set<string>();
    const nowMs = Date.now();
    if (_creatorsCache && nowMs - _creatorsCacheAt < CREATORS_CACHE_TTL_MS) {
      const visible = (viewerId || blockedIds.size > 0)
        ? _creatorsCache.filter((c) => (!viewerId || c.userId !== viewerId) && !blockedIds.has(c.userId))
        : _creatorsCache;
      return res.json({ success: true, data: visible });
    }

    const creators = await prisma.creator.findMany({
      where: {
        isActive: true,
        isApproved: true,
        user: { isActive: true },
      },
      include: {
        user: {
          include: {
            profile: true,
            creatorApplications: {
              orderBy: { createdAt: 'desc' },
              take: 1,
            },
          },
        },
      },
      orderBy: [
        { isFeatured: 'desc' },
        { rating: 'desc' },
        { createdAt: 'desc' },
      ],
    });

    const settings = await getAppSettings();
    const now = new Date();

    const formatted = creators
      .map((c) => {
        const rawGallery = (c.user.profile?.galleryPhotos || []).map(sanitizeUrl).filter(Boolean);
        const rawPhoto = sanitizeUrl(c.user.profile?.avatarUrl || c.user.creatorApplications?.[0]?.photoUrl || (rawGallery.length > 0 ? rawGallery[0] : ''));
        const allPhotos = Array.from(new Set([rawPhoto, ...rawGallery])).filter((p) => typeof p === 'string' && p.trim().length > 0);
        const primaryPhoto = allPhotos.length > 0 ? allPhotos[0] : rawPhoto;
        const isBoosted = Boolean(c.boostUntil && c.boostUntil > now);
        const rateMeta = computeEffectiveRate(c.videoCallPrice, c.happyHourUntil, settings.happyHourDiscountPercent);
        return {
          id: c.id,
          userId: c.userId,
          name: c.user.profile?.name || c.user.creatorApplications?.[0]?.legalName || 'Creator',
          age: c.age || 23,
          photoUrl: primaryPhoto,
          galleryPhotos: allPhotos,
          isOnline: c.isOnline,
          isAvailable: c.isAvailable,
          isBusy: Boolean(c.isOnline && !c.isAvailable),
          gender: deriveCreatorGender(c.tags),
          isVerified: c.user.isVerified,
          bio: c.user.profile?.bio || c.user.creatorApplications?.[0]?.bio || '',
          videoCallPrice: c.videoCallPrice,
          voiceCallPrice: c.voiceCallPrice,
          photoPrice: c.photoPrice,
          effectiveRatePerMin: rateMeta.effectiveRatePerMin,
          originalRatePerMin: rateMeta.originalRatePerMin,
          isHappyHour: rateMeta.isHappyHour,
          happyHourEndsAt: rateMeta.happyHourEndsAt,
          isBoosted,
          boostUntil: isBoosted ? c.boostUntil!.toISOString() : null,
          rating: c.reviewCount > 0 ? Number(c.rating) : null,
          reviewCount: c.reviewCount,
          likesCount: c.likesCount,
          profession: c.profession,
          followers: (c.followers && !c.followers.includes('K')) ? c.followers : '0',
          tier: c.tier,
          location: `${c.user.profile?.city || 'Chennai'}, India`,
          tags: c.tags,
          languages: c.languages,
          isFeatured: c.isFeatured || isBoosted,
        };
      })
      .filter((c) => c.photoUrl.trim().length > 0)
      .sort((a, b) => {
        if (a.isOnline !== b.isOnline) return a.isOnline ? -1 : 1;
        if (a.isBoosted !== b.isBoosted) return a.isBoosted ? -1 : 1;
        return 0;
      });

    _creatorsCache = formatted;
    _creatorsCacheAt = Date.now();
    const visible = (viewerId || blockedIds.size > 0)
      ? formatted.filter((c) => (!viewerId || c.userId !== viewerId) && !blockedIds.has(c.userId))
      : formatted;

    return res.json({ success: true, count: visible.length, data: visible });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * GET /api/v1/creators/application-status
 * Check current user's creator application status
 */
creatorRouter.get('/application-status', async (req, res) => {
  try {
    const { userId } = req.query;
    if (!userId) {
      return res.status(400).json({ success: false, error: 'userId is required' });
    }

    const creator = await prisma.creator.findUnique({
      where: { userId: String(userId) },
    });

    if (creator && creator.isApproved && creator.isActive) {
      return res.json({
        success: true,
        status: 'APPROVED',
        isApproved: true,
        creator,
      });
    }

    const application = await prisma.creatorApplication.findFirst({
      where: { userId: String(userId) },
      orderBy: { createdAt: 'desc' },
    });

    if (!application) {
      return res.json({
        success: true,
        status: 'NOT_APPLIED',
        isApproved: false,
      });
    }

    return res.json({
      success: true,
      status: application.status,
      isApproved: application.status === 'APPROVED',
      rejectionReason: application.rejectionReason,
      application,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * GET /api/v1/creators/my-interactions
 * Hydrate authenticated user's liked & followed creator IDs from database
 */
creatorRouter.get('/my-interactions', async (req, res) => {
  try {
    const authHeader = req.headers.authorization || '';
    const token = authHeader.startsWith('Bearer ') ? authHeader.slice(7).trim() : '';
    if (!token) {
      return res.status(401).json({ success: false, error: 'Authorization token required' });
    }

    const secret = JWT_SECRET;
    let decoded: any;
    try {
      decoded = jwt.verify(token, secret);
    } catch {
      return res.status(401).json({ success: false, error: 'Invalid or expired token' });
    }

    const userId = String(decoded?.userId || '').trim();
    if (!userId) {
      return res.status(401).json({ success: false, error: 'Token missing userId' });
    }

    const rows = await prisma.creatorInteraction.findMany({
      where: {
        userId,
        OR: [{ liked: true }, { followed: true }],
      },
      select: {
        creatorId: true,
        liked: true,
        followed: true,
      },
    });

    const likedCreatorIds = rows.filter((r) => r.liked).map((r) => r.creatorId);
    const followedCreatorIds = rows.filter((r) => r.followed).map((r) => r.creatorId);

    return res.json({
      success: true,
      likedCreatorIds,
      followedCreatorIds,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

const withdrawSchema = z.object({
  upiId: z.string().trim().regex(/^[a-zA-Z0-9._-]{2,256}@[a-zA-Z]{2,64}$/, 'Invalid UPI ID format'),
  coins: z.number().int().positive(),
});

function isSameUtcDay(a: Date | null | undefined, b: Date): boolean {
  if (!a) return false;
  return a.getUTCFullYear() === b.getUTCFullYear() &&
    a.getUTCMonth() === b.getUTCMonth() &&
    a.getUTCDate() === b.getUTCDate();
}

/**
 * POST /api/v1/creators/withdraw
 * Creator requests UPI payout; deducts coins immediately (WITHDRAW_HOLD) inside one transaction.
 */
creatorRouter.post('/withdraw', requireAuth, async (req, res) => {
  try {
    const authUserId = (req as any).authUserId as string;
    const parsed = withdrawSchema.safeParse({
      upiId: req.body?.upiId,
      coins: Number(req.body?.coins),
    });
    if (!parsed.success) {
      return res.status(400).json({ success: false, error: parsed.error.issues[0]?.message || 'Invalid withdraw request' });
    }

    const { upiId, coins } = parsed.data;
    const settings = await getAppSettings();
    const rate = Number(settings.withdrawRateInrPerCoin);
    const amountInrPaise = Math.round(coins * rate * 100);
    const minWithdrawPaise = settings.minWithdrawInr * 100;

    if (amountInrPaise < minWithdrawPaise) {
      return res.status(400).json({
        success: false,
        error: `Minimum withdrawal is INR ${settings.minWithdrawInr}`,
      });
    }

    const result = await prisma.$transaction(async (tx) => {
      const creator = await tx.creator.findUnique({ where: { userId: authUserId } });
      if (!creator) {
        throw new Error('Creator account not found');
      }

      const existingPending = await tx.withdrawalRequest.findFirst({
        where: { creatorId: creator.id, status: 'PENDING' },
      });
      if (existingPending) {
        throw new Error('You already have a PENDING withdrawal request');
      }

      const wallet = await tx.wallet.findUnique({ where: { userId: authUserId } });
      if (!wallet || wallet.balance < coins) {
        throw new Error('Insufficient coin balance for withdrawal');
      }
      if (wallet.isFrozen || settings.isFreezeBalance) {
        throw new Error('Wallet is currently frozen by administration');
      }

      const updatedWallet = await tx.wallet.update({
        where: { id: wallet.id },
        data: { balance: { decrement: coins }, version: { increment: 1 } },
      });

      const request = await tx.withdrawalRequest.create({
        data: {
          creatorId: creator.id,
          upiId,
          coins,
          rateSnapshot: rate,
          amountInrPaise,
          status: 'PENDING',
        },
      });

      await tx.walletTransaction.create({
        data: {
          walletId: wallet.id,
          userId: authUserId,
          type: 'WITHDRAW_HOLD',
          coins: -coins,
          inrPaise: amountInrPaise,
          amountInr: amountInrPaise / 100,
          balanceAfter: updatedWallet.balance,
          status: 'PENDING',
          refId: request.id,
          minuteIndex: 0,
          description: `Withdrawal hold to ${upiId} (INR ${(amountInrPaise / 100).toFixed(2)})`,
        },
      });

      return { request, balance: updatedWallet.balance };
    });

    const io = req.app.get('io');
    if (io) {
      io.to(`user_${authUserId}`).emit('wallet:update', {
        balance: result.balance,
        delta: -coins,
        reason: 'WITHDRAW_HOLD',
        isCreatorEarnings: true,
      });
    }

    logStructured('WALLET', 'WITHDRAW_REQUESTED', {
      userId: authUserId,
      requestId: result.request.id,
      coins,
      amountInrPaise,
      upiId,
    });

    return res.json({
      success: true,
      request: result.request,
      balance: result.balance,
    });
  } catch (error: any) {
    return res.status(400).json({ success: false, error: error.message });
  }
});

/**
 * GET /api/v1/creators/withdrawals
 * Returns withdrawal history for the authenticated creator.
 */
creatorRouter.get('/withdrawals', requireAuth, async (req, res) => {
  try {
    const authUserId = (req as any).authUserId as string;
    const creator = await prisma.creator.findUnique({ where: { userId: authUserId } });
    if (!creator) {
      return res.status(404).json({ success: false, error: 'Creator account not found' });
    }

    const withdrawals = await prisma.withdrawalRequest.findMany({
      where: { creatorId: creator.id },
      orderBy: { createdAt: 'desc' },
      take: 50,
    });

    return res.json({ success: true, withdrawals });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * POST /api/v1/creators/boost
 * Activates profile boost for boostDurationMinutes with cooldown, daily limit, and optional cost.
 */
creatorRouter.post('/boost', requireAuth, async (req, res) => {
  try {
    const authUserId = (req as any).authUserId as string;
    const settings = await getAppSettings();
    const now = new Date();

    const result = await prisma.$transaction(async (tx) => {
      const creator = await tx.creator.findUnique({ where: { userId: authUserId } });
      if (!creator) throw new Error('Creator profile not found');

      if (creator.boostUntil && creator.boostUntil > now) {
        const remainingSecs = Math.ceil((creator.boostUntil.getTime() - now.getTime()) / 1000);
        return { creator, boostUntil: creator.boostUntil, remainingSeconds: remainingSecs, alreadyActive: true };
      }

      if (creator.lastBoostAt) {
        const cooldownMs = settings.boostCooldownHours * 60 * 60 * 1000;
        const nextAllowed = new Date(creator.lastBoostAt.getTime() + cooldownMs);
        if (nextAllowed > now) {
          const waitMins = Math.ceil((nextAllowed.getTime() - now.getTime()) / 60000);
          throw new Error(`Boost cooldown active. Try again in ${waitMins} minutes.`);
        }
      }

      const sameDay = isSameUtcDay(creator.lastCountResetDate, now);
      const countToday = sameDay ? creator.boostCountToday : 0;
      if (countToday >= settings.boostMaxPerDay) {
        throw new Error(`Daily boost limit (${settings.boostMaxPerDay}/day) reached.`);
      }

      let boostWalletBalance: number | null = null;
      if (settings.boostCostCoins > 0) {
        const wallet = await tx.wallet.findUnique({ where: { userId: authUserId } });
        if (!wallet || wallet.balance < settings.boostCostCoins) {
          throw new Error(`Insufficient coins (${settings.boostCostCoins} Coins required for Boost).`);
        }
        const updatedWallet = await tx.wallet.update({
          where: { id: wallet.id },
          data: { balance: { decrement: settings.boostCostCoins }, version: { increment: 1 } },
        });
        boostWalletBalance = updatedWallet.balance;
        await tx.walletTransaction.create({
          data: {
            walletId: wallet.id,
            userId: authUserId,
            type: 'BOOST_FEE',
            coins: -settings.boostCostCoins,
            inrPaise: settings.boostCostCoins * 100,
            balanceAfter: updatedWallet.balance,
            status: 'COMPLETED',
            refId: `boost_${creator.id}_${now.getTime()}`,
            minuteIndex: 0,
            description: `Profile Boost (${settings.boostDurationMinutes}m)`,
          },
        });
      }

      const boostUntil = new Date(now.getTime() + settings.boostDurationMinutes * 60 * 1000);
      const updated = await tx.creator.update({
        where: { id: creator.id },
        data: {
          boostUntil,
          lastBoostAt: now,
          boostCountToday: countToday + 1,
          happyHourCountToday: sameDay ? creator.happyHourCountToday : 0,
          lastCountResetDate: now,
        },
      });

      return {
        creator: updated,
        boostUntil,
        remainingSeconds: settings.boostDurationMinutes * 60,
        alreadyActive: false,
        boostWalletBalance,
      };
    });

    invalidateCreatorsCache();
    const io = req.app.get('io');
    if (io) {
      io.emit('creators:refresh', { creatorId: result.creator.id, action: 'boost' });
      if (result.boostWalletBalance !== null && settings.boostCostCoins > 0) {
        io.to(`user_${authUserId}`).emit('wallet:update', {
          balance: result.boostWalletBalance,
          delta: -settings.boostCostCoins,
          reason: 'BOOST_FEE',
        });
      }
    }
    logStructured('CREATOR', 'BOOST_ACTIVATED', {
      userId: authUserId,
      boostUntil: result.boostUntil.toISOString(),
    });

    return res.json({
      success: true,
      isBoosted: true,
      boostUntil: result.boostUntil.toISOString(),
      remainingSeconds: result.remainingSeconds,
      boostCountToday: result.creator.boostCountToday,
    });
  } catch (error: any) {
    return res.status(400).json({ success: false, error: error.message });
  }
});

/**
 * POST /api/v1/creators/happy-hour
 * Activates Happy Hour discount for happyHourDurationMinutes with daily limit.
 */
creatorRouter.post('/happy-hour', requireAuth, async (req, res) => {
  try {
    const authUserId = (req as any).authUserId as string;
    const settings = await getAppSettings();
    const now = new Date();

    const creator = await prisma.creator.findUnique({ where: { userId: authUserId } });
    if (!creator) {
      return res.status(404).json({ success: false, error: 'Creator profile not found' });
    }

    if (creator.happyHourUntil && creator.happyHourUntil > now) {
      const rateMeta = computeEffectiveRate(creator.videoCallPrice, creator.happyHourUntil, settings.happyHourDiscountPercent);
      return res.json({
        success: true,
        ...rateMeta,
        remainingSeconds: Math.ceil((creator.happyHourUntil.getTime() - now.getTime()) / 1000),
      });
    }

    const sameDay = isSameUtcDay(creator.lastCountResetDate, now);
    const countToday = sameDay ? creator.happyHourCountToday : 0;
    if (countToday >= settings.happyHourMaxPerDay) {
      return res.status(400).json({
        success: false,
        error: `Daily Happy Hour limit (${settings.happyHourMaxPerDay}/day) reached.`,
      });
    }

    const happyHourUntil = new Date(now.getTime() + settings.happyHourDurationMinutes * 60 * 1000);
    const updated = await prisma.creator.update({
      where: { id: creator.id },
      data: {
        happyHourUntil,
        happyHourCountToday: countToday + 1,
        boostCountToday: sameDay ? creator.boostCountToday : 0,
        lastCountResetDate: now,
      },
    });

    const rateMeta = computeEffectiveRate(updated.videoCallPrice, happyHourUntil, settings.happyHourDiscountPercent);

    invalidateCreatorsCache();
    const io = req.app.get('io');
    if (io) {
      io.emit('creators:refresh', { creatorId: updated.id, action: 'happy_hour' });
    }
    logStructured('CREATOR', 'HAPPY_HOUR_ACTIVATED', {
      userId: authUserId,
      happyHourUntil: happyHourUntil.toISOString(),
      effectiveRatePerMin: rateMeta.effectiveRatePerMin,
    });

    return res.json({
      success: true,
      ...rateMeta,
      remainingSeconds: settings.happyHourDurationMinutes * 60,
      happyHourCountToday: updated.happyHourCountToday,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * GET /api/v1/creators/me/status
 * Returns creator's active boost & happy-hour status so Creator Studio restores toggles on restart.
 */
creatorRouter.get('/me/status', requireAuth, async (req, res) => {
  try {
    const authUserId = (req as any).authUserId as string;
    const settings = await getAppSettings();
    const creator = await prisma.creator.findUnique({ where: { userId: authUserId } });
    if (!creator) {
      return res.status(404).json({ success: false, error: 'Creator profile not found' });
    }

    const now = new Date();
    const isBoosted = Boolean(creator.boostUntil && creator.boostUntil > now);
    const rateMeta = computeEffectiveRate(creator.videoCallPrice, creator.happyHourUntil, settings.happyHourDiscountPercent);

    return res.json({
      success: true,
      isOnline: creator.isOnline,
      isBoosted,
      boostUntil: isBoosted ? creator.boostUntil!.toISOString() : null,
      boostRemainingSeconds: isBoosted ? Math.ceil((creator.boostUntil!.getTime() - now.getTime()) / 1000) : 0,
      ...rateMeta,
      happyHourRemainingSeconds: rateMeta.isHappyHour
        ? Math.ceil((creator.happyHourUntil!.getTime() - now.getTime()) / 1000)
        : 0,
      videoCallPrice: creator.videoCallPrice,
      voiceCallPrice: creator.voiceCallPrice,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * GET /api/v1/creators/call-requests
 * Returns pending call requests sent to the authenticated creator.
 */
creatorRouter.get('/call-requests', requireAuth, async (req, res) => {
  try {
    const authUserId = (req as any).authUserId as string;
    const creator = await prisma.creator.findUnique({ where: { userId: authUserId } });
    if (!creator) {
      return res.status(404).json({ success: false, error: 'Creator profile not found' });
    }

    const requests = await prisma.callRequest.findMany({
      where: {
        creatorId: creator.id,
        status: 'PENDING',
      },
      orderBy: { createdAt: 'desc' },
      take: 30,
    });

    const userIds = Array.from(new Set(requests.map((r) => r.fromUserId)));
    const users = await prisma.user.findMany({
      where: { id: { in: userIds }, isActive: true },
      include: { profile: true },
    });
    const userMap = new Map(users.map((u) => [u.id, u]));

    const notifications = await prisma.notification.findMany({
      where: {
        userId: creator.userId,
        type: 'CALL_REQUEST',
        actorUserId: { in: userIds },
      },
      orderBy: { createdAt: 'desc' },
      take: 60,
    });
    const durationMap = new Map<string, number>();
    for (const n of notifications) {
      if (n.actorUserId && !durationMap.has(n.actorUserId)) {
        const d = (n.data as any)?.durationMinutes;
        const parsed = Number(d);
        if (parsed === 3 || parsed === 5 || parsed === 10) {
          durationMap.set(n.actorUserId, parsed);
        }
      }
    }

    const items = requests
      .map((r) => {
        const u = userMap.get(r.fromUserId);
        if (!u) return null;
        const p = u.profile;
        const photo = p?.avatarUrl || p?.galleryPhotos?.[0] || '';
        const durationMinutes = durationMap.get(r.fromUserId) ?? 3;
        return {
          id: r.id,
          fromUserId: r.fromUserId,
          status: r.status,
          durationMinutes,
          createdAt: r.createdAt.toISOString(),
          user: {
            id: u.id,
            name: p?.name || 'LinkUp Member',
            age: p?.age ?? 22,
            city: p?.city || '',
            photoUrl: photo,
            isVerified: Boolean(p?.phoneVerified),
            readyToCall: true,
          },
        };
      })
      .filter(Boolean);

    return res.json({ success: true, requests: items });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * POST /api/v1/creators/call-requests/:requestId/accept
 * Creator accepts a pending call request: creates CallSession and rings the fan's phone.
 */
creatorRouter.post('/call-requests/:requestId/accept', requireAuth, async (req, res) => {
  try {
    const authUserId = (req as any).authUserId as string;
    const requestId = String(req.params.requestId);

    const [creator, callRequest, settings] = await Promise.all([
      prisma.creator.findUnique({
        where: { userId: authUserId },
        include: { user: { include: { profile: true } } },
      }),
      prisma.callRequest.findUnique({
        where: { id: requestId },
      }),
      getAppSettings(),
    ]);

    if (!creator || !creator.user.isActive) {
      return res.status(404).json({ success: false, error: 'Creator profile not found' });
    }
    if (!callRequest || callRequest.creatorId !== creator.id) {
      return res.status(404).json({ success: false, error: 'Call request not found' });
    }
    if (callRequest.status !== 'PENDING') {
      return res.status(409).json({ success: false, error: 'Call request is no longer pending' });
    }
    if (!creator.isAvailable) {
      return res.status(409).json({ success: false, error: 'You are already in an active call' });
    }
    if (!settings.isVideoConnectionEnabled) {
      return res.status(403).json({
        success: false,
        error: 'Video connections are temporarily disabled for administrative maintenance',
      });
    }

    const bodyDuration = Number(req.body?.durationMinutes);
    const hasBodyDuration = bodyDuration === 3 || bodyDuration === 5 || bodyDuration === 10;

    const [activeCall, fanUser, blocked, fanWallet, latestNotif] = await Promise.all([
      prisma.callSession.findFirst({
        where: { creatorId: creator.id, status: { in: ['ACTIVE', 'CONNECTED'] } },
        select: { id: true },
      }),
      prisma.user.findUnique({
        where: { id: callRequest.fromUserId },
        include: { profile: true },
      }),
      isBlockedBetween(creator.userId, callRequest.fromUserId),
      prisma.wallet.findUnique({ where: { userId: callRequest.fromUserId } }),
      hasBodyDuration
        ? Promise.resolve(null)
        : prisma.notification.findFirst({
            where: { userId: creator.userId, actorUserId: callRequest.fromUserId, type: 'CALL_REQUEST' },
            orderBy: { createdAt: 'desc' },
          }),
    ]);

    if (activeCall) {
      return res.status(409).json({ success: false, error: 'You are already in an active call' });
    }
    if (!fanUser || !fanUser.isActive) {
      return res.status(404).json({ success: false, error: 'User not found' });
    }
    if (blocked) {
      return res.status(403).json({ success: false, error: 'Cannot call this user' });
    }

    const ratePerMin = computeEffectiveRate(
      creator.videoCallPrice,
      creator.happyHourUntil,
      settings.happyHourDiscountPercent,
    ).effectiveRatePerMin;
    const minRequiredCoins = ratePerMin * settings.minBalanceMinutes;
    if (!fanWallet) {
      return res.status(404).json({ success: false, error: 'User wallet not found' });
    }
    if (fanWallet.isFrozen || settings.isFreezeBalance) {
      return res.status(403).json({ success: false, error: 'User coin balance is currently frozen' });
    }
    const io = req.app.get('io');
    if (fanWallet.balance < minRequiredCoins) {
      await prisma.callRequest.updateMany({
        where: { id: callRequest.id, status: 'PENDING' },
        data: { status: 'CANCELLED' },
      });
      if (io) {
        const cancelPayload = {
          requestId: callRequest.id,
          creatorId: creator.id,
          fromUserId: fanUser.id,
          status: 'CANCELLED',
          reason: 'INSUFFICIENT_COINS',
        };
        io.to(`user_${fanUser.id}`).emit('call_request:updated', cancelPayload);
        io.to(`user_${creator.userId}`).emit('call_request:updated', cancelPayload);
      }
      return res.status(402).json({
        success: false,
        code: 'INSUFFICIENT_COINS',
        error: `User needs at least ${minRequiredCoins} Coins to start this call.`,
        requiredCoins: minRequiredCoins,
        currentBalance: fanWallet.balance,
      });
    }

    const safeCreator = creator.userId.replace(/[^a-zA-Z0-9]/g, '').substring(0, 8);
    const safeTarget = fanUser.id.replace(/[^a-zA-Z0-9]/g, '').substring(0, 8);
    const agoraChannel = `req_${safeCreator}_${safeTarget}_${Date.now()}`;
    const tokens = generateAgoraTokens(agoraChannel, 0, 0, 7200);

    let requestedDuration = hasBodyDuration ? bodyDuration : 0;
    if (!requestedDuration) {
      const notifDuration = Number((latestNotif?.data as any)?.durationMinutes);
      requestedDuration = (notifDuration === 3 || notifDuration === 5 || notifDuration === 10) ? notifDuration : 3;
    }

    const callSession = await prisma.$transaction(async (tx) => {
      const claim = await tx.callRequest.updateMany({
        where: { id: callRequest.id, status: 'PENDING' },
        data: { status: 'NOTIFIED', notifiedAt: new Date() },
      });
      if (claim.count === 0) {
        return null;
      }
      return tx.callSession.create({
        data: {
          callerId: fanUser.id,
          payerId: fanUser.id,
          creatorId: creator.id,
          callType: 'VIDEO',
          ratePerMin,
          durationMinutes: Math.min(requestedDuration, settings.maxCallDurationMinutes),
          status: 'RINGING',
          agoraChannel,
          initiatedBy: 'CREATOR',
        },
      });
    }, { maxWait: 10000, timeout: 15000 });

    if (!callSession) {
      return res.status(409).json({ success: false, error: 'Call request is no longer pending' });
    }

    const creatorName = creator.user.profile?.name || 'LinkUp Creator';
    const creatorAvatar = creator.user.profile?.avatarUrl || creator.user.profile?.galleryPhotos?.[0] || '';

    if (io) {
      const updatedPayload = {
        requestId: callRequest.id,
        creatorId: creator.id,
        fromUserId: fanUser.id,
        status: 'ACCEPTED',
        callId: callSession.id,
      };
      io.to(`user_${fanUser.id}`).emit('call_request:updated', updatedPayload);
      io.to(`user_${creator.userId}`).emit('call_request:updated', updatedPayload);
      io.to(`user_${fanUser.id}`).emit('call:incoming', {
        callId: callSession.id,
        callerId: creator.userId,
        callerName: creatorName,
        callerAvatar: creatorAvatar,
        creatorId: creator.id,
        callType: callSession.callType,
        agoraAppId: tokens.appId,
        agoraChannel: tokens.channelName,
        agoraToken: tokens.callerToken,
        ratePerMin,
        isCreatorInvite: true,
      });
    }

    notify({
      userId: fanUser.id,
      type: 'INCOMING_CALL',
      title: 'Incoming video call',
      body: `${creatorName} accepted your call request`,
      actorUserId: creator.userId,
      channel: 'CALL',
      data: {
        callId: callSession.id,
        callerId: creator.userId,
        callerName: creatorName,
        callerPhoto: creatorAvatar,
        callerAge: String(creator.age ?? 22),
        isInvite: 'true',
        rateLabel: `${ratePerMin} Coins/min`,
        readyToCall: 'true',
      },
    }).catch(() => {});

    logStructured('CALL', 'CALL_REQUEST_ACCEPTED', {
      requestId: callRequest.id,
      callId: callSession.id,
      creatorId: creator.id,
      fanUserId: fanUser.id,
    });

    return res.json({
      success: true,
      callId: callSession.id,
      agoraAppId: tokens.appId,
      agoraChannel: tokens.channelName,
      agoraToken: tokens.creatorToken,
      ratePerMin,
      targetUserId: fanUser.id,
      targetUserName: fanUser.profile?.name || 'LinkUp Member',
      targetUserPhoto: fanUser.profile?.avatarUrl || fanUser.profile?.galleryPhotos?.[0] || '',
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * POST /api/v1/creators/call-requests/:requestId/decline
 * Creator declines a pending call request.
 */
creatorRouter.post('/call-requests/:requestId/decline', requireAuth, async (req, res) => {
  try {
    const authUserId = (req as any).authUserId as string;
    const requestId = String(req.params.requestId);
    const creator = await prisma.creator.findUnique({ where: { userId: authUserId } });
    if (!creator) {
      return res.status(404).json({ success: false, error: 'Creator profile not found' });
    }

    const callRequest = await prisma.callRequest.findUnique({ where: { id: requestId } });
    if (!callRequest || callRequest.creatorId !== creator.id) {
      return res.status(404).json({ success: false, error: 'Call request not found' });
    }

    await prisma.callRequest.update({
      where: { id: requestId },
      data: { status: 'CANCELLED' },
    });

    const io = req.app.get('io');
    if (io) {
      const declinePayload = {
        requestId,
        creatorId: creator.id,
        fromUserId: callRequest.fromUserId,
        status: 'DECLINED',
        reason: 'CREATOR_DECLINED',
      };
      io.to(`user_${callRequest.fromUserId}`).emit('call_request:updated', declinePayload);
      io.to(`user_${creator.userId}`).emit('call_request:updated', declinePayload);
    }

    return res.json({ success: true });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * POST /api/v1/creators/call-requests/:requestId/cancel
 * Fan cancels their own pending call request.
 */
creatorRouter.post('/call-requests/:requestId/cancel', requireAuth, async (req, res) => {
  try {
    const authUserId = (req as any).authUserId as string;
    const requestId = String(req.params.requestId);

    const callRequest = await prisma.callRequest.findUnique({
      where: { id: requestId },
    });
    if (!callRequest || callRequest.fromUserId !== authUserId) {
      return res.status(404).json({ success: false, error: 'Call request not found' });
    }
    if (callRequest.status !== 'PENDING') {
      return res.json({
        cancelled: callRequest.status === 'CANCELLED',
        success: true,
        status: callRequest.status,
      });
    }

    const [, creator] = await Promise.all([
      prisma.callRequest.updateMany({
        where: { id: requestId, status: 'PENDING' },
        data: { status: 'CANCELLED' },
      }),
      prisma.creator.findUnique({
        where: { id: callRequest.creatorId },
        select: { id: true, userId: true },
      }),
    ]);

    const io = req.app.get('io');
    if (io) {
      const cancelPayload = {
        requestId,
        creatorId: callRequest.creatorId,
        fromUserId: authUserId,
        status: 'CANCELLED',
        reason: 'USER_CANCELLED',
      };
      io.to(`user_${authUserId}`).emit('call_request:updated', cancelPayload);
      if (creator?.userId) {
        io.to(`user_${creator.userId}`).emit('call_request:updated', cancelPayload);
      }
    }

    return res.json({ cancelled: true, success: true, status: 'CANCELLED' });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * POST /api/v1/creators/apply
 * User applies to become a Creator -> Enters PENDING_VERIFICATION queue for Admin approval
 */
creatorRouter.post('/apply', async (req, res) => {
  try {
    const {
      userId,
      legalName,
      age = 21,
      profession = 'Lifestyle & Dating',
      bio,
      photoUrl,
      galleryPhotos = [],
      govtIdType = 'Aadhaar Card',
      govtIdFrontUrl,
      govtIdBackUrl,
      selfieUrl,
      socialHandle,
      payoutUpiId,
      videoCallPrice = 500,
      voiceCallPrice = 300,
      languages = ['English', 'Tamil'],
      tags = ['Lifestyle', 'Dating'],
      subscriptionPlan = 'MONTHLY_299',
    } = req.body;

    let targetUserId = userId;
    const authHeader = req.headers.authorization;
    if (authHeader && authHeader.startsWith('Bearer ')) {
      try {
        const decoded = jwt.verify(authHeader.substring(7), JWT_SECRET) as any;
        if (decoded?.userId) {
          targetUserId = decoded.userId;
        }
      } catch (_) {}
    }

    const isUuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(targetUserId);
    if (!isUuid) {
      const existing = await prisma.user.findFirst({
        include: { profile: true },
        orderBy: { createdAt: 'desc' },
      });
      targetUserId = existing ? existing.id : crypto.randomUUID();
    }

    let user = await prisma.user.findUnique({
      where: { id: targetUserId },
      include: { profile: true },
    });

    if (!user) {
      user = await prisma.user.create({
        data: {
          id: targetUserId,
          phone: `+91${Math.floor(6000000000 + Math.random() * 3999999999)}`,
          role: 'USER',
          profile: {
            create: {
              name: legalName || 'Creator Applicant',
              bio: bio || '',
              avatarUrl: photoUrl || '',
              galleryPhotos: Array.isArray(galleryPhotos) ? galleryPhotos.filter(Boolean) : [],
            },
          },
        },
        include: { profile: true },
      });
    }

    const existingApp = await prisma.creatorApplication.findFirst({
      where: { userId: targetUserId },
      orderBy: { createdAt: 'desc' },
    });

    const appData = {
      legalName: legalName || user.profile?.name || 'Applicant',
      age: Number(age) || 21,
      profession: String(profession).trim(),
      bio: bio || user.profile?.bio || '',
      photoUrl: photoUrl || user.profile?.avatarUrl || '',
      govtIdType,
      govtIdFrontUrl,
      govtIdBackUrl,
      selfieUrl,
      socialHandle,
      payoutUpiId: payoutUpiId || '',
      videoCallPrice: Number(videoCallPrice) || 500,
      voiceCallPrice: Number(voiceCallPrice) || 300,
      languages: Array.isArray(languages) ? languages : ['English', 'Tamil'],
      tags: Array.isArray(tags) ? tags : ['Lifestyle', 'Dating'],
      subscriptionPlan,
      subscriptionPaid: true,
      status: 'PENDING_VERIFICATION' as const,
      rejectionReason: null,
    };

    const application = existingApp
      ? await prisma.creatorApplication.update({
          where: { id: existingApp.id },
          data: appData,
        })
      : await prisma.creatorApplication.create({
          data: {
            userId: targetUserId,
            ...appData,
          },
        });

    const parsedGallery = Array.isArray(galleryPhotos) ? galleryPhotos.filter(Boolean) : [];
    if (bio || photoUrl || parsedGallery.length > 0) {
      await prisma.userProfile.updateMany({
        where: { userId: targetUserId },
        data: {
          ...(bio && { bio }),
          ...(photoUrl && { avatarUrl: photoUrl }),
          ...(parsedGallery.length > 0 && { galleryPhotos: parsedGallery }),
        },
      });
    }

    console.log(`[CREATOR] Application submitted by ${application.legalName} (${userId}). Sent to Admin Queue.`);

    return res.json({
      success: true,
      status: 'PENDING_VERIFICATION',
      message: 'Application submitted successfully! Your creator profile is now under Admin review.',
      application,
    });
  } catch (error: any) {
    console.error('[CREATOR] Application error:', error);
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * POST /api/v1/creators/register
 * Legacy direct registration fallback
 */
creatorRouter.post('/register', async (req, res) => {
  try {
    const {
      userId,
      profession = 'Creator',
      videoCallPrice = 500,
      voiceCallPrice = 300,
      photoPrice = 200,
      tier = 'VIP',
      tags = ['Lifestyle', 'Creator'],
      languages = ['English', 'Tamil'],
      bio,
    } = req.body;

    if (!userId) {
      return res.status(400).json({ success: false, error: 'userId is required' });
    }

    let user = await prisma.user.findUnique({ where: { id: userId } });
    if (!user) {
      user = await prisma.user.create({
        data: {
          id: userId,
          phone: `+91${Math.floor(6000000000 + Math.random() * 3999999999)}`,
          role: 'CREATOR',
          profile: {
            create: {
              name: 'Creator Applicant',
              bio: bio || '',
            },
          },
        },
      });
    }

    // Auto-create application and auto-approve for backward compatibility
    const creator = await prisma.creator.upsert({
      where: { userId },
      update: {
        profession,
        videoCallPrice: Number(videoCallPrice),
        voiceCallPrice: Number(voiceCallPrice),
        photoPrice: Number(photoPrice),
        tier,
        tags,
        languages,
        isActive: true,
        isApproved: true,
        isOnline: true,
        isAvailable: true,
      },
      create: {
        userId,
        profession,
        videoCallPrice: Number(videoCallPrice),
        voiceCallPrice: Number(voiceCallPrice),
        photoPrice: Number(photoPrice),
        tier,
        tags,
        languages,
        isActive: true,
        isApproved: true,
        isOnline: true,
        isAvailable: true,
      },
    });

    await prisma.user.update({
      where: { id: userId },
      data: { role: 'CREATOR', isVerified: true },
    });

    invalidateCreatorsCache();
    const io = req.app.get('io');
    if (io) {
      io.emit('creators:refresh', { creatorId: creator.id, action: 'created' });
    }

    return res.json({
      success: true,
      message: 'Successfully registered as a Creator!',
      creator,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * POST /api/v1/creators/toggle-online
 */
creatorRouter.post('/toggle-online', requireAuth, async (req, res) => {
  try {
    const authUserId = (req as any).authUserId as string;
    const { isOnline } = req.body;

    const creator = await prisma.creator.update({
      where: { userId: authUserId },
      data: { isOnline: Boolean(isOnline) },
      include: { user: { include: { profile: { select: { name: true } } } } },
    });
    invalidateCreatorsCache();

    const io = req.app.get('io');
    if (io) {
      io.emit('creator:status_change', {
        creatorId: creator.id,
        isOnline: creator.isOnline,
        isAvailable: creator.isAvailable,
        isBusy: Boolean(creator.isOnline && !creator.isAvailable),
      });
    }

    if (creator.isOnline) {
      const twentyFourHoursAgo = new Date(Date.now() - 24 * 60 * 60 * 1000);
      const pendingRequests = await prisma.callRequest.findMany({
        where: {
          creatorId: creator.id,
          status: 'PENDING',
          createdAt: { gte: twentyFourHoursAgo },
        },
      });
      if (pendingRequests.length > 0) {
        const creatorName = creator.user.profile?.name || 'Creator';
        const now = new Date();
        await prisma.callRequest.updateMany({
          where: { id: { in: pendingRequests.map((r) => r.id) } },
          data: { status: 'NOTIFIED', notifiedAt: now },
        });
        for (const reqItem of pendingRequests) {
          notify({
            userId: reqItem.fromUserId,
            type: 'CREATOR_ONLINE',
            title: 'Creator is online',
            body: `${creatorName} is online now`,
            actorUserId: creator.userId,
            channel: 'SOCIAL',
            data: { deepLink: 'creator_detail', creatorId: creator.id },
          }).catch(() => {});
        }
      }
    }

    return res.json({ success: true, isOnline: creator.isOnline });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * PUT /api/v1/creators/rates
 * Creator updates their own rates
 */
creatorRouter.put('/rates', async (req, res) => {
  try {
    const authUserId = extractBearerUserId(req);
    const { userId: bodyUserId, videoCallPrice, voiceCallPrice, photoPrice } = req.body;
    const userId = authUserId || bodyUserId;
    if (!userId) {
      return res.status(400).json({ success: false, error: 'userId is required' });
    }

    const settings = await getAppSettings();
    const clampRate = (val: unknown) =>
      Math.min(Math.max(Math.round(Number(val)), settings.minCallRate), settings.maxCallRate);

    const creator = await prisma.creator.update({
      where: { userId: String(userId) },
      data: {
        ...(videoCallPrice !== undefined && { videoCallPrice: clampRate(videoCallPrice) }),
        ...(voiceCallPrice !== undefined && { voiceCallPrice: clampRate(voiceCallPrice) }),
        ...(photoPrice !== undefined && { photoPrice: Math.max(10, Math.round(Number(photoPrice))) }),
      },
    });
    invalidateCreatorsCache();
    const io = req.app.get('io');
    if (io) {
      io.emit('creators:refresh', { creatorId: creator.id, action: 'updated' });
    }

    logStructured('CREATOR', 'RATES_UPDATED', {
      userId,
      videoCallPrice: creator.videoCallPrice,
      voiceCallPrice: creator.voiceCallPrice,
    });

    return res.json({ success: true, creator });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * GET /api/v1/creators/studio-stats
 * Real-time stats for the Creator Studio: who called, earnings, likes, rates
 */
creatorRouter.get('/studio-stats', async (req, res) => {
  try {
    const authUserId = extractBearerUserId(req);
    const userId = authUserId || (req.query.userId ? String(req.query.userId) : null);
    if (!userId) {
      return res.status(400).json({ success: false, error: 'userId is required' });
    }

    const creator = await prisma.creator.findUnique({
      where: { userId: String(userId) },
      include: {
        user: {
          include: {
            profile: true,
            creatorApplications: {
              orderBy: { createdAt: 'desc' },
              take: 1,
            },
          },
        },
        incomingCalls: {
          include: {
            caller: {
              include: { profile: true },
            },
          },
          orderBy: { createdAt: 'desc' },
          take: 30,
        },
      },
    });

    if (!creator) {
      return res.status(404).json({ success: false, error: 'Creator profile not found' });
    }

    const application = creator.user.creatorApplications[0];
    const settings = await getAppSettings();
    const withdrawRate = Number(settings.withdrawRateInrPerCoin);
    const shareFraction = settings.creatorSharePercent / 100;

    // Compute real lifetime earnings from CREATOR_CREDIT ledger + accurate call counts
    const [creatorWallet, earningsAgg, totalCallsCount, completedCallsRows] = await Promise.all([
      prisma.wallet.findUnique({ where: { userId: creator.userId } }),
      prisma.walletTransaction.aggregate({
        where: { userId: creator.userId, type: 'CREATOR_CREDIT', status: 'COMPLETED' },
        _sum: { coins: true },
      }),
      prisma.callSession.count({
        where: {
          creatorId: creator.id,
          status: { in: ['ACTIVE', 'CONNECTED', 'COMPLETED', 'ENDED'] },
        },
      }),
      prisma.callSession.findMany({
        where: {
          creatorId: creator.id,
          status: { in: ['COMPLETED', 'ENDED'] },
        },
        select: { durationSecs: true, totalCoins: true },
      }),
    ]);

    const totalCalls = totalCallsCount;
    const totalDurationSecs = completedCallsRows.reduce((acc, c) => acc + c.durationSecs, 0);
    const totalCoinsGross = completedCallsRows.reduce((acc, c) => acc + c.totalCoins, 0);
    const creatorCoinsEarned = earningsAgg._sum.coins ?? Math.round(totalCoinsGross * shareFraction);
    const totalEarningsInr = (creatorCoinsEarned * withdrawRate).toFixed(2);
    const availableBalance = creatorWallet?.balance ?? 0;

    const callersList = creator.incomingCalls.map((c) => ({
      id: c.id,
      callerId: c.callerId,
      callerName: c.caller.profile?.name || 'LinkUp User',
      callerAvatar: sanitizeUrl(c.caller.profile?.avatarUrl || c.caller.profile?.galleryPhotos?.[0] || ''),
      callType: c.callType,
      durationSecs: c.durationSecs,
      durationFormatted: `${Math.floor(c.durationSecs / 60)}m ${c.durationSecs % 60}s`,
      coinsEarned: Math.round(c.totalCoins * shareFraction),
      status: c.status,
      createdAt: c.createdAt,
    }));

    const formatRelativeTime = (date: Date) => {
      const diffMs = Date.now() - date.getTime();
      const mins = Math.floor(diffMs / 60000);
      if (mins < 1) return 'Just now';
      if (mins < 60) return `${mins}m ago`;
      const hrs = Math.floor(mins / 60);
      if (hrs < 24) return `${hrs}h ago`;
      const days = Math.floor(hrs / 24);
      return `${days}d ago`;
    };

    // Query real user interactions (likes & follows) for this creator
    const [blockedIds, interactions] = await Promise.all([
      getBlockedUserIds(creator.userId),
      prisma.creatorInteraction.findMany({
        where: {
          creatorId: creator.id,
          OR: [{ liked: true }, { followed: true }],
        },
        include: {
          user: {
            include: {
              profile: true,
              wallet: { select: { balance: true } },
            },
          },
        },
        orderBy: { updatedAt: 'desc' },
        take: 100,
      }),
    ]);

    const hhRate = computeEffectiveRate(
      creator.videoCallPrice,
      creator.happyHourUntil,
      settings.happyHourDiscountPercent,
    ).effectiveRatePerMin;
    const minRequiredCoins = hhRate * settings.minBalanceMinutes;

    const fansList = interactions
      .filter((item) => {
        if (blockedIds.has(item.userId)) return false;
        if (!item.user.isActive) return false;
        const p = item.user.profile;
        return Boolean(p?.isPublished);
      })
      .map((item) => {
        const p = item.user.profile;
        const rawGallery = (p?.galleryPhotos || []).map(sanitizeUrl).filter(Boolean);
        const rawAvatar = sanitizeUrl(p?.avatarUrl || rawGallery[0] || '');
        const actionType =
          item.liked && item.followed
            ? 'Liked & Followed you'
            : item.followed
              ? 'Started Following you'
              : 'Liked your profile';
        const canAffordCall = (item.user.wallet?.balance ?? 0) >= minRequiredCoins;
        return {
          id: item.id,
          userId: item.userId,
          name: p?.name || 'LinkUp Member',
          age: p?.age || 22,
          avatar: rawAvatar,
          city: p?.hideCity ? '' : (p?.city || 'India'),
          state: p?.state || '',
          country: p?.country || 'India',
          bio: p?.bio || '',
          work: p?.work || '',
          education: p?.education || '',
          lookingFor: p?.lookingFor || 'Video Hangouts',
          prompts: p?.prompts ?? [],
          galleryPhotos: rawGallery.length > 0 ? rawGallery : (rawAvatar ? [rawAvatar] : []),
          interests: p?.interests || [],
          languages: p?.languages || [],
          canAffordCall,
          profileCompleteness: p?.profileCompleteness ?? 0,
          type: actionType,
          action: item.followed ? 'follow' : 'like',
          liked: item.liked,
          followed: item.followed,
          time: formatRelativeTime(item.updatedAt),
          timestamp: item.updatedAt.getTime(),
        };
      })
      .sort((a, b) => {
        if (a.canAffordCall !== b.canAffordCall) return a.canAffordCall ? -1 : 1;
        if (a.profileCompleteness !== b.profileCompleteness) {
          return b.profileCompleteness - a.profileCompleteness;
        }
        return b.timestamp - a.timestamp;
      })
      .slice(0, 50);

    const realLikesCount = creator.likesCount;
    const realFollowersCount = creator.followers && !creator.followers.includes('K') ? creator.followers : '0';
    const creatorPhoto = sanitizeUrl(
      creator.user.profile?.avatarUrl ||
        application?.photoUrl ||
        creator.user.profile?.galleryPhotos?.[0] ||
        '',
    );

    return res.json({
      success: true,
      data: {
        creatorId: creator.id,
        userId: creator.userId,
        name: creator.user.profile?.name || application?.legalName || 'Creator',
        photoUrl: creatorPhoto,
        profession: creator.profession,
        isOnline: creator.isOnline,
        tier: creator.tier,
        payoutUpiId: application?.payoutUpiId || '',
        rates: {
          videoCallPrice: creator.videoCallPrice,
          voiceCallPrice: creator.voiceCallPrice,
          photoPrice: creator.photoPrice,
        },
        stats: {
          totalCalls,
          completedCalls: completedCallsRows.length,
          totalDurationMinutes: Math.round(totalDurationSecs / 60),
          creatorCoinsEarned,
          availableBalance,
          totalEarningsInr,
          profileLikes: realLikesCount,
          followers: realFollowersCount,
          rating: creator.reviewCount > 0 ? Number(creator.rating) : null,
          reviewCount: creator.reviewCount,
        },
        recentCallers: callersList,
        recentFans: fansList,
      },
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * GET /api/v1/creators/:id
 * Get single creator profile (must remain AFTER static GET routes like /studio-stats)
 */
creatorRouter.get('/:id', async (req, res) => {
  try {
    const { id } = req.params;
    const settings = await getAppSettings();
    const creator = await prisma.creator.findUnique({
      where: { id },
      include: {
        user: {
          include: { profile: true },
        },
      },
    });

    if (!creator) {
      return res.status(404).json({ success: false, error: 'Creator not found' });
    }

    const now = new Date();
    const isBoosted = Boolean(creator.boostUntil && creator.boostUntil > now);
    const rateMeta = computeEffectiveRate(creator.videoCallPrice, creator.happyHourUntil, settings.happyHourDiscountPercent);

    const rawGallery = (creator.user.profile?.galleryPhotos || []).map(sanitizeUrl).filter(Boolean);
    const primaryPhoto = sanitizeUrl(creator.user.profile?.avatarUrl || rawGallery[0] || '');
    const galleryPhotos = Array.from(new Set([primaryPhoto, ...rawGallery])).filter(Boolean);

    return res.json({
      success: true,
      data: {
        id: creator.id,
        userId: creator.userId,
        name: creator.user.profile?.name,
        age: creator.age || 23,
        photoUrl: primaryPhoto,
        galleryPhotos,
        isOnline: creator.isOnline,
        isAvailable: creator.isAvailable,
        isBusy: Boolean(creator.isOnline && !creator.isAvailable),
        gender: deriveCreatorGender(creator.tags),
        isVerified: creator.user.isVerified,
        bio: creator.user.profile?.bio,
        videoCallPrice: creator.videoCallPrice,
        voiceCallPrice: creator.voiceCallPrice,
        photoPrice: creator.photoPrice,
        effectiveRatePerMin: rateMeta.effectiveRatePerMin,
        originalRatePerMin: rateMeta.originalRatePerMin,
        isHappyHour: rateMeta.isHappyHour,
        happyHourEndsAt: rateMeta.happyHourEndsAt,
        isBoosted,
        boostUntil: isBoosted ? creator.boostUntil!.toISOString() : null,
        rating: creator.reviewCount > 0 ? Number(creator.rating) : null,
        reviewCount: creator.reviewCount,
        likesCount: creator.likesCount,
        profession: creator.profession,
        followers: creator.followers,
        tier: creator.tier,
        location: `${creator.user.profile?.city || 'Chennai'}, India`,
        tags: creator.tags,
        languages: creator.languages,
        isFeatured: creator.isFeatured || isBoosted,
      },
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * POST /api/v1/creators/:id/interact
 * Persist real-time Like or Follow interaction from a User to a Creator
 */
creatorRouter.post('/:id/interact', async (req, res) => {
  try {
    const creatorId = String(req.params.id);
    const { userId, action, active } = req.body;
    const authUserId = extractBearerUserId(req);
    const effectiveUserId = authUserId || (userId ? String(userId).trim() : '');

    if (!effectiveUserId || !['like', 'follow'].includes(String(action))) {
      return res.status(400).json({ success: false, error: 'userId and valid action (like|follow) are required' });
    }

    const creator = await prisma.creator.findFirst({
      where: {
        OR: [{ id: creatorId }, { userId: creatorId }],
      },
    });

    if (!creator) {
      return res.status(404).json({ success: false, error: 'Creator not found' });
    }

    const isActive = Boolean(active);
    const updateField = action === 'like' ? { liked: isActive } : { followed: isActive };

    await prisma.creatorInteraction.upsert({
      where: {
        userId_creatorId: {
          userId: effectiveUserId,
          creatorId: creator.id,
        },
      },
      update: updateField,
      create: {
        userId: effectiveUserId,
        creatorId: creator.id,
        liked: action === 'like' ? isActive : false,
        followed: action === 'follow' ? isActive : false,
      },
    });

    const [likesCount, followersCount] = await Promise.all([
      prisma.creatorInteraction.count({ where: { creatorId: creator.id, liked: true } }),
      prisma.creatorInteraction.count({ where: { creatorId: creator.id, followed: true } }),
    ]);

    await prisma.creator.update({
      where: { id: creator.id },
      data: {
        likesCount,
        followers: String(followersCount),
      },
    });
    invalidateCreatorsCache();
    const io = req.app.get('io');
    if (io) {
      io.emit('creator:interaction', {
        creatorId: creator.id,
        likesCount,
        followersCount,
      });
    }

    // Notification triggers:
    // - Follow: notify creator (collapsed if > 5 follow pushes in 10 mins)
    // - Like: store CreatorLikeEvent for 15-min digest job
    if (isActive && effectiveUserId !== creator.userId) {
      if (action === 'follow') {
        const tenMinsAgo = new Date(Date.now() - 10 * 60 * 1000);
        const recentFollows = await prisma.notification.count({
          where: {
            userId: creator.userId,
            type: 'FOLLOW',
            createdAt: { gte: tenMinsAgo },
          },
        });
        const actorProfile = await prisma.userProfile.findUnique({
          where: { userId: effectiveUserId },
          select: { name: true },
        });
        const actorName = actorProfile?.name || 'Someone';
        if (recentFollows <= 5) {
          notify({
            userId: creator.userId,
            type: 'FOLLOW',
            title: 'New follower',
            body: `${actorName} started following you`,
            actorUserId: effectiveUserId,
            channel: 'SOCIAL',
            data: { deepLink: 'fan_profile', fanUserId: effectiveUserId },
          }).catch(() => {});
        } else if (recentFollows === 6) {
          notify({
            userId: creator.userId,
            type: 'FOLLOW',
            title: 'New followers',
            body: `${actorName} and others started following you`,
            actorUserId: effectiveUserId,
            channel: 'SOCIAL',
            data: { deepLink: 'creator_fans' },
          }).catch(() => {});
        }
      } else if (action === 'like') {
        await prisma.creatorLikeEvent.create({
          data: {
            creatorId: creator.id,
            likerUserId: effectiveUserId,
          },
        }).catch(() => {});
      }
    }

    return res.json({
      success: true,
      likesCount,
      followers: String(followersCount),
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * POST /api/v1/creators/:id/request-call
 * User (fan) requests an offline/busy creator to come online for a call.
 */
creatorRouter.post('/:id/request-call', requireAuth, async (req, res) => {
  try {
    const fanUserId = (req as any).authUserId as string;
    const creatorParam = String(req.params.id);
    const rawDuration = Number(req.body?.durationMinutes);
    const durationMinutes = (rawDuration === 3 || rawDuration === 5 || rawDuration === 10) ? rawDuration : 3;
    const oneDayAgo = new Date(Date.now() - 24 * 60 * 60 * 1000);

    const [creator, settings, fanWallet, fanProfile, dailyCount] = await Promise.all([
      prisma.creator.findFirst({
        where: { OR: [{ id: creatorParam }, { userId: creatorParam }] },
        include: { user: { select: { isActive: true } } },
      }),
      getAppSettings(),
      prisma.wallet.findUnique({ where: { userId: fanUserId } }),
      prisma.userProfile.findUnique({
        where: { userId: fanUserId },
        select: { name: true, avatarUrl: true, galleryPhotos: true },
      }),
      prisma.callRequest.count({
        where: {
          fromUserId: fanUserId,
          createdAt: { gte: oneDayAgo },
        },
      }),
    ]);

    if (!creator || !creator.isActive || !creator.user.isActive) {
      return res.status(404).json({ success: false, error: 'Creator not found' });
    }
    if (creator.userId === fanUserId) {
      return res.status(400).json({ success: false, error: 'Cannot request a call with yourself' });
    }

    const ratePerMin = computeEffectiveRate(
      creator.videoCallPrice,
      creator.happyHourUntil,
      settings.happyHourDiscountPercent,
    ).effectiveRatePerMin;
    const minRequiredCoins = ratePerMin * durationMinutes;
    if (!fanWallet) {
      return res.status(404).json({ success: false, error: 'Wallet not found' });
    }
    if (fanWallet.isFrozen || settings.isFreezeBalance) {
      return res.status(403).json({ success: false, error: 'Your coin balance is currently frozen' });
    }
    if (fanWallet.balance < minRequiredCoins) {
      return res.status(402).json({
        success: false,
        code: 'INSUFFICIENT_COINS',
        error: `Minimum ${minRequiredCoins} Coins (${durationMinutes} mins) required to request a call.`,
        requiredCoins: minRequiredCoins,
        currentBalance: fanWallet.balance,
      });
    }
    if (dailyCount >= 10) {
      return res.status(429).json({
        success: false,
        error: 'Daily limit of 10 call requests reached.',
        retryAfterSeconds: 3600,
      });
    }

    const oneHourAgo = new Date(Date.now() - 60 * 60 * 1000);
    const fiveMinsAgo = new Date(Date.now() - 5 * 60 * 1000);
    const [blocked, recentSame] = await Promise.all([
      isBlockedBetween(fanUserId, creator.userId),
      prisma.callRequest.findFirst({
        where: {
          fromUserId: fanUserId,
          creatorId: creator.id,
          OR: [
            { status: 'PENDING', createdAt: { gte: oneHourAgo } },
            { status: 'NOTIFIED', notifiedAt: { gte: fiveMinsAgo } },
          ],
        },
        orderBy: { createdAt: 'desc' },
      }),
    ]);

    if (blocked) {
      return res.status(403).json({ success: false, error: 'Cannot request a call with this creator' });
    }
    if (recentSame) {
      const retryAfterSeconds = Math.max(
        1,
        Math.ceil((recentSame.createdAt.getTime() + 60 * 60 * 1000 - Date.now()) / 1000)
      );
      return res.status(429).json({
        success: false,
        error: 'You can request this creator once per hour.',
        retryAfterSeconds,
      });
    }

    const createdRequest = await prisma.callRequest.create({
      data: {
        fromUserId: fanUserId,
        creatorId: creator.id,
        status: 'PENDING',
      },
    });

    const fanName = fanProfile?.name || 'A LinkUp member';
    const fanAvatar = fanProfile?.avatarUrl || fanProfile?.galleryPhotos?.[0] || '';
    const expiresAt = new Date(createdRequest.createdAt.getTime() + 60 * 60 * 1000).toISOString();

    const io = req.app.get('io');
    if (io) {
      io.to(`user_${creator.userId}`).emit('call_request:new', {
        id: createdRequest.id,
        creatorId: creator.id,
        fromUserId: fanUserId,
        fanName,
        fanAvatar,
        durationMinutes,
        status: createdRequest.status,
        expiresAt,
        createdAt: createdRequest.createdAt.toISOString(),
      });
      io.to(`user_${creator.userId}`).emit('call:request', {
        requestId: createdRequest.id,
        fanUserId,
        fanName,
        creatorId: creator.id,
        durationMinutes,
      });
    }

    notify({
      userId: creator.userId,
      type: 'CALL_REQUEST',
      title: 'New call request',
      body: `${fanName} requested a ${durationMinutes}-min video call`,
      actorUserId: fanUserId,
      channel: 'SOCIAL',
      data: { deepLink: 'creator_calls', fanUserId, durationMinutes: String(durationMinutes) },
    }).catch(() => {});

    const nextAllowedAt = new Date(Date.now() + 60 * 60 * 1000).toISOString();
    return res.json({
      sent: true,
      success: true,
      requestId: createdRequest.id,
      expiresAt,
      nextAllowedAt,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

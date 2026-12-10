import { Router } from 'express';
import { z } from 'zod';
import { prisma } from '../lib/prisma.js';
import { extractBearerUserId, getAppSettings, logStructured, requireAuth } from '../lib/settings.js';
import { isBlockedBetween, normalizePhotos } from '../lib/profileHelpers.js';

export const usersRouter = Router();

function formatLastActiveAgo(date: Date | null | undefined): string {
  if (!date) return 'Recently active';
  const diffMs = Date.now() - date.getTime();
  const mins = Math.max(0, Math.floor(diffMs / 60000));
  if (mins < 2) return 'Active now';
  if (mins < 60) return `${mins}m ago`;
  const hours = Math.floor(mins / 60);
  if (hours < 24) return `${hours}h ago`;
  const days = Math.floor(hours / 24);
  return `${days}d ago`;
}

/**
 * GET /api/v1/users/blocked
 * Must be defined BEFORE /:id routes.
 */
usersRouter.get('/blocked', requireAuth, async (req, res) => {
  try {
    const userId = (req as any).authUserId as string;
    const blocks = await prisma.block.findMany({
      where: { blockerId: userId },
      include: {
        blocked: {
          include: {
            profile: { select: { name: true, avatarUrl: true, city: true } },
          },
        },
      },
      orderBy: { createdAt: 'desc' },
    });

    const data = blocks.map((b) => ({
      id: b.id,
      blockedUserId: b.blockedId,
      name: b.blocked.profile?.name || 'LinkUp Member',
      avatarUrl: b.blocked.profile?.avatarUrl || '',
      city: b.blocked.profile?.city || '',
      createdAt: b.createdAt,
    }));

    return res.json({ success: true, data });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * GET /api/v1/users/:id/profile
 * Role-aware profile payload. Never returns phone, email, exact location, wallet balance, earnings, or UPI ID.
 */
usersRouter.get('/:id/profile', async (req, res) => {
  try {
    const viewerId = extractBearerUserId(req) || (req.query.viewerId ? String(req.query.viewerId) : null);
    const targetParam = String(req.params.id);
    const isPreview = req.query.preview === 'true';

    // Support both userId and creatorId as :id
    let targetUser = await prisma.user.findUnique({
      where: { id: targetParam },
      include: {
        profile: true,
        creator: true,
        wallet: { select: { balance: true } },
      },
    });

    if (!targetUser) {
      const creatorById = await prisma.creator.findUnique({
        where: { id: targetParam },
        include: {
          user: {
            include: {
              profile: true,
              creator: true,
              wallet: { select: { balance: true } },
            },
          },
        },
      });
      if (creatorById) {
        targetUser = creatorById.user;
      }
    }

    if (!targetUser || !targetUser.isActive) {
      return res.status(404).json({ success: false, error: 'Profile not found' });
    }

    if (viewerId && viewerId !== targetUser.id) {
      const blocked = await isBlockedBetween(viewerId, targetUser.id);
      if (blocked) {
        return res.status(403).json({ success: false, error: 'Profile is unavailable' });
      }
    }

    const profile = targetUser.profile;
    const photos = profile ? normalizePhotos(profile.galleryPhotos, profile.avatarUrl) : [];
    const settings = await getAppSettings();
    const now = new Date();

    // Case 1: Target is an active Creator (User viewing Creator)
    if (targetUser.creator && targetUser.creator.isActive && !isPreview) {
      const c = targetUser.creator;
      const isHappyHour = Boolean(c.happyHourUntil && c.happyHourUntil > now);
      const isBoosted = Boolean(c.boostUntil && c.boostUntil > now);
      const originalRatePerMin = c.videoCallPrice;
      const effectiveRatePerMin = isHappyHour
        ? Math.max(1, Math.round((originalRatePerMin * (100 - settings.happyHourDiscountPercent)) / 100))
        : originalRatePerMin;

      const activeCall = await prisma.callSession.findFirst({
        where: { creatorId: c.id, status: { in: ['ACTIVE', 'CONNECTED'] } },
        select: { id: true },
      });
      const availability = !c.isOnline ? 'OFFLINE' : activeCall ? 'BUSY' : 'ONLINE';

      const [totalCalls, reviews] = await Promise.all([
        prisma.callSession.count({ where: { creatorId: c.id, status: { in: ['COMPLETED', 'ENDED'] } } }),
        prisma.creatorReview.findMany({
          where: { creatorId: c.id },
          orderBy: { createdAt: 'desc' },
          take: 5,
          select: {
            id: true,
            reviewerFirstName: true,
            stars: true,
            comment: true,
            createdAt: true,
          },
        }),
      ]);

      return res.json({
        success: true,
        viewerType: 'USER_VIEWING_CREATOR',
        profile: {
          userId: targetUser.id,
          creatorId: c.id,
          photos,
          name: profile?.name || 'Creator',
          age: profile?.age ?? c.age,
          verified: targetUser.isVerified || c.isApproved,
          city: profile?.city || 'India',
          category: c.profession,
          rating: c.reviewCount > 0 ? Number(c.rating) : null,
          reviewCount: c.reviewCount,
          followers: c.followers,
          responseTime: c.responseTime,
          totalCalls,
          languages: c.languages?.length ? c.languages : (profile?.languages || []),
          bio: profile?.bio || '',
          tags: c.tags || [],
          reviews,
          availability,
          lastActiveAgo: formatLastActiveAgo(profile?.lastActiveAt),
          effectiveRatePerMin,
          originalRatePerMin,
          isHappyHour,
          happyHourEndsAt: isHappyHour ? c.happyHourUntil : null,
          isBoosted,
          boostUntil: isBoosted ? c.boostUntil : null,
        },
      });
    }

    // Case 2: Creator viewing User (or Self preview)
    const isSelf = viewerId === targetUser.id;
    const isPublished = profile?.isPublished ?? (photos.length === 6);
    if (!isSelf && !isPublished) {
      return res.status(404).json({
        success: false,
        code: 'PROFILE_NOT_PUBLISHED',
        error: 'This user profile is not published yet.',
      });
    }

    let viewerInterests: string[] = [];
    let creatorEffectiveRate = settings.minCallRate;
    if (viewerId) {
      const [viewerProfile, viewerCreator] = await Promise.all([
        prisma.userProfile.findUnique({ where: { userId: viewerId }, select: { interests: true } }),
        prisma.creator.findUnique({ where: { userId: viewerId } }),
      ]);
      viewerInterests = viewerProfile?.interests || [];
      if (viewerCreator) {
        const hh = Boolean(viewerCreator.happyHourUntil && viewerCreator.happyHourUntil > now);
        creatorEffectiveRate = hh
          ? Math.max(1, Math.round((viewerCreator.videoCallPrice * (100 - settings.happyHourDiscountPercent)) / 100))
          : viewerCreator.videoCallPrice;
      }
    }

    const targetInterests = profile?.interests || [];
    const viewerSet = new Set(viewerInterests.map((i) => i.toLowerCase()));
    const mutualInterests = targetInterests.filter((i) => viewerSet.has(i.toLowerCase()));

    const [totalCalls, behaviorAgg] = await Promise.all([
      prisma.callSession.count({
        where: {
          OR: [{ callerId: targetUser.id }, { payerId: targetUser.id }],
          status: { in: ['COMPLETED', 'ENDED'] },
        },
      }),
      prisma.userBehaviorRating.aggregate({
        where: { userId: targetUser.id },
        _avg: { stars: true },
        _count: true,
      }),
    ]);

    const minRequiredCoins = creatorEffectiveRate * settings.minBalanceMinutes;
    const canAffordCall = (targetUser.wallet?.balance ?? 0) >= minRequiredCoins;
    const hideOnline = profile?.hideOnlineStatus ?? false;
    const isRecentlyActive = Boolean(
      profile?.lastActiveAt && now.getTime() - profile.lastActiveAt.getTime() < 15 * 60 * 1000
    );

    return res.json({
      success: true,
      viewerType: 'CREATOR_VIEWING_USER',
      profile: {
        userId: targetUser.id,
        photos,
        name: profile?.name || 'LinkUp Member',
        age: profile?.age ?? 22,
        verified: targetUser.isVerified || Boolean(profile?.photoVerified),
        city: profile?.hideCity ? '' : (profile?.city || ''),
        onlineDot: hideOnline ? false : isRecentlyActive,
        lookingFor: profile?.lookingFor || '',
        work: profile?.work || '',
        education: profile?.education || '',
        heightCm: profile?.heightCm ?? null,
        languages: profile?.languages || [],
        bio: profile?.bio || '',
        prompts: Array.isArray(profile?.prompts) ? profile?.prompts : [],
        interests: targetInterests,
        mutualInterests,
        phoneVerified: Boolean(profile?.phoneVerified || targetUser.phoneVerified),
        photoVerified: Boolean(profile?.photoVerified || targetUser.isVerified),
        memberSince: targetUser.createdAt,
        totalCalls,
        behaviorRating: behaviorAgg._count > 0 && behaviorAgg._avg.stars != null
          ? Number(behaviorAgg._avg.stars.toFixed(1))
          : null,
        behaviorRatingCount: behaviorAgg._count,
        canAffordCall,
        isPublished,
        profileCompleteness: profile?.profileCompleteness ?? 0,
      },
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * POST /api/v1/users/:id/block
 */
usersRouter.post('/:id/block', requireAuth, async (req, res) => {
  try {
    const blockerId = (req as any).authUserId as string;
    const blockedId = String(req.params.id);
    if (!blockedId || blockerId === blockedId) {
      return res.status(400).json({ success: false, error: 'Invalid user to block' });
    }

    await prisma.$transaction(async (tx) => {
      await tx.block.upsert({
        where: { blockerId_blockedId: { blockerId, blockedId } },
        update: {},
        create: { blockerId, blockedId },
      });

      // Cancel any pending call invites between these two users
      const blockerCreator = await tx.creator.findUnique({ where: { userId: blockerId }, select: { id: true } });
      const blockedCreator = await tx.creator.findUnique({ where: { userId: blockedId }, select: { id: true } });

      const orConditions: any[] = [];
      if (blockedCreator) {
        orConditions.push({ callerId: blockerId, creatorId: blockedCreator.id });
      }
      if (blockerCreator) {
        orConditions.push({ callerId: blockedId, creatorId: blockerCreator.id });
      }
      if (orConditions.length > 0) {
        await tx.callSession.updateMany({
          where: {
            status: { in: ['INITIATED', 'RINGING'] },
            OR: orConditions,
          },
          data: { status: 'ENDED', endedAt: new Date(), endReason: 'BLOCKED' },
        });
      }
    });

    logStructured('SAFETY', 'USER_BLOCKED', { blockerId, blockedId });
    return res.json({ success: true });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * DELETE /api/v1/users/:id/block
 */
usersRouter.delete('/:id/block', requireAuth, async (req, res) => {
  try {
    const blockerId = (req as any).authUserId as string;
    const blockedId = String(req.params.id);
    await prisma.block.deleteMany({
      where: { blockerId, blockedId },
    });
    logStructured('SAFETY', 'USER_UNBLOCKED', { blockerId, blockedId });
    return res.json({ success: true });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

const reportSchema = z.object({
  reason: z.enum([
    'FAKE_PROFILE',
    'INAPPROPRIATE_PHOTOS',
    'HARASSMENT',
    'UNDERAGE',
    'SPAM',
    'OFF_PLATFORM_CONTACT',
    'OTHER',
  ]),
  note: z.string().trim().max(500).optional().default(''),
  context: z.enum(['PROFILE', 'CALL']).optional().default('PROFILE'),
  callId: z.string().uuid().optional(),
});

/**
 * POST /api/v1/users/:id/report
 */
usersRouter.post('/:id/report', requireAuth, async (req, res) => {
  try {
    const reporterId = (req as any).authUserId as string;
    const reportedUserId = String(req.params.id);
    if (!reportedUserId || reporterId === reportedUserId) {
      return res.status(400).json({ success: false, error: 'Invalid reported user' });
    }

    const parsed = reportSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({
        success: false,
        error: parsed.error.issues[0]?.message || 'Invalid report payload',
      });
    }

    const report = await prisma.report.create({
      data: {
        reporterId,
        reportedUserId,
        reason: parsed.data.reason,
        note: parsed.data.note,
        context: parsed.data.context,
        callId: parsed.data.callId,
      },
    });

    logStructured('SAFETY', 'USER_REPORTED', {
      reportId: report.id,
      reporterId,
      reportedUserId,
      reason: report.reason,
      context: report.context,
    });

    return res.json({ success: true, reportId: report.id });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

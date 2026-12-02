import { Router } from 'express';
import crypto from 'crypto';
import jwt from 'jsonwebtoken';
import { prisma } from '../lib/prisma.js';

export const creatorRouter = Router();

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
creatorRouter.get('/', async (_req, res) => {
  try {
    const creators = await prisma.creator.findMany({
      where: {
        isActive: true,
        isApproved: true,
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

    const formatted = creators
      .map((c) => {
        const rawGallery = (c.user.profile?.galleryPhotos || []).map(sanitizeUrl).filter(Boolean);
        const rawPhoto = sanitizeUrl(c.user.profile?.avatarUrl || c.user.creatorApplications?.[0]?.photoUrl || (rawGallery.length > 0 ? rawGallery[0] : ''));
        const allPhotos = Array.from(new Set([rawPhoto, ...rawGallery])).filter((p) => typeof p === 'string' && p.trim().length > 0);
        const primaryPhoto = allPhotos.length > 0 ? allPhotos[0] : rawPhoto;
        return {
          id: c.id,
          userId: c.userId,
          name: c.user.profile?.name || c.user.creatorApplications?.[0]?.legalName || 'Creator',
          age: c.age || 23,
          photoUrl: primaryPhoto,
          galleryPhotos: allPhotos,
          isOnline: c.isOnline,
          isVerified: c.user.isVerified,
          bio: c.user.profile?.bio || c.user.creatorApplications?.[0]?.bio || '',
          videoCallPrice: c.videoCallPrice,
          voiceCallPrice: c.voiceCallPrice,
          photoPrice: c.photoPrice,
          rating: c.reviewCount > 0 ? Number(c.rating) : null,
          reviewCount: c.reviewCount,
          likesCount: c.likesCount,
          profession: c.profession,
          followers: (c.followers && !c.followers.includes('K')) ? c.followers : '0',
          tier: c.tier,
          location: `${c.user.profile?.city || 'Chennai'}, India`,
          tags: c.tags,
          languages: c.languages,
          isFeatured: c.isFeatured,
        };
      })
      .filter((c) => c.photoUrl.trim().length > 0);

    return res.json({ success: true, count: formatted.length, data: formatted });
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

    const secret = process.env.JWT_SECRET || 'linkup_jwt_secret_key';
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

/**
 * GET /api/v1/creators/:id
 * Get single creator profile
 */
creatorRouter.get('/:id', async (req, res) => {
  try {
    const { id } = req.params;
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

    return res.json({
      success: true,
      data: {
        id: creator.id,
        userId: creator.userId,
        name: creator.user.profile?.name,
        photoUrl: creator.user.profile?.avatarUrl,
        bio: creator.user.profile?.bio,
        videoCallPrice: creator.videoCallPrice,
        voiceCallPrice: creator.voiceCallPrice,
        photoPrice: creator.photoPrice,
        rating: Number(creator.rating),
        reviewCount: creator.reviewCount,
        profession: creator.profession,
        followers: creator.followers,
        tier: creator.tier,
        tags: creator.tags,
        languages: creator.languages,
        isFeatured: creator.isFeatured,
      },
    });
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
        const decoded = jwt.verify(authHeader.substring(7), process.env.JWT_SECRET || 'linkup_super_secret_jwt_key_2026_secured') as any;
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
creatorRouter.post('/toggle-online', async (req, res) => {
  try {
    const { userId, isOnline } = req.body;
    if (!userId) {
      return res.status(400).json({ success: false, error: 'userId is required' });
    }

    const creator = await prisma.creator.update({
      where: { userId },
      data: { isOnline: Boolean(isOnline) },
    });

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
    const { userId, videoCallPrice, voiceCallPrice, photoPrice } = req.body;
    if (!userId) {
      return res.status(400).json({ success: false, error: 'userId is required' });
    }

    const creator = await prisma.creator.update({
      where: { userId },
      data: {
        ...(videoCallPrice !== undefined && { videoCallPrice: Number(videoCallPrice) }),
        ...(voiceCallPrice !== undefined && { voiceCallPrice: Number(voiceCallPrice) }),
        ...(photoPrice !== undefined && { photoPrice: Number(photoPrice) }),
      },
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
    const { userId } = req.query;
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

    // Compute earnings
    const totalCalls = creator.incomingCalls.length;
    const completedCalls = creator.incomingCalls.filter((c) => c.status === 'COMPLETED');
    const totalDurationSecs = completedCalls.reduce((acc, c) => acc + c.durationSecs, 0);
    const totalCoinsGross = completedCalls.reduce((acc, c) => acc + c.totalCoins, 0);
    const creatorCoinsEarned = Math.round(totalCoinsGross * 0.70); // 70% share
    const totalEarningsInr = (creatorCoinsEarned * 0.50).toFixed(2);

    const callersList = creator.incomingCalls.map((c) => ({
      id: c.id,
      callerId: c.callerId,
      callerName: c.caller.profile?.name || 'LinkUp User',
      callerAvatar: sanitizeUrl(c.caller.profile?.avatarUrl || c.caller.profile?.galleryPhotos?.[0] || ''),
      callType: c.callType,
      durationSecs: c.durationSecs,
      durationFormatted: `${Math.floor(c.durationSecs / 60)}m ${c.durationSecs % 60}s`,
      coinsEarned: Math.round(c.totalCoins * 0.70),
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
    const interactions = await prisma.creatorInteraction.findMany({
      where: {
        creatorId: creator.id,
        OR: [{ liked: true }, { followed: true }],
      },
      include: {
        user: {
          include: { profile: true },
        },
      },
      orderBy: { updatedAt: 'desc' },
      take: 50,
    });

    const fansList = interactions.map((item) => {
      const p = item.user.profile;
      const rawGallery = (p?.galleryPhotos || []).map(sanitizeUrl).filter(Boolean);
      const rawAvatar = sanitizeUrl(p?.avatarUrl || rawGallery[0] || '');
      const actionType =
        item.liked && item.followed
          ? 'Liked & Followed you'
          : item.followed
            ? 'Started Following you'
            : 'Liked your profile';
      return {
        id: item.id,
        userId: item.userId,
        name: p?.name || 'LinkUp Member',
        age: p?.age || 22,
        avatar: rawAvatar,
        city: p?.city || 'India',
        state: p?.state || '',
        country: p?.country || 'India',
        bio: p?.bio || '',
        work: p?.work || '',
        lookingFor: p?.lookingFor || 'Video Hangouts',
        prompts: p?.prompts ?? [],
        galleryPhotos: rawGallery.length > 0 ? rawGallery : (rawAvatar ? [rawAvatar] : []),
        interests: p?.interests || [],
        languages: p?.languages || [],
        type: actionType,
        action: item.followed ? 'follow' : 'like',
        liked: item.liked,
        followed: item.followed,
        time: formatRelativeTime(item.updatedAt),
        timestamp: item.updatedAt.getTime(),
      };
    });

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
          completedCalls: completedCalls.length,
          totalDurationMinutes: Math.round(totalDurationSecs / 60),
          creatorCoinsEarned,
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
 * POST /api/v1/creators/:id/interact
 * Persist real-time Like or Follow interaction from a User to a Creator
 */
creatorRouter.post('/:id/interact', async (req, res) => {
  try {
    const creatorId = String(req.params.id);
    const { userId, action, active } = req.body;

    if (!userId || !['like', 'follow'].includes(String(action))) {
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
          userId: String(userId),
          creatorId: creator.id,
        },
      },
      update: updateField,
      create: {
        userId: String(userId),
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

    return res.json({
      success: true,
      likesCount,
      followers: String(followersCount),
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

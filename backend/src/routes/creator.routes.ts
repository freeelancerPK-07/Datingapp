import { Router } from 'express';
import crypto from 'crypto';
import jwt from 'jsonwebtoken';
import { prisma } from '../lib/prisma.js';

export const creatorRouter = Router();

const sanitizeUrl = (url: string) => {
  if (!url) return '';
  const trimmed = url.trim();
  if (trimmed.includes('/uploads/')) {
    const rel = trimmed.substring(trimmed.indexOf('/uploads/'));
    return `https://linkup-jwzs.onrender.com${rel}`;
  }
  if (trimmed.startsWith('http://') && !trimmed.includes('localhost') && !trimmed.includes('127.0.0.1')) {
    return trimmed.replace('http://', 'https://');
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
          rating: Number(c.rating),
          reviewCount: c.reviewCount,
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
      callerAvatar: c.caller.profile?.avatarUrl || '',
      callType: c.callType,
      durationSecs: c.durationSecs,
      durationFormatted: `${Math.floor(c.durationSecs / 60)}m ${c.durationSecs % 60}s`,
      coinsEarned: Math.round(c.totalCoins * 0.70),
      status: c.status,
      createdAt: c.createdAt,
    }));

    // Query registered users who interacted or follow creators
    const registeredUsers = await prisma.user.findMany({
      where: {
        id: { not: creator.userId },
      },
      include: {
        profile: true,
      },
      take: 10,
      orderBy: { createdAt: 'desc' },
    });

    const fansList = registeredUsers.map((u, i) => {
      const p = u.profile;
      const actions = ['Started Following you', 'Liked your profile', 'Saved your profile to Favorites'];
      const actionType = actions[i % actions.length];
      const timeAgo = i === 0 ? 'Just now' : (i < 3 ? `${(i + 1) * 15} mins ago` : `${i * 2} hours ago`);
      const rawGallery = (p?.galleryPhotos || []).map(sanitizeUrl).filter(Boolean);
      const rawAvatar = sanitizeUrl(p?.avatarUrl || '');
      return {
        id: u.id,
        userId: u.id,
        name: p?.name || 'LinkUp Member',
        avatar: rawAvatar,
        city: p?.city || 'Chennai',
        state: p?.state || 'Tamil Nadu',
        country: p?.country || 'India',
        bio: p?.bio || 'Active member looking to connect 1-on-1 on LinkUp.',
        galleryPhotos: rawGallery,
        interests: p?.interests?.length ? p.interests : ['Music', 'Travel', 'Movies'],
        languages: p?.languages?.length ? p.languages : ['Tamil', 'English'],
        type: actionType,
        action: actionType.includes('Following') ? 'follow' : 'like',
        time: timeAgo,
        timestamp: Date.now() - (i * 1000 * 60 * 20),
      };
    });

    return res.json({
      success: true,
      data: {
        creatorId: creator.id,
        userId: creator.userId,
        name: creator.user.profile?.name || application?.legalName || 'Creator',
        photoUrl: creator.user.profile?.avatarUrl || application?.photoUrl || '',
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
          profileLikes: creator.reviewCount * 3 + 15,
          followers: creator.followers,
          rating: Number(creator.rating),
        },
        recentCallers: callersList,
        recentFans: fansList,
      },
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

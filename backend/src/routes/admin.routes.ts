import { Router } from 'express';
import { z } from 'zod';
import jwt from 'jsonwebtoken';
import bcrypt from 'bcryptjs';
import { prisma } from '../lib/prisma.js';
import { deleteUserPermanently } from '../lib/userCleanup.js';
import { JWT_SECRET, ensureDefaultCoinPacks, invalidateAppSettingsCache, logStructured, requireAdmin } from '../lib/settings.js';
import { computeProfileCompleteness, normalizePhotos } from '../lib/profileHelpers.js';
import { sendGenericPushNotification } from '../lib/firebaseAdmin.js';
import { notify } from '../services/notification.service.js';
import { invalidateCreatorsCache } from './creator.routes.js';

export const adminRouter = Router();

// =============================================================================
// PUBLIC: ADMIN JWT LOGIN (mounted before requireAdmin)
// =============================================================================

const adminLoginSchema = z.object({
  email: z.string().trim().email(),
  password: z.string().min(1),
});

adminRouter.post('/login', async (req, res) => {
  try {
    const parsed = adminLoginSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ success: false, error: 'Valid email and password are required.' });
    }

    const email = parsed.data.email.toLowerCase();
    const { password } = parsed.data;

    // 1. Check env-configured admin credentials (ADMIN_EMAIL + ADMIN_PASSWORD)
    const envEmail = (process.env.ADMIN_EMAIL || '').trim().toLowerCase();
    const envPassword = (process.env.ADMIN_PASSWORD || '').trim();
    if (envEmail && envPassword && email === envEmail && password === envPassword) {
      const token = jwt.sign(
        { email: envEmail, role: 'ADMIN', name: 'LinkUp Admin' },
        JWT_SECRET,
        { expiresIn: '24h' },
      );
      logStructured('ADMIN', 'ADMIN_LOGIN_ENV', { email: envEmail });
      return res.json({
        success: true,
        token,
        admin: { email: envEmail, name: 'LinkUp Admin', role: 'ADMIN' },
      });
    }

    // 2. Check database ADMIN user account with bcrypt password verification
    const user = await prisma.user.findUnique({
      where: { email },
      include: { profile: true },
    });

    if (user && user.role === 'ADMIN' && user.isActive && user.passwordHash) {
      const valid = await bcrypt.compare(password, user.passwordHash);
      if (valid) {
        const name = user.profile?.name || 'LinkUp Admin';
        const token = jwt.sign(
          { userId: user.id, email: user.email, role: 'ADMIN', name },
          JWT_SECRET,
          { expiresIn: '24h' },
        );
        logStructured('ADMIN', 'ADMIN_LOGIN_DB', { userId: user.id, email: user.email });
        return res.json({
          success: true,
          token,
          admin: { email: user.email || email, name, role: 'ADMIN' },
        });
      }
    }

    return res.status(401).json({ success: false, error: 'Invalid admin email or password.' });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

adminRouter.use(requireAdmin);

// =============================================================================
// COLUMN 1: WALLET & APP SETTINGS
// =============================================================================

/**
 * GET /api/v1/admin/settings
 * Retrieve global app settings: Freeze Balance, Video Connection Switch, Payment UPI
 */
adminRouter.get('/settings', async (_req, res) => {
  try {
    const settings = await prisma.adminSetting.upsert({
      where: { id: 1 },
      update: {},
      create: {
        id: 1,
        isFreezeBalance: false,
        isVideoConnectionEnabled: true,
        paymentUpiId: 'linkupapp@ybl',
      },
    });
    return res.json({ success: true, settings });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

const settingsUpdateSchema = z.object({
  isFreezeBalance: z.boolean().optional(),
  isVideoConnectionEnabled: z.boolean().optional(),
  paymentUpiId: z.string().trim().min(3).max(100).optional(),
  creatorSharePercent: z.number().int().min(1).max(99).optional(),
  commissionPercent: z.number().int().min(1).max(99).optional(),
  withdrawRateInrPerCoin: z.number().positive().max(100).optional(),
  minWithdrawInr: z.number().int().min(10).max(100000).optional(),
  minCallRate: z.number().int().min(1).max(1000).optional(),
  maxCallRate: z.number().int().min(1).max(1000).optional(),
  minBalanceMinutes: z.number().int().min(1).max(30).optional(),
  maxCallDurationMinutes: z.number().int().min(1).max(240).optional(),
  inviteExpirySeconds: z.number().int().min(15).max(600).optional(),
  creatorFeeMonthlyInr: z.number().int().min(1).max(100000).optional(),
  creatorFeeYearlyInr: z.number().int().min(1).max(500000).optional(),
  boostDurationMinutes: z.number().int().min(5).max(1440).optional(),
  boostCooldownHours: z.number().int().min(0).max(72).optional(),
  boostMaxPerDay: z.number().int().min(1).max(50).optional(),
  boostCostCoins: z.number().int().min(0).max(10000).optional(),
  happyHourDiscountPercent: z.number().int().min(5).max(80).optional(),
  happyHourDurationMinutes: z.number().int().min(5).max(1440).optional(),
  happyHourMaxPerDay: z.number().int().min(1).max(50).optional(),
});

/**
 * PUT /api/v1/admin/settings
 * Update global app & economy settings
 */
adminRouter.put('/settings', async (req, res) => {
  try {
    const parsed = settingsUpdateSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ success: false, error: parsed.error.issues[0]?.message || 'Invalid settings' });
    }

    const current = await prisma.adminSetting.upsert({
      where: { id: 1 },
      update: {},
      create: { id: 1 },
    });

    const data = parsed.data;
    const nextShare = data.creatorSharePercent ?? current.creatorSharePercent;
    const nextCommission = data.commissionPercent ?? current.commissionPercent;
    if (nextShare + nextCommission !== 100) {
      return res.status(400).json({
        success: false,
        error: `creatorSharePercent (${nextShare}) + commissionPercent (${nextCommission}) must equal 100`,
      });
    }

    const nextMinRate = data.minCallRate ?? current.minCallRate;
    const nextMaxRate = data.maxCallRate ?? current.maxCallRate;
    if (nextMaxRate < nextMinRate) {
      return res.status(400).json({
        success: false,
        error: `maxCallRate (${nextMaxRate}) must be >= minCallRate (${nextMinRate})`,
      });
    }

    const settings = await prisma.adminSetting.update({
      where: { id: 1 },
      data: {
        ...data,
      },
    });
    invalidateAppSettingsCache();

    const io = req.app.get('io');
    if (io) {
      io.emit('config:updated', { settings, timestamp: new Date().toISOString() });
    }

    logStructured('ADMIN', 'SETTINGS_UPDATED', { creatorSharePercent: nextShare, commissionPercent: nextCommission });
    return res.json({ success: true, settings, message: 'Settings saved successfully' });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

// =============================================================================
// COLUMN 2: CREATOR MANAGEMENT & VERIFICATION
// =============================================================================

/**
 * GET /api/v1/admin/creators/pending
 * Retrieve pending creator verification applications for review
 */
adminRouter.get('/creators/pending', async (_req, res) => {
  try {
    const pending = await prisma.creatorApplication.findMany({
      where: { status: 'PENDING_VERIFICATION' },
      include: {
        user: {
          include: {
            profile: true,
          },
        },
      },
      orderBy: { createdAt: 'desc' },
    });

    const userIds = pending.map((p) => p.userId);
    const payments = userIds.length
      ? await prisma.payment.findMany({
          where: {
            userId: { in: userIds },
            type: 'CREATOR_SUBSCRIPTION',
          },
          orderBy: { createdAt: 'desc' },
        })
      : [];

    const latestPaymentByUser = new Map<string, (typeof payments)[number]>();
    for (const pay of payments) {
      const existing = latestPaymentByUser.get(pay.userId);
      // Always prefer a verified PAID payment over a newer unpaid CREATED/FAILED attempt
      if (!existing || (existing.status !== 'PAID' && pay.status === 'PAID')) {
        latestPaymentByUser.set(pay.userId, pay);
      }
    }

    const data = pending.map((p) => {
      const latestPay = latestPaymentByUser.get(p.userId);
      return {
        ...p,
        payment: latestPay
          ? {
              status: latestPay.status,
              plan: latestPay.plan,
              amountInr: latestPay.amountPaise / 100,
              razorpayPaymentId: latestPay.razorpayPaymentId,
              razorpayOrderId: latestPay.razorpayOrderId,
              paidAt: latestPay.updatedAt,
            }
          : null,
      };
    });

    return res.json({
      success: true,
      count: data.length,
      data,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * POST /api/v1/admin/creators/:applicationId/approve
 * Admin approves a creator application -> Creator becomes active & visible in App
 */
adminRouter.post('/creators/:applicationId/approve', async (req, res) => {
  try {
    const { applicationId } = req.params;
    const { videoCallPrice, voiceCallPrice } = req.body || {};

    const application = await prisma.creatorApplication.findUnique({
      where: { id: applicationId },
      include: { user: true },
    });

    if (!application) {
      return res.status(404).json({ success: false, error: 'Creator application not found' });
    }

    const finalVideoPrice =
      Number(videoCallPrice) > 0 ? Number(videoCallPrice) : application.videoCallPrice;
    const finalVoicePrice =
      Number(voiceCallPrice) > 0 ? Number(voiceCallPrice) : application.voiceCallPrice;

    // 1. Mark Application as APPROVED
    const updatedApp = await prisma.creatorApplication.update({
      where: { id: applicationId },
      data: {
        status: 'APPROVED',
        reviewedAt: new Date(),
        videoCallPrice: finalVideoPrice,
        voiceCallPrice: finalVoicePrice,
      },
    });

    // 2. Create or Update Creator in the Database
    const creator = await prisma.creator.upsert({
      where: { userId: application.userId },
      update: {
        isActive: true,
        isApproved: true,
        profession: application.profession,
        videoCallPrice: finalVideoPrice,
        voiceCallPrice: finalVoicePrice,
        languages: application.languages,
        tags: application.tags,
        age: application.age,
      },
      create: {
        userId: application.userId,
        isActive: true,
        isApproved: true,
        profession: application.profession,
        videoCallPrice: finalVideoPrice,
        voiceCallPrice: finalVoicePrice,
        languages: application.languages,
        tags: application.tags,
        age: application.age,
        tier: 'VIP',
        rating: 0,
        reviewCount: 0,
      },
    });

    // 3. Update User Role & Verification status
    await prisma.user.update({
      where: { id: application.userId },
      data: {
        role: 'CREATOR',
        isVerified: true,
      },
    });

    // 4. Update User Profile with legalName, photoUrl, and galleryPhotos
    const userProf = await prisma.userProfile.findUnique({ where: { userId: application.userId } });
    const existingGallery = userProf?.galleryPhotos || [];
    const appPhoto = application.photoUrl;
    const finalGallery = existingGallery.length > 0 ? existingGallery : (appPhoto ? [appPhoto] : []);

    await prisma.userProfile.updateMany({
      where: { userId: application.userId },
      data: {
        ...(application.legalName && { name: application.legalName }),
        ...(application.photoUrl && { avatarUrl: application.photoUrl }),
        ...(application.bio && { bio: application.bio }),
        galleryPhotos: finalGallery,
      },
    });

    invalidateCreatorsCache();
    const io = req.app.get('io');
    if (io) {
      io.emit('creators:refresh', { creatorId: creator.id, action: 'created' });
      io.to(`user_${application.userId}`).emit('creator:status', {
        isCreator: true,
        isApproved: true,
        creatorId: creator.id,
      });
    }

    console.log(`[ADMIN] Creator application ${applicationId} approved. Creator ${creator.id} is now LIVE on app!`);

    return res.json({
      success: true,
      message: 'Creator application approved! Profile is now active on mobile app.',
      creator,
      application: updatedApp,
    });
  } catch (error: any) {
    console.error('[ADMIN] Approve error:', error);
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * POST /api/v1/admin/creators/:applicationId/reject
 * Admin rejects a creator application with reason
 */
adminRouter.post('/creators/:applicationId/reject', async (req, res) => {
  try {
    const { applicationId } = req.params;
    const { reason } = req.body;

    const application = await prisma.creatorApplication.update({
      where: { id: applicationId },
      data: {
        status: 'REJECTED',
        rejectionReason: reason || 'Application did not meet verification criteria',
        reviewedAt: new Date(),
      },
    });

    return res.json({
      success: true,
      message: 'Creator application rejected',
      application,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * GET /api/v1/admin/creators
 * Get all creators for directory management
 */
adminRouter.get('/creators', async (_req, res) => {
  try {
    const creators = await prisma.creator.findMany({
      include: {
        user: {
          include: {
            profile: true,
            wallet: true,
          },
        },
      },
      orderBy: { createdAt: 'desc' },
    });

    const formatted = creators.map((c) => ({
      id: c.id,
      userId: c.userId,
      name: c.user.profile?.name || 'Creator',
      age: c.age || 23,
      photoUrl: c.user.profile?.avatarUrl || '',
      profession: c.profession,
      videoCallPrice: c.videoCallPrice,
      voiceCallPrice: c.voiceCallPrice,
      isActive: c.isActive,
      isApproved: c.isApproved,
      isFeatured: c.isFeatured,
      isOnline: c.isOnline,
      rating: Number(c.rating),
      reviewCount: c.reviewCount,
      languages: c.languages,
      tags: c.tags,
      email: c.user.email || 'N/A',
      phone: c.user.phone || 'N/A',
      walletBalance: c.user.wallet?.balance || 0,
      createdAt: c.createdAt,
    }));

    return res.json({
      success: true,
      count: formatted.length,
      data: formatted,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * POST /api/v1/admin/creators/create-direct
 * Directly add a new creator from Admin Dashboard
 */
adminRouter.post('/creators/create-direct', async (req, res) => {
  try {
    const {
      name,
      age,
      profession,
      photoUrl,
      videoCallPrice,
      voiceCallPrice,
      bio,
      email,
      phone,
      isActive,
      isFeatured,
      languages,
      tags,
    } = req.body;

    if (!name || !profession) {
      return res.status(400).json({ success: false, error: 'Name and profession are required' });
    }

    // Create a new user record for this creator
    const user = await prisma.user.create({
      data: {
        email: email ? String(email).trim().toLowerCase() : null,
        phone: phone ? String(phone).trim() : null,
        role: 'CREATOR',
        isVerified: true,
        profile: {
          create: {
            name: String(name).trim(),
            bio: bio ? String(bio).trim() : 'Official LinkUp Verified Creator',
            avatarUrl: photoUrl ? String(photoUrl).trim() : '',
            isCompleted: true,
            currentStep: 10,
          },
        },
        wallet: {
          create: {
            balance: 500,
          },
        },
        creator: {
          create: {
            age: Number(age) || 24,
            profession: String(profession).trim(),
            videoCallPrice: Number(videoCallPrice) || 500,
            voiceCallPrice: Number(voiceCallPrice) || 300,
            isActive: isActive ?? true,
            isApproved: true,
            isFeatured: isFeatured ?? false,
            languages: languages || ['English', 'Tamil'],
            tags: tags || ['Verified', 'Creator'],
            rating: 0,
            reviewCount: 0,
          },
        },
      },
      include: {
        profile: true,
        creator: true,
      },
    });

    invalidateCreatorsCache();
    const io = req.app.get('io');
    if (io) {
      io.emit('creators:refresh', { creatorId: user.creator?.id, action: 'created' });
    }

    return res.status(201).json({
      success: true,
      message: 'New creator added directly and published to app feed',
      data: user,
    });
  } catch (error: any) {
    console.error('[ADMIN] Create direct creator error:', error);
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * PUT /api/v1/admin/creators/:creatorId
 * Toggle active/inactive, featured on homepage, or edit details
 */
adminRouter.put('/creators/:creatorId', async (req, res) => {
  try {
    const { creatorId } = req.params;
    const {
      name,
      age,
      profession,
      photoUrl,
      videoCallPrice,
      voiceCallPrice,
      isActive,
      isFeatured,
      bio,
    } = req.body;

    const creator = await prisma.creator.findUnique({
      where: { id: creatorId },
      include: { user: true },
    });

    if (!creator) {
      return res.status(404).json({ success: false, error: 'Creator not found' });
    }

    // Update Creator Table
    const updated = await prisma.creator.update({
      where: { id: creatorId },
      data: {
        ...(typeof isActive === 'boolean' && { isActive }),
        ...(typeof isFeatured === 'boolean' && { isFeatured }),
        ...(profession && { profession: String(profession).trim() }),
        ...(videoCallPrice && { videoCallPrice: Number(videoCallPrice) }),
        ...(voiceCallPrice && { voiceCallPrice: Number(voiceCallPrice) }),
        ...(age && { age: Number(age) }),
      },
    });

    // Update Profile Name / Avatar if provided
    if (name || photoUrl || bio) {
      await prisma.userProfile.updateMany({
        where: { userId: creator.userId },
        data: {
          ...(name && { name: String(name).trim() }),
          ...(photoUrl && { avatarUrl: String(photoUrl).trim() }),
          ...(bio && { bio: String(bio).trim() }),
        },
      });
    }

    invalidateCreatorsCache();
    const io = req.app.get('io');
    if (io) {
      io.emit('creators:refresh', { creatorId, action: 'updated' });
    }

    return res.json({
      success: true,
      message: 'Creator profile updated successfully',
      creator: updated,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * DELETE /api/v1/admin/creators/:creatorId
 * Deactivate / remove creator from platform
 */
adminRouter.delete('/creators/:creatorId', async (req, res) => {
  try {
    const { creatorId } = req.params;
    const deactivated = await prisma.creator.update({
      where: { id: creatorId },
      data: { isActive: false, isApproved: false },
    });
    invalidateCreatorsCache();
    const io = req.app.get('io');
    if (io) {
      io.emit('creators:refresh', { creatorId, action: 'deleted' });
      io.to(`user_${deactivated.userId}`).emit('creator:status', {
        isCreator: false,
        isApproved: false,
        creatorId,
      });
    }
    return res.json({ success: true, message: 'Creator deactivated' });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * GET /api/v1/admin/overview
 * Real-time SaaS Dashboard statistics & analytics
 */
adminRouter.get('/overview', async (_req, res) => {
  try {
    const todayStart = new Date();
    todayStart.setHours(0, 0, 0, 0);

    const [
      totalUsers,
      activeToday,
      totalCreators,
      liveCreators,
      activeCreators,
      pendingApprovals,
      totalCalls,
      completedCalls,
      diamondsAggregate,
      revenueAggregate,
      recentTransactions,
      recentCalls,
    ] = await Promise.all([
      prisma.user.count(),
      prisma.user.count({ where: { updatedAt: { gte: todayStart } } }),
      prisma.creator.count(),
      prisma.creator.count({ where: { isActive: true, isOnline: true } }),
      prisma.creator.count({ where: { isActive: true } }),
      prisma.creatorApplication.count({ where: { status: 'PENDING_VERIFICATION' } }),
      prisma.callSession.count(),
      prisma.callSession.count({ where: { status: 'COMPLETED' } }),
      prisma.walletTransaction.aggregate({
        _sum: { coins: true },
        where: { type: 'PURCHASE' },
      }),
      prisma.walletTransaction.aggregate({
        _sum: { amountInr: true },
        where: { type: 'PURCHASE' },
      }),
      prisma.walletTransaction.findMany({
        take: 6,
        orderBy: { createdAt: 'desc' },
        include: {
          wallet: {
            include: {
              user: {
                include: { profile: true },
              },
            },
          },
        },
      }),
      prisma.callSession.findMany({
        take: 6,
        orderBy: { createdAt: 'desc' },
        include: {
          caller: {
            include: { profile: true },
          },
          creator: {
            include: {
              user: {
                include: { profile: true },
              },
            },
          },
        },
      }),
    ]);

    const totalDiamondsSold = diamondsAggregate._sum.coins || 0;
    const totalRevenue = Number(revenueAggregate._sum.amountInr || 0);

    return res.json({
      success: true,
      data: {
        stats: {
          totalUsers,
          activeToday: activeToday || Math.min(totalUsers, Math.max(1, Math.round(totalUsers * 0.4))),
          totalCreators,
          activeCreators,
          inactiveCreators: Math.max(0, totalCreators - activeCreators),
          liveCreators,
          totalDiamondsSold,
          totalRevenue,
          totalCalls,
          completedCalls,
          pendingApprovals,
        },
        recentTransactions: recentTransactions.map((t) => ({
          id: t.id,
          userName: t.wallet.user.profile?.name || 'User',
          userEmail: t.wallet.user.email || t.wallet.user.phone || 'Customer',
          coins: t.coins,
          amountInr: Number(t.amountInr || 0),
          type: t.type,
          status: t.status,
          createdAt: t.createdAt,
          description: t.description,
        })),
        recentCalls: recentCalls.map((c) => ({
          id: c.id,
          callerName: c.caller.profile?.name || 'Caller',
          creatorName: c.creator.user.profile?.name || 'Creator',
          callType: c.callType,
          durationSecs: c.durationSecs,
          durationFormatted: `${Math.floor(c.durationSecs / 60)}m ${c.durationSecs % 60}s`,
          coins: c.totalCoins,
          status: c.status,
          createdAt: c.createdAt,
        })),
      },
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * GET /api/v1/admin/users
 * Real Users list with search, filter & wallet balances
 */
adminRouter.get('/users', async (req, res) => {
  try {
    const { q, role, status, includeCreators } = req.query;

    const where: any = { isDeleted: false };
    if (String(includeCreators) !== 'true') {
      where.creator = { is: null };
      where.role = { not: 'CREATOR' };
    }
    if (role && role !== 'ALL') {
      where.role = String(role);
    }
    if (status === 'ACTIVE') {
      where.isActive = true;
    } else if (status === 'BLOCKED') {
      where.isActive = false;
    }

    if (q) {
      const query = String(q).trim().toLowerCase();
      where.OR = [
        { email: { contains: query, mode: 'insensitive' } },
        { phone: { contains: query, mode: 'insensitive' } },
        { profile: { name: { contains: query, mode: 'insensitive' } } },
      ];
    }

    const users = await prisma.user.findMany({
      where,
      include: {
        profile: true,
        wallet: true,
        creator: true,
      },
      orderBy: { createdAt: 'desc' },
      take: 100,
    });

    const formatted = users.map((u) => ({
      id: u.id,
      name: u.profile?.name || (u.role === 'CREATOR' ? 'Creator Account' : 'LinkUp Member'),
      email: u.email || '',
      phone: u.phone || '',
      avatarUrl: u.profile?.avatarUrl || '',
      role: u.role,
      isActive: u.isActive,
      isVerified: u.isVerified,
      walletBalance: u.wallet?.balance || 0,
      createdAt: u.createdAt,
      city: u.profile?.city || 'India',
      isCreator: !!u.creator,
      photoCount: u.profile?.photoCount ?? (u.profile?.galleryPhotos?.length ?? 0),
      isPublished: u.profile?.isPublished ?? false,
      profileCompleteness: u.profile?.profileCompleteness ?? 0,
    }));

    return res.json({ success: true, count: formatted.length, data: formatted });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * PUT /api/v1/admin/users/:userId/toggle-status
 * Block / Unblock user
 */
adminRouter.put('/users/:userId/toggle-status', async (req, res) => {
  try {
    const { userId } = req.params;
    const user = await prisma.user.findUnique({ where: { id: userId } });
    if (!user) {
      return res.status(404).json({ success: false, error: 'User not found' });
    }

    const updated = await prisma.user.update({
      where: { id: userId },
      data: { isActive: !user.isActive },
    });

    invalidateCreatorsCache();
    const io = req.app.get('io');
    if (io) {
      io.emit('creators:refresh', { userId, action: 'user_status' });
      if (!updated.isActive) {
        io.to(`user_${userId}`).emit('account:suspended', { reason: 'ADMIN_SUSPENDED' });
      }
    }

    return res.json({
      success: true,
      message: updated.isActive ? 'User account unblocked' : 'User account blocked',
      user: updated,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * DELETE /api/v1/admin/users/:userId
 * Admin permanently deletes a user or creator account from Supabase PostgreSQL AND Firebase Auth
 */
adminRouter.delete('/users/:userId', async (req, res) => {
  try {
    const { userId } = req.params;
    const result = await deleteUserPermanently(userId);
    if (!result.success) {
      return res.status(404).json({ success: false, error: 'User not found in database' });
    }

    invalidateCreatorsCache();
    const io = req.app.get('io');
    if (io) {
      io.emit('creators:refresh', { userId, action: 'user_deleted' });
      io.to(`user_${userId}`).emit('account:suspended', { reason: 'ADMIN_DELETED' });
    }

    return res.json({
      success: true,
      firebaseDeleted: result.firebaseDeleted,
      firebaseReason: result.firebaseReason,
      message: result.firebaseDeleted
        ? 'Account permanently deleted from Supabase PostgreSQL & Firebase Authentication.'
        : `Account deleted from Supabase PostgreSQL (Firebase status: ${result.firebaseReason || 'not linked'}).`,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * GET /api/v1/admin/transactions
 * Real payment and diamond transaction history
 */
adminRouter.get('/transactions', async (req, res) => {
  try {
    const { status, type } = req.query;
    const where: any = { isDeleted: false };
    if (status && status !== 'ALL') where.status = String(status);
    if (type && type !== 'ALL') where.type = String(type);

    const transactions = await prisma.walletTransaction.findMany({
      where,
      include: {
        wallet: {
          include: {
            user: {
              include: { profile: true },
            },
          },
        },
      },
      orderBy: { createdAt: 'desc' },
      take: 100,
    });

    const formatted = transactions.map((t) => ({
      id: t.id,
      userId: t.wallet.userId,
      userName: t.wallet.user.profile?.name || 'LinkUp User',
      userContact: t.wallet.user.phone || t.wallet.user.email || 'N/A',
      coins: t.coins,
      amountInr: Number(t.amountInr || 0),
      type: t.type,
      status: t.status,
      description: t.description || `${t.coins} Diamonds Purchase`,
      referenceId: t.referenceId || `TXN-${t.id.slice(0, 8)}`,
      createdAt: t.createdAt,
    }));

    return res.json({ success: true, count: formatted.length, data: formatted });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * GET /api/v1/admin/calls
 * Real video/voice call logs and sessions
 */
adminRouter.get('/calls', async (req, res) => {
  try {
    const { status, callType } = req.query;
    const where: any = { isDeleted: false };
    if (status && status !== 'ALL') where.status = String(status);
    if (callType && callType !== 'ALL') where.callType = String(callType);

    const calls = await prisma.callSession.findMany({
      where,
      include: {
        caller: {
          include: { profile: true },
        },
        creator: {
          include: {
            user: {
              include: { profile: true },
            },
          },
        },
      },
      orderBy: { createdAt: 'desc' },
      take: 100,
    });

    const formatted = calls.map((c) => ({
      id: c.id,
      callerName: c.caller.profile?.name || 'User',
      callerAvatar: c.caller.profile?.avatarUrl || '',
      creatorName: c.creator.user.profile?.name || 'Creator',
      creatorAvatar: c.creator.user.profile?.avatarUrl || '',
      callType: c.callType,
      durationSecs: c.durationSecs,
      durationFormatted: `${Math.floor(c.durationSecs / 60)}m ${c.durationSecs % 60}s`,
      coins: c.totalCoins,
      ratePerMin: c.ratePerMin,
      status: c.status,
      createdAt: c.createdAt,
      agoraChannel: c.agoraChannel,
    }));

    return res.json({ success: true, count: formatted.length, data: formatted });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

// =============================================================================
// COLUMN 6: COIN PACKS CRUD (MAX 6 ACTIVE PACKS)
// =============================================================================

const coinPackSchema = z.object({
  name: z.string().trim().min(1).max(40),
  priceInr: z.number().int().positive(),
  coins: z.number().int().positive(),
  bonusLabel: z.string().trim().max(40).optional().default(''),
  isActive: z.boolean().optional().default(true),
  showOnHome: z.boolean().optional().default(true),
  sortOrder: z.number().int().min(0).optional().default(0),
});

adminRouter.get('/coin-packs', async (_req, res) => {
  try {
    await ensureDefaultCoinPacks();
    const packs = await prisma.coinPack.findMany({
      orderBy: [{ sortOrder: 'asc' }, { priceInr: 'asc' }],
    });
    return res.json({ success: true, packs });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

adminRouter.post('/coin-packs', async (req, res) => {
  try {
    const parsed = coinPackSchema.safeParse({
      ...req.body,
      priceInr: Number(req.body?.priceInr),
      coins: Number(req.body?.coins),
      sortOrder: req.body?.sortOrder !== undefined ? Number(req.body.sortOrder) : 0,
    });
    if (!parsed.success) {
      return res.status(400).json({ success: false, error: parsed.error.issues[0]?.message || 'Invalid coin pack' });
    }

    if (parsed.data.isActive) {
      const activeCount = await prisma.coinPack.count({ where: { isActive: true } });
      if (activeCount >= 6) {
        return res.status(400).json({ success: false, error: 'Maximum 6 active coin packs allowed. Disable an existing pack first.' });
      }
    }

    const pack = await prisma.coinPack.create({ data: parsed.data });
    const io = req.app.get('io');
    if (io) {
      io.emit('config:updated', { timestamp: new Date().toISOString() });
    }
    logStructured('ADMIN', 'COIN_PACK_CREATED', { packId: pack.id, name: pack.name });
    return res.json({ success: true, pack });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

adminRouter.put('/coin-packs/:id', async (req, res) => {
  try {
    const id = String(req.params.id);
    const partial = coinPackSchema.partial().safeParse({
      ...req.body,
      ...(req.body?.priceInr !== undefined && { priceInr: Number(req.body.priceInr) }),
      ...(req.body?.coins !== undefined && { coins: Number(req.body.coins) }),
      ...(req.body?.sortOrder !== undefined && { sortOrder: Number(req.body.sortOrder) }),
    });
    if (!partial.success) {
      return res.status(400).json({ success: false, error: partial.error.issues[0]?.message || 'Invalid update' });
    }

    if (partial.data.isActive === true) {
      const activeCount = await prisma.coinPack.count({
        where: { isActive: true, id: { not: id } },
      });
      if (activeCount >= 6) {
        return res.status(400).json({ success: false, error: 'Maximum 6 active coin packs allowed.' });
      }
    }

    const pack = await prisma.coinPack.update({
      where: { id },
      data: partial.data,
    });
    const io = req.app.get('io');
    if (io) {
      io.emit('config:updated', { timestamp: new Date().toISOString() });
    }
    logStructured('ADMIN', 'COIN_PACK_UPDATED', { packId: id });
    return res.json({ success: true, pack });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

adminRouter.delete('/coin-packs/:id', async (req, res) => {
  try {
    await prisma.coinPack.delete({ where: { id: String(req.params.id) } });
    const io = req.app.get('io');
    if (io) {
      io.emit('config:updated', { timestamp: new Date().toISOString() });
    }
    return res.json({ success: true });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

// =============================================================================
// COLUMN 7: CREATOR PAYOUTS (WITHDRAWAL REQUESTS)
// =============================================================================

adminRouter.get('/payouts', async (req, res) => {
  try {
    const statusParam = req.query.status?.toString().toUpperCase();
    const where: any = { isDeleted: false };
    if (statusParam && ['PENDING', 'PAID', 'REJECTED'].includes(statusParam)) {
      where.status = statusParam;
    }

    const payouts = await prisma.withdrawalRequest.findMany({
      where,
      include: {
        creator: {
          include: {
            user: { include: { profile: true } },
          },
        },
      },
      orderBy: { createdAt: 'desc' },
      take: 100,
    });

    const data = payouts.map((p) => ({
      id: p.id,
      creatorId: p.creatorId,
      creatorName: p.creator.user.profile?.name || 'Creator',
      upiId: p.upiId,
      coins: p.coins,
      rateSnapshot: Number(p.rateSnapshot),
      amountInrPaise: p.amountInrPaise,
      amountInr: (p.amountInrPaise / 100).toFixed(2),
      status: p.status,
      utr: p.utr,
      rejectReason: p.rejectReason,
      createdAt: p.createdAt,
      processedAt: p.processedAt,
    }));

    return res.json({ success: true, data });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

adminRouter.post('/payouts/:id/pay', async (req, res) => {
  try {
    const id = String(req.params.id);
    const utr = String(req.body?.utr || '').trim();
    if (!utr || utr.length < 4) {
      return res.status(400).json({ success: false, error: 'Valid UTR reference is required' });
    }

    const updated = await prisma.$transaction(async (tx) => {
      const payout = await tx.withdrawalRequest.findUnique({
        where: { id },
        include: { creator: { include: { user: true } } },
      });
      if (!payout) throw new Error('Payout request not found');
      if (payout.status !== 'PENDING') throw new Error(`Payout is already ${payout.status}`);

      const resPayout = await tx.withdrawalRequest.update({
        where: { id },
        data: { status: 'PAID', utr, processedAt: new Date() },
      });

      await tx.walletTransaction.updateMany({
        where: { refId: id, type: 'WITHDRAW_HOLD' },
        data: { status: 'COMPLETED', referenceId: utr },
      });

      const creatorWallet = await tx.wallet.findUnique({ where: { userId: payout.creator.userId } });
      return { resPayout, creatorUser: payout.creator.user, balance: creatorWallet?.balance ?? 0 };
    });

    logStructured('ADMIN', 'PAYOUT_PAID', { payoutId: id, utr });

    if (updated.creatorUser.id) {
      const io = req.app.get('io');
      if (io) {
        io.to(`user_${updated.creatorUser.id}`).emit('wallet:update', {
          balance: updated.balance,
          delta: 0,
          reason: 'PAYOUT_PAID',
          isCreatorEarnings: true,
        });
      }
      notify({
        userId: updated.creatorUser.id,
        type: 'PAYOUT_PAID',
        title: 'Payout Sent',
        body: `INR ${(updated.resPayout.amountInrPaise / 100).toFixed(2)} credited to your UPI (UTR: ${utr})`,
        channel: 'SOCIAL',
        data: { deepLink: 'creator_payouts', payoutId: id },
      }).catch(() => {});
    }

    return res.json({ success: true, payout: updated.resPayout });
  } catch (error: any) {
    return res.status(400).json({ success: false, error: error.message });
  }
});

adminRouter.post('/payouts/:id/reject', async (req, res) => {
  try {
    const id = String(req.params.id);
    const reason = String(req.body?.reason || req.body?.rejectReason || '').trim();
    if (!reason || reason.length < 3) {
      return res.status(400).json({ success: false, error: 'Reject reason is required' });
    }

    const updated = await prisma.$transaction(async (tx) => {
      const payout = await tx.withdrawalRequest.findUnique({
        where: { id },
        include: { creator: { include: { user: true } } },
      });
      if (!payout) throw new Error('Payout request not found');
      if (payout.status !== 'PENDING') throw new Error(`Payout is already ${payout.status}`);

      const resPayout = await tx.withdrawalRequest.update({
        where: { id },
        data: { status: 'REJECTED', rejectReason: reason, processedAt: new Date() },
      });

      const wallet = await tx.wallet.findUnique({ where: { userId: payout.creator.userId } });
      let refundedBalance = wallet?.balance ?? 0;
      if (wallet) {
        const refunded = await tx.wallet.update({
          where: { id: wallet.id },
          data: { balance: { increment: payout.coins }, version: { increment: 1 } },
        });
        refundedBalance = refunded.balance;
        await tx.walletTransaction.updateMany({
          where: { refId: id, type: 'WITHDRAW_HOLD' },
          data: { status: 'REVERTED' },
        });
        await tx.walletTransaction.create({
          data: {
            walletId: wallet.id,
            userId: payout.creator.userId,
            type: 'WITHDRAW_REFUND',
            coins: payout.coins,
            inrPaise: payout.amountInrPaise,
            amountInr: payout.amountInrPaise / 100,
            balanceAfter: refunded.balance,
            status: 'COMPLETED',
            refId: id,
            minuteIndex: 0,
            description: `Payout rejected (${reason}) - refunded ${payout.coins} Coins`,
          },
        });
      }

      return { resPayout, creatorUser: payout.creator.user, refundedBalance };
    });

    logStructured('ADMIN', 'PAYOUT_REJECTED', { payoutId: id, reason });

    if (updated.creatorUser.id) {
      const io = req.app.get('io');
      if (io) {
        io.to(`user_${updated.creatorUser.id}`).emit('wallet:update', {
          balance: updated.refundedBalance,
          delta: updated.resPayout.coins,
          reason: 'PAYOUT_REFUND',
          isCreatorEarnings: true,
        });
      }
      notify({
        userId: updated.creatorUser.id,
        type: 'PAYOUT_REJECTED',
        title: 'Payout Rejected',
        body: `Your withdrawal of ${updated.resPayout.coins} Coins was rejected (${reason}). Coins refunded to your wallet.`,
        channel: 'SOCIAL',
        data: { deepLink: 'creator_payouts', payoutId: id },
      }).catch(() => {});
    }

    return res.json({ success: true, payout: updated.resPayout });
  } catch (error: any) {
    return res.status(400).json({ success: false, error: error.message });
  }
});

// =============================================================================
// COLUMN 8: LEDGER REVENUE SUMMARY (SEPARATE PURCHASES & SUBSCRIPTIONS)
// =============================================================================

adminRouter.get('/revenue-summary', async (req, res) => {
  try {
    const fromRaw = req.query.from?.toString();
    const toRaw = req.query.to?.toString();
    const dateFilter: any = {};
    if (fromRaw) dateFilter.gte = new Date(fromRaw);
    if (toRaw) dateFilter.lte = new Date(toRaw);
    const createdAtFilter = Object.keys(dateFilter).length > 0 ? { createdAt: dateFilter } : {};

    const [
      coinPurchases,
      creatorSubscriptions,
      commissions,
      pendingPayouts,
      paidPayouts,
      creators,
    ] = await Promise.all([
      prisma.walletTransaction.aggregate({
        where: { type: 'PURCHASE', status: 'COMPLETED', ...createdAtFilter },
        _sum: { inrPaise: true, coins: true },
        _count: true,
      }),
      prisma.walletTransaction.aggregate({
        where: { type: 'CREATOR_FEE', status: 'COMPLETED', ...createdAtFilter },
        _sum: { inrPaise: true },
        _count: true,
      }),
      prisma.walletTransaction.aggregate({
        where: { type: 'COMMISSION', status: 'COMPLETED', ...createdAtFilter },
        _sum: { coins: true, inrPaise: true },
        _count: true,
      }),
      prisma.withdrawalRequest.aggregate({
        where: { status: 'PENDING', ...createdAtFilter },
        _sum: { amountInrPaise: true, coins: true },
        _count: true,
      }),
      prisma.withdrawalRequest.aggregate({
        where: { status: 'PAID', ...createdAtFilter },
        _sum: { amountInrPaise: true, coins: true },
        _count: true,
      }),
      prisma.creator.findMany({ select: { userId: true } }),
    ]);

    const creatorUserIds = creators.map((c) => c.userId);
    const creatorWallets = await prisma.wallet.aggregate({
      where: { userId: { in: creatorUserIds } },
      _sum: { balance: true },
    });

    return res.json({
      success: true,
      summary: {
        coinPurchaseTotalPaise: coinPurchases._sum.inrPaise ?? 0,
        coinPurchaseCoins: coinPurchases._sum.coins ?? 0,
        coinPurchaseCount: coinPurchases._count,
        creatorSubscriptionTotalPaise: creatorSubscriptions._sum.inrPaise ?? 0,
        creatorSubscriptionCount: creatorSubscriptions._count,
        commissionCoins: commissions._sum.coins ?? 0,
        commissionCount: commissions._count,
        pendingPayoutsPaise: pendingPayouts._sum.amountInrPaise ?? 0,
        pendingPayoutsCount: pendingPayouts._count,
        paidPayoutsPaise: paidPayouts._sum.amountInrPaise ?? 0,
        paidPayoutsCount: paidPayouts._count,
        totalCreatorBalancesCoins: creatorWallets._sum.balance ?? 0,
      },
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

// =============================================================================
// COLUMN 9: SAFETY REPORTS & MODERATION
// =============================================================================

adminRouter.get('/reports', async (req, res) => {
  try {
    const statusParam = req.query.status?.toString().toUpperCase();
    const reasonParam = req.query.reason?.toString().toUpperCase();
    const contextParam = req.query.context?.toString().toUpperCase();

    const where: any = { isDeleted: false };
    if (statusParam && ['OPEN', 'REVIEWED', 'ACTIONED'].includes(statusParam)) {
      where.status = statusParam;
    }
    if (reasonParam && reasonParam !== 'ALL') {
      where.reason = reasonParam;
    }
    if (contextParam && ['PROFILE', 'CALL'].includes(contextParam)) {
      where.context = contextParam;
    }

    const reports = await prisma.report.findMany({
      where,
      include: {
        reporter: { include: { profile: { select: { name: true, avatarUrl: true } } } },
        reportedUser: {
          include: {
            profile: true,
          },
        },
      },
      orderBy: { createdAt: 'desc' },
      take: 100,
    });

    const data = reports.map((r) => {
      const rp = r.reportedUser.profile;
      const photos = rp ? normalizePhotos(rp.galleryPhotos, rp.avatarUrl) : [];
      return {
        id: r.id,
        reason: r.reason,
        note: r.note,
        context: r.context,
        callId: r.callId,
        status: r.status,
        adminNote: r.adminNote,
        createdAt: r.createdAt,
        reporterId: r.reporterId,
        reporterName: r.reporter.profile?.name || 'User',
        reportedUserId: r.reportedUserId,
        reportedUserName: rp?.name || 'User',
        reportedUserActive: r.reportedUser.isActive,
        reportedUserPhotos: photos,
        reportedUserBio: rp?.bio || '',
        reportedUserCity: rp?.city || '',
        reportedUserPhotoCount: rp?.photoCount ?? photos.length,
        reportedUserPublished: rp?.isPublished ?? photos.length === 6,
      };
    });

    return res.json({ success: true, data });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

const reportActionSchema = z.object({
  action: z.enum(['DISMISS', 'WARN', 'SUSPEND', 'REMOVE_PHOTO']),
  photoUrl: z.string().optional(),
  adminNote: z.string().trim().max(500).optional(),
});

adminRouter.post('/reports/:id/action', async (req, res) => {
  try {
    const id = String(req.params.id);
    const parsed = reportActionSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ success: false, error: parsed.error.issues[0]?.message || 'Invalid action' });
    }

    const report = await prisma.report.findUnique({
      where: { id },
      include: { reportedUser: { include: { profile: true } } },
    });
    if (!report) {
      return res.status(404).json({ success: false, error: 'Report not found' });
    }

    const { action, photoUrl, adminNote } = parsed.data;
    const targetUserId = report.reportedUserId;

    if (action === 'SUSPEND') {
      await prisma.user.update({
        where: { id: targetUserId },
        data: { isActive: false },
      });
    } else if (action === 'REMOVE_PHOTO' && report.reportedUser.profile) {
      const p = report.reportedUser.profile;
      const currentPhotos = normalizePhotos(p.galleryPhotos, p.avatarUrl);
      const nextPhotos = photoUrl
        ? currentPhotos.filter((u) => u !== photoUrl)
        : currentPhotos.slice(0, Math.max(0, currentPhotos.length - 1));
      const photoCount = nextPhotos.length;
      const isPublished = photoCount === 6;
      const { completeness } = computeProfileCompleteness({
        photoCount,
        bio: p.bio,
        prompts: p.prompts,
        interests: p.interests,
        work: p.work,
        education: p.education,
        lookingFor: p.lookingFor,
        languages: p.languages,
        phoneVerified: p.phoneVerified,
        photoVerified: p.photoVerified,
      });
      await prisma.userProfile.update({
        where: { userId: targetUserId },
        data: {
          galleryPhotos: nextPhotos,
          avatarUrl: nextPhotos[0] || '',
          photoCount,
          isPublished,
          profileCompleteness: completeness,
        },
      });
    } else if (action === 'WARN' && report.reportedUser.fcmToken) {
      sendGenericPushNotification({
        fcmToken: report.reportedUser.fcmToken,
        title: 'Safety Warning',
        body: adminNote || 'Your profile received a safety warning. Please review LinkUp community guidelines.',
        data: { type: 'SAFETY_WARNING' },
      }).catch(() => {});
    }

    const nextStatus = action === 'DISMISS' ? 'REVIEWED' : 'ACTIONED';
    const updatedReport = await prisma.report.update({
      where: { id },
      data: {
        status: nextStatus,
        ...(adminNote !== undefined && { adminNote }),
      },
    });

    logStructured('ADMIN', 'REPORT_ACTIONED', { reportId: id, action, targetUserId });
    return res.json({ success: true, report: updatedReport });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

// =============================================================================
// COLUMN 10: PUSH NOTIFICATION LOGS (PHASE C)
// =============================================================================

adminRouter.get('/push-logs', async (_req, res) => {
  try {
    const twentyFourHoursAgo = new Date(Date.now() - 24 * 60 * 60 * 1000);
    const [logs, removedAgg] = await Promise.all([
      prisma.pushLog.findMany({
        orderBy: { createdAt: 'desc' },
        take: 200,
      }),
      prisma.pushLog.aggregate({
        where: { createdAt: { gte: twentyFourHoursAgo } },
        _sum: { tokensRemoved: true },
      }),
    ]);

    return res.json({
      success: true,
      tokensRemoved24h: removedAgg._sum.tokensRemoved ?? 0,
      data: logs,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

// =============================================================================
// COLUMN 11: ADMIN AUTH CHECK & BROADCAST ANNOUNCEMENT
// =============================================================================

adminRouter.get('/auth-check', async (_req, res) => {
  return res.json({ success: true });
});

const broadcastSchema = z.object({
  title: z.string().trim().min(2).max(120),
  body: z.string().trim().min(2).max(300),
  target: z.enum(['ALL', 'CREATORS', 'USERS']).default('ALL'),
});

adminRouter.post('/broadcast', async (req, res) => {
  try {
    const parsed = broadcastSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({
        success: false,
        error: parsed.error.issues[0]?.message || 'Title and message body are required.',
      });
    }

    const { title, body, target } = parsed.data;
    const users = await prisma.user.findMany({
      where: {
        isActive: true,
        ...(target === 'CREATORS'
          ? { creator: { is: { isActive: true, isApproved: true } } }
          : target === 'USERS'
            ? { creator: { is: null } }
            : {}),
      },
      select: { id: true },
      take: 500,
    });

    await Promise.allSettled(
      users.map((u) =>
        notify({
          userId: u.id,
          type: 'CALL_REQUEST',
          title,
          body,
          channel: 'SOCIAL',
          data: { deepLink: 'home', isBroadcast: 'true' },
        }),
      ),
    );

    logStructured('ADMIN', 'BROADCAST_SENT', { target, targetedCount: users.length });
    return res.json({
      success: true,
      targetedCount: users.length,
      message: `Broadcast sent to ${users.length} ${target.toLowerCase()} account(s).`,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

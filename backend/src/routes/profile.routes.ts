import { Router, type Request, type Response } from 'express';
import { z } from 'zod';
import { prisma } from '../lib/prisma.js';
import { anonymizeAndDeleteAccount } from '../lib/userCleanup.js';
import { invalidateCreatorsCache } from './creator.routes.js';
import { logStructured, requireAuth } from '../lib/settings.js';
import {
  computeProfileCompleteness,
  findOffPlatformContact,
  normalizePhotos,
} from '../lib/profileHelpers.js';

export const profileRouter = Router();

const promptItemSchema = z.object({
  question: z.string().trim().min(1, 'Prompt question is required').max(150),
  answer: z.string().trim().min(1, 'Prompt answer is required if a question is picked').max(150, 'Prompt answer must be at most 150 characters'),
});

const profileUpdateSchema = z.object({
  userId: z.string().uuid().optional(),
  name: z.string().trim().max(50).optional(),
  age: z.union([z.number(), z.string()]).optional(),
  bio: z.string().trim().max(150, 'Bio must be at most 150 characters').optional(),
  work: z.string().trim().max(60, 'Work must be at most 60 characters').optional(),
  education: z.string().trim().max(80, 'Education must be at most 80 characters').optional(),
  heightCm: z.union([z.number().int().min(100).max(250), z.null()]).optional(),
  lookingFor: z.string().trim().max(40).optional(),
  prompts: z.array(promptItemSchema).max(3, 'Maximum 3 prompts are allowed').optional(),
  city: z.string().trim().max(80).optional(),
  state: z.string().trim().max(80).optional(),
  country: z.string().trim().max(80).optional(),
  avatarUrl: z.string().trim().optional(),
  galleryPhotos: z.array(z.string().trim()).max(6, 'Maximum 6 photos are allowed').optional(),
  interests: z.array(z.string().trim().min(1)).max(8, 'Maximum 8 interests are allowed').optional(),
  languages: z.array(z.string().trim().min(1)).max(5, 'Maximum 5 languages are allowed').optional(),
  hideCity: z.boolean().optional(),
  hideOnlineStatus: z.boolean().optional(),
  currentStep: z.number().int().min(1).max(10).optional(),
  isCompleted: z.boolean().optional(),
  publish: z.boolean().optional(),
});

async function handleProfileUpsert(req: Request, res: Response) {
  try {
    const authUserId = (req as any).authUserId as string;
    const parsed = profileUpdateSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({
        success: false,
        error: parsed.error.issues[0]?.message || 'Invalid profile data',
      });
    }

    const data = parsed.data;
    const userId = authUserId;
    if (!userId) {
      return res.status(401).json({ success: false, error: 'Authentication required' });
    }

    let validatedAge: number | undefined;
    if (data.age !== undefined && String(data.age).trim() !== '') {
      const n = Number(data.age);
      if (!Number.isInteger(n) || n < 18 || n > 99) {
        return res.status(400).json({
          success: false,
          error: 'Age must be an integer between 18 and 99',
        });
      }
      validatedAge = n;
    }

    if (data.bio !== undefined) {
      const contactErr = findOffPlatformContact(data.bio);
      if (contactErr) {
        return res.status(400).json({ success: false, error: `Bio: ${contactErr}` });
      }
    }
    if (data.work !== undefined) {
      const contactErr = findOffPlatformContact(data.work);
      if (contactErr) {
        return res.status(400).json({ success: false, error: `Work: ${contactErr}` });
      }
    }
    if (data.education !== undefined) {
      const contactErr = findOffPlatformContact(data.education);
      if (contactErr) {
        return res.status(400).json({ success: false, error: `Education: ${contactErr}` });
      }
    }
    if (data.prompts !== undefined) {
      for (const p of data.prompts) {
        const contactErr = findOffPlatformContact(p.answer);
        if (contactErr) {
          return res.status(400).json({ success: false, error: `Prompt: ${contactErr}` });
        }
      }
    }

    if (data.interests !== undefined && data.interests.length > 0 && data.interests.length < 3) {
      return res.status(400).json({
        success: false,
        error: 'Select at least 3 interests (3 to 8 allowed)',
      });
    }

    const existing = await prisma.userProfile.findUnique({ where: { userId } });
    const user = await prisma.user.findUnique({
      where: { id: userId },
      select: { phoneVerified: true, isVerified: true },
    });

    const nextGalleryInput = data.galleryPhotos !== undefined ? data.galleryPhotos : existing?.galleryPhotos;
    const nextAvatarInput = data.avatarUrl !== undefined ? data.avatarUrl : existing?.avatarUrl;
    const normalizedPhotos = normalizePhotos(nextGalleryInput, nextAvatarInput);
    const photoCount = normalizedPhotos.length;
    const isPublished = photoCount === 6;

    if (data.publish === true && photoCount !== 6) {
      return res.status(400).json({
        success: false,
        error: 'Add all 6 photos to publish your profile',
      });
    }

    const phoneVerified = existing?.phoneVerified || user?.phoneVerified || false;
    const photoVerified = existing?.photoVerified || user?.isVerified || false;

    const { completeness, hint } = computeProfileCompleteness({
      photoCount,
      bio: data.bio ?? existing?.bio,
      prompts: data.prompts ?? existing?.prompts,
      interests: data.interests ?? existing?.interests,
      work: data.work ?? existing?.work,
      education: data.education ?? existing?.education,
      lookingFor: data.lookingFor ?? existing?.lookingFor,
      languages: data.languages ?? existing?.languages,
      phoneVerified,
      photoVerified,
    });

    const profile = await prisma.userProfile.upsert({
      where: { userId },
      update: {
        ...(data.name !== undefined && { name: data.name }),
        ...(validatedAge !== undefined && { age: validatedAge }),
        ...(data.bio !== undefined && { bio: data.bio }),
        ...(data.work !== undefined && { work: data.work }),
        ...(data.education !== undefined && { education: data.education }),
        ...(data.heightCm !== undefined && { heightCm: data.heightCm }),
        ...(data.lookingFor !== undefined && { lookingFor: data.lookingFor }),
        ...(data.prompts !== undefined && { prompts: data.prompts }),
        ...(data.city !== undefined && { city: data.city }),
        ...(data.state !== undefined && { state: data.state }),
        ...(data.country !== undefined && { country: data.country }),
        ...(normalizedPhotos.length > 0 && { avatarUrl: normalizedPhotos[0] }),
        ...(data.avatarUrl !== undefined && normalizedPhotos.length === 0 && { avatarUrl: '' }),
        ...(data.galleryPhotos !== undefined && { galleryPhotos: normalizedPhotos }),
        ...(data.interests !== undefined && { interests: data.interests }),
        ...(data.languages !== undefined && { languages: data.languages }),
        ...(data.hideCity !== undefined && { hideCity: data.hideCity }),
        ...(data.hideOnlineStatus !== undefined && { hideOnlineStatus: data.hideOnlineStatus }),
        ...(data.currentStep !== undefined && { currentStep: data.currentStep }),
        ...(data.isCompleted !== undefined && { isCompleted: data.isCompleted }),
        photoCount,
        isPublished,
        profileCompleteness: completeness,
        phoneVerified,
        photoVerified,
        lastActiveAt: new Date(),
      },
      create: {
        userId,
        name: data.name || '',
        age: validatedAge ?? 22,
        bio: data.bio || '',
        work: data.work ?? '',
        education: data.education ?? '',
        heightCm: data.heightCm ?? null,
        lookingFor: data.lookingFor ?? 'Friendship',
        prompts: data.prompts ?? undefined,
        city: data.city || '',
        state: data.state || '',
        country: data.country || 'India',
        avatarUrl: normalizedPhotos[0] || '',
        galleryPhotos: normalizedPhotos,
        interests: data.interests || [],
        languages: data.languages || [],
        hideCity: data.hideCity ?? false,
        hideOnlineStatus: data.hideOnlineStatus ?? false,
        photoCount,
        isPublished,
        profileCompleteness: completeness,
        phoneVerified,
        photoVerified,
        currentStep: data.currentStep || 1,
        isCompleted: data.isCompleted || false,
      },
    });

    invalidateCreatorsCache();
    const io = req.app.get('io');
    if (io) {
      io.emit('creators:refresh', { userId, action: 'profile_updated' });
    }

    logStructured('PROFILE', 'PROFILE_SAVED', {
      userId,
      photoCount,
      isPublished,
      completeness,
    });

    return res.json({
      success: true,
      profile,
      profileCompleteness: completeness,
      completenessHint: hint,
      photoCount,
      isPublished,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
}

/**
 * GET /api/v1/profile/me?userId=...
 * Fetch user's profile and wallet
 */
profileRouter.get('/me', requireAuth, async (req, res) => {
  try {
    const userId = (req as any).authUserId as string;

    const user = await prisma.user.findUnique({
      where: { id: userId },
      include: {
        profile: true,
        wallet: true,
      },
    });

    if (!user) {
      return res.status(404).json({ error: 'User not found' });
    }

    const p = user.profile;
    const photos = p ? normalizePhotos(p.galleryPhotos, p.avatarUrl) : [];
    const { completeness, hint } = computeProfileCompleteness({
      photoCount: photos.length,
      bio: p?.bio,
      prompts: p?.prompts,
      interests: p?.interests,
      work: p?.work,
      education: p?.education,
      lookingFor: p?.lookingFor,
      languages: p?.languages,
      phoneVerified: p?.phoneVerified || user.phoneVerified,
      photoVerified: p?.photoVerified || user.isVerified,
    });

    return res.json({
      success: true,
      user: {
        id: user.id,
        phone: user.phone,
        email: user.email,
        role: user.role,
        isVerified: user.isVerified,
        isActive: user.isActive,
        profile: p ? { ...p, profileCompleteness: completeness, completenessHint: hint } : null,
        wallet: user.wallet,
      },
    });
  } catch (error: any) {
    return res.status(500).json({ error: error.message });
  }
});

/**
 * PUT /api/v1/profile
 * Full profile update with 6-photo publish rule, contact filter, and completeness calculation
 */
profileRouter.put('/', requireAuth, handleProfileUpsert);

/**
 * PUT / POST /api/v1/profile/onboarding
 * Save progressive onboarding data (10 steps)
 */
profileRouter.put('/onboarding', requireAuth, handleProfileUpsert);
profileRouter.post('/onboarding', requireAuth, handleProfileUpsert);

/**
 * PUT / POST /api/v1/profile/fcm-token
 * Register or update user's Firebase Cloud Messaging token for incoming call notifications
 */
async function handleFcmTokenUpdate(req: Request, res: Response) {
  try {
    const authUserId = (req as any).authUserId as string;
    const { fcmToken } = req.body || {};
    if (!fcmToken) {
      return res.status(400).json({ success: false, error: 'fcmToken is required' });
    }

    const cleanToken = String(fcmToken).trim();
    const cleanUid = String(authUserId);
    await prisma.user.update({
      where: { id: cleanUid },
      data: { fcmToken: cleanToken },
    });
    await prisma.deviceToken.upsert({
      where: { token: cleanToken },
      update: { userId: cleanUid, lastSeenAt: new Date() },
      create: { userId: cleanUid, token: cleanToken, platform: 'android' },
    }).catch(() => {});

    return res.json({ success: true });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
}

profileRouter.put('/fcm-token', requireAuth, handleFcmTokenUpdate);
profileRouter.post('/fcm-token', requireAuth, handleFcmTokenUpdate);

/**
 * GET /api/v1/profile/deletion-summary
 * Returns remaining wallet balance & pending withdrawals so UI can warn user before deletion
 */
profileRouter.get('/deletion-summary', requireAuth, async (req, res) => {
  try {
    const authUserId = String((req as any).authUserId);
    const [wallet, creator] = await Promise.all([
      prisma.wallet.findUnique({ where: { userId: authUserId } }),
      prisma.creator.findUnique({ where: { userId: authUserId }, select: { id: true } }),
    ]);

    const pendingWithdrawalsCount = creator
      ? await prisma.withdrawalRequest.count({
          where: { creatorId: creator.id, status: 'PENDING' },
        })
      : 0;

    return res.json({
      success: true,
      coinBalance: wallet?.balance ?? 0,
      pendingWithdrawalsCount,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * DELETE /api/v1/profile/delete-account
 * User permanently deletes/anonymizes their own account from the mobile app
 */
profileRouter.delete('/delete-account', requireAuth, async (req, res) => {
  try {
    const authUserId = (req as any).authUserId as string;
    const result = await anonymizeAndDeleteAccount(String(authUserId));
    if (!result.success) {
      return res.status(404).json({ success: false, error: 'User not found in database' });
    }

    return res.json({
      success: true,
      firebaseDeleted: result.firebaseDeleted,
      firebaseReason: result.firebaseReason,
      message: 'Your personal data has been erased. Financial transaction records required by law are retained in anonymized form.',
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

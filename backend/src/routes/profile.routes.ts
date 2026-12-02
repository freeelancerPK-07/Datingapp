import { Router } from 'express';
import { prisma } from '../lib/prisma.js';
import { deleteUserPermanently } from '../lib/userCleanup.js';

export const profileRouter = Router();

/**
 * GET /api/v1/profile/me?userId=...
 * Fetch user's profile and wallet
 */
profileRouter.get('/me', async (req, res) => {
  try {
    const { userId } = req.query;
    if (!userId) {
      return res.status(400).json({ error: 'userId is required' });
    }

    const user = await prisma.user.findUnique({
      where: { id: String(userId) },
      include: {
        profile: true,
        wallet: true,
      },
    });

    if (!user) {
      return res.status(404).json({ error: 'User not found' });
    }

    return res.json({
      success: true,
      user: {
        id: user.id,
        phone: user.phone,
        email: user.email,
        role: user.role,
        isVerified: user.isVerified,
        profile: user.profile,
        wallet: user.wallet,
      },
    });
  } catch (error: any) {
    return res.status(500).json({ error: error.message });
  }
});

/**
 * PUT /api/v1/profile/onboarding
 * Save progressive onboarding data (10 steps)
 */
profileRouter.put('/onboarding', async (req, res) => {
  try {
    const {
      userId,
      name,
      age,
      bio,
      work,
      lookingFor,
      prompts,
      city,
      state,
      country,
      avatarUrl,
      galleryPhotos,
      interests,
      languages,
      currentStep,
      isCompleted,
    } = req.body;

    if (!userId) {
      return res.status(400).json({ error: 'userId is required' });
    }

    let validatedAge: number | undefined;
    if (age !== undefined && age !== null && String(age).trim() !== '') {
      const n = Number(age);
      if (!Number.isInteger(n) || n < 18 || n > 99) {
        return res.status(400).json({ success: false, error: 'Age must be an integer between 18 and 99' });
      }
      validatedAge = n;
    }

    let validatedWork: string | undefined;
    if (work !== undefined && work !== null) {
      const w = String(work).trim();
      if (w.length > 60) {
        return res.status(400).json({ success: false, error: 'Work must be at most 60 characters' });
      }
      validatedWork = w;
    }

    let validatedLookingFor: string | undefined;
    if (lookingFor !== undefined && lookingFor !== null) {
      validatedLookingFor = String(lookingFor).trim().slice(0, 40);
    }

    let validatedPrompts: Array<{ question: string; answer: string }> | undefined;
    if (prompts !== undefined && prompts !== null) {
      if (!Array.isArray(prompts)) {
        return res.status(400).json({ success: false, error: 'Prompts must be an array' });
      }
      if (prompts.length > 3) {
        return res.status(400).json({ success: false, error: 'Maximum 3 prompts are allowed' });
      }
      validatedPrompts = [];
      for (const p of prompts) {
        const q = String(p?.question || '').trim();
        const a = String(p?.answer || '').trim();
        if (!q || !a) {
          return res.status(400).json({
            success: false,
            error: 'Each selected prompt must include both a question and a non-empty answer',
          });
        }
        if (a.length > 150) {
          return res.status(400).json({
            success: false,
            error: 'Prompt answer must be at most 150 characters',
          });
        }
        validatedPrompts.push({ question: q, answer: a });
      }
    }

    const profile = await prisma.userProfile.upsert({
      where: { userId },
      update: {
        ...(name !== undefined && { name }),
        ...(validatedAge !== undefined && { age: validatedAge }),
        ...(bio !== undefined && { bio }),
        ...(validatedWork !== undefined && { work: validatedWork }),
        ...(validatedLookingFor !== undefined && { lookingFor: validatedLookingFor }),
        ...(validatedPrompts !== undefined && { prompts: validatedPrompts }),
        ...(city !== undefined && { city }),
        ...(state !== undefined && { state }),
        ...(country !== undefined && { country }),
        ...(avatarUrl !== undefined && { avatarUrl }),
        ...(galleryPhotos !== undefined && { galleryPhotos }),
        ...(interests !== undefined && { interests }),
        ...(languages !== undefined && { languages }),
        ...(currentStep !== undefined && { currentStep }),
        ...(isCompleted !== undefined && { isCompleted }),
      },
      create: {
        userId,
        name: name || '',
        age: validatedAge ?? 22,
        bio: bio || '',
        work: validatedWork ?? '',
        lookingFor: validatedLookingFor ?? 'Video Hangouts',
        prompts: validatedPrompts ?? undefined,
        city: city || '',
        state: state || '',
        country: country || 'India',
        avatarUrl: avatarUrl || '',
        galleryPhotos: galleryPhotos || [],
        interests: interests || [],
        languages: languages || [],
        currentStep: currentStep || 1,
        isCompleted: isCompleted || false,
      },
    });

    return res.json({ success: true, profile });
  } catch (error: any) {
    return res.status(500).json({ error: error.message });
  }
});

/**
 * PUT /api/v1/profile/fcm-token
 * Register or update user's Firebase Cloud Messaging token for incoming call notifications
 */
profileRouter.put('/fcm-token', async (req, res) => {
  try {
    const { userId, fcmToken } = req.body;
    if (!userId || !fcmToken) {
      return res.status(400).json({ success: false, error: 'userId and fcmToken are required' });
    }

    await prisma.user.update({
      where: { id: String(userId) },
      data: { fcmToken: String(fcmToken).trim() },
    });

    return res.json({ success: true });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * DELETE /api/v1/profile/delete-account
 * User permanently deletes their own account from the mobile app
 */
profileRouter.delete('/delete-account', async (req, res) => {
  try {
    const { userId } = req.body;
    if (!userId) {
      return res.status(400).json({ success: false, error: 'userId is required' });
    }

    const result = await deleteUserPermanently(String(userId));
    if (!result.success) {
      return res.status(404).json({ success: false, error: 'User not found in database' });
    }

    return res.json({
      success: true,
      firebaseDeleted: result.firebaseDeleted,
      firebaseReason: result.firebaseReason,
      message: 'Your account and all associated data have been permanently deleted from database and Firebase.',
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

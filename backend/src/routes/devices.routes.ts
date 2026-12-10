import { Router } from 'express';
import { z } from 'zod';
import { prisma } from '../lib/prisma.js';
import { requireAuth } from '../lib/settings.js';

export const devicesRouter = Router();
devicesRouter.use(requireAuth);

const registerDeviceSchema = z.object({
  token: z.string().trim().min(10).max(4096),
  platform: z.string().trim().max(20).optional().default('android'),
  appVersion: z.string().trim().max(30).optional().default('1.0.0'),
  tzOffsetMinutes: z.number().int().min(-720).max(840).optional().default(330),
});

devicesRouter.post('/', async (req, res) => {
  try {
    const userId = (req as any).authUserId as string;
    const parsed = registerDeviceSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({
        success: false,
        error: parsed.error.issues[0]?.message || 'Invalid device token',
      });
    }

    const { token, platform, appVersion, tzOffsetMinutes } = parsed.data;

    const device = await prisma.deviceToken.upsert({
      where: { token },
      update: {
        userId,
        platform,
        appVersion,
        tzOffsetMinutes,
        lastSeenAt: new Date(),
      },
      create: {
        userId,
        token,
        platform,
        appVersion,
        tzOffsetMinutes,
      },
    });

    await prisma.user.update({
      where: { id: userId },
      data: { fcmToken: token },
    }).catch(() => {});

    return res.json({ success: true, device });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

devicesRouter.delete('/:token', async (req, res) => {
  try {
    const userId = (req as any).authUserId as string;
    const token = decodeURIComponent(String(req.params.token || '')).trim();
    if (!token) {
      return res.status(400).json({ success: false, error: 'Token is required' });
    }

    await prisma.deviceToken.deleteMany({
      where: { userId, token },
    });

    return res.json({ success: true });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

import { Router } from 'express';
import { z } from 'zod';
import { prisma } from '../lib/prisma.js';
import { requireAuth } from '../lib/settings.js';
import { notify } from '../services/notification.service.js';

export const notificationsRouter = Router();
notificationsRouter.use(requireAuth);

const prefsUpdateSchema = z.object({
  callsEnabled: z.boolean().optional(),
  followsEnabled: z.boolean().optional(),
  likesEnabled: z.boolean().optional(),
  callRequestsEnabled: z.boolean().optional(),
  payoutsEnabled: z.boolean().optional(),
  walletEnabled: z.boolean().optional(),
  vibrate: z.boolean().optional(),
  quietHoursEnabled: z.boolean().optional(),
  quietStartMinute: z.number().int().min(0).max(1439).optional(),
  quietEndMinute: z.number().int().min(0).max(1439).optional(),
});

notificationsRouter.get('/prefs', async (req, res) => {
  try {
    const userId = (req as any).authUserId as string;
    const prefs = await prisma.notificationPref.upsert({
      where: { userId },
      update: {},
      create: { userId },
    });
    return res.json({ success: true, prefs });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

notificationsRouter.put('/prefs', async (req, res) => {
  try {
    const userId = (req as any).authUserId as string;
    const parsed = prefsUpdateSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({
        success: false,
        error: parsed.error.issues[0]?.message || 'Invalid notification preferences',
      });
    }

    const prefs = await prisma.notificationPref.upsert({
      where: { userId },
      update: parsed.data,
      create: { userId, ...parsed.data },
    });

    return res.json({ success: true, prefs });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

notificationsRouter.get('/unread-count', async (req, res) => {
  try {
    const userId = (req as any).authUserId as string;
    const count = await prisma.notification.count({
      where: { userId, readAt: null },
    });
    return res.json({ success: true, unreadCount: count });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

notificationsRouter.get('/', async (req, res) => {
  try {
    const userId = (req as any).authUserId as string;
    const cursor = req.query.cursor ? String(req.query.cursor) : undefined;
    const limit = Math.min(50, Math.max(1, Number(req.query.limit) || 20));

    const items = await prisma.notification.findMany({
      where: { userId },
      orderBy: [{ createdAt: 'desc' }, { id: 'desc' }],
      take: limit + 1,
      ...(cursor ? { cursor: { id: cursor }, skip: 1 } : {}),
    });

    const hasMore = items.length > limit;
    const sliced = hasMore ? items.slice(0, limit) : items;
    const nextCursor = hasMore && sliced.length > 0 ? sliced[sliced.length - 1].id : null;

    const unreadCount = await prisma.notification.count({
      where: { userId, readAt: null },
    });

    return res.json({
      success: true,
      items: sliced,
      nextCursor,
      unreadCount,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

const readSchema = z.object({
  ids: z.array(z.string().uuid()).optional(),
  all: z.boolean().optional(),
});

notificationsRouter.post('/read', async (req, res) => {
  try {
    const userId = (req as any).authUserId as string;
    const parsed = readSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({ success: false, error: 'Invalid read request' });
    }

    const now = new Date();
    if (parsed.data.all) {
      await prisma.notification.updateMany({
        where: { userId, readAt: null },
        data: { readAt: now },
      });
    } else if (parsed.data.ids && parsed.data.ids.length > 0) {
      await prisma.notification.updateMany({
        where: { userId, id: { in: parsed.data.ids }, readAt: null },
        data: { readAt: now },
      });
    }

    const unreadCount = await prisma.notification.count({
      where: { userId, readAt: null },
    });

    return res.json({ success: true, unreadCount });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

notificationsRouter.post('/test', async (req, res) => {
  try {
    const authUserId = (req as any).authUserId as string;
    await notify({
      userId: authUserId,
      type: 'CALL_REQUEST',
      title: 'LinkUp Test Alert',
      body: 'Lock-screen and background notifications are working!',
      channel: 'SOCIAL',
      data: { deepLink: 'creator_calls', isTest: 'true' },
    });
    return res.json({ success: true });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

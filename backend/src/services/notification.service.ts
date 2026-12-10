import type { Server as SocketIOServer } from 'socket.io';
import { prisma } from '../lib/prisma.js';

let _notificationIo: SocketIOServer | null = null;
export function setNotificationIo(io: SocketIOServer) {
  _notificationIo = io;
}
import { getFirebaseMessaging } from '../lib/firebaseAdmin.js';
import { logStructured } from '../lib/settings.js';
import { isBlockedBetween } from '../lib/profileHelpers.js';

export type NotificationTypeName =
  | 'CALL_MISSED'
  | 'FOLLOW'
  | 'LIKE_DIGEST'
  | 'CALL_REQUEST'
  | 'CREATOR_ONLINE'
  | 'PAYOUT_PAID'
  | 'PAYOUT_REJECTED'
  | 'LOW_BALANCE'
  | 'SYSTEM';

export interface NotifyResult {
  successCount: number;
  tokensTried: number;
  errorCode: string | null;
}

export interface NotifyParams {
  userId: string;
  type: NotificationTypeName | 'INCOMING_CALL' | 'CALL_CANCEL';
  title: string;
  body: string;
  data?: Record<string, string>;
  actorUserId?: string;
  channel: 'CALL' | 'SOCIAL';
}

function isWithinQuietHours(
  startMin: number,
  endMin: number,
  tzOffsetMinutes: number
): boolean {
  const nowUtcMs = Date.now();
  const localMs = nowUtcMs + tzOffsetMinutes * 60 * 1000;
  const localDate = new Date(localMs);
  const currentMin = localDate.getUTCHours() * 60 + localDate.getUTCMinutes();
  if (startMin === endMin) return false;
  if (startMin < endMin) {
    return currentMin >= startMin && currentMin < endMin;
  }
  // Overnight range e.g. 23:00 (1380) to 07:00 (420)
  return currentMin >= startMin || currentMin < endMin;
}

async function getOrCreatePrefs(userId: string) {
  return prisma.notificationPref.upsert({
    where: { userId },
    update: {},
    create: { userId },
  });
}

async function sendToUserTokens(params: {
  userId: string;
  type: string;
  fcmBuilder: (tzOffsetMinutes: number, vibrate: boolean) => any;
  vibrate: boolean;
  skipQuietHoursCheck?: boolean;
  quietHoursEnabled?: boolean;
  quietStartMinute?: number;
  quietEndMinute?: number;
}): Promise<NotifyResult> {
  const messaging = getFirebaseMessaging();
  const deviceTokens = await prisma.deviceToken.findMany({
    where: { userId: params.userId },
  });

  // Backward-compatible fallback to user.fcmToken if no DeviceToken rows exist yet
  const tokenEntries: Array<{ id?: string; token: string; tzOffsetMinutes: number }> =
    deviceTokens.map((d) => ({
      id: d.id,
      token: d.token,
      tzOffsetMinutes: d.tzOffsetMinutes,
    }));

  if (tokenEntries.length === 0) {
    const u = await prisma.user.findUnique({
      where: { id: params.userId },
      select: { fcmToken: true },
    });
    if (u?.fcmToken && u.fcmToken.trim()) {
      tokenEntries.push({ token: u.fcmToken.trim(), tzOffsetMinutes: 330 });
    }
  }

  if (!messaging || tokenEntries.length === 0) {
    const reason = !messaging ? 'FIREBASE_NOT_CONFIGURED' : 'NO_DEVICE_TOKENS';
    await prisma.pushLog.create({
      data: {
        userId: params.userId,
        type: params.type,
        status: 'SKIPPED',
        errorCode: reason,
        tokensTried: 0,
        tokensRemoved: 0,
      },
    }).catch(() => {});
    return { successCount: 0, tokensTried: 0, errorCode: reason };
  }

  // Quiet hours check for social pushes using primary device tzOffset
  if (
    !params.skipQuietHoursCheck &&
    params.quietHoursEnabled &&
    isWithinQuietHours(
      params.quietStartMinute ?? 1380,
      params.quietEndMinute ?? 420,
      tokenEntries[0].tzOffsetMinutes
    )
  ) {
    await prisma.pushLog.create({
      data: {
        userId: params.userId,
        type: params.type,
        status: 'SKIPPED',
        errorCode: 'QUIET_HOURS',
        tokensTried: 0,
        tokensRemoved: 0,
      },
    }).catch(() => {});
    logStructured('PUSH', 'PUSH_SKIPPED_QUIET_HOURS', { userId: params.userId, type: params.type });
    return { successCount: 0, tokensTried: 0, errorCode: 'QUIET_HOURS' };
  }

  let successCount = 0;
  let removedCount = 0;
  let lastErrorCode: string | null = null;

  for (const entry of tokenEntries) {
    try {
      const payload = params.fcmBuilder(entry.tzOffsetMinutes, params.vibrate);
      await messaging.send({
        token: entry.token,
        ...payload,
      });
      successCount++;
    } catch (err: any) {
      const code = String(err?.code || err?.errorInfo?.code || err?.message || 'unknown');
      lastErrorCode = code;
      if (
        code.includes('registration-token-not-registered') ||
        code.includes('invalid-argument')
      ) {
        removedCount++;
        if (entry.id) {
          await prisma.deviceToken.delete({ where: { id: entry.id } }).catch(() => {});
        } else {
          await prisma.deviceToken.deleteMany({ where: { token: entry.token } }).catch(() => {});
        }
      }
    }
  }

  const status = successCount > 0 ? 'SENT' : 'FAILED';
  await prisma.pushLog.create({
    data: {
      userId: params.userId,
      type: params.type,
      status,
      errorCode: successCount > 0 ? null : lastErrorCode,
      tokensTried: tokenEntries.length,
      tokensRemoved: removedCount,
    },
  }).catch(() => {});

  logStructured('PUSH', 'PUSH_ATTEMPT', {
    type: params.type,
    userId: params.userId,
    tokensTried: tokenEntries.length,
    successCount,
    removedCount,
    errorCode: lastErrorCode,
  });

  return {
    successCount,
    tokensTried: tokenEntries.length,
    errorCode: successCount > 0 ? null : lastErrorCode,
  };
}

export async function notify(params: NotifyParams): Promise<NotifyResult> {
  try {
    const user = await prisma.user.findUnique({
      where: { id: params.userId },
      select: { isActive: true },
    });
    if (!user || !user.isActive) {
      return { successCount: 0, tokensTried: 0, errorCode: 'USER_INACTIVE' };
    }

    if (params.actorUserId && (await isBlockedBetween(params.userId, params.actorUserId))) {
      return { successCount: 0, tokensTried: 0, errorCode: 'BLOCKED' };
    }

    const prefs = await getOrCreatePrefs(params.userId);
    const dataMap = params.data || {};

    // Always store Notification row for SOCIAL types (even if push is skipped by toggle/quiet hours)
    if (params.channel === 'SOCIAL' && params.type !== 'INCOMING_CALL' && params.type !== 'CALL_CANCEL') {
      const createdNotif = await prisma.notification.create({
        data: {
          userId: params.userId,
          type: params.type as NotificationTypeName,
          title: params.title,
          body: params.body,
          data: dataMap,
          actorUserId: params.actorUserId,
        },
      });
      if (_notificationIo) {
        const unreadCount = await prisma.notification.count({
          where: { userId: params.userId, readAt: null },
        });
        _notificationIo.to(`user_${params.userId}`).emit('notification:new', {
          id: createdNotif.id,
          type: createdNotif.type,
          title: createdNotif.title,
          body: createdNotif.body,
          data: dataMap,
          unreadCount,
          createdAt: createdNotif.createdAt.toISOString(),
        });
      }
    }

    // Check per-type toggle
    if (params.channel === 'CALL') {
      if (!prefs.callsEnabled && params.type !== 'CALL_CANCEL') {
        return { successCount: 0, tokensTried: 0, errorCode: 'CALLS_DISABLED' };
      }
    } else {
      if (params.type === 'FOLLOW' && !prefs.followsEnabled) return { successCount: 0, tokensTried: 0, errorCode: 'PREF_DISABLED' };
      if (params.type === 'LIKE_DIGEST' && !prefs.likesEnabled) return { successCount: 0, tokensTried: 0, errorCode: 'PREF_DISABLED' };
      if ((params.type === 'CALL_REQUEST' || params.type === 'CREATOR_ONLINE') && !prefs.callRequestsEnabled) return { successCount: 0, tokensTried: 0, errorCode: 'PREF_DISABLED' };
      if ((params.type === 'PAYOUT_PAID' || params.type === 'PAYOUT_REJECTED') && !prefs.payoutsEnabled) return { successCount: 0, tokensTried: 0, errorCode: 'PREF_DISABLED' };
      if (params.type === 'LOW_BALANCE' && !prefs.walletEnabled) return { successCount: 0, tokensTried: 0, errorCode: 'PREF_DISABLED' };
    }

    if (params.type === 'INCOMING_CALL') {
      const callId = dataMap.callId || '';
      return await sendToUserTokens({
        userId: params.userId,
        type: 'incoming_call',
        vibrate: prefs.vibrate,
        skipQuietHoursCheck: true,
        fcmBuilder: (_tz, vibrate) => ({
          data: {
            ...dataMap,
            type: 'incoming_call',
            vibrate: vibrate ? 'true' : 'false',
          },
          android: {
            priority: 'high' as const,
            ttl: 45000,
            collapseKey: callId ? `call_${callId}` : undefined,
          },
        }),
      });
    }

    if (params.type === 'CALL_CANCEL') {
      return await sendToUserTokens({
        userId: params.userId,
        type: 'call_cancel',
        vibrate: false,
        skipQuietHoursCheck: true,
        fcmBuilder: () => ({
          data: {
            type: 'call_cancel',
            callId: dataMap.callId || '',
            reason: dataMap.reason || 'CANCELLED',
          },
          android: {
            priority: 'high' as const,
            ttl: 30000,
          },
        }),
      });
    }

    // SOCIAL push
    const isHigh = params.type === 'CALL_MISSED' || params.type === 'CALL_REQUEST';
    return await sendToUserTokens({
      userId: params.userId,
      type: params.type,
      vibrate: prefs.vibrate,
      skipQuietHoursCheck: false,
      quietHoursEnabled: prefs.quietHoursEnabled,
      quietStartMinute: prefs.quietStartMinute,
      quietEndMinute: prefs.quietEndMinute,
      fcmBuilder: () => ({
        notification: {
          title: params.title,
          body: params.body,
        },
        data: {
          ...dataMap,
          type: params.type,
        },
        android: {
          priority: 'high' as const,
          notification: {
            channelId: 'social_v2',
          },
        },
      }),
    });
  } catch (err: any) {
    console.error('[NotificationService] notify error:', err?.message || err);
    return {
      successCount: 0,
      tokensTried: 0,
      errorCode: String(err?.message || err || 'UNKNOWN_ERROR'),
    };
  }
}

export async function runLikeDigestJob(): Promise<void> {
  try {
    const twoHoursAgo = new Date(Date.now() - 2 * 60 * 60 * 1000);
    const unseen = await prisma.creatorLikeEvent.findMany({
      where: { digestedAt: null },
      select: { id: true, creatorId: true, likerUserId: true },
    });
    if (unseen.length === 0) return;

    const byCreator = new Map<string, { eventIds: string[]; likers: Set<string> }>();
    for (const ev of unseen) {
      const entry = byCreator.get(ev.creatorId) || { eventIds: [], likers: new Set<string>() };
      entry.eventIds.push(ev.id);
      entry.likers.add(ev.likerUserId);
      byCreator.set(ev.creatorId, entry);
    }

    for (const [creatorId, group] of byCreator.entries()) {
      const creator = await prisma.creator.findUnique({
        where: { id: creatorId },
        select: { userId: true, lastLikeDigestAt: true },
      });
      if (!creator) continue;
      if (creator.lastLikeDigestAt && creator.lastLikeDigestAt > twoHoursAgo) {
        continue;
      }

      const count = group.likers.size;
      const body = count === 1
        ? '1 person liked your profile'
        : `${count} people liked your profile`;

      await notify({
        userId: creator.userId,
        type: 'LIKE_DIGEST',
        title: 'New profile likes',
        body,
        data: { deepLink: 'creator_likes', count: String(count) },
        channel: 'SOCIAL',
      });

      const now = new Date();
      await prisma.$transaction([
        prisma.creatorLikeEvent.updateMany({
          where: { id: { in: group.eventIds } },
          data: { digestedAt: now },
        }),
        prisma.creator.update({
          where: { id: creatorId },
          data: { lastLikeDigestAt: now },
        }),
      ]);
    }
  } catch (err: any) {
    console.error('[NotificationService] runLikeDigestJob error:', err?.message || err);
  }
}

export async function runNotificationCleanupJob(): Promise<void> {
  try {
    const sixtyDaysAgo = new Date(Date.now() - 60 * 24 * 60 * 60 * 1000);
    const ninetyDaysAgo = new Date(Date.now() - 90 * 24 * 60 * 60 * 1000);

    await Promise.all([
      prisma.notification.deleteMany({
        where: { readAt: { not: null, lt: sixtyDaysAgo } },
      }),
      prisma.deviceToken.deleteMany({
        where: { lastSeenAt: { lt: ninetyDaysAgo } },
      }),
    ]);
  } catch (err: any) {
    console.error('[NotificationService] cleanup error:', err?.message || err);
  }
}

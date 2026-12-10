import { Router } from 'express';
import { z } from 'zod';
import { prisma } from '../lib/prisma.js';
import { generateAgoraTokens, generateAgoraTokenForChannel, getAgoraConfig } from '../lib/agora.js';
import { extractBearerUserId, getAppSettings, logStructured, requireAuth } from '../lib/settings.js';
import { invalidateCreatorsCache } from './creator.routes.js';
import { isBlockedBetween } from '../lib/profileHelpers.js';
import { callBillingManager } from '../services/call-billing.manager.js';
import { notify } from '../services/notification.service.js';

export const callRouter = Router();

/**
 * POST /api/v1/calls/initiate
 * Pre-call feasibility check + session initialization + Agora token
 */
callRouter.post('/initiate', async (req, res) => {
  try {
    const { callerId, creatorId, callType = 'VIDEO', durationMinutes = 10 } = req.body;

    if (!callerId || !creatorId) {
      return res.status(400).json({ success: false, error: 'callerId and creatorId are required' });
    }

    const settings = await getAppSettings();

    // 1. Check Global Admin Killswitch
    if (!settings.isVideoConnectionEnabled) {
      return res.status(403).json({
        success: false,
        error: 'Video connections are temporarily disabled for administrative maintenance',
      });
    }

    // 2. Fetch Creator and verify availability
    const creator = await prisma.creator.findFirst({
      where: {
        OR: [
          { id: String(creatorId) },
          { userId: String(creatorId) },
        ],
      },
      include: { user: { include: { profile: true } } },
    });

    if (!creator || !creator.user.isActive) {
      return res.status(404).json({ success: false, error: 'Creator not found' });
    }

    const callerAccount = await prisma.user.findUnique({
      where: { id: String(callerId) },
      select: { isActive: true },
    });
    if (!callerAccount || !callerAccount.isActive) {
      return res.status(403).json({ success: false, error: 'Account suspended' });
    }

    if (await isBlockedBetween(String(callerId), creator.userId)) {
      return res.status(403).json({ success: false, error: 'Cannot call this user' });
    }

    if (!creator.isOnline || !creator.isAvailable) {
      return res.status(400).json({ success: false, error: 'Creator is currently busy or offline' });
    }

    const normalizedType = callType === 'VOICE' ? 'VOICE' : 'VIDEO';
    const ratePerMin = await callBillingManager.computeEffectiveRate(creator.id, normalizedType);
    const minRequiredCoins = ratePerMin * settings.minBalanceMinutes;

    // 3. Fetch Caller Wallet & Check Balance (>= effectiveRate * minBalanceMinutes)
    const callerWallet = await prisma.wallet.findUnique({
      where: { userId: callerId },
    });

    if (!callerWallet) {
      return res.status(404).json({ success: false, error: 'Caller wallet not found' });
    }

    if (callerWallet.isFrozen || settings.isFreezeBalance) {
      return res.status(403).json({ success: false, error: 'Your coin balance is currently frozen' });
    }

    if (callerWallet.balance < minRequiredCoins) {
      return res.status(402).json({
        success: false,
        code: 'INSUFFICIENT_COINS',
        error: `Minimum ${minRequiredCoins} Coins (${settings.minBalanceMinutes} mins) required to start call.`,
        requiredCoins: minRequiredCoins,
        currentBalance: callerWallet.balance,
      });
    }

    // 4. Generate unique Agora Channel Name & Production RTC Tokens
    const safeCallerId = String(callerId).replace(/[^a-zA-Z0-9]/g, '').substring(0, 8);
    const safeCreatorId = String(creatorId).replace(/[^a-zA-Z0-9]/g, '').substring(0, 8);
    const agoraChannel = `call_${safeCallerId}_${safeCreatorId}_${Date.now()}`;
    const tokens = generateAgoraTokens(agoraChannel, 0, 0, 7200);
    const cappedDuration = Math.min(Math.max(Number(durationMinutes) || 10, 1), settings.maxCallDurationMinutes);

    // 5. Create CallSession in Database (status: RINGING)
    const callSession = await prisma.callSession.create({
      data: {
        callerId: String(callerId),
        payerId: String(callerId),
        creatorId: creator.id,
        callType: normalizedType,
        ratePerMin,
        durationMinutes: cappedDuration,
        status: 'RINGING',
        agoraChannel,
        initiatedBy: 'USER',
      },
    });

    logStructured('CALL', 'CALL_INITIATED', {
      callId: callSession.id,
      callerId,
      creatorId: creator.id,
      ratePerMin,
      durationMinutes: cappedDuration,
    });

    // 6. Emit real-time Socket.IO incoming call + FCM Push Notification (WhatsApp-style ringing)
    const callerUser = await prisma.user.findUnique({
      where: { id: String(callerId) },
      include: { profile: true },
    });
    const callerName = callerUser?.profile?.name || 'LinkUp Member';
    const callerAvatar = callerUser?.profile?.avatarUrl || callerUser?.profile?.galleryPhotos?.[0] || '';

    const io = req.app.get('io');
    if (io) {
      io.to(`user_${creator.userId}`).emit('call:incoming', {
        callId: callSession.id,
        callerId: String(callerId),
        callerName,
        callerAvatar,
        creatorId: creator.id,
        callType: callSession.callType,
        agoraAppId: tokens.appId,
        agoraChannel: tokens.channelName,
        agoraToken: tokens.creatorToken,
        ratePerMin,
      });
    }

    notify({
      userId: creator.userId,
      type: 'INCOMING_CALL',
      title: 'Incoming video call',
      body: `${callerName} is calling you on LinkUp`,
      actorUserId: String(callerId),
      channel: 'CALL',
      data: {
        callId: callSession.id,
        callerId: String(callerId),
        callerName,
        callerPhoto: callerAvatar,
        callerAge: String(callerUser?.profile?.age ?? 22),
        isInvite: 'false',
        rateLabel: `${ratePerMin} Coins/min`,
        readyToCall: 'true',
      },
    }).catch((err) => console.warn('[CallInitiate] FCM error:', err));

    return res.json({
      success: true,
      callId: callSession.id,
      agoraAppId: tokens.appId,
      agoraChannel: tokens.channelName,
      agoraToken: tokens.callerToken,
      callerToken: tokens.callerToken,
      creatorToken: tokens.creatorToken,
      ratePerMin,
      creator: {
        name: creator.user.profile?.name,
        photoUrl: creator.user.profile?.avatarUrl,
        profession: creator.profession,
      },
    });
  } catch (error: any) {
    return res.status(500).json({ error: error.message });
  }
});

/**
 * POST /api/v1/calls/invite-user
 * Creator invites a fan/user to a 1-on-1 video call (triggers Socket.IO + FCM mobile ringing)
 */
callRouter.post('/invite-user', async (req, res) => {
  try {
    const { creatorUserId, targetUserId, callType = 'VIDEO' } = req.body;
    if (!creatorUserId || !targetUserId) {
      return res.status(400).json({ success: false, error: 'creatorUserId and targetUserId are required' });
    }

    const creator = await prisma.creator.findFirst({
      where: {
        OR: [{ userId: String(creatorUserId) }, { id: String(creatorUserId) }],
      },
      include: { user: { include: { profile: true } } },
    });

    if (!creator || !creator.user.isActive) {
      return res.status(404).json({ success: false, error: 'Creator not found' });
    }

    const targetUser = await prisma.user.findUnique({
      where: { id: String(targetUserId) },
      include: { profile: true },
    });

    if (!targetUser || !targetUser.isActive) {
      return res.status(404).json({ success: false, error: 'Target user not found' });
    }

    if (await isBlockedBetween(creator.userId, targetUser.id)) {
      return res.status(403).json({ success: false, error: 'Cannot invite a blocked user' });
    }

    if (!targetUser.profile?.isPublished) {
      return res.status(400).json({
        success: false,
        code: 'PROFILE_NOT_PUBLISHED',
        error: 'This user has not published their 6-photo profile yet.',
      });
    }

    const settings = await getAppSettings();
    const normalizedType = callType === 'VOICE' ? 'VOICE' : 'VIDEO';
    const ratePerMin = await callBillingManager.computeEffectiveRate(creator.id, normalizedType);
    const safeCreator = creator.userId.replace(/[^a-zA-Z0-9]/g, '').substring(0, 8);
    const safeTarget = targetUser.id.replace(/[^a-zA-Z0-9]/g, '').substring(0, 8);
    const agoraChannel = `invite_${safeCreator}_${safeTarget}_${Date.now()}`;
    const tokens = generateAgoraTokens(agoraChannel, 0, 0, 7200);

    const callSession = await prisma.callSession.create({
      data: {
        callerId: targetUser.id,
        payerId: targetUser.id,
        creatorId: creator.id,
        callType: normalizedType,
        ratePerMin,
        durationMinutes: Math.min(10, settings.maxCallDurationMinutes),
        status: 'RINGING',
        agoraChannel,
        initiatedBy: 'CREATOR',
      },
    });

    const creatorName = creator.user.profile?.name || 'LinkUp Creator';
    const creatorAvatar = creator.user.profile?.avatarUrl || creator.user.profile?.galleryPhotos?.[0] || '';

    const io = req.app.get('io');
    if (io) {
      io.to(`user_${targetUser.id}`).emit('call:incoming', {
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

    const pushResult = await notify({
      userId: targetUser.id,
      type: 'INCOMING_CALL',
      title: 'Incoming video call',
      body: `${creatorName} is inviting you to a video call`,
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
    });
    const pushDelivered = pushResult.successCount > 0;
    const pushSent = pushDelivered;

    return res.json({
      success: true,
      callId: callSession.id,
      agoraAppId: tokens.appId,
      agoraChannel: tokens.channelName,
      agoraToken: tokens.creatorToken,
      ratePerMin,
      pushSent,
      pushDelivered,
      tokensTried: pushResult.tokensTried,
      targetUserName: targetUser.profile?.name || 'LinkUp Member',
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * GET /api/v1/calls/incoming
 * Poll for pending incoming calls for a creator
 */
callRouter.get('/incoming', async (req, res) => {
  try {
    const { userId, creatorId } = req.query;
    const searchId = String(userId || creatorId || '').trim();
    if (!searchId) {
      return res.status(400).json({ success: false, error: 'userId or creatorId is required' });
    }

    let creator = await prisma.creator.findFirst({
      where: {
        OR: [
          { id: searchId },
          { userId: searchId },
        ],
      },
    });

    const settings = await getAppSettings();
    const cutoff = new Date(Date.now() - settings.inviteExpirySeconds * 1000);
    const candidateIds = [searchId];
    if (creator) {
      candidateIds.push(creator.id);
      if (creator.userId) candidateIds.push(creator.userId);
    }
    if (creatorId && String(creatorId).trim()) {
      candidateIds.push(String(creatorId).trim());
    }
    if (userId && String(userId).trim()) {
      candidateIds.push(String(userId).trim());
    }

    const call = await prisma.callSession.findFirst({
      where: {
        status: { in: ['INITIATED', 'RINGING'] },
        createdAt: { gte: cutoff },
        OR: [
          {
            creatorId: { in: candidateIds },
            initiatedBy: { not: 'CREATOR' },
            NOT: [
              { agoraChannel: { startsWith: 'invite_' } },
              { agoraChannel: { startsWith: 'req_' } },
            ],
          },
          {
            callerId: searchId,
            OR: [
              { initiatedBy: 'CREATOR' },
              { agoraChannel: { startsWith: 'invite_' } },
              { agoraChannel: { startsWith: 'req_' } },
            ],
          },
        ],
      },
      include: {
        caller: { include: { profile: true } },
        creator: { include: { user: { include: { profile: true } } } },
      },
      orderBy: { createdAt: 'desc' },
    });

    if (!call) {
      return res.json({ success: true, incomingCall: null });
    }

    const isCreatorInvite =
      call.initiatedBy === 'CREATOR' ||
      call.agoraChannel.startsWith('invite_') ||
      call.agoraChannel.startsWith('req_');
    const remotePerson = isCreatorInvite
      ? {
          id: call.creator.userId,
          name: call.creator.user.profile?.name || 'LinkUp Creator',
          photoUrl:
            call.creator.user.profile?.avatarUrl ||
            call.creator.user.profile?.galleryPhotos?.[0] ||
            '',
        }
      : {
          id: call.callerId,
          name: call.caller.profile?.name || 'LinkUp User',
          photoUrl:
            call.caller.profile?.avatarUrl ||
            call.caller.profile?.galleryPhotos?.[0] ||
            '',
        };

    return res.json({
      success: true,
      incomingCall: {
        callId: call.id,
        callType: call.callType,
        ratePerMin: call.ratePerMin,
        agoraChannel: call.agoraChannel,
        isCreatorInvite,
        createdAt: call.createdAt,
        caller: remotePerson,
      },
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * GET /api/v1/calls/:id/agora-credentials
 * Returns verified Agora App ID, Channel Name, and RTC Token for a live call session
 */
callRouter.get('/:id/agora-credentials', async (req, res) => {
  try {
    const { id } = req.params;
    const call = await prisma.callSession.findUnique({ where: { id } });

    if (!call) {
      return res.status(404).json({ success: false, error: 'Call session not found' });
    }

    const { appId, isConfigured, hasCertificate } = getAgoraConfig();
    if (!isConfigured) {
      return res.status(503).json({
        success: false,
        needsSetup: true,
        error: 'Agora App ID not configured on Render server (add AGORA_APP_ID env variable).',
      });
    }

    const channelName = call.agoraChannel || `linkup_call_${call.id}`;
    const token = generateAgoraTokenForChannel(channelName, 0, 7200);

    return res.json({
      success: true,
      appId,
      channelName,
      token,
      uid: 0,
      securedMode: hasCertificate,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * GET /api/v1/calls/:id/status
 * Real-time call status poll for caller & creator
 */
callRouter.get('/:id/status', async (req, res) => {
  try {
    const { id } = req.params;
    const call = await prisma.callSession.findUnique({
      where: { id },
      include: {
        caller: { include: { profile: true } },
        creator: { include: { user: { include: { profile: true } } } },
      },
    });

    if (!call) {
      return res.status(404).json({ success: false, error: 'Call session not found' });
    }

    const now = new Date();
    const payerId = call.payerId || call.callerId;
    const payerWallet = await prisma.wallet.findUnique({ where: { userId: payerId } });
    const remainingSeconds = call.endsAt
      ? Math.max(0, Math.floor((call.endsAt.getTime() - now.getTime()) / 1000))
      : 0;
    const rate = call.ratePerMinSnapshot ?? call.ratePerMin;

    return res.json({
      success: true,
      status: call.status,
      startedAt: call.startedAt?.toISOString() ?? null,
      endsAt: call.endsAt?.toISOString() ?? null,
      serverNow: now.toISOString(),
      remainingSeconds,
      ratePerMin: rate,
      balance: payerWallet?.balance ?? 0,
      endReason: call.endReason,
      billedMinutes: call.billedMinutes,
      data: {
        id: call.id,
        status: call.status,
        startedAt: call.startedAt?.toISOString() ?? null,
        endsAt: call.endsAt?.toISOString() ?? null,
        serverNow: now.toISOString(),
        remainingSeconds,
        durationSecs: call.durationSecs,
        billedMinutes: call.billedMinutes,
        endReason: call.endReason,
        agoraChannel: call.agoraChannel,
        ratePerMin: rate,
        balance: payerWallet?.balance ?? 0,
        caller: {
          id: call.callerId,
          name: call.caller.profile?.name || 'User',
          photoUrl: call.caller.profile?.avatarUrl || '',
        },
        creator: {
          id: call.creatorId,
          userId: call.creator.userId,
          name: call.creator.user.profile?.name || 'Creator',
          photoUrl: call.creator.user.profile?.avatarUrl || '',
        },
      },
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * POST /api/v1/calls/:id/accept
 * Single atomic activation path (shared with Socket.IO call:accept)
 */
callRouter.post('/:id/accept', async (req, res) => {
  try {
    const { id } = req.params;
    const io = req.app.get('io');
    const result = await callBillingManager.activateCall(id, io);

    if (!result.activated) {
      if (result.status === 'CONNECTED' || result.status === 'ACTIVE') {
        const existingCall = await prisma.callSession.findUnique({ where: { id } });
        const { appId, isConfigured } = getAgoraConfig();
        const agoraChannel = existingCall?.agoraChannel || '';
        const agoraToken =
          isConfigured && agoraChannel ? generateAgoraTokenForChannel(agoraChannel, 0) : '';
        return res.json({
          success: true,
          status: result.status,
          startedAt: result.startedAt,
          endsAt: result.endsAt,
          serverNow: result.serverNow,
          remainingSeconds: result.remainingSeconds,
          ratePerMin: result.ratePerMin,
          balance: result.balance,
          agoraAppId: isConfigured ? appId : '',
          agoraChannel,
          agoraToken,
          data: result,
        });
      }
      const codeStatus = result.code === 'INSUFFICIENT_COINS' ? 402 : 400;
      return res.status(codeStatus).json({
        success: false,
        code: result.code,
        status: result.status,
        error: result.error || `Call cannot be accepted in status ${result.status}`,
        balance: result.balance,
        ratePerMin: result.ratePerMin,
      });
    }

    const activeCall = await prisma.callSession.findUnique({ where: { id } });
    const { appId, isConfigured } = getAgoraConfig();
    const agoraChannel = activeCall?.agoraChannel || '';
    const agoraToken =
      isConfigured && agoraChannel ? generateAgoraTokenForChannel(agoraChannel, 0) : '';

    return res.json({
      success: true,
      status: result.status,
      startedAt: result.startedAt,
      endsAt: result.endsAt,
      serverNow: result.serverNow,
      remainingSeconds: result.remainingSeconds,
      ratePerMin: result.ratePerMin,
      balance: result.balance,
      agoraAppId: isConfigured ? appId : '',
      agoraChannel,
      agoraToken,
      data: result,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * POST /api/v1/calls/:id/reject
 * Creator rejects incoming call or caller cancels
 */
callRouter.post('/:id/reject', async (req, res) => {
  try {
    const { id } = req.params;
    const { reason = 'REJECTED' } = req.body || {};
    const io = req.app.get('io');
    const mappedReason = reason === 'CALLER_CANCELLED' || reason === 'NO_ANSWER' ? reason : 'REJECTED';
    await callBillingManager.endCall(id, mappedReason, io);
    return res.json({ success: true, status: 'ENDED', endReason: mappedReason });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * POST /api/v1/calls/:id/end
 * Idempotent call end delegating to CallBillingManager (single source of truth)
 */
callRouter.post('/:id/end', async (req, res) => {
  try {
    const { id } = req.params;
    const { endReason = 'COMPLETED', reason } = req.body || {};
    const io = req.app.get('io');
    await callBillingManager.endCall(id, String(reason || endReason || 'COMPLETED'), io);

    const call = await prisma.callSession.findUnique({ where: { id } });
    const payerId = call?.payerId || call?.callerId;
    const wallet = payerId ? await prisma.wallet.findUnique({ where: { userId: payerId } }) : null;

    return res.json({
      success: true,
      status: call?.status ?? 'ENDED',
      billedMinutes: call?.billedMinutes ?? 0,
      durationSeconds: call?.durationSecs ?? 0,
      totalCoins: call?.totalCoins ?? 0,
      remainingBalance: wallet?.balance ?? 0,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * GET /api/v1/calls/history?userId=...
 */
callRouter.get('/history', async (req, res) => {
  try {
    const authUserId = extractBearerUserId(req);
    const userId = authUserId || (req.query.userId ? String(req.query.userId) : '');
    if (!userId) {
      return res.status(400).json({ error: 'userId is required' });
    }

    const history = await prisma.callSession.findMany({
      where: {
        OR: [
          { callerId: String(userId) },
          { creator: { userId: String(userId) } },
        ],
      },
      include: {
        caller: { include: { profile: true } },
        creator: {
          include: {
            user: { include: { profile: true } },
          },
        },
      },
      orderBy: { createdAt: 'desc' },
      take: 30,
    });

    const formatted = history.map((c) => {
      const viewerIsCreator = c.creator.userId === String(userId);
      const otherName = viewerIsCreator
        ? (c.caller.profile?.name || 'LinkUp User')
        : (c.creator.user.profile?.name || 'Creator');
      const otherPhoto = viewerIsCreator
        ? (c.caller.profile?.avatarUrl || c.caller.profile?.galleryPhotos?.[0] || '')
        : (c.creator.user.profile?.avatarUrl || c.creator.user.profile?.galleryPhotos?.[0] || '');
      const durationFormatted = `${Math.floor(c.durationSecs / 60)}m ${c.durationSecs % 60}s`;
      return {
        id: c.id,
        creatorId: c.creatorId,
        callerId: c.callerId,
        direction: viewerIsCreator ? 'INCOMING' : 'OUTGOING',
        otherUserName: otherName,
        otherUserPhoto: otherPhoto,
        name: otherName,
        photoUrl: otherPhoto,
        type: c.status,
        status: c.status,
        endReason: c.endReason,
        callType: c.callType,
        timestamp: c.createdAt,
        durationSecs: c.durationSecs,
        durationSeconds: c.durationSecs,
        durationFormatted,
        coins: c.totalCoins,
        coinsUsed: c.totalCoins,
      };
    });

    return res.json({ success: true, calls: formatted, data: formatted });
  } catch (error: any) {
    return res.status(500).json({ error: error.message });
  }
});

const rateCreatorSchema = z.object({
  rating: z.number().int().min(1).max(5),
  comment: z.string().trim().max(500).optional().default(''),
});

/**
 * POST /api/v1/calls/:id/rate-creator
 * Fan rates a creator once per completed call and updates Creator.rating & reviewCount.
 */
callRouter.post('/:id/rate-creator', requireAuth, async (req, res) => {
  try {
    const reviewerId = (req as any).authUserId as string;
    const callId = String(req.params.id);

    const parsed = rateCreatorSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({
        success: false,
        error: parsed.error.issues[0]?.message || 'Invalid review payload',
      });
    }

    const call = await prisma.callSession.findUnique({
      where: { id: callId },
      include: { creator: true },
    });
    if (!call) {
      return res.status(404).json({ success: false, error: 'Call session not found' });
    }
    if (call.callerId !== reviewerId && call.payerId !== reviewerId) {
      return res.status(403).json({ success: false, error: 'Only the caller can review this creator' });
    }

    const reviewerProfile = await prisma.userProfile.findUnique({
      where: { userId: reviewerId },
      select: { name: true },
    });
    const reviewerFirstName = (reviewerProfile?.name || 'Member').trim().split(/\s+/)[0] || 'Member';

    await prisma.creatorReview.upsert({
      where: { callId },
      create: {
        callId,
        creatorId: call.creatorId,
        reviewerId,
        reviewerFirstName,
        stars: parsed.data.rating,
        comment: parsed.data.comment || '',
      },
      update: {
        stars: parsed.data.rating,
        comment: parsed.data.comment || '',
      },
    });

    const agg = await prisma.creatorReview.aggregate({
      where: { creatorId: call.creatorId },
      _avg: { stars: true },
      _count: { stars: true },
    });

    const avgRating = Number((agg._avg?.stars ?? parsed.data.rating).toFixed(2));
    const totalReviews = agg._count?.stars ?? 1;

    await prisma.creator.update({
      where: { id: call.creatorId },
      data: {
        rating: avgRating,
        reviewCount: totalReviews,
      },
    });
    invalidateCreatorsCache();
    const io = req.app.get('io');
    if (io) {
      io.emit('creators:refresh', { creatorId: call.creatorId, action: 'rated' });
    }

    return res.json({
      success: true,
      rating: avgRating,
      reviewCount: totalReviews,
    });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

const rateUserSchema = z.object({
  stars: z.number().int().min(1).max(5),
  tags: z.array(z.string().trim().min(1).max(30)).max(6).optional().default([]),
});

/**
 * POST /api/v1/calls/:id/rate-user
 * Creator rates the fan/user once per completed call.
 */
callRouter.post('/:id/rate-user', requireAuth, async (req, res) => {
  try {
    const raterUserId = (req as any).authUserId as string;
    const callId = String(req.params.id);

    const parsed = rateUserSchema.safeParse(req.body);
    if (!parsed.success) {
      return res.status(400).json({
        success: false,
        error: parsed.error.issues[0]?.message || 'Invalid rating payload',
      });
    }

    const call = await prisma.callSession.findUnique({
      where: { id: callId },
      include: { creator: { select: { userId: true } } },
    });

    if (!call) {
      return res.status(404).json({ success: false, error: 'Call not found' });
    }
    if (call.creator.userId !== raterUserId) {
      return res.status(403).json({ success: false, error: 'Only the creator of this call can rate the fan' });
    }

    const existing = await prisma.userBehaviorRating.findUnique({ where: { callId } });
    if (existing) {
      return res.status(409).json({ success: false, error: 'You already rated this call' });
    }

    const targetUserId = call.payerId || call.callerId;
    const rating = await prisma.userBehaviorRating.create({
      data: {
        callId,
        raterCreatorId: raterUserId,
        userId: targetUserId,
        stars: parsed.data.stars,
        tags: parsed.data.tags,
      },
    });

    logStructured('CALL', 'USER_BEHAVIOR_RATED', {
      callId,
      raterUserId,
      targetUserId,
      stars: rating.stars,
    });

    return res.json({ success: true, rating });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});



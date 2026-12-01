import { Router } from 'express';
import { prisma } from '../lib/prisma.js';
import { generateAgoraTokens, generateAgoraTokenForChannel, getAgoraConfig } from '../lib/agora.js';
import { sendIncomingCallPushNotification } from '../lib/firebaseAdmin.js';

export const callRouter = Router();

/**
 * POST /api/v1/calls/initiate
 * Pre-call feasibility check + session initialization + Agora token
 */
callRouter.post('/initiate', async (req, res) => {
  try {
    const { callerId, creatorId, callType = 'VIDEO' } = req.body;

    if (!callerId || !creatorId) {
      return res.status(400).json({ error: 'callerId and creatorId are required' });
    }

    // 1. Check Global Admin Killswitch
    const adminSettings = await prisma.adminSetting.findUnique({ where: { id: 1 } });
    if (adminSettings && !adminSettings.isVideoConnectionEnabled) {
      return res.status(403).json({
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

    if (!creator) {
      return res.status(404).json({ error: 'Creator not found' });
    }

    if (!creator.isOnline || !creator.isAvailable) {
      return res.status(400).json({ error: 'Creator is currently busy or offline' });
    }

    const ratePerMin = callType === 'VIDEO' ? creator.videoCallPrice : creator.voiceCallPrice;

    // 3. Fetch Caller Wallet & Check Balance
    const callerWallet = await prisma.wallet.findUnique({
      where: { userId: callerId },
    });

    if (!callerWallet) {
      return res.status(404).json({ error: 'Caller wallet not found' });
    }

    if (callerWallet.isFrozen || (adminSettings && adminSettings.isFreezeBalance)) {
      return res.status(403).json({ error: 'Your diamond balance is currently frozen' });
    }

    if (callerWallet.balance < ratePerMin) {
      return res.status(402).json({
        error: 'Insufficient coins to start this connection',
        requiredCoins: ratePerMin,
        currentBalance: callerWallet.balance,
      });
    }

    // 4. Generate unique Agora Channel Name & Production RTC Tokens
    const safeCallerId = String(callerId).replace(/[^a-zA-Z0-9]/g, '').substring(0, 8);
    const safeCreatorId = String(creatorId).replace(/[^a-zA-Z0-9]/g, '').substring(0, 8);
    const agoraChannel = `call_${safeCallerId}_${safeCreatorId}_${Date.now()}`;
    const tokens = generateAgoraTokens(agoraChannel, 0, 0, 7200);

    // 5. Create CallSession in Database
    const callSession = await prisma.callSession.create({
      data: {
        callerId,
        creatorId: creator.id,
        callType: callType === 'VOICE' ? 'VOICE' : 'VIDEO',
        ratePerMin,
        status: 'INITIATED',
        agoraChannel,
      },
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

    if (creator.user.fcmToken) {
      sendIncomingCallPushNotification({
        fcmToken: creator.user.fcmToken,
        callId: callSession.id,
        callerId: String(callerId),
        callerName,
        callerAvatar,
        callType: callSession.callType,
        agoraAppId: tokens.appId,
        agoraChannel: tokens.channelName,
        agoraToken: tokens.creatorToken,
        ratePerMin,
      }).catch((err) => console.warn('[CallInitiate] FCM error:', err));
    }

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

    if (!creator) {
      return res.status(404).json({ success: false, error: 'Creator not found' });
    }

    const targetUser = await prisma.user.findUnique({
      where: { id: String(targetUserId) },
      include: { profile: true },
    });

    if (!targetUser) {
      return res.status(404).json({ success: false, error: 'Target user not found' });
    }

    const ratePerMin = callType === 'VOICE' ? creator.voiceCallPrice : creator.videoCallPrice;
    const safeCreator = creator.userId.replace(/[^a-zA-Z0-9]/g, '').substring(0, 8);
    const safeTarget = targetUser.id.replace(/[^a-zA-Z0-9]/g, '').substring(0, 8);
    const agoraChannel = `invite_${safeCreator}_${safeTarget}_${Date.now()}`;
    const tokens = generateAgoraTokens(agoraChannel, 0, 0, 7200);

    const callSession = await prisma.callSession.create({
      data: {
        callerId: targetUser.id,
        creatorId: creator.id,
        callType: callType === 'VOICE' ? 'VOICE' : 'VIDEO',
        ratePerMin,
        status: 'INITIATED',
        agoraChannel,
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

    let pushSent = false;
    if (targetUser.fcmToken) {
      const pushRes = await sendIncomingCallPushNotification({
        fcmToken: targetUser.fcmToken,
        callId: callSession.id,
        callerId: creator.userId,
        callerName: creatorName,
        callerAvatar: creatorAvatar,
        callType: callSession.callType,
        agoraAppId: tokens.appId,
        agoraChannel: tokens.channelName,
        agoraToken: tokens.callerToken,
        ratePerMin,
        isCreatorInvite: true,
      });
      pushSent = pushRes.sent;
    }

    return res.json({
      success: true,
      callId: callSession.id,
      agoraAppId: tokens.appId,
      agoraChannel: tokens.channelName,
      agoraToken: tokens.creatorToken,
      ratePerMin,
      pushSent,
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

    const cutoff = new Date(Date.now() - 120 * 1000); // 2 minute window for ringing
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
            NOT: { agoraChannel: { startsWith: 'invite_' } },
          },
          {
            callerId: searchId,
            agoraChannel: { startsWith: 'invite_' },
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

    const isCreatorInvite = call.agoraChannel.startsWith('invite_');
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

    return res.json({
      success: true,
      data: {
        id: call.id,
        status: call.status,
        startedAt: call.startedAt,
        durationSecs: call.durationSecs,
        agoraChannel: call.agoraChannel,
        ratePerMin: call.ratePerMin,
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
 * Creator accepts incoming call
 */
callRouter.post('/:id/accept', async (req, res) => {
  try {
    const { id } = req.params;
    const call = await prisma.callSession.findUnique({ where: { id } });

    if (!call) {
      return res.status(404).json({ success: false, error: 'Call not found' });
    }

    if (call.status !== 'INITIATED' && call.status !== 'RINGING') {
      return res.status(400).json({ success: false, error: `Call cannot be accepted in status ${call.status}` });
    }

    const updated = await prisma.callSession.update({
      where: { id },
      data: {
        status: 'CONNECTED',
        startedAt: new Date(),
      },
    });

    return res.json({ success: true, data: updated });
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
    const { reason = 'CREATOR_DECLINED' } = req.body;

    const updated = await prisma.callSession.update({
      where: { id },
      data: {
        status: 'REJECTED',
        endedAt: new Date(),
        endReason: reason,
      },
    });

    return res.json({ success: true, data: updated });
  } catch (error: any) {
    return res.status(500).json({ success: false, error: error.message });
  }
});

/**
 * POST /api/v1/calls/:id/end
 * Clean call settlement (atomic coin deduction & creator split)
 */
callRouter.post('/:id/end', async (req, res) => {
  try {
    const { id } = req.params;
    const { durationSeconds, endReason = 'USER_HANGUP' } = req.body;

    const call = await prisma.callSession.findUnique({
      where: { id },
      include: { creator: { include: { user: true } } },
    });

    if (!call) {
      return res.status(404).json({ error: 'Call session not found' });
    }

    if (call.status === 'COMPLETED') {
      return res.json({ success: true, message: 'Call already settled' });
    }

    const duration = Number(durationSeconds || 0);
    // Calculate minutes (e.g. 1 - 60s = 1 min; 61s - 120s = 2 min)
    const billableMinutes = duration > 0 ? Math.ceil(duration / 60) : 0;
    const totalCoins = billableMinutes * call.ratePerMin;

    // Atomic settlement: debit user, credit creator (70%), platform (30%)
    const result = await prisma.$transaction(async (tx) => {
      let updatedUserWallet = null;

      if (totalCoins > 0) {
        // Debit Caller
        const callerWallet = await tx.wallet.findUnique({ where: { userId: call.callerId } });
        if (callerWallet) {
          const newCallerBal = Math.max(0, callerWallet.balance - totalCoins);
          updatedUserWallet = await tx.wallet.update({
            where: { id: callerWallet.id },
            data: { balance: newCallerBal, version: { increment: 1 } },
          });

          await tx.walletTransaction.create({
            data: {
              walletId: callerWallet.id,
              type: 'CALL_USAGE',
              coins: -totalCoins,
              balanceAfter: newCallerBal,
              status: 'COMPLETED',
              referenceId: call.id,
              description: `Call with ${call.creatorId} (${duration}s)`,
            },
          });
        }

        // Credit Creator (70%)
        const creatorWallet = await tx.wallet.findUnique({ where: { userId: call.creator.userId } });
        if (creatorWallet) {
          const creatorShare = Math.floor(totalCoins * 0.7);
          const newCreatorBal = creatorWallet.balance + creatorShare;
          await tx.wallet.update({
            where: { id: creatorWallet.id },
            data: { balance: newCreatorBal, version: { increment: 1 } },
          });

          await tx.walletTransaction.create({
            data: {
              walletId: creatorWallet.id,
              type: 'CALL_USAGE',
              coins: creatorShare,
              balanceAfter: newCreatorBal,
              status: 'COMPLETED',
              referenceId: call.id,
              description: `Earnings from Call (${duration}s)`,
            },
          });
        }
      }

      // Update CallSession
      const updatedCall = await tx.callSession.update({
        where: { id: call.id },
        data: {
          status: 'COMPLETED',
          endedAt: new Date(),
          durationSecs: duration,
          totalCoins,
          endReason,
        },
      });

      return { updatedCall, updatedUserWallet };
    });

    return res.json({
      success: true,
      message: 'Call settled successfully',
      durationSeconds: duration,
      billableMinutes,
      totalCoins,
      remainingBalance: result.updatedUserWallet?.balance,
    });
  } catch (error: any) {
    return res.status(500).json({ error: error.message });
  }
});

/**
 * GET /api/v1/calls/history?userId=...
 */
callRouter.get('/history', async (req, res) => {
  try {
    const { userId } = req.query;
    if (!userId) {
      return res.status(400).json({ error: 'userId is required' });
    }

    const history = await prisma.callSession.findMany({
      where: { callerId: String(userId) },
      include: {
        creator: {
          include: {
            user: { include: { profile: true } },
          },
        },
      },
      orderBy: { createdAt: 'desc' },
      take: 30,
    });

    const formatted = history.map((c) => ({
      id: c.id,
      creatorId: c.creatorId,
      name: c.creator.user.profile?.name || 'Creator',
      photoUrl: c.creator.user.profile?.avatarUrl || '',
      type: c.status,
      callType: c.callType,
      timestamp: c.createdAt,
      durationSeconds: c.durationSecs,
      coinsUsed: c.totalCoins,
    }));

    return res.json({ success: true, data: formatted });
  } catch (error: any) {
    return res.status(500).json({ error: error.message });
  }
});

